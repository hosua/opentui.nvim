--- The binary's UI commands in a floating terminal. The float, its geometry and the key
--- legend all come from popup.nvim; this only starts the job in the float's buffer.
local M = {}
local legend_hl = { key_hl = "OpenTUILegendKey", desc_hl = "OpenTUILegendDesc" }

--- popup.nvim from e078ff7 on has `legend.footer`; older copies crash the legend code.
M.MIN_POPUP = "e078ff7"

--- Whether the installed popup.nvim has what the float needs. Pure given the modules.
--- @return boolean ok
--- @return string|nil why the user-facing reason and fix
function M.popup_check()
  local has_legend, legend = pcall(require, "popup.legend")
  if not has_legend or type(legend) ~= "table" then
    return false, "popup.nvim is not installed. Add `hosua/popup.nvim` to the plugin's dependencies."
  end
  if type(legend.footer) ~= "function" then
    return false,
      ("popup.nvim is too old: popup.legend.footer is missing. Update popup.nvim to commit %s or later."):format(
        M.MIN_POPUP
      )
  end
  for _, mod in ipairs { "popup.float", "popup.geometry" } do
    if not pcall(require, mod) then
      return false, ("popup.nvim has no %s module. Update popup.nvim to commit %s or later."):format(mod, M.MIN_POPUP)
    end
  end
  return true
end

--- Entries of the legend in the window's bottom border for each UI command. Icons, not
--- Vim notation. Pure data.
M.LEGENDS = {
  md = {
    { "j/k", "move" },
    { "gg/G", "ends" },
    { "C-d/C-u", "half" },
    { "C-f/C-b", "page" },
    { "1-9", "count" },
    { "/", "search" },
    { "n/N", "next" },
    { "q/Esc", "quit" },
  },
}

--- Legend for a command line (args after the binary), or nil.
--- @param args string[]
--- @return table[]|nil
function M.legend_for(args)
  return M.LEGENDS[args[1] or ""]
end

--- Footer chunks for `entries` that fit in `width` cells (the window's inner width). Without
--- `drop`, entries go from the end until the line fits, except the last one (the quit/close key),
--- which is always kept. With `drop` (key texts, first to go first: the order the TUI decided in
--- `legendDropOrder`) those go first, in that order. popup.hints.chunks does the final fit and the
--- highlighting. Pure given popup.nvim.
--- @param entries table[] { key, desc } pairs
--- @param width integer
--- @param drop string[]|nil
--- @return table[] chunks { text, hl }
--- @return integer used display cells of the chunks
function M.trim(entries, width, drop)
  if #entries == 0 then
    return nil, 0
  end
  local hints = {}
  for i, e in ipairs(entries) do
    hints[i] = { e[1], e[2], keep = i == #entries or nil }
  end
  local hint_mod = require "popup.hints"
  if drop then
    local function fits(list)
      return vim.fn.strdisplaywidth(" " .. hint_mod.text(list) .. " ") <= width
    end
    for _, key in ipairs(drop) do
      if fits(hints) then
        break
      end
      for i, h in ipairs(hints) do
        if h[1] == key and not h.keep then
          table.remove(hints, i)
          break
        end
      end
    end
  end
  local chunks = hint_mod.chunks(hints, width, { key_hl = legend_hl.key_hl, action_hl = legend_hl.desc_hl })
  local used = 0
  for _, c in ipairs(chunks) do
    used = used + vim.fn.strdisplaywidth(c[1])
  end
  return chunks, used
end

--- Environment for the job, or nil when there is nothing to set (jobstart rejects `env = {}`
--- with E475). Pure.
--- @param extra table<string,string>|nil
--- @param termguicolors boolean
--- @param legend_file string|nil path for $OPENTUI_NVIM_LEGEND
--- @return table<string,string>|nil
function M.job_env(extra, termguicolors, legend_file)
  local env = {}
  if termguicolors then
    env.COLORTERM = "truecolor"
  end
  if legend_file then
    env[require("opentui.legend_feed").ENV] = legend_file
  end
  for k, v in pairs(extra or {}) do
    env[k] = v
  end
  return next(env) ~= nil and env or nil
end

--- Handle for a running window: what a session needs to drive the float and the job.
--- @class OpenTUITerm
--- @field float PopupFloat
--- @field job integer
--- @field set_legend fun(items: table[], drop: string[]|nil) items are { key, desc } pairs or { key =, desc = }
--- @field set_title fun(text: string|nil, danger: boolean|nil) the title (nil keeps it) and whether it is drawn in the danger colour (nil keeps that too)
--- @field resize fun(width: integer, height: integer) inner size in cells
--- @field size fun(): integer, integer inner width and height of the float
--- @field stop fun() stop the job
--- @field close_float fun() close the float (safe to call twice)

--- @param opts { args: string[], title: string, danger: boolean|nil, legend: table[]|nil, width: number|nil, height: number|nil, explicit_width: boolean|nil, env: table<string,string>|nil, on_exit: fun(code: integer, tail: string[])|nil }
--- @return PopupFloat|nil nil when popup.nvim is too old (the user was told why)
--- @return OpenTUITerm|nil
function M.open(opts)
  local ok, why = M.popup_check()
  if not ok then
    vim.notify("opentui: cannot open the window. " .. why, vim.log.levels.ERROR)
    return nil
  end
  local float = require "popup.float"
  local geometry = require "popup.geometry"
  local legend = require "popup.legend"
  local cfg = require("opentui.config").get()
  local entries = opts.legend
  local title = " " .. opts.title .. " "
  local drop = nil
  -- The size the window wants: the opening size until `ctl.resize` changes it (in cells).
  local want_w, want_h = opts.width, opts.height
  -- An explicit width (the spec's `width`) wins: the legend is trimmed to it instead of widening the window.
  local fixed_w = opts.explicit_width == true
  --- Window rectangle for the current legend: wide enough for the whole legend when the screen
  --- allows (auto width only), never wider than the screen.
  local function rect()
    local r = geometry.fractional(geometry.env(), want_w or cfg.float.width, want_h or cfg.float.height)
    if entries and not fixed_w then
      local _, legend_w = legend.footer(entries, legend_hl)
      if r.width < legend_w + 2 then
        r.width = math.min(legend_w + 2, vim.o.columns - 2)
        r.col = math.max(0, math.floor((vim.o.columns - r.width - 2) / 2))
      end
    end
    return r
  end
  local is_danger = opts.danger == true
  local function title_group(d)
    return d and "OpenTUITitleDanger" or "OpenTUITitle"
  end
  local r0 = rect()
  -- Hosted lists already resolve and subscribe when they mount. Standalone commands
  -- (including apps that publish their first legend later) have no host session.
  local standalone = not (opts.env and opts.env.OPENTUI_NVIM_SESSION)
  local theme = require "opentui.theme"
  if standalone then
    theme.resolve()
  end
  local chunks = entries and M.trim(entries, r0.width, drop) or nil
  local f = float.open {
    rect = r0,
    title = title,
    footer = chunks,
    footer_pos = "center",
    filetype = "opentui",
    zindex = 60,
    wo = { winfixbuf = true },
    -- A confirm that destroys something is titled in the danger colour, as popup.confirm does.
    -- Any other title is drawn in OpenTUITitle: PopupTitle with the contrast guard applied.
    winhl = require("popup.highlights").WINHL .. ",FloatTitle:" .. title_group(is_danger),
  }
  --- Re-lay-out the window and its footer for the current legend and screen size.
  local function refresh()
    if not float.is_open(f) then
      return
    end
    local r = rect()
    float.configure(f, r, title, entries and M.trim(entries, r.width, drop) or nil, { footer_pos = "center" })
  end
  local legend_file = vim.fn.tempname()
  local unsubscribe
  local feed = require "opentui.legend_feed"
  local stop_feed = feed.watch(legend_file, function(published)
    entries = published
    refresh()
  end)
  local job_opts = {
    env = M.job_env(opts.env, vim.o.termguicolors, legend_file),
    term = true,
    on_exit = function(_, code)
      vim.schedule(function()
        if unsubscribe then
          unsubscribe()
        end
        stop_feed()
        vim.fn.delete(legend_file)
        -- What the process printed last, before the window and its buffer go: shown when it died.
        local tail = {}
        if vim.api.nvim_buf_is_valid(f.buf) then
          for _, l in ipairs(vim.api.nvim_buf_get_lines(f.buf, 0, -1, false)) do
            if vim.trim(l) ~= "" then
              tail[#tail + 1] = l
            end
          end
          tail = vim.list_slice(tail, math.max(1, #tail - 7))
        end
        float.close(f)
        if opts.on_exit then
          opts.on_exit(code, tail)
        end
      end)
    end,
  }
  local job = vim.fn.jobstart(vim.list_extend({ require("opentui.build").bin() }, opts.args), job_opts)
  if job <= 0 then
    float.close(f)
    vim.notify(
      ("opentui: could not start %s (jobstart returned %d)"):format(require("opentui.build").bin(), job),
      vim.log.levels.ERROR
    )
    return nil
  end
  if standalone then
    unsubscribe = theme.subscribe(theme.resolve)
  end
  float.on_resize(f, refresh)
  vim.cmd "startinsert"
  local ctl = {
    float = f,
    job = job,
    set_legend = function(items, new_drop)
      entries = {}
      for i, it in ipairs(items) do
        entries[i] = { it.key or it[1], it.desc or it[2] }
      end
      drop = new_drop
      refresh()
    end,
    set_title = function(text, danger_now)
      if text ~= nil then
        title = " " .. text .. " "
      end
      if danger_now ~= nil and (danger_now == true) ~= (is_danger == true) then
        is_danger = danger_now == true
        if float.is_open(f) then
          -- the title group is part of the window's winhighlight: swap it, keep the rest
          local wh = vim.wo[f.win].winhighlight:gsub("FloatTitle:%w+", "FloatTitle:" .. title_group(is_danger))
          vim.wo[f.win].winhighlight = wh
        end
      end
      refresh()
    end,
    --- Ask for another inner size in cells (the caller has clamped it to the screen).
    resize = function(width, height)
      want_w, want_h = width, height
      refresh()
    end,
    size = function()
      if not float.is_open(f) then
        return 80, 24
      end
      return vim.api.nvim_win_get_width(f.win), vim.api.nvim_win_get_height(f.win)
    end,
    stop = function()
      pcall(vim.fn.jobstop, job)
    end,
    close_float = function()
      float.close(f)
    end,
  }
  return f, ctl
end

return M
