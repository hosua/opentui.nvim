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
end)
