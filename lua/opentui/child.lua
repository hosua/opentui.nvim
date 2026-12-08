--- A window stacked on another one, drawn inside the parent's process. Every OpenTUI window is one
--- `opentui-nvim` process (a ~55M shared binary mapping plus 30-50M of its own), so a palette or a
--- confirm over a screen costs a second floor. With `parent = handle` (or `parent = true` for the window
--- that has the cursor) in the spec, the window becomes an overlay of the parent's process instead: its
--- own session, the same socket, no float and no job. The parent's TUI draws it (border, title and legend
--- included) over itself, hands it the keyboard while it is open and gets it back when it closes.
---
---   Lua                                   TUI (parent's process)
---   parent:send child_open {child,w,h} -> an overlay with its own Rpc for `child`
---   child:send mount ...              <-> hello / event / legend / closing as for any window
---   child:close() -> child `close`     -> the overlay ends: `closing`, then `child_closed`
---   parent closes: children are torn down at once, reason "parent" (the process goes with it)
---
--- Without a parent that can host it (no cursor in an OpenTUI window, the parent is an app, still
--- starting, closing, or its binary predates `child_open`) the window opens as before, on its own.
local M = {}

--- What the binary says in `hello.features` when it draws stacked windows.
M.FEATURE = "child"

--- Why not: a `modal = false` window or one pinned to an edge is placed by Neovim, not stacked.
--- @param norm table a normalised spec
--- @return boolean
function M.stackable(norm)
  return norm.kind ~= "app" and norm.modal ~= false and norm.position == nil
end

--- Can this session draw a window of its own over itself right now?
--- @param s table|nil
--- @return boolean
function M.can_host(s)
  if not s or s.state ~= "mounted" or not s.chan then
    return false
  end
  if s.parent or s.norm.kind == "app" then
    return false
  end
  local f = s.term and s.term.float
  return f ~= nil
    and f.win ~= nil
    and vim.api.nvim_win_is_valid(f.win)
    and vim.tbl_contains(s.features or {}, M.FEATURE)
end

--- The session that will host a window opened with `parent`: the one `parent` names (a handle), or with
--- `true` the one the cursor is in. A child's handle stands for its root. nil when there is none.
--- @param parent table|boolean|nil
--- @return table|nil session
function M.resolve(parent)
  local sessions = require "opentui.session"
  local s
  if parent == true then
    s = sessions.by_win(vim.api.nvim_get_current_win())
  elseif type(parent) == "table" then
    s = parent.session
  end
  if s and s.parent then
    s = s.parent
  end
  return M.can_host(s) and s or nil
end

--- Cells of the parent's inside that a stacked window may use (its own border comes out of the parent's).
--- @param parent table
--- @param width integer
--- @param height integer
--- @return integer width, integer height
local function clamp(parent, width, height)
  local pw, ph = parent.term.size()
  return math.max(1, math.min(width, pw - 2)), math.max(1, math.min(height, ph - 2))
end

--- The size a stacked window asked for (cells, or fractions of the screen as for a float), clamped.
--- @param parent table
--- @param width number
--- @param height number
--- @return integer width, integer height
local function fit(parent, width, height)
  local geometry = require "popup.geometry"
  local r = geometry.fractional(geometry.env(), width, height)
  return clamp(parent, r.width, r.height)
end

--- The `launch` function for `session.new`: instead of a float and a job it returns the same control
--- table (`OpenTUITerm`) over an overlay in `parent`'s process.
--- @param parent table the hosting session (see M.resolve)
--- @return fun(opts: table): table
function M.launcher(parent)
  return function(opts)
    local id = opts.env.OPENTUI_NVIM_SESSION
    local width, height = fit(parent, opts.width, opts.height)
    local gone = false
    --- Take the overlay off the parent's screen (once; the parent's process may be gone already).
    local function drop()
      if gone then
        return
      end
      gone = true
      if parent.state == "mounted" then
        parent:send("child_drop", { child = id })
      end
    end
    parent:send("child_open", { child = id, width = width, height = height })
    -- as term.open: the window opens with the cursor in it (insert mode of the parent's terminal)
    if parent:in_float() and vim.api.nvim_get_mode().mode ~= "t" then
      vim.cmd "startinsert"
    end
    return {
      host_float = parent.term.float,
      -- the border, title and legend are drawn by the overlay itself
      set_legend = function() end,
      set_title = function() end,
      resize = function(w, h)
        width, height = fit(parent, w, h)
      end,
      size = function()
        return clamp(parent, width, height)
      end,
      stop = drop,
      close_float = drop,
    }
  end
end

return M
