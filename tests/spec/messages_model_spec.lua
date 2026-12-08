-- The message model: events in, layers out. Pure: no window is opened here (messages_spec.lua draws).
local model = require "opentui.messages.model"

local function new(env)
  return model.new(vim.tbl_extend("force", model.default_env(), env or {}))
end
local function names(st)
  local out = vim.tbl_keys((model.layers(st)))
  table.sort(out)
  return out
end
local function show(st, kind, text, ...)
  model.apply(st, "msg_show", kind, { { 0, text, 0 } }, ...)
  model.prepare(st, function()
    return nil
  end)
end
local function text_of(layer)
  return table.concat(layer.lines, "\n")
end

describe("messages model: kinds", function()
  it("draws an error kind as a danger modal, strips \\r and waits for a key", function()
    for _, kind in ipairs { "emsg", "echoerr", "lua_error", "rpc_error" } do
      local st = new()
      show(st, kind, "E492: Not an editor command: foobar\r")
      local layers = model.layers(st)
      ok(layers.modal, kind)
      eq("danger", layers.modal.level)
      eq("E492: Not an editor command: foobar", text_of(layers.modal))
      ok(model.is_modal(st))
    end
  end)

  it("draws a warning kind as a toast, never in the one-line area", function()
    local st = new()
    show(st, "wmsg", "W10: Warning: Changing a readonly file")
    eq({ "W10: Warning: Changing a readonly file" }, st.toasts)
    eq({}, names(st))
    ok(not model.is_modal(st))
  end)

  it("classifies by highlight group, not by kind (vim.notify WARN is echomsg + WarningMsg)", function()
    local st = new()
    model.apply(st, "msg_show", "echomsg", { { 0, "careful", 7 } }, false, true, false, nil)
    model.prepare(st, function(id)
      return id == 7 and "WarningMsg" or nil
    end)
    eq({ "careful" }, st.toasts)
    local st2 = new()
    model.apply(st2, "msg_show", "echomsg", { { 0, "broken", 9 } }, false, true, false, nil)
    model.prepare(st2, function()
      return "ErrorMsg"
    end)
    eq("danger", model.layers(st2).modal.level)
  end)

  it("draws ordinary kinds in one line at the bottom", function()
    local kinds = {
      "echo",
      "echomsg",
      "lua_print",
      "undo",
      "quickfix",
      "verbose",
      "progress",
      "",
      "mykind",
      "search_cmd",
      "search_count",
    }
    for _, kind in ipairs(kinds) do
      local st = new { lines = 30, columns = 100 }
      show(st, kind, "hello " .. kind)
      local layers = model.layers(st)
      ok(layers.msg, "kind '" .. kind .. "'")
      eq("hello " .. kind, text_of(layers.msg))
      eq(29, layers.msg.rect.row)
      ok(not model.is_modal(st), kind)
    end
  end)

  it("search_count replaces search_cmd and a failing search keeps only the error", function()
    local st = new()
    show(st, "search_cmd", "/foo")
    show(st, "search_count", "/foo   [2/3]")
    eq("/foo   [2/3]", text_of(model.layers(st).msg))
    local st2 = new()
    show(st2, "search_cmd", "/zzz")
    show(st2, "emsg", "E486: Pattern not found: zzz")
    eq("E486: Pattern not found: zzz", text_of(model.layers(st2).modal))
  end)

  it("waits for a key on listings, shell output and multi-line text", function()
    for _, kind in ipairs { "list_cmd", "shell_out", "shell_err", "shell_cmd", "shell_ret" } do
      local st = new()
      show(st, kind, "x")
      ok(model.is_modal(st), kind)
      eq("plain", model.layers(st).modal.level)
    end
    local st = new()
    show(st, "echo", "l1\nl2\nl3")
    eq({ "l1", "l2", "l3" }, model.layers(st).modal.lines)
  end)

  it("a text wider than the screen becomes a plain modal that wraps", function()
    local st = new { columns = 40 }
    show(st, "echo", string.rep("word ", 30))
    local m = model.layers(st).modal
    ok(m and #m.lines > 1, "wrapped")
    for _, l in ipairs(m.lines) do
      ok(vim.fn.strdisplaywidth(l) <= 38, l)
    end
  end)

  it("progress with the same id replaces, echon appends", function()
    local st = new()
    show(st, "progress", "T:  50% prog", false, true, false, "p1")
    show(st, "progress", "T: 100% prog done", false, true, false, "p1")
    eq(1, #st.msgs)
    eq("T: 100% prog done", text_of(model.layers(st).msg))
    local st2 = new()
    show(st2, "echo", "a", false, false, false)
    show(st2, "echo", "b", false, false, true)
    eq("ab", text_of(model.layers(st2).msg))
  end)

  it("empty and msg_clear clear the one-line area but not a waiting error", function()
    local st = new()
    show(st, "echo", "hello")
    model.apply(st, "msg_show", "empty", {})
    eq({}, names(st))
    show(st, "echo", "hello")
    model.apply(st, "msg_clear")
    eq({}, names(st))
    show(st, "emsg", "E1: boom")
    model.apply(st, "msg_clear")
    ok(model.layers(st).modal)
  end)

  it("a new message in a later tick replaces the old one, same-tick ones stack as lines", function()
    local st = new()
    show(st, "echo", "a")
    model.end_tick(st)
    show(st, "echo", "b")
    eq({ "b" }, model.layers(st).msg.lines)
    show(st, "echo", "c")
    eq({ "b", "c" }, model.layers(st).modal.lines)
    ok(model.is_modal(st))
  end)

  it("keeps a bounded stack for a burst of 1000", function()
    local st = new()
    for i = 1, 1000 do
      model.apply(st, "msg_show", "echo", { { 0, "burst " .. i, 0 } }, false, false, false)
    end
    ok(#st.msgs <= model.MAX_MSGS)
    eq("burst 1000", st.msgs[#st.msgs].raw)
  end)

  it("unknown content is plain text: raw keycode bytes are shown as keys", function()
    local st = new()
    show(st, "echo", "x\128kbY")
    ok(not text_of(model.layers(st).msg):find "\128", "no raw bytes")
  end)
end)

describe("messages model: error modal shape", function()
  it("anchors to the bottom, fits the text, grows to the width, wraps, then hands over to the pager", function()
    local env = { lines = 30, columns = 80 }
    local st = new(env)
    show(st, "emsg", "short")
    local m = model.layers(st).modal
    ok(m.rect.width < 40, "fits the text")
    eq(model.prompt_edge(st.env), m.rect.row + m.rect.height + 2, "anchored to the bottom of the editor area")
    eq(env.lines - 2, m.rect.row + m.rect.height + 2, "and the border stays above the statusline row")
    local st2 = new(env)
    show(st2, "emsg", string.rep("long error ", 30))
    local m2 = model.layers(st2).modal
    eq(78, m2.rect.width, "grows to the whole terminal width")
    ok(m2.rect.height > 1, "then wraps")
    local st3 = new { lines = 14, columns = 40 }
    local lines = {}
    for i = 1, 40 do
      lines[i] = "line " .. i
    end
    show(st3, "emsg", table.concat(lines, "\n"))
    local layers, pager = model.layers(st3)
    eq(nil, layers.modal)
    ok(pager and #pager.rows == 40, "40 rows go to the scrolling pager")
  end)

  it("works with cmdheight 0 and 1 and at 80 and 200 columns", function()
    for _, env in ipairs {
      { cmdheight = 0, columns = 80 },
      { cmdheight = 1, columns = 80 },
      { cmdheight = 0, columns = 200 },
      { cmdheight = 1, columns = 200 },
    } do
      local st = new(env)
      show(st, "emsg", "E1: boom")
      local m = model.layers(st).modal
      local edge = model.prompt_edge(st.env)
      eq(edge, m.rect.row + m.rect.height + 2)
      ok(m.rect.col + m.rect.width + 2 <= env.columns)
    end
  end)

  it("the window is at least as wide as its legend", function()
    local st = new()
    show(st, "emsg", "x")
    local m = model.layers(st).modal
    ok(m.rect.width >= model.legend_width(m.legend) - 1)
  end)
end)

describe("messages model: dismissal state", function()
  it("is modal until dismissed, synchronously", function()
    local st = new()
    show(st, "emsg", "E1")
    ok(model.is_modal(st))
    ok(model.dismiss(st))
    ok(not model.is_modal(st))
    ok(not model.dismiss(st))
  end)

  it("a prompt is not modal: its keys are Neovim's", function()
    local st = new()
    model.apply(st, "msg_show", "confirm", { { 0, 'Save changes to "a.txt"?', 0 } })
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    ok(model.has_prompt(st))
    model.apply(st, "cmdline_hide", 1, false)
    ok(not model.has_prompt(st), "cmdline_hide ends the prompt")
    eq(nil, st.prompt_q)
  end)

  it("a pager that is open is not dismissed by a key", function()
    local st = new()
    show(st, "list_cmd", "x")
    st.pager_open = true
    ok(not model.is_modal(st))
  end)
end)

describe("messages model: prompts", function()
  it("parses choices from what Neovim sends", function()
    eq(
      { { key = "Y", desc = "yes" }, { key = "N", desc = "no" }, { key = "C", desc = "cancel" } },
      model.choices "[Y]es, (N)o, (C)ancel: "
    )
    eq({
      { key = "y", desc = "yes" },
      { key = "n", desc = "no" },
      { key = "a", desc = "all" },
      { key = "q", desc = "quit" },
      { key = "l", desc = "last" },
    }, vim.list_slice(model.choices "replace with XX? (y)es/(n)o/(a)ll/(q)uit/(l)ast/scroll up(^E)/down(^Y)", 1, 5))
  end)

  it("draws the question, the prompt and the typed text in a float that never takes focus", function()
    local st = new()
    model.apply(st, "msg_show", "confirm", { { 0, 'Save changes to "a.txt"?', 0 } })
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    model.prepare(st, function() end)
    local p = model.layers(st).prompt
    ok(p, "prompt layer")
    eq(false, p.focusable)
    eq('Save changes to "a.txt"?', p.lines[1])
    ok(p.lines[2]:find("[Y]es, (N)o, (C)ancel:", 1, true))
    eq(
      { "Y", "N", "C" },
      vim.tbl_map(function(c)
        return c.key
      end, p.legend)
    )
  end)

  it("input() has no choices: the legend says how to answer", function()
    local st = new()
    model.apply(st, "cmdline_show", { { 0, "bo", 0 } }, 2, "", "Name? ", 0, 1)
    local p = model.layers(st).prompt
    eq("Name? bo ", p.lines[1])
    eq(
      { "⏎", "Esc" },
      vim.tbl_map(function(c)
        return c.key
      end, p.legend)
    )
    eq(6 + 2, p.cursor.col)
  end)
end)

describe("messages model: the command line", function()
  it("draws :, / and ? with the text and the cursor", function()
    for _, firstc in ipairs { ":", "/", "?" } do
      local st = new()
      model.apply(st, "cmdline_show", { { 0, "echo 1", 0 } }, 6, firstc, "", 0, 1)
      local l = model.layers(st).cmdline
      eq(firstc .. "echo 1 ", l.lines[1])
      eq(7, l.cursor.col)
      eq(23, l.rect.row)
    end
  end)

  it("moves the cursor with cmdline_pos and shows a pending special character", function()
    local st = new()
    model.apply(st, "cmdline_show", { { 0, "abc", 0 } }, 3, ":", "", 0, 1)
    model.apply(st, "cmdline_pos", 1, 1)
    eq(2, model.layers(st).cmdline.cursor.col)
    model.apply(st, "cmdline_special_char", "^", false, 1)
    eq(":a^bc", model.layers(st).cmdline.lines[1])
  end)

  it("nested levels show the innermost, block lines show above, hide removes", function()
    local st = new()
    model.apply(st, "cmdline_show", { { 0, "outer", 0 } }, 5, ":", "", 0, 1)
    model.apply(st, "cmdline_show", { { 0, "1+1", 0 } }, 3, "=", "", 0, 2)
    eq("=1+1 ", model.layers(st).cmdline.lines[1])
    model.apply(st, "cmdline_hide", 2, false)
    eq(":outer ", model.layers(st).cmdline.lines[1])
    model.apply(st, "cmdline_block_show", { { { 0, "for i in [1]", 0 } } })
    model.apply(st, "cmdline_block_append", { { 0, "  echo i", 0 } })
    eq({ "for i in [1]", "  echo i" }, model.layers(st).cmdblock.lines)
    model.apply(st, "cmdline_block_hide")
    model.apply(st, "cmdline_hide", 1, false)
    eq({}, names(st))
  end)

  it("a line longer than the screen wraps over rows like Vim, nothing is cut", function()
    local st = new { columns = 20, lines = 24 }
    local text = string.rep("abcdefghij", 38) -- 380 characters
    model.apply(st, "cmdline_show", { { 0, text, 0 } }, #text, ":", "", 0, 1)
    local l = model.layers(st).cmdline
    eq(":" .. text .. " ", table.concat(l.lines))
    eq(20, #l.lines, "380 characters plus the prompt and the cursor take 20 rows of 20")
    for _, row in ipairs(l.lines) do
      ok(vim.fn.strdisplaywidth(row) <= 20, row)
    end
    eq(23, l.rect.row + l.rect.height - 1, "the last row is the command line row")
    eq(#l.lines - 1, l.cursor.row)
    eq(4, l.rect.row, "it grows upward from the last row")
  end)

  it("the cursor in the middle of a wrapped line is on its own row", function()
    local st = new { columns = 10 }
    model.apply(st, "cmdline_show", { { 0, string.rep("x", 25), 0 } }, 12, ":", "", 0, 1)
    local l = model.layers(st).cmdline
    eq({ row = 1, col = 3, len = 1 }, l.cursor)
  end)

  it("the completion list (wildlist) sits above the command line and goes with it", function()
    local st = new { columns = 40 }
    model.apply(st, "cmdline_show", { { 0, "e fil", 0 } }, 5, ":", "", 0, 1)
    model.apply(
      st,
      "msg_show",
      "wildlist",
      { { 0, "file1.txt file2.txt file3.txt file4.txt file5.txt\n", 0 } },
      false,
      false,
      false,
      1
    )
    local layers = model.layers(st)
    ok(layers.wildlist, "drawn")
    eq(2, #layers.wildlist.lines, "wrapped at the screen width")
    ok(layers.wildlist.lines[1]:find "file1.txt", layers.wildlist.lines[1])
    eq(layers.cmdline.rect.row, layers.wildlist.rect.row + layers.wildlist.rect.height)
    ok(not model.is_modal(st), "it never waits for a key")
    model.apply(st, "msg_show", "empty", {})
    eq(nil, model.layers(st).wildlist)
    model.apply(st, "msg_show", "wildlist", { { 0, "a b\n", 0 } }, false, false, false, 1)
    model.apply(st, "cmdline_hide", 1, false)
    eq({}, names(st))
  end)

  it("a pending special character and a block sit above a wrapped line", function()
    local st = new { columns = 10 }
    model.apply(st, "cmdline_show", { { 0, string.rep("y", 15), 0 } }, 15, ":", "", 0, 1)
    model.apply(st, "cmdline_block_show", { { { 0, "for x in y", 0 } } })
    local layers = model.layers(st)
    eq(layers.cmdline.rect.row, layers.cmdblock.rect.row + layers.cmdblock.rect.height)
  end)

  it("wide characters are measured in cells", function()
    local st = new { columns = 12 }
    model.apply(st, "cmdline_show", { { 0, "日本語日本語", 0 } }, #"日本語日本語", ":", "", 0, 1)
    local l = model.layers(st).cmdline
    ok(vim.fn.strdisplaywidth(l.lines[1]) <= 12, l.lines[1])
  end)
end)

describe("messages model: mode, showcmd, ruler", function()
  it("shows the mode left and showcmd and ruler right, and hides them when empty", function()
    local st = new()
    model.apply(st, "msg_showmode", { { 0, "-- INSERT --", 0 } })
    model.apply(st, "msg_showcmd", { { 0, "2d", 0 } })
    model.apply(st, "msg_ruler", { { 0, "1,1           All", 0 } })
    local layers = model.layers(st)
    eq("-- INSERT --", layers.mode.lines[1])
    eq("1,1           All  2d", layers.right.lines[1])
    model.apply(st, "msg_showmode", {})
    model.apply(st, "msg_showcmd", {})
    model.apply(st, "msg_ruler", {})
    eq({}, names(st))
  end)

  it("a message hides the mode, the command line hides everything", function()
    local st = new()
    model.apply(st, "msg_showmode", { { 0, "-- INSERT --", 0 } })
    show(st, "echo", "hi")
    eq(nil, model.layers(st).mode)
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, ":", "", 0, 1)
    eq({ "cmdline" }, names(st))
  end)

  it("a change of mode replaces the one-line message at once (INSERT, VISUAL, recording)", function()
    for _, text in ipairs { "-- INSERT --", "-- VISUAL --", "recording @a" } do
      local st = new()
      show(st, "echo", "old message")
      model.apply(st, "msg_showmode", { { 0, text, 0 } })
      local layers = model.layers(st)
      eq(text, layers.mode and layers.mode.lines[1])
      eq(nil, layers.msg)
    end
  end)

  it("an unchanged or empty mode event leaves the message alone, showcmd never replaces it", function()
    local st = new()
    model.apply(st, "msg_showmode", { { 0, "-- INSERT --", 0 } })
    show(st, "echo", "new message")
    model.apply(st, "msg_showmode", { { 0, "-- INSERT --", 0 } })
    ok(model.layers(st).msg, "same mode again: the message stays")
    model.apply(st, "msg_showmode", {})
    ok(model.layers(st).msg, "empty mode: the message stays")
    model.apply(st, "msg_showcmd", { { 0, "2d", 0 } })
    ok(model.layers(st).msg and model.layers(st).right, "showcmd sits beside the message")
  end)
end)

describe("messages model: history", function()
  it("msg_history_show becomes a request for the list", function()
    local st = new()
    model.apply(st, "msg_history_show", { { "echomsg", { { 0, "one", 0 } } } }, false)
    eq(1, #st.history_req.entries)
  end)
end)

describe("messages model: cost", function()
  it("1000 events in a tick stay under a frame", function()
    local st = new()
    local t0 = vim.uv.hrtime()
    for i = 1, 1000 do
      model.apply(st, "msg_show", "echo", { { 0, "burst " .. i, 0 } }, false, false, false)
    end
    local ms = (vim.uv.hrtime() - t0) / 1e6
    ok(ms < 16, ("1000 events took %.1f ms"):format(ms))
  end)
end)

describe("messages model: level from highlights", function()
  it("a listing that names ErrorMsg stays plain; a message that is all ErrorMsg is an error", function()
    local st = new()
    model.apply(
      st,
      "msg_show",
      "list_cmd",
      { { 0, "ErrorMsg", 9 }, { 0, " xxx links to x\n", 0 } },
      false,
      false,
      false
    )
    model.prepare(st, function(id)
      return id == 9 and "ErrorMsg" or nil
    end)
    eq("plain", model.layers(st).modal.level)
    eq("ErrorMsg", st.msgs[1].segs[1].hl)
  end)
end)

describe("messages model: prompt text", function()
  it("labels a choice with its whole phrase, not the rest of the word", function()
    eq(
      { { key = "O", desc = "ok" }, { key = "L", desc = "load file" }, { key = "a", desc = "load file and options" } },
      model.choices "[O]K, (L)oad File, Load File (a)nd Options: "
    )
    eq(
      { "O", "E", "R", "D", "Q", "A" },
      vim.tbl_map(function(c)
        return c.key
      end, model.choices "[O]pen Read-Only, (E)dit anyway, (R)ecover, (D)elete it, (Q)uit, (A)bort:")
    )
    eq("open", model.choices("[O]pen Read-Only, (E)dit anyway", true)[1].desc)
  end)

  it("titles a prompt without choices Input, a question with choices Confirm", function()
    local st = new()
    model.apply(st, "cmdline_show", { { 0, "bo", 0 } }, 2, "", "Name? ", 0, 1)
    eq("Input", model.layers(st).prompt.title)
    local st2 = new()
    model.apply(st2, "msg_show", "confirm", { { 0, "Save?", 0 } })
    model.apply(st2, "cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    eq("Confirm", model.layers(st2).prompt.title)
    local st3 = new()
    model.apply(st3, "cmdline_show", { { 0, "", 0 } }, 0, "", "replace with XX? (y)es/(n)o/(a)ll/(q)uit", 0, 1)
    eq("Confirm", model.layers(st3).prompt.title)
  end)

  it("the error that titles a dialog (swap file: E325) joins the question", function()
    local st = new()
    model.apply(st, "msg_show", "emsg", { { 0, "E325: ATTENTION", 0 } })
    model.apply(st, "msg_show", "confirm", { { 0, "Found a swap file", 0 } })
    eq(0, #st.msgs)
    eq("E325: ATTENTION\nFound a swap file", st.prompt_q.raw)
  end)

  it("a replayed startup message is an error modal when it holds one", function()
    local st = new()
    model.apply(st, "msg_show", "replay", { { 0, "E5108: Error executing lua\nsecond line", 0 } })
    model.prepare(st, function() end)
    eq("danger", model.layers(st).modal.level)
  end)
end)

describe("messages model: Neovim's own wait prompt", function()
  it("'Press any key to continue' is not a prompt float; the message that waits is the prompt", function()
    local st = new()
    show(st, "emsg", "E1: boom")
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "Press any key to continue", 0, 1)
    ok(not model.has_prompt(st))
    eq({ "modal" }, names(st))
    ok(model.is_modal(st), "a key dismisses it")
  end)
end)

describe("messages model: prompts stay above the statusline", function()
  local function prompt_rows(env)
    local st = new(env)
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "replace with XX? (y)es/(n)o/(a)ll/(q)uit/(l)ast", 0, 1)
    local p = model.layers(st).prompt
    return p.rect.row, p.rect.row + p.rect.height + 1 -- first and last outer row
  end

  it("ends one row above the statusline (cmdheight 1, laststatus 2 and 3)", function()
    for _, ls in ipairs { 2, 3 } do
      local env = { lines = 30, cmdheight = 1, laststatus = ls }
      local _, last = prompt_rows(env)
      eq(30 - 1 - 1 - 1, last, "row 27 is the last row above the statusline (row 28), laststatus=" .. ls)
    end
  end)

  it("keeps the old edge when there is no statusline", function()
    local _, last = prompt_rows { lines = 30, cmdheight = 1, laststatus = 0 }
    eq(28, last, "laststatus=0: the row just above the message line")
    local _, last1 = prompt_rows { lines = 30, cmdheight = 1, laststatus = 1, statusline = false }
    eq(28, last1, "laststatus=1 with one window")
    local _, last2 = prompt_rows { lines = 30, cmdheight = 1, laststatus = 1, statusline = true }
    eq(27, last2, "laststatus=1 with a split")
  end)

  it("cmdheight 0: the statusline is the last row, the float stops above it", function()
    local _, last = prompt_rows { lines = 30, cmdheight = 0, laststatus = 2 }
    eq(28, last)
    local _, none = prompt_rows { lines = 30, cmdheight = 0, laststatus = 0 }
    eq(29, none)
  end)

  it("a taller cmdheight moves the edge with it", function()
    local _, last = prompt_rows { lines = 30, cmdheight = 2, laststatus = 2 }
    eq(30 - 2 - 1 - 1, last)
  end)
end)

describe("messages model: Neovim's hit-enter prompt", function()
  local function hit(st)
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "Press any key to continue", 0, 1, 10)
  end

  it("after the swap prompt's blank message the wait is drawn and the key answers it", function()
    local st = new()
    model.apply(st, "cmdline_hide", 1, true)
    model.apply(st, "msg_show", "", { { 0, "\n", 0 } }, false, false, false, 3, "")
    hit(st)
    model.prepare(st, function() end)
    local layers = model.layers(st)
    ok(layers.modal, "the waiting message is drawn")
    eq("Press any key to continue", text_of(layers.modal))
    ok(model.is_modal(st))
    ok(model.hit_waiting(st), "Neovim's own prompt waits")
    ok(model.answer_hit(st), "a key (ours or the user's) answers it")
    ok(not model.hit_waiting(st))
    model.dismiss(st)
    eq({}, names(st))
  end)

  it("keeps the text that waits: an error stays itself, one line is promoted to the modal", function()
    local st = new()
    show(st, "emsg", "E37: No write since last change")
    hit(st)
    eq("E37: No write since last change", text_of(model.layers(st).modal))
    local st2 = new()
    show(st2, "echomsg", "two words")
    show(st2, "echomsg", "second line")
    hit(st2)
    model.prepare(st2, function() end)
    eq("two words\nsecond line", text_of(model.layers(st2).modal))
  end)

  it("draws nothing extra when errors are toasts (rules.error_modal off), but still answers the prompt", function()
    local st = model.new(model.default_env(), { error_modal = false })
    model.apply(st, "msg_show", "", { { 0, "\n", 0 } }, false, false, false, 3, "")
    hit(st)
    eq({}, names(st))
    ok(model.hit_waiting(st))
  end)

  it("a hit-enter that was answered is not drawn again", function()
    local st = new()
    show(st, "emsg", "E1: boom")
    hit(st)
    model.answer_hit(st)
    model.dismiss(st)
    model.apply(st, "cmdline_hide", 1, false)
    eq({}, names(st))
    ok(not model.hit_open(st))
  end)
end)

describe("messages model: errors while the pager is open", function()
  it("a failed pager search is a note, not a modal hidden behind the pager", function()
    local st = new()
    st.pager_open = true
    model.apply(st, "msg_show", "search_cmd", { { 0, "/zzz   ", 0 } }, false, false, false, 2, "")
    model.apply(st, "msg_show", "emsg", { { 25, "E486: Pattern not found: zzz", 6 } }, false, true, false, 3, "")
    model.prepare(st, function() end)
    eq("E486: Pattern not found: zzz", st.pager_note)
    eq({}, names(st))
    ok(not model.is_modal(st))
    eq(0, #st.msgs, "the echoed pattern goes with it")
  end)

  it("without a pager an error is still the modal", function()
    local st = new()
    show(st, "emsg", "E486: Pattern not found: zzz")
    ok(model.layers(st).modal)
    eq(nil, st.pager_note)
  end)
end)

-- Neovim's heap: a `:hi` listing is thousands of rows, and every table the model made for them was garbage that
-- Neovim's allocator kept (16 MB for one `:hi`). Bytes allocated with the collector stopped, so the numbers
-- do not depend on when it runs.
local function allocated(fn)
  collectgarbage()
  collectgarbage "stop"
  local before = collectgarbage "count"
  local result = fn()
  local grown = collectgarbage "count" - before
  collectgarbage "restart"
  return grown, result
end

describe("messages model: what a long listing allocates", function()
  --- the walk `wrap` did before it had a fast path: one table per character
  local function reference_wrap(rows, width)
    local out = {}
    for _, row in ipairs(rows) do
      local cells = {}
      for _, s in ipairs(row) do
        local chars = s.text:find "[\128-\255]" and vim.fn.split(s.text, "\\zs") or {}
        if #chars == 0 then
          for i = 1, #s.text do
            chars[i] = s.text:sub(i, i)
          end
        end
        for _, ch in ipairs(chars) do
          cells[#cells + 1] = { ch = ch, hl = s.hl, w = model.dw(ch) }
        end
      end
      local function emit(from, to)
        local line, last = {}, nil
        for i = from, to do
          local c = cells[i]
          if last and last.hl == c.hl then
            last.text = last.text .. c.ch
          else
            last = { text = c.ch, hl = c.hl }
            line[#line + 1] = last
          end
        end
        out[#out + 1] = line
      end
      if #cells == 0 then
        out[#out + 1] = {}
      end
      local start, i, w, brk = 1, 1, 0, nil
      while i <= #cells do
        local c = cells[i]
        if c.ch == " " then
          brk = i
        end
        if w + c.w > width and i > start then
          if brk and brk >= start and brk < i then
            emit(start, brk - 1)
            start, i = brk + 1, brk + 1
          else
            emit(start, i - 1)
            start = i
          end
          w, brk = 0, nil
          for j = start, i - 1 do
            w = w + cells[j].w
          end
        else
          w = w + c.w
          i = i + 1
        end
      end
      if start <= #cells then
        emit(start, #cells)
      end
    end
    return out
  end

  local function listing(n)
    local rows = {}
    for i = 1, n do
      rows[i] = {
        { text = "Group" .. i, hl = "Identifier" },
        { text = " xxx " },
        { text = "guifg=#aabbcc guibg=NONE", hl = "String" },
        { text = " links to Normal" },
      }
    end
    return rows
  end

  it("wraps rows that fit as they were, and rows that do not as they were", function()
    local rows = listing(20)
    rows[#rows + 1] = { { text = "ä ö ü", hl = "A" }, { text = " 日本語 ", hl = "A" }, { text = "x" } }
    rows[#rows + 1] = { { text = ("word "):rep(40) }, { text = "tail", hl = "B" } }
    rows[#rows + 1] = {}
    rows[#rows + 1] = { { text = "" }, { text = "a", hl = "C" }, { text = "", hl = "C" }, { text = "b", hl = "C" } }
    rows[#rows + 1] = { { text = "ctl\1x\128ÿ" } }
    for _, width in ipairs { 1, 8, 30, 60, 160 } do
      eq(reference_wrap(rows, width), model.wrap(rows, width), "width " .. width)
    end
  end)

  it("wraps 2000 short rows in under 3 MB of garbage (the cell walk made 17 MB)", function()
    local rows = listing(2000)
    local grown = allocated(function()
      return model.wrap(rows, 160)
    end)
    ok(grown < 3 * 1024, ("%.0f KB"):format(grown))
  end)

  it("splits 3000 segments into rows in under 3 MB (vim.split made 6 MB)", function()
    local segs = {}
    for i = 1, 3000 do
      segs[#segs + 1] = { text = "Group" .. i, hl = "Identifier" }
      segs[#segs + 1] = { text = " xxx links to Normal\n" }
    end
    local grown, rows = allocated(function()
      return model.rows_of { { segs = segs } }
    end)
    eq(3000, #rows)
    eq({ { text = "Group1", hl = "Identifier" }, { text = " xxx links to Normal" } }, rows[1])
    ok(grown < 3 * 1024, ("%.0f KB"):format(grown))
  end)

  it("splits a segment on newlines like vim.split: a leading, trailing and doubled one", function()
    local rows = model.rows_of { { segs = { { text = "\na\n\nb\n" }, { text = "c" } } } }
    eq({ {}, { { text = "a" } }, {}, { { text = "b" } }, { { text = "c" } } }, rows)
  end)

  it("width_of is the width flatten reports, without building the lines", function()
    local rows = listing(50)
    rows[#rows + 1] = { { text = "日本語", hl = "A" }, { text = "ab" } }
    local _, _, want = model.flatten(rows)
    eq(want, model.width_of(rows))
    eq(0, model.width_of {})
  end)

  it("keeps the chunks of a message without copying each of them", function()
    local st = new()
    local content = {}
    for i = 1, 2000 do
      content[i] = { 0, "line " .. i .. "\n", 0 }
    end
    local grown = allocated(function()
      model.apply(st, "msg_show", "list_cmd", content, false, false, false)
    end)
    eq(2000, #st.msgs[1].chunks)
    ok(grown < 150, ("%.0f KB (a deep copy was 340)"):format(grown))
  end)
end)
