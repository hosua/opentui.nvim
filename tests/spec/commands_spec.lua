local commands = require "opentui.commands"

describe("commands", function()
  it("knows build, modules and md", function()
    for _, n in ipairs { "build", "modules", "md" } do
      ok(commands.subcommands[n], n)
    end
  end)

  it("completes subcommand names", function()
    eq({ "md", "messages", "modules" }, commands.complete("m", "OpenTUI m", 9))
  end)

  it("complains about an unknown subcommand instead of failing silently", function()
    local seen
    local notify = vim.notify
    vim.notify = function(msg)
      seen = msg
    end
    commands.dispatch({ "frob" }, false)
    vim.notify = notify
    ok(seen and seen:find "unknown subcommand", seen)
  end)

  it(":OpenTUI focus says why when there is no window to focus", function()
    local seen
    local notify = vim.notify
    vim.notify = function(msg)
      seen = msg
    end
    commands.dispatch({ "focus" }, false)
    commands.dispatch({ "focus", "nope" }, false)
    local second = seen
    vim.notify = notify
    ok(second:find('no open window "nope"', 1, true), second)
    eq({ "focus" }, commands.complete("fo", "OpenTUI fo", 10))
  end)
end)
