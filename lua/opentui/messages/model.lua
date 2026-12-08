--- The message takeover as a pure model: `ext_messages` events go in (`apply`), rectangles, text
--- and highlight spans come out (`layers`). Nothing here opens a window or reads an option, so
--- the fake-UI specs replay every event kind against it.
---
--- Two rules shape it (design/docs/11-messages.md):
---   * `apply` runs inside the `vim.ui_attach` callback, which may be a fast event. It only touches
---     Lua tables: no `vim.fn`, no `vim.o`, no API call. Everything that needs Neovim (highlight
---     names, display widths, `keytrans`) happens in `prepare`, which runs in the scheduled flush.
---   * The state that decides whether a key dismisses a message (`is_modal`, `has_prompt`) is flipped
---     synchronously, because `vim.schedule` does not run while typeahead is pending.
local M = {}

M.MAX_MSGS = 1000

--- The Neovim the takeover was tested on. `ext_messages` is experimental: any other version warns.
M.PIN = "0.12.6"

--- Kinds drawn as the error modal.
M.ERROR_KINDS = { emsg = true, echoerr = true, lua_error = true, rpc_error = true }
--- Kinds drawn as a warn toast.
M.WARN_KINDS = { wmsg = true }
--- Kinds that always wait for a key, like Vim's hit-enter prompt.
M.WAIT_KINDS = { list_cmd = true, shell_cmd = true, shell_out = true, shell_err = true, shell_ret = true }
--- Highlight groups that tell the level of a message of any kind (`vim.notify` WARN is `echomsg`).
M.ERROR_GROUPS = { ErrorMsg = true, DiagnosticError = true }
M.WARN_GROUPS = { WarningMsg = true, DiagnosticWarn = true }

--- What the modal says when Neovim waits for a key and has nothing else to show (a blank message).
M.HIT_TEXT = "Press any key to continue"

M.LEGEND_MODAL = { { key = "any key", desc = "dismiss" }, { key = "⏎ ␣", desc = "only dismiss" } }

--- @class OpenTUIMsgEnv
--- @field lines integer
--- @field columns integer
--- @field cmdheight integer
--- @field laststatus integer
--- @field statusline boolean|nil a statusline row sits right above the message area (read from the windows;
---   when nil, `laststatus` >= 2 says so)

--- @return OpenTUIMsgEnv
function M.default_env()
  return { lines = 24, columns = 80, cmdheight = 1, laststatus = 2 }
end

--- The two toggles that shape what the model draws (opentui.settings): `error_modal` off draws an error as a
--- toast that goes by on its own instead of a modal that waits for a key; `dialog_takeover` off draws a
--- built-in prompt as a plain line at the bottom instead of a dialog float.
M.DEFAULT_RULES = { error_modal = true, dialog_takeover = true }

--- @param env OpenTUIMsgEnv|nil
--- @param rules { error_modal: boolean, dialog_takeover: boolean }|nil
--- @return table state
function M.new(env, rules)
  return {
    env = env or M.default_env(),
    rules = vim.tbl_extend("force", M.DEFAULT_RULES, rules or {}),
    --- danger messages shown as toasts (error_modal off)
    danger_toasts = {},
    tick = 0,
    seq = 0,
    msgs = {},
    mode = "",
    showcmd = "",
    ruler = "",
    --- open cmdline levels, `cmds[level] = { text, pos, firstc, prompt, indent, special }`
    cmds = {},
    block = nil,
    --- the question of a `confirm` message, shown with the prompt that follows it
    prompt_q = nil,
    toasts = {},
    history_req = nil,
    pager_req = nil,
    --- set by the drawing side while the pager window is open (it has its own keys)
    pager_open = false,
    events = 0,
  }
end

--- @param content table[]|nil `{ attr_id, text, hl_id }` chunks
--- @return string
local function flat(content)
  local out = {}
  for _, c in ipairs(content or {}) do
    out[#out + 1] = c[2] or ""
  end
  return table.concat(out)
end
M.flat = flat

--- A copy of the list of chunks. The chunks themselves (`{ attr_id, text, hl_id }`) are never changed, so
--- they are shared: a deep copy of a `:hi` listing was 1 MB of garbage in Neovim's heap.
--- @param content table[]|nil
--- @return table[]
local function list_copy(content)
  local out = {}
  for i, c in ipairs(content or {}) do
    out[i] = c
  end
  return out
end

--- Bytes are an upper bound of cells for the common case; only a long line is measured exactly.
local function wider_than(text, columns)
  if #text <= columns then
    return false
  end
  local ok, n = pcall(vim.str_utfindex, text, "utf-32")
  return (ok and n or #text) > columns
end

local function multiline(text)
  return (text:gsub("[\r\n]+$", "")):find("\n", 1, true) ~= nil
end

local function same_tick_lines(st)
  local n = 0
  for _, m in ipairs(st.msgs) do
    if not m.modal then
      n = n + 1
    end
  end
  return n
end

--- Drop the messages of earlier ticks that wait for nothing: a new message replaces the one-line
--- area, as in Vim.
local function drop_stale(st)
  local keep = {}
  for _, m in ipairs(st.msgs) do
    if m.modal or m.tick == st.tick then
      keep[#keep + 1] = m
    end
  end
  st.msgs = keep
end

--- @param st table
--- @param ev string
--- @return boolean true when `ev` was an event of the takeover
function M.apply(st, ev, ...)
  local h = M.handlers[ev]
  if not h then
    return false
  end
  st.events = st.events + 1
  h(st, ...)
  return true
end

local H = {}
M.handlers = H

--- msg_show(kind, content, replace_last, history, append, id, trigger)
function H.msg_show(st, kind, content, replace_last, _, append, id)
  kind = kind or ""
  if kind == "empty" then
    st.wild = nil
    st.msgs = vim.tbl_filter(function(m)
      return m.modal
    end, st.msgs)
    return
  end
  if kind == "confirm" then
    -- Neovim titles some dialogs with an error of the same tick (the swap-file prompt sends `E325:
    -- ATTENTION` first): it is part of the question, not an error of its own.
    local head, keep = {}, {}
    for _, m in ipairs(st.msgs) do
      if m.tick == st.tick and m.level == "danger" then
        head[#head + 1] = m.raw
      else
        keep[#keep + 1] = m
      end
    end
    st.msgs = keep
    head[#head + 1] = flat(content)
    st.prompt_q = { raw = table.concat(head, "\n"), content = content }
    return
  end
  local raw = flat(content)
  if st.pager_open and M.ERROR_KINDS[kind] then
    -- a failed `/zzz` in the pager: the error is the pager's own note, not a modal hidden behind it
    st.pager_note = (raw:gsub("[\r\n]+$", ""):gsub("[\r\n]+", " "))
    st.msgs = vim.tbl_filter(function(m)
      return m.key ~= "search"
    end, st.msgs)
    return
  end
  if kind == "wildlist" then
    st.wild = raw
    return
  end
  local key
  if kind == "search_cmd" or kind == "search_count" then
    key = "search"
  elseif id ~= nil and id ~= 0 and id ~= -1 then
    key = "id:" .. tostring(id)
  end
  local e = {
    kind = kind,
    chunks = list_copy(content),
    raw = raw,
    key = key,
    tick = st.tick,
    resolved = false,
  }
  if M.ERROR_KINDS[kind] or (kind == "replay" and raw:find "E%d+:") then
    e.level = "danger"
  elseif M.WARN_KINDS[kind] then
    e.level = "warn"
  end
  e.modal = e.level == "danger" or M.WAIT_KINDS[kind] == true or multiline(raw) or wider_than(raw, st.env.columns - 1)
  if e.level == "danger" and not st.rules.error_modal and not M.WAIT_KINDS[kind] then
    e.modal = false -- a toast: nothing waits, no key is swallowed
  end
  st.seq = st.seq + 1
  e.seq = st.seq

  if key then
    for i, m in ipairs(st.msgs) do
      if m.key == key then
        e.tick = st.tick
        st.msgs[i] = e
        return
      end
    end
  end
  if replace_last and #st.msgs > 0 then
    st.msgs[#st.msgs] = e
    return
  end
  if append and #st.msgs > 0 then
    local last = st.msgs[#st.msgs]
    for _, c in ipairs(e.chunks) do
      last.chunks[#last.chunks + 1] = c
    end
    last.raw = last.raw .. raw
    last.resolved = false
    last.modal = last.modal or e.modal
    return
  end
  if not e.modal then
    drop_stale(st)
  end
  st.msgs[#st.msgs + 1] = e
  if #st.msgs > M.MAX_MSGS then
    table.remove(st.msgs, 1)
  end
end

--- The mode is drawn over the message line, as in Vim: a change to a non-empty text replaces the
--- one-line message at once instead of hiding behind it. (showcmd has its own cells on the right.)
local function drop_line_messages(st)
  st.msgs = vim.tbl_filter(function(m)
    return m.modal
  end, st.msgs)
end

function H.msg_showmode(st, content)
  local text = flat(content)
  if text ~= "" and text ~= st.mode then
    drop_line_messages(st)
  end
  st.mode = text
end

function H.msg_showcmd(st, content)
  st.showcmd = flat(content)
end

function H.msg_ruler(st, content)
  st.ruler = flat(content)
end

function H.msg_clear(st)
  st.wild = nil
  st.msgs = vim.tbl_filter(function(m)
    return m.modal
  end, st.msgs)
end

--- msg_history_show(entries, prev_cmd)
function H.msg_history_show(st, entries, prev_cmd)
  st.history_req = { entries = entries or {}, prev_cmd = prev_cmd }
end

--- cmdline_show(content, pos, firstc, prompt, indent, level, hl_id)
function H.cmdline_show(st, content, pos, firstc, prompt, indent, level)
  level = level or 1
  local c = st.cmds[level] or {}
  c.text, c.pos, c.firstc, c.prompt, c.indent = flat(content), pos or 0, firstc or "", prompt or "", indent or 0
  c.special = nil
  -- Neovim's own "Press any key to continue" (what hit-enter became): the message that waits is the
  -- prompt, so it is not drawn as a second one
  local was_hit = c.hit
  c.hit = c.prompt:find "^Press .- to continue" ~= nil
  if not (was_hit and c.hit) then
    c.hit_done = nil
  end
  st.cmds[level] = c
  if c.hit then
    -- Neovim waits for a key: what it just said waits with it. A blank line (the swap-file prompt ends
    -- with one) is not a message, so then the wait itself is drawn.
    local keep, waits = {}, false
    for _, m in ipairs(st.msgs) do
      if m.modal then
        keep[#keep + 1] = m
        waits = waits or m.level ~= "danger" or st.rules.error_modal
      elseif m.tick == st.tick and vim.trim(m.raw or "") ~= "" then
        m.modal = true
        keep[#keep + 1] = m
        waits = true
      end
    end
    if not waits and st.rules.error_modal and not st.pager_open then
      st.seq = st.seq + 1
      keep[#keep + 1] = {
        kind = "hit",
        chunks = { { 0, M.HIT_TEXT, 0 } },
        raw = M.HIT_TEXT,
        tick = st.tick,
        resolved = false,
        modal = true,
        seq = st.seq,
      }
    end
    st.msgs = keep
    return
  end
  -- typing a command replaces what the message area said
  st.msgs = vim.tbl_filter(function(m)
    return m.modal
  end, st.msgs)
end

function H.cmdline_pos(st, pos, level)
  local c = st.cmds[level or 1]
  if c then
    c.pos = pos
  end
end

--- cmdline_special_char(c, shift, level)
function H.cmdline_special_char(st, ch, shift, level)
  local c = st.cmds[level or 1]
  if c then
    c.special = { ch = ch, shift = shift }
  end
end

--- cmdline_hide(level, abort)
function H.cmdline_hide(st, level)
  st.cmds[level or 1] = nil
  if next(st.cmds) == nil then
    st.prompt_q = nil
    st.wild = nil
  end
end

--- cmdline_block_show(lines): each line is a list of chunks
function H.cmdline_block_show(st, lines)
  st.block = {}
  for _, l in ipairs(lines or {}) do
    st.block[#st.block + 1] = flat(l)
  end
end

function H.cmdline_block_append(st, line)
  st.block = st.block or {}
  st.block[#st.block + 1] = flat(line)
end

function H.cmdline_block_hide(st)
  st.block = nil
end

-- ── state that decides what a key does ────────────────────────────────────────

--- The innermost cmdline, or nil.
--- @return table|nil cmd
function M.active_cmd(st)
  local top
  for level, c in pairs(st.cmds) do
    if not c.hit and (not top or level > top.level) then
      top = { level = level, c = c }
    end
  end
  return top and top.c or nil
end

--- A built-in prompt is waiting for its answer (`:confirm`, `:s///c`, `input()`): the keys are Neovim's.
function M.has_prompt(st)
  local c = M.active_cmd(st)
  return (c ~= nil and c.prompt ~= "") or st.prompt_q ~= nil
end

--- A message waits for a key, like Vim's hit-enter prompt: an error, a long or multi-line text, a
--- listing, or several lines that arrived together.
function M.is_modal(st)
  if st.pager_open then
    return false
  end
  for _, m in ipairs(st.msgs) do
    if m.modal then
      return true
    end
  end
  return same_tick_lines(st) > 1
end

--- Neovim itself waits for a key (its hit-enter prompt) and nobody has answered it yet. The key that
--- ends it is Neovim's: it swallows ⏎ and ␣ by itself.
--- @return boolean
function M.hit_waiting(st)
  for _, c in pairs(st.cmds) do
    if c.hit and not c.hit_done then
      return true
    end
  end
  return false
end

--- A hit-enter prompt that is still on screen as far as the events say (answered or not).
--- @return boolean
function M.hit_open(st)
  for _, c in pairs(st.cmds) do
    if c.hit then
      return true
    end
  end
  return false
end

--- The key that is about to be read answers Neovim's hit-enter prompt (if one waits).
--- @return boolean waited whether Neovim itself was waiting
function M.answer_hit(st)
  local waited = M.hit_waiting(st)
  for _, c in pairs(st.cmds) do
    if c.hit then
      c.hit_done = true
    end
  end
  return waited
end

--- Forget what waited for a key. Pure state: the drawing side closes the windows afterwards.
--- @return boolean dismissed
function M.dismiss(st)
  if #st.msgs == 0 then
    return false
  end
  st.msgs = {}
  return true
end

--- A tick ends with every flush: what arrives later is a new message.
function M.end_tick(st)
  st.tick = st.tick + 1
end

-- ── text ──────────────────────────────────────────────────────────────────────

--- Strip `\r`, show raw keycode bytes as `<80>…`, expand tabs. Needs `vim.fn`: scheduled context only.
--- @param text string
--- @return string
function M.clean(text)
  text = text:gsub("\r", "")
  if text:find("\128", 1, true) then
    text = text:gsub("\128[\1-\255][\1-\255]", function(seq)
      local ok, t = pcall(vim.fn.keytrans, seq)
      return ok and t or ""
    end)
  end
  text = text:gsub("\t", "    ")
  return text
end

--- Resolve what needs Neovim: names of highlight groups, cleaned text, exact modal flags, levels.
--- Moves warn messages to `st.toasts`. Scheduled context only.
--- @param st table
--- @param hlname fun(id: integer): string|nil
function M.prepare(st, hlname)
  local keep = {}
  local saw_error = false
  for _, m in ipairs(st.msgs) do
    if not m.resolved then
      local segs = {}
      -- The level comes from the highlight group when the WHOLE message has it (`vim.notify` WARN is
      -- `echomsg` + WarningMsg). A listing that merely names ErrorMsg (`:hi`) stays plain.
      local all_error, all_warn, any = not M.WAIT_KINDS[m.kind], not M.WAIT_KINDS[m.kind], false
      for _, c in ipairs(m.chunks) do
        local name = c[3] and c[3] ~= 0 and hlname(c[3]) or nil
        if (c[2] or "") ~= "" then
          any = true
          all_error = all_error and name ~= nil and M.ERROR_GROUPS[name] == true
          all_warn = all_warn and name ~= nil and M.WARN_GROUPS[name] == true
        end
        segs[#segs + 1] = { text = M.clean(c[2] or ""), hl = name }
      end
      if any and not m.level then
        m.level = all_error and "danger" or all_warn and "warn" or nil
      end
      if m.level then
        -- the level colours these, not the group
        for _, sg in ipairs(segs) do
          if sg.hl and (M.ERROR_GROUPS[sg.hl] or M.WARN_GROUPS[sg.hl]) then
            sg.hl = nil
          end
        end
      end
      m.segs = segs
      local text = {}
      for _, s in ipairs(segs) do
        text[#text + 1] = s.text
      end
      m.text = table.concat(text)
      local wide = vim.fn.strdisplaywidth((m.text:gsub("\n.*$", ""))) > st.env.columns - 1
      m.modal = m.modal or m.level == "danger" or multiline(m.text) or wide
      if m.level == "danger" and not st.rules.error_modal and not M.WAIT_KINDS[m.kind] then
        m.modal = false
      end
      m.resolved = true
    end
    if m.level == "danger" then
      saw_error = true
    end
    if m.level == "warn" and not m.modal then
      st.toasts[#st.toasts + 1] = (m.text:gsub("[\r\n]+$", ""))
    elseif m.level == "danger" and not st.rules.error_modal and not M.WAIT_KINDS[m.kind] then
      -- rules.error_modal = false: the error goes by like a warning, in the danger colours
      st.danger_toasts[#st.danger_toasts + 1] = (m.text:gsub("[\r\n]+$", ""))
    else
      keep[#keep + 1] = m
    end
  end
  if saw_error then
    -- `/zzz` echoes the pattern and then fails: the error is the message
    keep = vim.tbl_filter(function(m)
      return m.key ~= "search"
    end, keep)
  end
  st.msgs = keep
end

-- ── layout ────────────────────────────────────────────────────────────────────

local dw = function(s)
  if not s:find "[\128-\255]" then
    return #s
  end
  return vim.fn.strdisplaywidth(s)
end
M.dw = dw

--- Rows of segments `{ text, hl }` from messages: one list per line, `\n` splits.
--- @param msgs table[]
--- @return table[][] rows
function M.rows_of(msgs)
  local rows, row = {}, {}
  local started = false
  local function newline()
    rows[#rows + 1] = row
    row = {}
  end
  for _, m in ipairs(msgs) do
    if started and #row > 0 then
      newline()
    end
    started = true
    for _, s in ipairs(m.segs or { { text = m.text or m.raw } }) do
      -- split on "\n" by hand: `vim.split` makes a table and two closures for every segment, and a `:hi`
      -- listing is thousands of them
      local text, pos, first = s.text, 1, true
      while true do
        local nl = text:find("\n", pos, true)
        local p = nl and text:sub(pos, nl - 1) or (pos == 1 and text or text:sub(pos))
        if not first then
          newline()
        end
        first = false
        if p ~= "" then
          row[#row + 1] = { text = p, hl = s.hl }
        end
        if not nl then
          break
        end
        pos = nl + 1
      end
    end
  end
  if #row > 0 or #rows == 0 then
    newline()
  end
  -- a trailing empty row from a final newline is not a line
  while #rows > 1 and #rows[#rows] == 0 do
    rows[#rows] = nil
  end
  return rows
end

--- Characters of a string as a list (UTF-8 aware).
local function chars(s)
  if not s:find "[\128-\255]" then
    local t = {}
    for i = 1, #s do
      t[i] = s:sub(i, i)
    end
    return t
  end
  return vim.fn.split(s, "\\zs")
end

--- Break rows of segments to `width` cells: at the last space when there is one, else at the edge.
--- @param rows table[][]
--- @param width integer
--- @return table[][]
function M.wrap(rows, width)
  local out = {}
  for _, row in ipairs(rows) do
    -- A row that fits `width` never breaks: its segments are only joined where the colour stays. The
    -- cell-by-cell walk below makes three tables a character, which on a `:hi` listing was 8 MB of
    -- garbage in Neovim's heap. ASCII is a cell a byte (as `dw` counts it); other text is measured.
    local fits = 0
    for _, s in ipairs(row) do
      if not s.text:find "[\128-\255]" then
        fits = fits + #s.text
      elseif s.text:find "%c" then
        fits = math.huge -- measured one cell at a time below
      else
        fits = fits + dw(s.text)
      end
    end
    if fits <= width then
      local line, last = {}, nil
      for _, s in ipairs(row) do
        if s.text ~= "" then
          if last and last.hl == s.hl then
            last.text = last.text .. s.text
          else
            last = { text = s.text, hl = s.hl }
            line[#line + 1] = last
          end
        end
      end
      out[#out + 1] = line
      goto continue
    end
    local cells = {}
    for _, s in ipairs(row) do
      for _, ch in ipairs(chars(s.text)) do
        cells[#cells + 1] = { ch = ch, hl = s.hl, w = dw(ch) }
      end
    end
    local function emit(from, to)
      local line, last = {}, nil
      for i = from, to do
        local c = cells[i]
        if last and last.hl == c.hl then
          last.text = last.text .. c.ch
        else
          last = { text = c.ch, hl = c.hl }
          line[#line + 1] = last
        end
      end
      out[#out + 1] = line
    end
    if #cells == 0 then
      out[#out + 1] = {}
    end
    local start, i, w, brk = 1, 1, 0, nil
    while i <= #cells do
      local c = cells[i]
      if c.ch == " " then
        brk = i
      end
      if w + c.w > width and i > start then
        if brk and brk >= start and brk < i then
          emit(start, brk - 1)
          start, i = brk + 1, brk + 1
        else
          emit(start, i - 1)
          start = i
        end
        w, brk = 0, nil
        for j = start, i - 1 do
          w = w + cells[j].w
        end
      else
        w = w + c.w
        i = i + 1
      end
    end
    if start <= #cells then
      emit(start, #cells)
    end
    ::continue::
  end
  return out
end

--- The width in cells of the widest row, what `flatten` reports as `width` without building its lines.
--- @param rows table[][]
--- @return integer
function M.width_of(rows)
  local width = 0
  for _, row in ipairs(rows) do
    local n, ascii = 0, true
    for _, s in ipairs(row) do
      n = n + #s.text
      if ascii and s.text:find "[\128-\255]" then
        ascii = false
      end
    end
    if not ascii then
      local parts = {}
      for i, s in ipairs(row) do
        parts[i] = s.text
      end
      n = dw(table.concat(parts))
    end
    if n > width then
      width = n
    end
  end
  return width
end

--- Lines and byte spans from rows of segments.
--- @param rows table[][]
--- @param base integer|nil row of the first line
--- @return string[] lines, table[] spans, integer width
function M.flatten(rows, base)
  local lines, spans, width = {}, {}, 0
  base = base or 0
  for i, row in ipairs(rows) do
    local col, parts = 0, {}
    for _, s in ipairs(row) do
      parts[#parts + 1] = s.text
      if s.hl and #s.text > 0 then
        spans[#spans + 1] = { row = base + i - 1, col_start = col, col_end = col + #s.text, hl = s.hl }
      end
      col = col + #s.text
    end
    local line = table.concat(parts)
    lines[i] = line
    width = math.max(width, dw(line))
  end
  return lines, spans, width
end

--- The lowest row (exclusive) a bottom-anchored window may reach, and the row of the one-line area.
--- @param env OpenTUIMsgEnv
--- @return integer edge, integer line_row
function M.bottom(env)
  if env.cmdheight >= 1 then
    return env.lines - env.cmdheight, env.lines - env.cmdheight
  end
  local ls = env.laststatus > 0 and 1 or 0
  return env.lines - ls, env.lines - ls - 1
end

--- The lowest row (exclusive) a float (prompt or modal) may reach: Neovim's own prompt is drawn in the message
--- area, below the statusline, so the float stays above that row too.
--- @param env OpenTUIMsgEnv
--- @return integer
function M.prompt_edge(env)
  local edge = M.bottom(env)
  if env.cmdheight < 1 then
    return edge -- no message row: `bottom` already stops at the statusline
  end
  local status = env.statusline
  if status == nil then
    status = env.laststatus >= 2
  end
  return status and edge - 1 or edge
end

--- Cells the footer legend of `entries` needs.
--- @param entries { key: string, desc: string }[]
--- @return integer
function M.legend_width(entries)
  if #entries == 0 then
    return 0
  end
  local _, w = require("popup.legend").footer(entries, { key_hl = "OpenTUILegendKey", desc_hl = "OpenTUILegendDesc" })
  return w + 1
end

--- Choices of a built-in prompt, from the text Neovim sends: `[Y]es, (N)o, (C)ancel`,
--- `[O]K, (L)oad File, Load File (a)nd Options`, `(y)es/(n)o/(a)ll/(q)uit/(l)ast/scroll up(^E)/down(^Y)`,
--- `&Yes`. A label is its phrase with the marker taken out. `short` keeps the first word only.
--- @param prompt string
--- @param short boolean|nil
--- @return { key: string, desc: string }[]
function M.choices(prompt, short)
  local out, seen = {}, {}
  local function add(key, desc)
    desc = vim.trim(desc):lower()
    if short then
      desc = desc:match "^%S+" or desc
    end
    if key ~= "" and not seen[key] then
      seen[key] = true
      out[#out + 1] = { key = key, desc = desc }
    end
  end
  local body = prompt:gsub("%s*:%s*$", "")
  for seg in (body .. ","):gmatch "%s*([^,/]-)%s*[,/]" do
    local ctrl = seg:match "%((%^%a)%)"
    if ctrl then
      add(ctrl, ctrl == "^E" and "scroll up" or ctrl == "^Y" and "scroll down" or "key")
    else
      local key = seg:match "%[(%a)%]" or seg:match "%((%a)%)" or seg:match "&(%a)"
      if key then
        local label = seg:gsub("%[(%a)%]", "%1"):gsub("%((%a)%)", "%1"):gsub("&(%a)", "%1")
        -- "replace with XX? yes": the question is not part of the choice
        label = label:match ".*[?:]%s+(.*)$" or label
        add(key, label)
      end
    end
  end
  return out
end

local function cmd_prefix(c)
  if c.prompt ~= "" then
    return c.prompt
  end
  return c.firstc
end

--- The one cmdline row: text, cursor column and spans.
--- @param c table
--- @param columns integer
--- @return string text, integer cursor_col byte column of the cursor cell, string cursor_ch the character under it
function M.cmdline_text(c, columns)
  local prefix = cmd_prefix(c) .. string.rep(" ", c.indent or 0)
  local body = c.text
  local pos = math.min(c.pos or #body, #body)
  local before, after = body:sub(1, pos), body:sub(pos + 1)
  if c.special then
    -- a pending `<C-v>` shows `^` at the cursor
    before = before .. c.special.ch
    pos = pos + #c.special.ch
  end
  local cur_ch = after ~= "" and chars(after)[1] or " "
  local line = prefix .. before .. (after ~= "" and after or " ")
  local cursor = #prefix + #before
  -- longer than the row: drop leading cells until the cursor shows
  local total = dw(line)
  if total > columns then
    local cs = chars(line)
    local drop, w = 0, total
    local cur_w = dw(prefix .. before)
    while w > columns and drop < #cs and dw(table.concat(cs, "", 1, drop)) < cur_w do
      drop = drop + 1
      w = dw(table.concat(cs, "", drop + 1))
    end
    line = table.concat(cs, "", drop + 1)
    cursor = cursor - #table.concat(cs, "", 1, drop)
  end
  return line, cursor, cur_ch
end

--- The command line wrapped over rows of `columns` cells, as Vim does: the rows and where the
--- cursor is (row 0-based, byte column in that row, byte length of the cell).
--- @param c table
--- @param columns integer
--- @return string[] lines, { row: integer, col: integer, len: integer } cursor
function M.cmdline_rows(c, columns)
  local prefix = cmd_prefix(c) .. string.rep(" ", c.indent or 0)
  local body = c.text
  local pos = math.min(c.pos or #body, #body)
  local before, after = body:sub(1, pos), body:sub(pos + 1)
  if c.special then
    before = before .. c.special.ch
  end
  local line = prefix .. before .. after
  local at = #prefix + #before
  local rows, row, w, rowbytes, b = {}, {}, 0, 0, 0
  local cur
  for _, ch in ipairs(chars(line)) do
    local cw = dw(ch)
    if w + cw > columns and #row > 0 then
      rows[#rows + 1] = table.concat(row)
      row, w, rowbytes = {}, 0, 0
    end
    if b == at then
      cur = { row = #rows, col = rowbytes, len = #ch }
    end
    row[#row + 1] = ch
    w, rowbytes, b = w + cw, rowbytes + #ch, b + #ch
  end
  if not cur then
    -- the cursor is after the last character: it needs a cell of its own
    if w + 1 > columns then
      rows[#rows + 1] = table.concat(row)
      row, rowbytes = {}, 0
    end
    cur = { row = #rows, col = rowbytes, len = 1 }
    row[#row + 1] = " "
  end
  rows[#rows + 1] = table.concat(row)
  return rows, cur
end

--- Layers: name -> { lines, spans, rect, level, title, footer_entries, focusable, border, cursor }.
--- Pure given the state (already prepared).
--- @param st table
--- @return table<string, table> layers
--- @return table|nil pager request when the text does not fit the modal
function M.layers(st)
  local env = st.env
  local layers = {}
  local pager
  local bedge, line_row = M.bottom(env)
  local edge = M.prompt_edge(env)
  local maxw = math.max(1, env.columns - 2)
  local max_h = math.max(1, bedge - 3)

  local cmd = M.active_cmd(st)
  local prompting = M.has_prompt(st)

  -- ── error / long text: the modal ──
  local modal = {}
  for _, m in ipairs(st.msgs) do
    if m.modal then
      modal = st.msgs
      break
    end
  end
  local plain_many = #modal == 0 and same_tick_lines(st) > 1
  if plain_many then
    modal = st.msgs
  end
  if #modal > 0 then
    local level = "plain"
    for _, m in ipairs(modal) do
      if m.level == "danger" then
        level = "danger"
      end
    end
    local rows = M.rows_of(modal)
    local legend_w = M.legend_width(M.LEGEND_MODAL)
    local want = M.width_of(rows)
    local width = math.min(maxw, math.max(want, legend_w, 12))
    -- more rows than fit even unwrapped: no need to wrap them to know
    local wrapped = #rows > max_h and rows or M.wrap(rows, width)
    if #wrapped > max_h then
      pager = { title = level == "danger" and "Error" or "Messages", level = level, rows = rows }
    else
      local lines, spans, w = M.flatten(wrapped)
      -- wider than the screen: the whole width, wrapped; otherwise as wide as the text
      width = want > maxw and maxw or math.min(maxw, math.max(w, legend_w, 12))
      local outer_h = #lines + 2
      layers.modal = {
        lines = lines,
        spans = spans,
        level = level,
        title = level == "danger" and "Error" or "Message",
        legend = M.LEGEND_MODAL,
        border = true,
        focusable = false,
        zindex = 250,
        rect = {
          row = math.max(0, edge - outer_h),
          col = math.max(0, math.floor((env.columns - width - 2) / 2)),
          width = width,
          height = #lines,
        },
      }
    end
  end

  -- ── a built-in prompt: display only, never takes focus ──
  if prompting then
    local lines, spans = {}, {}
    local choices, cursor_col
    if st.prompt_q then
      for _, l in ipairs(vim.split((M.clean(st.prompt_q.raw):gsub("\n+$", "")), "\n", { plain = true })) do
        lines[#lines + 1] = l
      end
    end
    local text, cur_col, cur_ch
    if cmd and cmd.prompt ~= "" then
      text, cur_col, cur_ch = M.cmdline_text(cmd, 10 ^ 6)
      lines[#lines + 1] = text
      cursor_col = cur_col
      choices = M.choices(cmd.prompt)
      if M.legend_width(choices) > maxw then
        choices = M.choices(cmd.prompt, true)
      end
    end
    local is_input = not st.prompt_q and (not choices or #choices == 0)
    if not choices or #choices == 0 then
      choices = cmd and { { key = "⏎", desc = "accept" }, { key = "Esc", desc = "cancel" } } or {}
    end
    local width = 12
    for _, l in ipairs(lines) do
      width = math.max(width, dw(l))
    end
    local legend_w = M.legend_width(choices)
    width = math.min(maxw, math.max(width, legend_w))
    local rows = {}
    for _, l in ipairs(lines) do
      rows[#rows + 1] = { { text = l } }
    end
    local wrapped = M.wrap(rows, width)
    local out_lines = M.flatten(wrapped)
    if #out_lines > max_h then
      out_lines = vim.list_slice(out_lines, #out_lines - max_h + 1)
    end
    -- the cursor sits on the last line, wrapped lines or not
    local outer_h = #out_lines + 2
    local crow = #out_lines - 1
    local ccol = cursor_col or 0
    if cmd and #wrapped > #rows then
      -- the prompt line wrapped: put the cursor at the end of the text
      ccol = #out_lines[#out_lines]
    end
    -- the cursor cell must exist: a wrap at a space leaves the last line without its trailing blank
    local cur = cmd and { row = crow, col = math.min(ccol, #out_lines[#out_lines]), len = #(cur_ch or " ") } or nil
    if cur and cur.col + cur.len > #out_lines[#out_lines] then
      out_lines[#out_lines] = out_lines[#out_lines] .. string.rep(" ", cur.col + cur.len - #out_lines[#out_lines])
    end
    layers.prompt = {
      lines = out_lines,
      spans = spans,
      level = "plain",
      title = is_input and "Input" or "Confirm",
      legend = choices,
      border = true,
      focusable = false,
      zindex = 260,
      cursor = cur,
      rect = {
        row = math.max(0, edge - outer_h),
        col = math.max(0, math.floor((env.columns - width - 2) / 2)),
        width = width,
        height = #out_lines,
      },
    }
    if not st.rules.dialog_takeover then
      -- rules.dialog_takeover = false: not a dialog. The question and the prompt are the plain lines at the
      -- bottom, as Neovim's own cmdline draws them; its keys are still Neovim's.
      layers.prompt.title, layers.prompt.legend, layers.prompt.border = nil, nil, false
      layers.prompt.zindex = 270
      layers.prompt.rect = {
        row = math.max(0, line_row - (#out_lines - 1)),
        col = 0,
        width = env.columns,
        height = #out_lines,
      }
    end
  elseif cmd then
    -- ── the command line: `:`, `/`, `?`, `=` ──
    local rows, cur = M.cmdline_rows(cmd, env.columns)
    local h = math.min(#rows, max_h)
    local first = math.max(1, math.min(#rows - h + 1, cur.row + 1 - h + 1))
    local shown = vim.list_slice(rows, first, first + h - 1)
    cur.row = cur.row - (first - 1)
    local top = line_row - (h - 1)
    layers.cmdline = {
      lines = shown,
      spans = {},
      border = false,
      focusable = false,
      zindex = 270,
      cursor = cur,
      rect = { row = math.max(0, top), col = 0, width = env.columns, height = h },
    }
    if st.wild and st.wild ~= "" then
      -- the completion list (`wildmode=list`, `<C-d>`) sits above the command line
      local wrows = M.wrap({ { { text = M.clean(st.wild):gsub("%s+$", "") } } }, env.columns)
      local wl = M.flatten(wrows)
      local wh = math.min(#wl, math.max(1, max_h - h))
      wl = vim.list_slice(wl, 1, wh)
      layers.wildlist = {
        lines = wl,
        spans = {},
        border = false,
        focusable = false,
        zindex = 268,
        rect = { row = math.max(0, top - wh), col = 0, width = env.columns, height = wh },
      }
      top = top - wh
    end
    if st.block and #st.block > 0 then
      local bl = {}
      for _, l in ipairs(st.block) do
        bl[#bl + 1] = l
      end
      local bh = math.min(#bl, max_h)
      bl = vim.list_slice(bl, #bl - bh + 1)
      layers.cmdblock = {
        lines = bl,
        spans = {},
        border = false,
        focusable = false,
        zindex = 269,
        rect = { row = math.max(0, top - bh), col = 0, width = env.columns, height = bh },
      }
    end
  end

  -- ── the one-line message area ──
  local plain = {}
  if #modal == 0 and not cmd then
    plain = st.msgs
  end
  if #plain == 1 then
    local rows = M.rows_of(plain)
    local lines, spans, w = M.flatten(rows[1] and { rows[1] } or { {} })
    layers.msg = {
      lines = lines,
      spans = spans,
      border = false,
      focusable = false,
      zindex = 240,
      rect = { row = line_row, col = 0, width = math.min(math.max(w, 1), env.columns), height = 1 },
    }
  end

  -- ── showmode, showcmd and ruler ──
  if not cmd and not prompting and not layers.msg and st.mode ~= "" then
    local t = M.clean(st.mode)
    layers.mode = {
      lines = { t },
      spans = {},
      border = false,
      focusable = false,
      hl = "ModeMsg",
      zindex = 240,
      rect = { row = line_row, col = 0, width = math.min(dw(t), env.columns), height = 1 },
    }
  end
  local right = {}
  if st.ruler ~= "" then
    right[#right + 1] = M.clean(st.ruler)
  end
  if st.showcmd ~= "" then
    right[#right + 1] = M.clean(st.showcmd)
  end
  if #right > 0 and not cmd and not prompting then
    local t = table.concat(right, "  ")
    local w = dw(t)
    local msg_w = layers.msg and layers.msg.rect.width or 0
    if msg_w + w + 1 <= env.columns then
      layers.right = {
        lines = { t },
        spans = {},
        border = false,
        focusable = false,
        zindex = 241,
        rect = { row = line_row, col = math.max(0, env.columns - w - 1), width = w, height = 1 },
      }
    end
  end
  return layers, pager
end

return M
