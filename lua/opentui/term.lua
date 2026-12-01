--- The binary's UI commands in a floating terminal. The float, its geometry and the key
--- legend all come from popup.nvim; this only starts the job in the float's buffer.
local M = {}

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

--- Footer chunks for `entries` that fit in `width` cells (the window's inner width). Entries are
--- dropped from the end until the line fits, except the last one (the quit/close key), which is
--- always kept. popup.hints.chunks does the dropping and the highlighting. Pure given popup.nvim.
--- @param entries table[] { key, desc } pairs
--- @param width integer
--- @return table[] chunks { text, hl }
--- @return integer used display cells of the chunks
function M.trim(entries, width)
  if #entries == 0 then
    return nil, 0
  end
  local hints = {}
  for i, e in ipairs(entries) do
    hints[i] = { e[1], e[2], keep = i == #entries or nil }
  end
  local chunks = require("popup.hints").chunks(hints, width, { key_hl = "PopupKey", action_hl = "PopupFooter" })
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

--- @param opts { args: string[], title: string, legend: table[]|nil, width: number|nil, height: number|nil, env: table<string,string>|nil, on_exit: fun(code: integer)|nil }
--- @return PopupFloat|nil nil when popup.nvim is too old (the user was told why)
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
  --- Window rectangle for the current legend: wide enough for the whole legend when the screen
  --- allows, never wider than the screen.
  local function rect()
    local r = geometry.fractional(geometry.env(), opts.width or cfg.float.width, opts.height or cfg.float.height)
    if entries then
      local _, legend_w = legend.footer(entries)
      if r.width < legend_w + 2 then
        r.width = math.min(legend_w + 2, vim.o.columns - 2)
        r.col = math.max(0, math.floor((vim.o.columns - r.width - 2) / 2))
      end
    end
    return r
  end
  local r0 = rect()
  local chunks = entries and M.trim(entries, r0.width) or nil
  local f = float.open {
    rect = r0,
    title = title,
    footer = chunks,
    footer_pos = "center",
    filetype = "opentui",
    zindex = 60,
    wo = { winfixbuf = true },
  }
  --- Re-lay-out the window and its footer for the current legend and screen size.
  local function refresh()
    if not float.is_open(f) then
      return
    end
    local r = rect()
    float.configure(f, r, title, entries and M.trim(entries, r.width) or nil, { footer_pos = "center" })
  end
  local legend_file = vim.fn.tempname()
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
        stop_feed()
        vim.fn.delete(legend_file)
        float.close(f)
        if opts.on_exit then
          opts.on_exit(code)
        end
      end)
    end,
  }
  vim.fn.jobstart(vim.list_extend({ require("opentui.build").bin() }, opts.args), job_opts)
  float.on_resize(f, refresh)
  vim.cmd "startinsert"
  return f
end

return M
