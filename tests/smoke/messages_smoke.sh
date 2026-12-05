#!/usr/bin/env bash
# The message takeover in a real TUI: an error is drawn as a modal at the bottom, any key closes it and
# is acted on, the command line is drawn, a prompt float shows and does not take the keys.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim" "$tmp/d" "$tmp/s"
printf 'one\ntwo\nthree\n' > "$tmp/a.txt"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false, messages = { enabled = true } }
LUA
cd "$tmp"
smoke_start 100 28 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" nvim --clean -u "$tmp/c/nvim/init.lua" a.txt
rc=0
{
  smoke_keys ':foobar' Enter
  smoke_expect 'E492: Not an editor command: foobar'
  smoke_expect 'any key dismiss'
  smoke_keys j
  smoke_reject 'E492'
  smoke_keys ':'
  smoke_type 'echo 42'
  smoke_expect ':echo 42'
  smoke_keys Escape
  smoke_keys i x Escape ':confirm q' Enter
  smoke_expect 'Save changes'
  smoke_expect 'Y yes'
  smoke_keys c
  smoke_reject 'Save changes'
} || rc=$?
smoke_stop
smoke_rmdir "$tmp"
exit $rc
