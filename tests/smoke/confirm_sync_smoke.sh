#!/usr/bin/env bash
# ui.confirm.sync from a mapping and from `:lua`, in a real Neovim: the window must be drawn while
# the call waits, the keys must reach it, and the answer must come back as the return value.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "confirm.sync smoke: bin/opentui-nvim is not built (run make build), skipping"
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
local function say(msg)
  local fh = io.open("$tmp/say.log", "a")
  fh:write(msg, "\n")
  fh:close()
end
function _G.ask(renderer)
  local key = require("opentui.ui").confirm.sync {
    title = "Discard changes",
    danger = true,
    renderer = renderer,
    lines = { "lua/mappings.lua", "This cannot be undone." },
    choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  }
  say("answer " .. tostring(key))
  return key
end
vim.keymap.set("n", "<leader>cs", function() _G.ask() end)
vim.keymap.set("n", "<leader>cp", function() _G.ask("popup") end)
LUA

fresh() { : > "$tmp/say.log"; }
answered() {
  local i
  for i in $(seq 1 40); do
    if grep -qE -- "$1" "$tmp/say.log" 2>/dev/null; then echo "  ok    said /$1/"; return 0; fi
    sleep 0.25
  done
  echo "  FAIL  expected /$1/ in:"; cat "$tmp/say.log" 2>/dev/null | sed 's/^/        |/'; smoke_screen | sed 's/^/        s|/'; return 1
}

smoke_start 120 36 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
rc=0
{
  echo "-- from a mapping: drawn while waiting, n answers"
  fresh
  smoke_keys "\\" "c" "s"
  sleep 2
  smoke_expect 'Discard changes'
  smoke_expect 'This cannot be undone\.'
  smoke_expect 'keep'
  smoke_keys n
  answered 'answer n'

  echo "-- from a mapping: y answers"
  fresh
  smoke_keys "\\" "c" "s"
  sleep 2
  smoke_expect 'Discard changes'
  smoke_keys y
  answered 'answer y'

  echo "-- from :lua, Esc cancels with nil"
  fresh
  smoke_keys ":lua _G.ask()" Enter
  sleep 2
  smoke_expect 'Discard changes'
  smoke_keys Escape
  answered 'answer nil'
  smoke_reject 'INSERT'

  echo "-- the popup renderer from a mapping"
  fresh
  smoke_keys "\\" "c" "p"
  sleep 1
  smoke_expect 'Discard changes'
  smoke_keys n
  answered 'answer n'
  smoke_reject 'E[0-9]+:'
  smoke_reject 'INSERT'
  smoke_keys ":echo 'alive'" Enter
  smoke_expect 'alive'
} || rc=1
smoke_stop
smoke_rmdir "$tmp"
exit $rc
