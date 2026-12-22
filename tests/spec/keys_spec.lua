local keys = require "opentui.keys"

describe("keys", function()
  it("maps Neovim notation to the TUI's key names", function()
    eq("space", keys.to_tui "<Space>")
    eq("return", keys.to_tui "<CR>")
    eq("return", keys.to_tui "<cr>")
    eq("C-x", keys.to_tui "<C-X>")
    eq("tab", keys.to_tui "<Tab>")
    eq("escape", keys.to_tui "<Esc>")
    eq("x", keys.to_tui "x")
    eq("?", keys.to_tui "?")
    eq(nil, keys.to_tui "<Bogus>")
    eq(nil, keys.to_tui "ab")
    eq(nil, keys.to_tui "")
  end)

  it("shows icons in legends, never angle-bracket names (except Ctrl chords, which stay text)", function()
    eq("␣", keys.icon "<Space>")
    eq("⏎", keys.icon "<CR>")
    eq("⇥", keys.icon "<Tab>")
    eq("⌫", keys.icon "<BS>")
    eq("⇧⏎", keys.icon "<S-CR>")
    eq("<C-x>", keys.icon "<C-x>")
    eq("t", keys.icon "t")
  end)

  it("knows the standard navigation keys; Space is only reserved with multi", function()
    for _, k in ipairs {
      "j",
      "k",
      "J",
      "K",
      "l",
      "h",
      "gg",
      "G",
      "/",
      "n",
      "N",
      "q",
      "<CR>",
      "<Tab>",
      "<Esc>",
      "<C-d>",
      "<C-u>",
      "<Home>",
      "<End>",
      "<PageUp>",
      "<PageDown>",
    } do
      if k ~= "gg" then
        ok(keys.is_reserved(k, false), k)
      end
    end
    eq(false, keys.is_reserved("<Space>", false))
    eq(true, keys.is_reserved("<Space>", true))
    eq(false, keys.is_reserved("t", true))
  end)
end)
