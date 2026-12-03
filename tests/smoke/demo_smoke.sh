#!/usr/bin/env bash
# :OpenTUI demo in a real Neovim: the float, its title and legend (border, drawn by Neovim and
# fed over RPC), the list the host draws, and callbacks coming back as notifications. Then the
# popup.list_menu fallback (`:OpenTUI demo popup`).
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "demo smoke: bin/opentui-nvim is not built (run make build), skipping"
  exit 0
fi
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.o.cmdheight = 2
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
LUA

smoke_start 140 40 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
smoke_keys ":OpenTUI demo" Enter
sleep 2
smoke_expect 'OpenTUI demo'
smoke_expect '▾ Targets'
smoke_expect 'working tree'
smoke_expect '▸ Archived'
smoke_expect '<leader>gd'
smoke_expect 'j/k move'
smoke_expect 'q close'
smoke_reject 'E[0-9]+:'
smoke_keys j j Enter
smoke_expect 'selected working tree \(wt\)'
smoke_keys t
smoke_expect 'action "tag" on wt'
smoke_keys Space
smoke_expect '●'
smoke_keys q
sleep 1
smoke_expect 'closed \(quit\)'
smoke_reject '▾ Targets'
# the same spec through popup.list_menu
smoke_keys ":OpenTUI demo popup" Enter
sleep 1
smoke_expect 'OpenTUI demo'
smoke_expect 'working tree'
smoke_expect 'Targets'
smoke_expect 'tag'
smoke_reject 'E[0-9]+:'
smoke_keys q
smoke_stop
smoke_rmdir "$tmp"
echo "demo smoke: ok"
