--- Pure: build the argument list after the binary name.
---
---   argv("md view", { file = "a.md", title = "A", ["no-legend"] = true })
---     --> { "md", "view", "--file=a.md", "--title=A", "--no-legend" }
---
--- Flag values: a string or number becomes `--name=value`, `true` becomes `--name`,
--- `false`/nil is dropped, a list repeats the flag. `flags._` is a list of positionals
--- placed right after the subcommand, `flags["--"]` is a list handed to the app after `--`.
--- Flags are sorted by name so the result is stable.
local M = {}

--- @param subcmd string|string[] "run", "md view" or { "md", "view" }
--- @param flags table|nil
--- @return string[]
function M.argv(subcmd, flags)
  flags = flags or {}
  local out = type(subcmd) == "table" and vim.deepcopy(subcmd) or vim.split(subcmd, "%s+", { trimempty = true })
  for _, p in ipairs(flags._ or {}) do
    out[#out + 1] = tostring(p)
  end
  local names = {}
  for name in pairs(flags) do
    if name ~= "_" and name ~= "--" then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local v = flags[name]
    local items = vim.islist(v) and v or { v }
    for _, item in ipairs(items) do
      if item == true then
        out[#out + 1] = "--" .. name
      elseif type(item) == "string" or type(item) == "number" then
        out[#out + 1] = ("--%s=%s"):format(name, tostring(item))
      end
    end
  end
  local rest = flags["--"]
  if rest and #rest > 0 then
    out[#out + 1] = "--"
    for _, a in ipairs(rest) do
      out[#out + 1] = tostring(a)
    end
  end
  return out
end

return M
