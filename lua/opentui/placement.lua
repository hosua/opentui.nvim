--- Where a `ui.app` window sits. `position = "center"` (the default) is the centred float every
--- window has; `"right"`, `"left"` and `"bottom"` pin the window to an edge of the editor and
--- `size` is its extent along the edge's axis: the width for a side window, the height for a bottom
--- one. `"full"` covers the editor but for a margin of one cell on every side. This is the pure half: an `env` (popup.geometry's) in, a rectangle out. `opentui.term`
--- lays the float out with it, again on every resize of the editor.
local M = {}

--- @type string[]
M.POSITIONS = { "center", "right", "left", "bottom", "full" }

--- Cells left free around a `"full"` window.
M.MARGIN = 1

--- Share of the editor a window takes when the spec gives no `size`.
M.DEFAULT_SHARE = { width = 0.4, height = 0.3 }

--- @param position any
--- @return boolean
function M.valid(position)
  return vim.tbl_contains(M.POSITIONS, position)
end

--- Which of width and height `size` means for `position`, nil for a centred or a full one.
--- @param position string|nil
--- @return "width"|"height"|nil
function M.axis(position)
  if position == "right" or position == "left" then
    return "width"
  elseif position == "bottom" then
    return "height"
  end
end

--- The usable area: columns, and lines minus the command line, statusline and tabline. Also the
--- row the area starts at (a tabline takes row 0).
local function area(env)
  local status = env.laststatus > 0 and 1 or 0
  local tab = (env.showtabline == 2 or (env.showtabline == 1 and env.tabpages > 1)) and 1 or 0
  return { width = env.columns, height = math.max(3, env.lines - env.cmdheight - status - tab), top = tab }
end

--- @param position "right"|"left"|"bottom"|"full"|"center"|nil
--- @param size number|nil cells, or a share of the editor when it is 1 or less; nil: the default share
--- @param env PopupEnv
--- @return { row: integer, col: integer, width: integer, height: integer }|nil nil for "center"
function M.rect(position, size, env)
  local axis = M.axis(position)
  if not axis and position ~= "full" then
    return nil
  end
  local app = require "opentui.app"
  local a = area(env)
  if position == "full" then
    local width = math.max(app.MIN_WIDTH, a.width - 2 - 2 * M.MARGIN)
    local height = math.max(app.MIN_HEIGHT, a.height - 2 - 2 * M.MARGIN)
    -- a screen too small for the margin gives it up before it cuts the window
    return {
      row = a.top + math.max(0, math.min(M.MARGIN, a.height - height - 2)),
      col = math.max(0, math.min(M.MARGIN, a.width - width - 2)),
      width = width,
      height = height,
    }
  end
  -- the float draws its own border: the inner size is two cells less than the area
  local full_w, full_h = a.width - 2, a.height - 2
  local extent = axis == "width" and a.width or a.height
  local n = size or M.DEFAULT_SHARE[axis]
  n = math.floor(n <= 1 and extent * n or n)
  if axis == "width" then
    local width = math.max(app.MIN_WIDTH, math.min(n, full_w))
    local height = math.max(app.MIN_HEIGHT, full_h)
    return { row = a.top, col = position == "right" and (a.width - width - 2) or 0, width = width, height = height }
  end
  local height = math.max(app.MIN_HEIGHT, math.min(n, full_h))
  return { row = a.top + a.height - height - 2, col = 0, width = math.max(app.MIN_WIDTH, full_w), height = height }
end

return M
