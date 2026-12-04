--- `:OpenTUI demo confirm|input|form|tabs|table|tree|preview`: the demo specs are valid, say what the callbacks heard, and
--- open through the real command path (fake host).
local demo = require "opentui.demo"
local dialog = require "opentui.dialog"
local commands = require "opentui.commands"
local fake = require "fake_host"

describe("demo specs", function()
  it("are valid specs of their kind", function()
    for kind, make in pairs { confirm = demo.confirm_spec, input = demo.input_spec, form = demo.form_spec } do
      local norm = dialog.normalize(kind, make())
      eq(kind, norm.kind)
    end
  end)

  it("the input demo validates and completes", function()
    local spec = demo.input_spec()
    eq("the name is empty", spec.validate "")
    eq("no spaces in a branch name", spec.validate "a b")
    eq(nil, spec.validate "feature/x")
    eq({ "feature/alpha", "feature/beta" }, spec.complete "feature/")
    eq({}, spec.complete "zzz")
  end)

  it("the callbacks report through `say`", function()
    local said = {}
    local say = function(m)
      said[#said + 1] = m
    end
    demo.confirm_spec({ say = say }).on_choice "y"
    demo.input_spec({ say = say }).on_submit "feature/x"
    demo.input_spec({ say = say }).on_submit(nil)
    demo.form_spec({ say = say }).on_change("mode", "fast")
    demo.form_spec({ say = say }).on_submit { name = "n", auto = true, mode = "safe", retries = 3 }
    eq({
      "choice y",
      "submitted feature/x",
      "input cancelled",
      "changed mode = fast",
      "submitted name=n auto=true mode=safe retries=3",
    }, said)
  end)

  it(":OpenTUI demo popup forces the popup.nvim fallback", function()
    local h = demo.open { "form", "popup" }
    eq("popup", h.norm.renderer)
    ok(h.fallback, "the popup path")
    h:close()
    local c = demo.open { "popup", "confirm" }
    eq({ "confirm", "popup" }, { c.norm.kind, c.norm.renderer })
    ok(c.fallback, "the popup path")
    c:close()
  end)

  it("the table, tree, preview and tabs demos are valid specs", function()
    local pane = require "opentui.pane"
    eq("table", pane.normalize("table", demo.table_spec()).kind)
    local tree = pane.normalize("tree", demo.tree_spec())
    eq("tree", tree.kind)
    ok(#tree.rows > 0, "the plugin's own directory is listed")
    local pv = pane.normalize("preview", demo.preview_spec())
    eq("tree", pv.kind)
    ok(pv.preview, "a pane that is always there")
    local tabs = pane.normalize("tabs", demo.tabs_spec())
    eq(
      { "sessions", "processes", "cleanup" },
      vim.tbl_map(function(t)
        return t.id
      end, tabs.tabs)
    )
    eq(
      { "list", "table", "tree" },
      vim.tbl_map(function(t)
        return t.spec.kind
      end, tabs.tabs)
    )
  end)

  it(":OpenTUI demo opens each kind through the host", function()
    local rec = fake.rig()
    for _, kind in ipairs { "confirm", "input", "form", "table", "tree", "preview", "tabs" } do
      local h = demo.open { kind }
      -- a preview window is a tree whose pane is always there
      eq(kind == "preview" and "tree" or kind, h.norm.kind)
      ok(h:is_open())
      h:close()
      vim.wait(2000, function()
        return not h:is_open()
      end)
      eq(false, h:is_open())
    end
    eq(7, rec.launched)
    rec.done()
  end)

  it("completion lists the kinds", function()
    eq({ "confirm", "input", "form", "tabs", "table", "tree", "preview", "popup" }, commands.args.demo)
    eq({ "form" }, commands.complete("f", "OpenTUI demo f", 0))
    eq({ "tabs", "table" }, commands.complete("ta", "OpenTUI demo ta", 0))
  end)
end)
