--- The eight toggles and `:OpenTUI settings` (plan step 3): validation with field paths, the saved file
--- (overrides setup, atomic, reset, corrupt), and for each toggle: it alone, switched off, changes what
--- is drawn or done. Defaults and each toggle off alone is the whole matrix.
local config = require "opentui.config"
local settings = require "opentui.settings"
local style = require "opentui.legend_style"
local theme = require "opentui.theme"
local color = require "opentui.color"
local model = require "opentui.messages.model"
local messages = require "opentui.messages"
local fake = require "fake_host"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

local function text_of(chunks)
  local t = {}
  for _, c in ipairs(chunks or {}) do
    t[#t + 1] = c[1]
  end
  return table.concat(t)
end

--- Run `fn` with vim.notify collected.
local function notified(fn)
  local seen, saved = {}, vim.notify
  vim.notify = function(msg, level)
    seen[#seen + 1] = { msg = msg, level = level }
  end
  local ok_, err = pcall(fn)
  vim.notify = saved
  if not ok_ then
    error(err, 0)
  end
  return seen
end

local function read_saved()
  local fh = io.open(settings.path(), "r")
  if not fh then
    return nil
  end
  local text = fh:read "*a"
  fh:close()
  return vim.json.decode(text)
end

local function write_raw(text)
  vim.fn.mkdir(vim.fs.dirname(settings.path()), "p")
  local fh = assert(io.open(settings.path(), "w"))
  fh:write(text)
  fh:close()
end

local function fresh(opts)
  vim.uv.fs_unlink(settings.path())
  config.resolve(opts)
end

describe("rules config", function()
  it("the defaults of setup() and of the settings module are the same eight, all on", function()
    eq(settings.DEFAULTS, config.defaults.rules)
    eq(8, #settings.RULES)
    for _, id in ipairs(settings.RULES) do
      ok(settings.DEFAULTS[id] ~= nil, id)
    end
    for id, v in pairs(settings.DEFAULTS) do
      eq(id == "legend_position" and "bottom" or true, v, id)
    end
  end)

  it("accepts good values", function()
    fresh { rules = { legend_position = "top", icons = false, error_modal = false } }
    local r = settings.get()
    eq("top", r.legend_position)
    eq(false, r.icons)
    eq(false, r.error_modal)
    eq(true, r.contrast_guard, "the rest keeps its default")
    fresh()
  end)

  it("rejects bad values with the field path", function()
    raises(function()
      config.resolve { rules = { legend_position = "left" } }
    end, 'rules.legend_position: expected "bottom", "top" or "none"')
    raises(function()
      config.resolve { rules = { icons = "yes" } }
    end, "rules.icons: expected boolean, got string")
    raises(function()
      config.resolve { rules = { sparkles = true } }
    end, "rules.sparkles: unknown field")
    raises(function()
      config.resolve { rules = 3 }
    end, "rules: expected a table, got number")
    fresh()
  end)
end)

describe("saved settings", function()
  it("a saved value overrides setup(), and only what was changed is saved", function()
    fresh { rules = { icons = false, centered_title = false } }
    eq(false, settings.rule "icons")
    settings.set("icons", true)
    eq(true, settings.rule "icons", "the saved value wins")
    eq(false, settings.rule "centered_title", "setup() still decides what was never changed")
    eq({ icons = true }, read_saved())
    -- a later session (setup again, the file read again) sees it as well
    config.resolve { rules = { icons = false, centered_title = false } }
    eq(true, settings.rule "icons")
    fresh()
  end)

  it("writes atomically: no temporary file is left and the file is valid JSON", function()
    fresh()
    settings.set("legend_position", "top")
    settings.set("meaning_colors", false)
    eq({ legend_position = "top", meaning_colors = false }, read_saved())
    local left = vim.fn.glob(vim.fs.dirname(settings.path()) .. "/*.tmp", false, true)
    eq({}, left)
    eq(settings.path(), vim.fn.stdpath "state" .. "/opentui/settings.json")
    fresh()
  end)

  it("restoring the configured default removes just that override", function()
    fresh { rules = { legend_position = "none" }, legend = { position = "top" } }
    settings.set("legend_position", "bottom")
    settings.set("icons", false)
    settings.set("legend_position", "top")
    eq({ icons = false }, read_saved())
    settings.set("icons", true)
    eq(nil, read_saved(), "no overrides: remove the file")
    config.resolve { rules = { icons = false } }
    eq(false, settings.rule "icons", "no saved default pins a future setup")
    fresh()
  end)

  it("a failed save applies in memory and warns only once", function()
    fresh()
    local blocker = tmpdir() .. "/file"
    vim.fn.writefile({}, blocker)
    local path = settings.path
    settings.path = function()
      return blocker .. "/dir/settings.json"
    end
    local success, failure = pcall(function()
      local seen = notified(function()
        for _, id in ipairs { "icons", "meaning_colors" } do
          local wrote, err = settings.set(id, false)
          eq(false, wrote)
          ok(err:find(settings.path(), 1, true))
          eq(false, settings.rule(id))
        end
      end)
      eq(1, #seen)
      eq(vim.log.levels.WARN, seen[1].level)
    end)
    settings.path = path
    fresh()
    assert(success, failure)
  end)

  it("a bad value raises with the field path and saves nothing", function()
    fresh()
    raises(function()
      settings.set("legend_position", "middle")
    end, "rules.legend_position")
    raises(function()
      settings.set("icons", 1)
    end, "rules.icons: expected boolean")
    raises(function()
      settings.set("colour", true)
    end, "rules.colour: unknown field")
    eq(nil, read_saved())
  end)

  it("reset deletes the file and brings setup() back", function()
    fresh { rules = { icons = false } }
    settings.set("icons", true)
    settings.set("danger_confirm", false)
    ok(read_saved())
    settings.reset()
    eq(nil, read_saved())
    eq(false, settings.rule "icons")
    eq(true, settings.rule "danger_confirm")
    fresh()
  end)

  it("a corrupt file is ignored with a warning", function()
    fresh { rules = { icons = false } }
    for _, bad in ipairs { "{not json", "[1,2]", '"text"', "" } do
      write_raw(bad)
      settings.invalidate()
      local seen = notified(function()
        eq(false, settings.rule "icons", "setup() decides: " .. vim.inspect(bad))
      end)
      eq(1, #seen, vim.inspect(bad))
      eq(vim.log.levels.WARN, seen[1].level)
      ok(seen[1].msg:find("ignoring", 1, true) and seen[1].msg:find(settings.path(), 1, true), seen[1].msg)
    end
    fresh()
  end)

  it("a field with a wrong type or an unknown name is dropped, the rest is kept", function()
    fresh()
    write_raw '{ "icons": "no", "sparkles": true, "danger_confirm": false }'
    settings.invalidate()
    local seen = notified(function()
      eq(false, settings.rule "danger_confirm")
      eq(true, settings.rule "icons")
    end)
    eq(2, #seen)
    fresh()
  end)

  it("a missing file is no warning", function()
    fresh()
    eq(
      {},
      notified(function()
        settings.get()
      end)
    )
  end)

  it("changes tell subscribers, and reset tells them too", function()
    fresh()
    local heard = {}
    local off = settings.subscribe(function(id, v)
      heard[#heard + 1] = { id or "reset", v }
    end)
    settings.set("icons", false)
    settings.reset()
    off()
    settings.set("icons", true)
    eq({ { "icons", false }, { "reset" } }, heard)
    fresh()
  end)
end)

describe("rule: legend_position and icons", function()
  local entries = { { "⏎", "select" }, { "q", "close" } }
  local o = { key_hl = "K", desc_hl = "D" }
  local function border()
    local pos = style.get().position
    return style.border(" T ", entries, 40, vim.tbl_extend("force", o, { position = pos }))
  end

  it("defaults: the legend is in the bottom border", function()
    fresh()
    local title, footer = border()
    eq(" T ", title)
    eq(" ⏎ select  q close ", text_of(footer))
  end)

  it("top and none change the borders, both set from the rule", function()
    fresh { rules = { legend_position = "top" } }
    local title, footer = border()
    eq(nil, footer)
    eq(" T  ⏎ select  q close ", text_of(title))
    fresh { rules = { legend_position = "none" } }
    title, footer = border()
    eq(" T ", title)
    eq(nil, footer)
    fresh()
  end)

  it("setup({ legend }) overrides the rule from setup(); the saved rule overrides both", function()
    fresh { rules = { legend_position = "none", icons = true }, legend = { position = "top", icons = false } }
    eq("top", style.get().position)
    eq(false, style.get().icons)
    settings.set("legend_position", "none")
    eq("none", style.get().position, "the saved choice wins")
    settings.set("icons", true)
    eq(true, style.get().icons)
    fresh()
  end)

  it("icons off writes the keys as names, in the Lua legend entries", function()
    fresh()
    eq({ { "⏎", "select" }, { "q", "close" } }, style.entries(entries))
    fresh { rules = { icons = false } }
    eq({ { "Enter", "select" }, { "q", "close" } }, style.entries(entries))
    fresh()
  end)

  it("the TUI gets the same values in `mount` (settings.legend and settings.rules)", function()
    local rec = fake.rig()
    fresh { rules = { legend_position = "none", icons = false, centered_title = false } }
    require("opentui.ui").list {
      id = "settings.list",
      title = "S",
      sections = { { id = "a", title = "A", rows = { { id = "r", label = "one" } } } },
    }
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    eq({ ok = true }, rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 }))
    local p = rec.sent[1].env.payload
    eq("none", p.settings.legend.position)
    eq(false, p.settings.legend.icons)
    eq(false, p.legend.icons, "the top-level legend stays")
    eq("none", p.settings.rules.legend_position)
    eq(false, p.settings.rules.centered_title)
    eq(true, p.settings.rules.contrast_guard)
    rec.done()
    fresh()
  end)
end)

describe("rule: contrast_guard", function()
  -- muted text on a dark page: NonText 1.6:1, Comment 2:1 (base46 style)
  local function set_groups(dark)
    local bg, fg, dim = 0x1a1b26, 0xc0caf5, 0x3b4261
    if not dark then
      bg, fg, dim = 0xffffff, 0x202020, 0xd0d0d0
    end
    vim.o.background = dark and "dark" or "light"
    for name, hl in pairs {
      PopupNormal = { fg = fg, bg = bg },
      NormalFloat = { fg = fg, bg = bg },
      Normal = { fg = fg, bg = bg },
      NonText = { fg = dim },
      Comment = { fg = dim },
      PopupFooter = { link = "Comment" },
      Special = { fg = dim },
      PopupKey = { link = "Special" },
    } do
      vim.api.nvim_set_hl(0, name, hl)
    end
    return bg
  end

  it("on (the default): muted text reaches 4.5:1 in a dark, a light and a muted theme", function()
    fresh()
    for _, dark in ipairs { true, false } do
      local bg = set_groups(dark)
      local r = theme.resolve()
      ok(#r.adjusted > 0, "the guard adjusted something")
      for _, token in ipairs { "dim", "desc", "key", "fg" } do
        local c = color.contrast(r.tokens[token], color.from_int(bg))
        ok(c >= 4.5, ("%s %s %.2f"):format(dark and "dark" or "light", token, c))
      end
    end
    -- ashes-like: a dark grey theme whose text is itself muted
    vim.o.background = "dark"
    for name, hl in pairs {
      PopupNormal = { fg = 0x9a9a9a, bg = 0x1c1c1c },
      NormalFloat = { fg = 0x9a9a9a, bg = 0x1c1c1c },
      Normal = { fg = 0x9a9a9a, bg = 0x1c1c1c },
      NonText = { fg = 0x333333 },
      Comment = { fg = 0x4a4a4a },
    } do
      vim.api.nvim_set_hl(0, name, hl)
    end
    local r = theme.resolve()
    for _, token in ipairs { "dim", "desc", "fg" } do
      ok(color.contrast(r.tokens[token], "#1c1c1c") >= 4.5, token)
    end
  end)

  it("off alone: the theme's own colours, nothing adjusted, min_contrast 0 on the wire", function()
    fresh { rules = { contrast_guard = false } }
    local bg = set_groups(true)
    eq(0, settings.min_contrast())
    local r = theme.resolve()
    eq({}, r.adjusted)
    eq("#3b4261", r.tokens.dim, "NonText as the theme set it")
    ok(color.contrast(r.tokens.dim, color.from_int(bg)) < 4.5, "documented: off means the theme's own contrast")
    eq(0, theme.message().min_contrast)
    fresh()
    eq(4.5, settings.min_contrast())
    eq(4.5, theme.message().min_contrast)
  end)

  it("switching it from the settings applies at once", function()
    fresh()
    set_groups(true)
    ok(#theme.resolve().adjusted > 0)
    settings.set("contrast_guard", false)
    eq({}, theme.resolve().adjusted)
    settings.reset()
    ok(#theme.resolve().adjusted > 0)
  end)
end)

describe("rule: meaning_colors", function()
  local function groups(g)
    return function(group, attr)
      return g[group] and g[group][attr]
    end
  end
  local G = {
    PopupNormal = { fg = 0xc0caf5, bg = 0x1a1b26 },
    NormalFloat = { fg = 0xc0caf5, bg = 0x1a1b26 },
    Normal = { fg = 0xc0caf5, bg = 0x1a1b26 },
    PopupLabel = { fg = 0xc0caf5 },
    PopupError = { link = "DiagnosticError" },
    DiagnosticError = { fg = 0xf7768e },
    DiagnosticWarn = { fg = 0xe0af68 },
    DiagnosticOk = { fg = 0x9ece6a },
    DiagnosticInfo = { fg = 0x7aa2f7 },
  }

  it("on: danger, warn, ok and info are their own colours", function()
    local r = theme.compute(groups(G), { background = "dark", min_contrast = 4.5 })
    eq("#f7768e", r.tokens.danger)
    eq("#e0af68", r.tokens.warn)
    ok(r.tokens.danger ~= r.tokens.label)
  end)

  it("off alone: they are drawn in the text colour, so a level or an hl colours nothing", function()
    local r = theme.compute(groups(G), { background = "dark", min_contrast = 4.5, meaning_colors = false })
    for _, name in ipairs { "danger", "warn", "ok", "info" } do
      eq(r.tokens.label, r.tokens[name], name)
    end
    eq("#1a1b26", r.tokens.bg, "the rest of the tokens are untouched")
  end)

  it("the rule reaches theme.resolve and the legend title groups", function()
    fresh { rules = { meaning_colors = false } }
    vim.o.background = "dark"
    for name, hl in pairs(G) do
      vim.api.nvim_set_hl(0, name, hl)
    end
    local r = theme.resolve()
    eq(r.tokens.label, r.tokens.danger)
    local title = vim.api.nvim_get_hl(0, { name = "OpenTUITitleDanger", link = false })
    eq(tonumber(r.tokens.label:sub(2), 16), title.fg, "a danger title is drawn in the text colour, not red")
    fresh()
    r = theme.resolve()
    ok(r.tokens.danger ~= r.tokens.label)
    local red = vim.api.nvim_get_hl(0, { name = "OpenTUITitleDanger", link = false })
    ok(red.fg ~= title.fg, "and red again when the rule is on")
  end)
end)

describe("rule: danger_confirm", function()
  local pane = require "opentui.pane"
  local ui = require "opentui.ui"

  it("on: a danger key asks first and runs only on y", function()
    fresh()
    local asked, ran = {}, 0
    local saved = ui.confirm
    ui.confirm = function(spec)
      asked[#asked + 1] = spec
    end
    pane.confirm_then(nil, { key = "D", desc = "discard" }, nil, function()
      ran = ran + 1
    end)
    ui.confirm = saved
    eq(1, #asked)
    eq(0, ran)
    eq("Discard", asked[1].title)
  end)

  it("off alone: it acts at once and asks nothing", function()
    fresh { rules = { danger_confirm = false } }
    local asked, ran = 0, 0
    local saved = ui.confirm
    ui.confirm = function()
      asked = asked + 1
    end
    pane.confirm_then(nil, { key = "D", desc = "discard" }, nil, function()
      ran = ran + 1
    end)
    ui.confirm = saved
    eq(0, asked)
    eq(1, ran)
    fresh()
  end)

  it("off: a focusable notice's danger key runs without the yes/no", function()
    fresh { rules = { danger_confirm = false } }
    local acted, asked = {}, 0
    local saved = ui.confirm.yn
    ui.confirm.yn = function()
      asked = asked + 1
    end
    local h = ui.notice({ "x" }, {
      focusable = true,
      timeout_ms = false,
      keys = { { key = "D", desc = "discard", action = "discard", danger = true } },
      on_action = function(action)
        acted[#acted + 1] = action
      end,
    })
    vim.api.nvim_set_current_win(h.win)
    vim.api.nvim_feedkeys("D", "x", false)
    ui.confirm.yn = saved
    h.close()
    eq(0, asked)
    eq({ "discard" }, acted)
    fresh()
  end)
end)

describe("rule: centered_title", function()
  local ui = require "opentui.ui"

  local function title_pos(opts)
    local h = ui.notice({ "hello" }, vim.tbl_extend("force", { title = "Heads up", timeout_ms = false }, opts or {}))
    local pos = vim.api.nvim_win_get_config(h.win).title_pos
    h.close()
    return pos
  end

  it("on: the title of a Lua float is centred", function()
    fresh()
    eq("center", settings.title_pos())
    eq("center", title_pos())
  end)

  it("off alone: the title sits at the left", function()
    fresh { rules = { centered_title = false } }
    eq("left", settings.title_pos())
    eq("left", title_pos())
    eq("left", title_pos { focusable = true, keys = { { key = "x", desc = "x", action = "x" } } })
    fresh()
  end)
end)

describe("rule: error_modal", function()
  local function show(st, kind, text)
    model.apply(st, "msg_show", kind, { { 0, text, 0 } }, false, true, false, nil)
    model.prepare(st, function()
      return nil
    end)
  end

  it("on: an error is a modal that waits for a key", function()
    local st = model.new(nil, { error_modal = true })
    show(st, "emsg", "E492: Not an editor command: foo")
    ok(model.layers(st).modal)
    ok(model.is_modal(st))
    eq({}, st.danger_toasts)
  end)

  it("off alone: it is a toast that goes by, nothing waits and no key is swallowed", function()
    local st = model.new(nil, { error_modal = false })
    show(st, "emsg", "E492: Not an editor command: foo")
    eq(nil, model.layers(st).modal)
    ok(not model.is_modal(st))
    eq({ "E492: Not an editor command: foo" }, st.danger_toasts)
    -- a multi-line error is the same
    local st2 = model.new(nil, { error_modal = false })
    show(st2, "lua_error", "E5108: Lua\nstack traceback:\n  [C]: in ?")
    eq(nil, model.layers(st2).modal)
    eq(1, #st2.danger_toasts)
    -- other messages are untouched
    show(st2, "echo", "hello")
    ok(model.layers(st2).msg)
    -- and a dialog still draws
    model.apply(st2, "msg_show", "confirm", { { 0, "Save?", 0 } })
    model.apply(st2, "cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o: ", 0, 1)
    ok(model.layers(st2).prompt.border)
  end)
end)

describe("rule: dialog_takeover", function()
  local function prompt(rules)
    local st = model.new(nil, rules)
    model.apply(st, "msg_show", "confirm", { { 0, 'Save changes to "a.txt"?', 0 } })
    model.apply(st, "cmdline_show", { { 0, "", 0 } }, 0, "", "[Y]es, (N)o, (C)ancel: ", 0, 1)
    model.prepare(st, function()
      return nil
    end)
    return st, model.layers(st).prompt
  end

  it("on: a built-in prompt is a bordered dialog with its choices as a legend", function()
    local _, p = prompt { dialog_takeover = true }
    ok(p.border)
    eq("Confirm", p.title)
    ok(#p.legend >= 3)
  end)

  it("off alone: the same question and prompt are plain lines at the bottom, still display only", function()
    local st, p = prompt { dialog_takeover = false }
    eq(false, p.border)
    eq(nil, p.title)
    eq(nil, p.legend)
    eq(80, p.rect.width)
    eq(0, p.rect.col)
    eq('Save changes to "a.txt"?', p.lines[1])
    ok(p.lines[#p.lines]:find("[Y]es", 1, true), p.lines[#p.lines])
    eq(false, p.focusable)
    ok(model.has_prompt(st), "its keys are still Neovim's")
  end)
end)

describe("takeover and the two toggles", function()
  local attach_calls
  local function rig()
    messages.detach "spec reset"
    attach_calls = 0
    messages._has_ui = function()
      return true
    end
    messages._ui_attach = function()
      attach_calls = attach_calls + 1
    end
    messages._ui_detach = function() end
    messages._redraw = function() end
  end
  local function finish()
    messages.detach "spec done"
    fresh()
  end

  it("both off: vim.ui_attach is never called, by setup(), attach() or :OpenTUI messages on", function()
    rig()
    local both = { error_modal = false, dialog_takeover = false }
    fresh { messages = { enabled = true }, rules = both }
    messages.setup()
    require("opentui").setup { messages = { enabled = true }, rules = both }
    local okk, why = messages.attach()
    eq(false, okk)
    ok(why:find("both off", 1, true), why)
    eq(false, (messages.enable()))
    eq(0, attach_calls)
    finish()
  end)

  it("one on is enough, and the master switch messages.enabled still decides", function()
    rig()
    fresh { messages = { enabled = true }, rules = { error_modal = false } }
    ok(messages.attach())
    eq(1, attach_calls)
    eq(false, messages.state.rules.error_modal)
    eq(true, messages.state.rules.dialog_takeover)
    messages.detach "x"
    fresh { rules = { error_modal = true, dialog_takeover = true } }
    messages.setup()
    eq(1, attach_calls, "messages.enabled is false by default: nothing attaches")
    finish()
  end)

  it("switching in the settings attaches and detaches, and re-reads the toggles", function()
    rig()
    fresh { messages = { enabled = true } }
    ok(messages.attach())
    eq(1, attach_calls)
    settings.set("error_modal", false)
    ok(messages.attached)
    eq(false, messages.state.rules.error_modal)
    settings.set("dialog_takeover", false)
    ok(not messages.attached, "both off detaches")
    settings.set("dialog_takeover", true)
    ok(messages.attached, "one back on attaches again")
    eq(2, attach_calls)
    settings.reset()
    eq(true, messages.state.rules.error_modal)
    finish()
  end)

  it("with messages.enabled off the rules attach nothing", function()
    rig()
    fresh()
    settings.set("error_modal", false)
    settings.set("error_modal", true)
    eq(0, attach_calls)
    ok(not messages.attached)
    finish()
  end)
end)

describe("independence: only ui.list", function()
  it("a fresh Neovim that only opens a toast loads no messages code and calls no vim.ui_attach", function()
    local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
    local script = ([[
      vim.opt.runtimepath:prepend('%s')
      package.path = '%s/tests/?.lua;' .. package.path
      require("deps").setup('%s')
      local attached = 0
      local real = vim.ui_attach
      vim.ui_attach = function(...) attached = attached + 1 return real(...) end
      require("opentui").setup {}
      require("opentui.ui").toast({ "x" }, { timeout_ms = 10 })
      local loaded = {}
      for _, name in ipairs { "opentui.messages", "opentui.messages.model", "opentui.settings_ui", "opentui.demo" } do
        if package.loaded[name] then loaded[#loaded + 1] = name end
      end
      io.stdout:write(vim.json.encode({ attached = attached, loaded = loaded }))
    ]]):format(root, root, root)
    local file = vim.fn.tempname() .. ".lua"
    vim.fn.writefile(vim.split(script, "\n"), file)
    local out = vim.system({ "nvim", "--headless", "-u", "NONE", "-l", file }, { text = true }):wait()
    local res = vim.json.decode(out.stdout ~= "" and out.stdout or "{}")
    eq(0, res.attached, out.stderr)
    eq({}, res.loaded, out.stderr)
  end)
end)

describe("the settings window", function()
  local ui_form = require "opentui.settings_ui"

  it("lists the eight, a choice for the legend and a toggle for the rest", function()
    fresh { rules = { icons = false } }
    local spec = ui_form.spec()
    eq(8, #spec.fields)
    for i, id in ipairs(settings.RULES) do
      eq(id, spec.fields[i].id)
      eq(id == "legend_position" and "choice" or "toggle", spec.fields[i].type)
    end
    eq({ "bottom", "top", "none" }, spec.fields[1].choices)
    eq(false, spec.fields[2].value, "shows the value in effect")
    fresh()
  end)

  it("its spec is valid for ui.form", function()
    fresh()
    local dialog = require "opentui.dialog"
    local norm = dialog.normalize("form", ui_form.spec { renderer = "popup" })
    eq(8, #norm.fields)
  end)

  it("a change saves at once and applies", function()
    fresh()
    local saved = {}
    local spec = ui_form.spec {
      on_saved = function(id, v, ok_)
        saved[#saved + 1] = { id, v, ok_ }
      end,
    }
    spec.on_change("legend_position", "top")
    spec.on_change("icons", false)
    eq({ { "legend_position", "top", true }, { "icons", false, true } }, saved)
    eq({ legend_position = "top", icons = false }, read_saved())
    eq("top", style.get().position)
    eq(false, style.get().icons)
    fresh()
  end)

  it(":OpenTUI settings opens the form and `reset` deletes the file", function()
    fresh()
    local commands = require "opentui.commands"
    local opened
    local ui = require "opentui.ui"
    local saved = ui.form
    ui.form = function(spec)
      opened = spec
      return { close = function() end }
    end
    commands.dispatch({ "settings" }, false)
    ui.form = saved
    eq("opentui.settings", opened.id)
    settings.set("icons", false)
    ok(read_saved())
    notified(function()
      commands.dispatch({ "settings", "reset" }, false)
    end)
    eq(nil, read_saved())
    eq(true, settings.rule "icons")
    local seen = notified(function()
      commands.dispatch({ "settings", "bogus" }, false)
    end)
    ok(seen[1].msg:find("usage", 1, true))
    eq({ "reset" }, commands.complete("", "OpenTUI settings ", 0))
  end)
end)
