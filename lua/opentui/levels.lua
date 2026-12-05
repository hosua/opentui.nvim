--- Levels of a message or a dialog: `plain`, `info`, `warn`, `danger` (the presets), plus the older
--- `ok` (its own level, the `ok` token) and `error` (an alias of `danger`). Pure but for the icon
--- lookup, which reads `config.icons`. A colour is a theme token, never a hex.
---
---   levels.resolve("error")   --> "danger"
---   levels.icon("warn")       --> "⚠" (from `icons.warn` in the config)
local M = {}

--- Every value `level` takes, in the order the docs list them.
M.NAMES = { "plain", "info", "warn", "danger", "ok", "error" }

--- The theme token a level is drawn in; `plain` uses the default tokens.
local TOKENS = { info = "info", warn = "warn", danger = "danger", ok = "ok" }

--- popup.nvim's border group for a level (a toast or a notice is framed in it).
local BORDER = {
  plain = "PopupBorder",
  info = "PopupInfo",
  warn = "PopupWarn",
  danger = "PopupError",
  ok = "PopupOk",
}

--- The title group of a level: ours, so the contrast guard applies (see opentui.theme).
local TITLE = {
  plain = "OpenTUITitle",
  info = "OpenTUITitleInfo",
  warn = "OpenTUITitleWarn",
  danger = "OpenTUITitleDanger",
  ok = "OpenTUITitleOk",
}

--- The group for text of a level in a window's body (the glyph): the token's colour, guarded against
--- the page, set by opentui.theme on every resolve. Nil for `plain`.
--- @param level string|nil
--- @return string|nil group
function M.text_group(level)
  local token = TOKENS[M.resolve(level) or "plain"]
  return token and ("OpenTUIText" .. token:sub(1, 1):upper() .. token:sub(2)) or nil
end

--- @param level any
--- @return boolean
function M.valid(level)
  return vim.tbl_contains(M.NAMES, level)
end

--- The canonical level: `error` is `danger`.
--- @param level string|nil
--- @return string|nil
function M.resolve(level)
  if level == "error" then
    return "danger"
  end
  return level
end

--- Raise with the field path unless `level` is nil or one of NAMES. Returns the canonical level.
--- @param level any
--- @param path string
--- @return string|nil
function M.check(level, path)
  if level == nil then
    return nil
  end
  if not M.valid(level) then
    error(
      ('%s: expected "plain", "info", "warn", "danger", "ok" or "error", got %s'):format(path, vim.inspect(level)),
      0
    )
  end
  return M.resolve(level)
end

--- @param level string|nil canonical or alias
--- @return string|nil token
function M.token(level)
  return TOKENS[M.resolve(level) or "plain"]
end

--- @param level string|nil
--- @return string group
function M.border_group(level)
  return BORDER[M.resolve(level) or "plain"] or BORDER.plain
end

--- @param level string|nil
--- @return string group
function M.title_group(level)
  return TITLE[M.resolve(level) or "plain"] or TITLE.plain
end

--- The glyph of a level from `config.icons`, or "" (`plain` never has one).
--- @param level string|nil
--- @return string
function M.icon(level)
  level = M.resolve(level)
  if not level or level == "plain" then
    return ""
  end
  local icons = require("opentui.config").get().icons or {}
  return icons[level] or ""
end

--- A title with the level's glyph in front (`⚠ Unsaved`); the title alone for `plain` or no glyph.
--- @param title string|nil
--- @param level string|nil
--- @return string|nil
function M.titled(title, level)
  local icon = M.icon(level)
  if icon == "" then
    return title
  end
  if title == nil or title == "" then
    return icon
  end
  return icon .. " " .. title
end

return M
