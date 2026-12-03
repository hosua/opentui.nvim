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

--- Open the menu. Returns an object with `close(reason)`, `is_open()`, `reopen(norm)`.
--- @param norm table normalised spec (the caller keeps it current)
--- @param handle table the plugin-facing handle, for `ctx.handle`
--- @param on_closed fun(reason: string) called once when the menu is gone
--- @return table|nil
function M.open(norm, handle, on_closed)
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

return M
