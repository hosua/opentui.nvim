#!/usr/bin/env bash
# Live check in the real config: `ui.notice{ wait = true }` draws its legend through the guarded groups, lists no
# C-c, and body and legend read at 4.5:1 or better on catppuccin, ashes and one_light.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_notice: binary not built, skipping"; exit 0; }
live_setup
live_config_from_repo
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
live_nvim 160 44
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
switch_theme() { # the calls nvchad's theme picker makes: no ColorScheme, no Base46Reload
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
# The real config may show notifications in a popup that is gone by the time the pane is read, so a
# recorder is put in front of vim.notify and asked over the server socket.
rx "luaeval('(function() _G.otn_said = {}; local n = vim.notify; vim.notify = function(m, ...) table.insert(_G.otn_said, m); return n(m, ...) end return 1 end)()')" >/dev/null
said() {
  if rx "luaeval('table.concat(_G.otn_said, \"\\n\")')" | grep -qE -- "$1"; then echo "  ok    said /$1/"; return 0; fi
  echo "  FAIL  expected /$1/ among the notifications:"; rx "luaeval('table.concat(_G.otn_said, \"\\n\")')" | sed 's/^/        |/'; live_teardown; exit 1
}
fail() { echo "  FAIL $*"; live_teardown; exit 1; }

# contrast <theme> <label>: the lowest contrast of body and legend cells on screen now.
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
  sed "s/^/  [$(echo "$2" | tr ' ,' '__')] /" "$LIVE_TMP/contrast.txt" >> "$LIVE_TMP/contrast.all"
}
# report <theme>: the lowest numbers over everything checked for the theme.
report() {
  awk '/min contrast/ { k=$2; v=$5; if (!(k in m) || v+0 < m[k]+0) m[k]=v } END { printf "  lowest on %s:", t; for (k in m) printf " %s %s", k, m[k]; print "" }' t="$1" "$LIVE_TMP/contrast.all"
  rm -f "$LIVE_TMP/contrast.all"
}
for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"
  smoke_keys ':lua require("opentui.ui").notice({ "sqlls is not running" }, { wait = true, level = "warn" })' Enter
  sleep 1.5
  smoke_expect 'sqlls is not running'
  smoke_reject 'C-c'
  contrast "$theme" "notice wait"
  smoke_keys Enter
  sleep 1
  smoke_reject 'sqlls is not running'
  report "$theme"
done
live_teardown
echo "live ui_notice: ok"
