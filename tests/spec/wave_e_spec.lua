-- Wave E: <A-x> keys, hide_count, free_keys, a preview that gives way to the body, markdown and styled
-- preview text, tabs added and removed at runtime, h:focus(). Validation with field paths, the wire
-- against the schema, the handle over the fake host. Reducers and frames: ts/test/wave_e_small.test.ts.
local specs = require "opentui.spec"
local pane = require "opentui.pane"
local keys = require "opentui.keys"
local ui = require "opentui.ui"
local fake = require "fake_host"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local ROW = { id = "r", label = "row" }
local function list(extra)
  return vim.tbl_extend("force", { id = "l", sections = { { id = "s", title = "S", rows = { ROW } } } }, extra or {})
end
local function table_spec(extra)
  return vim.tbl_extend("force", {
    id = "t",
    columns = { { id = "c", title = "C" } },
    rows = { { id = "a", cells = { c = "x" } } },
  }, extra or {})
end
local function valid(kind, wire)
  eq({}, schema_lib.validate(schema, schema.specs[kind], wire, "$.spec"), kind .. " " .. vim.inspect(wire))
end
local function hello(rec)
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
  rec.peer(id, "event", { action = "ready" })
  return id
end

describe("<A-x> keys", function()
  it("map to the TUI's A-x, case kept, named keys allowed, Esc and nonsense refused", function()
    eq("A-x", keys.to_tui "<A-x>")
    eq("A-x", keys.to_tui "<M-x>")
    eq("A-x", keys.to_tui "<a-x>")
    eq("A-X", keys.to_tui "<A-X>")
    eq("A-return", keys.to_tui "<A-CR>")
    eq("A-tab", keys.to_tui "<A-Tab>")
    eq(nil, keys.to_tui "<A-Esc>")
    eq(nil, keys.to_tui "<A-Bogus>")
    eq(nil, keys.to_tui "<A- >")
  end)

  it("legends keep them as text", function()
    eq("<A-x>", keys.icon "<A-x>")
  end)

  it("a plugin key may be <A-x> in a list, a table and a tree; the notation does not collide with plain x", function()
    local k = { { key = "<A-x>", desc = "extra", action = "extra" }, { key = "x", desc = "plain", action = "plain" } }
    eq("<A-x>", specs.normalize(list { keys = k }).keys[1].key)
    eq("<A-x>", pane.normalize("table", table_spec { keys = k }).keys[1].key)
    eq("<A-x>", pane.normalize("tree", { id = "tr", rows = { ROW }, keys = k }).keys[1].key)
    eq(false, keys.is_reserved("<A-j>", false))
  end)

  it("S is the table's own key now (reverse)", function()
    local ok_, e = pcall(pane.normalize, "table", table_spec { keys = { { key = "S", desc = "x", action = "x" } } })
    ok(not ok_ and tostring(e):find("keys[1].key", 1, true), tostring(e))
  end)
end)

describe("section.hide_count", function()
  it("is validated, sent, and refused when it is not a boolean", function()
    local n = specs.normalize(list { sections = { { id = "s", title = "S", hide_count = true, rows = { ROW } } } })
    eq(true, n.sections[1].hide_count)
    local w = specs.wire(n)
    eq(true, w.sections[1].hide_count)
    valid("list", w)
    local ok_, e =
      pcall(specs.normalize, list { sections = { { id = "s", title = "S", hide_count = "no", rows = { ROW } } } })
    ok(not ok_ and tostring(e):find("sections[1].hide_count: expected boolean", 1, true), tostring(e))
  end)
end)

describe("free_keys", function()
  it("hands p and g to the plugin; any other name is refused with the path", function()
    local n = specs.normalize(list { free_keys = { "g", "g", "p" } })
    eq({ "g", "p" }, n.free_keys)
    local w = specs.wire(n)
    eq({ "g", "p" }, w.free_keys)
    valid("list", w)
    local ok_, e = pcall(specs.normalize, list { free_keys = { "g", "j" } })
    ok(not ok_ and tostring(e):find("free_keys[2]: expected one of p, g", 1, true), tostring(e))
    ok_, e = pcall(specs.normalize, list { free_keys = "g" })
    ok(not ok_ and tostring(e):find("free_keys: expected a list", 1, true), tostring(e))
  end)

  it("a plugin key on g is refused until g is freed, in a list, a table and a tree", function()
    local k = { { key = "g", desc = "goto", action = "goto" } }
    local ok_ = pcall(specs.normalize, list { keys = k })
    eq(false, ok_)
    eq("g", specs.normalize(list { keys = k, free_keys = { "g" } }).keys[1].key)
    eq(false, (pcall(pane.normalize, "table", table_spec { keys = k })))
    eq("g", pane.normalize("table", table_spec { keys = k, free_keys = { "g" } }).keys[1].key)
    eq(false, (pcall(pane.normalize, "tree", { id = "tr", rows = { ROW }, keys = k })))
    eq("g", pane.normalize("tree", { id = "tr", rows = { ROW }, keys = k, free_keys = { "g" } }).keys[1].key)
  end)

  it("<Tab> is freeable in a tree and a table; without it the key is refused", function()
    local k = { { key = "<Tab>", desc = "scope", action = "scope" } }
    eq(false, (pcall(pane.normalize, "tree", { id = "tr", rows = { ROW }, keys = k })))
    local n = pane.normalize("tree", { id = "tr", rows = { ROW }, keys = k, free_keys = { "<Tab>" } })
    eq("<Tab>", n.keys[1].key)
    valid("tree", pane.wire(n))
    eq("<Tab>", pane.normalize("table", table_spec { keys = k, free_keys = { "<Tab>" } }).keys[1].key)
    eq(true, require("opentui.ui").features.free_keys_tab)
  end)

  it("a plugin key on p needs the preview and the free key; the pane's scroll keys stay the pane's", function()
    local preview = { position = "right", on_preview = function() end }
    local k = { { key = "p", desc = "pause", action = "pause" } }
    eq(false, (pcall(pane.normalize, "table", table_spec { keys = k, preview = preview })))
    local n = pane.normalize("table", table_spec { keys = k, preview = preview, free_keys = { "p" } })
    eq("p", n.keys[1].key)
    valid("table", pane.wire(n))
    eq(false, (pcall(
      pane.normalize,
      "table",
      table_spec {
        keys = { { key = "<C-f>", desc = "x", action = "x" } },
        preview = preview,
        free_keys = { "p" },
      }
    )))
  end)
end)

describe("preview body_first", function()
  it("is sent for an inline preview and for ui.preview, and must be a boolean", function()
    local n = pane.normalize("table", table_spec { preview = { on_preview = function() end, body_first = true } })
    eq(true, n.preview.body_first)
    local w = pane.wire(n)
    eq(true, w.preview.body_first)
    valid("table", w)
    local p = pane.normalize("preview", { id = "p", rows = { ROW }, on_preview = function() end, body_first = true })
    eq(true, p.preview.body_first)
    local ok_, e =
      pcall(pane.normalize, "table", table_spec { preview = { on_preview = function() end, body_first = "yes" } })
    ok(not ok_ and tostring(e):find("preview.body_first: expected boolean", 1, true), tostring(e))
  end)
end)

describe("preview content: markdown and styled", function()
  local function content(value)
    return pane.content("row", value)
  end

  it("markdown is text or lines, and its wire is valid", function()
    local c = content { markdown = "# Title\nsome **bold**" }
    eq("markdown", c.kind)
    eq({ "# Title", "some **bold**" }, c.lines)
    local w = pane.wire_content(c)
    eq({ "# Title", "some **bold**" }, w.lines)
    eq({}, schema_lib.validate(schema, schema.patchValues.preview, w, "$.value"))
    eq("markdown", content({ markdown = { "a", "b" }, title = "T" }).kind)
    eq("T", content({ markdown = { "a" }, title = "T" }).title)
    eq("empty", content({ markdown = "" }).kind)
    eq("error", content({ markdown = 5 }).kind)
  end)

  it("styled is lines of pieces with a colour name; the wire is valid and a bad token says which", function()
    local c = content { styled = { { { "deleted ", "danger" }, { "cwd" } }, "plain", { { t = "x", hl = "ok" } } } }
    eq("styled", c.kind)
    eq(
      { { { t = "deleted ", hl = "danger" }, { t = "cwd" } }, { { t = "plain" } }, { { t = "x", hl = "ok" } } },
      c.segs
    )
    local w = pane.wire_content(c)
    eq({}, schema_lib.validate(schema, schema.patchValues.preview, w, "$.value"), vim.inspect(w))
    local bad = content { styled = { { { "x", "Normal" } } } }
    eq("error", bad.kind)
    ok(bad.message:find("line 1 piece 1: unknown token", 1, true), bad.message)
    eq("error", content({ styled = "text" }).kind)
    eq("error", content({ styled = { 5 } }).kind)
    eq("empty", content({ styled = {} }).kind)
  end)
end)

describe("tabs added and removed at runtime", function()
  local function tabs()
    return pane.normalize("tabs", {
      id = "w",
      tabs = {
        { id = "a", title = "A", spec = list { id = "a" } },
        { id = "b", title = "B", spec = table_spec { id = "b" } },
      },
    })
  end
  local NEW = { id = "n", title = "New", spec = { rows = { ROW } } }

  it("add_tab normalises like a tab at open time, places it, and the op carries its wire form", function()
    local norm = tabs()
    local ops = pane.patch_ops(norm, { add_tab = NEW })
    eq(3, #norm.tabs)
    eq("n", norm.tabs[3].id)
    eq("tree", norm.tabs[3].spec.kind)
    eq("tab_add", ops[1].path)
    eq(
      { "n", "New", 3, "tree" },
      { ops[1].value.tab.id, ops[1].value.tab.title, ops[1].value.index, ops[1].value.tab.spec.kind }
    )
    eq(1, #ops)
    ops = pane.patch_ops(norm, { add_tab = vim.tbl_extend("force", NEW, { id = "m", index = 1, select = true }) })
    eq("m", norm.tabs[1].id)
    eq("m", norm.active)
    eq({ "tab_add", "active" }, { ops[1].path, ops[2].path })
  end)

  it("add_tab says why not: duplicate id, dotted id, bad index, too many, unknown field, bad spec", function()
    local function bad(norm, t, want)
      local ok_, e = pcall(pane.patch_ops, norm, { add_tab = t })
      ok(not ok_ and tostring(e):find(want, 1, true), tostring(e))
    end
    local norm = tabs()
    bad(norm, vim.tbl_extend("force", NEW, { id = "a" }), "patch.add_tab.id: duplicate tab id")
    bad(norm, vim.tbl_extend("force", NEW, { id = "x.y" }), "cannot contain a dot")
    bad(norm, vim.tbl_extend("force", NEW, { index = 9 }), "patch.add_tab.index: expected a whole number from 1 to 3")
    bad(norm, vim.tbl_extend("force", NEW, { colour = 1 }), "patch.add_tab.colour: unknown field")
    bad(norm, { id = "z", title = "Z", spec = { rows = "x" } }, "patch.add_tab.spec")
    bad(norm, "tab", "patch.add_tab: expected a table")
    eq(2, #norm.tabs, "nothing was added by a refused patch")
    for i = 3, 9 do
      pane.patch_ops(norm, { add_tab = { id = "t" .. i, title = "T", spec = { rows = { ROW } } } })
    end
    eq(9, #norm.tabs)
    bad(norm, NEW, "at most 9 tabs")
  end)

  it("remove_tab drops it; the active tab goes to the right neighbour, else the left; the last stays", function()
    local norm = tabs()
    pane.patch_ops(norm, { add_tab = NEW })
    norm.active = "b"
    local ops = pane.patch_ops(norm, { remove_tab = "b" })
    eq({ { path = "tab_remove", value = "b" } }, ops)
    eq("n", norm.active)
    pane.patch_ops(norm, { remove_tab = "n" })
    eq("a", norm.active)
    local ok_, e = pcall(pane.patch_ops, norm, { remove_tab = "a" })
    ok(not ok_ and tostring(e):find("the only tab", 1, true), tostring(e))
    ok_, e = pcall(pane.patch_ops, tabs(), { remove_tab = "nope" })
    ok(not ok_ and tostring(e):find('no tab with id "nope"', 1, true), tostring(e))
  end)

  it("a patch removes first, then adds, then the rest: swapping a tab by id works", function()
    local norm = tabs()
    local ops =
      pane.patch_ops(norm, { remove_tab = "b", add_tab = { id = "b", title = "B2", spec = { rows = { ROW } } } })
    eq({ "tab_remove", "tab_add" }, { ops[1].path, ops[2].path })
    eq("tree", norm.tabs[2].spec.kind)
  end)

  it("the handle has add_tab and remove_tab, only for tabs, and the TUI is told", function()
    local rec = fake.rig()
    local h = ui.tabs {
      id = "w.tabs",
      tabs = {
        { id = "a", title = "A", spec = list { id = "a" } },
        { id = "b", title = "B", spec = table_spec { id = "b" } },
      },
    }
    hello(rec)
    h:add_tab { id = "n", title = "New", spec = { rows = { ROW } }, select = true }
    h:remove_tab "a"
    local paths = {}
    for _, s in ipairs(rec.sent) do
      if s.env.name == "patch" then
        for _, o in ipairs(s.env.payload.ops) do
          paths[#paths + 1] = o.path
        end
      end
    end
    eq({ "tab_add", "active", "tab_remove" }, paths)
    for _, s in ipairs(rec.sent) do
      eq({}, schema_lib.validate_message(schema, s.env))
    end
    h:close()
    rec.done()

    local rec2 = fake.rig()
    local l = ui.list(list())
    local ok_, e = pcall(l.add_tab, l, NEW)
    ok(not ok_ and tostring(e):find("not a tabs window", 1, true), tostring(e))
    ok_, e = pcall(l.remove_tab, l, "a")
    ok(not ok_ and tostring(e):find("not a tabs window", 1, true), tostring(e))
    l:close()
    rec2.done()
  end)
end)

describe("h:focus()", function()
  it("takes the window back when a closing notice moves focus on after the call, and does it more than once", function()
    local rec = fake.rig()
    local h = ui.list(list())
    hello(rec)
    local win = rec.float.win
    vim.cmd "new"
    local other = vim.api.nvim_get_current_win()
    ok(win ~= other)
    h:focus()
    eq(win, vim.api.nvim_get_current_win())
    -- a notice that was closing steals focus right after
    vim.api.nvim_set_current_win(other)
    vim.wait(ui.FOCUS_RETRY_MS * 4, function()
      return vim.api.nvim_get_current_win() == win
    end, 5)
    eq(win, vim.api.nvim_get_current_win(), "the retry took the window back")
    vim.cmd "stopinsert"
    h:close()
    vim.api.nvim_win_close(other, true)
    rec.done()
  end)

  it("does nothing to a window that was closed in between", function()
    local rec = fake.rig()
    local h = ui.list(list())
    hello(rec)
    h:focus()
    h:close()
    vim.wait(ui.FOCUS_RETRY_MS * 3)
    ok(true)
    rec.done()
  end)
end)
