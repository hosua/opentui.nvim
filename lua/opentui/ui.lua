--- `require("opentui.ui")`: windows declared from Lua. Pass a plain table, get a handle; the
--- window is drawn by the OpenTUI host in a popup.nvim float (or by popup.list_menu when the
--- binary is not available). Plugin code owns data and actions and never draws.
---
---   local h = require("opentui.ui").list {
---     id = "my.menu", title = "Pick one",
---     sections = { { id = "a", title = "Things", rows = { { id = "x", label = "first", hint = "…" } } } },
---     keys = { { key = "t", desc = "tag", action = "tag" } },
---     on_select = function(row, ctx) end,
---     on_action = function(action, ctx) end,
---   }
---   h:set_rows("a", more_rows); h:close()
---
--- Spec fields and the handle are documented in README.md ("Declaring a window from Lua") and
--- doc/opentui.txt. A bad spec raises with the field path before anything opens.
local specs = require "opentui.spec"

local M = {}

--- Starts the host in a float and returns its OpenTUITerm; tests replace it with a fake.
--- @type fun(opts: table): table|nil
M.launch = function(opts)
  local _, ctl = require("opentui.term").open(opts)
  return ctl
end

--- Open handles by list id: one window per id.
--- @type table<string, table>
M.open_lists = {}

local Handle = {}
Handle.__index = Handle

local function notify(msg, level)
  vim.notify("opentui: " .. msg, level or vim.log.levels.WARN)
end

--- Change part of the spec: `{ title = , marks = {ids}, sections = { [id] = { rows = rows } } }`.
--- Raises on a bad patch.
--- @param patch table
function Handle:update(patch)
  local ops = specs.patch_ops(self.norm, patch)
  if self.session then
    if patch.title and self.session.term and self.session.term.set_title then
      self.session.term.set_title(patch.title)
    end
    if patch.marks then
      self.session.marked = vim.deepcopy(patch.marks)
    end
    self.session:patch(ops)
  elseif self.fallback then
    if patch.marks then
      local set = {}
      for _, id in ipairs(patch.marks) do
        set[id] = true
      end
      for _, s in ipairs(self.norm.sections) do
        if s.rows ~= "loading" then
          for _, r in ipairs(s.rows) do
            r.marked = set[r.id] or false
          end
        end
      end
    end
    self.fallback.reopen()
  end
end

--- @param section_id string
--- @param rows table[]|string
function Handle:set_rows(section_id, rows)
  self:update { sections = { [section_id] = { rows = rows } } }
end

--- @param text string
function Handle:set_title(text)
  self:update { title = text }
end

--- @param ids string[]
function Handle:mark(ids)
  self:update { marks = ids }
end

--- @param reason string|nil "quit" (default), "select"
function Handle:close(reason)
  if self.closed then
    return
  end
  if self.session then
    self.session:close(reason)
  elseif self.fallback then
    self.fallback.close(reason)
  else
    -- Still waiting for the binary to build: nothing is open yet.
    self.closed = true
    self.cancelled = true
    self:_forget()
    if self.norm.on_close then
      pcall(self.norm.on_close, reason or "quit")
    end
  end
end

--- @return boolean
function Handle:is_open()
  if self.closed then
    return false
  end
  if self.session then
    return self.session:is_open()
  end
  if self.fallback then
    return self.fallback.is_open()
  end
  return self.pending == true
end

--- Move focus into the window.
function Handle:focus()
  local win
  if self.session and self.session.term and self.session.term.float then
    win = self.session.term.float.win
  elseif self.fallback then
    win = self.fallback.win()
  end
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_current_win(win)
    if self.session then
      vim.cmd "startinsert"
    end
  end
end

function Handle:_forget()
  if M.open_lists[self.norm.id] == self then
    M.open_lists[self.norm.id] = nil
  end
end

--- Which renderer to use. Pure given the environment it is told about.
--- @param norm table
--- @param env { bin_ok: boolean, can_build: boolean, popup_ok: boolean }
--- @return "opentui"|"popup"|"build" choice ("build": build the binary first, then opentui)
--- @return string|nil why when the choice is popup although opentui was wanted
function M.choose(norm, env)
  if norm.renderer == "popup" then
    return "popup"
  end
  if env.bin_ok then
    return "opentui"
  end
  if env.can_build then
    return "build"
  end
  return "popup", "the binary is missing and cannot be built here (run :OpenTUI build; it needs bun)"
end

local function environment()
  local build = require "opentui.build"
  local cfg = require("opentui.config").get()
  local reason = build.reason()
  return {
    -- A stale binary still works; only a missing one (or one that auto-build will refresh) matters.
    bin_ok = reason == nil or (vim.fn.executable(build.bin()) == 1 and not (cfg.auto_build and not cfg.bin)),
    can_build = cfg.auto_build and not cfg.bin and vim.fn.executable "bun" == 1,
    popup_ok = (require("opentui.term").popup_check()),
  }
end

local function open_opentui(h)
  local ok, session = pcall(require("opentui.session").new, h.norm, { launch = M.launch })
  if not ok then
    notify("cannot open the window: " .. tostring(session), vim.log.levels.ERROR)
    h.closed = true
    h:_forget()
    return
  end
  session.api = h
  session.on_closed = function()
    h.closed = true
    h:_forget()
  end
  h.session = session
end

local function open_popup(h)
  local ok_popup, why = require("opentui.term").popup_check()
  if not ok_popup then
    notify("cannot open the window. " .. why, vim.log.levels.ERROR)
    h.closed = true
    h:_forget()
    return
  end
  local fb = require("opentui.fallback").open(h.norm, h, function()
    h.closed = true
    h:_forget()
  end)
  if not fb then
    h.closed = true
    h:_forget()
    return
  end
  h.fallback = fb
end

--- A window of sections and rows. See the file header and the README for the fields.
--- @param spec table
--- @return table handle
function M.list(spec)
  local norm = specs.normalize(spec)
  local existing = M.open_lists[norm.id]
  if existing and existing:is_open() then
    if vim.deep_equal(specs.wire(existing.norm), specs.wire(norm)) then
      existing:focus()
      return existing
    end
    existing:close "replaced"
  end
  local h = setmetatable({ norm = norm }, Handle)
  M.open_lists[norm.id] = h
  local choice, why = M.choose(norm, environment())
  if why then
    notify(("using the popup renderer: %s"):format(why))
  end
  if choice == "opentui" then
    open_opentui(h)
  elseif choice == "build" then
    h.pending = true
    require("opentui.build").ensure(function(ok)
      h.pending = false
      if h.cancelled then
        return
      end
      if ok then
        open_opentui(h)
      else
        notify "using the popup renderer: the binary could not be built"
        open_popup(h)
      end
    end)
  else
    open_popup(h)
  end
  return h
end

return M
