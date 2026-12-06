--- The theme bridge: resolve the colour tokens a window is drawn with from Neovim's highlight
--- groups, guard their contrast, and tell open windows when they change. The TypeScript side is
--- ts/src/lib/theme.ts. Plugin code never writes a hex colour: it names a token.
local color = require "opentui.color"

local M = {}

--- Each token: the groups to read, first one that has the attribute wins. `attr` is "fg" or "bg".
--- Popup* groups come from popup.nvim (default links to the groups after them).
M.SOURCES = {
  bg = { attr = "bg", "PopupNormal", "NormalFloat", "Normal" },
  fg = { attr = "fg", "PopupNormal", "NormalFloat", "Normal" },
  border = { attr = "fg", "PopupBorder", "FloatBorder" },
  select_bg = { attr = "bg", "PopupSelect", "PmenuSel" },
  select_fg = { attr = "fg", "PopupSelect", "PmenuSel" },
  dim = { attr = "fg", "NonText" },
  title = { attr = "fg", "PopupTitle", "Title" },
  section = { attr = "fg", "OpenTUISection", "PopupGroup", "Title" },
  key = { attr = "fg", "PopupKey", "Special" },
  desc = { attr = "fg", "PopupFooter", "Comment" },
  label = { attr = "fg", "PopupLabel", "Normal" },
  mode = { attr = "fg", "OpenTUIMode", "KeymapHelperMode", "Constant" },
  bullet = { attr = "fg", "PopupBullet", "Special" },
  match = { attr = "bg", "OpenTUIMatch", "Search" },
  danger = { attr = "fg", "PopupError", "DiagnosticError" },
  warn = { attr = "fg", "PopupWarn", "DiagnosticWarn" },
  ok = { attr = "fg", "PopupOk", "DiagnosticOk" },
  info = { attr = "fg", "PopupInfo", "DiagnosticInfo" },
  -- Diff colours (contract 06): the groups a theme sets for them; a token a theme leaves out
  -- falls back to the meaning colour in FALLBACKS.
  add = { attr = "fg", "Added", "DiffAdd" },
  remove = { attr = "fg", "Removed", "DiffDelete" },
  change = { attr = "fg", "Changed", "DiffChange" },
  hunk = { attr = "fg", "DiffText" },
}

--- How far above `ui.min_contrast` the guard aims.
M.GUARD_MARGIN = 0.1

--- The token a missing one is drawn as: a theme without diff groups still gets coloured diffs.
M.FALLBACKS = { add = "ok", remove = "danger", change = "warn", hunk = "info" }

--- Tokens that must stay readable, with the group a user may have set themselves. A group that
--- is not a link and has a colour was set on purpose and is never adjusted.
M.GUARDED = {
  fg = "PopupNormal",
  key = "PopupKey",
  desc = "PopupFooter",
  select_fg = "PopupSelect",
  section = "OpenTUISection",
  mode = "OpenTUIMode",
  bullet = "PopupBullet",
  -- the letters a search or a filter matched are drawn in this colour on the page (one_light: 2.8:1 unguarded)
  match = "OpenTUIMatch",
  danger = "PopupError",
  warn = "PopupWarn",
  ok = "PopupOk",
  info = "PopupInfo",
  add = "Added",
  remove = "Removed",
  change = "Changed",
  hunk = "DiffText",
  title = "PopupTitle",
  -- dim and disabled rows: NonText is a theme group (catppuccin: 1.5:1 on the page)
  dim = "NonText",
}

--- Guarded tokens judged against another token than the page.
M.GUARDED_ON = { select_fg = "select_bg" }

--- Groups of ours that follow a theme unless it or the user says otherwise.
--- Each default link points at the next group of the token's chain (SOURCES), so defining ours as
--- a default never hides the groups a plugin or a theme sets further down: a section header follows
--- `PopupGroup`, the mode letters follow keymap-helper's `KeymapHelperMode` (and `Constant` when
--- that group is not defined).
M.DEFAULT_LINKS = {
  OpenTUIMode = "KeymapHelperMode",
  OpenTUISection = "PopupGroup",
  OpenTUIMatch = "Search",
}

--- Define OpenTUI* groups as `default` links. Idempotent.
function M.define_groups()
  for name, link in pairs(M.DEFAULT_LINKS) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end

local function attr_of(group, attr)
  local ok, h = pcall(vim.api.nvim_get_hl, 0, { name = group, link = false })
  if not ok or type(h) ~= "table" then
    return nil
  end
  local v = h[attr]
  if attr == "fg" and v == nil then
    v = h.foreground
  end
  return v
end

local function explicit(group)
  local ok, h = pcall(vim.api.nvim_get_hl, 0, { name = group })
  return ok and type(h) == "table" and h.link == nil and h.fg ~= nil
end

local legend_groups = {
  key = "OpenTUILegendKey",
  desc = "OpenTUILegendDesc",
  title = "OpenTUITitle",
  -- the title of a danger dialog: PopupError, guarded against the border row it sits on
  danger = "OpenTUITitleDanger",
  -- the titles of the other levels (opentui.levels): their meaning colour, guarded the same way
  warn = "OpenTUITitleWarn",
  ok = "OpenTUITitleOk",
  info = "OpenTUITitleInfo",
}

--- Title groups on the top border row: these sit on the title's background, not the footer's, and
--- the meaning colours keep their hue (a yellow stays yellow, a red stays red).
local TITLE_TOKENS = { title = true, danger = true, warn = true, ok = true, info = true }
local KEEP_HUE = { danger = true, warn = true, ok = true, info = true }

--- Diff tokens are read from groups every theme sets (Added, DiffText, ...), so a theme setting them is
--- not a user overriding opentui: they are guarded like any other colour.
M.THEME_OWNED = { add = true, remove = true, change = true, hunk = true, dim = true }

-- Stable default links keep user overrides intact without guessing who set a
-- concrete foreground. Only the private targets are rewritten on theme changes.
local function apply_legend(legend)
  for group, hl in pairs(legend) do
    local target = group .. "Default"
    vim.api.nvim_set_hl(0, target, hl)
    vim.api.nvim_set_hl(0, group, { default = true, link = target })
  end
end

--- Pure given an `attr(group, attr) -> integer|nil` reader: tokens from groups.
--- @param read fun(group: string, attr: string): integer|nil
--- @param o { background: string, min_contrast: number, is_explicit: (fun(group: string): boolean)|nil, meaning_colors: boolean|nil }
--- @return { tokens: table<string,string>, transparent: boolean, adjusted: table[], legend: table }
function M.compute(read, o)
  -- The guard aims a little above the limit, so a colour that lands on it does not read 4.49 once
  -- the terminal rounds it (one_light's title measured 4.50).
  local floor = o.min_contrast > 0 and o.min_contrast + M.GUARD_MARGIN or 0
  local tokens = {}
  for name, src in pairs(M.SOURCES) do
    for _, group in ipairs(src) do
      local v = read(group, src.attr)
      if v then
        tokens[name] = color.from_int(v)
        break
      end
    end
  end
  local transparent = tokens.bg == nil
  -- What contrast is judged against: the page, or without one the editor's own background.
  local page = tokens.bg
  if not page then
    local normal = read("Normal", "bg")
    page = normal and color.from_int(normal) or (o.background == "light" and "#ffffff" or "#000000")
  end
  local text = tokens.fg
  if not text then
    text = o.background == "light" and "#000000" or "#ffffff"
    tokens.fg = text
  end
  tokens.label = tokens.label or text
  tokens.title = tokens.title or text
  -- `meaning_colors` off: a level or an `hl` meaning colours nothing, it is drawn in the text colour
  local plain_meaning = o.meaning_colors == false
  for _, name in ipairs {
    "border",
    "dim",
    "section",
    "key",
    "desc",
    "mode",
    "bullet",
    "match",
    "danger",
    "warn",
    "ok",
    "info",
  } do
    tokens[name] = tokens[name] or text
  end
  for token, from in pairs(M.FALLBACKS) do
    tokens[token] = tokens[token] or tokens[from]
  end
  if plain_meaning then
    for _, name in ipairs { "danger", "warn", "ok", "info" } do
      tokens[name] = tokens.label
    end
  end
  tokens.select_fg = tokens.select_fg or text
  tokens.select_bg = tokens.select_bg or color.blend(page, text, 0.15)

  -- Border text is painted by Neovim, not the host. Start from the original theme
  -- colour: a foreground that fails on the page may already pass on the border.
  -- A transparent border reveals the editor (Normal), not the float's interior.
  local bg = read("PopupFooter", "bg") or read("FloatFooter", "bg") or read("PopupBorder", "bg") or read("Normal", "bg")
  local footer = bg and color.from_int(bg) or page
  local title_bg = read("PopupTitle", "bg") or read("FloatTitle", "bg")
  local legend = {}
  for token, name in pairs(legend_groups) do
    local source = M.GUARDED[token]
    -- the title sits on the top border row, which may have its own background
    local on = TITLE_TOKENS[token] and title_bg and color.from_int(title_bg) or footer
    -- a meaning title keeps its hue (a red stays red); the others blend toward the text colour
    local guard = KEEP_HUE[token] and color.guard_hue or color.guard
    local fg, changed = guard(tokens[token], on, text, floor)
    legend[name] = changed and not (o.is_explicit and o.is_explicit(source)) and { fg = fg } or { link = source }
    if plain_meaning and KEEP_HUE[token] then
      -- the group of a meaning (PopupError ...) is red; the title must not follow it
      legend[name] = { fg = fg }
    end
  end

  local adjusted = {}
  for token, group in pairs(M.GUARDED) do
    local before = tokens[token]
    local skip = o.is_explicit and not M.THEME_OWNED[token] and o.is_explicit(group)
    if not skip then
      local on = M.GUARDED_ON[token] and tokens[M.GUARDED_ON[token]] or page
      local guard = token == "danger" and color.guard_hue or color.guard
      local after, changed = guard(before, on, text, floor)
      if changed then
        tokens[token] = after
        adjusted[#adjusted + 1] = {
          token = token,
          from = before,
          to = after,
          before = color.contrast(before, on),
          after = color.contrast(after, on),
        }
      end
    end
  end
  table.sort(adjusted, function(a, b)
    return a.token < b.token
  end)
  if transparent then
    tokens.bg = nil
  end
  return { tokens = tokens, transparent = transparent, adjusted = adjusted, legend = legend }
end

--- The window highlight that paints a buffer window's search matches with the derived groups.
M.SEARCH_WINHL = "Search:OpenTUISearch,CurSearch:OpenTUICurSearch,IncSearch:OpenTUIIncSearch"

local SEARCH_GROUPS = { OpenTUISearch = "Search", OpenTUICurSearch = "CurSearch", OpenTUIIncSearch = "IncSearch" }

--- The derived search groups: the theme's match background, with a text colour that reads on it.
--- Neovim paints `Search` over the text of a buffer window (the pager, a plugin's list float), in
--- the theme's own text colour: light text on the yellow match was 2.1:1 on light themes. Pure.
--- @param get fun(group: string, attr: "fg"|"bg"): integer|nil
--- @param o { text: string, page: string, min: number }
--- @return { name: string, source: string, fg: string, bg: string }[]
function M.search_groups(get, o)
  local out = {}
  for _, name in ipairs { "OpenTUISearch", "OpenTUICurSearch", "OpenTUIIncSearch" } do
    local source = SEARCH_GROUPS[name]
    local bg, fg = get(source, "bg"), get(source, "fg")
    if bg then
      local base = fg and color.from_int(fg) or o.text
      local fixed = color.on_bg(base, color.from_int(bg), o.text, o.page, o.min + M.GUARD_MARGIN)
      out[#out + 1] = { name = name, source = source, fg = fixed, bg = color.from_int(bg) }
    end
  end
  return out
end

local function apply_search(tokens)
  local min = require("opentui.settings").min_contrast()
  local page = tokens.bg or (vim.o.background == "light" and "#ffffff" or "#000000")
  local groups = M.search_groups(attr_of, { text = tokens.fg, page = page, min = min })
  for _, g in ipairs(groups) do
    vim.api.nvim_set_hl(0, g.name, { fg = g.fg, bg = g.bg })
  end
end

--- The tokens for the current colour scheme, as the `theme` and `mount` messages carry them.
--- @return { tokens: table<string,string>, transparent: boolean, truecolor: boolean, adjusted: table[] }
function M.resolve()
  local settings = require "opentui.settings"
  local min = settings.min_contrast()
  local highlights = require "popup.highlights"
  highlights.MIN_CONTRAST = min -- popup also reapplies its guard on float open and theme changes
  highlights.apply()
  M.define_groups()
  local r = M.compute(attr_of, {
    background = vim.o.background,
    min_contrast = min,
    is_explicit = explicit,
    meaning_colors = settings.rule "meaning_colors",
  })
  apply_legend(r.legend)
  apply_search(r.tokens)
  -- meaning colours for text in the body (a level's glyph): the guarded tokens, judged on the page
  for _, name in ipairs { "danger", "warn", "ok", "info" } do
    if r.tokens[name] then
      vim.api.nvim_set_hl(0, require("opentui.levels").text_group(name), { fg = r.tokens[name] })
    end
  end
  r.truecolor = vim.o.termguicolors
  return r
end

--- The wire message: tokens, transparent, truecolor.
--- @return { tokens: table<string,string>, transparent: boolean, truecolor: boolean }
function M.message()
  local r = M.resolve()
  return {
    tokens = r.tokens,
    transparent = r.transparent,
    truecolor = r.truecolor,
    min_contrast = require("opentui.settings").min_contrast(),
  }
end

--- JSON for `:OpenTUI theme dump`.
--- @return string
function M.dump()
  return vim.json.encode(M.message())
end

-- Open windows hear about a change through one augroup that exists only while someone listens.
local GROUP = "OpenTUITheme"
local subscribers = {}
local next_id = 0

local function notify()
  for _, fn in pairs(subscribers) do
    pcall(fn)
  end
end

--- Call `fn` on ColorScheme, base46 reloads and the options that change what a colour means.
--- @param fn fun()
--- @return fun() unsubscribe
function M.subscribe(fn)
  next_id = next_id + 1
  local id = next_id
  if next(subscribers) == nil then
    local g = vim.api.nvim_create_augroup(GROUP, { clear = true })
    vim.api.nvim_create_autocmd({ "ColorScheme" }, { group = g, callback = notify })
    vim.api.nvim_create_autocmd("User", { group = g, pattern = { "Base46Reload", "NvThemeReload" }, callback = notify })
    vim.api.nvim_create_autocmd(
      "OptionSet",
      { group = g, pattern = { "termguicolors", "background" }, callback = notify }
    )
  end
  subscribers[id] = fn
  return function()
    subscribers[id] = nil
    if next(subscribers) == nil then
      pcall(vim.api.nvim_del_augroup_by_name, GROUP)
    end
  end
end

--- Tell open windows the colours may have changed (a rule that changes them was switched).
function M.refresh()
  notify()
end

--- @return integer
function M.subscriber_count()
  local n = 0
  for _ in pairs(subscribers) do
    n = n + 1
  end
  return n
end

return M
