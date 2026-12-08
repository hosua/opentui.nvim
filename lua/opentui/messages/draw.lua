--- The windows of the message takeover. `sync(layers)` makes the open floats match the layers the
--- model computed: one float per layer name, made with popup.nvim's `float.open`. A layer whose
--- content and geometry did not change causes no API write at all (an unchanged `msg_showmode` would
--- otherwise make Neovim send it again, for ever).
local M = {}

local NS = vim.api.nvim_create_namespace "opentui_messages"
local CURSOR_HL = "OpenTUIMsgCursor"

--- Open windows by layer name: `{ f = PopupFloat, sig = string }`.
--- @type table<string, table>
M.wins = {}

--- Count of window and buffer writes, for the "unchanged event writes nothing" spec.
M.writes = 0

local function define_groups()
  vim.api.nvim_set_hl(0, CURSOR_HL, { reverse = true, default = true })
end

local function sig_of(layer)
  return vim.json.encode {
    layer.lines,
    layer.spans,
    layer.rect,
    layer.level,
    layer.title,
    layer.legend,
    layer.cursor,
    layer.hl,
    layer.border,
  }
end

local LEGEND_HL = { key_hl = "OpenTUILegendKey", desc_hl = "OpenTUILegendDesc" }

-- 'hlsearch' paints every window: a message that contains the last search pattern would get the
-- theme's Search colours (2.9:1 on one_light). A message is not a match.
local NO_SEARCH = "Search:NormalFloat,CurSearch:NormalFloat,IncSearch:NormalFloat"

-- Control characters (`^@` in :digraphs) and `list` marks are drawn by Neovim with these groups, not by
-- a span: the window gets guarded copies of them.
local WINDOW_GROUPS = { "SpecialKey", "NonText", "Whitespace" }

local function winhl_of(layer)
  -- the pager is a buffer you search (`/`): its matches stay painted
  local nosearch = layer.searchable and ("," .. require("opentui.theme").SEARCH_WINHL) or ("," .. NO_SEARCH)
  for _, g in ipairs(WINDOW_GROUPS) do
    nosearch = nosearch .. "," .. g .. ":" .. M.guard(g, layer.border == true)
  end
  local base = "NormalFloat:MsgArea" .. nosearch
  if layer.border then
    local highlights = require "popup.highlights"
    local border = layer.level == "danger" and "PopupError" or "PopupBorder"
    local title = layer.level == "danger" and "OpenTUITitleDanger" or "OpenTUITitle"
    return highlights.WINHL .. ",FloatBorder:" .. border .. ",FloatTitle:" .. title .. nosearch
  end
  if layer.hl then
    return base .. ",MsgArea:" .. layer.hl
  end
  return base
end

local function footer_of(layer)
  if not layer.legend or #layer.legend == 0 then
    return nil
  end
  local chunks = require("popup.legend").footer(layer.legend, LEGEND_HL)
  return chunks
end

-- ── message colours: any group a message names is held to the contrast guard ──

local guards = {}

local function hl_of(name)
  local ok, h = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  return ok and h or {}
end

--- The colour the window's text sits on: a float's own background, else the editor's.
--- @param bordered boolean
--- @return integer
local function page_bg(bordered)
  for _, g in ipairs(bordered and { "PopupNormal", "NormalFloat", "Normal" } or { "MsgArea", "Normal" }) do
    local h = hl_of(g)
    if h.bg then
      return h.bg
    end
  end
  return vim.o.background == "light" and 0xffffff or 0x000000
end

--- The group to draw `name` with: itself when it already reads at `ui.min_contrast` on the window, else
--- a derived group with the same hue and attributes and a lightness that does (opentui.color.guard_hue).
--- @param name string
--- @param bordered boolean
--- @return string
function M.guard(name, bordered)
  local key = name .. (bordered and "|b" or "|p")
  if guards[key] then
    return guards[key]
  end
  local color = require "opentui.color"
  local h = hl_of(name)
  local result = name
  if h.fg and not h.reverse then
    local min = require("opentui.settings").min_contrast()
    local bg = h.bg or page_bg(bordered)
    local text = hl_of("Normal").fg or (vim.o.background == "light" and 0x000000 or 0xffffff)
    local fg, changed = color.guard_hue(color.from_int(h.fg), color.from_int(bg), color.from_int(text), min)
    if changed then
      result = "OpenTUIMsgHl" .. name:gsub("%W", "_")
      local attrs = vim.tbl_extend("force", {}, h, { fg = tonumber(fg:sub(2), 16) })
      attrs.default = nil
      vim.api.nvim_set_hl(0, result, attrs)
    end
  end
  guards[key] = result
  return result
end

--- Forget the derived groups and repaint (the colour scheme changed).
function M.invalidate()
  guards = {}
  for _, w in pairs(M.wins) do
    w.sig = ""
  end
end

--- @param layer table
--- @return table spans including the cursor cell
local function spans_of(layer)
  local spans = {}
  for _, s in ipairs(layer.spans or {}) do
    spans[#spans + 1] = vim.tbl_extend("force", s, { hl = M.guard(s.hl, layer.border == true) })
  end
  if layer.hl and not layer.border then
    spans[#spans + 1] = { row = 0, col_start = 0, col_end = -1, hl = M.guard(layer.hl, false) }
  end
  if layer.cursor then
    local c = layer.cursor
    spans[#spans + 1] = { row = c.row, col_start = c.col, col_end = c.col + (c.len or 1), hl = CURSOR_HL }
  end
  return spans
end

local function close(name)
  local w = M.wins[name]
  M.wins[name] = nil
  if w and require("popup.float").is_open(w.f) then
    M.writes = M.writes + 1
    require("popup.float").close(w.f)
  end
end

local function open(name, layer)
  local float = require "popup.float"
  local border = layer.border and require("popup.borders").default(nil, { none_is_rounded = true }) or "none"
  M.writes = M.writes + 1
  -- no `lines` here: a paint that fails must not leave a window nobody knows about
  local f = float.open {
    rect = layer.rect,
    title = layer.border and layer.title and (" " .. layer.title .. " ") or nil,
    footer = footer_of(layer),
    footer_pos = "center",
    title_pos = require("opentui.settings").title_pos(),
    border = border,
    enter = false,
    focusable = false,
    noautocmd = true,
    zindex = layer.zindex,
    filetype = "opentui_messages",
    winhl = winhl_of(layer),
    ns = NS,
    wo = { winfixbuf = true, wrap = false },
  }
  M.wins[name] = { f = f, sig = "" }
  float.paint(f, { lines = layer.lines, spans = spans_of(layer) }, { ns = NS, safe = true })
  return f
end

--- Make the windows match `layers`. Anything that raises is the caller's to catch (it detaches).
--- @param layers table<string, table>
--- @return boolean changed whether any window was written
function M.sync(layers)
  define_groups()
  -- a theme switch may fire no event (base46 does not): colours are read afresh on every pass
  guards = {}
  local float = require "popup.float"
  local before = M.writes
  for name in pairs(M.wins) do
    if not layers[name] then
      close(name)
    end
  end
  for name, layer in pairs(layers) do
    local sig = sig_of(layer)
    local w = M.wins[name]
    if w then
      w.cursor = layer.cursor
    end
    if w and float.is_open(w.f) then
      if w.sig ~= sig then
        M.writes = M.writes + 1
        float.paint(w.f, { lines = layer.lines, spans = spans_of(layer) }, { ns = NS, safe = true })
        local cfg = vim.api.nvim_win_get_config(w.f.win)
        local same_geo = cfg.row == layer.rect.row
          and cfg.col == layer.rect.col
          and cfg.width == layer.rect.width
          and cfg.height == layer.rect.height
        if not same_geo or layer.title or layer.legend then
          float.configure(w.f, layer.rect, layer.title and (" " .. layer.title .. " ") or nil, footer_of(layer), {
            footer_pos = "center",
            title_pos = require("opentui.settings").title_pos(),
          })
        end
        vim.wo[w.f.win].winhighlight = winhl_of(layer)
        w.sig = sig
      end
    else
      open(name, layer)
      M.wins[name].sig = sig
      M.wins[name].cursor = layer.cursor
    end
  end
  return M.writes ~= before
end

--- The window and cell where the cursor belongs while a cmdline or a prompt is open, for the
--- screen flush (the terminal cursor follows it).
--- @return { win: integer, row: integer, col: integer }|nil
function M.cursor_target()
  for _, name in ipairs { "prompt", "cmdline" } do
    local w = M.wins[name]
    if w and w.cursor and require("popup.float").is_open(w.f) then
      return { win = w.f.win, row = w.cursor.row + 1, col = w.cursor.col }
    end
  end
end

--- Close every window of the takeover (detach, or a new takeover on top of a dead one).
function M.close_all()
  for name in pairs(M.wins) do
    close(name)
  end
  M.close_pager()
  -- backstop: every window of ours is found by its filetype, tracked or not
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local ok, ft = pcall(function()
      return vim.bo[vim.api.nvim_win_get_buf(w)].filetype
    end)
    if ok and (ft == "opentui_messages" or ft == "opentui_messages_pager") then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
end

-- ── the pager: long output that does not fit the modal ────────────────────────

--- @type { f: table, prev: integer }|nil
M.pager = nil

-- Rule 07 spelling. The pager is a plain read-only buffer: movement, `/`, `n` and `N` are Neovim's own.
local PAGER_LEGEND = {
  { key = "j/k", desc = "move" },
  { key = "<C-d>/<C-u>", desc = "half page" },
  { key = "gg/G", desc = "first/last" },
  { key = "/", desc = "search" },
  { key = "q/Esc", desc = "close" },
}

--- Show `text` (or nothing) in the pager's bottom border instead of its key legend: a failed `/` search.
--- @param text string|nil
function M.pager_note(text)
  local p = M.pager
  local float = require "popup.float"
  if not p or not float.is_open(p.f) or p.note == text then
    return
  end
  p.note = text
  local footer
  if text then
    local room = vim.api.nvim_win_get_width(p.f.win) - 2
    local t = " " .. text .. " "
    if vim.fn.strdisplaywidth(t) > room then
      t = vim.fn.strcharpart(t, 0, math.max(1, room - 2)) .. "… "
    end
    footer = { { t, "OpenTUITitleDanger" } }
  else
    footer = footer_of { legend = PAGER_LEGEND }
  end
  M.writes = M.writes + 1
  local cfg = vim.api.nvim_win_get_config(p.f.win)
  local rect = { row = cfg.row, col = cfg.col, width = cfg.width, height = cfg.height }
  float.configure(p.f, rect, " " .. p.title .. " ", footer, {
    footer_pos = "center",
    title_pos = require("opentui.settings").title_pos(),
  })
end

function M.close_pager()
  local p = M.pager
  M.pager = nil
  if p and require("popup.float").is_open(p.f) then
    require("popup.float").close(p.f)
  end
  if p and p.prev and vim.api.nvim_win_is_valid(p.prev) then
    pcall(vim.api.nvim_set_current_win, p.prev)
  end
  if p then
    -- thousands of rows and spans just went (`:hi`): the pager is not a session, so nothing else asks
    require("opentui.heap").release()
  end
end

--- Open the scrolling pager over everything. It takes focus: its keys are buffer-local.
--- @param req { title: string, level: string, rows: table[][] }
--- @param model table the model module (for flatten)
--- @param on_close fun()|nil
function M.open_pager(req, model, on_close)
  define_groups()
  guards = {}
  M.close_pager()
  local float = require "popup.float"
  local env = { lines = vim.o.lines, columns = vim.o.columns }
  local lines, spans = model.flatten(req.rows)
  for _, sp in ipairs(spans) do
    sp.hl = M.guard(sp.hl, true) -- the spans are fresh from `flatten`: changed in place, not copied
  end
  local width = math.max(20, math.min(env.columns - 4, 110))
  local height = math.max(3, math.min(#lines, env.lines - 6))
  local legend_w = model.legend_width(PAGER_LEGEND)
  width = math.max(width, legend_w)
  local prev = vim.api.nvim_get_current_win()
  local close_and_cb
  local keys = {}
  keys["q"] = function()
    close_and_cb()
  end
  keys["<Esc>"] = keys["q"]
  M.writes = M.writes + 1
  local f = float.open {
    rect = {
      row = math.max(0, math.floor((env.lines - height - 2) / 2)),
      col = math.max(0, math.floor((env.columns - width - 2) / 2)),
      width = width,
      height = height,
    },
    lines = lines,
    spans = spans,
    title = " " .. req.title .. " ",
    footer = footer_of { legend = PAGER_LEGEND },
    footer_pos = "center",
    title_pos = require("opentui.settings").title_pos(),
    border = require("popup.borders").default(nil, { none_is_rounded = true }),
    enter = true,
    zindex = 280,
    filetype = "opentui_messages_pager",
    winhl = winhl_of { border = true, level = req.level, searchable = true },
    ns = NS,
    keys = keys,
    wo = { wrap = true, cursorline = false },
  }
  M.pager = { f = f, prev = prev, title = req.title }
  close_and_cb = function()
    M.close_pager()
    if on_close then
      on_close()
    end
  end
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(f.win),
    once = true,
    callback = function()
      if M.pager and M.pager.f == f then
        M.pager = nil
        require("opentui.heap").release()
        if on_close then
          vim.schedule(on_close)
        end
      end
    end,
  })
  return f
end

return M
