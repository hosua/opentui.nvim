--- Wave D: the plugin request queue (keymap-helper's list layout, session-mgr's window needs,
--- git-gud's danger title). Validation with field paths, the wire form against the schema, and the
--- feature flags. The reducers and frames are in ts/test/wave_d_*.test.ts.
local specs = require "opentui.spec"
local pane = require "opentui.pane"
local ui = require "opentui.ui"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local ROW = { id = "r", label = "row" }
local function list(extra)
  return vim.tbl_extend("force", { id = "l", sections = { { id = "s", title = "S", rows = { ROW } } } }, extra or {})
end

local function valid(kind, wire)
  eq({}, schema_lib.validate(schema, schema.specs[kind], wire, "$.spec"), kind .. " " .. vim.inspect(wire))
end

describe("select_desc: what ⏎ does", function()
  it("a list, table, tree and preview take it and send it", function()
    local n = specs.normalize(list { select_desc = "load" })
    eq("load", n.select_desc)
    local w = specs.wire(n)
    eq("load", w.select_desc)
    valid("list", w)
    local t = pane.normalize("table", {
      id = "t",
      select_desc = "open",
      columns = { { id = "c", title = "C" } },
      rows = { { id = "r", cells = { c = "x" } } },
    })
    eq("open", pane.wire(t).select_desc)
    valid("table", pane.wire(t))
    local tr = pane.normalize("tree", { id = "tr", select_desc = "edit", rows = { ROW } })
    eq("edit", pane.wire(tr).select_desc)
    valid("tree", pane.wire(tr))
    local pv = pane.normalize("preview", {
      id = "p",
      select_desc = "pick",
      rows = { ROW },
      on_preview = function() end,
    })
    eq("pick", pane.wire(pv).select_desc)
  end)

  it("a non-string raises with the field path", function()
    local n, err = specs.check(list { select_desc = 3 })
    eq(nil, n)
    ok(err:find("select_desc: expected string", 1, true) == 1, err)
  end)

  it("has_on_select tells the TUI whether ⏎ on a row does anything", function()
    eq(false, specs.wire(specs.normalize(list())).has_on_select)
    eq(true, specs.wire(specs.normalize(list { on_select = function() end })).has_on_select)
  end)

  it("the flag is on", function()
    eq(true, ui.features.select_desc)
  end)
end)

describe("table column fill", function()
  local function tbl(cols)
    return {
      id = "t",
      columns = cols,
      rows = { { id = "1", cells = { a = "x", b = "y" } } },
    }
  end

  it("is accepted, sent, and valid against the schema", function()
    local n = pane.normalize("table", tbl { { id = "a", title = "A" }, { id = "b", title = "B", fill = true } })
    eq(true, n.columns[2].fill)
    local w = pane.wire(n)
    eq(true, w.columns[2].fill)
    valid("table", w)
  end)

  it("raises with the path when two columns fill or a fixed width fills", function()
    local _, e1 =
      pane.check("table", tbl { { id = "a", title = "A", fill = true }, { id = "b", title = "B", fill = true } })
    ok(e1:find("columns[2].fill: only one column may fill", 1, true) == 1, e1)
    local _, e2 =
      pane.check("table", tbl { { id = "a", title = "A", fill = true, width = 10 }, { id = "b", title = "B" } })
    ok(e2:find("columns[1].fill: a column with a fixed width", 1, true) == 1, e2)
    local _, e3 = pane.check("table", tbl { { id = "a", title = "A", fill = "yes" }, { id = "b", title = "B" } })
    ok(e3:find("columns[1].fill: expected boolean", 1, true) == 1, e3)
  end)

  it("the window estimate lets the fill column be wide", function()
    local long = string.rep("x", 90)
    local n = pane.normalize("table", {
      id = "t",
      columns = { { id = "a", title = "A" }, { id = "b", title = "B", fill = true } },
      rows = { { id = "1", cells = { a = "x", b = long } } },
    })
    local w = pane.estimate(n)
    ok(w > 90, tostring(w))
    n.columns[2].fill = nil
    ok(pane.estimate(n) < w)
  end)
end)
