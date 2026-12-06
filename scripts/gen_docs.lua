--- The API docs generator.
---
---   nvim --headless -u NONE -l scripts/gen_docs.lua write [--dir=docs/api]   rewrite every `output` block and index.json
---   nvim --headless -u NONE -l scripts/gen_docs.lua check [--dir=docs/api]   exit 1 when anything is stale or missing
---
--- Run through `make docs` and `make docs-check`. Every example runs against the real code and the
--- real binary (bin/opentui-nvim): Lua examples open their window through the fake host and the
--- host draws the spec it got; tsx examples go through `opentui-nvim app --script`.
-- Its own throwaway XDG tree, so a direct run sees what `make docs` sees: no user config, no saved
-- settings, and an example that writes state never touches the real one.
local xdg = vim.fn.tempname()
for name, sub in pairs {
  XDG_CONFIG_HOME = "config",
  XDG_DATA_HOME = "data",
  XDG_STATE_HOME = "state",
  XDG_CACHE_HOME = "cache",
} do
  vim.fn.mkdir(xdg .. "/" .. sub, "p")
  vim.uv.os_setenv(name, xdg .. "/" .. sub)
end
local function cleanup()
  vim.fn.delete(xdg, "rf")
end

local this = debug.getinfo(1, "S").source:gsub("^@", "")
local root = vim.fn.fnamemodify(this, ":p:h:h")
vim.opt.runtimepath:prepend(root)
package.path = root .. "/tests/?.lua;" .. root .. "/scripts/?.lua;" .. package.path
require("deps").setup(root)

local lib = require "docs_lib"

local mode, dir = nil, root .. "/docs/api"
for _, a in ipairs(arg or {}) do
  local d = a:match "^%-%-dir=(.+)$"
  if d then
    dir = vim.fn.fnamemodify(d, ":p"):gsub("/$", "")
  elseif a == "write" or a == "check" then
    mode = a
  end
end
if not mode then
  io.stderr:write "usage: gen_docs.lua write|check [--dir=docs/api]\n"
  cleanup()
  os.exit(2)
end

local function die(lines)
  for _, l in ipairs(lines) do
    io.stderr:write(l .. "\n")
  end
  cleanup()
  os.exit(1)
end

local bin = root .. "/bin/opentui-nvim"
if vim.fn.executable(bin) == 0 then
  die { "docs: " .. bin .. " is missing (run `make build`)" }
end

local env = {
  bin = bin,
  fake = require "fake_host",
  ui = require "opentui.ui",
  rpc = require "opentui.rpc",
  config = require "opentui.config",
  choose = require("opentui.ui").choose,
}

local problems = {}
local stale = {}
local texts = {}
for _, f in ipairs(lib.pages(dir)) do
  local path = dir .. "/" .. f
  local old = lib.read(path)
  local new, failures = lib.fill(f, old, env)
  vim.list_extend(problems, failures)
  -- the shape is judged with the outputs in place: a missing output is "stale", not a shape error
  for _, p in ipairs(lib.check_shape(new)) do
    problems[#problems + 1] = f .. ": " .. p
  end
  texts[f] = new
  if new ~= old then
    stale[#stale + 1] = f
  end
end
-- every public item has a page
vim.list_extend(problems, lib.coverage(lib.surface(root), dir))
local index, index_problems = lib.index(dir)
vim.list_extend(problems, index_problems)
local index_path = dir .. "/index.json"
local index_old = vim.uv.fs_stat(index_path) and lib.read(index_path) or nil
if index ~= index_old then
  stale[#stale + 1] = "index.json"
end

if mode == "check" then
  local out = problems
  for _, f in ipairs(stale) do
    out[#out + 1] = f .. " is stale: run `make docs`"
  end
  if #out > 0 then
    die(out)
  end
  print(("docs: %d pages, outputs and index.json are current"):format(#lib.pages(dir)))
  cleanup()
  return
end

if #problems > 0 then
  die(problems)
end
for _, f in ipairs(stale) do
  if f ~= "index.json" then
    lib.write(dir .. "/" .. f, texts[f])
  end
end
lib.write(index_path, index)
print(("docs: %d pages, %d rewritten"):format(#lib.pages(dir), #stale))
cleanup()
