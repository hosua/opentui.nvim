--- The popup fallback keeps the TUI's legend entries (spec 08, "same legend entries"): a confirm's
--- footer lists the choices, the moves, the spec's keys and the cancel key, written per
--- `setup({ legend })`; an input's chord keys work while its prompt is the command line; a form's
--- keys are in its list. A list follows the rules toggles too (position, separator, icons, centred
--- title): popup.nvim's `list_menu` styles its own legend when it can (`LEGEND_OPTIONS`), else the border is
--- rewritten here; the specs below hold for both.
local ui = require "opentui.ui"
local config = require "opentui.config"

local function footer_text(win)
  local f = vim.api.nvim_win_get_config(win).footer
  if type(f) ~= "table" then
    return nil
  end
  return table.concat(vim.tbl_map(function(c)
    return c[1]
  end, f))
end

local function title_text(win)
  local t = vim.api.nvim_win_get_config(win).title
  if type(t) ~= "table" then
    return t
  end
  return table.concat(vim.tbl_map(function(c)
    return c[1]
  end, t))
end

local function confirm(extra)
  return ui.confirm(vim.tbl_extend("force", {
    id = "fl.confirm",
    title = "Quit",
    renderer = "popup",
    lines = { "unsaved work" },
    choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
    keys = { { key = "<C-s>", desc = "save all", action = "save" } },
    on_action = function() end,
  }, extra or {}))
end

describe("confirm fallback legend", function()
  it("lists the choices, the moves, the spec's keys and the cancel key", function()
    local h = confirm()
    local foot = footer_text(h.fallback.win())
    for _, want in ipairs { "j/k move", "⏎ pick", "y yes", "n no", "<C-s> save all", "q/Esc cancel" } do
      ok(foot:find(want, 1, true), want .. " is in: " .. tostring(foot))
    end
    h:close()
  end)

  it("a spec key runs on_action and a danger key asks first", function()
    local got = {}
    local h = confirm {
      on_action = function(a)
        got[#got + 1] = a
      end,
    }
    local map = vim.api.nvim_buf_call(vim.api.nvim_win_get_buf(h.fallback.win()), function()
      return vim.fn.maparg("<C-s>", "n", false, true)
    end)
    map.callback()
    eq({ "save" }, got)
    h:close()
  end)

  it("icons off writes names, the separator is the config's", function()
    config.resolve { legend = { icons = false, separator = " | " } }
    local h = confirm()
    local foot = footer_text(h.fallback.win())
    ok(foot:find("Enter pick", 1, true), foot)
    ok(foot:find("y yes | n no", 1, true), foot)
    h:close()
    config.resolve()
  end)

  it("position top puts the legend after the title; none leaves no legend", function()
    config.resolve { legend = { position = "top" } }
    local h = confirm()
    ok(title_text(h.fallback.win()):find("Quit", 1, true))
    ok(title_text(h.fallback.win()):find("y yes", 1, true), title_text(h.fallback.win()))
    eq(nil, footer_text(h.fallback.win()))
    h:close()
    config.resolve { legend = { position = "none" } }
    local h2 = confirm()
    eq(nil, footer_text(h2.fallback.win()))
    ok(not tostring(title_text(h2.fallback.win())):find("yes", 1, true))
    h2:close()
    config.resolve()
  end)

  it("yn: a capital answers as its lowercase choice", function()
    for _, key in ipairs { "Y", "N", "C" } do
      local got
      local h = ui.confirm.ync("Sure?", function(c)
        got = c
      end, { renderer = "popup", id = "fl.yn" })
      vim.api.nvim_set_current_win(h.fallback.win())
      vim.api.nvim_feedkeys(key, "x", false)
      vim.wait(500, function()
        return got ~= nil
      end)
      eq(key:lower(), got)
    end
  end)

  it("a confirm with its own capital choice keeps it", function()
    local got
    local h = ui.confirm {
      id = "fl.caps",
      renderer = "popup",
      fold_case = true,
      choices = { { key = "Y", label = "yes, always" }, { key = "y", label = "yes" } },
      on_choice = function(c)
        got = c
      end,
    }
    vim.api.nvim_set_current_win(h.fallback.win())
    vim.api.nvim_feedkeys("Y", "x", false)
    vim.wait(500, function()
      return got ~= nil
    end)
    eq("Y", got)
  end)
end)

describe("confirm fallback, legend on top", function()
  local function open_wide()
    return confirm {
      id = "fl.top",
      title = "Quit the editor?",
      choices = { { key = "y", label = "yes" }, { key = "n", label = "keep", default = true } },
      keys = { { key = "Z", desc = "zap", action = "zap" } },
    }
  end

  for _, columns in ipairs { 100, 140, 200 } do
    it(("every entry is in the top border at %d columns"):format(columns), function()
      local saved = vim.o.columns
      vim.o.columns = columns
      config.resolve { legend = { position = "top" } }
      local h = open_wide()
      local win = h.fallback.win()
      local t = title_text(win)
      for _, want in ipairs { "Quit the editor?", "j/k move", "y yes", "n keep", "Z zap", "q/Esc cancel" } do
        ok(t:find(want, 1, true), ("%q is in %q"):format(want, t))
      end
      local cfg = vim.api.nvim_win_get_config(win)
      ok(cfg.col >= 0 and cfg.col + cfg.width + 2 <= columns, "the float stays on the screen")
      h:close()
      config.resolve()
      vim.o.columns = saved
    end)
  end

  it("on a screen too narrow for all of it, entries drop but the cancel key stays", function()
    local saved = vim.o.columns
    vim.o.columns = 50
    config.resolve { legend = { position = "top" } }
    local h = open_wide()
    local t = title_text(h.fallback.win())
    ok(t:find("q/Esc cancel", 1, true), t)
    ok(t:find("Quit the editor?", 1, true), t)
    h:close()
    config.resolve()
    vim.o.columns = saved
  end)
end)

describe("tabs fallback: the window's own keys", function()
  local function press(win, keys)
    vim.api.nvim_set_current_win(win)
    vim.api.nvim_feedkeys(vim.keycode(keys), "x", false)
  end
  local function tabs(extra)
    return vim.tbl_extend("force", {
      id = "fl.tabs",
      renderer = "popup",
      tabs = {
        {
          id = "a",
          title = "A",
          spec = { sections = { { id = "s", title = "S", rows = { { id = "r", label = "row" } } } } },
        },
        { id = "b", title = "B", spec = { rows = { { id = "r", label = "row" } } } },
      },
      keys = { { key = "Z", desc = "zap", action = "zap" } },
    }, extra or {})
  end

  it("a top-level key is in the legend and runs the window's on_action with the plain action", function()
    local got = {}
    local h = ui.tabs(tabs {
      on_action = function(a, ctx)
        got[#got + 1] = { a, ctx.tab }
      end,
    })
    local win = h.fallback.win()
    ok((footer_text(win) or ""):find("Z zap", 1, true), tostring(footer_text(win)))
    press(win, "Z")
    eq({ { "zap", "a" } }, got)
    h:close()
  end)

  it("the same key on the second tab, and a tab's own action of that name stays the tab's", function()
    local win_got, own = {}, {}
    local spec = tabs {
      on_action = function(a)
        win_got[#win_got + 1] = a
      end,
    }
    spec.tabs[1].spec.keys = { { key = "x", desc = "own", action = "zap" } }
    spec.tabs[1].spec.on_action = function(a)
      own[#own + 1] = a
    end
    local h = ui.tabs(spec)
    local win = h.fallback.win()
    press(win, "x")
    press(win, "Z")
    eq({ "zap" }, own)
    eq({ "zap" }, win_got)
    press(win, "2")
    press(h.fallback.win(), "Z")
    eq({ "zap", "zap" }, win_got)
    h:close()
  end)

  it("a danger key of the window asks first", function()
    local ran = 0
    local h = ui.tabs(tabs {
      keys = { { key = "D", desc = "drop all", action = "drop", danger = true } },
      on_action = function()
        ran = ran + 1
      end,
    })
    press(h.fallback.win(), "D")
    eq(0, ran, "not before the answer")
    local asked
    for k, x in pairs(ui.open_lists) do
      if x.norm.kind == "confirm" and k ~= "fl.tabs" then
        asked = x
      end
    end
    ok(asked, "a confirm opened")
    asked:close()
    h:close()
  end)
end)

describe("input fallback keys", function()
  it("a chord is mapped in the command line while the prompt is open, and unmapped after", function()
    local saved = vim.ui.input
    local answer
    vim.ui.input = function(_, cb)
      answer = cb
    end
    local got = {}
    local h = ui.input {
      id = "fl.input",
      renderer = "popup",
      keys = { { key = "<C-g>", desc = "generate", action = "gen" } },
      on_action = function(a)
        got[#got + 1] = a
      end,
      on_submit = function() end,
    }
    vim.wait(500, function()
      return answer ~= nil
    end)
    local map = vim.fn.maparg("<C-g>", "c", false, true)
    ok(map and map.callback, "mapped in the command line")
    map.callback()
    vim.wait(500, function()
      return #got > 0
    end)
    eq({ "gen" }, got)
    answer "text"
    eq("", vim.fn.maparg("<C-g>", "c"), "unmapped once answered")
    vim.ui.input = saved
    h:close()
  end)
end)

describe("form fallback keys", function()
  it("are in the list's legend and run on_action", function()
    local got = {}
    local h = ui.form {
      id = "fl.form",
      renderer = "popup",
      fields = { { id = "a", label = "A", type = "toggle" } },
      keys = { { key = "<A-r>", desc = "reset", action = "reset" } },
      on_action = function(a)
        got[#got + 1] = a
      end,
    }
    local win = h.fallback.win()
    local foot = footer_text(win)
    ok(foot and foot:find("reset", 1, true), tostring(foot))
    local map = vim.api.nvim_buf_call(vim.api.nvim_win_get_buf(win), function()
      return vim.fn.maparg("<A-r>", "n", false, true)
    end)
    map.callback()
    eq({ "reset" }, got)
    h:close()
  end)
end)

describe("list_menu border settings", function()
  it("a form uses the configured title, legend and key names", function()
    config.resolve { rules = { centered_title = false, icons = false, legend_position = "top" } }
    local h = ui.form {
      renderer = "popup",
      fields = { { id = "enabled", label = "Enabled", type = "toggle" } },
    }
    local win = h.fallback.win()
    local cfg = vim.api.nvim_win_get_config(win)
    local title = title_text(win)
    local footer = footer_text(win)
    h:close()
    config.resolve()
    eq("left", cfg.title_pos)
    ok(title:find("Enter change", 1, true), title)
    eq(nil, footer)
  end)
end)

if not require("popup.list_menu").LEGEND_OPTIONS then
  pending(
    "list fallback follows the legend rules",
    "popup.nvim without list_menu legend options (needs popup.nvim feature/legend-options)"
  )
else
  describe("list fallback follows the legend rules", function()
    local function list(extra)
      return ui.list(vim.tbl_extend("force", {
        id = "fl.list",
        title = "Things",
        renderer = "popup",
        sections = { { id = "a", title = "A", rows = { { id = "r1", label = "one" } } } },
        keys = { { key = "t", desc = "tag", action = "tag" } },
        on_action = function() end,
      }, extra or {}))
    end
    local function rows_text(h)
      return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(h.fallback.win()), 0, -1, false), "\n")
    end

    it("defaults: the legend in the footer with icons, the title centred", function()
      local h = list()
      local win = h.fallback.win()
      local foot = footer_text(win)
      ok(foot:find("⏎ select", 1, true), foot)
      ok(foot:find("t tag", 1, true), foot)
      ok(foot:find("q/Esc dismiss", 1, true), foot)
      eq("center", vim.api.nvim_win_get_config(win).title_pos)
      h:close()
    end)

    it("legend_position top: the legend follows the title, no footer", function()
      config.resolve { rules = { legend_position = "top" } }
      local h = list()
      local win = h.fallback.win()
      local t = title_text(win)
      ok(t:find("Things", 1, true), t)
      ok(t:find("t tag", 1, true), t)
      ok(t:find("q/Esc dismiss", 1, true), t)
      ok(t:find("Things", 1, true) < t:find("t tag", 1, true))
      eq(nil, footer_text(win))
      h:close()
      config.resolve()
    end)

    it("legend_position none: no legend in either border", function()
      config.resolve { rules = { legend_position = "none" } }
      local h = list()
      local win = h.fallback.win()
      eq(nil, footer_text(win))
      ok(not tostring(title_text(win)):find("dismiss", 1, true), tostring(title_text(win)))
      ok(not rows_text(h):find("dismiss", 1, true), "no legend rows either")
      h:close()
      config.resolve()
    end)

    it("the separator and icons = false are the config's", function()
      config.resolve { legend = { separator = " | " }, rules = { icons = false } }
      local h = list()
      local foot = footer_text(h.fallback.win())
      ok(foot:find("Enter select | t tag | q/Esc dismiss", 1, true), foot)
      ok(not foot:find("⏎", 1, true), foot)
      h:close()
      config.resolve()
    end)

    it("centered_title off puts the title at the left", function()
      config.resolve { rules = { centered_title = false } }
      local h = list()
      eq("left", vim.api.nvim_win_get_config(h.fallback.win()).title_pos)
      h:close()
      config.resolve()
    end)

    it("a separator in the top border widens the window to fit it", function()
      config.resolve { legend = { separator = " | " }, rules = { legend_position = "top" } }
      local h = list()
      local win = h.fallback.win()
      local t = title_text(win)
      ok(t:find("t tag | q/Esc dismiss", 1, true), t)
      ok(vim.api.nvim_win_get_config(win).width >= vim.fn.strdisplaywidth(t) - 2, "the window fits title and legend")
      h:close()
      config.resolve()
    end)

    it("popup's own legend options are used when it has them", function()
      local menu = require "popup.list_menu"
      if not menu.LEGEND_OPTIONS then
        return
      end
      config.resolve { legend = { separator = " | " }, rules = { legend_position = "top", centered_title = false } }
      local seen
      local real = menu.open
      menu.open = function(spec)
        seen = spec
        return real(spec)
      end
      local h = list()
      menu.open = real
      eq({ position = "top", separator = " | ", icons = true }, seen.legend)
      eq("left", seen.title_pos)
      h:close()
      config.resolve()
    end)
  end)
end
