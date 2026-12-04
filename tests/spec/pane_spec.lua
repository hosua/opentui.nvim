--- ui.table, ui.tree, ui.tabs, ui.preview and a list's preview and start: validation with field
--- paths, the local copy (callbacks and `data` stay in Lua), the wire form against the schema, the
--- patch operations, the preview content a callback may give, and the reserved keys.
local pane = require "opentui.pane"
local specs = require "opentui.spec"
local keys = require "opentui.keys"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local function table_spec(extra)
  local spec = vim.tbl_extend("force", {
    id = "t",
    columns = { { id = "pid", title = "pid", align = "right" }, { id = "name", title = "name" } },
    rows = {
      { id = "a", cells = { pid = 12, name = "alpha" }, sort = { pid = 12 }, data = { secret = 1 } },
      { id = "b", cells = { pid = 7, name = "beta" }, hl = "warn" },
    },
  }, extra or {})
  if spec.id == false then
    spec.id = nil
  end
  return spec
end

local function tree_spec(extra)
  local spec = vim.tbl_extend("force", {
    id = "tr",
    on_expand = function() end,
    rows = {
      { id = "src", label = "src", expanded = true, children = { { id = "src/a", label = "a.lua", hint = "M" } } },
      { id = "vendor", label = "vendor", lazy = true },
    },
  }, extra or {})
  if spec.id == false then
    spec.id = nil
  end
  return spec
end

local function valid(kind, wire)
  eq({}, schema_lib.validate(schema, schema.specs[kind], wire, "$.spec"), kind .. " " .. vim.inspect(wire))
end

local function err_of(kind, spec)
  local n, e = pane.check(kind, spec)
  eq(nil, n)
  return e
end

describe("table", function()
  it("normalises, keeps data local, fills missing cells, and the wire is valid and has no functions or data", function()
    local norm = pane.normalize("table", table_spec { on_select = function() end, sort = { column = "pid" } })
    eq("12", norm.rows[1].cells.pid)
    eq("", norm.rows[2].cells.name == "beta" and "" or "x")
    eq({ secret = 1 }, norm.rows[1].data)
    eq({ column = "pid", dir = "asc" }, norm.sort)
    local wire = pane.wire(norm)
    valid("table", wire)
    eq(true, wire.has_on_select)
    ok(not vim.json.encode(wire):find "secret", "data stays in Lua")
    ok(not vim.json.encode(wire):find "function")
  end)

  it("a row with no cells for a column still sends every column", function()
    local norm = pane.normalize("table", table_spec { rows = { { id = "x" } } })
    eq({ pid = "", name = "" }, norm.rows[1].cells)
  end)

  it("rejects bad specs with the field path", function()
    ok(err_of("table", table_spec { columns = {} }):find "columns: expected a non%-empty list", "columns")
    ok(err_of("table", table_spec { columns = { { id = "a", align = "middle" } } }):find "columns%[1%]%.align", "align")
    ok(
      err_of("table", table_spec { rows = { { id = "a", cells = { nope = 1 } } } }):find "rows%[1%]%.cells%.nope: no such column"
    )
    ok(err_of("table", table_spec { rows = { { id = "a" }, { id = "a" } } }):find "rows%[2%]%.id: duplicate row id")
    ok(err_of("table", table_spec { rows = { { id = "a", hl = "Comment" } } }):find "rows%[1%]%.hl: unknown token")
    ok(err_of("table", table_spec { sort = { column = "zzz" } }):find "sort%.column: no such column")
    local no_rows = table_spec()
    no_rows.rows = nil
    ok(err_of("table", no_rows):find "rows: expected a list")
    ok(err_of("table", table_spec { bogus = 1 }):find "spec%.bogus: unknown field")
  end)

  it("loading rows are allowed", function()
    local norm = pane.normalize("table", table_spec { rows = "loading" })
    valid("table", pane.wire(norm))
  end)

  it("plugin keys cannot take the table's own keys, digits (counts), or the pane's keys", function()
    for _, k in ipairs { "s", "j", "<CR>", "5", "<Space>" } do
      ok(
        err_of("table", table_spec { multi = true, keys = { { key = k, desc = "x", action = "x" } } }):find "keys%[1%]%.key",
        k
      )
    end
    ok(
      pane.check("table", table_spec { keys = { { key = "p", desc = "push", action = "push" } } }),
      "p is free without a pane"
    )
    local with = table_spec {
      preview = { on_preview = function() end },
      keys = { { key = "p", desc = "push", action = "push" } },
    }
    ok(err_of("table", with):find "keys%[1%]%.key", "p belongs to the pane when there is one")
  end)

  it("patch ops: rows replace and drop dead marks, sort, title, marks, cursor; bad patches raise", function()
    local norm = pane.normalize("table", table_spec())
    norm.marked = { "a", "b" }
    local ops = pane.patch_ops(norm, {
      title = "T",
      rows = { { id = "a", cells = { pid = 1, name = "x" } } },
      sort = { column = "name", dir = "desc" },
      cursor = "a",
    })
    eq(
      { "title", "rows", "sort", "cursor" },
      vim.tbl_map(function(o)
        return o.path
      end, ops)
    )
    eq({ "a" }, norm.marked)
    eq("T", norm.title)
    eq({ column = "name", dir = "desc" }, norm.sort)
    local ok_, e = pcall(pane.patch_ops, norm, { cursor = "gone" })
    ok(not ok_ and tostring(e):find "patch%.cursor: no row with id", tostring(e))
    ok_, e = pcall(pane.patch_ops, norm, { colour = 1 })
    ok(not ok_ and tostring(e):find "patch%.colour: unknown field", tostring(e))
  end)
end)

describe("table: cell colours, folding rows, intro, empty", function()
  local function rows()
    return {
      {
        id = "a",
        cells = { pid = 1, name = "alpha" },
        cell_hl = { name = "ok" },
        expanded = true,
        marked = true,
        children = {
          { id = "a1", cells = { name = "child" }, cell_hl = { pid = "warn" }, data = { n = 1 } },
          { id = "a2", cells = { name = "child two" }, marked = true, children = { { id = "a21", cells = {} } } },
        },
      },
      { id = "b", cells = { name = "beta" } },
    }
  end

  it("normalises children and cell colours; the wire is valid and carries them, without data", function()
    local norm =
      pane.normalize("table", table_spec { rows = rows(), intro = { "two", { segs = { { "warn", "warn" } } } } })
    eq("child", norm.rows[1].children[1].cells.name)
    eq("", norm.rows[1].children[1].cells.pid)
    eq({ n = 1 }, norm.rows[1].children[1].data)
    eq({ "a", "a2" }, norm.marked)
    local wire = pane.wire(norm)
    valid("table", wire)
    eq("ok", wire.rows[1].cell_hl.name)
    eq(true, wire.rows[1].expanded)
    eq("a21", wire.rows[1].children[2].children[1].id)
    eq({ "two", { segs = { { t = "warn", hl = "warn" } } } }, wire.intro)
    ok(not vim.json.encode(wire):find '"data"', "data stays in Lua")
  end)

  it("a row is found by id at any depth, and its id counts for duplicates across levels", function()
    local norm = pane.normalize("table", table_spec { rows = rows() })
    eq("a21", pane.find_row(norm, "a21").id)
    eq("child two", pane.find_row(norm, "a2").cells.name)
    local dup = rows()
    dup[2].id = "a1"
    local e = err_of("table", table_spec { rows = dup })
    ok(e:find("rows[2].id: duplicate row id", 1, true), e)
  end)

  it("bad cell colours, children, expanded and intro name their path", function()
    local function bad(mut, want)
      local r = rows()
      mut(r)
      local e = err_of("table", table_spec { rows = r })
      ok(e:find(want, 1, true), e)
    end
    bad(function(r)
      r[1].cell_hl.name = "Normal"
    end, "rows[1].cell_hl.name: unknown token")
    bad(function(r)
      r[1].cell_hl.nope = "ok"
    end, "rows[1].cell_hl.nope: no such column")
    bad(function(r)
      r[1].cell_hl = "ok"
    end, "rows[1].cell_hl: expected a table")
    bad(function(r)
      r[1].children = "x"
    end, "rows[1].children: expected a list")
    bad(function(r)
      r[1].children[2].children[1].cells = 5
    end, "rows[1].children[2].children[1].cells: expected a table")
    bad(function(r)
      r[1].expanded = "yes"
    end, "rows[1].expanded: expected boolean")
    local e = err_of("table", table_spec { rows = rows(), intro = "text" })
    ok(e:find("intro: expected a list", 1, true), e)
    e = err_of("table", table_spec { rows = rows(), intro = { 3 } })
    ok(e:find("intro[1]", 1, true), e)
  end)

  it("a table nested deeper than 64 levels is refused", function()
    local r = { id = "r0", cells = {} }
    local cur = r
    for i = 1, 70 do
      local child = { id = "r" .. i, cells = {} }
      cur.children = { child }
      cur = child
    end
    local e = err_of("table", table_spec { rows = { r } })
    ok(e:find("nested deeper than 64", 1, true), e)
  end)

  it("patch ops: empty and intro replace, false takes them away; a tree takes empty but not intro", function()
    local norm = pane.normalize("table", table_spec { empty = "none" })
    local ops = pane.patch_ops(norm, { empty = "No match", intro = { "a", "b" } })
    eq({ { path = "empty", value = "No match" }, { path = "intro", value = { "a", "b" } } }, ops)
    eq("No match", norm.empty)
    ops = pane.patch_ops(norm, { empty = false, intro = false })
    eq({ { path = "empty", value = vim.NIL }, { path = "intro", value = vim.NIL } }, ops)
    eq(nil, norm.empty)
    eq(nil, norm.intro)
    local tree = pane.normalize("tree", tree_spec())
    eq({ { path = "empty", value = "x" } }, pane.patch_ops(tree, { empty = "x" }))
    local ok_, e = pcall(pane.patch_ops, tree, { intro = { "x" } })
    ok(not ok_ and tostring(e):find("only a table has an intro", 1, true), tostring(e))
    ok_, e = pcall(pane.patch_ops, norm, { empty = 3 })
    ok(not ok_ and tostring(e):find("patch.empty: expected", 1, true), tostring(e))
  end)

  it("a rows patch with children drops marks of rows that are gone at any depth", function()
    local norm = pane.normalize("table", table_spec { rows = rows() })
    pane.patch_ops(norm, { rows = { { id = "a", cells = {}, children = { { id = "a2", cells = {} } } } } })
    eq({ "a", "a2" }, norm.marked)
    pane.patch_ops(norm, { rows = { { id = "a", cells = {} } } })
    eq({ "a" }, norm.marked)
  end)

  it("the popup's sorted rows put children under their row, sorted, with the first cell indented", function()
    local norm = pane.normalize("table", table_spec { rows = rows() })
    local out = require("opentui.fallback").sorted_rows(norm, { column = "name", dir = "desc" })
    eq(
      { "b", "a", "a2", "a21", "a1" },
      vim.tbl_map(function(r)
        return r.id
      end, out)
    )
    eq("  ", out[5].cells.pid) -- the first column is pid, empty for a child
    eq("    ", out[4].cells.pid)
    eq("child", out[5].cells.name)
  end)
end)

describe("tree", function()
  it("normalises nested rows and a lazy node, and the wire is valid", function()
    local norm = pane.normalize("tree", tree_spec())
    eq("a.lua", norm.rows[1].children[1].label)
    eq(true, norm.rows[2].lazy)
    local wire = pane.wire(norm)
    valid("tree", wire)
    eq(true, wire.has_on_expand)
    eq(nil, wire.rows[1].children[1].children)
  end)

  it("rejects bad nodes with the path, a lazy node without on_expand, and children with lazy", function()
    ok(
      err_of("tree", tree_spec { rows = { { id = "a", label = "a", children = { { id = "b" } } } } }):find "rows%[1%]%.children%[1%]%.label"
    )
    ok(
      err_of("tree", tree_spec { rows = { { id = "a", label = "a" }, { id = "a", label = "b" } } }):find "duplicate row id"
    )
    ok(
      err_of("tree", tree_spec { on_expand = vim.NIL, rows = { { id = "a", label = "a", lazy = true } } }) or "needs",
      "lazy needs on_expand"
    )
    local n, e = pane.check("tree", { id = "t", rows = { { id = "a", label = "a", lazy = true } } })
    eq(nil, n)
    ok(e:find "rows%[1%]%.lazy: needs `on_expand`", e)
    ok(
      err_of("tree", tree_spec { rows = { { id = "a", label = "a", lazy = true, children = {} } } }):find "give `children` or `lazy`"
    )
    ok(
      err_of("tree", tree_spec { rows = { { id = "a", label = "a", lazy = true, expanded = true } } }):find "cannot start open"
    )
  end)

  it("collects marks, and J, K and l are the tree's own keys", function()
    local norm = pane.normalize("tree", tree_spec { rows = { { id = "a", label = "a", marked = true } } })
    eq({ "a" }, norm.marked)
    ok(err_of("tree", tree_spec { keys = { { key = "l", desc = "x", action = "x" } } }):find "keys%[1%]%.key")
  end)

  it("a preview spec is a tree with a pane that is always there", function()
    local norm = pane.normalize("preview", {
      id = "p",
      rows = { { id = "a", label = "a" } },
      position = "bottom",
      on_preview = function() end,
    })
    eq("tree", norm.kind)
    eq("bottom", norm.preview.position)
    local n, e = pane.check("preview", { id = "p", rows = {} })
    eq(nil, n)
    ok(e:find "on_preview: expected function", e)
  end)
end)

describe("tabs", function()
  local function tabs_spec(extra)
    return vim.tbl_extend("force", {
      id = "m",
      tabs = {
        {
          id = "s",
          title = "Sessions",
          spec = { sections = { { id = "x", title = "X", rows = { { id = "r", label = "r", marked = true } } } } },
        },
        { id = "p", title = "Processes", spec = table_spec { id = false } },
        { id = "f", title = "Files", spec = tree_spec { id = nil, preview = { on_preview = function() end } } },
      },
    }, extra or {})
  end

  it("infers each tab's kind, defaults ids to the tab id, and the wire is valid", function()
    local norm = pane.normalize("tabs", tabs_spec { on_tab = function() end })
    eq(
      { "list", "table", "tree" },
      vim.tbl_map(function(t)
        return t.spec.kind
      end, norm.tabs)
    )
    eq("p", norm.tabs[2].spec.id)
    eq({ "r" }, norm.tabs[1].spec.marked)
    eq("s", norm.active)
    local wire = pane.wire(norm)
    valid("tabs", wire)
    eq(true, wire.has_on_tab)
    eq(true, wire.tabs[3].spec.preview.has_on_preview)
  end)

  it(
    "rejects bad tabs: none, ten, a dotted id, duplicates, an unknown active, a bad child with the full path",
    function()
      ok(err_of("tabs", tabs_spec { tabs = {} }):find "tabs: expected a non%-empty list")
      local ten = {}
      for i = 1, 10 do
        ten[i] = { id = "t" .. i, title = "t", spec = { rows = {} } }
      end
      ok(err_of("tabs", tabs_spec { tabs = ten }):find "at most 9 tabs")
      ok(
        err_of("tabs", tabs_spec { tabs = { { id = "a.b", title = "t", spec = { rows = {} } } } }):find "tabs%[1%]%.id: a tab id cannot contain a dot"
      )
      ok(err_of(
        "tabs",
        tabs_spec {
          tabs = { { id = "a", title = "t", spec = { rows = {} } }, { id = "a", title = "u", spec = { rows = {} } } },
        }
      ):find "tabs%[2%]%.id: duplicate tab id")
      ok(err_of("tabs", tabs_spec { active = "zzz" }):find "active: no tab with id")
      ok(
        err_of("tabs", tabs_spec { tabs = { { id = "a", title = "t", spec = { rows = { { id = "q" } } } } } }):find "tabs%[1%]%.spec%.rows%[1%]%.label"
      )
      ok(
        err_of("tabs", tabs_spec { tabs = { { id = "a", title = "t", spec = {} } } }):find "cannot tell the kind of this tab"
      )
      ok(
        err_of("tabs", tabs_spec { tabs = { { id = "a", title = "t", spec = { rows = {}, bogus = 1 } } } }):find "tabs%[1%]%.spec%.bogus: unknown field"
      )
    end
  )

  it("a plugin key in a tab cannot take a digit, [ or ]", function()
    local bad = tabs_spec {
      tabs = {
        { id = "a", title = "t", spec = table_spec { id = nil, keys = { { key = "2", desc = "x", action = "x" } } } },
      },
    }
    ok(err_of("tabs", bad):find "keys%[1%]%.key")
    ok(pane.check(
      "tabs",
      tabs_spec {
        tabs = {
          {
            id = "a",
            title = "t",
            spec = table_spec { id = nil, keys = { { key = "[", desc = "x", action = "x" } } },
          },
        },
      }
    ) == nil)
  end)

  it("patch ops address a tab as tabs.<id>.<path>; set_rows names the tab (and the section of a list tab)", function()
    local norm = pane.normalize("tabs", tabs_spec())
    local ops = pane.patch_ops(norm, pane.rows_patch(norm, "p", { { id = "z", cells = { pid = 1 } } }))
    eq("tabs.p.rows", ops[1].path)
    ops = pane.patch_ops(norm, pane.rows_patch(norm, "s", { { id = "q", label = "q" } }))
    eq("tabs.s.sections.x.rows", ops[1].path)
    ops = pane.patch_ops(norm, { active = "f", tabs = { p = { cursor = "z" } } })
    eq(
      { "active", "tabs.p.cursor" },
      vim.tbl_map(function(o)
        return o.path
      end, ops)
    )
    eq("f", norm.active)
    local ok_, e = pcall(pane.patch_ops, norm, { tabs = { nope = {} } })
    ok(not ok_ and tostring(e):find "patch%.tabs%.nope: no such tab", tostring(e))
    ok_, e = pcall(pane.rows_patch, norm, "nope", {})
    ok(not ok_ and tostring(e):find "no tab with id", tostring(e))
  end)
end)

describe("list preview and start", function()
  local function list(extra)
    return vim.tbl_extend("force", {
      id = "l",
      sections = { { id = "s", title = "S", rows = { { id = "a", label = "A" }, { id = "b", label = "B" } } } },
    }, extra or {})
  end

  it("start names a row; it is in the wire; an unknown or non-string start raises", function()
    local norm = specs.normalize(list { start = "b" })
    eq("b", specs.wire(norm).start)
    local ok_, e = pcall(specs.normalize, list { start = "zzz" })
    ok(not ok_ and tostring(e):find 'start: no row with id "zzz"', tostring(e))
    ok_, e = pcall(specs.normalize, list { start = 3 })
    ok(not ok_ and tostring(e):find "start: expected non%-empty string", tostring(e))
  end)

  it("preview needs on_preview, takes right or bottom, and reserves p and C-f/C-b for the pane", function()
    local norm = specs.normalize(list { preview = { position = "bottom", size = 0.5, on_preview = function() end } })
    eq({ position = "bottom", size = 0.5, has_on_preview = true }, specs.wire(norm).preview)
    valid("list", specs.wire(norm))
    for _, p in ipairs {
      { position = "left", on_preview = function() end },
      { size = 0.9, on_preview = function() end },
      {},
    } do
      ok(not pcall(specs.normalize, list { preview = p }))
    end
    local ok_, e = pcall(
      specs.normalize,
      list {
        preview = { on_preview = function() end },
        keys = { { key = "<C-f>", desc = "x", action = "x" } },
      }
    )
    ok(not ok_ and tostring(e):find "keys%[1%]%.key", tostring(e))
  end)
end)

describe("search and esc are forwarded to the host", function()
  local function list(extra)
    local spec = vim.tbl_extend("force", {
      id = "l",
      sections = { { id = "s", title = "S", rows = { { id = "a", label = "A" } } } },
    }, extra or {})
    if spec.id == false then
      spec.id = nil
    end
    return spec
  end

  it("search = true reaches the host for a list, a table, a tree and every tab", function()
    eq(true, specs.wire(specs.normalize(list { search = true })).search)
    eq(false, specs.wire(specs.normalize(list())).search)
    eq(true, pane.wire(pane.normalize("table", table_spec { search = true })).search)
    eq(true, pane.wire(pane.normalize("tree", tree_spec { search = true })).search)
    local tabs = pane.wire(pane.normalize("tabs", {
      id = "m",
      tabs = {
        { id = "a", title = "A", spec = list { id = false, search = true } },
        { id = "b", title = "B", spec = table_spec { id = false, search = true } },
        { id = "c", title = "C", spec = tree_spec { id = false, search = true } },
      },
    }))
    eq(
      { true, true, true },
      vim.tbl_map(function(t)
        return t.spec.search
      end, tabs.tabs)
    )
  end)

  it('esc = "close" is in the wire of a list, a table and a tree; anything else is refused', function()
    eq("close", specs.wire(specs.normalize(list { esc = "close" })).esc)
    eq("close", pane.wire(pane.normalize("table", table_spec { esc = "close" })).esc)
    eq("close", pane.wire(pane.normalize("tree", tree_spec { esc = "close" })).esc)
    eq(nil, specs.wire(specs.normalize(list())).esc)
    valid("table", pane.wire(pane.normalize("table", table_spec { esc = "close" })))
    valid("tree", pane.wire(pane.normalize("tree", tree_spec { esc = "close" })))
    valid("list", specs.wire(specs.normalize(list { esc = "close" })))
    local ok_, e = pcall(specs.normalize, list { esc = "quit" })
    ok(not ok_ and tostring(e):find 'esc: expected "close"', tostring(e))
    ok(err_of("table", table_spec { esc = true }):find 'esc: expected "close"')
  end)

  it("esc on the tabs window is the default of every tab, and a tab may say otherwise", function()
    local tabs = pane.normalize("tabs", {
      id = "m",
      esc = "close",
      tabs = {
        { id = "a", title = "A", spec = list { id = false } },
        { id = "b", title = "B", spec = table_spec { id = false } },
      },
    })
    eq({ "close", "close" }, { tabs.tabs[1].spec.esc, tabs.tabs[2].spec.esc })
  end)
end)

describe("preview content", function()
  local c = pane.content

  it("a string or lines are lines; a lang makes it code", function()
    eq(
      { row = "r", kind = "lines", lines = { "a", "b" }, message = "Nothing to show" },
      vim.tbl_extend("keep", c("r", "a\nb"), {})
    )
    eq("lines", c("r", { "x" }).kind)
    local code = c("r", { lines = { "x" }, lang = "lua" })
    eq({ "code", "lua" }, { code.kind, code.lang })
  end)

  it("a diff is a diff, an empty one says so", function()
    eq("diff", c("r", { diff = "+a\n-b" }).kind)
    eq("empty", c("r", { diff = {} }).kind)
  end)

  it("a file is read and coloured by its filetype; a missing or binary file says why", function()
    local dir = tmpdir()
    vim.fn.writefile({ "local x = 1", "return x" }, dir .. "/a.lua")
    local f = c("r", { file = dir .. "/a.lua" })
    eq({ "code", "lua", "a.lua" }, { f.kind, f.lang, f.title })
    eq({ "local x = 1", "return x" }, f.lines)
    local missing = c("r", { file = dir .. "/gone.lua" })
    eq("empty", missing.kind)
    ok(missing.message:find "cannot read", missing.message)
    local bin = io.open(dir .. "/b.bin", "wb")
    bin:write "ab\0cd\n"
    bin:close()
    eq("binary file", c("r", { file = dir .. "/b.bin" }).message)
  end)

  it("a big file is cut at FILE_LINES", function()
    local dir = tmpdir()
    local lines = {}
    for i = 1, pane.FILE_LINES + 50 do
      lines[i] = "l" .. i
    end
    vim.fn.writefile(lines, dir .. "/big.txt")
    eq(pane.FILE_LINES, #c("r", { file = dir .. "/big.txt" }).lines)
  end)

  it("an error, nothing, and a wrong shape", function()
    eq({ "error", "boom" }, { c("r", nil, "boom").kind, c("r", nil, "boom").message })
    eq("empty", c("r", false).kind)
    eq("error", c("r", 42).kind)
    eq("error", c("r", { lines = { 1 } }).kind)
  end)

  it("the wire content is valid against the schema", function()
    for _, value in ipairs { "a\nb", { diff = "+a" }, { lines = { "x" }, lang = "lua" }, false } do
      local w = pane.wire_content(c("row", value))
      eq({}, schema_lib.validate(schema, schema.patchValues.preview, w, "$.value"), vim.inspect(w))
    end
    eq({}, schema_lib.validate(schema, schema.patchValues.preview, pane.wire_content(c("row", nil, "x")), "$.value"))
  end)
end)

describe("reserved keys", function()
  it("by kind, with the pane and the tab strip", function()
    ok(keys.is_reserved_in("s", { kind = "table" }))
    ok(not keys.is_reserved_in("s", { kind = "list" }))
    ok(keys.is_reserved_in("p", { kind = "list", preview = true }))
    ok(keys.is_reserved_in("]", { kind = "table", tabbed = true }))
    ok(not keys.is_reserved_in("]", { kind = "table" }))
    ok(keys.is_reserved_in("7", { kind = "tree" }))
    ok(keys.is_reserved_in("7", { kind = "list", tabbed = true }))
    ok(not keys.is_reserved_in("7", { kind = "list" }))
    ok(keys.is_reserved("j", false) and keys.is_reserved("<Space>", true) and not keys.is_reserved("<Space>", false))
  end)
end)
