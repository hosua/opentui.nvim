--- The same list spec through popup.list_menu, for when the binary is missing or unbuildable, or
--- `renderer = "popup"`. Content parity, not layout parity: the same sections, rows, row order and
--- plugin keys. popup.list_menu has no folding, marks, search or live patches, so those standard
--- keys are absent here; a patch closes and reopens the menu.
local specs = require "opentui.spec"

local M = {}

local LEVEL = { danger = "error", warn = "warn", ok = "ok", info = "info" }

--- The popup.list_menu spec for a normalised list. Pure.
--- @param norm table
--- @param ctx_of fun(item: table|nil): table builds the callback context for a row
--- @param on_close fun(reason: string)
--- @return table
function M.menu_spec(norm, ctx_of, on_close)
  local groups = {}
  for i, s in ipairs(norm.sections) do
    local items = {}
    if s.rows == "loading" then
      items[1] = { id = "loading", label = "Loading…", hint = nil, level = nil, disabled = true }
    else
      for j, r in ipairs(s.rows) do
        items[j] = vim.tbl_extend("force", r, { mark = r.marked, level = r.hl and LEVEL[r.hl] or nil })
      end
    end
    groups[i] = { title = s.title, items = items, hide_count = s.rows == "loading" or s.hide_count }
  end
  local keys = {}
  for i, k in ipairs(norm.keys) do
    keys[i] = {
      key = k.key,
      desc = k.desc,
      fn = function(item)
        if not norm.on_action then
          return
        end
        local ctx = ctx_of(item)
        if k.danger and k.confirm ~= false then
          local pane = require "opentui.pane"
          local names = pane.marked_names(ctx.marked, function(id)
            return (specs.find_row(norm, id))
          end)
          return pane.confirm_then(norm.renderer, k, ctx.row, function()
            norm.on_action(k.action, ctx)
          end, names)
        end
        norm.on_action(k.action, ctx)
      end,
    }
  end
  return {
    title = norm.title or "opentui",
    header = norm.intro and vim.tbl_map(function(l)
      -- a styled line is plain text here: popup.list_menu does not draw segments
      if type(l) == "table" then
        return table.concat(vim.tbl_map(function(x)
          return x.t
        end, l.segs))
      end
      return l
    end, norm.intro) or nil,
    groups = groups,
    keys = keys,
    border_legend = true,
    select_desc = norm.select_desc or "select",
    on_select = function(item)
      if norm.on_select and item and not item.disabled then
        norm.on_select(item, ctx_of(item))
      end
    end,
    on_dismiss = function()
      on_close "quit"
    end,
  }
end

--- popup.confirm and popup.list_menu both return a float; use the same fitting and
--- positioning rules after they lay it out, without changing their key bindings.
local function set_border(win, title, entries, hl)
  local style = require "opentui.legend_style"
  title = " " .. title .. " "
  local width = vim.api.nvim_win_get_width(win)
  local position = style.get().position
  if position ~= "none" then
    local want = style.width(entries) + (position == "top" and vim.fn.strdisplaywidth(title) or 0)
    want = math.min(want, vim.o.columns - 4)
    if want > width then
      width = want
      vim.api.nvim_win_set_config(win, {
        relative = "editor",
        row = vim.api.nvim_win_get_config(win).row,
        col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
        width = width,
      })
    end
  end
  local t, foot = style.border(title, entries, width, hl)
  vim.api.nvim_win_set_config(
    win,
    { title = t, title_pos = require("opentui.settings").title_pos(), footer = foot or "" }
  )
end

local function open_menu(spec)
  local menu = require "popup.list_menu"
  local settings = require "opentui.settings"
  if not settings.rule "meaning_colors" then
    local plain = menu.HL.label
    spec.hl = { error = plain, warn = plain, ok = plain, info = plain, mark = plain }
  end
  local style = require "opentui.legend_style"
  local legend = style.get()
  -- A popup.nvim that styles its own legend (legend position, separator, icons, title_pos) is asked to;
  -- an older one draws the default and the border is rewritten below.
  local native = menu.LEGEND_OPTIONS == true
  if native then
    spec.legend = { position = legend.position, separator = legend.separator, icons = legend.icons }
    spec.title_pos = require("opentui.settings").title_pos()
  end
  local f = menu.open(spec)
  if not f then
    return nil
  end
  if
    not native
    and (
      legend.position ~= "bottom"
      or not legend.icons
      or legend.separator ~= "  "
      or settings.title_pos() ~= "center"
    )
  then
    -- Consume popup's own footer, including dismiss and plugin keys. Only key chunks are
    -- rewritten; e.g. a description containing the text "Enter" must not become a glyph.
    local entries = {}
    local key
    for _, chunk in ipairs(menu.border_footer(spec)) do
      if chunk[2] == menu.HL.key then
        key = style.key_text(chunk[1], legend.icons)
      elseif key then
        entries[#entries + 1] = { key, vim.trim(chunk[1]) }
        key = nil
      end
    end
    set_border(f.win, spec.title, entries, { key_hl = menu.HL.key, desc_hl = menu.HL.key_desc })
  end
  return f
end

--- Open the list menu. Returns an object with `close(reason)`, `is_open()`, `reopen(norm)`.
--- @param norm table normalised spec (the caller keeps it current)
--- @param handle table the plugin-facing handle, for `ctx.handle`
--- @param on_closed fun(reason: string) called once when the menu is gone
--- @return table|nil
local function open_list(norm, handle, on_closed)
  local state = { closed = false }
  local function ctx_of(item)
    local row, section
    if item then
      row, section = specs.find_row(norm, item.id)
    end
    local marked = {}
    for _, s in ipairs(norm.sections) do
      if s.rows ~= "loading" then
        for _, r in ipairs(s.rows) do
          if r.marked then
            marked[#marked + 1] = r.id
          end
        end
      end
    end
    return {
      row = row,
      section = section and { id = section.id, title = section.title } or nil,
      marked = marked,
      query = "",
      handle = handle,
    }
  end
  local function finish(reason)
    if state.closed then
      return
    end
    state.closed = true
    if state.menu then
      state.menu.close()
    end
    if norm.on_close then
      pcall(norm.on_close, reason)
    end
    on_closed(reason)
  end
  local function show()
    state.menu = open_menu(M.menu_spec(norm, ctx_of, finish))
    return state.menu
  end
  if not show() then
    return nil
  end
  return {
    close = function(reason)
      finish(reason or "quit")
    end,
    is_open = function()
      return not state.closed and state.menu ~= nil and vim.api.nvim_win_is_valid(state.menu.win)
    end,
    --- The spec changed: redraw.
    reopen = function()
      if state.closed then
        return
      end
      state.menu.close()
      show()
    end,
    win = function()
      return state.menu and state.menu.win
    end,
  }
end

--------------------------------------------------------------------------------------------
-- confirm, input and form: the popup.nvim equivalents. A confirm is popup.confirm in menu mode;
-- an input is vim.ui.input (vim.fn.inputsecret for a secret); a form is a popup.list_menu of its
-- fields where ⏎ changes the field under the cursor and <C-s> submits. Same content and same
-- callbacks as the TUI windows, without live validation or the layout.
--------------------------------------------------------------------------------------------

local dialog = require "opentui.dialog"

local function failed(norm, what, err)
  vim.schedule(function()
    vim.notify(("opentui: %s of %q failed: %s"):format(what, norm.id, tostring(err)), vim.log.levels.ERROR)
  end)
end

--- The shared shell of a popup dialog: the close-once logic, `on_close`, the cancel callback.
local function shell(norm, on_closed)
  local state = { closed = false, norm = norm, answered = false }
  function state.finish(reason)
    if state.closed then
      return
    end
    state.closed = true
    if state.teardown then
      state.teardown()
    end
    dialog.cancel(state)
    if norm.on_close then
      pcall(norm.on_close, reason)
    end
    on_closed(reason)
  end
  --- Run a plugin callback of this dialog; a throwing one is a notice.
  function state.call(name, ...)
    local fn = norm[name]
    if fn then
      local ok, err = pcall(fn, ...)
      if not ok then
        failed(norm, name, err)
      end
    end
  end
  return state
end

--- Run the `on_action` of a dialog's `keys` entry; a danger key asks first.
local function run_key(state, norm, k, handle)
  local function run()
    state.call("on_action", k.action, { handle = handle, dialog = norm.kind })
  end
  if k.danger and k.confirm ~= false then
    return require("opentui.pane").confirm_then(norm.renderer, k, nil, run, nil)
  end
  run()
end

local function open_confirm(norm, handle, on_closed)
  local state = shell(norm, on_closed)
  state.handle = handle
  local meaning = require("opentui.settings").rule "meaning_colors"
  local choices, default = {}, 1
  for i, c in ipairs(norm.choices) do
    choices[i] = { key = c.key, label = c.label, value = c.key, danger = meaning and dialog.is_danger(norm, c) }
    if c.default then
      default = i
    end
  end
  local lines = vim.tbl_map(function(l)
    return { { "  " .. l } }
  end, norm.lines)
  local levels = require "opentui.levels"
  local style = require "opentui.legend_style"
  local title = levels.titled(norm.title or "Confirm", norm.level)
  -- The legend is ours, as the TUI's: the choices, the moves, the spec's `keys` and the cancel key,
  -- written per `setup({ legend })`. popup.confirm only lays out the footer it is given.
  local entries = { { "j/k", "move" }, { "⏎", "pick" } }
  for _, c in ipairs(norm.choices) do
    entries[#entries + 1] = { c.key, c.label }
  end
  vim.list_extend(entries, require("opentui.modal_keys").entries(norm.keys))
  entries[#entries + 1] = { "q/Esc", "cancel" }
  local styled = style.entries(entries)
  local legend_hl = { key_hl = "PopupKey", desc_hl = "PopupFooter" }
  local whole = style.chunks(styled, 1000, legend_hl)
  local f = require("popup.confirm").open {
    title = title,
    danger = norm.danger,
    lines = lines,
    choices = choices,
    menu = true,
    default = default,
    footer = whole or { { " ", "PopupFooter" } },
    footer_pos = "center",
    on_choice = function(key)
      if state.closed then
        return
      end
      if key == nil then
        return state.finish "quit"
      end
      state.answered = true
      state.call("on_choice", key)
      state.finish "select"
    end,
  }
  -- popup.confirm only knows `danger`: the other levels colour the title through the window's groups
  -- (with rules.meaning_colors off the danger title follows the same groups, so it is plain too)
  if norm.level and (norm.level ~= "danger" or not meaning) and norm.level ~= "plain" then
    local wh = vim.wo[f.win].winhighlight
    local group = "FloatTitle:" .. levels.title_group(norm.level)
    vim.wo[f.win].winhighlight = wh:find("FloatTitle:", 1, true) and wh:gsub("FloatTitle:[%w_]+", group)
      or (wh .. "," .. group)
  end
  set_border(f.win, title, styled, legend_hl)
  if norm.fold_case then
    -- a capital answers as its lowercase choice (caps lock), unless a choice is that capital
    local own = {}
    for _, c in ipairs(norm.choices) do
      own[c.key] = true
    end
    for _, c in ipairs(norm.choices) do
      local upper = #c.key == 1 and c.key:upper() or nil
      if upper and upper ~= c.key and not own[upper] then
        vim.keymap.set("n", upper, function()
          -- the choice's own mapping on this float (popup.confirm's), run directly
          local map = vim.api.nvim_buf_call(f.buf, function()
            return vim.fn.maparg(c.key, "n", false, true)
          end)
          if map and map.callback then
            map.callback()
          end
        end, { buffer = f.buf, nowait = true, silent = true })
      end
    end
  end
  -- the spec's `keys`: bound on the float, run as on_action
  for _, k in ipairs(norm.keys or {}) do
    vim.keymap.set("n", k.key, function()
      run_key(state, norm, k, state.handle)
    end, { buffer = f.buf, nowait = true, silent = true })
  end
  state.teardown = function()
    require("popup.float").close(f)
  end
  return {
    close = function(reason)
      state.finish(reason or "quit")
    end,
    is_open = function()
      return not state.closed and vim.api.nvim_win_is_valid(f.win)
    end,
    win = function()
      return f.win
    end,
  }
end

--- The completion function the command-line prompt of an input calls (`customlist,v:lua…`).
--- @type fun(text: string): string[]
M.completer = function()
  return {}
end

--- Called by vim.ui.input's `completion = "customlist,v:lua.require'opentui.fallback'.complete_input"`.
--- @param lead string
--- @return string[]
function M.complete_input(lead)
  local ok, res = pcall(M.completer, lead)
  return ok and type(res) == "table" and res or {}
end

--- Reads a secret; "" means cancelled (inputsecret cannot tell the two apart). Tests replace it.
--- @type fun(prompt: string): string
M.secret_input = function(prompt)
  return vim.fn.inputsecret(prompt)
end

local function open_input(norm, handle, on_closed)
  local state = shell(norm, on_closed)
  state.handle = handle
  -- The spec's chord keys work while the prompt is the command line: a cmdline mapping runs the
  -- plugin's on_action once the key press is over (a prompt owned by another UI plugin has none).
  local mapped = {}
  local function unmap()
    for _, lhs in ipairs(mapped) do
      pcall(vim.keymap.del, "c", lhs)
    end
    mapped = {}
  end
  local function map_keys()
    unmap()
    for _, k in ipairs(norm.keys or {}) do
      vim.keymap.set("c", k.key, function()
        vim.schedule(function()
          if not state.closed then
            run_key(state, norm, k, state.handle)
          end
        end)
      end, { silent = true })
      mapped[#mapped + 1] = k.key
    end
  end
  local finish_orig = state.finish
  state.finish = function(reason)
    unmap()
    return finish_orig(reason)
  end
  local prompt = (norm.prompt or norm.title or "Input") .. ": "
  local function ask(default)
    if state.closed then
      return
    end
    local function got(text)
      unmap()
      if state.closed then
        return
      end
      if text == nil or (norm.secret and text == "") then
        return state.finish "quit"
      end
      if norm.validate then
        local ok, msg = pcall(norm.validate, text)
        if not ok then
          failed(norm, "validate", msg)
        elseif type(msg) == "string" and msg ~= "" then
          vim.notify("opentui: " .. msg, vim.log.levels.WARN)
          return vim.schedule(function()
            ask(text)
          end)
        end
      end
      state.answered = true
      state.call("on_submit", text)
      state.finish "select"
    end
    map_keys()
    if norm.secret then
      got(M.secret_input(prompt))
    else
      local opts = { prompt = prompt, default = default }
      if norm.complete then
        M.completer = norm.complete
        opts.completion = "customlist,v:lua.require'opentui.fallback'.complete_input"
      end
      vim.ui.input(opts, got)
    end
  end
  vim.schedule(function()
    ask(norm.default or "")
  end)
  return {
    close = function(reason)
      state.finish(reason or "quit")
    end,
    is_open = function()
      return not state.closed
    end,
    win = function() end,
  }
end

--- How a field's value reads in the popup list.
--- @param f table normalised field
--- @return string
function M.field_text(f)
  if f.type == "toggle" then
    return f.value and "[x] on" or "[ ] off"
  elseif f.type == "choice" then
    return "‹ " .. f.value .. " ›"
  elseif f.value == "" then
    return "—"
  end
  return tostring(f.value)
end

local function open_form(norm, handle, on_closed)
  local state = shell(norm, on_closed)
  state.handle = handle
  local last
  local function items()
    local out = {}
    for i, f in ipairs(norm.fields) do
      out[i] = { id = f.id, label = f.label, hint = M.field_text(f), mark = f.id == last or nil }
    end
    return out
  end
  local show
  local function changed(f, value)
    f.value = value
    last = f.id
    state.call("on_change", f.id, value)
    show()
  end
  local function edit(item)
    local f
    for _, x in ipairs(norm.fields) do
      if x.id == item.id then
        f = x
      end
    end
    if not f then
      return
    end
    if f.type == "toggle" then
      return changed(f, not f.value)
    elseif f.type == "choice" then
      local at = 1
      for i, c in ipairs(f.choices) do
        if c == f.value then
          at = i
        end
      end
      return changed(f, f.choices[at % #f.choices + 1])
    end
    -- The list is reopened after the prompt, with the cursor back on this field.
    last = f.id
    state.menu.close()
    vim.ui.input({ prompt = f.label .. ": ", default = tostring(f.value) }, function(text)
      if state.closed then
        return
      end
      if text == nil then
        return show()
      end
      if f.type == "number" then
        local n = tonumber(text)
        if not n or (f.min and n < f.min) or (f.max and n > f.max) then
          vim.notify(
            ("opentui: %s must be a number%s"):format(f.label, (f.min or f.max) and " within range" or ""),
            vim.log.levels.WARN
          )
          return show()
        end
        return changed(f, n)
      end
      changed(f, text)
    end)
  end
  local function submit()
    local values = {}
    for _, f in ipairs(norm.fields) do
      values[f.id] = f.value
    end
    state.answered = true
    state.call("on_submit", values)
    state.finish "select"
  end
  local function form_keys(n, st, submit_fn)
    local ks = { { key = "<C-s>", desc = "submit", fn = submit_fn } }
    for _, k in ipairs(n.keys or {}) do
      ks[#ks + 1] = {
        key = k.key,
        desc = k.desc,
        fn = function()
          run_key(st, n, k, st.handle)
        end,
      }
    end
    return ks
  end
  show = function()
    if state.closed then
      return
    end
    if state.menu then
      state.menu.close()
    end
    state.menu = open_menu {
      title = norm.title or "Form",
      groups = { { title = "Settings", hide_count = true, items = items() } },
      keys = form_keys(norm, state, submit),
      border_legend = true,
      select_desc = "change",
      on_select = edit,
      on_dismiss = function()
        state.finish "quit"
      end,
    }
  end
  state.teardown = function()
    if state.menu then
      state.menu.close()
    end
  end
  show()
  return {
    close = function(reason)
      state.finish(reason or "quit")
    end,
    is_open = function()
      return not state.closed
    end,
    reopen = show,
    win = function()
      return state.menu and state.menu.win
    end,
  }
end

--------------------------------------------------------------------------------------------
-- table, tree and tabs: a popup.list_menu of the flattened rows. A table is its rows as aligned
-- text with the header in the intro; a tree is its visible nodes indented, ⏎ opening a branch; tabs
-- show the active tab and `1`-`9`, `[`, `]` switch. Sorting, expanding and switching redraw the
-- menu. There is no preview pane in popup.nvim: a window that has one says so once.
--------------------------------------------------------------------------------------------

local pane = require "opentui.pane"

local ARROW = { asc = "▴", desc = "▾" }
local previewed_notice = false

local function wid(s)
  return vim.fn.strdisplaywidth(s or "")
end

local function padr(s, w)
  return s .. (" "):rep(math.max(0, w - wid(s)))
end

local function padl(s, w)
  return (" "):rep(math.max(0, w - wid(s))) .. s
end

--- One list of sibling rows in the order the user sorted them.
local function sort_siblings(list, sort)
  local rows = vim.list_slice(list)
  if not sort then
    return rows
  end
  local function val(r)
    local v = r.sort and r.sort[sort.column]
    if v == nil then
      v = r.cells[sort.column]
    end
    return v
  end
  local idx = {}
  for i, r in ipairs(rows) do
    idx[r] = i
  end
  local dir = sort.dir == "asc" and 1 or -1
  table.sort(rows, function(a, b)
    local x, y = val(a), val(b)
    local nx, ny = tonumber(x), tonumber(y)
    if nx and ny then
      if nx ~= ny then
        return (nx - ny) * dir < 0
      end
    elseif x ~= y then
      return (tostring(x):lower() < tostring(y):lower()) == (dir == 1)
    end
    return idx[a] < idx[b]
  end)
  return rows
end

--- A table's rows in the order the user sorted them. Rows folded under a row follow it, sorted among
--- themselves, the first cell indented (the popup cannot fold).
--- @param body table normalised table
--- @param sort table|nil { column, dir }
--- @return table[]
function M.sorted_rows(body, sort)
  local out = {}
  local first = body.columns and body.columns[1] and body.columns[1].id
  local function walk(rows, depth)
    for _, r in ipairs(sort_siblings(rows, sort)) do
      if depth > 0 and first then
        local cells = vim.deepcopy(r.cells)
        cells[first] = ("  "):rep(depth) .. (cells[first] or "")
        r = vim.tbl_extend("force", r, { cells = cells })
      end
      out[#out + 1] = r
      if r.children then
        walk(r.children, depth + 1)
      end
    end
  end
  walk(body.rows == "loading" and {} or body.rows, 0)
  return out
end

--- The next sort `s` moves to: each sortable column ascending then descending, then none.
function M.next_sort(columns, cur)
  local seq = {}
  for _, c in ipairs(columns) do
    if c.sort ~= false then
      seq[#seq + 1] = { column = c.id, dir = "asc" }
      seq[#seq + 1] = { column = c.id, dir = "desc" }
    end
  end
  if #seq == 0 then
    return nil
  end
  if not cur then
    return seq[1]
  end
  for i, s in ipairs(seq) do
    if s.column == cur.column and s.dir == cur.dir then
      return seq[i + 1]
    end
  end
  return seq[1]
end

--- The flattened rows of a tree: `{ node, depth }` in display order.
function M.visible_nodes(body, open)
  local out = {}
  local function walk(nodes, depth)
    for _, n in ipairs(nodes) do
      out[#out + 1] = { node = n, depth = depth }
      if open[n.id] and n.children then
        walk(n.children, depth + 1)
      end
    end
  end
  if body.rows ~= "loading" then
    walk(body.rows, 0)
  end
  return out
end

--- The popup.list_menu form of one body (a list passes through): a normalised list whose rows
--- carry the original row in `orig`. Pure given the view state.
--- @param body table normalised list, table or tree
--- @param view { sort: table|nil, open: table<string, boolean> }
--- @return table lnorm
function M.derive(body, view)
  if body.kind == "list" then
    return vim.tbl_extend("force", body, { _body = body, keys = {} })
  end
  local rows = {}
  local intro
  if body.kind == "table" then
    local sorted = M.sorted_rows(body, view.sort)
    local widths = {}
    for i, c in ipairs(body.columns) do
      local w = wid(c.title) + 2
      for _, r in ipairs(sorted) do
        w = math.max(w, wid(r.cells[c.id]))
      end
      widths[i] = math.min(c.width or w, 40)
    end
    local head = {}
    for i, c in ipairs(body.columns) do
      local arrow = view.sort and view.sort.column == c.id and (" " .. ARROW[view.sort.dir]) or ""
      head[i] = padr(c.title .. arrow, widths[i])
    end
    -- the list menu puts a bullet and a gap before each row
    intro = { "    " .. table.concat(head, "  ") }
    for _, r in ipairs(sorted) do
      local cells = {}
      for i, c in ipairs(body.columns) do
        local text = r.cells[c.id]
        cells[i] = c.align == "right" and padl(text, widths[i]) or padr(text, widths[i])
      end
      rows[#rows + 1] = {
        id = r.id,
        label = table.concat(cells, "  "),
        hl = r.hl,
        marked = r.marked,
        disabled = r.disabled,
        orig = r,
      }
    end
  else
    for _, v in ipairs(M.visible_nodes(body, view.open)) do
      local n = v.node
      local branch = n.children ~= nil or n.lazy
      local chev = branch and (view.open[n.id] and "▾ " or "▸ ") or "  "
      rows[#rows + 1] = {
        id = n.id,
        label = ("  "):rep(v.depth) .. chev .. n.label,
        hint = n.hint,
        hl = n.hl,
        marked = n.marked,
        disabled = n.disabled,
        orig = n,
      }
    end
  end
  return {
    kind = "list",
    id = body.id,
    title = body.title,
    intro = intro,
    sections = {
      { id = "rows", title = body.title or "", rows = #rows > 0 and rows or "loading", hide_count = true },
    },
    keys = {},
    _body = body,
  }
end

local function popup_pane(norm, handle, on_closed)
  local view_of = {}
  local function view(body)
    view_of[body.id] = view_of[body.id] or { sort = body.sort, open = {} }
    if body.kind == "tree" and not view_of[body.id].init then
      view_of[body.id].init = true
      local function walk(nodes)
        for _, n in ipairs(nodes) do
          if n.expanded and n.children then
            view_of[body.id].open[n.id] = true
          end
          if n.children then
            walk(n.children)
          end
        end
      end
      if body.rows ~= "loading" then
        walk(body.rows)
      end
    end
    return view_of[body.id]
  end
  local state = { closed = false }
  local inner, redraw

  local function ctx_of(body, orig, tab)
    return {
      row = orig,
      marked = vim.deepcopy(body.marked or {}),
      query = "",
      handle = handle,
      tab = tab,
    }
  end

  local function finish(reason)
    if state.closed then
      return
    end
    state.closed = true
    if inner then
      state.silent = true
      inner.close(reason)
      state.silent = false
    end
    if norm.on_close then
      pcall(norm.on_close, reason)
    end
    on_closed(reason)
  end

  local function show()
    local body, tab = pane.body(norm)
    local v = view(body)
    if body.preview and not previewed_notice then
      previewed_notice = true
      vim.notify("opentui: the popup renderer has no preview pane (it needs the opentui binary)", vim.log.levels.INFO)
    end
    local l = M.derive(body, v)
    local tab_id = tab and tab.id or nil
    if norm.kind == "tabs" then
      local strip = {}
      for i, t in ipairs(norm.tabs) do
        strip[i] = ("%s%d %s%s"):format(
          t.id == norm.active and "[" or " ",
          i,
          t.title,
          t.id == norm.active and "]" or " "
        )
      end
      l.title = (norm.title and (norm.title .. "  ") or "") .. table.concat(strip, "")
      for i, t in ipairs(norm.tabs) do
        l.keys[#l.keys + 1] = { key = tostring(i), desc = t.title, action = "__tab:" .. t.id }
      end
      l.keys[#l.keys + 1] = { key = "[", desc = "prev tab", action = "__prev" }
      l.keys[#l.keys + 1] = { key = "]", desc = "next tab", action = "__next" }
    end
    if body.kind == "table" then
      l.keys[#l.keys + 1] = { key = "s", desc = "sort", action = "__sort" }
    end
    for _, k in ipairs(body.keys or {}) do
      l.keys[#l.keys + 1] = { key = k.key, desc = k.desc, action = k.action }
    end
    local function original(row)
      return row and (row.orig or row)
    end
    l.on_select = function(row, ctx)
      local orig = original(row)
      if not orig then
        return
      end
      if body.kind == "tree" and (orig.children ~= nil or orig.lazy) then
        if v.open[orig.id] then
          v.open[orig.id] = nil
          return redraw()
        end
        v.open[orig.id] = true
        if orig.lazy and orig.children == nil and body.on_expand then
          local done = false
          local function adopt(children, err)
            if done then
              return
            end
            done = true
            if err == nil then
              local ok, rows =
                pcall(pane.normalize, "tree", { id = "children", rows = children or {}, on_expand = body.on_expand })
              if ok then
                orig.children, orig.lazy = rows.rows, false
              end
            else
              v.open[orig.id] = nil
              vim.notify("opentui: " .. tostring(err), vim.log.levels.WARN)
            end
            redraw()
          end
          local ok, e = pcall(body.on_expand, orig, adopt)
          if not ok then
            adopt(nil, e)
          end
          return
        end
        return redraw()
      end
      if body.on_select then
        local c = ctx_of(body, orig, tab_id)
        if body.kind == "list" and ctx then
          c.marked, c.section = ctx.marked, ctx.section
        end
        body.on_select(orig, c)
      end
    end
    l.on_action = function(action, ctx)
      local at = vim.tbl_contains({ "__sort", "__prev", "__next" }, action) or action:find "^__tab:"
      if action == "__sort" then
        v.sort = M.next_sort(body.columns, v.sort)
        return redraw()
      elseif action == "__prev" or action == "__next" then
        local idx = 1
        for i, t in ipairs(norm.tabs) do
          if t.id == norm.active then
            idx = i
          end
        end
        local n = #norm.tabs
        norm.active = norm.tabs[(idx - 1 + (action == "__next" and 1 or n - 1)) % n + 1].id
        if norm.on_tab then
          pcall(norm.on_tab, norm.active, { handle = handle, tab = norm.active })
        end
        return redraw()
      elseif at then
        norm.active = action:sub(7)
        if norm.on_tab then
          pcall(norm.on_tab, norm.active, { handle = handle, tab = norm.active })
        end
        return redraw()
      end
      -- a key of the tabs window itself comes prefixed (pane.TABS_PREFIX): the window's on_action runs it
      local run, plain = body.on_action, action
      if action:sub(1, #pane.TABS_PREFIX) == pane.TABS_PREFIX then
        run, plain = norm.on_action, action:sub(#pane.TABS_PREFIX + 1)
      end
      if run then
        local orig = original(ctx and ctx.row)
        local c = ctx_of(body, orig, tab_id)
        if body.kind == "list" and ctx then
          c.marked, c.section = ctx.marked, ctx.section
        end
        local key = pane.danger_key(body, action)
        if key then
          local names = pane.marked_names(c.marked, function(id)
            return (pane.find_row(body, id))
          end)
          return pane.confirm_then(norm.renderer, key, orig, function()
            run(plain, c)
          end, names)
        end
        run(plain, c)
      end
    end
    l.on_close = nil
    inner = open_list(l, handle, function(reason)
      if not state.silent then
        state.closed = true
        if norm.on_close then
          pcall(norm.on_close, reason)
        end
        on_closed(reason)
      end
    end)
    return inner
  end

  redraw = function()
    if state.closed then
      return
    end
    state.silent = true
    if inner then
      inner.close "replaced"
    end
    state.silent = false
    show()
  end

  if not show() then
    return nil
  end
  return {
    close = function(reason)
      finish(reason or "quit")
    end,
    is_open = function()
      return not state.closed and inner ~= nil and inner.is_open()
    end,
    reopen = redraw,
    win = function()
      return inner and inner.win()
    end,
  }
end

--- Open the popup form of any kind of window.
--- @param norm table normalised spec
--- @param handle table the plugin-facing handle
--- @param on_closed fun(reason: string) called once when the window is gone
--- @return table|nil
function M.open(norm, handle, on_closed)
  require("opentui.theme").resolve()
  local kind = norm.kind or "list"
  if kind == "confirm" then
    return open_confirm(norm, handle, on_closed)
  elseif kind == "input" then
    return open_input(norm, handle, on_closed)
  elseif kind == "form" then
    return open_form(norm, handle, on_closed)
  elseif kind == "table" or kind == "tree" or kind == "tabs" then
    return popup_pane(norm, handle, on_closed)
  end
  return open_list(norm, handle, on_closed)
end

return M
