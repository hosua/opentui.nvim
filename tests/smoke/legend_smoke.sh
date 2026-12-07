#!/usr/bin/env bash
# A running app changes the key legend in its float's footer through $OPENTUI_NVIM_LEGEND.
# Also runs with 'termguicolors' off, where jobstart used to get env = {} (E475).
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "legend smoke: bin/opentui-nvim is not built (run make build), skipping"
  exit 0
fi
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = false
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
LUA

smoke_start 120 30 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
smoke_keys ":lua require('opentui')._open({'run', '$root/ts/test/fixtures/legend_app.ts'}, { title = 'legend demo' })" Enter
sleep 1
smoke_expect 'legend demo'
smoke_expect 'a first mode'
smoke_reject 'E475'
smoke_reject 'E[0-9]+:'
sleep 4
smoke_expect 'z second mode  esc back'
smoke_reject 'a first mode'
smoke_stop
smoke_rmdir "$tmp"
echo "legend smoke: ok"
