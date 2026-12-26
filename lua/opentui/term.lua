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
    { "gg/G/Home/End", "end" },
    { "^d/^u/PgUp/PgDn", "half" },
    { "^f/^b", "page" },
    { "1-9", "N" },
    { "/", "find" },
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
  local style = require "opentui.legend_style"
  return style.chunks(style.entries(entries), width, {
    key_hl = legend_hl.key_hl,
    desc_hl = legend_hl.desc_hl,
    drop = drop,
  })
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

--- What to do when each job ends, by job id. Neovim (0.12.6, measured) keeps a registry reference to every
--- Lua `on_exit` callback it is given and never frees it, and a reference keeps everything the closure
--- captured alive: the whole window (spec, rows, session, float) for the rest of the editor's life, some
--- 15 KB per window. So every job gets the same module-level function, and the per-window closure lives
--- here only until the job ends.
--- @type table<integer, fun(code: integer)>
local on_exit_of = {}

--- @param job integer
--- @param code integer
local function job_exited(job, code)
  local fn = on_exit_of[job]
  on_exit_of[job] = nil
  if fn then
    fn(code)
  end
end

--- Where every window of ours sits; popup.nvim's dialogs and toasts are higher.
local ZINDEX = 60

--- Keep the cursor in a window that covers the editor: a click on what shows around it, `<C-w>w` or a
--- mapping that goes elsewhere comes straight back. Floats on top of it (a dialog, a notice) are
--- left alone, and so is `<C-\><C-n>`, the way out of a program that no longer answers.
--- @param f PopupFloat
local function hold_focus(f)
  local group = vim.api.nvim_create_augroup("opentui_hold_" .. f.win, { clear = true })
  local function below(win)
    local c = vim.api.nvim_win_get_config(win)
    return c.relative == "" or (c.zindex or 50) < ZINDEX
  end
  vim.api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      -- the window that was entered may still become a float, or f may be closing: look afterwards
      vim.schedule(function()
        if not vim.api.nvim_win_is_valid(f.win) then
          pcall(vim.api.nvim_del_augroup_by_id, group)
          return
        end
        local win = vim.api.nvim_get_current_win()
        if win ~= f.win and below(win) then
          vim.api.nvim_set_current_win(f.win)
          vim.cmd "startinsert"
        end
      end)
    end,
  })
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

--- `position` ("right", "left" or "bottom") pins the float to an edge of the editor and `size` is its
--- width or height, "full" covers the editor (see opentui.placement); `modal = false` opens it without taking the cursor.
--- @param opts { args: string[], title: string, danger: boolean|nil, level: string|nil, legend: table[]|nil, width: number|nil, height: number|nil, explicit_width: boolean|nil, position: string|nil, size: number|nil, modal: boolean|nil, env: table<string,string>|nil, on_exit: fun(code: integer, tail: string[])|nil }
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
  local cfg = require("opentui.config").get()
  local style = require "opentui.legend_style"
  local levels = require "opentui.levels"
  local entries = opts.legend
  -- A level is shown by the title's colour and glyph; `danger = true` is `level = "danger"`.
  local level = levels.resolve(opts.level) or (opts.danger and "danger" or nil)
  local base_level = level
  local title_text = opts.title
  local function titled()
    return " " .. levels.titled(title_text, level) .. " "
  end
  local title = titled()
  local drop = nil
  -- The size the window wants: the opening size until `ctl.resize` changes it (in cells).
  local want_w, want_h = opts.width, opts.height
  -- An explicit width (the spec's `width`) wins: the legend is trimmed to it instead of widening the window.
  local placement = require "opentui.placement"
  local axis = placement.axis(opts.position)
  local placed = axis ~= nil or opts.position == "full"
  local fixed_w = opts.explicit_width == true or placed
  local modal = opts.modal ~= false
  -- the size along the edge's axis, until `ctl.resize` changes it
  local placed_size = opts.size
  --- Window rectangle for the current legend: wide enough for the whole legend when the screen
  --- allows (auto width only), never wider than the screen. A window at an edge is placed instead.
  local function rect()
    if placed then
      return placement.rect(opts.position, placed_size, geometry.env())
    end
    local r = geometry.fractional(geometry.env(), want_w or cfg.float.width, want_h or cfg.float.height)
    if entries and not fixed_w and style.get().position ~= "none" then
      local legend_w = style.width(style.entries(entries))
      if style.get().position == "top" then
        legend_w = legend_w + vim.fn.strdisplaywidth(title)
      end
      if r.width < legend_w + 2 then
        r.width = math.min(legend_w + 2, vim.o.columns - 2)
        r.col = math.max(0, math.floor((vim.o.columns - r.width - 2) / 2))
      end
    end
    return r
  end
  --- What the borders hold for a window `width` wide: title, footer, per `legend.position`.
  local function borders(width)
    local styled = entries and style.entries(entries) or nil
    return style.border(title, styled, width, { key_hl = legend_hl.key_hl, desc_hl = legend_hl.desc_hl, drop = drop })
  end
  local r0 = rect()
  -- Hosted lists already resolve and subscribe when they mount. Standalone commands
  -- (including apps that publish their first legend later) have no host session.
  local standalone = not (opts.env and opts.env.OPENTUI_NVIM_SESSION)
  local theme = require "opentui.theme"
  if standalone then
    theme.resolve()
  end
  local title0, chunks = borders(r0.width)
  local f = float.open {
    rect = r0,
    title = title0,
    footer = chunks,
    footer_pos = "center",
    title_pos = require("opentui.settings").title_pos(),
    filetype = "opentui",
    -- a window that is not modal does not take the cursor: the editor stays where it was
    enter = modal,
    zindex = ZINDEX,
    wo = { winfixbuf = true },
    -- A level colours the title: danger as popup.confirm does, warn, ok and info likewise. Any other
    -- title is drawn in OpenTUITitle: PopupTitle with the contrast guard applied.
    winhl = require("popup.highlights").WINHL .. ",FloatTitle:" .. levels.title_group(level),
  }
  --- Re-lay-out the window and its footer for the current legend and screen size.
  local function refresh()
    if not float.is_open(f) then
      return
    end
    local r = rect()
    local t, foot = borders(r.width)
    float.configure(f, r, t, foot, { footer_pos = "center", title_pos = require("opentui.settings").title_pos() })
  end
  local legend_file = vim.fn.tempname()
  local unsubscribe
  local feed = require "opentui.legend_feed"
  local stop_feed = feed.watch(legend_file, function(published)
    entries = published
    refresh()
  end)
  local function exited(code)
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
  end
  local job_opts = {
    env = M.job_env(opts.env, vim.o.termguicolors, legend_file),
    term = true,
    on_exit = job_exited,
  }
  local cmd = vim.list_extend({ require("opentui.build").bin() }, opts.args)
  local job
  if modal then
    job = vim.fn.jobstart(cmd, job_opts)
  else
    -- `term = true` makes the current buffer the terminal: the float is not current, so go there for the call
    job = vim.api.nvim_buf_call(f.buf, function()
      return vim.fn.jobstart(cmd, job_opts)
    end)
  end
  if job <= 0 then
    float.close(f)
    vim.notify(
      ("opentui: could not start %s (jobstart returned %d)"):format(require("opentui.build").bin(), job),
      vim.log.levels.ERROR
    )
    return nil
  end
  on_exit_of[job] = exited
  if standalone then
    unsubscribe = theme.subscribe(theme.resolve)
  end
  float.on_resize(f, refresh)
  if modal then
    vim.cmd "startinsert"
  end
  if modal and opts.position == "full" then
    hold_focus(f)
  end
  local ctl = {
    float = f,
    job = job,
    set_legend = function(items, new_drop)
      entries = {}
      for i, it in ipairs(items) do
        entries[i] = { it.key or it[1], it.desc or it[2] }
      end
      -- the TUI's drop list is written as it publishes keys: restyle it the way the entries are
      drop = new_drop
          and vim.tbl_map(function(k)
            return style.key_text(k, style.get().icons)
          end, new_drop)
        or nil
      refresh()
    end,
    set_title = function(text, danger_now)
      if text ~= nil then
        title_text = text
      end
      if danger_now ~= nil then
        -- danger on, or back to the level the window opened with (never `danger` itself)
        local next_level = danger_now == true and "danger" or (base_level ~= "danger" and base_level or nil)
        if next_level ~= level then
          level = next_level
          if float.is_open(f) then
            -- the title group is part of the window's winhighlight: swap it, keep the rest
            local wh = vim.wo[f.win].winhighlight:gsub("FloatTitle:%w+", "FloatTitle:" .. levels.title_group(level))
            vim.wo[f.win].winhighlight = wh
          end
        end
      end
      title = titled()
      refresh()
    end,
    --- Ask for another inner size in cells (the caller has clamped it to the screen).
    resize = function(width, height)
      if axis then
        placed_size = axis == "width" and width or height
      else
        want_w, want_h = width, height
      end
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
