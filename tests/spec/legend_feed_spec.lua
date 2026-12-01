local feed = require "opentui.legend_feed"

describe("legend_feed", function()
  it("parses a list of pairs and the {legend=...} form", function()
    eq({ { "j", "down" }, { "q", "quit" } }, feed.parse_line '[["j","down"],["q","quit"]]')
    eq({ { "x", "y" } }, feed.parse_line '{"legend":[["x","y"]]}')
  end)

  it("rejects anything that is not a legend", function()
    eq(nil, feed.parse_line "")
    eq(nil, feed.parse_line "not json")
    eq(nil, feed.parse_line '{"a":1}')
    eq(nil, feed.parse_line '[["j"]]')
    eq(nil, feed.parse_line '[["j",1]]')
    eq(nil, feed.parse_line "3")
  end)

  it("the last valid line wins and a half-written last line is skipped", function()
    eq({ { "b", "two" } }, feed.parse_last '[["a","one"]]\n[["b","two"]]\n[["c","thr')
    eq(nil, feed.parse_last "\n\n")
  end)

  it("watch reports a change in the file and stops", function()
    local path = tmpdir() .. "/legend"
    local got = {}
    local stop = feed.watch(path, function(e)
      got[#got + 1] = e
    end, 20)
    vim.fn.writefile({ '[["a","one"]]' }, path)
    vim.wait(2000, function()
      return #got >= 1
    end, 10)
    vim.fn.writefile({ '[["a","one"]]', '[["b","two"]]' }, path)
    vim.wait(2000, function()
      return #got >= 2
    end, 10)
    stop()
    eq({ { { "a", "one" } }, { { "b", "two" } } }, got)
  end)
end)
