--- opentui.app: the pure half of ui.app (validation with field paths, the wire form, the screen
--- clamp, the handler dispatch) and opentui.log.
local app = require "opentui.app"
local log = require "opentui.log"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local function entry()
  local dir = tmpdir()
  local path = dir .. "/app.tsx"
  vim.fn.writefile({ "export default function main() { return null }" }, path)
  return path
end

local function bad(spec, want)
  local ok, err = pcall(app.normalize, spec)
  eq(false, ok, "should have been rejected")
  ok = tostring(err):find(want, 1, true) ~= nil
  eq(true, ok, ("error %q should mention %q"):format(tostring(err), want))
end

describe("app.normalize", function()
  it("keeps the handlers in Lua and puts only their names on the wire, valid against the schema", function()
    local path = entry()
    local norm = app.normalize {
      id = "demo.app",
      title = "Demo",
      entry = path,
      args = { target = "HEAD", n = 3, list = { 1, 2 } },
      handlers = { open_file = function() end, greet = function() end },
    }
    eq("app", norm.kind)
    local wire = app.wire(norm)
    eq({ "greet", "open_file" }, wire.handlers)
    eq(path, wire.entry)
    eq({}, schema_lib.validate(schema, schema.specs.app, wire, "$.spec"))
    eq("string", type(vim.json.encode(wire)))
  end)

  it("sends empty args as an object, not an array", function()
    local norm = app.normalize { id = "x", entry = entry() }
    eq("{}", vim.json.encode(app.wire(norm).args))
    eq({}, schema_lib.validate(schema, schema.specs.app, app.wire(norm), "$.spec"))
  end)

  it("rejects bad specs with the field path", function()
    local path = entry()
    bad(nil, "spec: expected a table")
    bad({ entry = path }, "spec.id: expected non-empty string")
    bad({ id = "x" }, "spec.entry:")
    bad({ id = "x", entry = path, argv = {} }, "spec.argv: unknown field")
    bad({ id = "x", entry = "/no/such/file.tsx" }, "spec.entry: cannot read")
    bad({ id = "x", entry = path, args = { "--target=HEAD" } }, "spec.args: expected a table of named values")
    bad({ id = "x", entry = path, args = { fn = function() end } }, "spec.args.fn: a function cannot be sent")
    bad({ id = "x", entry = path, handlers = { go = "not a function" } }, "spec.handlers.go: expected function")
    bad({ id = "x", entry = path, renderer = "popup" }, "an app has no popup fallback")
    bad({ id = "x", entry = path, title = 4 }, "spec.title: expected string")
    bad({ id = "x", entry = path, width = -1 }, "spec.width")
  end)

  it("rejects args that contain themselves", function()
    local a = {}
    a.me = a
    bad({ id = "x", entry = entry(), args = a }, "contains itself")
  end)
end)

describe("app.normalize: placement and modal", function()
  it("keeps position, size, modal and focus_key, and none of them reaches the wire", function()
    local path = entry()
    local norm = app.normalize {
      id = "x",
      entry = path,
      position = "right",
      size = 0.4,
      modal = false,
      focus_key = "<C-w>m",
    }
    eq("right", norm.position)
    eq(0.4, norm.size)
    eq(false, norm.modal)
    eq("<C-w>m", norm.focus_key)
    eq({}, schema_lib.validate(schema, schema.specs.app, app.wire(norm), "$.spec"))
    eq(nil, app.wire(norm).position)
  end)

  it("a plain spec is a centred, modal window", function()
    local norm = app.normalize { id = "x", entry = entry() }
    eq(nil, norm.position)
    eq(nil, norm.modal)
    eq(nil, norm.size)
  end)

  it("rejects an unknown position and names them", function()
    local path = entry()
    bad(
      { id = "x", entry = path, position = "top" },
      'spec.position: expected "center", "right", "left", "bottom" or "full"'
    )
    bad({ id = "x", entry = path, position = 3 }, "spec.position: expected")
  end)

  it("size is a number above 0, and only for a window at an edge", function()
    local path = entry()
    bad({ id = "x", entry = path, position = "right", size = 0 }, "spec.size: expected a number > 0")
    bad({ id = "x", entry = path, position = "right", size = "wide" }, "spec.size: expected a number > 0")
    bad({ id = "x", entry = path, size = 40 }, "spec.size: only with position")
    bad({ id = "x", entry = path, position = "center", size = 40 }, "spec.size: only with position")
  end)

  it("an edge window is sized by `size`, not width and height", function()
    local path = entry()
    bad(
      { id = "x", entry = path, position = "left", width = 40 },
      "spec.width: a window at the left edge is sized by `size`"
    )
    bad(
      { id = "x", entry = path, position = "bottom", height = 10 },
      "spec.height: a window at the bottom edge is sized by `size`"
    )
    app.normalize { id = "x", entry = path, position = "center", width = 40, height = 12 }
  end)

  it("focus_key is a non-empty string and needs modal = false", function()
    local path = entry()
    bad({ id = "x", entry = path, modal = false, focus_key = "" }, "spec.focus_key: expected a non-empty key")
    bad({ id = "x", entry = path, modal = false, focus_key = 3 }, "spec.focus_key: expected a non-empty key")
    bad({ id = "x", entry = path, focus_key = "<C-w>m" }, "spec.focus_key: only with modal = false")
    bad({ id = "x", entry = path, modal = true, focus_key = "<C-w>m" }, "spec.focus_key: only with modal = false")
  end)

  it("modal must be a boolean", function()
    bad({ id = "x", entry = entry(), modal = "no" }, "spec.modal: expected boolean")
  end)
end)

describe("app.call", function()
  local norm
  local function make()
    norm = app.normalize {
      id = "x",
      entry = entry(),
      handlers = {
        echo = function(p, ctx)
          return { got = p, has_ctx = ctx ~= nil }
        end,
        boom = function()
          error "kaboom"
        end,
        leaky = function()
          return function() end
        end,
        nothing = function() end,
      },
    }
  end

  it("returns the handler's result and passes payload and ctx", function()
    make()
    eq({ ok = true, result = { got = { a = 1 }, has_ctx = true } }, app.call(norm, "echo", { a = 1 }, {}))
    eq({ ok = true, result = nil }, app.call(norm, "nothing", nil, {}))
  end)

  it("refuses an unknown handler and names the declared ones", function()
    make()
    local r = app.call(norm, "rm_rf", {}, {})
    eq(false, r.ok)
    ok(r.error:find('unknown handler "rm_rf"', 1, true))
    ok(r.error:find("boom, echo, leaky, nothing", 1, true), r.error)
    -- the lookup is a table index, never an evaluation: inherited names are unknown too
    eq(false, app.call(norm, "__index", {}, {}).ok)
    eq(false, app.call(norm, "constructor", {}, {}).ok)
  end)

  it("returns a throwing handler's error instead of raising", function()
    make()
    local r = app.call(norm, "boom", {}, {})
    eq(false, r.ok)
    ok(r.error:find("kaboom", 1, true))
  end)

  it("refuses a result that is not data", function()
    make()
    local r = app.call(norm, "leaky", {}, {})
    eq(false, r.ok)
    ok(r.error:find("not data", 1, true), r.error)
  end)
end)

describe("app size limits", function()
  it("are the ones the TUI needs: the schema's limits, which ts/test/ui_app.test.tsx holds AppWindow to", function()
    eq(schema.limits.app_min_width, app.MIN_WIDTH)
    eq(schema.limits.app_min_height, app.MIN_HEIGHT)
  end)
end)

describe("app.clamp", function()
  local env = { columns = 100, lines = 40, cmdheight = 1 }
  it("keeps a size that fits", function()
    local w, h = app.clamp(60, 14, env)
    eq({ 60, 14 }, { w, h })
  end)
  it("never asks for more than the screen: inner width columns-2, the border and cmdline reserved", function()
    local w, h = app.clamp(500, 500, env)
    eq(98, w)
    eq(36, h)
  end)
  it("never goes below a window that can be drawn", function()
    local w, h = app.clamp(1, 1, env)
    eq({ 28, 6 }, { w, h })
  end)
  it("survives a screen smaller than the minimum", function()
    local w, h = app.clamp(50, 50, { columns = 10, lines = 6, cmdheight = 1 })
    eq({ app.MIN_WIDTH, app.MIN_HEIGHT }, { w, h })
  end)
end)

describe("app.patch_ops", function()
  it("takes a title only", function()
    local norm = app.normalize { id = "x", entry = entry() }
    eq({}, app.patch_ops(norm, { title = "New" }))
    eq("New", norm.title)
    local ok_, err = pcall(app.patch_ops, norm, { rows = {} })
    eq(false, ok_)
    ok(tostring(err):find("patch.rows", 1, true))
  end)
end)

describe("log", function()
  local function with_file(fn)
    local saved = log.file
    log.file = tmpdir() .. "/state/opentui.log"
    local ok_, err = pcall(fn)
    log.file = saved
    if not ok_ then
      error(err, 0)
    end
  end

  it("appends one line per write: time, level, window, message", function()
    with_file(function()
      eq(true, log.write("info", "demo.app", "loaded 3 files"))
      eq(true, log.write("error", "demo.app", "two\nlines"))
      local lines = log.tail()
      eq(3, #lines, vim.inspect(lines))
      ok(lines[1]:match "^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d info  demo%.app: loaded 3 files$", lines[1])
      ok(lines[2]:match "error demo%.app: two$", lines[2])
      eq("    lines", lines[3])
    end)
  end)

  it("tail returns the newest n lines, oldest first", function()
    with_file(function()
      for i = 1, 10 do
        log.write("debug", "x", "m" .. i)
      end
      local lines = log.tail(3)
      eq(3, #lines)
      ok(lines[1]:find("m8", 1, true) and lines[3]:find("m10", 1, true))
    end)
  end)

  it("rotates once past the size limit", function()
    with_file(function()
      local saved = log.MAX_BYTES
      log.MAX_BYTES = 100
      for i = 1, 6 do
        log.write("info", "x", ("line %d with some padding to fill"):format(i))
      end
      log.MAX_BYTES = saved
      ok(vim.uv.fs_stat(log.path() .. ".1"), "the old log is kept")
    end)
  end)

  it("never raises when the file cannot be written", function()
    local saved = log.file
    log.file = "/proc/nope/opentui.log"
    eq(false, log.write("info", "x", "y"))
    log.file = saved
  end)

  it("knows the levels the schema allows", function()
    for _, l in ipairs(schema.messages.log.properties.level.enum) do
      eq(true, log.valid_level(l))
    end
    eq(false, log.valid_level "fatal")
  end)
end)
