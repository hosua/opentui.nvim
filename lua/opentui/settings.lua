--- The eight toggles (design/docs/07-ui-guidelines.md, "Defaults, not rules") and where they live.
---
--- A rule's value is, from the last word to the first:
---   1. the saved file `stdpath("state")/opentui/settings.json`, written by `:OpenTUI settings`
---      (only the rules the user changed there);
---   2. `setup({ rules = { … } })`;
---   3. the house style: every toggle on, `legend_position = "bottom"`.
--- `legend_position` and `icons` also have the older `setup({ legend = { position, icons } })`: it
--- overrides the rule from `setup()`, the saved file overrides both.
---
--- Reading rules for a list never loads the message code or opens a settings window. The window is `opentui.settings_ui`.
local M = {}

--- The eight toggles in the order the window lists them.
M.RULES = {
  "legend_position",
  "icons",
  "contrast_guard",
  "danger_confirm",
  "centered_title",
  "meaning_colors",
  "error_modal",
  "dialog_takeover",
}

--- Every toggle on; `legend_position` is a value (`bottom`, `top` or `none`).
M.DEFAULTS = {
  legend_position = "bottom",
  icons = true,
  contrast_guard = true,
  danger_confirm = true,
  centered_title = true,
  meaning_colors = true,
  error_modal = true,
  dialog_takeover = true,
}

M.LEGEND_POSITIONS = { "bottom", "top", "none" }

--- What each toggle does, one line, for the window and the docs.
M.DESCRIPTIONS = {
  legend_position = "Where the key legend sits: bottom border, top border or hidden",
  icons = "Key icons (⏎ ␣) instead of names (Enter Space)",
  contrast_guard = "Keep muted text at 4.5:1 (off: the theme's own colours)",
  danger_confirm = "A danger key asks before it acts",
  centered_title = "The title sits centred in the top border",
  meaning_colors = "Levels and hl tokens colour the text",
  error_modal = "Errors in a modal that waits for a key (needs messages.enabled)",
  dialog_takeover = "Built-in prompts drawn by the core (needs messages.enabled)",
}

--- @return string|nil err
local function check(id, v)
  if M.DEFAULTS[id] == nil then
    return "unknown field"
  end
  if id == "legend_position" then
    if not vim.tbl_contains(M.LEGEND_POSITIONS, v) then
      return ('expected "bottom", "top" or "none", got %s'):format(vim.inspect(v))
    end
  elseif type(v) ~= "boolean" then
    return "expected boolean, got " .. type(v)
  end
end

--- Raise with the field path when a `rules` table is not valid. Pure.
--- @param rules any
--- @param prefix string|nil default "rules"
function M.validate(rules, prefix)
  prefix = prefix or "rules"
  if type(rules) ~= "table" then
    error(("%s: expected a table, got %s"):format(prefix, type(rules)), 0)
  end
  for id, v in pairs(rules) do
    local err = check(id, v)
    if err then
      error(("%s.%s: %s"):format(prefix, tostring(id), err), 0)
    end
  end
end

--- Where the saved choices are kept.
--- @return string
function M.path()
  return vim.fs.joinpath(vim.fn.stdpath "state", "opentui", "settings.json")
end

-- ── the saved file ───────────────────────────────────────────────────────────

local saved ---@type table<string, any>|nil  nil = not read since the config changed

local function warn(msg)
  vim.notify("opentui: " .. msg, vim.log.levels.WARN)
end

--- Read the saved file. A file that is not JSON, or not an object, is ignored with a warning; a field
--- with a wrong type or an unknown name is dropped with a warning and the rest is kept.
--- @return table<string, any> saved only the rules the file holds
function M.load()
  local path = M.path()
  local fh = io.open(path, "r")
  if not fh then
    return {}
  end
  local text = fh:read "*a"
  fh:close()
  local ok, data = pcall(vim.json.decode, text)
  if not ok or type(data) ~= "table" or vim.islist(data) and #data > 0 then
    warn(("ignoring %s: it is not a JSON object (:OpenTUI settings reset removes it)"):format(path))
    return {}
  end
  local out = {}
  for id, v in pairs(data) do
    local err = check(id, v)
    if err then
      warn(("ignoring %s in %s: %s"):format(tostring(id), path, err))
    else
      out[id] = v
    end
  end
  return out
end

--- Write `data` to the saved file: a temporary file in the same directory, then a rename, so a
--- crash never leaves half a file. An empty table removes the file.
--- @param data table<string, any>
--- @return boolean ok, string|nil err
function M.write(data)
  local path = M.path()
  local function failure(err)
    return false, ("could not save the settings to %s: %s"):format(path, tostring(err))
  end
  if next(data) == nil then
    local removed, err, code = vim.uv.fs_unlink(path)
    if not removed and code ~= "ENOENT" then
      return failure(err)
    end
    return true
  end
  local dir = vim.fs.dirname(path)
  local made, why = pcall(vim.fn.mkdir, dir, "p")
  if not made then
    return failure(why)
  end
  local tmp = ("%s.%d.tmp"):format(path, vim.uv.os_getpid())
  local fh, err = io.open(tmp, "w")
  if not fh then
    return failure(err)
  end
  -- stable key order, so the file diffs the same every time
  local keys = vim.tbl_filter(function(id)
    return data[id] ~= nil
  end, M.RULES)
  local parts = {}
  for _, id in ipairs(keys) do
    parts[#parts + 1] = ("  %s: %s"):format(vim.json.encode(id), vim.json.encode(data[id]))
  end
  local wrote, werr = fh:write("{\n" .. table.concat(parts, ",\n") .. "\n}\n")
  local closed, cerr = fh:close()
  if not wrote or not closed then
    vim.uv.fs_unlink(tmp)
    return failure(werr or cerr)
  end
  local ok, rerr = vim.uv.fs_rename(tmp, path)
  if not ok then
    vim.uv.fs_unlink(tmp)
    return failure(rerr)
  end
  return true
end

local function saved_rules()
  if saved == nil then
    saved = M.load()
  end
  return saved
end

--- Forget what was read: the next `get()` reads the file again. Called when `setup()` runs.
function M.invalidate()
  saved = nil
end

-- ── the resolved rules ───────────────────────────────────────────────────────

--- The rules in effect: house style, then `setup({ rules })`, then the saved file.
--- @return table<string, any> rules a copy
local function configured()
  local out = vim.deepcopy(M.DEFAULTS)
  local cfg = require("opentui.config").get()
  for id, v in pairs(cfg.rules or {}) do
    out[id] = v
  end
  -- the older `legend` table, when the user wrote it in setup(), is a more specific way to say two of them
  local mine = require("opentui.config").user_legend()
  if mine.position ~= nil then
    out.legend_position = mine.position
  end
  if mine.icons ~= nil then
    out.icons = mine.icons
  end
  return out
end

function M.get()
  return vim.tbl_extend("force", configured(), saved_rules())
end

--- One rule.
--- @param id string
--- @return any
function M.rule(id)
  return M.get()[id]
end

--- Where the legend sits and whether its keys are icons, as the legend style reads them: the rule is the
--- default, `setup({ legend })` overrides it, the saved file overrides both. `separator` is the config's.
--- @return { position: string, icons: boolean }
function M.legend()
  local r = M.get()
  return { position = r.legend_position, icons = r.icons }
end

--- The contrast the guard enforces: `ui.min_contrast`, or 0 (no guard: the theme's own colours) when
--- `contrast_guard` is off.
--- @return number
function M.min_contrast()
  if M.rule "contrast_guard" == false then
    return 0
  end
  return require("opentui.config").get().ui.min_contrast
end

--- `title_pos` of a float: "center", or "left" when `centered_title` is off.
--- @return "center"|"left"
function M.title_pos()
  return M.rule "centered_title" == false and "left" or "center"
end

--- Whether a `danger` key asks first.
--- @return boolean
function M.asks_danger()
  return M.rule "danger_confirm" ~= false
end

--- Whether the message takeover may attach: both of its toggles off means it never does.
--- @return boolean
function M.takeover_wanted()
  local r = M.get()
  return r.error_modal ~= false or r.dialog_takeover ~= false
end

-- ── changes ──────────────────────────────────────────────────────────────────

local subscribers = {}
local next_id = 0

--- Call `fn(id, value)` after a rule changed (`set`, `reset`; `id` is nil for a reset).
--- @param fn fun(id: string|nil, value: any)
--- @return fun() unsubscribe
function M.subscribe(fn)
  next_id = next_id + 1
  local mine = next_id
  subscribers[mine] = fn
  return function()
    subscribers[mine] = nil
  end
end

--- What a change touches that is already drawn: the theme (guard, meaning colours) and the takeover.
--- Both are loaded only when they were already in use.
local function apply(id)
  if package.loaded["opentui.theme"] then
    local theme = require "opentui.theme"
    pcall(theme.resolve)
    pcall(theme.refresh)
  end
  local takeover_changed = id == nil or id == "error_modal" or id == "dialog_takeover"
  if
    package.loaded["opentui.messages"]
    or (takeover_changed and require("opentui.config").get().messages.enabled and M.takeover_wanted())
  then
    pcall(require("opentui.messages").rules_changed)
  end
  for _, fn in pairs(subscribers) do
    pcall(fn, id, M.rule(id))
  end
end

local save_warning = false

--- Change one rule now and save it. Raises with the field path on a bad value.
--- @param id string
--- @param value any
--- @return boolean ok, string|nil err the save failed (the change still applies for this session)
function M.set(id, value)
  local err = check(id, value)
  if err then
    error(("rules.%s: %s"):format(tostring(id), err), 0)
  end
  local mine = saved_rules()
  if value == configured()[id] then
    mine[id] = nil
  else
    mine[id] = value
  end
  local ok, werr = M.write(mine)
  apply(id)
  if not ok and not save_warning then
    warn(werr)
  end
  save_warning = not ok
  return ok, werr
end

--- Delete the saved file: `setup()` and the house style are back.
function M.reset()
  saved = {}
  M.write {}
  M.invalidate()
  apply(nil)
end

return M
