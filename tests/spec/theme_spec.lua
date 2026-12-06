local theme = require "opentui.theme"
local color = require "opentui.color"

--- A reader over a table of group -> { fg =, bg = } integers.
local function reader(groups)
  return function(group, attr)
    local g = groups[group]
    return g and g[attr] or nil
  end
end

local DARK = {
  PopupNormal = { fg = 0xc0caf5, bg = 0x1a1b26 },
  PopupBorder = { fg = 0x7aa2f7 },
  PmenuSel = { fg = 0xffffff, bg = 0x2f3549 },
  NonText = { fg = 0x565f89 },
  Title = { fg = 0xe0af68 },
  Special = { fg = 0x7dcfff },
  Comment = { fg = 0x3b4261 }, -- far too dim: base46 style
  Constant = { fg = 0xff9e64 },
  Search = { fg = 0x000000, bg = 0x2ac3de },
  DiagnosticError = { fg = 0xf7768e },
  DiagnosticWarn = { fg = 0xe0af68 },
  DiagnosticOk = { fg = 0x9ece6a },
  DiagnosticInfo = { fg = 0x7aa2f7 },
}

local function by_token(r, name)
  return r.tokens[name]
end

describe("theme.compute", function()
  it("resolves every token from the group chain", function()
    local r = theme.compute(reader(DARK), { background = "dark", min_contrast = 4.5 })
    eq("#1a1b26", by_token(r, "bg"))
    eq("#c0caf5", by_token(r, "fg"))
    eq("#7aa2f7", by_token(r, "border"))
    eq("#2f3549", by_token(r, "select_bg"))
    eq("#ffffff", by_token(r, "select_fg"))
    -- NonText is 3:1 on the page: raised to 4.5:1 like every guarded token, same hue family
    ok(color.contrast(by_token(r, "dim"), "#1a1b26") >= 4.5, by_token(r, "dim"))
    eq("#e0af68", by_token(r, "title"))
    eq("#e0af68", by_token(r, "section"))
    eq("#ff9e64", by_token(r, "mode"))
    eq("#2ac3de", by_token(r, "match"))
    eq("#f7768e", by_token(r, "danger"))
    eq("#e0af68", by_token(r, "warn"))
    eq("#9ece6a", by_token(r, "ok"))
    eq("#7aa2f7", by_token(r, "info"))
    eq("#7dcfff", by_token(r, "bullet"))
    eq(false, r.transparent)
    for _, name in ipairs {
      "bg",
      "fg",
      "border",
      "select_bg",
      "select_fg",
      "title",
      "section",
      "key",
      "desc",
      "label",
      "mode",
      "bullet",
      "danger",
      "warn",
      "ok",
      "info",
    } do
      ok(r.tokens[name], "missing token " .. name)
    end
  end)

  it("earlier groups in a chain win (a plugin-defined group over the fallback)", function()
    local g = vim.deepcopy(DARK)
    g.OpenTUIMode = { fg = 0x80c0ff }
    g.PopupBorder = { fg = 0x0a0b0c }
    local r = theme.compute(reader(g), { background = "dark", min_contrast = 4.5 })
    eq("#80c0ff", r.tokens.mode)
    eq("#0a0b0c", r.tokens.border)
  end)

  it("the contrast guard blends a too-dim desc toward the text colour and reports it", function()
    local r = theme.compute(reader(DARK), { background = "dark", min_contrast = 4.5 })
    ok(color.contrast(r.tokens.desc, r.tokens.bg) >= 4.5, r.tokens.desc)
    ok(r.tokens.desc ~= "#3b4261")
    -- desc (Comment) and dim (NonText) are both below the ratio in this fixture
    eq(
      { "desc", "dim" },
      vim.tbl_map(function(a)
        return a.token
      end, r.adjusted)
    )
    eq("#3b4261", r.adjusted[1].from)
    ok(r.adjusted[1].before < 4.5 and r.adjusted[1].after >= 4.5)
  end)

  it("guards key and fg too", function()
    local g = vim.deepcopy(DARK)
    g.Special = { fg = 0x22232e } -- key, and bullet
    g.PopupNormal = { fg = 0x2a2b36, bg = 0x1a1b26 }
    local r = theme.compute(reader(g), { background = "dark", min_contrast = 4.5 })
    ok(color.contrast(r.tokens.key, r.tokens.bg) >= 4.5, "key")
    ok(color.contrast(r.tokens.fg, r.tokens.bg) >= 4.5, "fg")
  end)

  it("guards the selection foreground on the selection background, not the page", function()
    local g = vim.deepcopy(DARK)
    g.PmenuSel = { fg = 0xeeeeee, bg = 0xffffff }
    local r = theme.compute(reader(g), { background = "dark", min_contrast = 4.5 })
    local ratio = color.contrast(r.tokens.select_fg, r.tokens.select_bg)
    ok(ratio >= 4.5)
    eq("select_fg", r.adjusted[#r.adjusted].token)
    eq(ratio, r.adjusted[#r.adjusted].after)

    g.PmenuSel.fg = 0x222222
    eq("#222222", theme.compute(reader(g), { background = "dark", min_contrast = 4.5 }).tokens.select_fg)
  end)

  it("a group the user defined themselves is never adjusted", function()
    local r = theme.compute(reader(DARK), {
      background = "dark",
      min_contrast = 4.5,
      is_explicit = function(group)
        return group == "PopupFooter"
      end,
    })
    eq("#3b4261", r.tokens.desc)
    -- only dim (NonText, a theme group) is still adjusted
    eq(
      { "dim" },
      vim.tbl_map(function(a)
        return a.token
      end, r.adjusted)
    )
  end)

  it("min_contrast = 0 turns the guard off", function()
    local r = theme.compute(reader(DARK), { background = "dark", min_contrast = 0 })
    eq("#3b4261", r.tokens.desc)
  end)

  it("transparent: bg is NONE, so no bg is sent; contrast is judged against Normal's background", function()
    local g = vim.deepcopy(DARK)
    g.PopupNormal = { fg = 0xc0caf5 }
    g.Normal = { fg = 0xc0caf5 } -- Normal bg NONE too
    local r = theme.compute(reader(g), { background = "dark", min_contrast = 4.5 })
    eq(true, r.transparent)
    eq(nil, r.tokens.bg)
    -- against black, the dim grey must still be readable
    ok(color.contrast(r.tokens.desc, "#000000") >= 4.5, r.tokens.desc)
    -- select_bg is still a real colour
    eq("#2f3549", r.tokens.select_bg)
  end)

  it("bg falls back to NormalFloat, then Normal; only when none has one is the window transparent", function()
    local g = vim.deepcopy(DARK)
    g.PopupNormal = { fg = 0xc0caf5 }
    g.Normal = { fg = 0xc0caf5, bg = 0xffffff }
    local r = theme.compute(reader(g), { background = "light", min_contrast = 4.5 })
    eq(false, r.transparent)
    eq("#ffffff", r.tokens.bg)
    ok(color.contrast(r.tokens.desc, "#ffffff") >= 4.5)
  end)

  it("transparent on a light background is judged against white", function()
    local g = vim.deepcopy(DARK)
    g.PopupNormal = { fg = 0x383a42 }
    g.Comment = { fg = 0xdddddd }
    local r = theme.compute(reader(g), { background = "light", min_contrast = 4.5 })
    eq(true, r.transparent)
    ok(color.contrast(r.tokens.desc, "#ffffff") >= 4.5, r.tokens.desc)
  end)

  it("a light theme is guarded against its light page", function()
    local g = vim.deepcopy(DARK)
    g.PopupNormal = { fg = 0x383a42, bg = 0xfafafa }
    g.Comment = { fg = 0xc8c8c8 }
    local r = theme.compute(reader(g), { background = "light", min_contrast = 4.5 })
    ok(color.contrast(r.tokens.desc, "#fafafa") >= 4.5)
  end)

  it("select_bg falls back to a blend of the page and the text when the theme has none", function()
    local g = vim.deepcopy(DARK)
    g.PmenuSel = { fg = 0xffffff }
    local r = theme.compute(reader(g), { background = "dark", min_contrast = 4.5 })
    ok(r.tokens.select_bg ~= nil and r.tokens.select_bg ~= r.tokens.bg)
  end)
end)

describe("diff tokens and the title guard", function()
  local function compute(groups)
    return theme.compute(reader(groups), { background = "dark", min_contrast = 4.5 })
  end

  it("add, remove, change and hunk come from Added, Removed, Changed and DiffText", function()
    local g = vim.deepcopy(DARK)
    g.Added, g.Removed, g.Changed, g.DiffText =
      { fg = 0x73daca }, { fg = 0xff7a93 }, { fg = 0xe0af68 }, { fg = 0xbb9af7 }
    local t = compute(g).tokens
    eq({ "#73daca", "#ff7a93", "#e0af68", "#bb9af7" }, { t.add, t.remove, t.change, t.hunk })
  end)

  it("DiffAdd, DiffDelete and DiffChange are the second choice", function()
    local g = vim.deepcopy(DARK)
    g.DiffAdd, g.DiffDelete, g.DiffChange = { fg = 0x73daca }, { fg = 0xff7a93 }, { fg = 0xe0af68 }
    local t = compute(g).tokens
    eq({ "#73daca", "#ff7a93", "#e0af68" }, { t.add, t.remove, t.change })
  end)

  it("a theme with no diff groups gets ok, danger, warn and info", function()
    local t = compute(DARK).tokens
    eq({ t.ok, t.danger, t.warn, t.info }, { t.add, t.remove, t.change, t.hunk })
  end)

  it("a diff colour that does not read on the page is blended until it does, like the others", function()
    local g = vim.deepcopy(DARK)
    g.Added, g.DiffText = { fg = 0x24283b }, { fg = 0x1f2335 }
    local r = compute(g)
    ok(color.contrast(r.tokens.add, r.tokens.bg) >= 4.5, r.tokens.add)
    ok(color.contrast(r.tokens.hunk, r.tokens.bg) >= 4.5, r.tokens.hunk)
    ok(#r.adjusted >= 2)
  end)

  it("a theme that sets Added itself is not 'a user override': the diff colours are still guarded", function()
    local g = vim.deepcopy(DARK)
    g.Added, g.Removed = { fg = 0x24283b }, { fg = 0x1f2335 }
    local r = theme.compute(reader(g), {
      background = "dark",
      min_contrast = 4.5,
      is_explicit = function()
        return true
      end,
    })
    ok(color.contrast(r.tokens.add, r.tokens.bg) >= 4.5, r.tokens.add)
    ok(color.contrast(r.tokens.remove, r.tokens.bg) >= 4.5, r.tokens.remove)
    -- while a colour such as PopupOk, set on purpose, is still left alone
    eq(0x9ece6a, tonumber(r.tokens.ok:sub(2), 16))
  end)

  it("the danger dialog title is guarded against its border row too", function()
    local g = vim.deepcopy(DARK)
    g.DiagnosticError = { fg = 0x2a2e45 }
    g.PopupFooter = { bg = 0x1a1b26 }
    local d = compute(g).legend.OpenTUITitleDanger
    ok(d and d.fg and color.contrast(d.fg, "#1a1b26") >= 4.5, vim.inspect(d))
  end)

  it("the window title is guarded against its border row, as the legend is", function()
    local g = vim.deepcopy(DARK)
    g.Title = { fg = 0x2a2e45 }
    g.PopupFooter = { bg = 0x1a1b26 }
    local r = compute(g)
    local title = r.legend.OpenTUITitle
    ok(title and title.fg, "an adjusted title group: " .. vim.inspect(title))
    ok(color.contrast(title.fg, "#1a1b26") >= 4.5, title.fg)
    -- a title that already reads is left as the theme has it
    eq({ link = "PopupTitle" }, compute(DARK).legend.OpenTUITitle)
  end)

  it("a title colour the user set themselves is never adjusted", function()
    local g = vim.deepcopy(DARK)
    g.Title = { fg = 0x2a2e45 }
    local r = theme.compute(reader(g), {
      background = "dark",
      min_contrast = 4.5,
      is_explicit = function(group)
        return group == "PopupTitle"
      end,
    })
    eq({ link = "PopupTitle" }, r.legend.OpenTUITitle)
  end)
end)

describe("theme.resolve against real highlight groups", function()
  local saved = {}
  local function set(name, val)
    saved[name] = saved[name] or vim.api.nvim_get_hl(0, { name = name })
    vim.api.nvim_set_hl(0, name, val)
  end
  local function restore()
    for name, val in pairs(saved) do
      vim.api.nvim_set_hl(0, name, val)
    end
    saved = {}
  end

  it("reads nvim_get_hl with link = false: a link chain resolves to the final colours", function()
    set("NormalFloat", { fg = 0xc0caf5, bg = 0x1a1b26 })
    set("PopupNormal", { link = "NormalFloat" })
    set("DiagnosticError", { fg = 0xf7768e })
    local r = theme.resolve()
    restore()
    eq("#1a1b26", r.tokens.bg)
    eq("#f7768e", r.tokens.danger)
    eq(false, r.transparent)
    eq(vim.o.termguicolors, r.truecolor)
  end)

  it("a transparent Normal (bg NONE) gives transparent = true and no bg token", function()
    set("Normal", { fg = 0xc0caf5 })
    set("NormalFloat", { fg = 0xc0caf5 })
    set("PopupNormal", { link = "NormalFloat" })
    local m = theme.message()
    restore()
    eq(true, m.transparent)
    eq(nil, m.tokens.bg)
  end)

  it("message() is what `theme dump` prints", function()
    local m = theme.message()
    eq(m, vim.json.decode(theme.dump()))
  end)

  it("defines the OpenTUI groups as default links", function()
    theme.define_groups()
    eq("KeymapHelperMode", vim.api.nvim_get_hl(0, { name = "OpenTUIMode" }).link)
    eq("PopupGroup", vim.api.nvim_get_hl(0, { name = "OpenTUISection" }).link)
    vim.api.nvim_set_hl(0, "OpenTUIMode", { fg = 0x123456 })
    theme.define_groups()
    eq(0x123456, vim.api.nvim_get_hl(0, { name = "OpenTUIMode" }).fg, "a user's own definition wins")
    vim.api.nvim_set_hl(0, "OpenTUIMode", {})
    theme.define_groups()
  end)

  it("a section header follows PopupGroup, not Title, and the mode letters follow KeymapHelperMode", function()
    set("Title", { fg = 0xe0af68 })
    set("PopupGroup", { fg = 0x80c0ff })
    set("KeymapHelperMode", { fg = 0xff9e64 })
    set("Constant", { fg = 0x00aa00 })
    for _, g in ipairs { "OpenTUISection", "OpenTUIMode" } do
      vim.api.nvim_set_hl(0, g, {})
    end
    theme.define_groups()
    local m = theme.message()
    local section, mode = m.tokens.section, m.tokens.mode
    set("KeymapHelperMode", {})
    local without = theme.message().tokens.mode
    restore()
    eq("#80c0ff", section, "headers use the section group, which follows PopupGroup")
    eq("#ff9e64", mode)
    ok(without ~= mode, "without KeymapHelperMode the mode letters fall back to Constant")
  end)

  it("replaces its own guarded foreground on reload but not a user's highlight", function()
    set("FloatFooter", { bg = 0x000000 })
    set("PopupFooter", { link = "Comment" })
    set("Comment", { fg = 0x111111 })
    theme.resolve()
    local function desc()
      return vim.api.nvim_get_hl(0, { name = "OpenTUILegendDesc", link = false })
    end
    local guarded = desc()
    set("Comment", { fg = 0xffffff })
    theme.resolve()
    local passing = desc()
    set("OpenTUILegendDesc", { fg = 0x123456 })
    theme.resolve()
    local custom = desc()
    restore()
    ok(guarded.fg and color.contrast(color.from_int(guarded.fg), "#000000") >= 4.5)
    eq(0xffffff, passing.fg)
    eq(0x123456, custom.fg)
  end)
end)

describe("theme.subscribe", function()
  it("fires on ColorScheme, User Base46Reload and OptionSet background; unsubscribing removes the autocmds", function()
    local n = 0
    local off = theme.subscribe(function()
      n = n + 1
    end)
    ok(#vim.api.nvim_get_autocmds { group = "OpenTUITheme" } >= 3)
    vim.api.nvim_exec_autocmds("ColorScheme", {})
    eq(1, n)
    vim.api.nvim_exec_autocmds("User", { pattern = "Base46Reload" })
    eq(2, n)
    vim.api.nvim_exec_autocmds("User", { pattern = "NvThemeReload" })
    eq(3, n)
    local bg = vim.o.background
    vim.o.background = bg == "dark" and "light" or "dark"
    vim.o.background = bg
    ok(n >= 4, "OptionSet background")
    off()
    eq(0, theme.subscriber_count())
    ok(not pcall(vim.api.nvim_get_autocmds, { group = "OpenTUITheme" }), "the group is gone")
    local before = n
    vim.api.nvim_exec_autocmds("ColorScheme", {})
    eq(before, n)
  end)

  it("the group stays while any window listens", function()
    local a = theme.subscribe(function() end)
    local b = theme.subscribe(function() end)
    a()
    ok(#vim.api.nvim_get_autocmds { group = "OpenTUITheme" } >= 3)
    b()
    eq(0, theme.subscriber_count())
  end)
end)

describe("theme guard: danger keeps its hue, dim is guarded", function()
  local function groups(extra)
    local g = {
      PopupNormal = { fg = 0xc0caf5, bg = 0x1a1b26 },
      PopupFooter = { bg = 0x1a1b26 },
    }
    for k, v in pairs(extra) do
      g[k] = v
    end
    return g
  end
  local function run(g)
    return theme.compute(function(group, attr)
      return g[group] and g[group][attr]
    end, {
      background = "dark",
      min_contrast = 4.5,
      is_explicit = function()
        return false
      end,
    })
  end
  local function is_reddish(hex)
    local r, g, b = color.parse(hex)
    return r > g * 1.4 and r > b * 1.4
  end

  it("a dark red danger title is lightened, not turned pink", function()
    local r = run(groups { DiagnosticError = { fg = 0x7a1f2b } })
    local d = r.legend.OpenTUITitleDanger
    ok(d and d.fg, vim.inspect(d))
    ok(color.contrast(d.fg, "#1a1b26") >= 4.5, d.fg)
    ok(is_reddish(d.fg), d.fg)
    ok(is_reddish(r.tokens.danger), r.tokens.danger)
  end)

  it("the dim token (NonText) is raised to the ratio on the page", function()
    local r = run(groups { NonText = { fg = 0x3b4261 } })
    ok(color.contrast(r.tokens.dim, "#1a1b26") >= 4.5, r.tokens.dim)
  end)

  it("a dim colour that already reads is left alone", function()
    local r = run(groups { NonText = { fg = 0x9aa5ce } })
    eq("#9aa5ce", r.tokens.dim)
  end)
end)

describe("the guard's margin", function()
  it("aims above the limit: a colour at 4.54 is nudged to 4.6 or better", function()
    local r = theme.compute(
      reader {
        PopupNormal = { fg = 0x202020, bg = 0xffffff },
        DiagnosticWarn = { fg = 0x767676 }, -- 4.54:1 on white: over 4.5, under the margin
      },
      { background = "light", min_contrast = 4.5 }
    )
    ok(color.contrast(r.tokens.warn, "#ffffff") >= 4.6, r.tokens.warn)
    ok(color.contrast(r.tokens.warn, "#ffffff") < 6, "a nudge, not a rewrite: " .. r.tokens.warn)
    local off = theme.compute(
      reader { PopupNormal = { fg = 0x202020, bg = 0xffffff }, DiagnosticWarn = { fg = 0x767676 } },
      { background = "light", min_contrast = 0 }
    )
    eq("#767676", off.tokens.warn, "0 turns the guard off")
    eq(0.1, theme.GUARD_MARGIN)
  end)

  it("the legend and title groups clear 4.6 too", function()
    local r = theme.compute(
      reader {
        PopupNormal = { fg = 0x202020, bg = 0xffffff },
        PopupTitle = { fg = 0x767676 },
        DiagnosticWarn = { fg = 0x767676 },
      },
      { background = "light", min_contrast = 4.5 }
    )
    local g = r.legend.OpenTUITitleWarn
    ok(g and g.fg, "the warn title group was adjusted")
    ok(color.contrast(g.fg, "#ffffff") >= 4.6, g.fg)
  end)

  describe("search groups", function()
    it("derives the Search groups so text on the match background reads", function()
      local groups = { Search = { fg = 0xfafafa, bg = 0xe5c07b }, CurSearch = { fg = 0xffffff, bg = 0xd19a66 } }
      local out = theme.search_groups(reader(groups), { text = "#383a42", page = "#fafafa", min = 4.5 })
      eq("OpenTUISearch", out[1].name)
      for _, g in ipairs(out) do
        ok(color.contrast(g.fg, g.bg) >= 4.5, g.name .. " reads: " .. g.fg .. " on " .. g.bg)
      end
      eq("#e5c07b", out[1].bg, "the match background is the theme's")
    end)

    it("names the window highlight that maps Search to them", function()
      ok(theme.SEARCH_WINHL:find("Search:OpenTUISearch", 1, true))
      ok(theme.SEARCH_WINHL:find("CurSearch:OpenTUICurSearch", 1, true))
    end)
  end)
end)
