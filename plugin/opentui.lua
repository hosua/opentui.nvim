-- Defines :OpenTUI at startup without loading the plugin's Lua modules.
-- Everything heavy is required inside the callbacks, so a lazy.nvim
-- `cmd = { "OpenTUI" }` stub and this file agree on the same entry point.
if vim.g.loaded_opentui then
  return
end
vim.g.loaded_opentui = true

vim.api.nvim_create_user_command("OpenTUI", function(args)
  require("opentui.commands").dispatch(args.fargs, args.bang)
end, {
  nargs = "*",
  bang = true,
  desc = "opentui",
  complete = function(arglead, cmdline, pos)
    return require("opentui.commands").complete(arglead, cmdline, pos)
  end,
})
