--- `:OpenTUI demo confirm|input|form`: the demo specs are valid, say what the callbacks heard, and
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

  it(":OpenTUI demo opens each kind through the host", function()
    local rec = fake.rig()
    for _, kind in ipairs { "confirm", "input", "form" } do
      local h = demo.open { kind }
      eq(kind, h.norm.kind)
      ok(h:is_open())
      h:close()
      vim.wait(2000, function()
        return not h:is_open()
      end)
      eq(false, h:is_open())
    end
    eq(3, rec.launched)
    rec.done()
  end)

  it("completion lists the kinds", function()
    eq({ "confirm", "input", "form", "popup" }, commands.args.demo)
    eq({ "form" }, commands.complete("f", "OpenTUI demo f", 0))
  end)
end)
