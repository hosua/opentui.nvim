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
      "wildlist",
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
    eq(env.lines - 1, m.rect.row + m.rect.height + 2, "anchored to the bottom")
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
      local edge = model.bottom(st.env)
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

  it("a line longer than the screen scrolls so the cursor stays visible", function()
    local st = new { columns = 20 }
    model.apply(st, "cmdline_show", { { 0, string.rep("x", 50), 0 } }, 50, ":", "", 0, 1)
    local l = model.layers(st).cmdline
    ok(vim.fn.strdisplaywidth(l.lines[1]) <= 20)
    eq(#l.lines[1] - 1, l.cursor.col)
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
