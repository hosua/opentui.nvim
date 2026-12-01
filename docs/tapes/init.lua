-- Hermetic init for the README tapes: this plugin, popup.nvim and plenary only.
local root = vim.env.OPENTUI_ROOT
vim.opt.runtimepath:prepend(root)
dofile(root .. "/tests/deps.lua").setup(root)
vim.o.termguicolors = true
vim.o.laststatus = 0
vim.o.cmdheight = 1
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
