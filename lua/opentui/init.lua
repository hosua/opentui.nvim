--- opentui: the shared base for every OpenTUI-based nvim plugin.
---
--- setup() is optional: every entry point resolves the config on first use.
---
---   local opentui = require "opentui"
---   require("opentui.ui").app { ... }   -- windows; `opentui.open` is deprecated
---   local md = opentui.run(opentui.argv("html2md", { file = "page.html" }))
local M = {}

--- @param opts table|nil user overrides, merged over config.defaults
function M.setup(opts)
  local cfg = require("opentui.config").resolve(opts)
  -- the message code loads only when it is asked for, and not at all while both of its toggles are off
  if cfg.messages.enabled and require("opentui.settings").takeover_wanted() then
    require("opentui.messages").setup()
  end
end

--- Pure: argument list for the binary. See opentui.argv.
M.argv = require("opentui.argv").argv

--- Path of the compiled binary.
--- @return string
function M.bin()
  return require("opentui.build").bin()
end

--- Build the binary when it is missing or stale, then call `cb(ok, why)`: `why` says what is wrong
--- when `ok` is false (and why a usable binary is stale, when it is).
--- @param cb fun(ok: boolean, why: string|nil)
function M.ensure(cb)
  require("opentui.build").ensure(cb)
end

--- Run a non-UI command (html2md, modules, version) and return its stdout.
--- Without `opts.on_done` it blocks (up to `opts.timeout` ms, default 30000) and returns
--- `stdout, nil` or `nil, error`. With `opts.on_done(stdout, err)` it returns at once.
--- @param args string[] from argv()
--- @param opts { stdin: string|nil, timeout: integer|nil, on_done: fun(stdout: string|nil, err: string|nil)|nil }|nil
--- @return string|nil stdout
--- @return string|nil err
function M.run(args, opts)
  opts = opts or {}
  local bin = M.bin()
  if vim.fn.executable(bin) == 0 then
    local err = ("the binary %s is missing (run :OpenTUI build)"):format(bin)
    if opts.on_done then
      vim.schedule(function()
        opts.on_done(nil, err)
      end)
    end
    return nil, err
  end
  local Job = require "plenary.job"
  local job = Job:new {
    command = bin,
    args = args,
    writer = opts.stdin,
    on_exit = opts.on_done and function(j, code)
      vim.schedule(function()
        if code == 0 then
          opts.on_done(table.concat(j:result(), "\n"), nil)
        else
          opts.on_done(nil, table.concat(j:stderr_result(), "\n"))
        end
      end)
    end or nil,
  }
  if opts.on_done then
    job:start()
    return nil, nil
  end
  local ok, res = pcall(job.sync, job, opts.timeout or 30000)
  if not ok then
    return nil, tostring(res)
  end
  if job.code ~= 0 then
    return nil, table.concat(job:stderr_result(), "\n")
  end
  return table.concat(res, "\n"), nil
end

--- Open a UI command in a floating terminal (building the binary first if needed). No notice.
--- Internal: `:OpenTUI md` uses it; plugins call the deprecated `open` below.
--- Commands that carry their own legend in the window border (md) get `--no-legend`.
--- @param args string[] from argv()
--- The app may replace the footer legend while it runs: see opentui.legend_feed ($OPENTUI_NVIM_LEGEND).
--- @param opts { title: string|nil, env: table<string,string>|nil, legend: table[]|nil, width: number|nil, height: number|nil, on_exit: fun(code: integer)|nil }|nil
function M._open(args, opts)
  opts = opts or {}
  require("opentui.build").ensure(function(ok)
    if not ok then
      return
    end
    local term = require "opentui.term"
    local legend = opts.legend or term.legend_for(args)
    local cmd = vim.deepcopy(args)
    if legend and args[1] == "md" then
      table.insert(cmd, #cmd + 1, "--no-legend")
    end
    term.open {
      args = cmd,
      title = opts.title or ("opentui " .. (args[1] or "")),
      legend = legend,
      env = opts.env,
      width = opts.width,
      height = opts.height,
      on_exit = function(code)
        if code ~= 0 then
          vim.notify(("opentui: `%s` exited with code %d"):format(table.concat(args, " "), code), vim.log.levels.ERROR)
        end
        if opts.on_exit then
          opts.on_exit(code)
        end
      end,
    }
  end)
end

local warned = false

--- Deprecated: use `require("opentui.ui").app{...}`. Kept for old cores' fallback paths (keymap-helper's
--- editor) and warns once per session.
--- @deprecated use ui.app
--- @param args string[] from argv()
--- @param opts table|nil see opentui._open
function M.open(args, opts)
  if not warned then
    warned = true
    vim.deprecate("opentui.open()", "require('opentui.ui').app()", "the 1.0 release", "opentui.nvim", false)
  end
  return M._open(args, opts)
end

return M
