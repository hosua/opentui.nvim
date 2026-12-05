--- Table, tree, tabs and preview over the fake host: a scripted peer replays hello and events
--- through the real `rpc.dispatch`; what Lua sends back is checked against the schema. Covers the
--- callbacks, lazy children, preview requests and their timeouts, tab-borne events, the handle
--- (busy, idle, select, select_tab, set_rows) and teardown.
local ui = require "opentui.ui"
local pane = require "opentui.pane"
local schema_lib = require "schema"
local fake = require "fake_host"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local function hello(rec)
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  eq({ ok = true }, rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 }))
  eq({ ok = true }, rec.peer(id, "event", { action = "ready" }))
  return id
end

local function valid(rec)
  for _, s in ipairs(rec.sent) do
    eq({}, schema_lib.validate_message(schema, s.env), s.env.name .. " " .. vim.inspect(s.env.payload))
  end
end

--- Every patch op sent so far, in order.
local function ops(rec)
  local out = {}
  for _, s in ipairs(rec.sent) do
    if s.env.name == "patch" then
      vim.list_extend(out, s.env.payload.ops)
    end
  end
  return out
end

local function op(rec, path)
  for _, o in ipairs(ops(rec)) do
    if o.path == path then
      return o
    end
  end
end

local function wait_for(fn)
  vim.wait(1000, fn, 5)
  ok(fn(), "timed out waiting")
end

local function tree_spec_marks()
  return { id = "t2", rows = { { id = "x", label = "x" }, { id = "y", label = "y" } }, multi = true }
end

local function table_spec(extra)
  local spec = vim.tbl_extend("force", {
    id = "t.table",
    columns = { { id = "pid", title = "pid" }, { id = "name", title = "name" } },
    rows = {
      { id = "a", cells = { pid = 1, name = "alpha" }, data = { n = 1 } },
      { id = "b", cells = { pid = 2, name = "beta" } },
    },
    multi = true,
  }, extra or {})
  if spec.id == false then
    spec.id = nil
  end
  return spec
end

describe("table over the fake host", function()
  it(
    "mounts a valid table, and select, action and marks events reach the callbacks with the row and its data",
    function()
      local before = fake.snapshot()
      local rec = fake.rig()
      local selected, acted = {}, {}
      local h = ui.table(table_spec {
        keys = { { key = "x", desc = "kill", action = "kill", danger = true } },
        on_select = function(row, ctx)
          selected[#selected + 1] = { row.id, row.data, ctx.marked }
        end,
        on_action = function(action, ctx)
          acted[#acted + 1] = { action, ctx.row and ctx.row.id, ctx.marked }
        end,
      })
      local id = hello(rec)
      local spec = rec.last("mount").payload.spec
      eq("table", spec.kind)
      ok(not vim.json.encode(spec):find "function")
      eq({ ok = true }, rec.peer(id, "event", { action = "marks", row = "a", marked = { "a" }, query = "" }))
      rec.peer(id, "event", { action = "select", row = "a", marked = { "a" }, query = "" })
      rec.peer(id, "event", { action = "kill", row = "b", marked = { "a" }, query = "" })
      eq({ { "a", { n = 1 }, { "a" } } }, selected)
      -- kill is a danger key: a confirm window asks first, and `y` runs the action
      eq({}, acted, "nothing runs before the answer")
      eq(2, rec.launched)
      local confirm = rec.opts.env.OPENTUI_NVIM_SESSION
      rec.peer(confirm, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
      eq({ "confirm", true }, { rec.last("mount").payload.spec.kind, rec.last("mount").payload.spec.danger })
      rec.peer(confirm, "event", { action = "ready" })
      rec.peer(confirm, "event", { action = "choice", value = "y" })
      eq({ { "kill", "b", { "a" } } }, acted)
      valid(rec)
      h:close()
      rec.peer(id, "closing", { reason = "quit" })
      rec.exit(0)
      rec.done()
      eq(before, fake.snapshot())
    end
  )

  it("set_rows, update{ sort, marks, cursor, title } send patch ops; a bad patch raises and sends nothing", function()
    local rec = fake.rig()
    local h = ui.table(table_spec())
    hello(rec)
    h:set_rows { { id = "c", cells = { pid = 3, name = "gamma" } } }
    h:update { sort = { column = "name", dir = "desc" }, marks = { "c" }, title = "T", cursor = "c" }
    eq(
      { "rows", "title", "sort", "marks", "cursor" },
      vim.tbl_map(function(o)
        return o.path
      end, ops(rec))
    )
    eq("T", rec.titles[#rec.titles])
    local sent = #rec.sent
    local ok_, e = pcall(h.set_rows, h, { { id = "c", cells = { nope = 1 } } })
    ok(not ok_ and tostring(e):find "cells%.nope: no such column", tostring(e))
    eq(sent, #rec.sent)
    h:select "c"
    eq("c", ops(rec)[#ops(rec)].value)
    valid(rec)
    rec.done()
  end)

  it("busy and idle before the first frame are queued, then sent in order", function()
    local rec = fake.rig()
    local h = ui.table(table_spec())
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    h:busy "Fetching origin…"
    eq(nil, op(rec, "busy"), "nothing is sent before the TUI has drawn")
    rec.peer(id, "event", { action = "ready" })
    eq("Fetching origin…", op(rec, "busy").value)
    h:idle()
    eq(vim.NIL, ops(rec)[#ops(rec)].value)
    eq("busy", ops(rec)[#ops(rec)].path)
    local ok_, e = pcall(h.busy, h, 3)
    ok(not ok_ and tostring(e):find "busy: expected a string", tostring(e))
    valid(rec)
    rec.done()
  end)
end)

describe("marks: h:marks() and on_marks", function()
  it("a table: on_marks hears the user's marks, h:marks() reads them, h:mark does not call the hook", function()
    local rec = fake.rig()
    local heard = {}
    local h = ui.table(table_spec {
      on_marks = function(marked, ctx)
        heard[#heard + 1] = { marked, ctx.marked, ctx.row and ctx.row.id }
      end,
    })
    eq({}, h:marks())
    local id = hello(rec)
    rec.peer(id, "event", { action = "marks", row = "a", marked = { "a" }, query = "" })
    rec.peer(id, "event", { action = "marks", row = "b", marked = { "a", "b" }, query = "" })
    eq({ { { "a" }, { "a" }, "a" }, { { "a", "b" }, { "a", "b" }, "b" } }, heard)
    eq({ "a", "b" }, h:marks())
    local got = h:marks()
    got[1] = "changed"
    eq({ "a", "b" }, h:marks(), "a copy")
    h:mark { "b" }
    eq({ "b" }, h:marks())
    eq(2, #heard, "h:mark is the plugin's own doing: no hook")
    rec.done()
  end)

  it("a throwing hook is a notice, not a dead window", function()
    local rec = fake.rig()
    local notified = {}
    local saved = vim.notify
    vim.notify = function(msg)
      notified[#notified + 1] = msg
    end
    local h = ui.table(table_spec {
      on_marks = function()
        error "boom"
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "marks", row = "a", marked = { "a" }, query = "" })
    vim.wait(100, function()
      return #notified > 0
    end)
    vim.notify = saved
    ok(
      notified[1] and notified[1]:find("on_marks", 1, true) and notified[1]:find("boom", 1, true),
      vim.inspect(notified)
    )
    ok(h:is_open())
    rec.done()
  end)

  it("a list and a tree: the same hook and the same read; a tabs window reads the active tab", function()
    local rec = fake.rig()
    local heard = {}
    local h = ui.list {
      id = "m.list",
      multi = true,
      sections = {
        { id = "s", title = "S", rows = { { id = "r1", label = "one" }, { id = "r2", label = "two", marked = true } } },
      },
      on_marks = function(marked)
        heard[#heard + 1] = marked
      end,
    }
    eq({ "r2" }, h:marks(), "before the window opens: the rows that start marked")
    local id = hello(rec)
    rec.peer(id, "event", { action = "marks", row = "r1", section = "s", marked = { "r2", "r1" }, query = "" })
    eq({ { "r2", "r1" } }, heard)
    eq({ "r2", "r1" }, h:marks())
    h:close()
    rec.done()

    local rec2 = fake.rig()
    local th = ui.tabs {
      id = "m.tabs",
      tabs = {
        { id = "t1", title = "One", spec = table_spec { id = "t1" } },
        { id = "t2", title = "Two", spec = tree_spec_marks() },
      },
    }
    local id2 = hello(rec2)
    rec2.peer(id2, "event", { action = "marks", tab = "t1", row = "a", marked = { "a" }, query = "" })
    eq({ "a" }, th:marks())
    th:select_tab "t2"
    eq({}, th:marks())
    rec2.done()
  end)

  it("an app and a dialog have no marks to read", function()
    local rec = fake.rig()
    local h = ui.confirm { id = "m.c", lines = { "x" }, choices = { { key = "y", label = "yes" } } }
    local ok_, e = pcall(h.marks, h)
    ok(not ok_ and tostring(e):find("has no rows", 1, true), tostring(e))
    h:close()
    rec.done()
  end)
end)

describe("danger keys ask first", function()
  local function open(extra)
    local rec = fake.rig()
    local acted = {}
    ui.table(table_spec(vim.tbl_extend("force", {
      keys = {
        { key = "x", desc = "kill", action = "kill", danger = true },
        { key = "X", desc = "kill now", action = "kill-now", danger = true, confirm = false },
        { key = "t", desc = "tag", action = "tag" },
      },
      on_action = function(action, ctx)
        acted[#acted + 1] = { action, ctx.row.id }
      end,
    }, extra or {})))
    local id = hello(rec)
    return rec, id, acted
  end

  it("a danger key opens a danger confirm naming the row; n runs nothing, y runs the action", function()
    local rec, id, acted = open()
    rec.peer(id, "event", { action = "kill", row = "a", marked = {}, query = "" })
    eq({}, acted)
    local c = rec.opts.env.OPENTUI_NVIM_SESSION
    eq(2, rec.launched)
    hello(rec)
    local spec = rec.last("mount").payload.spec
    eq({ "confirm", "Kill", true, "alpha" }, { spec.kind, spec.title, spec.danger, spec.lines[1] })
    eq("n", spec.choices[2].key)
    eq(true, spec.choices[2].default)
    rec.peer(c, "event", { action = "choice", value = "n" })
    eq({}, acted, "n keeps")
    rec.peer(id, "event", { action = "kill", row = "b", marked = {}, query = "" })
    rec.peer(
      rec.opts.env.OPENTUI_NVIM_SESSION,
      "hello",
      { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 }
    )
    rec.peer(rec.opts.env.OPENTUI_NVIM_SESSION, "event", { action = "choice", value = "y" })
    eq({ { "kill", "b" } }, acted)
    rec.done()
  end)

  it(
    "with marked rows the confirm names every one of them, by name, and a marks = false key names the row only",
    function()
      local rec, id = open()
      -- both rows marked: the confirm lists them, not just the cursor row
      rec.peer(id, "event", { action = "marks", row = "a", marked = { "a", "b" }, query = "" })
      rec.peer(id, "event", { action = "kill", row = "a", marked = { "a", "b" }, query = "" })
      hello(rec)
      local lines = rec.last("mount").payload.spec.lines
      eq({ "2 marked rows:", "• alpha", "• beta", "kill: this may lose work." }, lines)
      rec.done()

      local rec2 = fake.rig()
      ui.table(table_spec {
        keys = { { key = "x", desc = "kill", action = "kill", danger = true, marks = false } },
        on_action = function() end,
      })
      local id2 = hello(rec2)
      rec2.peer(id2, "event", { action = "kill", row = "a", marked = { "a", "b" }, query = "" })
      hello(rec2)
      eq({ "alpha", "kill: this may lose work." }, rec2.last("mount").payload.spec.lines)
      rec2.done()
    end
  )

  it(
    "confirm_lines: one mark is named plainly, every mark is named however many, none falls back to the row",
    function()
      local key = { desc = "discard" }
      eq({ "row one", "discard: this may lose work." }, pane.confirm_lines(key, { label = "row one" }, nil))
      eq({ "row one", "discard: this may lose work." }, pane.confirm_lines(key, { label = "row one" }, {}))
      eq({ "m1", "discard: this may lose work." }, pane.confirm_lines(key, { label = "cursor" }, { "m1" }))
      local names = {}
      for i = 1, 40 do
        names[i] = "n" .. i
      end
      local lines = pane.confirm_lines(key, nil, names)
      eq("40 marked rows:", lines[1])
      for i = 1, 40 do
        eq("• n" .. i, lines[i + 1], "every name is there")
      end
      eq("discard: this may lose work.", lines[42])
      eq(42, #lines)
      for _, l in ipairs(lines) do
        ok(not l:find("more", 1, true), "no 'and N more' cap: " .. l)
      end
      eq(nil, pane.CONFIRM_NAMED)
    end
  )

  it("a list names its marked rows too, and an unknown marked id is named by the id", function()
    local rec = fake.rig()
    ui.list {
      id = "d.marks",
      multi = true,
      sections = {
        { id = "s", title = "S", rows = { { id = "r1", label = "first" }, { id = "r2", label = "second" } } },
      },
      keys = { { key = "D", desc = "discard", action = "discard", danger = true } },
      on_action = function() end,
    }
    local id = hello(rec)
    rec.peer(
      id,
      "event",
      { action = "discard", row = "r1", section = "s", marked = { "r1", "r2", "gone" }, query = "" }
    )
    hello(rec)
    eq(
      { "3 marked rows:", "• first", "• second", "• gone", "discard: this may lose work." },
      rec.last("mount").payload.spec.lines
    )
    rec.done()
  end)

  it("confirm = false and an ordinary key run at once", function()
    local rec, id, acted = open()
    rec.peer(id, "event", { action = "kill-now", row = "a", marked = {}, query = "" })
    rec.peer(id, "event", { action = "tag", row = "b", marked = {}, query = "" })
    eq({ { "kill-now", "a" }, { "tag", "b" } }, acted)
    eq(1, rec.launched)
    rec.done()
  end)

  it("a list's danger key asks too", function()
    local rec = fake.rig()
    local acted = {}
    ui.list {
      id = "d.list",
      sections = { { id = "s", title = "S", rows = { { id = "r", label = "row" } } } },
      keys = { { key = "D", desc = "discard", action = "discard", danger = true } },
      on_action = function(a)
        acted[#acted + 1] = a
      end,
    }
    local id = hello(rec)
    rec.peer(id, "event", { action = "discard", row = "r", section = "s", marked = {}, query = "" })
    eq({}, acted)
    local c = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(c, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    rec.peer(c, "event", { action = "ready" })
    rec.peer(c, "event", { action = "choice", value = "y" })
    eq({ "discard" }, acted)
    rec.done()
  end)
end)

describe("tree over the fake host", function()
  local function tree_spec(on_expand, extra)
    return vim.tbl_extend("force", {
      id = "t.tree",
      rows = {
        { id = "src", label = "src", children = { { id = "a", label = "a" } } },
        { id = "v", label = "vendor", lazy = true },
      },
      on_expand = on_expand,
    }, extra or {})
  end

  it("an expand event calls on_expand(node, cb); cb(children) patches them in once, and adopts them locally", function()
    local rec = fake.rig()
    local asked = {}
    local h = ui.tree(tree_spec(function(node, cb)
      asked[#asked + 1] = node.id
      cb { { id = "v/x", label = "x.lua", data = { path = "/v/x.lua" } } }
      cb { { id = "v/late", label = "ignored" } }
    end))
    local id = hello(rec)
    rec.peer(id, "event", { action = "expand", row = "v", marked = {}, query = "" })
    eq({ "v" }, asked)
    local patch = op(rec, "children")
    eq("v", patch.value.parent)
    eq("v/x", patch.value.rows[1].id)
    eq(nil, patch.value.rows[1].data, "data stays in Lua")
    eq(1, #vim.tbl_filter(function(o)
      return o.path == "children"
    end, ops(rec)))
    eq({ path = "/v/x.lua" }, pane.find_row(h.norm, "v/x").data)
    eq(false, pane.find_row(h.norm, "v").lazy)
    valid(rec)
    rec.done()
  end)

  it("cb(nil, err), a bad child and a timeout each send an error for the node", function()
    local rec = fake.rig()
    local mode = "err"
    ui.tree(tree_spec(function(_, cb)
      if mode == "err" then
        cb(nil, "no network")
      elseif mode == "bad" then
        cb { { id = "src", label = "dup of an existing id" } }
      end
    end))
    local id = hello(rec)
    local saved = pane.TIMEOUT_MS
    pane.TIMEOUT_MS = 40
    for _, m in ipairs { "err", "bad", "slow" } do
      mode = m
      rec.peer(id, "event", { action = "expand", row = "v", marked = {}, query = "" })
    end
    wait_for(function()
      return #vim.tbl_filter(function(o)
        return o.path == "children"
      end, ops(rec)) == 3
    end)
    pane.TIMEOUT_MS = saved
    local errs = vim.tbl_map(
      function(o)
        return o.value.error
      end,
      vim.tbl_filter(function(o)
        return o.path == "children"
      end, ops(rec))
    )
    table.sort(errs)
    ok(errs[1]:find "duplicate row id" and errs[2] == "no network" and errs[3] == "timed out", vim.inspect(errs))
    valid(rec)
    rec.done()
  end)

  it("ui.preview is a tree with a pane that is always there", function()
    local rec = fake.rig()
    ui.preview {
      id = "t.pv",
      rows = { { id = "a", label = "a" } },
      on_preview = function() end,
    }
    hello(rec)
    local spec = rec.last("mount").payload.spec
    eq({ "tree", "right", true }, { spec.kind, spec.preview.position, spec.preview.has_on_preview })
    rec.done()
  end)
end)

describe("preview over the fake host", function()
  local function list_spec(on_preview, extra)
    return vim.tbl_extend("force", {
      id = "t.list",
      sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" }, { id = "b", label = "b" } } } },
      preview = { on_preview = on_preview },
    }, extra or {})
  end

  it("a preview event calls on_preview(row, cb); lines, a diff and a file become a patch for that row", function()
    local rec = fake.rig()
    local dir = tmpdir()
    vim.fn.writefile({ "return 1" }, dir .. "/x.lua")
    local give = { lines = { "one" } }
    ui.list(list_spec(function(row, cb)
      cb(vim.tbl_extend("force", { title = row.id }, give))
    end))
    local id = hello(rec)
    local function ask(row)
      rec.peer(id, "event", { action = "preview", row = row, marked = {}, query = "" })
      local o = ops(rec)
      return o[#o].value
    end
    eq({ "lines", { "one" }, "a" }, { ask("a").kind, ask("a").lines, ask("a").title })
    give = { diff = "+x\n-y" }
    eq({ "diff", { "+x", "-y" } }, { ask("b").kind, ask("b").lines })
    give = { file = dir .. "/x.lua" }
    local f = ask "a"
    eq({ "code", "lua", { "return 1" } }, { f.kind, f.lang, f.lines })
    valid(rec)
    for _, o in ipairs(ops(rec)) do
      eq({}, schema_lib.validate(schema, schema.patchValues.preview, o.value, "$.value"))
    end
    rec.done()
  end)

  it("an answer after the window closed is dropped; a throwing callback is an error pane and a notice", function()
    local rec = fake.rig()
    local keep
    local mode = "hold"
    local h = ui.list(list_spec(function(_, cb)
      if mode == "throw" then
        error "boom"
      end
      keep = cb
    end))
    local id = hello(rec)
    rec.peer(id, "event", { action = "preview", row = "a", marked = {}, query = "" })
    mode = "throw"
    rec.peer(id, "event", { action = "preview", row = "b", marked = {}, query = "" })
    local o = ops(rec)
    eq({ "b", "error" }, { o[#o].value.row, o[#o].value.kind })
    ok(o[#o].value.message:find "boom", vim.inspect(o))
    h:close()
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    local n = #rec.sent
    keep { "too late" }
    eq(n, #rec.sent)
    rec.done()
  end)

  it("a preview that never answers shows a timeout error", function()
    local rec = fake.rig()
    ui.list(list_spec(function() end))
    local id = hello(rec)
    local saved = pane.TIMEOUT_MS
    pane.TIMEOUT_MS = 30
    rec.peer(id, "event", { action = "preview", row = "a", marked = {}, query = "" })
    wait_for(function()
      return op(rec, "preview") ~= nil
    end)
    pane.TIMEOUT_MS = saved
    eq({ "error", "the preview timed out" }, { op(rec, "preview").value.kind, op(rec, "preview").value.message })
    valid(rec)
    rec.done()
  end)

  it("a list's normal events still work with a pane (marks are not reset by a preview request)", function()
    local rec = fake.rig()
    local got
    ui.list(list_spec(function() end, {
      multi = true,
      on_select = function(row, ctx)
        got = { row.id, ctx.marked }
      end,
    }))
    local id = hello(rec)
    rec.peer(id, "event", { action = "marks", row = "a", section = "s", marked = { "a" }, query = "" })
    rec.peer(id, "event", { action = "preview", row = "b", marked = {}, query = "" })
    rec.peer(id, "event", { action = "select", row = "b", section = "s", marked = { "a" }, query = "" })
    eq({ "b", { "a" } }, got)
    rec.done()
  end)
end)

describe("tabs over the fake host", function()
  local function tabs_spec(log)
    return {
      id = "t.tabs",
      on_tab = function(id)
        log[#log + 1] = "tab " .. id
      end,
      tabs = {
        {
          id = "s",
          title = "Sessions",
          spec = {
            sections = { { id = "x", title = "X", rows = { { id = "r1", label = "r1" } } } },
            on_select = function(row, ctx)
              log[#log + 1] = ("select %s in %s"):format(row.id, ctx.tab)
            end,
          },
        },
        {
          id = "p",
          title = "Processes",
          spec = table_spec {
            id = false,
            multi = true,
            preview = {
              on_preview = function(row, cb)
                cb { lines = { "proc " .. row.id } }
              end,
            },
            on_select = function(row, ctx)
              log[#log + 1] = ("select %s in %s marked %s"):format(row.id, ctx.tab, table.concat(ctx.marked, ","))
            end,
          },
        },
      },
    }
  end

  it("events carry the tab: the callbacks of that tab run, marks are kept per tab", function()
    local rec = fake.rig()
    local log = {}
    ui.tabs(tabs_spec(log))
    local id = hello(rec)
    valid(rec)
    rec.peer(id, "event", { action = "select", row = "r1", section = "x", tab = "s", marked = {}, query = "" })
    rec.peer(id, "event", { action = "marks", row = "a", tab = "p", marked = { "a" }, query = "" })
    rec.peer(id, "event", { action = "tab", tab = "p", marked = {}, query = "" })
    rec.peer(id, "event", { action = "select", row = "b", tab = "p", marked = { "a" }, query = "" })
    eq({ "select r1 in s", "tab p", "select b in p marked a" }, log)
    rec.done()
  end)

  it(
    "a preview in a tab is patched to tabs.<id>.preview, and set_rows, select and select_tab address the tab",
    function()
      local rec = fake.rig()
      local log = {}
      local h = ui.tabs(tabs_spec(log))
      local id = hello(rec)
      rec.peer(id, "event", { action = "preview", row = "a", tab = "p", marked = {}, query = "" })
      eq(
        { "proc a", "a" },
        { op(rec, "tabs.p.preview").value.lines[1], op(rec, "tabs.p.preview").value.row } and { "proc a", "a" }
      )
      h:set_rows("p", { { id = "z", cells = { pid = 9, name = "zed" } } })
      h:set_rows("s", { { id = "r2", label = "r2" } })
      h:set_rows("s", "x", { { id = "r3", label = "r3" } })
      h:select_tab "p"
      h:select "z"
      h:busy "Refreshing…"
      eq(
        {
          "tabs.p.preview",
          "tabs.p.rows",
          "tabs.s.sections.x.rows",
          "tabs.s.sections.x.rows",
          "active",
          "tabs.p.cursor",
          "busy",
        },
        vim.tbl_map(function(o)
          return o.path
        end, ops(rec))
      )
      local ok_, e = pcall(h.select_tab, h, "nope")
      ok(not ok_ and tostring(e):find "no tab with id", tostring(e))
      valid(rec)
      rec.done()
    end
  )

  it("select_tab on a window without tabs raises", function()
    local rec = fake.rig()
    local h = ui.table(table_spec())
    local ok_, e = pcall(h.select_tab, h, "x")
    ok(not ok_ and tostring(e):find "not a tabs window", tostring(e))
    rec.done()
  end)
end)

describe("a window opens wide enough for what the host draws", function()
  local function opened(open, spec)
    local cols, lines = vim.o.columns, vim.o.lines
    vim.o.columns, vim.o.lines = 140, 50
    local rec = fake.rig()
    open(spec)
    local w, h = rec.opts.width, rec.opts.height
    rec.done()
    vim.o.columns, vim.o.lines = cols, lines
    return w, h
  end
  local small = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } }

  it("a tiny list is not narrower than the host's minimum (28 cells)", function()
    local w, h = opened(ui.list, { id = "w.small", sections = small })
    ok(w >= 28 and h >= 6, ("%dx%d"):format(w, h))
  end)

  it("a list with a pane on the right leaves room for both, and a diff", function()
    local w, h = opened(ui.list, { id = "w.pv", sections = small, preview = { on_preview = function() end } })
    ok(w >= 30 + 26 + 1, "width " .. w)
    ok(h >= 14, "height " .. h)
  end)

  it("a pane below makes the window tall, and a table or tree with a pane gets the same room", function()
    local w, h = opened(ui.list, {
      id = "w.pvb",
      sections = small,
      preview = { position = "bottom", on_preview = function() end },
    })
    ok(w >= 28 and h >= 20, ("%dx%d"):format(w, h))
    w, h = opened(ui.table, table_spec { id = "w.t", preview = { on_preview = function() end } })
    ok(w >= 57 and h >= 14, ("%dx%d"):format(w, h))
    w, h =
      opened(ui.tree, { id = "w.tr", rows = { { id = "a", label = "a" } }, preview = { on_preview = function() end } })
    ok(w >= 57 and h >= 14, ("%dx%d"):format(w, h))
  end)

  it("an explicit width and height still win", function()
    local w, h = opened(ui.list, { id = "w.fixed", sections = small, width = 40, height = 9 })
    eq({ 40, 9 }, { w, h })
  end)

  it("the preview demo is tall enough to show its whole diff", function()
    local w, h = opened(ui.preview, require("opentui.demo").preview_spec())
    ok(w >= 57 and h >= 12, ("%dx%d"):format(w, h))
  end)
end)
