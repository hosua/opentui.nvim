--- `ui.toast` and `ui.notice`: messages that need no host process, so they are thin wrappers over
--- popup.nvim's `float.toast` (goes by on its own) and `float.note` (stays until you move).
--- The level picks the border colour and the glyph by meaning: plain, info, warn, danger, ok (and
--- `error`, an alias of danger); see opentui.levels.
---
--- Both stay Lua floats and start no process. With `timeout_ms = false`, `dismiss_on`, `focusable = true`
--- or `keys` they are drawn by opentui's own float (`popup.float.open`), which can stay until an event,
--- take keys and show a legend; without them they are popup.nvim's toast and note as before.
local levels = require "opentui.levels"

local M = {}

M.TOAST_MS = 2500

--- Where a toast may go. popup.nvim places `center` and `bottom_right`; `top_right` is popup's
--- centre placement moved here, because popup.nvim has no such position.
M.POSITIONS = { "center", "top_right", "bottom_right" }

--- Open toasts of the corners, oldest first, so a second one lands under (top) or over (bottom)
--- the first instead of on it. Closed ones leave and the rest slide into the gap.
--- @type table<string, integer[]>
local stacks = { top_right = {}, bottom_right = {} }

local GAP = 0

--- What `layout` knows of an open toast: its outer size (read once, a toast is never resized) and where it
--- was put last. Reading and writing every window of the corner on every new toast made 60 KB of garbage
--- for each toast of a burst; now only a window whose place changed is written.
--- @type table<integer, { w: integer, h: integer, row: integer|nil, col: integer|nil }>
local placed = {}
--- The screen `placed` was computed for: a resize puts every toast in a new place.
local screen = { lines = 0, columns = 0 }

local function size_of(w)
  local p = placed[w]
  if not p then
    local cfg = vim.api.nvim_win_get_config(w)
    p = { w = cfg.width + 2, h = cfg.height + 2 }
    placed[w] = p
  end
  return p
end

--- Put every open toast of `position` in its corner, newest farthest from the corner.
--- @param position "top_right"|"bottom_right"
local function layout(position, leaving)
  if screen.lines ~= vim.o.lines or screen.columns ~= vim.o.columns then
    screen.lines, screen.columns = vim.o.lines, vim.o.columns
    for _, p in pairs(placed) do
      p.row, p.col = nil, nil
    end
  end
  local live = {}
  for _, w in ipairs(stacks[position]) do
    if w ~= leaving and vim.api.nvim_win_is_valid(w) then
      live[#live + 1] = w
    else
      placed[w] = nil
    end
  end
  -- Only what fits on the screen stays: the oldest toasts go first (the newest is never dropped).
  local room = vim.o.lines - 3
  local total = 0
  for _, w in ipairs(live) do
    total = total + size_of(w).h + GAP
  end
  stacks[position] = live
  while #live > 1 and total > room do
    local oldest = table.remove(live, 1)
    total = total - size_of(oldest).h - GAP
    placed[oldest] = nil
    pcall(vim.api.nvim_win_close, oldest, true)
  end
  local used = 0
  for _, w in ipairs(live) do
    local p = size_of(w)
    local row
    if position == "top_right" then
      -- under the tabline when there is one
      local tabline = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)) and 1
        or 0
      row = tabline + used
    else
      -- over the status line and the command line, as popup.nvim's own bottom_right
      row = vim.o.lines - p.h - 2 - used
    end
    row = math.max(0, row)
    local col = math.max(0, vim.o.columns - p.w - 1)
    if p.row ~= row or p.col ~= col then
      p.row, p.col = row, col
      pcall(vim.api.nvim_win_set_config, w, { relative = "editor", row = row, col = col })
    end
    used = used + p.h + GAP
  end
end

--- Join a toast to its corner's stack; it leaves when its window is gone.
--- @param win integer
--- @param position "top_right"|"bottom_right"
local function stack(win, position)
  table.insert(stacks[position], win)
  layout(position)
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function(args)
      -- at once: the closing window may still be listed, so it is named
      layout(position, tonumber(args.match))
    end,
  })
end

--- The open toasts of a corner, oldest first (for tests).
--- @param position "top_right"|"bottom_right"
--- @return integer[]
function M.stacked(position)
  layout(position)
  return vim.deepcopy(stacks[position])
end

local function fail(path, msg)
  error(("%s: %s"):format(path, msg), 3)
end

--- @param lines string|string[]
--- @return string[]
local function lines_of(lines)
  if type(lines) == "string" then
    lines = vim.split(lines, "\n", { plain = true })
  end
  if type(lines) ~= "table" or (next(lines) ~= nil and not vim.islist(lines)) or #lines == 0 then
    fail("lines", "expected a string or a non-empty list of strings, got " .. vim.inspect(lines))
  end
  for i, l in ipairs(lines) do
    if type(l) ~= "string" then
      fail(("lines[%d]"):format(i), "expected string, got " .. type(l))
    end
  end
  return lines
end

M.POLL_MS = 200

--- The trigger tables of a `dismiss_on` value, validated: `{ event = "User CapsLockOff" }`,
--- `{ event = "CursorMoved", pattern = "…" }`, a list of those, or a function (polled).
--- @param v any
--- @param path string
--- @return { event: string, pattern: string|nil }[]|nil triggers, function|nil predicate
function M.normalize_dismiss_on(v, path)
  if v == nil then
    return nil, nil
  end
  if type(v) == "function" then
    return nil, v
  end
  if type(v) ~= "table" then
    error(("%s: expected a table, a list of tables or a function, got %s"):format(path, type(v)), 0)
  end
  local list = vim.islist(v) and #v > 0 and v or { v }
  local out = {}
  for i, t in ipairs(list) do
    local p = list == v and ("%s[%d]"):format(path, i) or path
    if type(t) ~= "table" then
      error(("%s: expected a table with an event, got %s"):format(p, type(t)), 0)
    end
    for k in pairs(t) do
      if k ~= "event" and k ~= "pattern" then
        error(("%s.%s: unknown field"):format(p, tostring(k)), 0)
      end
    end
    if type(t.event) ~= "string" or vim.trim(t.event) == "" then
      error(("%s.event: expected a non-empty string, got %s"):format(p, vim.inspect(t.event)), 0)
    end
    if t.pattern ~= nil and (type(t.pattern) ~= "string" or t.pattern == "") then
      error(("%s.pattern: expected a non-empty string, got %s"):format(p, vim.inspect(t.pattern)), 0)
    end
    -- "User CapsLockOff" is the event User with the pattern CapsLockOff
    local event, rest = vim.trim(t.event):match "^(%S+)%s+(.+)$"
    out[i] = { event = event or vim.trim(t.event), pattern = t.pattern or rest }
    if vim.fn.exists("##" .. out[i].event) ~= 1 then
      error(("%s.event: expected an autocommand event name, got %s"):format(p, vim.inspect(t.event)), 0)
    end
  end
  return out, nil
end

--- The options of a toast or a notice, checked. Raises with the field path.
--- @param opts table|nil
--- @param allowed table<string, boolean>
--- @return table opts the options (never nil)
--- @return string|nil level the canonical level, nil when none was given
local function check_opts(opts, allowed)
  if opts == nil then
    return {}, nil
  end
  if type(opts) ~= "table" then
    fail("opts", "expected a table, got " .. type(opts))
  end
  for k in pairs(opts) do
    if not allowed[k] then
      fail("opts." .. tostring(k), "unknown field")
    end
  end
  local ok, level = pcall(levels.check, opts.level, "opts.level")
  if not ok then
    error(level, 0)
  end
  if opts.on_close ~= nil and type(opts.on_close) ~= "function" then
    fail("opts.on_close", "expected function, got " .. type(opts.on_close))
  end
  if opts.on_action ~= nil and type(opts.on_action) ~= "function" then
    fail("opts.on_action", "expected function, got " .. type(opts.on_action))
  end
  if opts.title ~= nil and type(opts.title) ~= "string" then
    fail("opts.title", "expected string, got " .. type(opts.title))
  end
  if
    opts.timeout_ms ~= nil
    and opts.timeout_ms ~= false
    and (type(opts.timeout_ms) ~= "number" or opts.timeout_ms <= 0)
  then
    fail("opts.timeout_ms", "expected a number > 0 or false, got " .. vim.inspect(opts.timeout_ms))
  end
  if opts.focusable ~= nil and type(opts.focusable) ~= "boolean" then
    fail("opts.focusable", "expected boolean, got " .. type(opts.focusable))
  end
  if opts.poll_ms ~= nil and (type(opts.poll_ms) ~= "number" or opts.poll_ms < 20) then
    fail("opts.poll_ms", "expected a number >= 20, got " .. vim.inspect(opts.poll_ms))
  end
  if opts.close_on_activity ~= nil and type(opts.close_on_activity) ~= "boolean" then
    fail("opts.close_on_activity", "expected boolean, got " .. vim.inspect(opts.close_on_activity))
  end
  if opts.position ~= nil and not vim.tbl_contains(M.POSITIONS, opts.position) then
    fail(
      "opts.position",
      ('expected "center", "top_right" or "bottom_right", got %s'):format(vim.inspect(opts.position))
    )
  end
  local ok2, err = pcall(M.normalize_dismiss_on, opts.dismiss_on, "opts.dismiss_on")
  if not ok2 then
    error(err, 0)
  end
  if opts.poll_ms ~= nil and type(opts.dismiss_on) ~= "function" then
    fail("opts.poll_ms", "only for a dismiss_on function")
  end
  local ok3, nk = pcall(require("opentui.modal_keys").normalize, opts.keys, "opts.keys", { kind = "notice" })
  if not ok3 then
    error(nk, 0)
  end
  if #nk > 0 and opts.focusable ~= true then
    fail("opts.keys", "keys need focusable = true (a window that cannot take the cursor cannot take keys)")
  end
  if opts.on_action ~= nil and #nk == 0 then
    fail("opts.on_action", "only with opts.keys")
  end
  return opts, level
end

--- What a closing modal reports: the reason it was given, else "quit".
--- Runs `on_close(reason)` once, however the window went (its own close, a timeout, `:only`).
--- @param win integer
--- @param m table the modal's state `{ reason, cleanup }`
--- @param fn fun(reason: string)|nil
local function watch(win, m, fn)
  local called = false
  --- Idempotent: the window's WinClosed and `h.close` both call it (Neovim delays WinClosed for a
  --- window closed from inside an autocommand, and the timers must stop and `on_close` run at once).
  function m.finish()
    if called then
      return
    end
    called = true
    m.closed = true
    -- popup.nvim's own toast timer cannot name itself: a close at or after the deadline is the clock
    if not m.reason and m.deadline and vim.uv.now() >= m.deadline - 5 then
      m.reason = "timeout"
    end
    for _, c in ipairs(m.cleanup) do
      pcall(c)
    end
    m.cleanup = {}
    if fn then
      local ok, err = pcall(fn, m.reason or "quit")
      if not ok then
        vim.schedule(function()
          vim.notify("opentui: on_close failed: " .. tostring(err), vim.log.levels.ERROR)
        end)
      end
    end
  end
  -- One group per window, deleted when it finishes: an `once` autocommand goes only when its event
  -- fires, so toasts that time out while the cursor rests would pile up five of them each.
  local group = vim.api.nvim_create_augroup("opentui_watch_" .. win, { clear = true })
  m.cleanup[#m.cleanup + 1] = function()
    pcall(vim.api.nvim_del_augroup_by_id, group)
  end
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    pattern = tostring(win),
    once = true,
    callback = m.finish,
  })
  -- popup.nvim closes its toast and note from inside an autocommand of these events, and Neovim does
  -- not always deliver WinClosed for a window closed that way: look again once the event is over
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertEnter", "BufLeave", "WinScrolled" }, {
    group = group,
    once = true,
    callback = function()
      vim.schedule(function()
        if not vim.api.nvim_win_is_valid(win) then
          m.finish()
        end
      end)
    end,
  })
end

--- The handle of a modal: `close` takes a reason and works as `h:close()` or `h.close()`.
--- @param win integer
--- @param buf integer|nil
--- @param m table
--- @return table
local function handle(win, buf, m)
  local h = { win = win, buf = buf }
  h.is_open = function()
    return vim.api.nvim_win_is_valid(win)
  end
  h.close = function(a, b)
    local reason = a
    if type(a) == "table" then
      reason = b
    end
    if vim.api.nvim_win_is_valid(win) then
      m.reason = m.reason or reason or "quit"
      if not pcall(vim.api.nvim_win_close, win, true) and vim.api.nvim_win_is_valid(win) then
        -- not now (textlock under TextYankPost, an autocommand that forbids it): once the current
        -- call is over. `on_close` waits until the window is really gone.
        if not m.retrying then
          m.retrying = true
          vim.schedule(function()
            m.retrying = false
            if vim.api.nvim_win_is_valid(win) then
              pcall(vim.api.nvim_win_close, win, true)
            end
            if m.finish then
              m.finish()
            end
          end)
        end
        return
      end
    end
    if m.finish then
      m.finish()
    end
  end
  return h
end

--- Close the modal when a trigger of `dismiss_on` fires: an autocommand event, or a predicate
--- polled every `poll_ms`. Everything it starts is stopped when the window is gone.
--- @param m table
--- @param h table
--- @param triggers table[]|nil
--- @param predicate function|nil
--- @param poll_ms integer|nil
local function dismiss_on(m, h, triggers, predicate, poll_ms)
  if triggers then
    local group = vim.api.nvim_create_augroup("opentui_modal_" .. h.win, { clear = true })
    m.cleanup[#m.cleanup + 1] = function()
      pcall(vim.api.nvim_del_augroup_by_id, group)
    end
    for _, t in ipairs(triggers) do
      vim.api.nvim_create_autocmd(t.event, {
        group = group,
        pattern = t.pattern,
        callback = function()
          -- under textlock (TextYankPost …) h.close retries once the event is over
          h.close "event"
        end,
      })
    end
  end
  if predicate then
    local timer = assert(vim.uv.new_timer())
    m.cleanup[#m.cleanup + 1] = function()
      if not timer:is_closing() then
        timer:stop()
        timer:close()
      end
    end
    timer:start(
      poll_ms or M.POLL_MS,
      poll_ms or M.POLL_MS,
      vim.schedule_wrap(function()
        if m.closed or not h.is_open() then
          return
        end
        local ok, res = pcall(predicate)
        if not ok then
          vim.notify("opentui: dismiss_on failed: " .. tostring(res), vim.log.levels.ERROR)
          h.close "error"
        elseif res then
          h.close "event"
        end
      end)
    )
  end
end

--- A timer that closes the modal after `ms`.
local function timeout(m, h, ms)
  local timer = assert(vim.uv.new_timer())
  m.cleanup[#m.cleanup + 1] = function()
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
  end
  timer:start(
    ms,
    0,
    vim.schedule_wrap(function()
      if not m.closed then
        h.close "timeout"
      end
    end)
  )
end

--- The glyph of the level in front of the first line (the legacy floats have no spans).
local function with_icon(lines, level)
  local icon = levels.icon(level)
  if icon == "" then
    return lines
  end
  local out = vim.deepcopy(lines)
  out[1] = icon .. " " .. out[1]
  return out
end

--- Open the float of a modal that takes more than popup.nvim's toast does. Returns the window and
--- buffer; the caller wires the rest.
--- @param lines string[]
--- @param o { level: string|nil, title: string|nil, focusable: boolean, keys: table[], position: string|nil }
local function open_float(lines, o)
  local float = require "popup.float"
  local geometry = require "popup.geometry"
  local style = require "opentui.legend_style"
  -- our groups (the title and legend colours, the level glyph) exist once the theme is resolved
  require("opentui.theme").resolve()
  local text = { "" }
  local icon = levels.icon(o.level)
  for i, line in ipairs(lines) do
    text[#text + 1] = "  " .. (i == 1 and icon ~= "" and (icon .. " ") or "") .. line .. "  "
  end
  text[#text + 1] = ""
  local width = 0
  for _, l in ipairs(text) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  -- the legend of a window that takes keys: its own keys, then how to close it
  local entries
  if o.focusable then
    entries = style.entries(vim.list_extend(require("opentui.modal_keys").entries(o.keys), { { "q", "close" } }))
  end
  local position = style.get().position
  local legend_w = entries and position ~= "none" and style.width(entries) or 0
  local title = o.title and (" " .. o.title .. " ") or nil
  local title_w = title and vim.fn.strdisplaywidth(title) or 0
  if position == "top" then
    -- the title and the legend share one border row
    legend_w = legend_w + title_w
  end
  width = math.max(width, legend_w, title_w + 2)
  local geo = geometry.toast(width, #text, geometry.env(), o.position == "bottom_right" and "bottom_right" or nil)
  local legend_hl = { key_hl = "OpenTUILegendKey", desc_hl = "OpenTUILegendDesc" }
  local t, footer
  if entries then
    t, footer = style.border(
      title,
      entries,
      geo.width,
      { key_hl = legend_hl.key_hl, desc_hl = legend_hl.desc_hl, position = position }
    )
  else
    t = title
  end
  local spans = {}
  if icon ~= "" and levels.text_group(o.level) then
    spans[1] = { row = 1, col_start = 2, col_end = 2 + #icon, hl = levels.text_group(o.level) }
  end
  local f = float.open {
    rect = geo,
    lines = text,
    spans = spans,
    title = t,
    footer = footer,
    footer_pos = "center",
    title_pos = require("opentui.settings").title_pos(),
    enter = o.focusable,
    focusable = o.focusable,
    noautocmd = not o.focusable,
    zindex = 60,
    winhl = "NormalFloat:PopupNormal,FloatBorder:"
      .. levels.border_group(o.level or "info")
      .. ",FloatTitle:"
      .. levels.title_group(o.level),
  }
  return f
end

--- Bind the keys of a focusable modal: `q` and `Esc` close it, `keys` run `on_action(action, ctx)`.
--- A danger key asks first (a `ui.confirm.yn`, default No) unless it says `confirm = false`.
local function bind_keys(buf, h, nkeys, on_action)
  local function map(lhs, fn)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  map("q", function()
    h.close "quit"
  end)
  map("<Esc>", function()
    h.close "quit"
  end)
  for _, k in ipairs(nkeys) do
    map(k.key, function()
      local function run()
        if on_action then
          local ok, err = pcall(on_action, k.action, { handle = h })
          if not ok then
            vim.notify(("opentui: on_action of %q failed: %s"):format(k.action, tostring(err)), vim.log.levels.ERROR)
          end
        end
      end
      if k.danger and k.confirm ~= false and require("opentui.settings").asks_danger() then
        require("opentui.ui").confirm.yn(("%s?"):format(k.desc ~= "" and k.desc or k.action), function(choice)
          if choice == "y" then
            run()
          end
        end, { level = "danger", title = k.desc ~= "" and k.desc or nil })
      else
        run()
      end
    end)
  end
end

--- Whether a toast or notice needs opentui's own float (see the file header).
local function wants_own_float(opts)
  return opts.timeout_ms == false
    or opts.dismiss_on ~= nil
    or opts.focusable == true
    or opts.keys ~= nil
    or opts.title ~= nil
end

local function own_float(kind, lines, opts, level)
  local nkeys = require("opentui.modal_keys").normalize(opts.keys, "opts.keys", { kind = "notice" })
  local triggers, predicate = M.normalize_dismiss_on(opts.dismiss_on, "opts.dismiss_on")
  local focusable = opts.focusable == true
  local f = open_float(lines, {
    level = level,
    title = opts.title,
    focusable = focusable,
    keys = nkeys,
    position = opts.position,
  })
  local m = { cleanup = {}, closed = false }
  local h = handle(f.win, f.buf, m)
  watch(f.win, m, opts.on_close)
  if opts.position == "top_right" or opts.position == "bottom_right" then
    stack(f.win, opts.position)
  end
  if focusable then
    bind_keys(f.buf, h, nkeys, opts.on_action)
  end
  dismiss_on(m, h, triggers, predicate, opts.poll_ms)
  -- a toast with no `timeout_ms` still goes by on its own; `timeout_ms = false` stays; a notice stays
  local ms = opts.timeout_ms
  if ms == nil and kind == "toast" then
    ms = M.TOAST_MS
  end
  if type(ms) == "number" then
    timeout(m, h, ms)
  end
  if opts.close_on_activity == true then
    local group = vim.api.nvim_create_augroup("opentui_activity_" .. f.win, { clear = true })
    m.cleanup[#m.cleanup + 1] = function()
      pcall(vim.api.nvim_del_augroup_by_id, group)
    end
    vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufLeave", "WinScrolled" }, {
      group = group,
      once = true,
      callback = function()
        h.close "quit"
      end,
    })
  end
  return h
end

--- A message that goes by on its own, or stays until an event.
--- `timeout_ms` (default 2500; false: stays until dismissed), `dismiss_on` (an event table, a list
--- of them, or a function polled every `poll_ms`), `focusable` (default false), `keys` (with
--- `focusable = true`), `position`, `close_on_activity`, `level`, `title`, `on_close(reason)`.
--- @param lines string|string[]
--- @param opts table|nil
--- @return { win: integer, buf: integer|nil, close: fun(reason: string|nil), is_open: fun(): boolean }
function M.toast(lines, opts)
  lines = lines_of(lines)
  local level
  opts, level = check_opts(opts, {
    level = true,
    title = true,
    timeout_ms = true,
    position = true,
    close_on_activity = true,
    on_close = true,
    dismiss_on = true,
    poll_ms = true,
    focusable = true,
    keys = true,
    on_action = true,
  })
  if wants_own_float(opts) then
    return own_float("toast", lines, opts, level)
  end
  local m = { cleanup = {}, closed = false }
  local win = require("popup.float").toast(with_icon(lines, level), {
    timeout_ms = opts.timeout_ms or M.TOAST_MS,
    -- popup.nvim knows center and bottom_right; top_right starts as its centre and is moved below
    position = opts.position == "bottom_right" and "bottom_right" or nil,
    -- false: only the timeout closes it (a message that must outlive the cursor moves its own
    -- cause triggers). popup.nvim from b28266f; an older copy ignores the field.
    close_on_activity = opts.close_on_activity,
    winhl = "NormalFloat:PopupNormal,FloatBorder:" .. levels.border_group(level or "info"),
  })
  m.deadline = vim.uv.now() + (opts.timeout_ms or M.TOAST_MS)
  watch(win, m, opts.on_close)
  if opts.position == "top_right" or opts.position == "bottom_right" then
    stack(win, opts.position)
  end
  return handle(win, nil, m)
end

--- The legend of a `wait = true` notice: ⏎ answers it, q and Esc close it. Drawn with the guarded legend
--- groups like every core window, so its colours are checked against the border row.
local function wait_footer()
  local style = require "opentui.legend_style"
  require("opentui.theme").resolve()
  local entries = style.entries { { "enter", "ok" }, { "q/Esc", "close" } }
  local _, footer = style.border(nil, entries, 200, {
    key_hl = "OpenTUILegendKey",
    desc_hl = "OpenTUILegendDesc",
    position = "bottom",
  })
  return footer
end

--- A message to read: it stays until the cursor moves, until ⏎ with `wait = true`, or (with
--- `timeout_ms`, `dismiss_on`, `focusable`, `keys`) as a toast does. `level` colours it by meaning.
--- @param lines string|string[]
--- @param opts table|nil
--- @return table handle `{ win, buf, close, is_open }`; with `wait` it is the popup.confirm float
function M.notice(lines, opts)
  lines = lines_of(lines)
  local level
  opts, level = check_opts(opts, {
    level = true,
    title = true,
    wait = true,
    on_close = true,
    timeout_ms = true,
    position = true,
    close_on_activity = true,
    dismiss_on = true,
    poll_ms = true,
    focusable = true,
    keys = true,
    on_action = true,
  })
  if opts.wait then
    -- A message that must be read: one choice, answered with ⏎, titled in the level's colour.
    local chunks = vim.tbl_map(function(l)
      return { { "  " .. l, nil } }
    end, with_icon(lines, nil))
    local f = require("popup.confirm").open {
      title = levels.titled(opts.title or "Notice", level),
      danger = level == "danger",
      lines = chunks,
      choices = { { key = "o", label = "ok" } },
      menu = true,
      on_choice = function() end,
      -- the legend through the guarded groups, and no C-c (it does nothing anywhere: rule 07)
      footer = wait_footer(),
    }
    pcall(vim.api.nvim_buf_del_keymap, f.buf, "n", "<C-c>")
    if level == "warn" or level == "ok" or level == "info" then
      local wh = vim.wo[f.win].winhighlight
      wh = wh:find("FloatTitle:", 1, true) and wh:gsub("FloatTitle:[%w_]+", "FloatTitle:" .. levels.title_group(level))
        or (wh .. ",FloatTitle:" .. levels.title_group(level))
      vim.wo[f.win].winhighlight = wh
    end
    local m = { cleanup = {}, closed = false }
    watch(f.win, m, opts.on_close)
    local h = handle(f.win, f.buf, m)
    h.close = function(a, b)
      local reason = type(a) == "table" and b or a
      m.reason = m.reason or reason or "quit"
      require("popup.float").close(f)
      m.finish()
    end
    return h
  end
  if wants_own_float(opts) or opts.timeout_ms ~= nil or opts.position ~= nil then
    return own_float("notice", lines, opts, level)
  end
  local m = { cleanup = {}, closed = false }
  local buf, win = require("popup.float").note(with_icon(lines, level), {
    winhl = "NormalFloat:PopupNormal,FloatBorder:" .. levels.border_group(level or "info"),
  })
  watch(win, m, opts.on_close)
  return handle(win, buf, m)
end

return M
