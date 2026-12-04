--- Colour maths for the theme bridge: parse, blend, WCAG contrast, and the contrast guard.
--- Pure: strings and numbers in, strings and numbers out.
local M = {}

--- @param hex string "#rrggbb" (case-insensitive)
--- @return integer|nil r, integer|nil g, integer|nil b
function M.parse(hex)
  local r, g, b = tostring(hex):match "^#(%x%x)(%x%x)(%x%x)$"
  if not r then
    return nil
  end
  return tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
end

--- @param n integer 0xRRGGBB, as nvim_get_hl returns it
--- @return string "#rrggbb"
function M.from_int(n)
  return ("#%06x"):format(n)
end

local function clamp(v)
  return math.max(0, math.min(255, math.floor(v + 0.5)))
end

--- @return string
function M.hex(r, g, b)
  return ("#%02x%02x%02x"):format(clamp(r), clamp(g), clamp(b))
end

local function lin(c)
  c = c / 255
  return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
end

--- WCAG relative luminance, 0 (black) to 1 (white).
--- @param hex string
--- @return number
function M.luminance(hex)
  local r, g, b = M.parse(hex)
  assert(r, "bad colour " .. tostring(hex))
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end

--- WCAG contrast ratio, 1 to 21, symmetric.
--- @param a string
--- @param b string
--- @return number
function M.contrast(a, b)
  local la, lb = M.luminance(a), M.luminance(b)
  if la < lb then
    la, lb = lb, la
  end
  return (la + 0.05) / (lb + 0.05)
end

--- `a` moved `t` (0..1) of the way toward `b`.
--- @return string
function M.blend(a, b, t)
  local ar, ag, ab = M.parse(a)
  local br, bg, bb = M.parse(b)
  assert(ar and br, "bad colour")
  return M.hex(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end

--- The contrast guard: `color` on `bg` must reach `min`. Below it, blend `color` toward `toward`
--- (the text colour) in 5% steps until it does. When even `toward` falls short (a theme whose
--- own text is unreadable) the answer is black or white, whichever is further from `bg`.
--- @param color string
--- @param bg string
--- @param toward string
--- @param min number
--- @return string colour, boolean changed
function M.guard(color, bg, toward, min)
  if min <= 0 or M.contrast(color, bg) >= min then
    return color, false
  end
  for step = 1, 20 do
    local c = M.blend(color, toward, step / 20)
    if M.contrast(c, bg) >= min then
      return c, true
    end
  end
  local extreme = M.luminance(bg) > 0.179 and "#000000" or "#ffffff"
  return extreme, true
end

return M
