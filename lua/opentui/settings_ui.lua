--- `:OpenTUI settings`: a `ui.form` with the eight toggles. A change applies at once and is saved
--- (opentui.settings). Loaded only by the command.
local settings = require "opentui.settings"

local M = {}

local LABELS = {
  legend_position = "Legend position",
  icons = "Key icons",
  contrast_guard = "Contrast guard",
  danger_confirm = "Confirm danger keys",
  centered_title = "Centred title",
  meaning_colors = "Meaning colours",
  error_modal = "Error modal",
  dialog_takeover = "Dialog takeover",
}

--- The form spec for the rules in effect. Pure but for reading them.
--- @param opts { renderer: string|nil, on_saved: fun(id: string, value: any, ok: boolean, err: string|nil)|nil }|nil
--- @return table spec
function M.spec(opts)
  opts = opts or {}
  local now = settings.get()
  local fields = {}
  for i, id in ipairs(settings.RULES) do
    if id == "legend_position" then
      fields[i] = {
        id = id,
        label = LABELS[id],
        type = "choice",
        choices = vim.deepcopy(settings.LEGEND_POSITIONS),
        value = now[id],
        hint = settings.DESCRIPTIONS[id],
      }
    else
      fields[i] = { id = id, label = LABELS[id], type = "toggle", value = now[id], hint = settings.DESCRIPTIONS[id] }
    end
  end
  return {
    id = "opentui.settings",
    title = "OpenTUI settings",
    renderer = opts.renderer or "auto",
    fields = fields,
    on_change = function(id, value)
      -- saved on the spot: the window has no Save button, and a change applies at once
      local ok, err = settings.set(id, value)
      if opts.on_saved then
        opts.on_saved(id, value, ok, err)
      end
    end,
  }
end

--- Open the window.
--- @param opts table|nil see `spec`
--- @return table handle
function M.open(opts)
  return require("opentui.ui").form(M.spec(opts))
end

return M
