--- `ui.toast` and `ui.notice`: messages that need no host process, so they are thin wrappers over
--- popup.nvim's `float.toast` (goes by on its own) and `float.note` (stays until you move).
--- The level picks the border colour by meaning: ok, info, warn, error.
local M = {}

local LEVELS = { ok = "PopupOk", info = "PopupInfo", warn = "PopupWarn", error = "PopupError" }

M.TOAST_MS = 2500

--- Where a toast may go. popup.nvim places `center` and `bottom_right`; `top_right` is popup's
--- centre placement moved here, because popup.nvim has no such position.
M.POSITIONS = { "center", "top_right", "bottom_right" }

--- Open toasts of the corners, oldest first, so a second one lands under (top) or over (bottom)
--- the first instead of on it. Closed ones leave and the rest slide into the gap.
--- @type table<string, integer[]>
local stacks = { top_right = {}, bottom_right = {} }

local GAP = 0

--- Put every open toast of `position` in its corner, newest farthest from the corner.
--- @param position "top_right"|"bottom_right"
local function layout(position, leaving)
  local live = {}
  for _, w in ipairs(stacks[position]) do
    if w ~= leaving and vim.api.nvim_win_is_valid(w) then
      live[#live + 1] = w
    end
  end
  -- Only what fits on the screen stays: the oldest toasts go first (the newest is never dropped).
  local room = vim.o.lines - 3
  local function height()
    local h = 0
    for _, w in ipairs(live) do
      h = h + vim.api.nvim_win_get_config(w).height + 2 + GAP
    end
    return h
  end
  stacks[position] = live
  while #live > 1 and height() > room do
    local oldest = table.remove(live, 1)
    pcall(vim.api.nvim_win_close, oldest, true)
  end
  local used = 0
  for _, w in ipairs(live) do
    local cfg = vim.api.nvim_win_get_config(w)
    local outer_w, outer_h = cfg.width + 2, cfg.height + 2
    local row
    if position == "top_right" then
      -- under the tabline when there is one
      local tabline = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)) and 1
        or 0
      row = tabline + used
    else
      -- over the status line and the command line, as popup.nvim's own bottom_right
      row = vim.o.lines - outer_h - 2 - used
    end
    pcall(vim.api.nvim_win_set_config, w, {
      relative = "editor",
      row = math.max(0, row),
      col = math.max(0, vim.o.columns - outer_w - 1),
    })
    used = used + outer_h + GAP
  end
end

--- Join a toast to its corner's stack; it leaves when its window is gone.
--- @param win integer
--- @param position "top_right"|"bottom_right"
local function stack(win, position)
  table.insert(stacks[position], win)
  layout(position)
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function(args)
      -- at once: the closing window may still be listed, so it is named
      layout(position, tonumber(args.match))
    end,
  })
end

--- The open toasts of a corner, oldest first (for tests).
--- @param position "top_right"|"bottom_right"
--- @return integer[]
function M.stacked(position)
  layout(position)
  return vim.deepcopy(stacks[position])
end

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

--- Call `fn` once when `win` is gone, however it went (its own close, a timeout, `:only`).
--- @param win integer
--- @param fn fun()|nil
local function on_gone(win, fn)
  if not fn then
    return
  end
  local called = false
  local function once()
    if not called then
      called = true
      local ok, err = pcall(fn)
      if not ok then
        vim.schedule(function()
          vim.notify("opentui: on_close failed: " .. tostring(err), vim.log.levels.ERROR)
        end)
      end
    end
  end
  vim.api.nvim_create_autocmd("WinClosed", { pattern = tostring(win), once = true, callback = once })
end

--- @param lines string|string[]
--- @param opts { level: string|nil, timeout_ms: integer|nil, position: "center"|"top_right"|"bottom_right"|nil, close_on_activity: boolean|nil, on_close: fun()|nil }|nil
--- @return { win: integer, close: fun(), is_open: fun(): boolean }
function M.toast(lines, opts)
  lines = lines_of(lines)
  local group =
    level_group(opts, { level = true, timeout_ms = true, position = true, close_on_activity = true, on_close = true })
  opts = opts or {}
  if opts.close_on_activity ~= nil and type(opts.close_on_activity) ~= "boolean" then
    fail("opts.close_on_activity", "expected boolean, got " .. vim.inspect(opts.close_on_activity))
  end
  if opts.on_close ~= nil and type(opts.on_close) ~= "function" then
    fail("opts.on_close", "expected function, got " .. type(opts.on_close))
  end
  if opts.timeout_ms ~= nil and (type(opts.timeout_ms) ~= "number" or opts.timeout_ms <= 0) then
    fail("opts.timeout_ms", "expected a number > 0, got " .. vim.inspect(opts.timeout_ms))
  end
  if opts.position ~= nil and not vim.tbl_contains(M.POSITIONS, opts.position) then
    fail(
      "opts.position",
      ('expected "center", "top_right" or "bottom_right", got %s'):format(vim.inspect(opts.position))
    )
  end
  local win = require("popup.float").toast(lines, {
    timeout_ms = opts.timeout_ms or M.TOAST_MS,
    -- popup.nvim knows center and bottom_right; top_right starts as its centre and is moved below
    position = opts.position == "bottom_right" and "bottom_right" or nil,
    -- false: only the timeout closes it (a message that must outlive the cursor moves its own
    -- cause triggers). popup.nvim from b28266f; an older copy ignores the field.
    close_on_activity = opts.close_on_activity,
    winhl = "NormalFloat:PopupNormal,FloatBorder:" .. group,
  })
  on_gone(win, opts.on_close)
  if opts.position == "top_right" or opts.position == "bottom_right" then
    stack(win, opts.position)
  end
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
--- @param opts { level: string|nil, title: string|nil, wait: boolean|nil, on_close: fun()|nil }|nil
--- @return table handle `{ win, buf, close, is_open }`; with `wait` it is the popup.confirm float
function M.notice(lines, opts)
  lines = lines_of(lines)
  local group = level_group(opts, { level = true, title = true, wait = true, on_close = true })
  opts = opts or {}
  if opts.on_close ~= nil and type(opts.on_close) ~= "function" then
    fail("opts.on_close", "expected function, got " .. type(opts.on_close))
  end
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
    on_gone(f.win, opts.on_close)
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
  on_gone(win, opts.on_close)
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
