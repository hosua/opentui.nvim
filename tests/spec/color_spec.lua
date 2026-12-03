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
