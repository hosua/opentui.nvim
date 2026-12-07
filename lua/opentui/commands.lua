--- :OpenTUI <sub> [args] dispatcher and its completion.
local M = {}

local function say(title, lines, danger)
  local chunks = vim.tbl_map(function(l)
    return { { l } }
  end, lines)
  require("popup.confirm").open {
    title = title,
    danger = danger,
    lines = chunks,
    choices = { { key = "q", label = "close" } },
    on_choice = function() end,
  }
end

--- @type table<string, fun(args: string[], bang: boolean)>
M.subcommands = {
  --- :OpenTUI build  (re)builds the binary now
  build = function()
    require("opentui.build").build()
  end,
  --- :OpenTUI modules  imports every bundled package in the binary and reports
  modules = function()
    require("opentui").ensure(function(ok)
      if not ok then
        return
      end
      require("opentui").run(require("opentui").argv("modules", { json = true }), {
        on_done = function(out, err)
          if not out then
            return say("opentui modules", vim.split(err or "the binary failed", "\n"), true)
          end
          local results = vim.json.decode(out)
          local bad = vim.tbl_filter(function(r)
            return not r.ok
          end, results)
          if #bad == 0 then
            return say("opentui modules", { ("all %d modules are in the binary"):format(#results) })
          end
          local lines = vim.tbl_map(function(r)
            return ("%s: %s"):format(r.name, r.error or "failed")
          end, bad)
          say(("opentui modules: %d of %d failed"):format(#bad, #results), lines, true)
        end,
      })
    end)
  end,
  --- :OpenTUI demo [confirm|input|form|tabs|table|tree|preview|app] [popup]  a window declared from Lua (a list by default); `popup` forces the fallback renderer
  demo = function(args)
    require("opentui.demo").open(args)
  end,
  --- :OpenTUI focus [id]  move the cursor into an app opened with `modal = false` (the latest, or the one with `id`)
  focus = function(args)
    local ok, why = require("opentui.ui").focus(args[1])
    if not ok then
      vim.notify("opentui: " .. tostring(why), vim.log.levels.WARN)
    end
  end,
  --- :OpenTUI log  show the tail of the log apps write to (stdpath("state")/opentui.log)
  log = function()
    require("opentui.theme").resolve()
    require("opentui.log").show()
  end,
  --- :OpenTUI theme dump  print the colour tokens windows are drawn with (JSON)
  theme = function(args)
    if args[1] ~= "dump" then
      return vim.notify("opentui: usage: :OpenTUI theme dump", vim.log.levels.ERROR)
    end
    print(require("opentui.theme").dump())
  end,
  --- :OpenTUI messages [on|off|status]  take over Neovim's messages and command line (off by default)
  messages = function(args)
    local sub = args[1] or "status"
    local messages = require "opentui.messages"
    if sub == "on" then
      local ok, why = messages.enable()
      if not ok then
        vim.notify("opentui: messages stay off: " .. tostring(why), vim.log.levels.WARN)
      end
    elseif sub == "off" then
      messages.disable()
    elseif sub == "status" then
      print("opentui messages: " .. messages.status())
    else
      vim.notify("opentui: usage: :OpenTUI messages on|off|status", vim.log.levels.ERROR)
    end
  end,
  --- :OpenTUI settings [reset]  the eight toggles in a form (saved as you change them); `reset` deletes the saved file
  settings = function(args)
    local sub = args[1]
    if sub == nil or sub == "" then
      return require("opentui.settings_ui").open()
    end
    if sub == "reset" then
      require("opentui.settings").reset()
      return vim.notify(
        "opentui: settings reset (" .. require("opentui.settings").path() .. " removed)",
        vim.log.levels.INFO
      )
    end
    vim.notify("opentui: usage: :OpenTUI settings [reset]", vim.log.levels.ERROR)
  end,
  --- :OpenTUI md <file>  view a markdown file in a float
  md = function(args)
    local file = args[1]
    if not file or file == "" then
      return vim.notify("opentui: :OpenTUI md needs a file", vim.log.levels.ERROR)
    end
    file = vim.fn.fnamemodify(vim.fn.expand(file), ":p")
    if vim.fn.filereadable(file) == 0 then
      return vim.notify("opentui: cannot read " .. file, vim.log.levels.ERROR)
    end
    local opentui = require "opentui"
    opentui._open(opentui.argv("md view", { file = file }), { title = vim.fn.fnamemodify(file, ":t") })
  end,
}

--- @type table<string, string[]> second words per subcommand, for completion
M.args = {
  demo = { "confirm", "input", "form", "tabs", "table", "tree", "preview", "app", "popup" },
  theme = { "dump" },
  messages = { "on", "off", "status" },
  settings = { "reset" },
}

--- @param fargs string[]
--- @param bang boolean
function M.dispatch(fargs, bang)
  local sub = fargs[1]
  local fn = sub and M.subcommands[sub]
  if not fn then
    local names = vim.tbl_keys(M.subcommands)
    table.sort(names)
    vim.notify(
      ("opentui: unknown subcommand %q (have: %s)"):format(tostring(sub), table.concat(names, ", ")),
      vim.log.levels.ERROR
    )
    return
  end
  fn(vim.list_slice(fargs, 2), bang)
end

--- @return string[]
function M.complete(arglead, cmdline, _)
  local words = vim.split(cmdline, "%s+")
  if #words > 2 then
    if words[2] == "md" then
      return vim.fn.getcompletion(arglead, "file")
    end
    return vim.tbl_filter(function(n)
      return vim.startswith(n, arglead)
    end, M.args[words[2]] or {})
  end
  local names = vim.tbl_keys(M.subcommands)
  table.sort(names)
  return vim.tbl_filter(function(n)
    return vim.startswith(n, arglead)
  end, names)
end

return M
