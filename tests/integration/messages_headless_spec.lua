-- With no UI attached (headless, which is how every integration and CI run goes) the takeover never
-- attaches, even when it is switched on, and `vim.ui_attach` is never called.
local config = require "opentui.config"
local messages = require "opentui.messages"

describe("messages takeover: headless", function()
  it("setup(messages.enabled) does not attach and never calls vim.ui_attach", function()
    messages.detach "reset"
    local called = 0
    local real = vim.ui_attach
    vim.ui_attach = function(...)
      called = called + 1
      return real(...)
    end
    messages._ui_attach = vim.ui_attach
    require("opentui").setup { messages = { enabled = true } }
    messages.attach()
    messages._ui_attach = real
    vim.ui_attach = real
    eq(0, called)
    ok(not messages.attached)
    ok(messages.refused and messages.refused:find "headless", tostring(messages.refused))
    config.resolve {}
  end)

  it("with the toggle off the message code is not even loaded by setup()", function()
    local file = tmpdir() .. "/probe.lua"
    vim.fn.writefile({
      ("vim.opt.runtimepath:prepend(%q)"):format(vim.fn.getcwd()),
      'require("opentui").setup {}',
      'io.stdout:write(tostring(package.loaded["opentui.messages"] ~= nil))',
    }, file)
    local out = vim.system({ "nvim", "--headless", "--clean", "-l", file }, { text = true }):wait()
    eq("false", out.stdout, out.stderr)
  end)
end)
