#!/usr/bin/env bash
# :OpenTUI demo confirm | input | form in a real Neovim: the float, its title and legend (drawn by
# Neovim from what the TUI publishes), the dialog the host draws, and the answers coming back as
# notifications. Then each popup.nvim fallback (`:OpenTUI demo <kind> popup`).
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "dialog smoke: bin/opentui-nvim is not built (run make build), skipping"
  exit 0
fi
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.o.cmdheight = 3
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
local notify = vim.notify
vim.notify = function(msg, ...)
  local fh = io.open("$tmp/say.log", "a")
  fh:write(msg, "\n")
  fh:close()
  return notify(msg, ...)
end
LUA

# What the demo callbacks said: the init file also appends every notification to a file, since the
# command line only shows the last one and an open dialog owns the keyboard.
say_expect() {
  if grep -qE -- "$1" "$tmp/say.log"; then echo "  ok    said /$1/"; return 0; fi
  echo "  FAIL  expected /$1/ in what the callbacks said:"; sed 's/^/        |/' "$tmp/say.log"; return 1
}

smoke_start 140 40 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim

echo "-- confirm"
smoke_keys ":OpenTUI demo confirm" Enter
sleep 2
smoke_expect 'Discard changes'
smoke_expect 'This cannot be undone\.'
smoke_expect 'discard'
smoke_expect 'keep'
smoke_expect 'cancel'
smoke_reject 'E[0-9]+:'
smoke_keys y
sleep 1
say_expect 'opentui demo: choice y'
smoke_reject 'Discard changes'
smoke_keys ":OpenTUI demo confirm" Enter
sleep 2
smoke_keys Enter
sleep 1
say_expect 'opentui demo: choice n'
smoke_keys ":OpenTUI demo confirm" Enter
sleep 2
smoke_keys Escape
sleep 1
say_expect 'opentui demo: choice nil'
smoke_reject 'Discard changes'

echo "-- input"
smoke_keys ":OpenTUI demo input" Enter
sleep 2
smoke_expect 'New branch'
smoke_expect 'Branch name'
smoke_expect 'feature/'
smoke_expect 'complete'
smoke_keys a Space b
sleep 1
smoke_expect 'no spaces in a branch name'
smoke_keys Enter
sleep 1
smoke_expect 'no spaces in a branch name'
smoke_keys BSpace BSpace BSpace
sleep 1
smoke_reject 'no spaces in a branch name'
smoke_keys Tab
sleep 1
smoke_expect '1/2'
smoke_expect 'feature/alpha'
smoke_keys Tab
sleep 1
smoke_expect 'feature/beta'
smoke_keys Enter
sleep 1
say_expect 'opentui demo: submitted feature/beta'
smoke_reject 'New branch'
smoke_keys ":OpenTUI demo input" Enter
sleep 2
smoke_keys Escape
sleep 1
say_expect 'input cancelled'

echo "-- form"
smoke_keys ":OpenTUI demo form" Enter
sleep 2
smoke_expect 'Settings'
smoke_expect 'Autosave'
smoke_expect '\[x\] on'
smoke_expect 'safe'
smoke_expect 'Retries'
smoke_expect 'submit'
smoke_keys j Space
sleep 1
smoke_expect '\[ \] off'
say_expect 'changed auto = false'
smoke_keys j Enter
sleep 1
smoke_expect 'paranoid'
smoke_keys j Enter
sleep 1
smoke_keys BSpace 9 9 Enter
sleep 1
smoke_expect 'at most 10'
smoke_keys BSpace BSpace 7 Enter
sleep 1
say_expect 'changed retries = 7'
smoke_keys C-s
sleep 1
say_expect 'submitted name=opentui auto=false mode=paranoid retries=7'
smoke_reject 'Settings'
smoke_reject 'E[0-9]+:'

echo "-- popup fallbacks"
smoke_keys ":OpenTUI demo confirm popup" Enter
sleep 1
smoke_expect 'Discard changes'
smoke_expect 'This cannot be undone'
smoke_expect 'keep'
smoke_keys n
sleep 1
say_expect 'opentui demo: choice n'
smoke_keys ":OpenTUI demo form popup" Enter
sleep 1
smoke_expect 'Settings'
smoke_expect 'Autosave'
smoke_expect '\[x\] on'
smoke_keys j Enter
sleep 1
smoke_expect '\[ \] off'
smoke_keys C-s
sleep 1
say_expect 'submitted name=opentui auto=false'
smoke_keys ":OpenTUI demo input popup" Enter
sleep 1
smoke_expect 'Branch name'
smoke_keys BSpace BSpace Enter
sleep 1
say_expect 'opentui demo: submitted feature'
smoke_reject 'E[0-9]+:'
smoke_stop
smoke_rmdir "$tmp"
echo "dialog smoke: ok"
