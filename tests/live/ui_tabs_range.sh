#!/usr/bin/env bash
# Live check: a tab of a tabbed window (multi, range marks) follows the same legend rules as a plain list:
# `V range` while idle on a row (not on a section header), and while a range is open the tab's own keys stay listed.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_tabs_range: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root"
live_config_from_repo
live_nvim ${LIVE_COLS:-152} 30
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
closeit() { smoke_keys Escape; smoke_keys Escape; sleep 0.5; rx "luaeval('(function() if _G.otn_h then _G.otn_h:close(\"test\") end return 1 end)()')" >/dev/null; sleep 0.5; }

echo "== tabbed list, multi"
run <<LUA
_G.otn_h = require("opentui.ui").tabs { id = "t.r", title = "Tabs", tabs = {
 { id = "a", title = "Status", spec = { kind = "list", multi = true, search = true, on_select = function() end,
   keys = { { key = "D", desc = "discard", action = "d", danger = true }, { key = "e", desc = "edit", action = "e" } },
   sections = { { id = "s", title = "Changes", rows = {
     { id = "r1", label = "one" }, { id = "r2", label = "two" }, { id = "r3", label = "three" } } } } } },
 { id = "b", title = "Log", spec = { kind = "list", sections = { { id = "s", title = "L", rows = { { id = "x", label = "x" } } } } } } },
 on_tab = function() end }
LUA
hasnt "V range" "legend: no V range on the section header"
smoke_keys j; sleep 0.6
has "V range" "legend: V range while idle on a row"
smoke_keys V; smoke_keys j
has "cancel range" "legend: cancel range while ranging"
has "D discard" "legend: tab key D stays while ranging"
has "e edit" "legend: tab key e stays while ranging"
smoke_keys Escape; sleep 0.8
has "V range" "legend: idle again after Esc"
closeit
nvim --server "$(cat "$srv")" --remote-send ':qa!<CR>' >/dev/null 2>&1 || true
[ "$fails" -eq 0 ] || { echo "live ui_tabs_range: $fails failed"; exit 1; }
echo "live ui_tabs_range: ok"
