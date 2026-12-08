-- Needs the built binary (`make build`); the TypeScript tests cover its behaviour, this
-- checks the Lua launcher against it: run(), argv(), the error path.
local opentui = require "opentui"
local fixtures = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/ts/test/fixtures"

describe("run", function()
  it("returns stdout of a non-UI command", function()
    if vim.fn.executable(opentui.bin()) == 0 then
      error("build the binary first: make build", 0)
    end
    local out, err = opentui.run(opentui.argv("html2md", { file = fixtures .. "/page.html", main = true }))
    eq(nil, err)
    ok(out:find "# Fixture page", out)
  end)

  it("feeds stdin", function()
    local out = opentui.run(opentui.argv("html2md", { _ = { "-" } }), { stdin = "<h2>hi</h2>" })
    eq("## hi", vim.trim(out))
  end)

  it("returns the binary's error message on failure", function()
    local out, err = opentui.run(opentui.argv("html2md", { file = "/nonexistent.html" }))
    eq(nil, out)
    ok(err:find "cannot read", err)
  end)

  it("calls on_done asynchronously", function()
    local got
    opentui.run(opentui.argv "version", {
      on_done = function(out)
        got = out
      end,
    })
    vim.wait(5000, function()
      return got ~= nil
    end)
    ok(got and got:find "opentui%-nvim", tostring(got))
  end)

  it("lists every module as ok", function()
    local out = opentui.run(opentui.argv("modules", { json = true }), { timeout = 60000 })
    local results = vim.json.decode(out)
    ok(#results >= 35) -- 39 in the default (slim) build, 55 with `make build-full`
    for _, r in ipairs(results) do
      ok(r.ok, r.name .. ": " .. tostring(r.error))
    end
  end)

  it("a missing binary is an error message, not a crash", function()
    local config = require "opentui.config"
    config.resolve { bin = "/nonexistent/opentui" }
    local out, err = opentui.run { "version" }
    config.resolve()
    eq(nil, out)
    ok(err:find "missing")
  end)
end)
