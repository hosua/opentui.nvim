#!/usr/bin/env bash
# :OpenTUI md in a real nvim: the markdown viewer opens in a popup.nvim float with the
# centered title and the key legend in the bottom border, j/G/search move the document, and
# q closes the float. Plain `nvim` against a throwaway XDG tree. Needs the built binary and
# tmux; skipped with a message when the binary is not built.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "md smoke: bin/opentui-nvim is not built (run make build), skipping"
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

smoke_start 120 40 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
smoke_keys ":OpenTUI md $root/ts/test/fixtures/doc.md" Enter
sleep 1.5
smoke_expect 'doc\.md'
smoke_expect 'Fixture document'
smoke_expect 'j/k move  gg/G/Home/End end'
smoke_expect '/ find  n/N next  q/Esc quit'
smoke_reject 'E[0-9]+:'
smoke_keys G
smoke_expect 'Paragraph 30'
smoke_keys g g
smoke_keys / n e e d l e Enter
smoke_expect 'needle, consectetur'
smoke_keys q
sleep 0.5
smoke_reject 'Fixture document'
smoke_reject 'E[0-9]+:'
smoke_stop
smoke_rmdir "$tmp"
echo "md smoke: ok"
