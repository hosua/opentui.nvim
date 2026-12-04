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
    ok(err:find("select_desc: expected non-empty string", 1, true) == 1, err)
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

--- The shapes keymap-helper's list needs: groups in a section, `▾ Title (N)  ·  subtitle`, a styled intro.
local function km_rows(list, prefix)
  local out = {}
  for i, r in ipairs(list) do
    out[i] = { id = ("%s%d"):format(prefix, i), mode = r[1], lhs = r[2], label = r[3], kind = "map" }
  end
  return out
end

local function km_spec(extra)
  return vim.tbl_extend("force", {
    id = "kh.list",
    title = "Keymaps",
    columns = "auto",
    search = true,
    section_style = "inline",
    row_columns = { mode = 5, lhs_max = 22 },
    label_min = 24,
    max_width = 96,
    intro_title = "How to read this list",
    intro = {
      {
        segs = {
          { "<leader>       ", "key" },
          { "␣ (Space)    ", "mode" },
          { 'vim.g.mapleader = " "', "desc" },
        },
      },
      "",
      {
        segs = {
          { "Modes   ", "section" },
          { "n", "mode" },
          { "ormal", "desc" },
          { " · ", "desc", true },
          { "i", "mode" },
          { "nsert", "desc" },
        },
        hang = 8,
      },
    },
    sections = {
      {
        id = "s1",
        title = "Custom",
        subtitle = "lua/mappings.lua",
        groups = {
          {
            id = "g1",
            title = "General",
            rows = km_rows({ { "n", ";", "enter command mode" }, { "n,x", "<leader>q", "quit the window" } }, "a"),
          },
          { id = "g2", title = "Splits", rows = km_rows({ { "n", "<leader>sv", "split vertically" } }, "b") },
        },
      },
      {
        id = "s2",
        title = "Default",
        collapsed = true,
        groups = { { id = "g3", rows = km_rows({ { "n", "Y", "yank to end of line" } }, "c") } },
      },
    },
  }, extra or {})
end

describe("groups, subtitle and the inline layout fields", function()
  it("normalise, keep one flat row list, and go on the wire as counts", function()
    local n = specs.normalize(km_spec())
    local s1 = n.sections[1]
    eq(3, #s1.rows)
    eq({ "General", "Splits" }, { s1.groups[1].title, s1.groups[2].title })
    eq("lua/mappings.lua", s1.subtitle)
    local w = specs.wire(n)
    eq(
      { { id = "g1", title = "General", count = 2 }, { id = "g2", title = "Splits", count = 1 } },
      w.sections[1].groups
    )
    eq(3, #w.sections[1].rows)
    eq("inline", w.section_style)
    eq({ mode = 5, lhs_max = 22 }, w.row_columns)
    eq("How to read this list", w.intro_title)
    valid("list", w)
    eq(nil, w.sections[1].rows[1].data)
  end)

  it("find_row, set_marks and the row ids reach rows inside groups", function()
    local n = specs.normalize(km_spec())
    local r, sec = specs.find_row(n, "b1")
    eq("<leader>sv", r.lhs)
    eq("s1", sec.id)
  end)

  it("an intro line may be styled segments; the segments become { t, hl, sep }", function()
    local n = specs.normalize(km_spec())
    eq({ t = "<leader>       ", hl = "key" }, n.intro[1].segs[1])
    eq({ t = " · ", hl = "desc", sep = true }, n.intro[3].segs[4])
    eq(8, n.intro[3].hang)
    eq("", n.intro[2])
  end)

  it("raises with the field path", function()
    local function bad(mutate, path, msg)
      local s = km_spec()
      mutate(s)
      local n, err = specs.check(s)
      eq(nil, n)
      ok(err:find(path, 1, true) == 1, ("starts with %q: %s"):format(path, err))
      if msg then
        ok(err:find(msg, 1, true), err)
      end
    end
    bad(function(s)
      s.sections[1].rows = {}
    end, "sections[1].groups", "rows or groups, not both")
    bad(function(s)
      s.sections[1].groups[2].id = "g1"
    end, "sections[1].groups[2].id", "duplicate group id")
    bad(function(s)
      s.sections[1].groups[2].rows[1].id = "a1"
    end, "sections[1].groups[2].rows[1].id", "duplicate row id")
    bad(function(s)
      s.sections[1].groups[1].rows = "loading"
    end, "sections[1].groups[1].rows")
    bad(function(s)
      s.sections[1].groups[1].color = "red"
    end, "sections[1].groups[1].color", "unknown field")
    bad(function(s)
      s.section_style = "tight"
    end, "section_style", 'expected "block" or "inline"')
    bad(function(s)
      s.row_columns = { mode = 0 }
    end, "row_columns.mode", "whole number")
    bad(function(s)
      s.row_columns = { width = 3 }
    end, "row_columns.width", "unknown field")
    bad(function(s)
      s.label_min = "24"
    end, "label_min", "whole number")
    bad(function(s)
      s.max_width = 0
    end, "max_width", "whole number")
    bad(function(s)
      s.intro[1].segs[1] = { "x", "nope" }
    end, "intro[1].segs[1][2]", "unknown token")
    bad(function(s)
      s.intro[3].hang = -1
    end, "intro[3].hang", "whole number")
    bad(function(s)
      s.intro[3].segs[2] = { t = 1 }
    end, "intro[3].segs[2].t", "expected")
  end)

  it("set_rows on a grouped section is refused with a pointer to groups; a groups patch replaces the runs", function()
    local n = specs.normalize(km_spec())
    local ok_, err = pcall(specs.set_rows, n, "s1", {})
    eq(false, ok_)
    ok(tostring(err):find("has groups: send `groups`", 1, true), err)
    local op =
      specs.set_groups(n, "s1", { { id = "n1", title = "New", rows = km_rows({ { "i", "<C-s>", "save" } }, "z") } })
    eq("sections.s1.groups", op.path)
    eq({ { id = "n1", title = "New", count = 1 } }, op.value.groups)
    eq(1, #op.value.rows)
    eq(1, #n.sections[1].rows)
    -- plain rows into a grouped patch, or groups into a plain section, say which to use
    local ok2, err2 = pcall(specs.patch_ops, n, { sections = { s2 = { rows = {} } } })
    eq(false, ok2)
    ok(tostring(err2):find("has groups", 1, true), err2)
    local plain = specs.normalize(list())
    local ok3, err3 = pcall(specs.set_groups, plain, "s", {})
    eq(false, ok3)
    ok(tostring(err3):find("plain rows", 1, true), err3)
  end)

  it("a row in a new group may not reuse an id from another section", function()
    local n = specs.normalize(km_spec())
    local ok_, err = pcall(specs.set_groups, n, "s1", { { id = "n", rows = { { id = "c1", label = "dup" } } } })
    eq(false, ok_)
    ok(tostring(err):find("duplicate row id", 1, true), err)
  end)
end)

describe("list_layout.estimate matches the old keymap renderer", function()
  local layout = require "opentui.list_layout"
  local function fixture()
    local function rows(list, prefix)
      return km_rows(list, prefix)
    end
    return {
      id = "kh",
      section_style = "inline",
      row_columns = { mode = 5, lhs_max = 22 },
      label_min = 24,
      max_width = 96,
      intro = {
        {
          segs = {
            { '    <leader>       ␣ (Space)    vim.g.mapleader = " "', "desc" },
          },
        },
      },
      sections = {
        {
          id = "1",
          title = "Custom",
          subtitle = "lua/mappings.lua",
          groups = {
            {
              id = "g1",
              title = "General",
              rows = rows({
                { "n", ";", "enter command mode" },
                { "n,x", "<leader>q", "quit the window, or the editor when it is the last one" },
                { "n", "<leader>⏎", "clear search highlight" },
                { "n", "<C-s>", "save the file" },
              }, "a"),
            },
            {
              id = "g2",
              title = "Splits",
              rows = rows({
                { "n", "<leader>sv", "split vertically" },
                { "n", "<leader>sh", "split horizontally" },
                { "n", "<A-h>", "focus the left split" },
              }, "b"),
            },
            {
              id = "g3",
              title = "Git",
              rows = rows(
                { { "n", "<leader>gb", "blame the current line" }, { "n", "<leader>gd", "diff against HEAD" } },
                "c"
              ),
            },
          },
        },
        {
          id = "2",
          title = "Plugins",
          subtitle = "set by plugins",
          groups = {
            {
              id = "g4",
              title = "Telescope",
              rows = rows({
                { "n", "<leader>ff", "find files" },
                { "n", "<leader>fg", "live grep" },
                { "n", "<leader>fb", "buffers" },
              }, "d"),
            },
            {
              id = "g5",
              title = "Sessions",
              rows = rows({
                { "n", "<leader>ss", "save session" },
                { "n", "<leader>sr", "restore session" },
                { "n", "<leader>sd", "delete a session and every file it remembered" },
              }, "e"),
            },
          },
        },
        {
          id = "3",
          title = "Default",
          subtitle = "everything else with a description",
          collapsed = true,
          groups = { { id = "g6", rows = rows({ { "n", "Y", "yank to end of line" } }, "f") } },
        },
      },
    }
  end

  -- the old renderer's window widths at 100, 140 and 200 columns (its `avail` is columns - 6):
  -- 94 and 134 fill the screen with two columns; 154 is two columns of the widest line (76)
  it("gives the old widths at 100, 140 and 200 columns", function()
    local n = specs.normalize(fixture())
    for cols, want in pairs { [100] = 94, [140] = 134, [200] = 154 } do
      local w = layout.estimate(n, { avail = cols - 6 })
      eq(want + 2, w, ("at %d columns"):format(cols))
    end
  end)

  it("one column when the window cannot hold two", function()
    local n = specs.normalize(fixture())
    local w, h = layout.estimate(n, { avail = 60 })
    ok(w <= 62, w)
    local _, h2 = layout.estimate(n, { avail = 200 })
    ok(h > h2, "one column is taller than two")
  end)

  it("columns = 1 stays one column however wide the screen is", function()
    local n = specs.normalize(vim.tbl_extend("force", fixture(), { columns = 1 }))
    local w = layout.estimate(n, { avail = 300 })
    ok(w <= 96 + 2, w)
  end)

  it("specs.estimate uses it for an inline list and keeps the old estimate for a plain one", function()
    local n = specs.normalize(fixture())
    local w, h = specs.estimate(n, { avail = 94 })
    eq({ 96, h }, { w, h })
    local plain = specs.normalize(list())
    eq({ 26, 5 }, { specs.estimate(plain) })
  end)
end)

describe("a form as the body of a tab", function()
  local fake = require "fake_host"

  local function tabs_spec(log)
    return {
      id = "t.tabs",
      tabs = {
        { id = "s", title = "Sessions", spec = { sections = { { id = "x", title = "X", rows = { ROW } } } } },
        {
          id = "set",
          title = "Settings",
          spec = {
            fields = {
              { id = "auto", label = "Autoload", type = "toggle", value = false },
              { id = "mode", label = "Mode", type = "choice", choices = { "ask", "last" }, value = "ask" },
              { id = "every", label = "Every", type = "number", value = 5, min = 1, max = 60 },
            },
            on_change = function(id, value, ctx)
              log[#log + 1] = ("change %s=%s in %s"):format(id, tostring(value), ctx.tab)
            end,
            on_submit = function(values, ctx)
              log[#log + 1] = ("submit %s/%s/%d in %s"):format(
                tostring(values.auto),
                values.mode,
                values.every,
                ctx.tab
              )
            end,
          },
        },
      },
    }
  end

  it("is told from its fields, normalised and sent in the tab's wire form", function()
    local n = pane.normalize("tabs", tabs_spec {})
    eq("form", n.tabs[2].spec.kind)
    local w = pane.wire(n)
    eq("form", w.tabs[2].spec.kind)
    eq(3, #w.tabs[2].spec.fields)
    eq(true, w.tabs[2].spec.has_on_change)
    valid("tabs", w)
  end)

  it("a bad field raises with the tab's path", function()
    local s = tabs_spec {}
    s.tabs[2].spec.fields[1].type = "slider"
    local n, err = pane.check("tabs", s)
    eq(nil, n)
    ok(err:find("tabs[2].spec.fields[1].type", 1, true) == 1, err)
    local s2 = tabs_spec {}
    s2.tabs[2].spec.rows = {}
    local _, err2 = pane.check("tabs", s2)
    ok(err2:find("tabs[2].spec", 1, true) == 1 and err2:find("unknown field", 1, true), err2)
  end)

  it("change and submit events run the tab's callbacks with the tab id", function()
    local rec = fake.rig()
    local log = {}
    ui.tabs(tabs_spec(log))
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    rec.peer(id, "event", { action = "ready" })
    rec.peer(id, "event", { action = "change", row = "auto", value = true, tab = "set", marked = {}, query = "" })
    rec.peer(id, "event", { action = "change", row = "mode", value = "last", tab = "set", marked = {}, query = "" })
    rec.peer(
      id,
      "event",
      { action = "submit", value = { auto = true, mode = "last", every = 9 }, tab = "set", marked = {}, query = "" }
    )
    eq({ "change auto=true in set", "change mode=last in set", "submit true/last/9 in set" }, log)
    rec.done()
  end)

  it("a value of the wrong type is refused and the callback does not run", function()
    local rec = fake.rig()
    local log = {}
    ui.tabs(tabs_spec(log))
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    rec.peer(id, "event", { action = "ready" })
    rec.peer(id, "event", { action = "change", row = "auto", value = "yes", tab = "set", marked = {}, query = "" })
    eq({}, log)
    rec.done()
  end)

  it("h:update sets values on the tab, and the patch goes out under tabs.<id>.values", function()
    local rec = fake.rig()
    local h = ui.tabs(tabs_spec {})
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    rec.peer(id, "event", { action = "ready" })
    h:update { tabs = { set = { values = { auto = true } } } }
    local found
    for _, s in ipairs(rec.sent) do
      if s.env.name == "patch" then
        for _, o in ipairs(s.env.payload.ops) do
          if o.path == "tabs.set.values" then
            found = o.value
          end
        end
      end
    end
    eq({ auto = true }, found)
    local ok_, err = pcall(h.update, h, { tabs = { set = { rows = {} } } })
    eq(false, ok_)
    ok(tostring(err):find("unknown field", 1, true), err)
    rec.done()
  end)

  it("the window is as wide as the form needs", function()
    local n = pane.normalize("tabs", tabs_spec {})
    local w = pane.estimate(n)
    ok(w >= 40, tostring(w))
  end)

  it("the flag is on", function()
    eq(true, ui.features.form_tab)
  end)
end)

describe("wave D review fixes", function()
  it("select_desc must be a non-empty string", function()
    local n, err = specs.check(list { select_desc = "" })
    eq(nil, n)
    ok(err:find("select_desc: expected non-empty string", 1, true) == 1, err)
    local _, e2 = pane.check("tree", { id = "t", select_desc = "", rows = { ROW } })
    ok(e2:find("select_desc: expected non-empty string", 1, true) == 1, e2)
  end)

  it("a top_right stack is capped to the screen: the oldest toast goes, the rest re-layout at once", function()
    local notify = require "opentui.notify"
    local wins = {}
    for i = 1, 12 do
      wins[i] = ui.toast({ "toast " .. i, "second line" }, { position = "top_right", timeout_ms = 5000 })
    end
    local live = notify.stacked "top_right"
    local last = vim.api.nvim_win_get_config(live[#live])
    ok(last.row + last.height + 2 <= vim.o.lines - 2, "the newest fits on screen")
    ok(#live < 12, "some were dropped")
    eq(wins[12].win, live[#live])
    eq(false, wins[1].is_open())
    -- closing one re-lays out synchronously (no schedule)
    local first = live[1]
    local second = live[2]
    vim.api.nvim_win_close(first, true)
    eq(0, vim.api.nvim_win_get_config(second).row)
    for _, t in ipairs(wins) do
      t.close()
    end
  end)
end)
