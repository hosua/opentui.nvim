--- Config: defaults, validation, and the resolved table the rest of the
--- plugin reads. The defaults table below IS the README's config section;
--- keep the two identical.
local M = {}

--- @class OpenTUIConfig
M.defaults = {
  -- Path of the compiled binary. nil = <plugin>/bin/opentui-nvim.
  bin = nil,
  -- Rebuild (make build) when the binary is missing or older than the TS sources.
  auto_build = true,
  notify = true,
  -- Size of the floating terminal, as a share of the editor (<= 1) or in cells.
  float = { width = 0.92, height = 0.92 },
  -- Windows drawn from Lua specs (opentui.ui).
  ui = {
    -- Smallest contrast ratio of text, key and description colours against the window
    -- background; below it they are blended toward the text colour. 0 turns the guard off.
    min_contrast = 4.5,
  },
  -- Takeover of Neovim's messages and command line (design/docs/11-messages.md). Off until turned on.
  messages = {
    enabled = false,
    -- false keeps the user's 'cmdheight'; true lets Neovim set it to 0 while attached.
    set_cmdheight = false,
    -- Milliseconds a one-line message and a warn toast stay. 0 keeps a one-line message until cleared.
    timeout_ms = 4000,
  },
  -- How every legend is drawn, by both renderers (the Lua floats and the TUI). These are the house
  -- style as defaults, not hard-coded rules. The key and description colours stay the highlight
  -- groups PopupKey and PopupFooter (OpenTUILegendKey / OpenTUILegendDesc): relink them to restyle.
  legend = {
    -- "bottom": in the bottom border. "top": in the top border, after the title. "none": no legend.
    position = "bottom",
    -- Between two entries.
    separator = "  ",
    -- Keys as icons (⏎ ␣ ⇥ ⌫) instead of names (Enter Space Tab BS).
    icons = true,
  },
  -- Level glyphs of ui.notice, ui.toast and ui.confirm (`level = "warn"` and `"danger"`). A user
  -- without a wide-glyph font changes them; "" draws none.
  icons = {
    warn = "⚠",
    danger = "✖",
    info = "",
    ok = "",
  },
}

M.LEGEND_POSITIONS = { "bottom", "top", "none" }

local resolved

--- Collect "a.b.c" paths present in `user` but absent from `defaults`, so a
--- typo in the user's opts is reported instead of silently ignored.
local function unknown_keys(user, defaults, prefix, out)
  for k, v in pairs(user) do
    local path = prefix .. tostring(k)
    if defaults[k] == nil and not (k == "bin" and defaults.bin == nil) then
      out[#out + 1] = path
    elseif type(v) == "table" and type(defaults[k]) == "table" and not vim.islist(defaults[k]) then
      unknown_keys(v, defaults[k], path .. ".", out)
    end
  end
  return out
end

--- Raise with the field path when a `legend` or `icons` value is of the wrong type. Pure.
--- @param opts table
function M.validate(opts)
  local function fail(path, msg)
    error(("%s: %s"):format(path, msg), 0)
  end
  local legend = opts.legend
  if legend ~= nil then
    if type(legend) ~= "table" then
      fail("legend", "expected a table, got " .. type(legend))
    end
    for k in pairs(legend) do
      if M.defaults.legend[k] == nil then
        fail("legend." .. tostring(k), "unknown field")
      end
    end
    if legend.position ~= nil and not vim.tbl_contains(M.LEGEND_POSITIONS, legend.position) then
      fail("legend.position", ('expected "bottom", "top" or "none", got %s'):format(vim.inspect(legend.position)))
    end
    if legend.separator ~= nil and (type(legend.separator) ~= "string" or legend.separator:find "\n") then
      fail("legend.separator", "expected a one-line string, got " .. vim.inspect(legend.separator))
    end
    if legend.icons ~= nil and type(legend.icons) ~= "boolean" then
      fail("legend.icons", "expected boolean, got " .. type(legend.icons))
    end
  end
  local icons = opts.icons
  if icons ~= nil then
    if type(icons) ~= "table" then
      fail("icons", "expected a table, got " .. type(icons))
    end
    for k, v in pairs(icons) do
      if M.defaults.icons[k] == nil then
        fail("icons." .. tostring(k), "unknown field")
      end
      if type(v) ~= "string" or v:find "\n" then
        fail("icons." .. tostring(k), "expected a one-line string, got " .. vim.inspect(v))
      end
    end
  end
end

--- @param opts table|nil
--- @return OpenTUIConfig cfg, string[] unknown
function M.resolve(opts)
  opts = opts or {}
  M.validate(opts)
  local unknown = unknown_keys(opts, M.defaults, "", {})
  resolved = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts)
  if #unknown > 0 then
    vim.notify("opentui: unknown config key(s): " .. table.concat(unknown, ", "), vim.log.levels.WARN)
  end
  return resolved, unknown
end

--- @return OpenTUIConfig
function M.get()
  return resolved or M.resolve()
end

return M
