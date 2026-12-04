--- ui.toast and ui.notice: thin wrappers over popup.float.toast and note, no host process.
local ui = require "opentui.ui"
local notify = require "opentui.notify"
local session_mod = require "opentui.session"

local function raises(fn, path)
  local ok_, err = pcall(fn)
  eq(false, ok_)
  ok(tostring(err):find(path, 1, true), ("expected %q in: %s"):format(path, tostring(err)))
end

describe("ui.toast", function()
  it("opens a non-focusable float with the lines and closes on its own", function()
    local wins = #vim.api.nvim_list_wins()
    local t = ui.toast({ "saved", "2 files" }, { level = "ok", timeout_ms = 30 })
    ok(t.is_open())
    eq(wins + 1, #vim.api.nvim_list_wins())
    local text = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(t.win), 0, -1, false), "\n")
    ok(text:find("saved", 1, true) and text:find("2 files", 1, true), text)
    eq(false, vim.api.nvim_win_get_config(t.win).focusable)
    ok(vim.wo[t.win].winhighlight:find("FloatBorder:PopupOk", 1, true), vim.wo[t.win].winhighlight)
    vim.wait(2000, function()
      return not t.is_open()
    end)
    eq(false, t.is_open())
    eq(wins, #vim.api.nvim_list_wins())
  end)

  it("a string is its lines; the level picks the border by meaning", function()
    for level, group in pairs { ok = "PopupOk", info = "PopupInfo", warn = "PopupWarn", error = "PopupError" } do
      local t = ui.toast("hello\nworld", { level = level, timeout_ms = 1000 })
      ok(vim.wo[t.win].winhighlight:find("FloatBorder:" .. group, 1, true), level)
      t.close()
      eq(false, t.is_open())
    end
    local t = ui.toast "no options"
    ok(vim.wo[t.win].winhighlight:find("FloatBorder:PopupInfo", 1, true))
    t.close()
  end)

  it("starts no process and no session", function()
    local t = ui.toast { "x" }
    eq(0, session_mod.count())
    t.close()
  end)

  it("raises with the field path", function()
    raises(function()
      ui.toast {}
    end, "lines: expected a string or a non-empty list")
    raises(function()
      ui.toast { "a", 2 }
    end, "lines[2]: expected string")
    raises(function()
      ui.toast({ "a" }, { level = "loud" })
    end, 'opts.level: expected "ok"')
    raises(function()
      ui.toast({ "a" }, { colour = "red" })
    end, "opts.colour: unknown field")
    raises(function()
      ui.toast({ "a" }, { timeout_ms = 0 })
    end, "opts.timeout_ms: expected a number > 0")
  end)
end)

describe("ui.notice", function()
  it("is popup.float.note: a float with the lines, bordered by level", function()
    local n = ui.notice({ "something to read" }, { level = "warn" })
    ok(n.is_open())
    local text = table.concat(vim.api.nvim_buf_get_lines(n.buf, 0, -1, false), "\n")
    ok(text:find("something to read", 1, true), text)
    ok(vim.wo[n.win].winhighlight:find("FloatBorder:PopupWarn", 1, true), vim.wo[n.win].winhighlight)
    n.close()
    eq(false, n.is_open())
  end)

  it("with wait = true it is a one-choice dialog that waits for ⏎, titled", function()
    local n = ui.notice({ "the push failed" }, { level = "error", title = "Push", wait = true })
    ok(n.is_open())
    local text = table.concat(vim.api.nvim_buf_get_lines(n.buf, 0, -1, false), "\n")
    ok(text:find("the push failed", 1, true), text)
    vim.api.nvim_set_current_win(n.win)
    vim.api.nvim_feedkeys(vim.keycode "<CR>", "x", false)
    vim.wait(1000, function()
      return not n.is_open()
    end)
    eq(false, n.is_open())
  end)

  it("raises with the field path", function()
    raises(function()
      ui.notice(5)
    end, "lines: expected a string or a non-empty list")
    raises(function()
      ui.notice({ "a" }, { wait = true, level = "x" })
    end, "opts.level")
    ok(notify.TOAST_MS > 0)
  end)
end)
