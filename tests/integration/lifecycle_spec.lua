--- A window's process and the editor's memory, with the real binary: the process ends when Neovim
--- goes away (killed, or the channel closed), forty windows leave nothing behind in Neovim, and an
--- idle host stays inside a memory budget. Needs the built binary (`make build`) and Linux (/proc).
--- Every process the spec starts is stopped by pid, whether the checks passed or not.
local ui = require "opentui.ui"
local demo = require "opentui.demo"
local session_mod = require "opentui.session"
local opentui = require "opentui"

if vim.fn.executable(opentui.bin()) == 0 then
  error("build the binary first: make build", 0)
end
require("opentui.config").resolve { auto_build = false }
vim.o.columns, vim.o.lines = 120, 40

local function wait(what, cond, ms)
  if not vim.wait(ms or 15000, cond, 10) then
    error("timed out waiting for " .. what, 2)
  end
end

--- Whether `pid` runs: a zombie has ended.
local function running(pid)
  local f = io.open(("/proc/%d/stat"):format(pid))
  if not f then
    return false
  end
  local stat = f:read "*a"
  f:close()
  return stat:match "^%d+ %b() (%a)" ~= "Z"
end

--- Fields of /proc/<pid>/smaps_rollup in kB.
local function rollup(pid)
  local f = io.open(("/proc/%d/smaps_rollup"):format(pid))
  if not f then
    return nil
  end
  local out = {}
  for line in f:lines() do
    local k, v = line:match "^(%w+):%s+(%d+) kB"
    if k then
      out[k] = tonumber(v)
    end
  end
  f:close()
  return out
end

local OPEN = {
  list = function()
    return ui.list {
      id = "lc.list",
      title = "Lifecycle",
      sections = {
        { id = "s", title = "Rows", rows = { { id = "a", label = "alpha" }, { id = "b", label = "beta" } } },
      },
    }
  end,
  app = function()
    return ui.app(demo.app_spec { say = function() end })
  end,
  confirm = function()
    return ui.confirm(demo.confirm_spec { say = function() end })
  end,
}

--- Open a window of `kind` and wait for its first frame. Returns the handle and the process id.
local function open_ready(kind)
  local h = OPEN[kind]()
  ok(h.session and h.session.term, "the window did not open")
  wait("the host to say ready", function()
    return h.session.ready
  end)
  return h, vim.fn.jobpid(h.session.term.job)
end

--- End a window the way a user does, then make sure the process is gone.
local function finish(h, pid)
  if h and h:is_open() then
    pcall(h.close, h)
    vim.wait(3000, function()
      return session_mod.count() == 0
    end, 10)
  end
  session_mod.reset()
  ui.open_lists = {}
  if pid and running(pid) then
    pcall(vim.uv.kill, pid, "sigkill")
  end
end

describe("a window's process ends with its editor", function()
  for _, kind in ipairs { "list", "app" } do
    it(("%s: the host exits when Neovim closes the RPC channel but the terminal stays open"):format(kind), function()
      local h, pid = open_ready(kind)
      local reason, said = nil, {}
      h.session.on_closed = function(_, r)
        reason = r
      end
      local notify = vim.notify
      vim.notify = function(msg)
        said[#said + 1] = msg
      end
      local ok_, err = pcall(function()
        vim.fn.chanclose(h.session.chan)
        wait("the host process to end", function()
          return not running(pid)
        end, 2000)
        wait("the session to be torn down", function()
          return session_mod.count() == 0
        end, 2000)
        eq("error", reason)
        wait("the notice", function()
          return #said > 0
        end, 1000)
        ok(said[1]:find("the window process stopped (exit 1)", 1, true), said[1])
      end)
      vim.notify = notify
      finish(h, pid)
      if not ok_ then
        error(err, 0)
      end
    end)
  end

  it("the host exits within 2 s when the Neovim that started it is killed with SIGKILL", function()
    local sock = vim.fn.tempname()
    local child = vim.fn.jobstart {
      "nvim",
      "--headless",
      "-u",
      "NONE",
      "--cmd",
      "let &rtp = " .. vim.fn.string(vim.o.runtimepath),
      "--cmd",
      "set columns=120 lines=40",
      "--listen",
      sock,
    }
    local host_pid
    local ok_, err = pcall(function()
      wait("the child Neovim to listen", function()
        return vim.uv.fs_stat(sock) ~= nil
      end, 5000)
      local chan = vim.fn.sockconnect("pipe", sock, { rpc = true })
      host_pid = vim.rpcrequest(
        chan,
        "nvim_exec_lua",
        [[
          require("opentui.config").resolve { auto_build = false }
          local h = require("opentui.ui").list { id = "lc.kill", title = "Kill me", sections = { { id = "s", title = "S", rows = { { id = "a", label = "alpha" } } } } }
          vim.wait(15000, function() return h.session.ready end, 10)
          return vim.fn.jobpid(h.session.term.job)
        ]],
        {}
      )
      ok(host_pid and host_pid > 0 and running(host_pid), "the child's host did not start")
      vim.fn.chanclose(chan)
      vim.uv.kill(vim.fn.jobpid(child), "sigkill")
      wait("the host to end after its Neovim was killed", function()
        return not running(host_pid)
      end, 2000)
    end)
    pcall(vim.fn.jobstop, child)
    if host_pid and running(host_pid) then
      pcall(vim.uv.kill, host_pid, "sigkill")
    end
    if not ok_ then
      error(err, 0)
    end
  end)
end)

--- What a Neovim holds on to: loaded buffers, windows, sessions, autocommands, temp files, Lua heap.
local function footprint()
  collectgarbage "collect"
  collectgarbage "collect"
  local bufs = 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then
      bufs = bufs + 1
    end
  end
  return {
    bufs = bufs,
    wins = #vim.api.nvim_list_wins(),
    sessions = session_mod.count(),
    autocmds = #vim.api.nvim_get_autocmds {},
    tmpfiles = #vim.fn.readdir(vim.fn.fnamemodify(vim.fn.tempname(), ":h")),
    lua_kb = collectgarbage "count",
  }
end

describe("opening and closing windows leaves nothing behind in Neovim", function()
  -- Before the fix a list window kept ~16 KB of Lua heap for ever, a tabs window ~25 KB: Neovim keeps a
  -- registry reference to every Lua on_exit callback of a job, and the closure held the whole window.
  local CYCLES, WARM, SLACK_KB = 40, 10, 100
  for _, kind in ipairs { "list", "confirm", "app" } do
    it(
      ("%s: %d cycles leave no buffer, window, session, autocommand or file, and the Lua heap stays flat"):format(
        kind,
        CYCLES
      ),
      function()
        local base, warm, last
        for i = 1, CYCLES do
          local h, pid = open_ready(kind)
          finish(h, pid)
          wait("the process to end", function()
            return not running(pid)
          end, 3000)
          if i == 1 then
            base = footprint()
          elseif i == WARM then
            warm = footprint()
          elseif i == CYCLES then
            last = footprint()
          end
        end
        for _, k in ipairs { "bufs", "wins", "sessions", "autocmds", "tmpfiles" } do
          eq(base[k], last[k], k .. " after " .. CYCLES .. " windows")
        end
        local grew = last.lua_kb - warm.lua_kb
        ok(
          grew < SLACK_KB,
          ("the Lua heap grew %.0f KB over %d windows (%.1f KB each); allowed %d KB"):format(
            grew,
            CYCLES - WARM,
            grew / (CYCLES - WARM),
            SLACK_KB
          )
        )
      end
    )
  end
end)

describe("an idle host stays inside its memory budget", function()
  -- Measured on the default build, 120x40, a two-row list: settled RSS 96 MB, of which 30 MB is
  -- anonymous memory (the rest is the executable's own pages, shared by every window). The build
  -- before this budget existed measured 109 MB RSS and 42 MB anonymous. Headroom is about 15%.
  local ANON_KB, RSS_KB = 40 * 1024, 115 * 1024
  it("list: anonymous memory and RSS of the host process, 1.5 s after its first frame", function()
    if not vim.uv.fs_stat "/proc/self/smaps_rollup" then
      return
    end
    local h, pid = open_ready "list"
    local ok_, err = pcall(function()
      vim.wait(1500)
      local r = rollup(pid)
      ok(r, "no smaps_rollup for the host")
      ok(r.Anonymous <= ANON_KB, ("anonymous %.1f MB, budget %.0f MB"):format(r.Anonymous / 1024, ANON_KB / 1024))
      ok(r.Rss <= RSS_KB, ("RSS %.1f MB, budget %.0f MB"):format(r.Rss / 1024, RSS_KB / 1024))
    end)
    finish(h, pid)
    if not ok_ then
      error(err, 0)
    end
  end)
end)
