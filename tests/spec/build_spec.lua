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

  describe("ensure calls back with (ok, why)", function()
    local real_reason, real_build, real_notify = build.reason, build.build, vim.notify
    local notes
    local function result()
      local got
      build.ensure(function(...)
        got = { n = select("#", ...), ... }
      end)
      return got
    end
    local function restore()
      build.reason, build.build, vim.notify = real_reason, real_build, real_notify
      config.resolve()
    end
    local function stub(why)
      notes = {}
      build.reason = function()
        return why
      end
      vim.notify = function(msg)
        notes[#notes + 1] = msg
      end
    end

    it("a fresh binary is (true) with no reason", function()
      stub(nil)
      local got = result()
      restore()
      eq(true, got[1])
      eq(nil, got[2])
    end)

    it("a build that works is (true) and one that fails says why", function()
      stub "the binary is not built yet"
      config.resolve { auto_build = true }
      build.build = function(cb)
        cb(true, "built")
      end
      local good = result()
      build.build = function(cb)
        cb(false, "make: *** [build] Error 1")
      end
      local bad = result()
      restore()
      eq(true, good[1])
      eq(nil, good[2])
      eq(false, bad[1])
      eq("make: *** [build] Error 1", bad[2])
    end)

    it("a missing binary with auto_build off is (false, reason) and the reason is also said", function()
      stub "the binary is not built yet"
      config.resolve { auto_build = false, bin = "/nonexistent/opentui" }
      local got = result()
      local said = vim.deepcopy(notes)
      restore()
      eq(false, got[1])
      eq("the binary is not built yet. Run :OpenTUI build", got[2])
      eq(1, #said)
    end)

    it("a stale but usable binary is (true, reason)", function()
      stub "the TypeScript sources are newer than the binary"
      config.resolve { auto_build = false }
      local real_bin = build.bin
      build.bin = function()
        return vim.fn.exepath "nvim"
      end
      local got = result()
      build.bin = real_bin
      restore()
      eq(true, got[1])
      eq("the TypeScript sources are newer than the binary", got[2])
    end)
  end)
end)
