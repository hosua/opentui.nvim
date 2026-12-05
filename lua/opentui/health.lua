--- :checkhealth opentui
local M = {}

--- Which renderer `opentui.ui` windows use right now, and what the theme bridge had to adjust.
local function renderer_section()
  local h = vim.health
  h.start "opentui: renderer"
  local build = require "opentui.build"
  local choice, why = require("opentui.ui").choose({ renderer = "auto" }, {
    bin_ok = vim.fn.executable(build.bin()) == 1,
    can_build = false,
    popup_ok = true,
  })
  if choice == "opentui" then
    h.ok "renderer: opentui (opentui.ui windows run in the OpenTUI host)"
  else
    h.warn(
      "renderer: popup (opentui.ui windows fall back to popup.list_menu: no folding, marks or search)",
      { why or "run :OpenTUI build", 'or set `renderer = "popup"` in the spec on purpose' }
    )
  end
  local ok, r = pcall(require("opentui.theme").resolve)
  if not ok then
    return h.error("theme: " .. tostring(r))
  end
  h.info(
    ("theme: %s, %d tokens"):format(
      r.transparent and "transparent background" or "opaque background",
      vim.tbl_count(r.tokens)
    )
  )
  if require("opentui.settings").min_contrast() == 0 then
    h.info "contrast: the guard is off (rules.contrast_guard = false): windows use the theme's own colours"
  elseif #r.adjusted == 0 then
    h.ok(
      ("contrast: key, desc and fg reach %.1f:1 against the background"):format(
        require("opentui.settings").min_contrast()
      )
    )
  end
  for _, a in ipairs(r.adjusted) do
    h.warn(("contrast: %s %s had %.1f:1, blended to %s (%.1f:1)"):format(a.token, a.from, a.before, a.to, a.after), {
      "set rules.contrast_guard = false (or :OpenTUI settings) to turn the guard off, or define the highlight group yourself",
    })
  end
end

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

  local settings = require "opentui.settings"
  local off = {}
  for id, v in pairs(settings.get()) do
    if v ~= settings.DEFAULTS[id] then
      off[#off + 1] = ("%s = %s"):format(id, tostring(v))
    end
  end
  table.sort(off)
  if #off == 0 then
    h.ok "rules: the eight toggles are at the house style"
  else
    h.info("rules changed from the house style: " .. table.concat(off, ", ") .. " (:OpenTUI settings)")
  end

  require("opentui.messages.health").check()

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
    renderer_section()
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
    renderer_section()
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
  renderer_section()
end

return M
