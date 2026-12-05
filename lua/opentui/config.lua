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
}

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

--- @param opts table|nil
--- @return OpenTUIConfig cfg, string[] unknown
function M.resolve(opts)
  opts = opts or {}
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
