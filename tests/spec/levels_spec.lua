--- Levels: plain, info, warn, danger (the presets), ok and the alias error. Each one on ui.notice,
--- ui.toast and ui.confirm, with the glyph from `icons` in the config and the colour from a token.
local levels = require "opentui.levels"
local config = require "opentui.config"
local ui = require "opentui.ui"
local fake = require "fake_host"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

local function text_of(win)
  return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
end

describe("levels", function()
  it("error is danger, the rest are themselves", function()
    eq("danger", levels.resolve "error")
    for _, l in ipairs { "plain", "info", "warn", "danger", "ok" } do
      eq(l, levels.resolve(l))
    end
    eq(nil, levels.resolve(nil))
  end)

  it("check accepts the six and rejects the rest with the path", function()
    for _, l in ipairs(levels.NAMES) do
      eq(levels.resolve(l), levels.check(l, "level"))
    end
    eq(nil, levels.check(nil, "level"))
    raises(function()
      levels.check("loud", "spec.level")
    end, 'spec.level: expected "plain", "info", "warn", "danger", "ok" or "error"')
    raises(function()
      levels.check(3, "level")
    end, "level:")
  end)

  it("colours are tokens, groups are ours", function()
    eq("danger", levels.token "error")
    eq("warn", levels.token "warn")
    eq(nil, levels.token "plain")
    eq("OpenTUITitleWarn", levels.title_group "warn")
    eq("OpenTUITitleDanger", levels.title_group "error")
    eq("OpenTUITitle", levels.title_group(nil))
    eq("PopupError", levels.border_group "error")
    eq("PopupWarn", levels.border_group "warn")
  end)

  it("icons come from the config: warn and danger have one, plain never", function()
    eq("⚠", levels.icon "warn")
    eq("✖", levels.icon "danger")
    eq("✖", levels.icon "error")
    eq("", levels.icon "plain")
    eq("", levels.icon "info")
    eq("", levels.icon(nil))
    config.resolve { icons = { warn = "!", info = "i" } }
    eq("!", levels.icon "warn")
    eq("i", levels.icon "info")
    eq("! Heads up", levels.titled("Heads up", "warn"))
    eq("Heads up", levels.titled("Heads up", "plain"))
    eq("!", levels.titled(nil, "warn"))
    config.resolve { icons = { warn = "" } }
    eq("Heads up", levels.titled("Heads up", "warn"), "no glyph when the user clears it")
    config.resolve()
  end)
end)

describe("levels on ui.notice and ui.toast", function()
  local cases = {
    { "plain", "PopupBorder", "" },
    { "info", "PopupInfo", "" },
    { "warn", "PopupWarn", "⚠" },
    { "danger", "PopupError", "✖" },
    { "error", "PopupError", "✖" },
    { "ok", "PopupOk", "" },
  }
  for _, c in ipairs(cases) do
    local level, group, icon = c[1], c[2], c[3]
    it(("notice %s: border %s, glyph %q"):format(level, group, icon), function()
      local n = ui.notice({ "read me" }, { level = level })
      ok(vim.wo[n.win].winhighlight:find("FloatBorder:" .. group, 1, true), vim.wo[n.win].winhighlight)
      local text = table.concat(vim.api.nvim_buf_get_lines(n.buf, 0, -1, false), "\n")
      ok(text:find("read me", 1, true), text)
      if icon ~= "" then
        ok(text:find(icon, 1, true), text)
      end
      n.close()
    end)

    it(("toast %s: border %s, glyph %q"):format(level, group, icon), function()
      local t = ui.toast({ "saved" }, { level = level, timeout_ms = 1000 })
      ok(vim.wo[t.win].winhighlight:find("FloatBorder:" .. group, 1, true), vim.wo[t.win].winhighlight)
      if icon ~= "" then
        ok(text_of(t.win):find(icon, 1, true), text_of(t.win))
      end
      t.close()
    end)
  end

  it("the glyph is the config's, so a user without a wide font can change it", function()
    config.resolve { icons = { warn = "!" } }
    local t = ui.toast({ "careful" }, { level = "warn", timeout_ms = 1000, focusable = true })
    ok(text_of(t.win):find("! careful", 1, true), text_of(t.win))
    ok(not text_of(t.win):find("⚠", 1, true))
    t.close()
    config.resolve()
  end)

  it("a wait notice carries the level in its title", function()
    local n = ui.notice({ "the push failed" }, { level = "danger", title = "Push", wait = true })
    eq("✖ Push", vim.trim(vim.api.nvim_win_get_config(n.win).title[1][1]))
    n.close()
    local w = ui.notice({ "stale" }, { level = "warn", title = "Cache", wait = true })
    eq("⚠ Cache", vim.trim(vim.api.nvim_win_get_config(w.win).title[1][1]))
    ok(vim.wo[w.win].winhighlight:find("FloatTitle:OpenTUITitleWarn", 1, true), vim.wo[w.win].winhighlight)
    w:close()
  end)

  it("a bad level raises with the path", function()
    raises(function()
      ui.toast({ "a" }, { level = "loud" })
    end, "opts.level: expected")
    raises(function()
      ui.notice({ "a" }, { level = 1 })
    end, "opts.level: expected")
  end)
end)

describe("levels on ui.confirm", function()
  local function spec(extra)
    return vim.tbl_extend("force", {
      id = "lv.confirm",
      title = "Heads up",
      lines = { "careful" },
      choices = { { key = "y", label = "go" }, { key = "n", label = "stop", default = true } },
    }, extra or {})
  end

  it("the level reaches the window and the wire; danger = true is level danger", function()
    for level, want in pairs { warn = "warn", info = "info", plain = "plain", error = "danger", danger = "danger" } do
      local rec = fake.rig()
      ui.confirm(spec { level = level })
      eq(want, rec.opts.level, level)
      local id = rec.opts.env.OPENTUI_NVIM_SESSION
      rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
      eq(want, rec.last("mount").payload.spec.level)
      rec.done()
    end
    local rec = fake.rig()
    ui.confirm(spec { danger = true })
    eq("danger", rec.opts.level)
    eq(true, rec.opts.danger)
    rec.done()
  end)

  it("level danger sets danger, so the choices are drawn as before", function()
    local rec = fake.rig()
    ui.confirm(spec { level = "danger" })
    eq(true, rec.opts.danger)
    rec.done()
  end)

  it("raises with the path", function()
    raises(function()
      ui.confirm(spec { level = "loud" })
    end, "level: expected")
    raises(function()
      ui.confirm(spec { level = "warn", danger = true })
    end, "danger: danger = true is level")
  end)

  it("the popup fallback shows the glyph and colours the title", function()
    local h = ui.confirm(spec { level = "warn", renderer = "popup" })
    local win = h.fallback.win()
    ok(vim.trim(vim.api.nvim_win_get_config(win).title[1][1]):find("⚠ Heads up", 1, true))
    ok(vim.wo[win].winhighlight:find("FloatTitle:OpenTUITitleWarn", 1, true), vim.wo[win].winhighlight)
    h:close()
  end)
end)
