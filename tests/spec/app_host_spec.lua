--- ui.app through the fake host: hello and mount, the handlers (`call`), `title`, `resize_request`,
--- `log`, `emit` and `focus`, all on the real session and rpc code. No process is started.
local ui = require "opentui.ui"
local log = require "opentui.log"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)
local rig = require("fake_host").rig
local snapshot = require("fake_host").snapshot

local HELLO = { protocol = 1, binary_version = "0.1.0", kind = "app", chan = 5 }

local function entry()
  local path = tmpdir() .. "/app.tsx"
  vim.fn.writefile({ "export default function main() { return null }" }, path)
  return path
end

local function spec(extra)
  return vim.tbl_extend("force", {
    id = "fake.app",
    title = "Fake app",
    entry = entry(),
    args = { target = "HEAD", n = 2 },
    handlers = {
      greet = function(p, ctx)
        return { hello = p and p.name or "nobody", handle_ok = ctx.handle ~= nil }
      end,
      boom = function()
        error "kaboom"
      end,
    },
  }, extra or {})
end

--- Open the app and bring it to `ready`, the way the binary does.
local function open_ready(rec, s)
  local h = ui.app(s or spec())
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  eq({ ok = true }, rec.peer(id, "hello", HELLO))
  eq({ ok = true }, rec.peer(id, "event", { action = "ready" }))
  return h, id
end

local function with_log(fn)
  local saved = log.file
  log.file = tmpdir() .. "/opentui.log"
  local ok_, err = pcall(fn)
  log.file = saved
  if not ok_ then
    error(err, 0)
  end
end

describe("ui.app", function()
  it("starts `app <entry>` with the session id and mounts the args as one object", function()
    local rec = rig()
    local s = spec()
    local h = ui.app(s)
    eq(1, rec.launched)
    eq({ "app", s.entry }, rec.opts.args)
    eq("Fake app", rec.opts.title)
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    eq({ ok = true }, rec.peer(id, "hello", HELLO))
    local m = rec.last "mount"
    eq({
      kind = "app",
      id = "fake.app",
      title = "Fake app",
      entry = s.entry,
      args = { target = "HEAD", n = 2 },
      handlers = { "boom", "greet" },
    }, m.payload.spec)
    eq({}, schema_lib.validate_message(schema, m))
    ok(h:is_open())
    rec.done()
  end)

  it("one window per id: the same spec refocuses, a different one replaces", function()
    local rec = rig()
    local s = spec()
    local h1 = ui.app(s)
    eq(h1, ui.app(s))
    eq(1, rec.launched)
    local h2 = ui.app(spec { entry = s.entry, title = "Other" })
    eq(2, rec.launched)
    ok(h1 ~= h2)
    rec.done()
  end)

  it("a bad spec raises before anything opens", function()
    local rec = rig()
    local ok_, err = pcall(ui.app, { id = "x", entry = "/no/such.tsx" })
    eq(false, ok_)
    ok(tostring(err):find("spec.entry: cannot read", 1, true), err)
    eq(0, rec.launched)
    rec.done()
  end)

  it("does not open without the binary: says why and on_close('error')", function()
    local rec = rig()
    ui.choose = function()
      return "popup", "the binary is missing"
    end
    local closed
    local h = ui.app(spec {
      on_close = function(r)
        closed = r
      end,
    })
    eq(0, rec.launched)
    eq("error", closed)
    eq(false, h:is_open())
    ok(rec.notices[#rec.notices].msg:find("cannot open the app", 1, true), vim.inspect(rec.notices))
    rec.done()
  end)
end)

describe("ui.app handlers (call)", function()
  it("answers with the handler's result; the handler gets payload and the handle", function()
    local rec = rig()
    local h, id = open_ready(rec)
    local r = rec.peer(id, "call", { handler = "greet", payload = { name = "ann" } })
    eq({ ok = true, result = { hello = "ann", handle_ok = true } }, r)
    eq(h, h)
    rec.done()
  end)

  it("a call without a payload reaches the handler as nil", function()
    local rec = rig()
    local _, id = open_ready(rec)
    eq({ hello = "nobody", handle_ok = true }, rec.peer(id, "call", { handler = "greet" }).result)
    rec.done()
  end)

  it("refuses an unknown handler and logs it", function()
    with_log(function()
      local rec = rig()
      local _, id = open_ready(rec)
      local r = rec.peer(id, "call", { handler = "vim.cmd" })
      eq(false, r.ok)
      ok(r.error:find('unknown handler "vim.cmd"', 1, true), r.error)
      local lines = log.tail()
      ok(lines[#lines]:find("warn", 1, true) and lines[#lines]:find("fake.app", 1, true), vim.inspect(lines))
      rec.done()
    end)
  end)

  it("returns a handler's error to the app, and the window stays", function()
    with_log(function()
      local rec = rig()
      local h, id = open_ready(rec)
      local r = rec.peer(id, "call", { handler = "boom" })
      eq(false, r.ok)
      ok(r.error:find("kaboom", 1, true), r.error)
      ok(h:is_open())
      rec.done()
    end)
  end)

  it("a window that is not an app has no handlers", function()
    local rec = rig()
    local h = ui.list { id = "l", sections = { { id = "a", title = "A", rows = { { id = "r", label = "r" } } } } }
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 })
    local r = rec.peer(id, "call", { handler = "x" })
    eq(false, r.ok)
    ok(h:is_open())
    rec.done()
  end)
end)

describe("ui.app title, resize_request and log", function()
  it("title changes the float title and the spec", function()
    local rec = rig()
    local _, id = open_ready(rec)
    eq({ ok = true }, rec.peer(id, "title", { text = "Diff: HEAD~1" }))
    eq({ "Diff: HEAD~1" }, rec.titles)
    rec.done()
  end)

  it("h:set_title and h:update{title} reach the float too; other keys are an error", function()
    local rec = rig()
    local h = open_ready(rec)
    h:set_title "From Lua"
    eq({ "From Lua" }, rec.titles)
    local ok_, err = pcall(h.update, h, { rows = {} })
    eq(false, ok_)
    ok(tostring(err):find("patch.rows", 1, true), err)
    ok(not pcall(h.set_rows, h, "a", {}))
    ok(not pcall(h.select, h, "a"))
    rec.done()
  end)

  it("an app's title message can carry danger, and a plain one clears it", function()
    local rec = rig()
    local _, id = open_ready(rec)
    eq({ ok = true }, rec.peer(id, "title", { text = "Delete 3 files?", danger = true }))
    eq({ "Delete 3 files?" }, rec.titles)
    eq(true, rec.title_danger)
    eq({ ok = true }, rec.peer(id, "title", { text = "Diff: HEAD" }))
    eq(false, rec.title_danger)
    rec.done()
  end)

  it("h:set_title takes danger as an option or as a table; a plain retitle of an app clears it", function()
    local rec = rig()
    local h = open_ready(rec)
    h:set_title("Discard everything?", { danger = true })
    eq("Discard everything?", rec.titles[#rec.titles])
    eq(true, rec.title_danger)
    h:set_title { danger = false } -- only the colour: the title stays
    eq({ "Discard everything?" }, rec.titles)
    eq(false, rec.title_danger)
    h:set_title { text = "Careful", danger = true }
    eq("Careful", rec.titles[#rec.titles])
    eq(true, rec.title_danger)
    h:set_title "Calm"
    eq(false, rec.title_danger)
    h:update { danger = true }
    eq(true, rec.title_danger)
    local ok_, err = pcall(h.update, h, { danger = "yes" })
    eq(false, ok_)
    ok(tostring(err):find("patch.danger: expected boolean", 1, true), err)
    rec.done()
  end)

  it("resize_request is clamped to the screen and answered with the granted size", function()
    local rec = rig()
    local _, id = open_ready(rec)
    local r = rec.peer(id, "resize_request", { width = 60, height = 12 })
    eq({ ok = true, result = { width = 60, height = 12 } }, r)
    eq({ { 60, 12 } }, rec.resizes)
    local big = rec.peer(id, "resize_request", { width = 5000, height = 5000 })
    ok(big.result.width <= vim.o.columns - 2, vim.inspect(big))
    ok(big.result.height <= vim.o.lines - vim.o.cmdheight, vim.inspect(big))
    eq({ big.result.width, big.result.height }, rec.resizes[2])
    local small = rec.peer(id, "resize_request", { width = 1, height = 1 })
    eq({ 28, 6 }, { small.result.width, small.result.height })
    rec.done()
  end)

  it("log appends to the log file with the window id", function()
    with_log(function()
      local rec = rig()
      local _, id = open_ready(rec)
      eq({ ok = true }, rec.peer(id, "log", { level = "warn", message = "disk is slow" }))
      local lines = log.tail()
      eq(1, #lines)
      ok(lines[1]:match "warn  fake%.app: disk is slow$", lines[1])
      eq(false, rec.peer(id, "log", { level = "fatal", message = "x" }).ok)
      rec.done()
    end)
  end)
end)

describe("ui.app emit and focus", function()
  it("h:emit before the first frame waits and is sent in order with patches", function()
    local rec = rig()
    local h = ui.app(spec())
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", HELLO)
    h:emit("files", { count = 3 })
    h:busy "Working…"
    h:emit "refresh"
    eq({ "mount" }, rec.sent_names())
    rec.peer(id, "event", { action = "ready" })
    eq({ "mount", "emit", "patch", "emit" }, rec.sent_names())
    eq({ name = "files", payload = { count = 3 } }, rec.sent[2].env.payload)
    eq("refresh", rec.sent[4].env.payload.name)
    for _, s in ipairs(rec.sent) do
      eq({}, schema_lib.validate_message(schema, s.env))
    end
    rec.done()
  end)

  it("h:emit after ready goes out at once", function()
    local rec = rig()
    local h = open_ready(rec)
    eq(true, h:emit("tick", { n = 1 }))
    eq("emit", rec.sent[#rec.sent].env.name)
    rec.done()
  end)

  it("h:emit checks the name and the payload, and only an app takes it", function()
    local rec = rig()
    local h = open_ready(rec)
    ok(not pcall(h.emit, h, "", {}))
    ok(not pcall(h.emit, h, "x", { f = function() end }))
    local l = ui.list { id = "l2", sections = { { id = "a", title = "A", rows = { { id = "r", label = "r" } } } } }
    local ok_, err = pcall(l.emit, l, "x", {})
    eq(false, ok_)
    ok(tostring(err):find("only a ui.app window", 1, true), err)
    rec.done()
  end)

  it("focus: moving to another window tells the app, coming back tells it again", function()
    local rec = rig()
    open_ready(rec)
    local float_win = vim.api.nvim_get_current_win()
    local function last_focus()
      local f = rec.last "focus"
      return f and f.payload.focused
    end
    vim.cmd "vnew"
    local other = vim.api.nvim_get_current_win()
    vim.wait(500, function()
      return last_focus() == false
    end, 5)
    eq(false, last_focus())
    eq({}, schema_lib.validate_message(schema, rec.last "focus"))
    vim.api.nvim_set_current_win(float_win)
    vim.wait(500, function()
      return last_focus() == true
    end, 5)
    eq(true, last_focus())
    vim.api.nvim_win_close(other, true)
    rec.done()
  end)

  it("a list window is never sent focus", function()
    local rec = rig()
    ui.list { id = "l3", sections = { { id = "a", title = "A", rows = { { id = "r", label = "r" } } } } }
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 })
    local float_win = vim.api.nvim_get_current_win()
    vim.cmd "vnew"
    local other = vim.api.nvim_get_current_win()
    vim.api.nvim_set_current_win(float_win)
    vim.wait(50)
    eq(nil, rec.last "focus")
    vim.api.nvim_win_close(other, true)
    rec.done()
  end)
end)

describe("ui.app placement and modal = false", function()
  local function wait_for(cond)
    vim.wait(500, cond, 5)
  end
  local function last_focus(rec)
    local f = rec.last "focus"
    return f and f.payload.focused
  end

  it("position, size and modal reach the launcher; none of them is on the wire", function()
    local rec = rig()
    local h = ui.app(spec { position = "right", size = 0.4, modal = false })
    eq("right", rec.opts.position)
    eq(0.4, rec.opts.size)
    eq(false, rec.opts.modal)
    eq(nil, rec.opts.width)
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", HELLO)
    local m = rec.last "mount"
    eq(nil, m.payload.spec.position)
    eq(nil, m.payload.spec.modal)
    eq({}, schema_lib.validate_message(schema, m))
    h:close()
    rec.done()
  end)

  it("a centred app still gets width and height", function()
    local rec = rig()
    ui.app(spec { width = 50, height = 12 })
    eq(50, rec.opts.width)
    eq(12, rec.opts.height)
    eq(nil, rec.opts.position)
    rec.done()
  end)

  it("a modal app has the keyboard at once and is told nothing", function()
    local rec = rig()
    open_ready(rec)
    eq(nil, last_focus(rec))
    rec.done()
  end)

  it("a window that is not modal opens without the cursor and tells the app it has no keyboard", function()
    local rec = rig()
    local editor = vim.api.nvim_get_current_win()
    local h = open_ready(rec, spec { modal = false })
    eq(editor, vim.api.nvim_get_current_win())
    eq(false, last_focus(rec))
    eq({}, schema_lib.validate_message(schema, rec.last "focus"))
    ok(h:is_open())
    rec.done()
  end)

  it("the focus message waits for the first frame, in order with the other patches", function()
    local rec = rig()
    ui.app(spec { modal = false })
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", HELLO)
    eq({ "mount" }, rec.sent_names())
    rec.peer(id, "event", { action = "ready" })
    eq({ "mount", "focus" }, rec.sent_names())
    rec.done()
  end)

  it("h:focus() takes the cursor and tells the app; h:blur() gives it back", function()
    local rec = rig()
    local editor = vim.api.nvim_get_current_win()
    local h = open_ready(rec, spec { modal = false })
    h:focus()
    eq(rec.float.win, vim.api.nvim_get_current_win())
    wait_for(function()
      return last_focus(rec) == true
    end)
    eq(true, last_focus(rec))
    h:blur()
    eq(editor, vim.api.nvim_get_current_win())
    wait_for(function()
      return last_focus(rec) == false
    end)
    eq(false, last_focus(rec))
    rec.done()
  end)

  it("h:blur() with the cursor elsewhere does nothing", function()
    local rec = rig()
    local h = open_ready(rec, spec { modal = false })
    vim.cmd "vnew"
    local other = vim.api.nvim_get_current_win()
    h:blur()
    eq(other, vim.api.nvim_get_current_win())
    vim.api.nvim_win_close(other, true)
    rec.done()
  end)

  it("the same spec again does not take the cursor of a window that is not modal", function()
    local rec = rig()
    local editor = vim.api.nvim_get_current_win()
    local s = spec { modal = false }
    local h1 = ui.app(s)
    vim.cmd "vnew"
    local other = vim.api.nvim_get_current_win()
    eq(h1, ui.app(s))
    eq(other, vim.api.nvim_get_current_win())
    vim.api.nvim_win_close(other, true)
    vim.api.nvim_set_current_win(editor)
    rec.done()
  end)

  it("focus_key maps a normal-mode key that focuses the window, and removes it on close", function()
    local rec = rig()
    local editor = vim.api.nvim_get_current_win()
    local h = ui.app(spec { modal = false, focus_key = "<C-w>m" })
    local map = vim.fn.maparg("<C-w>m", "n", false, true)
    eq("opentui: focus Fake app", map.desc)
    map.callback()
    eq(rec.float.win, vim.api.nvim_get_current_win())
    vim.api.nvim_set_current_win(editor)
    h:close()
    vim.wait(500, function()
      return not h:is_open()
    end, 5)
    eq(0, vim.tbl_count(vim.fn.maparg("<C-w>m", "n", false, true)))
    rec.done()
  end)

  it("ui.focus(id) focuses an open app that is not modal, and says why when it cannot", function()
    local rec = rig()
    local editor = vim.api.nvim_get_current_win()
    ui.app(spec { modal = false })
    eq(true, ui.focus "fake.app")
    eq(rec.float.win, vim.api.nvim_get_current_win())
    vim.api.nvim_set_current_win(editor)
    -- no id: the one app that is open
    eq(true, ui.focus())
    eq(rec.float.win, vim.api.nvim_get_current_win())
    local ok_, why = ui.focus "nope"
    eq(false, ok_)
    ok(why:find('no open window "nope"', 1, true), why)
    rec.done()
    local ok2, why2 = ui.focus()
    eq(false, ok2)
    ok(why2:find("no window to focus", 1, true), why2)
  end)
end)

describe("ui.app when the process dies", function()
  it("a non-zero exit with no output still says so, with the exit code", function()
    local rec = rig()
    local closed
    open_ready(
      rec,
      spec {
        on_close = function(r)
          closed = r
        end,
      }
    )
    rec.exit(3)
    eq("error", closed)
    vim.wait(500, function()
      return #rec.notices > 0
    end, 5)
    local n = rec.notices[#rec.notices]
    ok(n and n.msg:find("the window process stopped (exit 3)", 1, true), vim.inspect(rec.notices))
    eq(vim.log.levels.ERROR, n.level)
    rec.done()
  end)

  it("with output the notice has both the exit code and the last lines", function()
    local rec = rig()
    open_ready(rec)
    rec.opts.on_exit(1, { "the app crashed", "error: boom" })
    vim.wait(500, function()
      return #rec.notices > 0
    end, 5)
    local n = rec.notices[#rec.notices]
    ok(n.msg:find("exit 1", 1, true) and n.msg:find("Last output:\nthe app crashed\nerror: boom", 1, true), n.msg)
    rec.done()
  end)

  it("a clean exit says nothing", function()
    local rec = rig()
    open_ready(rec)
    rec.exit(0)
    vim.wait(50)
    eq({}, rec.notices)
    rec.done()
  end)

  it("a crash while a handler is running tears the window down at once and drops the late result", function()
    with_log(function()
      local rec = rig()
      local closed = {}
      local later = {}
      local s = spec {
        on_close = function(r)
          closed[#closed + 1] = r
        end,
        handlers = {
          slow = function(_, ctx)
            rec.exit(1) -- the app dies while this handler is still working
            later.closed_inside = #closed
            later.open_inside = ctx.handle:is_open()
            return { late = true }
          end,
        },
      }
      local _, id = open_ready(rec, s)
      local r = rec.peer(id, "call", { handler = "slow" })
      eq({ 1 }, { later.closed_inside }, "torn down before the handler returned")
      eq(false, later.open_inside)
      eq({ "error" }, closed, "on_close once, with error")
      eq(false, r.ok, "the late result is not sent on")
      ok(r.result == nil)
      eq(0, require("opentui.session").count())
      rec.done()
    end)
  end)
end)

describe("ui.app teardown", function()
  it("leaves no window, buffer, autocmd or session behind", function()
    local rec = rig()
    local before = snapshot()
    local closed
    local h, id = open_ready(
      rec,
      spec {
        on_close = function(r)
          closed = r
        end,
      }
    )
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq("quit", closed)
    eq(false, h:is_open())
    eq(before, snapshot())
    rec.done()
  end)
end)
