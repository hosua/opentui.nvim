local color = require "opentui.color"
local theme = require "opentui.theme"

describe("footer legend contrast", function()
  local function compute(groups, explicit)
    return theme.compute(function(group, attr)
      return groups[group] and groups[group][attr]
    end, {
      background = "dark",
      min_contrast = 4.5,
      is_explicit = function(group)
        return group == explicit
      end,
    }).legend
  end

  it("guards the description on the footer, even when it passes on the page", function()
    local groups = {
      PopupNormal = { fg = 0xffffff, bg = 0x000000 },
      PopupBorder = { bg = 0x303030 },
      FloatFooter = { bg = 0x404040 },
      Comment = { fg = 0x808080 },
      Special = { fg = 0xffffff },
    }
    local legend = compute(groups)
    assert(color.contrast(legend.OpenTUILegendDesc.fg, "#404040") >= 4.5)
    assert(legend.OpenTUILegendKey.link == "PopupKey")
    groups.FloatFooter = nil
    assert(color.contrast(compute(groups).OpenTUILegendDesc.fg, "#303030") >= 4.5)
    groups.PopupBorder = nil
    assert(compute(groups).OpenTUILegendDesc.link == "PopupFooter")
    -- With a transparent border Neovim shows the editor page, not NormalFloat.
    groups.Normal = { bg = 0x404040 }
    assert(color.contrast(compute(groups).OpenTUILegendDesc.fg, "#404040") >= 4.5)
  end)

  it("guards dim keys but preserves an explicit PopupFooter foreground", function()
    local legend = compute({
      PopupNormal = { bg = 0x181818, fg = 0xffffff },
      PopupFooter = { fg = 0x333333 },
      Special = { fg = 0x333333 },
    }, "PopupFooter")
    assert(color.contrast(legend.OpenTUILegendKey.fg, "#181818") >= 4.5)
    assert(legend.OpenTUILegendDesc.link == "PopupFooter")
  end)
end)
