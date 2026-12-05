--- The `opentui: messages` section of :checkhealth.
local M = {}

function M.check()
  local h = vim.health
  h.start "opentui: messages"
  local messages = package.loaded["opentui.messages"]
  local pin = require("opentui.messages.model").PIN
  local v = vim.version()
  local have = ("%d.%d.%d"):format(v.major, v.minor, v.patch)
  if have == pin then
    h.ok("Neovim " .. have .. " (the version the message takeover was tested on)")
  else
    h.warn(
      ("Neovim %s: the message takeover was tested on %s"):format(have, pin),
      {
        "ext_messages is experimental and changes between versions",
        "replay design/spikes scenarios before turning it on",
      }
    )
  end
  local enabled = require("opentui.config").get().messages.enabled
  h.info(("messages.enabled = %s"):format(tostring(enabled)))
  if messages then
    if messages.attached then
      h.ok("takeover attached, detached " .. messages.detaches .. " time(s) before")
    else
      h.info("takeover off" .. (messages.refused and (": " .. messages.refused) or ""))
    end
    if messages.last_detach then
      h.warn("last detach: " .. messages.last_detach)
    end
    if messages.ui2_enabled() then
      h.warn("Neovim's built-in ui2 is enabled", { "turn it off first: two consumers draw every message twice" })
    else
      h.ok "built-in ui2 is off"
    end
    local other = messages.other_consumer()
    if other then
      h.warn(other .. " is loaded", { "two consumers draw every message twice" })
    else
      h.ok "no other ext_messages consumer found (checked noice.nvim; no API lists them)"
    end
    if not messages._has_ui() then
      h.info "no UI attached (headless): the takeover never attaches"
    end
  else
    h.info "the message code is not loaded (messages.enabled is off)"
  end
end

return M
