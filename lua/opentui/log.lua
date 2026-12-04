--- The log of OpenTUI windows: what an app writes with `log`, and what the core wants to say
--- about a window (a handler that threw, a call that was refused). One line each, appended to a
--- file under stdpath("state"); `:OpenTUI log` shows the tail. The file is rotated once past
--- `MAX_BYTES` (the old one is kept as `.1`), so it never grows without bound.
local M = {}

M.LEVELS = { "debug", "info", "warn", "error" }
M.MAX_BYTES = 512 * 1024
--- Lines `:OpenTUI log` shows.
M.TAIL = 300

--- Where the log goes. Tests point it at a temp file.
--- @type string|nil
M.file = nil

--- @return string
function M.path()
  return M.file or (vim.fn.stdpath "state" .. "/opentui.log")
end

--- @param level string
--- @return boolean
function M.valid_level(level)
  return vim.tbl_contains(M.LEVELS, level)
end

--- One log line. Pure given `time`.
--- @param level string
--- @param source string the window id, or "opentui"
--- @param message string
--- @param time integer|nil epoch seconds, default now
--- @return string
function M.format(level, source, message, time)
  -- A message with newlines stays one record: the continuation lines are indented.
  local text = tostring(message):gsub("\r?\n", "\n    ")
  return ("%s %-5s %s: %s"):format(os.date("%Y-%m-%dT%H:%M:%S", time or os.time()), level, source, text)
end

local function rotate(path)
  local st = vim.uv.fs_stat(path)
  if st and st.size > M.MAX_BYTES then
    vim.uv.fs_rename(path, path .. ".1")
  end
end

--- Append one line. Never raises: a log that cannot be written must not break a window.
--- @param level string "debug", "info", "warn" or "error"
--- @param source string
--- @param message string
--- @return boolean written
function M.write(level, source, message)
  local path = M.path()
  local ok = pcall(function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    rotate(path)
    local fh = assert(io.open(path, "a"))
    fh:write(M.format(level, source, message), "\n")
    fh:close()
  end)
  return ok
end

--- The last `n` lines of the log (default `TAIL`), oldest first. Empty when there is no log.
--- @param n integer|nil
--- @return string[]
function M.tail(n)
  n = n or M.TAIL
  local fh = io.open(M.path(), "r")
  if not fh then
    return {}
  end
  local lines = {}
  for line in fh:lines() do
    lines[#lines + 1] = line
    if #lines > n * 2 then
      lines = vim.list_slice(lines, #lines - n + 1)
    end
  end
  fh:close()
  return vim.list_slice(lines, math.max(1, #lines - n + 1))
end

--- `:OpenTUI log`: the tail of the log in a read-only float; `q` or `Esc` closes it.
--- @return table|nil float
function M.show()
  local lines = M.tail()
  if #lines == 0 then
    lines = { "(the log is empty: " .. M.path() .. ")" }
  end
  local float = require "popup.float"
  local geometry = require "popup.geometry"
  local r = geometry.fractional(geometry.env(), 0.85, 0.7)
  local f
  local function close()
    if f then
      float.close(f)
    end
  end
  f = float.open {
    rect = r,
    title = " opentui log ",
    footer = (require("opentui.term").trim({ { "q/Esc", "close" } }, r.width)),
    footer_pos = "center",
    filetype = "opentui-log",
    lines = lines,
    keys = { q = close, ["<Esc>"] = close },
    close_on_leave = true,
    wo = { wrap = false },
    winhl = require("popup.highlights").WINHL .. ",FloatTitle:OpenTUITitle",
  }
  -- the newest line is the one to read
  vim.api.nvim_win_set_cursor(f.win, { #lines, 0 })
  return f
end

return M
