--- ui.notice and ui.toast that wait for an event: timeout_ms = false, dismiss_on (an event, a list,
--- a predicate), focusable, on_close(reason) with the new reason "event", and no timer left behind.
local ui = require "opentui.ui"
local session_mod = require "opentui.session"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

--- Open timers of this process: the count of luv handles of type timer.
local function timers()
  local n = 0
  for _, h in
    ipairs(vim.uv.walk and (function()
      local all = {}
      vim.uv.walk(function(handle)
        all[#all + 1] = handle
      end)
      return all
    end)() or {})
  do
    if h:get_type() == "timer" and not h:is_closing() then
      n = n + 1
    end
  end
  return n
end

local function recorder()
  local r = { reasons = {} }
  r.fn = function(reason)
    r.reasons[#r.reasons + 1] = reason
  end
  return r
end

describe("dismiss_on: an event", function()
  for _, kind in ipairs { "toast", "notice" } do
    it(kind .. " closes on its event, with reason event", function()
      local rec = recorder()
      local m = ui[kind]({ "caps lock is on" }, {
        timeout_ms = false,
        dismiss_on = { event = "User CapsLockOff" },
        on_close = rec.fn,
        position = "top_right",
        level = "warn",
      })
      ok(m.is_open())
      vim.api.nvim_exec_autocmds("User", { pattern = "CapsLockOn" })
      ok(m.is_open(), "another event does not close it")
      vim.api.nvim_exec_autocmds("User", { pattern = "CapsLockOff" })
      eq(false, m.is_open())
      eq({ "event" }, rec.reasons)
    end)
  end

  it("the pattern may be its own field", function()
    local rec = recorder()
    local m = ui.toast(
      { "x" },
      { timeout_ms = false, dismiss_on = { event = "User", pattern = "Gone" }, on_close = rec.fn }
    )
    vim.api.nvim_exec_autocmds("User", { pattern = "Gone" })
    eq(false, m.is_open())
    eq({ "event" }, rec.reasons)
  end)

  it("a plain event closes it (CursorMoved)", function()
    local rec = recorder()
    local m = ui.notice({ "x" }, { dismiss_on = { event = "CursorMoved" }, on_close = rec.fn })
    ok(m.is_open())
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    eq(false, m.is_open())
    eq({ "event" }, rec.reasons)
  end)

  it("a list: any of them closes it", function()
    local m = ui.toast({ "x" }, {
      timeout_ms = false,
      dismiss_on = { { event = "User A" }, { event = "User B" } },
    })
    vim.api.nvim_exec_autocmds("User", { pattern = "B" })
    eq(false, m.is_open())
  end)

  it("the autocmd group is gone with the window", function()
    local m = ui.toast({ "x" }, { timeout_ms = false, dismiss_on = { event = "User Z" } })
    local group = "opentui_modal_" .. m.win
    eq(1, #vim.api.nvim_get_autocmds { group = group })
    m.close()
    eq(false, pcall(vim.api.nvim_get_autocmds, { group = group }))
  end)
end)

describe("dismiss_on: an event under textlock", function()
  for _, kind in ipairs { "toast", "notice" } do
    it(kind .. " closes on TextYankPost once the yank is over, and on_close fires only then", function()
      vim.cmd "enew"
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two" })
      local rec = recorder()
      local m = ui[kind]({ "yanked" }, {
        timeout_ms = false,
        dismiss_on = { event = "TextYankPost" },
        on_close = rec.fn,
      })
      vim.cmd "normal! yy"
      eq({}, rec.reasons, "on_close waits: the window could not be closed under textlock")
      vim.wait(1000, function()
        return not m.is_open()
      end, 10)
      eq(false, m.is_open(), "the float is gone")
      vim.wait(200, function()
        return #rec.reasons > 0
      end, 10)
      eq({ "event" }, rec.reasons)
      eq(false, pcall(vim.api.nvim_get_autocmds, { group = "opentui_modal_" .. m.win }))
      vim.cmd "bwipeout!"
    end)
  end
end)

describe("dismiss_on: a predicate", function()
  it("closes when it turns true, polled every poll_ms, with reason event", function()
    local rec = recorder()
    local on = false
    local m = ui.notice({ "x" }, {
      dismiss_on = function()
        return not on
      end,
      poll_ms = 30,
      on_close = rec.fn,
    })
    -- true at once: closes on the first poll
    vim.wait(1000, function()
      return not m.is_open()
    end, 10)
    eq(false, m.is_open())
    eq({ "event" }, rec.reasons)
  end)

  it("stays while it is false", function()
    local polls = 0
    local m = ui.toast({ "x" }, {
      timeout_ms = false,
      dismiss_on = function()
        polls = polls + 1
        return false
      end,
      poll_ms = 20,
    })
    vim.wait(200, function()
      return polls >= 3
    end, 10)
    ok(polls >= 3, "it was polled: " .. polls)
    ok(m.is_open())
    m.close()
  end)

  it("a predicate that throws closes it with reason error", function()
    local rec = recorder()
    local saved = vim.notify
    local seen
    vim.notify = function(msg)
      seen = msg
    end
    local m = ui.toast({ "x" }, {
      timeout_ms = false,
      dismiss_on = function()
        error "boom"
      end,
      poll_ms = 20,
      on_close = rec.fn,
    })
    vim.wait(1000, function()
      return not m.is_open()
    end, 10)
    vim.notify = saved
    eq({ "error" }, rec.reasons)
    ok(seen and seen:find("boom", 1, true), tostring(seen))
  end)
end)

describe("close reasons and timers", function()
  it("the four reasons: event, timeout, quit, error", function()
    local seen = {}
    local function rec(name)
      return function(r)
        seen[name] = r
      end
    end
    local a = ui.toast({ "a" }, { timeout_ms = false, dismiss_on = { event = "User R1" }, on_close = rec "a" })
    vim.api.nvim_exec_autocmds("User", { pattern = "R1" })
    local b = ui.toast({ "b" }, { timeout_ms = 30, focusable = true, on_close = rec "b" })
    local c = ui.toast({ "c" }, { timeout_ms = false, on_close = rec "c" })
    c:close()
    vim.wait(1000, function()
      return not b.is_open()
    end, 10)
    local saved = vim.notify
    vim.notify = function() end
    local d = ui.toast({ "d" }, {
      timeout_ms = false,
      dismiss_on = function()
        error "x"
      end,
      poll_ms = 20,
      on_close = rec "d",
    })
    vim.wait(1000, function()
      return not d.is_open()
    end, 10)
    vim.notify = saved
    eq({ a = "event", b = "timeout", c = "quit", d = "error" }, seen)
    eq(false, a.is_open())
  end)

  it("h:close() reports quit, or the reason it is given", function()
    local rec = recorder()
    local m = ui.toast({ "x" }, { timeout_ms = false, on_close = rec.fn })
    m:close()
    local rec2 = recorder()
    local m2 = ui.notice({ "x" }, { timeout_ms = false, on_close = rec2.fn })
    m2.close "replaced"
    eq({ "quit" }, rec.reasons)
    eq({ "replaced" }, rec2.reasons)
  end)

  it("on_close runs once even when the window is closed from outside", function()
    local rec = recorder()
    local m = ui.toast({ "x" }, { timeout_ms = false, on_close = rec.fn, focusable = true })
    vim.api.nvim_win_close(m.win, true)
    m.close()
    eq({ "quit" }, rec.reasons)
  end)

  it("no timer survives a close (event, h:close, timeout)", function()
    local base = timers()
    local ms = ui.toast({ "a" }, { timeout_ms = 60, focusable = true })
    local pr = ui.notice({ "b" }, {
      dismiss_on = function()
        return false
      end,
      poll_ms = 20,
    })
    local ev = ui.toast({ "c" }, {
      timeout_ms = 5000,
      dismiss_on = { event = "User Zed" },
    })
    ok(timers() >= base + 3, "three timers while they are open")
    ev.close()
    vim.api.nvim_exec_autocmds("User", { pattern = "Zed" })
    pr.close()
    vim.wait(1000, function()
      return not ms.is_open()
    end, 10)
    vim.wait(100, function()
      return false
    end)
    eq(base, timers())
  end)

  it("a timeout closes a toast that has no event, reason timeout", function()
    local rec = recorder()
    local m = ui.toast({ "x" }, { timeout_ms = 40, focusable = true, on_close = rec.fn })
    vim.wait(1000, function()
      return not m.is_open()
    end, 10)
    eq({ "timeout" }, rec.reasons)
  end)

  it("the plain popup.nvim toast reports timeout too, and quit when it was closed early", function()
    local rec = recorder()
    local m = ui.toast({ "x" }, { timeout_ms = 40, on_close = rec.fn })
    vim.wait(1000, function()
      return not m.is_open()
    end, 10)
    eq({ "timeout" }, rec.reasons)
    local rec2 = recorder()
    local m2 = ui.toast({ "x" }, { timeout_ms = 5000, on_close = rec2.fn })
    m2.close()
    eq({ "quit" }, rec2.reasons)
    local rec3 = recorder()
    ui.toast({ "x" }, { timeout_ms = 5000, on_close = rec3.fn })
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    -- popup.nvim closes it from inside the autocommand, and Neovim delivers WinClosed a little later
    vim.wait(1000, function()
      return #rec3.reasons > 0
    end, 10)
    eq({ "quit" }, rec3.reasons, "the cursor moving is the user, not the clock")
  end)

  it("an event wins over a timeout that has not elapsed; a timeout does not report event", function()
    local rec = recorder()
    local m = ui.toast({ "x" }, { timeout_ms = 5000, dismiss_on = { event = "User Early" }, on_close = rec.fn })
    vim.api.nvim_exec_autocmds("User", { pattern = "Early" })
    eq(false, m.is_open())
    eq({ "event" }, rec.reasons)
  end)

  it("timeout_ms = false has no timer at all", function()
    local base = timers()
    local m = ui.toast({ "x" }, { timeout_ms = false })
    eq(base, timers())
    m.close()
  end)

  it("starts no process and no session", function()
    local m = ui.notice({ "x" }, { timeout_ms = false, dismiss_on = { event = "User Q" } })
    eq(0, session_mod.count())
    m.close()
  end)
end)

describe("focusable", function()
  it("a toast never takes the cursor by default; focusable = true does", function()
    local before = vim.api.nvim_get_current_win()
    local t = ui.toast({ "x" }, { timeout_ms = false })
    eq(false, vim.api.nvim_win_get_config(t.win).focusable)
    eq(before, vim.api.nvim_get_current_win())
    t.close()
    local f = ui.toast({ "x" }, { timeout_ms = false, focusable = true })
    eq(true, vim.api.nvim_win_get_config(f.win).focusable)
    eq(f.win, vim.api.nvim_get_current_win())
    f.close()
  end)

  it("a dismiss_on notice does not take the cursor", function()
    local before = vim.api.nvim_get_current_win()
    local n = ui.notice({ "x" }, { dismiss_on = { event = "User Q2" }, position = "top_right" })
    eq(before, vim.api.nvim_get_current_win())
    eq(false, vim.api.nvim_win_get_config(n.win).focusable)
    n.close()
  end)
end)

describe("spec validation", function()
  it("dismiss_on: field paths", function()
    raises(function()
      ui.toast({ "x" }, { dismiss_on = 3 })
    end, "opts.dismiss_on: expected a table")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { evnt = "User A" } })
    end, "opts.dismiss_on.evnt: unknown field")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { { event = "User A" }, { event = "" } } })
    end, "opts.dismiss_on[2].event: expected a non-empty string")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { event = "User A", pattern = 3 } })
    end, "opts.dismiss_on.pattern: expected a non-empty string")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { event = "not an event!" } })
    end, "opts.dismiss_on.event: expected an autocommand event name")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { { event = "User A" }, 3 } })
    end, "opts.dismiss_on[2]: expected a table")
  end)

  it("timeout_ms, poll_ms, focusable", function()
    raises(function()
      ui.toast({ "x" }, { timeout_ms = true })
    end, "opts.timeout_ms: expected a number > 0 or false")
    raises(function()
      ui.notice({ "x" }, { timeout_ms = -1 })
    end, "opts.timeout_ms")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = function() end, poll_ms = 5 })
    end, "opts.poll_ms: expected a number >= 20")
    raises(function()
      ui.toast({ "x" }, { dismiss_on = { event = "User A" }, poll_ms = 100 })
    end, "opts.poll_ms: only for a dismiss_on function")
    raises(function()
      ui.toast({ "x" }, { focusable = "yes" })
    end, "opts.focusable: expected boolean")
  end)

  it("a bad spec opens nothing", function()
    local wins = #vim.api.nvim_list_wins()
    pcall(ui.toast, { "x" }, { dismiss_on = 3 })
    eq(wins, #vim.api.nvim_list_wins())
  end)
end)
