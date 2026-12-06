--- Locating, checking and building the binary.
local Job = require "plenary.job"
local scan = require "plenary.scandir"

local M = {}

--- @return string
function M.plugin_root()
  return vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
end

--- @return string
function M.bin()
  local cfg = require("opentui.config").get()
  return cfg.bin and vim.fn.expand(cfg.bin) or (M.plugin_root() .. "/bin/opentui-nvim")
end

local function mtime(path)
  local st = vim.uv.fs_stat(path)
  return st and st.mtime.sec or nil
end

--- Newest mtime of everything the binary is built from.
--- @param root string|nil
--- @return integer
function M.newest_source(root)
  root = root or M.plugin_root()
  local newest = 0
  local files = scan.scan_dir(root .. "/ts", {
    search_pattern = function(p)
      return not p:find("/node_modules/", 1, true) and not p:find("/test/", 1, true)
    end,
    depth = 4,
  })
  for _, f in ipairs(files) do
    newest = math.max(newest, mtime(f) or 0)
  end
  return newest
end

--- Why the binary must be (re)built, or nil when it is fine. Pure given the two times.
--- @param bin_mtime integer|nil
--- @param newest_src integer
--- @return string|nil
function M.stale_reason(bin_mtime, newest_src)
  if not bin_mtime then
    return "the binary is not built yet"
  end
  if newest_src > bin_mtime then
    return "the TypeScript sources are newer than the binary"
  end
end

--- @return string|nil
function M.reason()
  local cfg = require("opentui.config").get()
  if cfg.bin then
    -- A custom binary is the user's to manage.
    return mtime(M.bin()) and nil or ("the binary " .. M.bin() .. " does not exist")
  end
  return M.stale_reason(mtime(M.bin()), M.newest_source())
end

--- Build with `make build`. `cb(ok, output)` runs on the main loop.
--- @param cb fun(ok: boolean, output: string)|nil
--- @param why string|nil shown to the user so the wait has a reason
function M.build(cb, why)
  local cfg = require("opentui.config").get()
  if vim.fn.executable "bun" == 0 then
    local msg = "opentui: bun is not on your PATH, so the binary cannot be built (install it from https://bun.sh)"
    vim.notify(msg, vim.log.levels.ERROR)
    if cb then
      cb(false, msg)
    end
    return
  end
  if cfg.notify then
    vim.notify("opentui: building the binary" .. (why and (" (" .. why .. ")") or "") .. " ...", vim.log.levels.INFO)
  end
  local lines = {}
  Job:new({
    command = "make",
    args = { "build" },
    cwd = M.plugin_root(),
    on_stdout = function(_, l)
      lines[#lines + 1] = l
    end,
    on_stderr = function(_, l)
      lines[#lines + 1] = l
    end,
    on_exit = function(_, code)
      vim.schedule(function()
        local out = table.concat(lines, "\n")
        if code == 0 then
          if cfg.notify then
            vim.notify("opentui: built " .. M.bin(), vim.log.levels.INFO)
          end
        else
          vim.notify(
            ("opentui: `make build` failed (exit %d) in %s\n%s"):format(code, M.plugin_root(), out),
            vim.log.levels.ERROR
          )
        end
        if cb then
          cb(code == 0, out)
        end
      end)
    end,
  }):start()
end

--- Make sure a fresh binary exists, building when needed.
--- `cb(ok, why)`: `ok` says whether a binary can run; `why` is the reason when it cannot (the build
--- output, or "<reason>. Run :OpenTUI build"), and for a stale binary that still runs, why it is stale.
--- A fresh binary calls back with `(true)`.
--- @param cb fun(ok: boolean, why: string|nil)
function M.ensure(cb)
  local cfg = require("opentui.config").get()
  local why = M.reason()
  if not why then
    return cb(true)
  end
  if not cfg.auto_build or cfg.bin then
    if mtime(M.bin()) then
      return cb(true, why) -- stale but usable
    end
    local msg = ("%s. Run :OpenTUI build"):format(why)
    vim.notify(("opentui: %s"):format(msg), vim.log.levels.ERROR)
    return cb(false, msg)
  end
  M.build(function(ok, out)
    if ok then
      return cb(true)
    end
    cb(false, out ~= "" and out or why)
  end, why)
end

return M
