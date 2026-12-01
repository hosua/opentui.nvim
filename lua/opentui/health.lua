--- :checkhealth opentui
local M = {}

function M.check()
  local h = vim.health
  h.start "opentui"
  if vim.fn.has "nvim-0.11" == 1 then
    h.ok("Neovim " .. tostring(vim.version()))
  else
    h.error "Neovim >= 0.11 is required"
  end
  local popup_ok, popup_why = require("opentui.term").popup_check()
  if popup_ok then
    h.ok "popup.nvim found (has legend.footer)"
  else
    h.error(popup_why, { "update it: `:Lazy update popup.nvim`, or `git pull` in its checkout" })
  end
  if pcall(require, "plenary.job") then
    h.ok "plenary.nvim found"
  else
    h.error("plenary.nvim is missing", { "add it to the plugin's lazy `dependencies`" })
  end
  -- Which copy is loaded matters when a dev checkout and a lazy clone coexist.
  local src = debug.getinfo(require("opentui").setup, "S").source:gsub("^@", "")
  h.info("loaded from " .. vim.fn.fnamemodify(src, ":~"))

  h.start "opentui: bun and binary"
  local opentui = require "opentui"
  local build = require "opentui.build"
  if vim.fn.executable "bun" == 1 then
    local v = vim.trim(vim.fn.system { "bun", "--version" })
    h.ok("bun " .. v)
  else
    h.warn("bun is not on PATH", { "needed to build the binary: https://bun.sh" })
  end
  local bin = opentui.bin()
  if vim.fn.executable(bin) == 0 then
    h.error("binary missing: " .. bin, { "run :OpenTUI build (or `make build` in the plugin directory)" })
    return
  end
  h.ok("binary " .. vim.fn.fnamemodify(bin, ":~"))
  local why = build.reason()
  if why then
    h.warn(why, { "run :OpenTUI build" })
  else
    h.ok "binary is newer than its sources"
  end
  local ver, err = opentui.run(opentui.argv "version")
  if ver then
    h.ok(vim.trim(ver))
  else
    h.error("`version` failed: " .. (err or "?"))
    return
  end

  h.start "opentui: bundled modules"
  local out, merr = opentui.run(opentui.argv("modules", { json = true }), { timeout = 60000 })
  if not out then
    return h.error("`modules` failed: " .. (merr or "?"))
  end
  local ok, results = pcall(vim.json.decode, out)
  if not ok then
    return h.error "`modules` printed something that is not JSON"
  end
  local bad = 0
  for _, r in ipairs(results) do
    if not r.ok then
      bad = bad + 1
      h.error(("%s: %s"):format(r.name, r.error or "failed"))
    end
  end
  if bad == 0 then
    h.ok(("all %d modules import"):format(#results))
  end
end

return M
