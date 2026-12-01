local term = require "opentui.term"
local legend = require "popup.legend"

describe("term", function()
  it("md has a legend, other commands do not", function()
    ok(term.legend_for { "md", "view" })
    eq(nil, term.legend_for { "run", "x.tsx" })
  end)

  it("the legend uses text keys the border can carry, and every entry has a description", function()
    for _, e in ipairs(term.LEGENDS.md) do
      ok(not e[1]:find "<", "Vim notation in legend key " .. e[1])
      ok(#e[2] > 0)
    end
    local chunks, width = legend.footer(term.LEGENDS.md)
    ok(#chunks > 0 and width > 20)
  end)

  it("popup_check passes with the installed popup.nvim", function()
    local ok_, why = term.popup_check()
    ok(ok_, why)
  end)

  it("a popup.nvim without legend.footer is reported with the minimum commit, not a crash", function()
    local real = package.loaded["popup.legend"]
    package.loaded["popup.legend"] = {}
    local ok_, why = term.popup_check()
    local seen
    local notify = vim.notify
    vim.notify = function(msg)
      seen = msg
    end
    local f = term.open { args = { "md", "view" }, title = "x" }
    vim.notify = notify
    package.loaded["popup.legend"] = real
    eq(false, ok_)
    ok(why:find "e078ff7", why)
    eq(nil, f)
    ok(seen and seen:find "too old", tostring(seen))
  end)
end)
