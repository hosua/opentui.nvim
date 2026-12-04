--- `ui.toast` and `ui.notice`: messages that need no host process, so they are thin wrappers over
--- popup.nvim's `float.toast` (goes by on its own) and `float.note` (stays until you move).
--- The level picks the border colour by meaning: ok, info, warn, error.
local M = {}

local LEVELS = { ok = "PopupOk", info = "PopupInfo", warn = "PopupWarn", error = "PopupError" }

M.TOAST_MS = 2500

local function fail(path, msg)
  error(("%s: %s"):format(path, msg), 3)
end

--- @param lines string|string[]
--- @return string[]
local function lines_of(lines)
  if type(lines) == "string" then
    lines = vim.split(lines, "\n", { plain = true })
  end
  if type(lines) ~= "table" or (next(lines) ~= nil and not vim.islist(lines)) or #lines == 0 then
    fail("lines", "expected a string or a non-empty list of strings, got " .. vim.inspect(lines))
  end
  for i, l in ipairs(lines) do
    if type(l) ~= "string" then
      fail(("lines[%d]"):format(i), "expected string, got " .. type(l))
    end
  end
  return lines
end

--- @param opts table|nil
--- @param allowed table<string, boolean>
--- @return string group the highlight group of the level
local function level_group(opts, allowed)
  if opts == nil then
    return LEVELS.info
  end
  if type(opts) ~= "table" then
    fail("opts", "expected a table, got " .. type(opts))
  end
  for k in pairs(opts) do
    if not allowed[k] then
      fail("opts." .. tostring(k), "unknown field")
    end
  end
  if opts.level == nil then
    return LEVELS.info
  end
  local group = LEVELS[opts.level]
  if not group then
    fail("opts.level", ('expected "ok", "info", "warn" or "error", got %s'):format(vim.inspect(opts.level)))
  end
  return group
end

--- @param lines string|string[]
--- @param opts { level: string|nil, timeout_ms: integer|nil, position: "center"|"bottom_right"|nil }|nil
--- @return { win: integer, close: fun(), is_open: fun(): boolean }
function M.toast(lines, opts)
  lines = lines_of(lines)
  local group = level_group(opts, { level = true, timeout_ms = true, position = true })
  opts = opts or {}
  if opts.timeout_ms ~= nil and (type(opts.timeout_ms) ~= "number" or opts.timeout_ms <= 0) then
    fail("opts.timeout_ms", "expected a number > 0, got " .. vim.inspect(opts.timeout_ms))
  end
  local win = require("popup.float").toast(lines, {
    timeout_ms = opts.timeout_ms or M.TOAST_MS,
    position = opts.position,
    winhl = "NormalFloat:PopupNormal,FloatBorder:" .. group,
  })
  return {
    win = win,
    is_open = function()
      return vim.api.nvim_win_is_valid(win)
    end,
    close = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end,
  }
end

--- @param lines string|string[]
--- @param opts { level: string|nil, title: string|nil, wait: boolean|nil }|nil
--- @return table handle `{ win, buf, close, is_open }`; with `wait` it is the popup.confirm float
function M.notice(lines, opts)
  lines = lines_of(lines)
  local group = level_group(opts, { level = true, title = true, wait = true })
  opts = opts or {}
  if opts.wait then
    -- A message that must be read: one choice, answered with ⏎, titled in the level's colour.
    local chunks = vim.tbl_map(function(l)
      return { { "  " .. l, nil } }
    end, lines)
    local f = require("popup.confirm").open {
      title = opts.title or "Notice",
      danger = group == LEVELS.error,
      lines = chunks,
      choices = { { key = "o", label = "ok" } },
      menu = true,
      on_choice = function() end,
    }
    return {
      win = f.win,
      buf = f.buf,
      is_open = function()
        return vim.api.nvim_win_is_valid(f.win)
      end,
      close = function()
        require("popup.float").close(f)
      end,
    }
  end
  local buf, win = require("popup.float").note(lines, {
    winhl = "NormalFloat:PopupNormal,FloatBorder:" .. group,
  })
  return {
    win = win,
    buf = buf,
    is_open = function()
      return vim.api.nvim_win_is_valid(win)
    end,
    close = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end,
  }
end

return M
