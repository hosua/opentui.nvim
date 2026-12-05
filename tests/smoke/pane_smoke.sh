#!/usr/bin/env bash
# :OpenTUI demo tabs | table | tree | preview in a real Neovim: the float, the legend Neovim draws
# from what the TUI publishes, sorting, lazy children with their loading row, the preview pane
# (file, diff, error, toggle, narrow), tab switching with the busy line, and the callbacks coming
# back as notifications. Then each popup.nvim fallback.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "pane smoke: bin/opentui-nvim is not built (run make build), skipping"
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
say_expect() {
  if grep -qE -- "$1" "$tmp/say.log"; then echo "  ok    said /$1/"; return 0; fi
  echo "  FAIL  expected /$1/ in what the callbacks said:"; sed 's/^/        |/' "$tmp/say.log"; return 1
}

smoke_start 140 40 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim

echo "-- table"
smoke_keys ":OpenTUI demo table" Enter
sleep 2
smoke_expect 'Processes'
smoke_expect 'memory ▾'
smoke_expect 'scratch'
smoke_expect 'pokemon-unbound'
smoke_expect 'sort'
smoke_expect 'kill'
smoke_reject 'E[0-9]+:'
smoke_keys s
sleep 1
smoke_expect 'uptime ▴'
smoke_keys Space j x
sleep 1.5
# a danger key asks first: n keeps (nothing said), y runs the action
smoke_expect 'this may lose work'
smoke_keys n
sleep 1
smoke_reject 'this may lose work'
smoke_keys x
sleep 1.5
smoke_keys y
sleep 1
say_expect 'kill p[0-9]+ \(marked: 1\)'
smoke_keys Enter
sleep 1
say_expect 'selected pid '
smoke_keys q
sleep 1
smoke_reject 'Processes'
say_expect 'closed \(quit\)'

echo "-- tree (lazy children)"
smoke_keys ":OpenTUI demo tree" Enter
sleep 2
# the tree's root is the checkout directory, whatever it is called
smoke_expect "$(basename "$root" | sed 's/[.]/\\./g')"
smoke_expect '▸ lua'
smoke_keys j j
smoke_keys l
smoke_expect 'Loading…'
sleep 1.5
smoke_reject 'Loading…'
smoke_reject 'E[0-9]+:'
smoke_keys q
sleep 1

echo "-- preview"
smoke_keys ":OpenTUI demo preview" Enter
sleep 2.5
smoke_expect 'ui\.lua'
smoke_expect 'local'
smoke_expect 'preview'
smoke_keys j
sleep 1.5
smoke_expect 'Theme|Tokens|opentui'
smoke_keys j
sleep 1.5
smoke_expect '@@ '
smoke_keys j j
sleep 1.5
smoke_expect 'cannot read'
smoke_keys p
sleep 1
smoke_reject 'cannot read'
smoke_keys p
sleep 1.5
smoke_expect 'cannot read'
smoke_keys q
sleep 1

echo "-- tabs"
smoke_keys ":OpenTUI demo tabs" Enter
sleep 2.5
smoke_expect '1 Sessions  2 Processes  3 Cleanup'
smoke_expect 'This project'
smoke_expect '1-3 tab'
smoke_keys 2
sleep 1
smoke_expect 'memory ▾'
say_expect 'opentui demo: tab processes'
smoke_keys r
smoke_expect 'Refreshing processes…'
sleep 1.5
smoke_reject 'Refreshing processes…'
smoke_keys ']'
sleep 2
smoke_expect '1 Sessions  2 Processes  3 Cleanup'
say_expect 'opentui demo: tab cleanup'
smoke_keys '['
sleep 1
smoke_keys 1
sleep 1
smoke_expect 'This project'
smoke_keys Enter
smoke_keys j j Enter
sleep 1
say_expect 'load session '
smoke_reject 'E[0-9]+:'
smoke_keys q
sleep 1
smoke_reject '1 Sessions'

echo "-- narrow terminal drops the pane"
smoke_resize 50 24
smoke_keys ":OpenTUI demo preview" Enter
sleep 2.5
smoke_expect 'ui\.lua'
smoke_reject 'Loading…|Nothing selected'
smoke_keys q
sleep 1
smoke_resize 140 40

echo "-- popup fallbacks"
smoke_keys ":OpenTUI demo table popup" Enter
sleep 1
smoke_expect 'pid'
smoke_expect 'scratch'
smoke_keys s
sleep 1
smoke_expect 'uptime ▴'
smoke_keys Enter
sleep 1
say_expect 'selected pid '
smoke_keys ":OpenTUI demo tree popup" Enter
sleep 1
smoke_expect '▸ lua'
smoke_keys q
sleep 1
smoke_keys ":OpenTUI demo tabs popup" Enter
sleep 1
smoke_expect 'Sessions'
smoke_expect 'default'
smoke_keys 2
sleep 1
smoke_expect 'scratch'
smoke_keys q
sleep 1
smoke_keys ":OpenTUI demo preview popup" Enter
sleep 1
smoke_expect 'ui\.lua'
say_expect 'the popup renderer has no preview pane'
smoke_keys q
sleep 1
smoke_reject 'E[0-9]+:'
smoke_stop
smoke_rmdir "$tmp"
echo "pane smoke: ok"
