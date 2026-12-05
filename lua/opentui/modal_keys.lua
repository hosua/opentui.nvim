--- The `keys` table every modal kind takes (`notice`, `toast` when focusable, `confirm`, `input`,
--- `form`, `list`, `table`, `tree`, `tabs` and `app`). One validator, one wire form and one legend
--- source, so the legend and the key bindings cannot drift. Lists, tables, trees and tabs keep
--- their own validation in opentui.spec and opentui.pane (the same `normalize_key`); the kinds
--- here share this module.
---
---   keys = {
---     { key = "s", desc = "stage", action = "stage" },
---     { key = "<C-d>", desc = "discard", action = "discard", danger = true },
---   }
local specs = require "opentui.spec"
local keys = require "opentui.keys"

local u = specs.util

local M = {}

--- The kinds this module serves.
M.KINDS = { "notice", "confirm", "input", "form", "app" }

--- Validate a `keys` list and return the local copy. Raises with the field path.
--- @param list any the user's `keys`
--- @param path string field path, for errors (`keys`, `opts.keys`)
--- @param o { kind: string, taken: table<string, string>|nil } `taken`: key names the modal owns (a confirm's choices) -> what owns them
--- @return table[] keys `{ key, desc, action, priority, danger, confirm, marks }`
function M.normalize(list, path, o)
  local out = {}
  if list == nil then
    return out
  end
  u.expect_list(list, path)
  local seen = {}
  for i, k in ipairs(list) do
    local p = ("%s[%d]"):format(path, i)
    local norm = u.normalize_key(k, p, { kind = o.kind })
    if keys.CHORD_ONLY[o.kind] and not keys.chord(norm.key) then
      u.fail(
        p .. ".key",
        ("%q would be typed into the %s: use a chord such as <C-x> or <A-x>"):format(norm.key, o.kind)
      )
    end
    local name = keys.to_tui(norm.key)
    if seen[name] then
      u.fail(p .. ".key", ("duplicate key %q (first used at %s)"):format(norm.key, seen[name]))
    end
    seen[name] = p
    if o.taken and o.taken[name] then
      u.fail(p .. ".key", ("%q already answers %s"):format(norm.key, o.taken[name]))
    end
    out[i] = norm
  end
  return out
end

--- The wire form (no functions): nil for an empty list, which would cross as an empty map.
--- @param norm_keys table[]
--- @return table[]|nil
function M.wire(norm_keys)
  if not norm_keys or #norm_keys == 0 then
    return nil
  end
  local out = {}
  for i, k in ipairs(norm_keys) do
    out[i] = { key = k.key, desc = k.desc, action = k.action, priority = k.priority, danger = k.danger }
  end
  return out
end

--- The legend entries for a key list, in order: `{ key, desc }` with the key as written for the
--- legend (icons per the config). Pure given the config.
--- @param norm_keys table[]
--- @return table[]
function M.entries(norm_keys)
  local out = {}
  for _, k in ipairs(norm_keys or {}) do
    out[#out + 1] = { keys.icon(k.key), k.desc }
  end
  return out
end

--- The key a spec's `keys` entry runs for an action name, or nil.
--- @param norm_keys table[]
--- @param action string
--- @return table|nil
function M.find(norm_keys, action)
  for _, k in ipairs(norm_keys or {}) do
    if k.action == action then
      return k
    end
  end
end

return M
