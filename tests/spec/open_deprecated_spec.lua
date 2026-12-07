describe("opentui.open deprecation", function()
  it("warns once and still forwards to _open", function()
    package.loaded["opentui"] = nil
    local opentui = require "opentui"
    local calls, warns = {}, 0
    local orig_open, orig_dep = opentui._open, vim.deprecate
    opentui._open = function(a)
      calls[#calls + 1] = a
    end
    vim.deprecate = function()
      warns = warns + 1
    end
    opentui.open { "md" }
    opentui.open { "md" }
    opentui._open, vim.deprecate = orig_open, orig_dep
    eq(2, #calls)
    eq(1, warns)
  end)
end)
