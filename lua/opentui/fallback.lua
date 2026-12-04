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
    groups[i] = { title = s.title, items = items, hide_count = s.rows == "loading" }
  end
  local keys = {}
  for i, k in ipairs(norm.keys) do
    keys[i] = {
      key = k.key,
      desc = k.desc,
      fn = function(item)
        if norm.on_action then
          norm.on_action(k.action, ctx_of(item))
        end
      end,
    }
  end
  return {
    title = norm.title or "opentui",
    header = norm.intro,
    groups = groups,
    keys = keys,
    border_legend = true,
    select_desc = "select",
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

--- Open the list menu. Returns an object with `close(reason)`, `is_open()`, `reopen(norm)`.
--- @param norm table normalised spec (the caller keeps it current)
--- @param handle table the plugin-facing handle, for `ctx.handle`
--- @param on_closed fun(reason: string) called once when the menu is gone
--- @return table|nil
local function open_list(norm, handle, on_closed)
  local menu = require "popup.list_menu"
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
    state.menu = menu.open(M.menu_spec(norm, ctx_of, finish))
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

local function open_confirm(norm, _, on_closed)
  local state = shell(norm, on_closed)
  local choices, default = {}, 1
  for i, c in ipairs(norm.choices) do
    choices[i] = { key = c.key, label = c.label, value = c.key, danger = dialog.is_danger(norm, c) }
    if c.default then
      default = i
    end
  end
  local lines = vim.tbl_map(function(l)
    return { { "  " .. l } }
  end, norm.lines)
  local f = require("popup.confirm").open {
    title = norm.title or "Confirm",
    danger = norm.danger,
    lines = lines,
    choices = choices,
    menu = true,
    default = default,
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

local function open_input(norm, _, on_closed)
  local state = shell(norm, on_closed)
  local prompt = (norm.prompt or norm.title or "Input") .. ": "
  local function ask(default)
    if state.closed then
      return
    end
    local function got(text)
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

local function open_form(norm, _, on_closed)
  local menu = require "popup.list_menu"
  local state = shell(norm, on_closed)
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
  show = function()
    if state.closed then
      return
    end
    if state.menu then
      state.menu.close()
    end
    state.menu = menu.open {
      title = norm.title or "Form",
      groups = { { title = "Settings", hide_count = true, items = items() } },
      keys = { { key = "<C-s>", desc = "submit", fn = submit } },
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

--- Open the popup form of any kind of window.
--- @param norm table normalised spec
--- @param handle table the plugin-facing handle
--- @param on_closed fun(reason: string) called once when the window is gone
--- @return table|nil
function M.open(norm, handle, on_closed)
  local kind = norm.kind or "list"
  if kind == "confirm" then
    return open_confirm(norm, handle, on_closed)
  elseif kind == "input" then
    return open_input(norm, handle, on_closed)
  elseif kind == "form" then
    return open_form(norm, handle, on_closed)
  end
  return open_list(norm, handle, on_closed)
end

return M
