--- The `keys` table on every modal kind: notice, toast (focusable), confirm, input, form and app.
--- One table binds the key, feeds the legend and names the action.
local ui = require "opentui.ui"
local dialog = require "opentui.dialog"
local app = require "opentui.app"
local modal_keys = require "opentui.modal_keys"
local fake = require "fake_host"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

local function hello(rec)
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
  rec.peer(id, "event", { action = "ready" })
  return id
end

local KEYS = {
  { key = "s", desc = "stage", action = "stage" },
  { key = "<C-d>", desc = "discard", action = "discard", danger = true },
}

describe("modal_keys", function()
  it("normalizes a keys list and keeps the fields", function()
    local k = modal_keys.normalize(KEYS, "keys", { kind = "confirm" })
    eq("stage", k[1].action)
    eq(true, k[2].danger)
    eq({}, modal_keys.normalize(nil, "keys", { kind = "confirm" }))
  end)

  it("wire has no functions and is nil when empty", function()
    eq(nil, modal_keys.wire {})
    eq("stage", modal_keys.wire(modal_keys.normalize(KEYS, "keys", { kind = "confirm" }))[1].action)
  end)

  it("entries are the legend's, with icons", function()
    local e = modal_keys.entries(
      modal_keys.normalize({ { key = "<CR>", desc = "open", action = "o" } }, "keys", { kind = "notice" })
    )
    eq({ { "⏎", "open" } }, e)
  end)

  it("rejects bad keys with the path", function()
    raises(function()
      modal_keys.normalize({ { key = "s", desc = "x" } }, "keys", { kind = "confirm" })
    end, "keys[1].action")
    raises(function()
      modal_keys.normalize({ { key = "j", desc = "x", action = "a" } }, "keys", { kind = "confirm" })
    end, 'keys[1].key: "j" is a standard navigation key')
    raises(function()
      modal_keys.normalize(
        { { key = "s", desc = "x", action = "a" }, { key = "s", desc = "y", action = "b" } },
        "keys",
        { kind = "app" }
      )
    end, 'keys[2].key: duplicate key "s"')
    raises(function()
      modal_keys.normalize({ { key = "x", desc = "x", action = "a" } }, "keys", { kind = "input" })
    end, "would be typed into the input")
    raises(function()
      modal_keys.normalize({ { key = "x", desc = "x", action = "a" } }, "keys", { kind = "form" })
    end, "would be typed into the form")
    raises(function()
      modal_keys.normalize({ { key = "<F5>", desc = "x", action = "a" } }, "keys", { kind = "app" })
    end, "unsupported key")
    raises(function()
      modal_keys.normalize("s", "keys", { kind = "app" })
    end, "keys:")
  end)

  it("a chord is fine in an input and a form; digits are free outside lists", function()
    modal_keys.normalize({ { key = "<C-x>", desc = "x", action = "a" } }, "keys", { kind = "input" })
    modal_keys.normalize({ { key = "<A-x>", desc = "x", action = "a" } }, "keys", { kind = "form" })
    modal_keys.normalize({ { key = "1", desc = "x", action = "a" } }, "keys", { kind = "confirm" })
  end)
end)

describe("keys on a confirm", function()
  local function spec(extra)
    return vim.tbl_extend("force", {
      id = "mk.confirm",
      title = "Quit",
      lines = { "unsaved work" },
      choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
      keys = { { key = "<C-s>", desc = "save all", action = "save" } },
    }, extra or {})
  end

  it("reach the wire and run on_action on a key event", function()
    local rec = fake.rig()
    local got = {}
    ui.confirm(spec {
      on_action = function(action, ctx)
        got[#got + 1] = { action, ctx.dialog, ctx.handle ~= nil }
      end,
    })
    local id = hello(rec)
    local wire = rec.last("mount").payload.spec
    eq("save", wire.keys[1].action)
    eq(true, wire.has_on_action)
    eq({ ok = true }, rec.peer(id, "event", { action = "key", value = "save" }))
    eq({ { "save", "confirm", true } }, got)
    rec.done()
  end)

  it("an unknown action is refused", function()
    local rec = fake.rig()
    ui.confirm(spec { on_action = function() end })
    local id = hello(rec)
    local res = rec.peer(id, "event", { action = "key", value = "nope" })
    eq(false, res.ok)
    rec.done()
  end)

  it("a danger key asks first", function()
    local rec = fake.rig()
    local ran = 0
    ui.confirm(spec {
      keys = { { key = "<C-x>", desc = "discard all", action = "discard", danger = true } },
      on_action = function()
        ran = ran + 1
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "key", value = "discard" })
    eq(0, ran, "not before the answer")
    local confirm_open = require("opentui.ui").open_lists
    local asked = false
    for k, h in pairs(confirm_open) do
      if k ~= "mk.confirm" and h.norm.kind == "confirm" then
        asked = true
        eq(true, h.norm.danger)
        h:close()
      end
    end
    ok(asked, "a danger confirm opened")
    rec.done()
  end)

  it("cannot take a choice's key or a navigation key", function()
    raises(function()
      dialog.normalize("confirm", spec { keys = { { key = "y", desc = "x", action = "a" } } })
    end, 'keys[1].key: "y" already answers the choice "yes"')
    raises(function()
      dialog.normalize("confirm", spec { keys = { { key = "j", desc = "x", action = "a" } } })
    end, "keys[1].key")
  end)

  it("on_action without keys is an error", function()
    raises(function()
      dialog.normalize("confirm", spec { keys = {}, on_action = function() end })
    end, "on_action: only with keys")
  end)
end)

describe("keys on an input and a form", function()
  it("an input takes chords and runs on_action", function()
    local rec = fake.rig()
    local got = {}
    ui.input {
      id = "mk.input",
      title = "Name",
      keys = { { key = "<C-g>", desc = "generate", action = "gen" } },
      on_action = function(a)
        got[#got + 1] = a
      end,
    }
    local id = hello(rec)
    eq("gen", rec.last("mount").payload.spec.keys[1].action)
    rec.peer(id, "event", { action = "key", value = "gen" })
    eq({ "gen" }, got)
    rec.done()
  end)

  it("a form takes chords and runs on_action", function()
    local rec = fake.rig()
    local got = {}
    ui.form {
      id = "mk.form",
      title = "Settings",
      fields = { { id = "a", label = "A", type = "toggle" } },
      keys = { { key = "<A-r>", desc = "reset", action = "reset" } },
      on_action = function(a)
        got[#got + 1] = a
      end,
    }
    local id = hello(rec)
    rec.peer(id, "event", { action = "key", value = "reset" })
    eq({ "reset" }, got)
    rec.done()
  end)

  it("a plain letter is rejected with the field path", function()
    raises(function()
      ui.input { id = "mk.bad", keys = { { key = "g", desc = "gen", action = "gen" } } }
    end, "keys[1].key")
    raises(function()
      ui.form {
        id = "mk.bad2",
        fields = { { id = "a", label = "A", type = "toggle" } },
        keys = { { key = "r", desc = "reset", action = "reset" } },
      }
    end, "keys[1].key")
  end)
end)

describe("keys on an app", function()
  local function entry()
    local path = tmpdir() .. "/app.tsx"
    vim.fn.writefile({ "export default function main() { return null }" }, path)
    return path
  end

  it("validates and sends keys on the wire", function()
    local norm =
      app.normalize { id = "mk.app", entry = entry(), keys = { { key = "r", desc = "reload", action = "reload" } } }
    eq("reload", norm.keys[1].action)
    eq("reload", app.wire(norm).keys[1].action)
  end)

  it("a bad key raises with the path", function()
    raises(function()
      app.normalize { id = "mk.app", entry = entry(), keys = { { key = "r", desc = "reload" } } }
    end, "spec.keys[1].action")
  end)

  it("a key event runs the app's on_action", function()
    local rec = fake.rig()
    local got = {}
    ui.app {
      id = "mk.app2",
      entry = entry(),
      keys = { { key = "r", desc = "reload", action = "reload" } },
      on_action = function(a)
        got[#got + 1] = a
      end,
    }
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "app", chan = 5 })
    rec.peer(id, "event", { action = "key", value = "reload" })
    eq({ "reload" }, got)
    rec.done()
  end)
end)

describe("keys on a toast and a notice", function()
  local function press(win, lhs)
    local buf = vim.api.nvim_win_get_buf(win)
    local map = vim.api.nvim_buf_call(buf, function()
      return vim.fn.maparg(lhs, "n", false, true)
    end)
    ok(map and map.callback, lhs .. " is mapped")
    map.callback()
  end

  it("need focusable = true", function()
    raises(function()
      ui.toast({ "x" }, { keys = KEYS })
    end, "opts.keys: keys need focusable = true")
    raises(function()
      ui.notice({ "x" }, { on_action = function() end })
    end, "opts.on_action: only with opts.keys")
  end)

  it("run on_action(action, ctx) with the handle", function()
    local got = {}
    local t = ui.toast({ "saved" }, {
      timeout_ms = false,
      focusable = true,
      keys = { { key = "s", desc = "stage", action = "stage" } },
      on_action = function(a, ctx)
        got[#got + 1] = { a, ctx.handle == nil }
      end,
    })
    press(t.win, "s")
    eq({ { "stage", false } }, got)
    t.close()
  end)

  it("q and Esc close it with reason quit", function()
    local reasons = {}
    local n = ui.notice({ "x" }, {
      focusable = true,
      keys = { { key = "s", desc = "stage", action = "stage" } },
      on_close = function(r)
        reasons[#reasons + 1] = r
      end,
    })
    press(n.win, "q")
    eq({ "quit" }, reasons)
    eq(false, n.is_open())
  end)

  it("the footer is the legend: the keys, then q close", function()
    local t = ui.toast({ "saved" }, {
      timeout_ms = false,
      focusable = true,
      keys = { { key = "s", desc = "stage", action = "stage" }, { key = "<CR>", desc = "open", action = "open" } },
    })
    local footer = vim.api.nvim_win_get_config(t.win).footer
    local text = vim.tbl_map(function(c)
      return c[1]
    end, footer)
    local joined = table.concat(text)
    ok(joined:find("s stage", 1, true) and joined:find("⏎ open", 1, true) and joined:find("q close", 1, true), joined)
    t.close()
  end)

  it("a legend at top, none, and with icons off", function()
    local config = require "opentui.config"
    config.resolve { legend = { position = "none" } }
    local a = ui.toast(
      { "x" },
      { timeout_ms = false, focusable = true, keys = { { key = "<CR>", desc = "open", action = "o" } } }
    )
    eq(nil, vim.api.nvim_win_get_config(a.win).footer)
    a.close()
    config.resolve { legend = { position = "top" } }
    local b = ui.toast(
      { "x" },
      { timeout_ms = false, focusable = true, keys = { { key = "<CR>", desc = "open", action = "o" } } }
    )
    local title = table.concat(
      vim.tbl_map(function(c)
        return c[1]
      end, vim.api.nvim_win_get_config(b.win).title),
      ""
    )
    ok(title:find("⏎ open", 1, true), title)
    eq(nil, vim.api.nvim_win_get_config(b.win).footer)
    b.close()
    config.resolve { legend = { icons = false } }
    local c = ui.toast(
      { "x" },
      { timeout_ms = false, focusable = true, keys = { { key = "<CR>", desc = "open", action = "o" } } }
    )
    local foot = table.concat(
      vim.tbl_map(function(ch)
        return ch[1]
      end, vim.api.nvim_win_get_config(c.win).footer),
      ""
    )
    ok(foot:find("Enter open", 1, true), foot)
    c.close()
    config.resolve()
  end)

  it("a danger key asks first", function()
    local rec = fake.rig()
    local ran = 0
    local t = ui.toast({ "x" }, {
      timeout_ms = false,
      focusable = true,
      keys = { { key = "D", desc = "discard", action = "discard", danger = true } },
      on_action = function()
        ran = ran + 1
      end,
    })
    press(t.win, "D")
    eq(0, ran)
    local asked
    for _, h in pairs(ui.open_lists) do
      if h.norm.kind == "confirm" then
        asked = h
      end
    end
    ok(asked, "a confirm opened")
    eq(true, asked.norm.danger)
    asked:close()
    t.close()
    rec.done()
  end)
end)

describe("keys on a tabs window", function()
  local pane = require "opentui.pane"
  local function tabs_spec(extra)
    return vim.tbl_extend("force", {
      id = "mk.tabs",
      tabs = {
        {
          id = "a",
          title = "A",
          spec = { sections = { { id = "s", title = "S", rows = { { id = "r", label = "row" } } } } },
        },
        {
          id = "b",
          title = "B",
          spec = { columns = { { id = "c", title = "C" } }, rows = { { id = "r", cells = { c = "x" } } } },
        },
      },
      keys = { { key = "R", desc = "refresh", action = "refresh" }, { key = "s", desc = "sync", action = "sync" } },
    }, extra or {})
  end

  it("are accepted and appear in every tab's keys, under the tabs prefix", function()
    local norm = pane.normalize("tabs", tabs_spec())
    local function actions(tab)
      return vim.tbl_map(function(k)
        return k.action
      end, tab.spec.keys)
    end
    eq({ "tabs:refresh", "tabs:sync" }, actions(norm.tabs[1]))
    -- a table owns `s` (sort): the window's `s` is left out of that tab only
    eq({ "tabs:refresh" }, actions(norm.tabs[2]))
  end)

  it("a tab's own key wins over the window's", function()
    local spec = tabs_spec()
    spec.tabs[1].spec.keys = { { key = "R", desc = "reload this tab", action = "reload" } }
    local norm = pane.normalize("tabs", spec)
    local ks = norm.tabs[1].spec.keys
    eq("reload", ks[1].action)
    eq(1, #vim.tbl_filter(function(k)
      return k.key == "R"
    end, ks))
  end)

  it("reach the wire of every tab", function()
    local rec = fake.rig()
    ui.tabs(tabs_spec { on_action = function() end })
    local id = hello(rec)
    local wire = rec.last("mount").payload.spec
    local first = wire.tabs[1].spec.keys
    eq("tabs:refresh", first[#first - 1].action)
    ok(vim.json.encode(wire):find "refresh")
    eq(id ~= nil, true)
    rec.done()
  end)

  it("a press runs the window's on_action with the plain action name and the tab", function()
    local rec = fake.rig()
    local got = {}
    ui.tabs(tabs_spec {
      on_action = function(action, ctx)
        got[#got + 1] = { action, ctx.tab }
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "tabs:refresh", tab = "a" })
    eq({ { "refresh", "a" } }, got)
    rec.done()
  end)

  it("a tab's own action of the same name stays the tab's", function()
    local rec = fake.rig()
    local own, win = {}, {}
    local spec = tabs_spec {
      on_action = function(a)
        win[#win + 1] = a
      end,
    }
    spec.tabs[1].spec.keys = { { key = "x", desc = "own", action = "refresh" } }
    spec.tabs[1].spec.on_action = function(a)
      own[#own + 1] = a
    end
    ui.tabs(spec)
    local id = hello(rec)
    rec.peer(id, "event", { action = "refresh", tab = "a" })
    rec.peer(id, "event", { action = "tabs:refresh", tab = "a" })
    eq({ "refresh" }, own)
    eq({ "refresh" }, win)
    rec.done()
  end)

  it("a tab added later gets them too", function()
    local rec = fake.rig()
    local h = ui.tabs(tabs_spec { on_action = function() end })
    hello(rec)
    h:add_tab { id = "n", title = "New", spec = { rows = { { id = "x", label = "x" } } } }
    local added = h.norm.tabs[3]
    eq("n", added.id)
    eq(
      { "tabs:refresh", "tabs:sync" },
      vim.tbl_map(function(k)
        return k.action
      end, added.spec.keys)
    )
    rec.done()
  end)

  it("raises with the field path", function()
    raises(function()
      pane.normalize("tabs", tabs_spec { keys = { { key = "1", desc = "x", action = "a" } } })
    end, "keys[1].key")
    raises(function()
      pane.normalize("tabs", tabs_spec { keys = { { key = "x", desc = "x" } } })
    end, "keys[1].action")
    raises(function()
      pane.normalize("tabs", tabs_spec { keys = {}, on_action = function() end })
    end, "on_action: only with keys")
  end)
end)
