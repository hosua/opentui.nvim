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

  it("a toast that times out while the cursor rests leaves none of its own autocommands behind", function()
    --- Autocommands whose callback was written in notify.lua (popup.nvim's own are not counted).
    local function count()
      local n = 0
      for _, a in ipairs(vim.api.nvim_get_autocmds {}) do
        if type(a.callback) == "function" then
          local src = debug.getinfo(a.callback, "S").source
          if src:find("opentui/notify.lua", 1, true) then
            n = n + 1
          end
        end
      end
      return n
    end
    local before = count()
    for _ = 1, 5 do
      local t = ui.toast("x", { timeout_ms = 20 })
      vim.wait(2000, function()
        return not t.is_open()
      end)
    end
    local kept = ui.toast("y", { timeout_ms = false })
    ok(count() > before, "an open window has its autocommands (the check can see them)")
    kept.close()
    vim.wait(100)
    eq(before, count())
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
    end, 'opts.level: expected "plain"')
    raises(function()
      ui.toast({ "a" }, { colour = "red" })
    end, "opts.colour: unknown field")
    raises(function()
      ui.toast({ "a" }, { timeout_ms = 0 })
    end, "opts.timeout_ms: expected a number > 0 or false")
  end)
end)

describe("ui.toast close_on_activity and on_close", function()
  local float = require "popup.float"
  local supported = (function()
    local src = debug.getinfo(float.toast, "S").source:sub(2)
    local fh = io.open(src, "r")
    local text = fh and fh:read "*a" or ""
    if fh then
      fh:close()
    end
    return text:find("close_on_activity", 1, true) ~= nil
  end)()

  it("close_on_activity = false survives the cursor moves its own cause triggers", function()
    if not supported then
      return
    end
    local t = ui.toast({ "formatting…" }, { timeout_ms = 400, close_on_activity = false })
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    vim.api.nvim_exec_autocmds("BufLeave", {})
    ok(t.is_open(), "still open after the activity")
    vim.wait(2000, function()
      return not t.is_open()
    end)
    eq(false, t.is_open(), "the timeout still closes it")
  end)

  it("by default the cursor moving closes it", function()
    local t = ui.toast({ "saved" }, { timeout_ms = 2000 })
    vim.api.nvim_exec_autocmds("CursorMoved", {})
    eq(false, t.is_open())
  end)

  it("on_close runs once when the toast is gone", function()
    local n = 0
    local t = ui.toast({ "saved" }, {
      timeout_ms = 30,
      on_close = function()
        n = n + 1
      end,
    })
    vim.wait(2000, function()
      return n > 0 and not t.is_open()
    end)
    eq(1, n)
  end)

  it("raises with the field path", function()
    raises(function()
      ui.toast({ "a" }, { close_on_activity = "no" })
    end, "opts.close_on_activity: expected boolean")
    raises(function()
      ui.toast({ "a" }, { on_close = 3 })
    end, "opts.on_close: expected function")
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

  it("the wait = true legend uses the guarded legend groups and never lists C-c", function()
    local n = ui.notice({ "the push failed" }, { level = "error", title = "Push", wait = true })
    local footer = vim.api.nvim_win_get_config(n.win).footer
    ok(type(footer) == "table", "footer is chunks")
    local text = ""
    for _, c in ipairs(footer) do
      text = text .. c[1]
      if c[2] then
        ok(c[2] == "OpenTUILegendKey" or c[2] == "OpenTUILegendDesc", "unguarded group " .. tostring(c[2]))
      end
    end
    ok(not text:lower():find("c-c", 1, true) and not text:find("<C-c>", 1, true) and not text:find("^c", 1, true), text)
    eq("", vim.fn.maparg("<C-c>", "n", false, false) == "" and "" or "mapped")
    n.close()
  end)

  it("on_close runs once the dialog is answered (wait = true)", function()
    local closed = 0
    local n = ui.notice({ "the push failed" }, {
      wait = true,
      level = "error",
      on_close = function()
        closed = closed + 1
      end,
    })
    eq(0, closed)
    vim.api.nvim_set_current_win(n.win)
    vim.api.nvim_feedkeys(vim.keycode "<CR>", "x", false)
    vim.wait(1000, function()
      return closed > 0
    end)
    eq(1, closed)
    eq(false, n.is_open())
  end)

  it("on_close runs when a plain notice is closed", function()
    local closed = 0
    local n = ui.notice({ "read me" }, {
      on_close = function()
        closed = closed + 1
      end,
    })
    n.close()
    vim.wait(500, function()
      return closed > 0
    end)
    eq(1, closed)
  end)

  it("raises with the field path", function()
    raises(function()
      ui.notice({ "a" }, { on_close = "x" })
    end, "opts.on_close: expected function")
    raises(function()
      ui.notice(5)
    end, "lines: expected a string or a non-empty list")
    raises(function()
      ui.notice({ "a" }, { wait = true, level = "x" })
    end, "opts.level")
    ok(notify.TOAST_MS > 0)
  end)
end)

describe("ui.toast corners and stacking", function()
  local function cfg(t)
    return vim.api.nvim_win_get_config(t.win)
  end

  it("top_right sits in the top right corner", function()
    local t = ui.toast({ "saved" }, { position = "top_right", timeout_ms = 5000 })
    local c = cfg(t)
    eq("editor", c.relative)
    eq(0, c.row)
    eq(vim.o.columns - (c.width + 2) - 1, c.col)
    t.close()
  end)

  it("a second top_right toast lands under the first, not on it", function()
    local a = ui.toast({ "one" }, { position = "top_right", timeout_ms = 5000 })
    local b = ui.toast({ "two", "lines" }, { position = "top_right", timeout_ms = 5000 })
    local ca, cb = cfg(a), cfg(b)
    eq(ca.col + ca.width, cb.col + cb.width) -- right edges line up
    eq(ca.row + ca.height + 2, cb.row)
    ok(vim.deep_equal({ a.win, b.win }, require("opentui.notify").stacked "top_right"))
    a.close()
    -- the closed one leaves a gap; the remaining toast slides up
    vim.wait(200, function()
      return cfg(b).row == 0
    end)
    eq(0, cfg(b).row)
    b.close()
  end)

  it("bottom_right stacks upward", function()
    local a = ui.toast({ "one" }, { position = "bottom_right", timeout_ms = 5000 })
    local b = ui.toast({ "two" }, { position = "bottom_right", timeout_ms = 5000 })
    local ca, cb = cfg(a), cfg(b)
    ok(cb.row < ca.row, ("%d < %d"):format(cb.row, ca.row))
    eq(cb.row + cb.height + 2, ca.row)
    a.close()
    b.close()
  end)

  it("a new toast writes its own place only, not every open toast's", function()
    local open = {}
    -- three and a fourth: a headless screen has 24 lines, and a toast is 5 of them with its border
    for i = 1, 3 do
      open[i] = ui.toast({ "toast " .. i }, { position = "bottom_right", timeout_ms = 5000 })
    end
    local others, set_config = 0, vim.api.nvim_win_set_config
    local watched = {}
    for _, t in ipairs(open) do
      watched[t.win] = true
    end
    vim.api.nvim_win_set_config = function(win, c)
      if watched[win] then
        others = others + 1
      end
      return set_config(win, c)
    end
    local ok_, newest = pcall(ui.toast, { "toast 4" }, { position = "bottom_right", timeout_ms = 5000 })
    vim.api.nvim_win_set_config = set_config
    ok(ok_, tostring(newest))
    eq(0, others, "writes to windows that did not move")
    local prev = cfg(open[3])
    local c = cfg(newest)
    eq(c.row + c.height + 2, prev.row, "it still lands over the one before")
    for _, t in ipairs(open) do
      t.close()
    end
    newest.close()
  end)

  it("top_right and bottom_right do not share a stack", function()
    local a = ui.toast({ "one" }, { position = "top_right", timeout_ms = 5000 })
    local b = ui.toast({ "two" }, { position = "bottom_right", timeout_ms = 5000 })
    eq(0, cfg(a).row)
    ok(cfg(b).row > 2)
    a.close()
    b.close()
  end)

  it("an unknown position raises with the field path", function()
    raises(function()
      ui.toast({ "a" }, { position = "left" })
    end, 'opts.position: expected "center", "top_right" or "bottom_right"')
  end)

  it("a toast that closes on its own leaves the stack", function()
    local a = ui.toast({ "one" }, { position = "top_right", timeout_ms = 30 })
    local b = ui.toast({ "two" }, { position = "top_right", timeout_ms = 5000 })
    vim.wait(2000, function()
      return not a.is_open()
    end)
    vim.wait(200, function()
      return cfg(b).row == 0
    end)
    eq(0, cfg(b).row)
    b.close()
  end)
end)
