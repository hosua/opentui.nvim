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

--- RGB (0..255) to HSL (h 0..360, s and l 0..1).
local function to_hsl(r, g, b)
  r, g, b = r / 255, g / 255, b / 255
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local l = (mx + mn) / 2
  if mx == mn then
    return 0, 0, l
  end
  local d = mx - mn
  local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
  local h
  if mx == r then
    h = (g - b) / d + (g < b and 6 or 0)
  elseif mx == g then
    h = (b - r) / d + 2
  else
    h = (r - g) / d + 4
  end
  return h * 60, s, l
end

local function from_hsl(h, s, l)
  local function f(n)
    local k = (n + h / 30) % 12
    local a = s * math.min(l, 1 - l)
    return (l - a * math.max(-1, math.min(k - 3, 9 - k, 1))) * 255
  end
  return M.hex(f(0), f(8), f(4))
end

--- The contrast guard for a colour that has to stay itself, a red title above all: keep its hue
--- and saturation and move only the lightness (up on a dark `bg`, down on a light one) until it
--- reaches `min`. `guard` blends toward the text colour, which turns a red pale pink. When the
--- hue cannot reach `min` at any lightness, it falls back to `guard`.
--- @param color string
--- @param bg string
--- @param toward string text colour, for the fallback
--- @param min number
--- @return string colour, boolean changed
function M.guard_hue(color, bg, toward, min)
  if min <= 0 or M.contrast(color, bg) >= min then
    return color, false
  end
  local r, g, b = M.parse(color)
  local h, s, l = to_hsl(r, g, b)
  local lighter = M.luminance(bg) <= 0.179
  for step = 1, 40 do
    local nl = lighter and math.min(1, l + step * 0.02) or math.max(0, l - step * 0.02)
    local c = from_hsl(h, s, nl)
    if M.contrast(c, bg) >= min then
      return c, true
    end
  end
  return M.guard(color, bg, toward, min)
end

--- Text drawn ON a coloured background (a search match: Neovim paints `Search` over the text of a
--- buffer window). Keeps `fg` when it reads at `min` on `bg`; else keeps its hue and moves the
--- lightness (guard_hue); else takes whichever of the text colour, the page colour, black and
--- white reads best (never worse than `fg`).
--- @param fg string
--- @param bg string the colour under the text
--- @param text string the theme's text colour
--- @param page string the theme's page colour
--- @param min number
--- @return string colour, boolean changed
function M.on_bg(fg, bg, text, page, min)
  if min <= 0 or M.contrast(fg, bg) >= min then
    return fg, false
  end
  local best, best_c = fg, M.contrast(fg, bg)
  local function try(c)
    local v = M.contrast(c, bg)
    if v > best_c then
      best, best_c = c, v
    end
    return v >= min
  end
  local hued = M.guard_hue(fg, bg, text, min)
  if try(hued) then
    return hued, true
  end
  for _, c in ipairs { text, page, "#000000", "#ffffff" } do
    if try(c) then
      return c, true
    end
  end
  return best, best ~= fg
end

return M
