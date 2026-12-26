--- setup({ legend = { position, separator, icons } }) and the level glyphs (`icons`): validation with
--- field paths, the key text, and what the borders hold at bottom, top and none.
local config = require "opentui.config"
local style = require "opentui.legend_style"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

local function text_of(chunks)
  local t = {}
  for _, c in ipairs(chunks or {}) do
    t[#t + 1] = c[1]
  end
  return table.concat(t)
end

describe("legend config", function()
  it("a written-out Tab stays a word, the key name tab is an icon", function()
    local key_text = require("opentui.legend_style").key_text
    eq("Tab/Shift+Tab", key_text("Tab/Shift+Tab", true))
    eq("⇥", key_text("tab", true))
    eq("⇥", key_text("<Tab>", true))
  end)

  it("defaults are the house style", function()
    eq({ position = "bottom", separator = "  ", icons = true }, config.defaults.legend)
    eq("⚠", config.defaults.icons.warn)
    eq("✖", config.defaults.icons.danger)
  end)

  it("accepts good values", function()
    config.resolve { legend = { position = "top", separator = " | ", icons = false }, icons = { warn = "!" } }
    eq("top", config.get().legend.position)
    eq("!", config.get().icons.warn)
    eq("✖", config.get().icons.danger, "the rest keeps its default")
    config.resolve()
  end)

  it("rejects bad values with the field path", function()
    raises(function()
      config.resolve { legend = { position = "left" } }
    end, 'legend.position: expected "bottom", "top" or "none"')
    raises(function()
      config.resolve { legend = { separator = 3 } }
    end, "legend.separator: expected a one-line string")
    raises(function()
      config.resolve { legend = { separator = "a\nb" } }
    end, "legend.separator")
    raises(function()
      config.resolve { legend = { icons = "yes" } }
    end, "legend.icons: expected boolean")
    raises(function()
      config.resolve { legend = 3 }
    end, "legend: expected a table")
    raises(function()
      config.resolve { icons = { warn = 1 } }
    end, "icons.warn: expected a one-line string")
    config.resolve()
  end)

  it("an unknown legend or icons key is an error with the field path", function()
    raises(function()
      config.resolve { legend = { colour = "red" } }
    end, "legend.colour: unknown field")
    raises(function()
      config.resolve { icons = { fatal = "!" } }
    end, "icons.fatal: unknown field")
    config.resolve()
  end)
end)

describe("legend key text", function()
  it("icons on: names and notation become icons, other keys stay", function()
    eq("⏎", style.key_text("enter", true))
    eq("⏎", style.key_text("<CR>", true))
    eq("␣", style.key_text("<Space>", true))
    eq("⇧⏎", style.key_text("<S-CR>", true))
    eq("q/Esc", style.key_text("q/Esc", true))
    eq("<C-x>", style.key_text("<C-x>", true))
    eq("/ n N", style.key_text("/ n N", true))
  end)

  it("icons off: icons become names", function()
    eq("Enter", style.key_text("⏎", false))
    eq("Space", style.key_text("␣", false))
    eq("S-Enter", style.key_text("⇧⏎", false))
    eq("Up/Down", style.key_text("↑/↓", false))
    eq("j/k", style.key_text("j/k", false))
    eq("/ n N", style.key_text("/ n N", false))
  end)

  it("entries restyle every pair", function()
    eq({ { "Enter", "select" }, { "q", "close" } }, style.entries({ { "⏎", "select" }, { "q", "close" } }, false))
    eq({ { "⏎", "select" } }, style.entries({ { key = "enter", desc = "select" } }, true))
  end)
end)

describe("legend borders", function()
  local entries = { { "⏎", "select" }, { "q", "close" } }
  local o = { key_hl = "K", desc_hl = "D" }

  it("bottom: the title alone on top, the legend in the footer", function()
    local title, footer = style.border(" T ", entries, 40, vim.tbl_extend("force", o, { position = "bottom" }))
    eq(" T ", title)
    eq(" ⏎ select  q close ", text_of(footer))
  end)

  it("top: title and legend share the top border", function()
    local title, footer = style.border(" T ", entries, 40, vim.tbl_extend("force", o, { position = "top" }))
    eq(nil, footer)
    eq(" T  ⏎ select  q close ", text_of(title))
  end)

  it("none: no legend at all", function()
    local title, footer, used = style.border(" T ", entries, 40, vim.tbl_extend("force", o, { position = "none" }))
    eq(" T ", title)
    eq(nil, footer)
    eq(0, used)
  end)

  it("the separator is the config's", function()
    local _, footer =
      style.border(" T ", entries, 40, vim.tbl_extend("force", o, { position = "bottom", separator = " | " }))
    eq(" ⏎ select | q close ", text_of(footer))
    eq("  ", require("popup.hints").SEP, "popup.nvim's own separator is put back")
  end)

  it("a narrow window drops entries but keeps the last", function()
    local many = { { "a", "one" }, { "b", "two" }, { "c", "three" }, { "q", "close" } }
    local _, footer = style.border(" T ", many, 16, vim.tbl_extend("force", o, { position = "bottom" }))
    local t = text_of(footer)
    ok(t:find("q close", 1, true), t)
    ok(not t:find("three", 1, true), t)
  end)

  it("the drop list says which entry goes first", function()
    local many = { { "a", "one" }, { "b", "two" }, { "q", "close" } }
    local _, footer = style.border(" T ", many, 20, vim.tbl_extend("force", o, { position = "bottom", drop = { "a" } }))
    local t = text_of(footer)
    ok(t:find("b two", 1, true) and not t:find("a one", 1, true), t)
  end)

  it("get() reads the config", function()
    config.resolve { legend = { position = "none" } }
    eq("none", style.get().position)
    config.resolve()
    eq("bottom", style.get().position)
  end)
end)
