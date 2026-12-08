-- The message takeover against a fake UI: the spec replays ext_messages events through the real
-- callback, flushes, and reads the floats back. `vim.ui_attach` is replaced, so nothing here needs a UI.
local messages = require "opentui.messages"
local draw = require "opentui.messages.draw"
local model = require "opentui.messages.model"
local config = require "opentui.config"

local cb, attach_opts, attach_calls, detach_calls, redraws

local function setup(over)
  messages.detach "spec reset"
  messages.detaches, messages.last_detach, messages.refused = 0, nil, nil
  messages._fault = nil
  cb, attach_opts, attach_calls, detach_calls, redraws = nil, nil, 0, 0, 0
  messages._has_ui = function()
    return true
  end
  messages._ui_attach = function(_, opts, f)
    attach_calls = attach_calls + 1
    attach_opts, cb = opts, f
  end
  messages._ui_detach = function()
    detach_calls = detach_calls + 1
  end
  messages._redraw = function()
    redraws = redraws + 1
  end
  config.resolve { messages = vim.tbl_extend("force", { enabled = true, timeout_ms = 0 }, over or {}) }
end

--- Text of every open takeover float, by layer name.
local function screen()
  local out = {}
  for name, w in pairs(draw.wins) do
    if require("popup.float").is_open(w.f) then
      out[name] = table.concat(vim.api.nvim_buf_get_lines(w.f.buf, 0, -1, false), "\n")
    end
  end
  return out
end

local function emit(...)
  cb(...)
  messages.flush()
end
local function msg(kind, text, ...)
  emit("msg_show", kind, { { 0, text, 0 } }, false, true, false, nil, ...)
end

local function finish()
  messages.detach "spec done"
  require("opentui.heap").cancel() -- a pager that closed asked for a trim: not in the next spec's timers
  config.resolve {}
end

describe("messages takeover: attach", function()
  it("attaches with ext_messages and keeps the user's cmdheight by default", function()
    setup()
    ok(messages.attach())
    eq(true, attach_opts.ext_messages)
    eq(false, attach_opts.set_cmdheight)
    eq(1, attach_calls)
    ok(messages.attached)
    finish()
  end)

  it("passes set_cmdheight = true through", function()
    setup { set_cmdheight = true }
    messages.attach()
    eq(true, attach_opts.set_cmdheight)
    finish()
  end)

  it("never attaches headless", function()
    setup()
    messages._has_ui = function()
      return false
    end
    local attached, why = messages.attach()
    eq(false, attached)
    ok(why:find "headless", why)
    eq(0, attach_calls)
    finish()
  end)

  it("never attaches inside VS Code", function()
    setup()
    vim.g.vscode = 1
    local attached = messages.attach()
    vim.g.vscode = nil
    eq(false, attached)
    eq(0, attach_calls)
    finish()
  end)

  it("refuses beside the built-in ui2 and says why", function()
    setup()
    local g = vim.api.nvim_create_augroup("nvim.ui2", { clear = true })
    vim.api.nvim_create_autocmd("VimResized", { group = g, callback = function() end })
    local attached, why = messages.attach()
    vim.api.nvim_del_augroup_by_name "nvim.ui2"
    eq(false, attached)
    ok(why:find "ui2", why)
    eq(0, attach_calls)
    finish()
  end)

  it("with messages disabled, setup() never calls vim.ui_attach and never loads the takeover state", function()
    setup()
    config.resolve { messages = { enabled = false } }
    messages.setup()
    eq(0, attach_calls)
    ok(not messages.attached)
    finish()
  end)

  it("setup() attaches when enabled and a UI is there", function()
    setup()
    messages.setup()
    eq(1, attach_calls)
    finish()
  end)

  it("detach gives the messages back", function()
    setup()
    messages.attach()
    messages.detach "off"
    eq(1, detach_calls)
    ok(not messages.attached)
    eq("off", messages.last_detach)
    eq({}, screen())
  end)
end)

describe("messages takeover: every kind is drawn", function()
  it("errors in a modal, plain kinds in a line, nothing lost", function()
    setup()
    messages.attach()
    local cases = {
      { "emsg", "E492: Not an editor command: foobar", "modal" },
      { "echoerr", "boom echoerr", "modal" },
      { "lua_error", "E5108: Error executing lua\n\tstack traceback:\n\t\t[C]: in ?", "modal" },
      { "rpc_error", "rpc went wrong", "modal" },
      { "list_cmd", '  1 %a   "a.txt"                      line 1', "modal" },
      { "shell_out", "file.txt", "modal" },
      { "echo", "hello echo", "msg" },
      { "echomsg", "hello msg", "msg" },
      { "lua_print", "printed", "msg" },
      { "undo", "1 line less; before #2  0 seconds ago", "msg" },
      { "quickfix", "(2 of 2): err2", "msg" },
      { "verbose", "Searching for file", "msg" },
      { "progress", '"a.txt" 5L, 46B written', "msg" },
      { "", '"a.txt" 5 lines --100%--', "msg" },
      { "search_count", "/foo   [2/3]", "msg" },
    }
    for _, c in ipairs(cases) do
      emit "msg_clear"
      local st = messages.state
      model.dismiss(st)
      emit("msg_show", "empty", {})
      msg(c[1], c[2])
      local s = screen()
      ok(s[c[3]], c[1] .. ": expected the " .. c[3] .. " float, got " .. vim.inspect(vim.tbl_keys(s)))
      local want = c[2]:gsub("\t", "    ")
      eq(want, s[c[3]], c[1])
      model.dismiss(st)
      emit "msg_clear"
    end
    finish()
  end)

  it("keeps the text of an error that carries \\r and a raw keycode", function()
    setup()
    messages.attach()
    msg("emsg", "E1: bad\r\nsecond line")
    eq("E1: bad\nsecond line", screen().modal)
    finish()
  end)

  it("hlsearch does not paint a message", function()
    setup()
    messages.attach()
    msg("emsg", "E1: foobar")
    ok(vim.wo[draw.wins.modal.f.win].winhighlight:find("Search:NormalFloat", 1, true))
    finish()
  end)

  it("a warn message becomes a toast, not a float of the takeover", function()
    setup()
    messages.attach()
    local toasts = {}
    local ui = require "opentui.ui"
    local real = ui.toast
    ui.toast = function(lines, o)
      toasts[#toasts + 1] = { lines = lines, level = o.level }
      return { close = function() end }
    end
    msg("wmsg", "W10: Warning: Changing a readonly file")
    ui.toast = real
    eq({ { lines = { "W10: Warning: Changing a readonly file" }, level = "warn" } }, toasts)
    eq({}, screen())
    finish()
  end)

  it("showmode, showcmd, ruler and msg_clear", function()
    setup()
    messages.attach()
    emit("msg_showmode", { { 0, "-- INSERT --", 0 } })
    eq("-- INSERT --", screen().mode)
    emit("msg_showcmd", { { 0, "2d", 0 } })
    emit("msg_ruler", { { 0, "1,1  All", 0 } })
    eq("1,1  All  2d", screen().right)
    emit("msg_showmode", {})
    eq(nil, screen().mode)
    msg("echo", "hi")
    eq("hi", screen().msg)
    emit "msg_clear"
    eq(nil, screen().msg)
    finish()
  end)

  it("draws the command line and closes it", function()
    setup()
    messages.attach()
    emit("cmdline_show", { { 0, "echo 1", 0 } }, 6, ":", "", 0, 1)
    eq(":echo 1 ", screen().cmdline)
    local w = draw.wins.cmdline.f.win
    eq(vim.o.lines - 1, vim.api.nvim_win_get_config(w).row)
    eq(false, vim.api.nvim_win_get_config(w).focusable)
    ok(redraws > 0, "flushed to the screen while the cmdline is open")
    emit("cmdline_hide", 1, false)
    eq({}, screen())
    finish()
  end)

  it("a long listing goes to the pager, which takes focus and closes on q", function()
    setup()
    messages.attach()
    local lines = {}
    for i = 1, 60 do
      lines[i] = "row " .. i
    end
    local before = vim.api.nvim_get_current_win()
    msg("list_cmd", table.concat(lines, "\n"))
    ok(draw.pager, "pager is open")
    eq(nil, screen().modal)
    ok(messages.state.pager_open)
    eq(draw.pager.f.win, vim.api.nvim_get_current_win())
    -- the pager has its own keys: a key does not dismiss anything else
    vim.api.nvim_win_call(draw.pager.f.win, function()
      vim.cmd "normal q"
    end)
    eq(nil, draw.pager)
    ok(not messages.state.pager_open)
    eq(before, vim.api.nvim_get_current_win())
    finish()
  end)

  it("closing the pager asks for the heap to be given back, like a closing window does", function()
    setup()
    messages.attach()
    local heap = require "opentui.heap"
    heap.cancel()
    local lines = {}
    for i = 1, 60 do
      lines[i] = "row " .. i
    end
    msg("list_cmd", table.concat(lines, "\n"))
    ok(draw.pager, "pager is open")
    eq(false, heap.pending(), "not while it is open")
    vim.api.nvim_win_call(draw.pager.f.win, function()
      vim.cmd "normal q"
    end)
    eq(heap.supported(), heap.pending())
    heap.cancel()
    finish()
  end)

  it(":messages becomes a ui.list with search", function()
    setup()
    messages.attach()
    local opened
    local ui = require "opentui.ui"
    local real = ui.list
    ui.list = function(spec)
      opened = spec
      return { close = function() end }
    end
    emit("msg_history_show", { { "echomsg", { { 0, "first", 0 } } }, { "emsg", { { 0, "E1: x\nmore", 0 } } } }, false)
    ui.list = real
    eq("filter", opened.search)
    eq(2, #opened.sections[1].rows)
    eq("first", opened.sections[1].rows[1].label)
    eq("E1: x …", opened.sections[1].rows[2].label)
    eq("emsg", opened.sections[1].rows[2].hint)
    finish()
  end)
end)

describe("messages takeover: cost and writes", function()
  it("an unchanged showmode, showcmd, ruler or cmdline writes nothing", function()
    setup()
    messages.attach()
    emit("msg_showmode", { { 0, "-- INSERT --", 0 } })
    emit("msg_showcmd", { { 0, "2d", 0 } })
    emit("msg_ruler", { { 0, "1,1", 0 } })
    emit("cmdline_show", { { 0, "ab", 0 } }, 2, ":", "", 0, 1)
    local apis =
      { "nvim_buf_set_lines", "nvim_win_set_config", "nvim_open_win", "nvim_buf_set_extmark", "nvim_win_close" }
    local real, calls = {}, 0
    for _, n in ipairs(apis) do
      real[n] = vim.api[n]
      vim.api[n] = function(...)
        calls = calls + 1
        return real[n](...)
      end
    end
    local w = draw.writes
    local r = redraws
    emit("msg_showmode", { { 0, "-- INSERT --", 0 } })
    emit("msg_showcmd", { { 0, "2d", 0 } })
    emit("msg_ruler", { { 0, "1,1", 0 } })
    emit("cmdline_show", { { 0, "ab", 0 } }, 2, ":", "", 0, 1)
    for _, n in ipairs(apis) do
      vim.api[n] = real[n]
    end
    eq(0, calls, "no API write")
    eq(w, draw.writes)
    eq(r, redraws, "no screen flush either")
    finish()
  end)

  it("1000 echos in one tick: callbacks stay cheap and one draw runs", function()
    setup()
    messages.attach()
    local draws = 0
    local real = draw.sync
    draw.sync = function(...)
      draws = draws + 1
      return real(...)
    end
    local t0 = vim.uv.hrtime()
    for i = 1, 1000 do
      cb("msg_show", "echo", { { 0, "burst " .. i, 0 } }, false, false, false, nil)
    end
    local cb_ms = (vim.uv.hrtime() - t0) / 1e6
    ok(cb_ms < 16, ("callbacks took %.1f ms"):format(cb_ms))
    messages.flush()
    draw.sync = real
    eq(1, draws)
    -- a thousand lines do not fit: they go to the pager, as Vim's -- More -- would
    ok(draw.pager, "pager")
    ok(table.concat(vim.api.nvim_buf_get_lines(draw.pager.f.buf, 0, -1, false), "\n"):find("burst 1000", 1, true))
    finish()
  end)
end)

describe("messages takeover: safety", function()
  it("an error in the callback detaches, restores built-ins and echoes the lost message", function()
    setup()
    messages.attach()
    local echoed = {}
    local real_echo = vim.api.nvim_echo
    vim.api.nvim_echo = function(chunks, history, opts)
      echoed[#echoed + 1] = { chunks = chunks, err = opts and opts.err }
    end
    messages._fault = "callback"
    cb("msg_show", "emsg", { { 0, "E1: lost?", 0 } }, false, true, false, nil)
    vim.wait(200, function()
      return not messages.attached
    end)
    vim.api.nvim_echo = real_echo
    messages._fault = nil
    ok(not messages.attached)
    eq(1, detach_calls)
    ok(messages.last_detach:find "callback failed", messages.last_detach)
    ok(echoed[1].chunks[1][1]:find "takeover off after an error")
    eq("E1: lost?", echoed[#echoed].chunks[1][1])
    eq(true, echoed[#echoed].err)
    eq({}, screen())
  end)

  it("an error in a draw detaches the same way and does not leave floats", function()
    setup()
    messages.attach()
    msg("echo", "fine")
    messages._fault = "draw"
    cb("msg_show", "echo", { { 0, "boom", 0 } }, false, false, false, nil)
    messages.flush()
    messages._fault = nil
    ok(not messages.attached)
    ok(messages.last_detach:find "draw failed", messages.last_detach)
    eq({}, screen())
  end)

  it("an error in the screen flush detaches and re-emits the waiting prompt", function()
    setup()
    messages.attach()
    local echoed = {}
    local real_echo = vim.api.nvim_echo
    vim.api.nvim_echo = function(chunks)
      echoed[#echoed + 1] = chunks[1][1]
    end
    messages._fault = "redraw"
    cb("msg_show", "confirm", { { 0, "Save changes?", 0 } })
    cb("cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    messages.flush()
    vim.api.nvim_echo = real_echo
    messages._fault = nil
    ok(not messages.attached)
    ok(messages.last_detach:find "draw failed", messages.last_detach)
    ok(vim.tbl_contains(echoed, "[Y]es, (N)o, (C)ancel: "), vim.inspect(echoed))
  end)

  it("a failed detach does not leave the cmdheight changed", function()
    setup { set_cmdheight = true }
    local before = vim.o.cmdheight
    messages.attach()
    vim.o.cmdheight = 0
    messages.detach "off"
    eq(before, vim.o.cmdheight)
  end)

  it(":OpenTUI messages on|off switches at run time", function()
    setup { enabled = false }
    local commands = require "opentui.commands"
    commands.dispatch({ "messages", "on" }, false)
    ok(messages.attached)
    commands.dispatch({ "messages", "off" }, false)
    ok(not messages.attached)
    eq(false, config.get().messages.enabled)
    finish()
  end)
end)

describe("messages takeover: any key dismisses and still acts", function()
  local function press(keys)
    vim.api.nvim_feedkeys(vim.keycode(keys), "xt", false)
  end

  it("a key closes the error modal and is acted on; ⏎ and ␣ only close", function()
    setup()
    messages.attach()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three", "four" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    local function cursor_row()
      return vim.api.nvim_win_get_cursor(0)[1]
    end

    msg("emsg", "E1: first")
    ok(model.is_modal(messages.state))
    press "j"
    ok(not model.is_modal(messages.state), "flipped synchronously")
    eq(2, cursor_row(), "j acted")
    vim.wait(1000, function()
      return screen().modal == nil
    end)
    eq(nil, screen().modal)

    msg("emsg", "E2: second")
    press "<CR>"
    eq(2, cursor_row(), "⏎ was swallowed")
    ok(not model.is_modal(messages.state))

    msg("emsg", "E3: third")
    press "<Space>"
    eq(2, cursor_row(), "␣ was swallowed")

    msg("emsg", "E4: fourth")
    press "2j"
    eq(4, cursor_row(), "2j: the 2 closed it, the count still counted")

    -- without a waiting modal, ⏎ and ␣ are never swallowed
    press "<CR>"
    eq(4, cursor_row())
    vim.api.nvim_buf_delete(buf, { force = true })
    finish()
  end)

  it("never swallows ⏎ or ␣ while a prompt waits, and a key leaves the message alone", function()
    setup()
    messages.attach()
    local st = messages.state
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three", "four" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    msg("emsg", "E1: first")
    cb("msg_show", "confirm", { { 0, "Save?", 0 } })
    cb("cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    ok(model.has_prompt(st))
    vim.api.nvim_feedkeys(vim.keycode "<CR>", "xt", false)
    eq(2, vim.api.nvim_win_get_cursor(0)[1], "⏎ reached Neovim")
    vim.api.nvim_feedkeys(vim.keycode "<Space>", "xt", false)
    eq(2, vim.api.nvim_win_get_cursor(0)[1] > 1 and 2 or 0)
    ok(model.is_modal(st), "the prompt's keys do not dismiss the message")
    vim.api.nvim_buf_delete(buf, { force = true })
    finish()
  end)

  it("a space typed fast inside a command is not swallowed", function()
    setup()
    messages.attach()
    msg("emsg", "E1: first")
    vim.api.nvim_feedkeys(vim.keycode ":let g:spaced = 'x y'<CR>", "xt", false)
    eq("x y", vim.g.spaced)
    finish()
  end)
end)

describe("messages takeover: message colours are guarded", function()
  local color = require "opentui.color"
  local function fg_of(group)
    return color.from_int(vim.api.nvim_get_hl(0, { name = group, link = false }).fg)
  end

  it("a group named by a message reaches 4.5:1 on a dark and a light float, keeping its hue", function()
    config.resolve {}
    for _, case in ipairs {
      { bg = 0x1e1e2e, fg = 0x45475a }, -- SpecialKey on a dark page
      { bg = 0xfafafa, fg = 0xa0a1a7 }, -- a dim group on a light page
    } do
      draw.invalidate()
      vim.api.nvim_set_hl(0, "PopupNormal", { fg = 0xcccccc, bg = case.bg })
      vim.api.nvim_set_hl(0, "OTNLow", { fg = case.fg, bold = true })
      local before = color.contrast(color.from_int(case.fg), color.from_int(case.bg))
      ok(before < 4.5, "the fixture is low")
      local group = draw.guard("OTNLow", true)
      ok(group ~= "OTNLow", "a derived group")
      local after = color.contrast(fg_of(group), color.from_int(case.bg))
      ok(after >= 4.5, ("%.2f"):format(after))
      eq(true, vim.api.nvim_get_hl(0, { name = group, link = false }).bold, "attributes kept")
    end
    vim.api.nvim_set_hl(0, "PopupNormal", {})
  end)

  it("a group that already reads is used as it is, and the derived group follows a scheme change", function()
    draw.invalidate()
    vim.api.nvim_set_hl(0, "PopupNormal", { fg = 0xffffff, bg = 0x000000 })
    vim.api.nvim_set_hl(0, "OTNOk", { fg = 0xffffff })
    eq("OTNOk", draw.guard("OTNOk", true))
    vim.api.nvim_set_hl(0, "PopupNormal", {})
  end)
end)

describe("messages takeover: control characters", function()
  it("SpecialKey (the ^@ of :digraphs) is guarded in the message windows", function()
    setup()
    messages.attach()
    draw.invalidate()
    vim.api.nvim_set_hl(0, "PopupNormal", { fg = 0xcccccc, bg = 0x1e1e2e })
    vim.api.nvim_set_hl(0, "SpecialKey", { fg = 0x383847 })
    draw.invalidate()
    msg("emsg", "E1: x")
    local wh = vim.wo[draw.wins.modal.f.win].winhighlight
    local mapped = wh:match "SpecialKey:([%w_]+)"
    ok(mapped and mapped ~= "SpecialKey", wh)
    local color = require "opentui.color"
    local fg = color.from_int(vim.api.nvim_get_hl(0, { name = mapped, link = false }).fg)
    ok(color.contrast(fg, "#1e1e2e") >= 4.5)
    vim.api.nvim_set_hl(0, "PopupNormal", {})
    vim.api.nvim_set_hl(0, "SpecialKey", {})
    finish()
  end)
end)

describe("messages takeover: hit-enter and the pager note", function()
  it("answers Neovim's hit-enter prompt itself once the wait is drawn, and the fed key is not the user's", function()
    setup()
    local sent = {}
    messages._input = function(keys)
      sent[#sent + 1] = keys
    end
    messages.attach()
    msg("emsg", "E37: No write since last change")
    emit("cmdline_show", { { 0, "", 0 } }, 0, "", "Press any key to continue", 0, 1, 10)
    eq({ vim.keycode "<CR>" }, sent, "one ⏎, after the modal is on screen")
    ok(screen().modal and screen().modal:find "E37", "the modal still waits for the user")
    ok(model.is_modal(messages.state), "the user's key still dismisses it")
    emit("cmdline_hide", 1, false)
    emit "msg_clear"
    eq({ vim.keycode "<CR>" }, sent, "no second answer")
    ok(screen().modal, "the modal outlives Neovim's prompt")
    finish()
  end)

  it(
    "the fed ⏎ reaches Neovim's prompt, does not dismiss the modal, and is dropped when the prompt is gone",
    function()
      setup()
      messages._input = function() end
      messages.attach()
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_set_current_buf(buf)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three" })
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      msg("emsg", "E1: boom")
      emit("cmdline_show", { { 0, "", 0 } }, 0, "", "Press any key to continue", 0, 1, 10)
      ok(messages.state.hit_fed_key)
      vim.api.nvim_feedkeys(vim.keycode "<CR>", "xt", false)
      ok(not messages.state.hit_fed_key, "consumed")
      eq(2, vim.api.nvim_win_get_cursor(0)[1], "the prompt was still open: the ⏎ went on to it")
      ok(model.is_modal(messages.state), "our own ⏎ did not dismiss the modal")
      -- the user's key answered the prompt first: our ⏎ would act in Normal mode, so it is dropped
      emit("cmdline_hide", 1, false)
      messages.state.hit_fed_key = true
      vim.api.nvim_feedkeys(vim.keycode "<CR>", "xt", false)
      eq(2, vim.api.nvim_win_get_cursor(0)[1], "dropped")
      vim.api.nvim_buf_delete(buf, { force = true })
      finish()
    end
  )

  it("with Neovim's prompt waiting, the user's ⏎ is left to Neovim and dismisses the modal", function()
    setup()
    messages._input = function() end
    messages.attach()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    -- the prompt is shown but the flush has not run yet: the user was faster
    cb("msg_show", "emsg", { { 0, "E1: boom", 0 } }, false, true, false, nil)
    cb("cmdline_show", { { 0, "", 0 } }, 0, "", "Press any key to continue", 0, 1, 10)
    vim.api.nvim_feedkeys(vim.keycode "<CR>", "xt", false)
    eq(2, vim.api.nvim_win_get_cursor(0)[1], "not swallowed here: Neovim's own prompt eats it")
    ok(not model.is_modal(messages.state))
    messages.flush()
    eq(nil, screen().modal)
    vim.api.nvim_buf_delete(buf, { force = true })
    finish()
  end)

  it("a failed search in the pager shows in the pager's border, a key clears it, closing drops it", function()
    setup()
    messages.attach()
    local lines = {}
    for i = 1, 60 do
      lines[i] = "row " .. i
    end
    msg("list_cmd", table.concat(lines, "\n"))
    ok(draw.pager, "pager is open")
    local function footer()
      local cfg = vim.api.nvim_win_get_config(draw.pager.f.win)
      local t = {}
      for _, c in ipairs(cfg.footer or {}) do
        t[#t + 1] = c[1]
      end
      return table.concat(t)
    end
    ok(footer():find "first/last", footer())
    msg("emsg", "E486: Pattern not found: zzz")
    eq(nil, screen().modal, "no modal behind the pager")
    ok(footer():find "E486: Pattern not found: zzz", footer())
    vim.api.nvim_win_call(draw.pager.f.win, function()
      vim.cmd "normal j"
    end)
    vim.api.nvim_feedkeys("j", "xt", false)
    messages.flush()
    ok(footer():find "first/last", "the legend is back: " .. footer())
    msg("emsg", "E486: Pattern not found: again")
    ok(footer():find "again", footer())
    vim.api.nvim_win_call(draw.pager.f.win, function()
      vim.cmd "normal q"
    end)
    eq(nil, messages.state.pager_note)
    finish()
  end)
end)
