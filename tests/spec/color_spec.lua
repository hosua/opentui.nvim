local color = require "opentui.color"

describe("color", function()
  it("parses and prints hex colours", function()
    eq({ 255, 0, 128 }, { color.parse "#ff0080" })
    eq(nil, (color.parse "red"))
    eq(nil, (color.parse "#fff"))
    eq("#0a0b0c", color.hex(10, 11, 12))
    eq("#ff0000", color.from_int(0xff0000))
    eq("#00ff00", color.hex(0, 300, -5 + 5) == "#00ff00" and "#00ff00" or color.hex(0, 300, 0))
  end)

  it("luminance and contrast match the WCAG reference values", function()
    ok(math.abs(color.luminance "#ffffff" - 1) < 1e-9)
    ok(math.abs(color.luminance "#000000") < 1e-9)
    ok(math.abs(color.contrast("#ffffff", "#000000") - 21) < 1e-6)
    ok(math.abs(color.contrast("#000000", "#ffffff") - 21) < 1e-6, "symmetric")
    ok(math.abs(color.contrast("#777777", "#ffffff") - 4.48) < 0.01)
    eq(1, color.contrast("#123456", "#123456"))
  end)

  it("blends toward a colour", function()
    eq("#000000", color.blend("#000000", "#ffffff", 0))
    eq("#ffffff", color.blend("#000000", "#ffffff", 1))
    eq("#808080", color.blend("#000000", "#ffffff", 0.5))
  end)

  describe("guard", function()
    it("leaves a colour that already passes", function()
      local c, changed = color.guard("#ffffff", "#000000", "#ffffff", 4.5)
      eq("#ffffff", c)
      eq(false, changed)
    end)

    it("blends a dim colour toward the text colour until it reaches the ratio, and no further", function()
      -- base46's Comment: a very dim grey on a dark page.
      local bg, dim, text = "#1a1b26", "#3b4261", "#c0caf5"
      ok(color.contrast(dim, bg) < 4.5)
      local c, changed = color.guard(dim, bg, text, 4.5)
      eq(true, changed)
      ok(color.contrast(c, bg) >= 4.5, "passes")
      -- one step less blending would not have passed
      local steps = 0
      for s = 1, 20 do
        if color.blend(dim, text, s / 20) == c then
          steps = s
        end
      end
      ok(steps > 0)
      ok(
        steps == 1 or color.contrast(color.blend(dim, text, (steps - 1) / 20), bg) < 4.5,
        "stopped at the first passing step"
      )
    end)

    it("works on a light page the same way", function()
      local bg, dim, text = "#fafafa", "#c8c8c8", "#383a42"
      local c = color.guard(dim, bg, text, 4.5)
      ok(color.contrast(c, bg) >= 4.5)
    end)

    it("falls back to black or white when even the text colour is too weak", function()
      eq("#000000", (color.guard("#eeeeee", "#f0f0f0", "#f5f5f5", 4.5)))
      eq("#ffffff", (color.guard("#111111", "#101010", "#0f0f0f", 4.5)))
    end)

    it("min 0 turns it off", function()
      local c, changed = color.guard("#101010", "#000000", "#ffffff", 0)
      eq("#101010", c)
      eq(false, changed)
    end)
  end)
end)

describe("color.guard_hue", function()
  local function hue(hex)
    local r, g, b = color.parse(hex)
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local d = mx - mn
    if d == 0 then
      return 0
    end
    local h
    if mx == r then
      h = ((g - b) / d) % 6
    elseif mx == g then
      h = (b - r) / d + 2
    else
      h = (r - g) / d + 4
    end
    return h * 60
  end

  it("leaves a colour that already passes", function()
    local c, changed = color.guard_hue("#f7768e", "#1a1b26", "#c0caf5", 4.5)
    eq("#f7768e", c)
    eq(false, changed)
  end)

  it("keeps a red red on a dark page: the hue stays within 8 degrees and the ratio is reached", function()
    local bg = "#2a1a1e"
    local before = "#a03040"
    ok(color.contrast(before, bg) < 4.5)
    local c, changed = color.guard_hue(before, bg, "#c0caf5", 4.5)
    eq(true, changed)
    ok(color.contrast(c, bg) >= 4.5, c)
    ok(math.abs(hue(c) - hue(before)) < 8, c)
    -- the plain guard blends toward the text colour and loses the hue
    local blended = color.guard(before, bg, "#c0caf5", 4.5)
    ok(math.abs(hue(blended) - hue(before)) > math.abs(hue(c) - hue(before)), blended)
  end)

  it("darkens on a light page", function()
    local c, changed = color.guard_hue("#e06c75", "#fafafa", "#383a42", 4.5)
    eq(true, changed)
    ok(color.contrast(c, "#fafafa") >= 4.5, c)
    ok(color.luminance(c) < color.luminance "#e06c75", c)
    ok(math.abs(hue(c) - hue "#e06c75") < 8, c)
  end)

  it("falls back to the plain guard when no lightness reaches the ratio", function()
    local c, changed = color.guard_hue("#808080", "#808080", "#ffffff", 4.5)
    eq(true, changed)
    ok(color.contrast(c, "#808080") >= 4.5 or c == "#ffffff" or c == "#000000", c)
  end)

  describe("on_bg", function()
    it("keeps a foreground that already reads on the background", function()
      local c, changed = color.on_bg("#000000", "#ffff00", "#101010", "#ffffff", 4.5)
      eq("#000000", c)
      eq(false, changed)
    end)

    it("moves light text off a yellow match background (one_light Search: 2.1:1)", function()
      local bg = "#e5c07b"
      local c, changed = color.on_bg("#fafafa", bg, "#383a42", "#fafafa", 4.5)
      eq(true, changed)
      ok(color.contrast(c, bg) >= 4.5, "reads: " .. c)
    end)

    it("falls back to the theme's text or page when no lightness of the hue reads", function()
      local bg = "#808080"
      local c = color.on_bg("#8a8a8a", bg, "#000000", "#ffffff", 7)
      ok(color.contrast(c, bg) >= color.contrast("#8a8a8a", bg), "never worse than the input")
    end)
  end)
end)
