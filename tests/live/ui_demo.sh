#!/usr/bin/env bash
# Live check in the real config: `:OpenTUI demo` (opentui.ui.list). Keys do what the legend says,
# callbacks come back as notifications, the window follows a theme switch made the way <leader>th
# makes it (no Base46Reload event), contrast of body text and legend is at least 4.5, and no
# window or process is left behind. Colours need `tmux capture-pane -e`; the base46 cache is
# copied (not linked) so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_demo: binary not built, skipping"; exit 0; }
live_setup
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
smoke_keys ":OpenTUI demo" Enter
sleep 2
smoke_expect 'OpenTUI demo'
smoke_expect 'j/k move'
smoke_expect '␣ mark'
smoke_expect 'q close'
smoke_reject 'E[0-9]+:'
smoke_keys j j j Enter
smoke_expect 'selected .* \(.*\)'
smoke_keys t
smoke_expect 'action "tag"'
smoke_keys D
sleep 1.5
# a danger key asks first
smoke_expect 'this may lose work'
smoke_keys y
sleep 1
smoke_expect 'action "discard"'
smoke_keys x p w
smoke_reject 'E[0-9]+:'
# unlisted keys do nothing: the cursor row stays
for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"
  fgt=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.fg')")
  fgrgb=$(printf '38;2;%d;%d;%d' "0x${fgt:1:2}" "0x${fgt:3:2}" "0x${fgt:5:2}")
  colors | grep -q "$fgrgb" || { echo "  FAIL the open window did not take $theme's text colour $fgt after the switch"; live_teardown; exit 1; }
  for step in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do
    smoke_keys j
    colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
      echo "  FAIL contrast on $theme (cursor step $step):"; cat "$LIVE_TMP/contrast.txt"; rm -f "$LIVE_TMP/contrast.txt"; live_teardown; exit 1; }
    cat "$LIVE_TMP/contrast.txt" >> "$LIVE_TMP/contrast.all"
  done
  awk '/min contrast/ { k=$1; v=$4; if (!(k in m) || v+0 < m[k]+0) m[k]=v } END { printf "  lowest on %s:", t; for (k in m) printf " %s %s", k, m[k]; print "" }' t="$theme" "$LIVE_TMP/contrast.all"
  rm -f "$LIVE_TMP/contrast.all"
  smoke_keys g g
done
rm -f "$LIVE_TMP/contrast.txt"
smoke_keys q
sleep 1
smoke_reject 'OpenTUI demo'
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_demo: ok"
