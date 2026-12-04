--- ui.app with the real binary: the example app loads, takes its args, calls a Lua handler and gets
--- the answer, hears an emit, retitles the float, asks for a size, writes the log, and ends its
--- process. Needs the built binary (`make build`).
local ui = require "opentui.ui"
local log = require "opentui.log"
local session_mod = require "opentui.session"
local demo = require "opentui.demo"
local opentui = require "opentui"

if vim.fn.executable(opentui.bin()) == 0 then
  error("build the binary first: make build", 0)
end
require("opentui.config").resolve { auto_build = false }
vim.o.columns, vim.o.lines = 120, 40

local function term_text(h)
  return table.concat(vim.api.nvim_buf_get_lines(h.session.term.float.buf, 0, -1, false), "\n")
end

local function send(h, keys)
  vim.api.nvim_chan_send(vim.bo[h.session.term.float.buf].channel, keys)
end

local function wait(what, cond, ms)
  if not vim.wait(ms or 15000, cond, 20) then
    error("timed out waiting for " .. what, 2)
  end
end

local function screen(h, text)
  if not vim.wait(15000, function()
    return term_text(h):find(text, 1, true)
  end, 20) then
    error(("timed out waiting for `%s` on screen:\n%s"):format(text, term_text(h)), 2)
  end
end

local function with_app(spec, fn)
  local h = ui.app(spec)
  local job = h.session and h.session.term and h.session.term.job
  local ok_, err = pcall(function()
    if not h.session then
      error "the opentui renderer was not chosen"
    end
    wait("the app to say ready", function()
      return h.session.ready
    end)
    fn(h)
  end)
  if h:is_open() then
    pcall(h.close, h)
    vim.wait(2000, function()
      return session_mod.count() == 0
    end, 10)
  end
  session_mod.reset()
  if job then
    pcall(vim.fn.jobstop, job)
  end
  ui.open_lists = {}
  if not ok_ then
    error(err, 0)
  end
  return job
end

describe("ui.app with the real binary", function()
  it("the demo app: args on screen, a handler round trip, an emit, title, resize and log", function()
    local saved_log = log.file
    log.file = tmpdir() .. "/opentui.log"
    local said = {}
    local spec = demo.app_spec {
      say = function(m)
        said[#said + 1] = m
      end,
    }
    local job = with_app(spec, function(h)
      screen(h, "Hello from Lua")
      screen(h, '"greeting":"Hello from Lua"')
      eq("Hello app", h.norm.title)
      -- c: call greet -> Lua answers, then pings the app
      send(h, "c")
      -- a Lua table has no key order, so the reply is matched by its parts
      screen(h, "reply: {")
      screen(h, '"hello":"from Lua"')
      screen(h, 'heard: {"n":1}')
      eq({ "greet #1 from app" }, said)
      -- x: an unknown handler is refused, the app shows the reason
      send(h, "x")
      screen(h, 'unknown handler "nope"')
      -- t: the app retitles the float
      send(h, "t")
      wait("the title", function()
        return h.norm.title == "Hello app (1)"
      end)
      local cfg = vim.api.nvim_win_get_config(h.session.term.float.win)
      eq("Hello app (1)", vim.trim(cfg.title[1][1]))
      -- r: ask for 72x16, granted as asked on a 120x40 screen
      send(h, "r")
      wait("the float to resize", function()
        return vim.api.nvim_win_get_width(h.session.term.float.win) == 72
      end)
      eq(16, vim.api.nvim_win_get_height(h.session.term.float.win))
      -- l: a log line lands in the file
      send(h, "l")
      wait("the log line", function()
        return table.concat(log.tail(), "\n"):find("hello app: 1 retitles", 1, true)
      end)
      ok(table.concat(log.tail(), "\n"):find("opentui.demo.app: hello app", 1, true))
      -- the footer is the legend the app published
      local footer = vim.inspect(cfg.footer)
      for _, want in ipairs { "call greet", "retitle", "resize", "close" } do
        ok(footer:find(want, 1, true), want .. " in " .. footer)
      end
      -- h:emit from Lua reaches the app
      h:emit("ping", { n = 99 })
      screen(h, '{"n":99}')
      -- q closes it and the process ends
      send(h, "q")
      wait("the session to end", function()
        return session_mod.count() == 0
      end)
    end)
    log.file = saved_log
    ok(vim.fn.jobwait({ job }, 5000)[1] ~= -1, "the process is still running")
    eq("closed (quit)", said[#said])
  end)

  it("an entry that does not load closes the window with reason error and shows why", function()
    local dir = tmpdir()
    local path = dir .. "/broken.tsx"
    vim.fn.writefile({ "export default 42" }, path)
    local closed
    local h = ui.app {
      id = "broken",
      entry = path,
      on_close = function(r)
        closed = r
      end,
    }
    wait("the window to close", function()
      return closed ~= nil
    end)
    eq("error", closed)
    eq(false, h:is_open())
    session_mod.reset()
    ui.open_lists = {}
  end)

  --- Open an app whose entry is `source`; returns what on_close got and every notice.
  local function crash(source)
    local path = tmpdir() .. "/crash.tsx"
    vim.fn.writefile(vim.split(source, "\n"), path)
    local closed, notices = nil, {}
    local saved = vim.notify
    vim.notify = function(msg, level)
      notices[#notices + 1] = { msg = msg, level = level }
    end
    local h = ui.app {
      id = "crash",
      entry = path,
      on_close = function(r)
        closed = r
      end,
    }
    local done = vim.wait(15000, function()
      return closed ~= nil
    end, 20)
    vim.wait(500, function()
      return #notices > 0
    end, 20)
    vim.notify = saved
    session_mod.reset()
    ui.open_lists = {}
    return { closed = closed, done = done, notices = notices, handle = h }
  end

  for name, source in pairs {
    ["a component that throws while rendering"] = 'export default function main() { throw new Error("render exploded"); }',
    ["an exception in a timer after the first frame"] = 'export default function main() { setTimeout(() => { throw new Error("timer exploded"); }, 300); return null; }',
    ["a promise nobody caught"] = 'export default function main() { setTimeout(() => { Promise.reject(new Error("rejected promise")); }, 300); return null; }',
  } do
    it(name .. " ends the window with on_close('error') and a notice that says why", function()
      local r = crash(source)
      ok(r.done, "the window never closed: an unclosable window")
      eq("error", r.closed)
      eq(false, r.handle:is_open())
      local text = vim.inspect(r.notices)
      ok(text:find("the window process stopped", 1, true), text)
      ok(
        text:find("exploded", 1, true) or text:find("rejected promise", 1, true),
        "the error is in the notice: " .. text
      )
    end)
  end

  it("a process that exits non-zero with no output still says so, with the exit code", function()
    local r = crash "export default function main() { process.exit(7); }"
    ok(r.done)
    eq("error", r.closed)
    local text = vim.inspect(r.notices)
    ok(text:find("exit 7", 1, true), text)
  end)
end)
