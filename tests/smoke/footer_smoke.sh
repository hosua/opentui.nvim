#!/usr/bin/env bash
# The float's key legend is trimmed to the window width: on a narrow screen entries drop from
# the end, the quit key stays, and the border corners are intact. Also after a resize and after
# an app publishes a new legend.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "footer smoke: bin/opentui-nvim is not built (run make build), skipping"
  exit 0
fi
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
LUA

# The row of the window's bottom border (the one with the corners).
border() { smoke_screen | grep -E '╰.*╯' | head -1; }
check_border() { # label: corners present, quit key kept
  local line
  line=$(border)
  echo "  footer@$1: $line"
  [[ $line == *'╰'* && $line == *'╯'* ]] || { echo "  FAIL  corners missing at $1"; exit 1; }
  [[ $line == *'q/Esc quit'* ]] || { echo "  FAIL  quit key missing at $1"; exit 1; }
}

for cols in 60 80; do
  smoke_start "$cols" 30 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
  smoke_keys ":OpenTUI md $root/ts/test/fixtures/doc.md" Enter
  sleep 1.5
  smoke_expect 'Fixture document'
  check_border "$cols"
  [[ $(border) == *'j/k move'* ]] || { echo "  FAIL  first entry dropped at $cols"; exit 1; }
  smoke_reject 'E[0-9]+:'
  smoke_stop
done

# A resize re-trims: wide shows everything, narrow keeps the quit key, wide again restores it.
smoke_start 130 30 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
smoke_keys ":OpenTUI md $root/ts/test/fixtures/doc.md" Enter
sleep 1.5
check_border 130
[[ $(border) == *'1-9 count'* ]] || { echo "  FAIL  full legend missing at 130"; exit 1; }
smoke_resize 50 30
sleep 0.5
check_border "50 (resized)"
[[ $(border) != *'1-9 count'* ]] || { echo "  FAIL  not trimmed after resize"; exit 1; }
smoke_resize 130 30
sleep 0.5
[[ $(border) == *'1-9 count'* ]] || { echo "  FAIL  legend not restored after widening"; exit 1; }
smoke_stop

# A published legend is trimmed too: the app's last entry is the one that stays.
smoke_start 50 30 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
smoke_keys ":lua require('opentui')._open({'run', '$root/ts/test/fixtures/wide_legend_app.ts'}, { title = 'wide' })" Enter
sleep 2.5
line=$(border)
echo "  published@50: $line"
[[ $line == *'╰'* && $line == *'╯'* && $line == *'x close'* && $line == *'alpha one'* && $line != *'zulu'* ]] || { echo "  FAIL  published legend not trimmed"; exit 1; }
smoke_stop
smoke_rmdir "$tmp"
echo "footer smoke: ok"
