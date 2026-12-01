local build = require "opentui.build"
local config = require "opentui.config"

describe("build", function()
  it("a missing binary is stale", function()
    ok(build.stale_reason(nil, 0):find "not built")
  end)

  it("sources newer than the binary are stale, older or equal are fine", function()
    ok(build.stale_reason(100, 101):find "newer")
    eq(nil, build.stale_reason(100, 100))
    eq(nil, build.stale_reason(100, 5))
  end)

  it("bin() is under the plugin root unless configured", function()
    config.resolve()
    eq(build.plugin_root() .. "/bin/opentui-nvim", build.bin())
    config.resolve { bin = "/tmp/x/opentui" }
    eq("/tmp/x/opentui", build.bin())
    config.resolve()
  end)

  it("newest_source sees the TypeScript sources", function()
    ok(build.newest_source() > 0, "no source files found under ts/")
  end)

  it("a custom binary that does not exist is reported", function()
    config.resolve { bin = "/nonexistent/opentui" }
    ok(build.reason():find "does not exist")
    config.resolve()
  end)
end)
