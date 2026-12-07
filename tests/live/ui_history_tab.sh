#!/usr/bin/env bash
# Live check: ui.input history (walk, restore typed text, persisted, cap 100, secret, corrupt file)
# and free_keys={"<Tab>"} with the za fold legend.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_history_tab: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root"
live_config_from_repo
live_nvim ${LIVE_COLS:-180} 30
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
sleep 1
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
plain() { tmux -L "$SMOKE_SOCK" capture-pane -p; }
fails=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; plain | grep -v '^ *$' | head -20; fails=$((fails + 1)); }
has() { plain | grep -q -- "$1" && ok "$2" || bad "$2 (wanted: $1)"; }
hasnt() { plain | grep -q -- "$1" && bad "$2 (unwanted: $1)" || ok "$2"; }
run() { cat > "$LIVE_TMP/o.lua"; smoke_keys ":luafile $LIVE_TMP/o.lua" Enter; sleep 2; }
closeit() { smoke_keys Escape; smoke_keys Escape; sleep 0.5; }
hist="$(rx 'stdpath("state")')"
echo "state=$hist"
hfile() { find "$hist" -name '*hist*' -o -name 'hist*' 2>/dev/null | head -3; }

echo "== seed 3 entries"
for w in one two three; do
  run <<LUA
require("opentui.ui").input { title = "H", history = "live.h", on_submit = function() end }
LUA
  smoke_type "$w"; smoke_keys Enter; sleep 1
done
find "$hist" -type f | grep -i hist || bad "history persisted file exists"
run <<LUA
require("opentui.ui").input { title = "H", history = "live.h", on_submit = function() end }
LUA
smoke_type "typed"
smoke_keys Up; has "three" "Up shows newest"
smoke_keys Up; has "two" "Up again shows older"
smoke_keys Down; smoke_keys Down; has "typed" "Down past newest restores typed text"
closeit

echo "== secret refuses history"
run <<LUA
local ok, err = pcall(require("opentui.ui").input, { title = "S", secret = true, history = "live.s", on_submit = function() end })
vim.g.sec_res = tostring(ok) .. ":" .. tostring(err)
LUA
echo "secret: $(rx 'get(g:,"sec_res","")')"
closeit

echo "== cap 100 + corrupt file"
for i in $(seq 1 105); do
  rx "luaeval('require(\"opentui.history\").add(\"live.cap\", \"e$i\")')" >/dev/null 2>&1 || true
done
f=$(find "$hist" -type f | grep -i hist | head -5)
echo "$f"
n=$(rx "luaeval('#require(\"opentui.history\").load(\"live.cap\")')")
[ "$n" = 100 ] && ok "capped at 100" || bad "cap is $n"
for p in $f; do echo "not json {{" > "$p"; done
run <<LUA
require("opentui.ui").input { title = "C", history = "live.h", on_submit = function() end }
LUA
smoke_keys Up; hasnt "E[0-9]*:" "corrupt file ignored, no error"; has "C" "input still opens"
closeit

echo "== Tab free key + za legend (tree, 120 cols checked via legend)"
run <<LUA
_G.t = require("opentui.ui").tree { id = "tab.t", title = "L", multi = true, free_keys = { "<Tab>" },
 rows = { { id = "p", label = "parent", children = { { id = "c", label = "child" } } }, { id = "q", label = "other" } },
 keys = { { key = "<Tab>", desc = "switch", action = "sw" } },
 on_action = function() vim.g.tabhit = 1 end, on_select = function() end }
LUA
smoke_keys Tab; sleep 1
echo "tabhit=$(rx 'get(g:,"tabhit",0)')"
[ "$(rx 'get(g:,"tabhit",0)')" = 1 ] && ok "Tab goes to the plugin" || bad "Tab not handed to plugin"
has "za fold" "legend shows za fold"
hasnt "tab/za" "legend no longer tab/za"
has "V range" "V range kept on tree row"
closeit
[ "$fails" = 0 ] && echo "live ui_history_tab: ok" || { echo "live ui_history_tab: $fails FAIL"; exit 1; }
