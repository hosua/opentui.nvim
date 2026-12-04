#!/usr/bin/env bash
# Live check in the real config: `:OpenTUI demo confirm|input|form`. Keys do what the legend says,
# answers come back as notifications, and on catppuccin (dark), ashes (muted dark) and one_light
# every text cell of body and legend reads at 4.5:1 or better, with the danger colours too: the
# danger confirm's destructive choice (also on the selection band), the input's error line, the
# form's number error. Colours need `tmux capture-pane -e`; the base46 cache is copied (not linked)
# so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_dialogs: binary not built, skipping"; exit 0; }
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

  # confirm: danger title and destructive choice, on and off the selection band
  smoke_keys ":OpenTUI demo confirm" Enter
  sleep 2
  smoke_expect 'Discard changes'
  smoke_expect 'This cannot be undone'
  smoke_expect 'esc/q cancel'
  contrast "$theme" "confirm"
  smoke_keys k
  contrast "$theme" "confirm, danger choice selected"
  smoke_keys j
  smoke_keys y
  sleep 1
  smoke_reject 'Discard changes'
  said 'opentui demo: closed \(select\)'

  # confirm follows a theme switch while it is open
  other=ashes; [ "$theme" = ashes ] && other=catppuccin
  smoke_keys ":OpenTUI demo confirm" Enter
  sleep 2
  switch_theme "$other"
  fgt=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.fg')")
  fgrgb=$(printf '38;2;%d;%d;%d' "0x${fgt:1:2}" "0x${fgt:3:2}" "0x${fgt:5:2}")
  colors | grep -q "$fgrgb" || fail "the open confirm did not take $other's text colour $fgt after the switch"
  switch_theme "$theme"
  smoke_keys Escape
  sleep 1
  smoke_reject 'Discard changes'

  # input: the field, the error line in danger, the completion line
  smoke_keys ":OpenTUI demo input" Enter
  sleep 2
  smoke_expect 'Branch name'
  contrast "$theme" "input"
  smoke_keys a Space b
  sleep 1
  smoke_expect 'no spaces in a branch name'
  contrast "$theme" "input, error line"
  smoke_keys BSpace BSpace BSpace Tab
  sleep 1
  smoke_expect '1/2'
  contrast "$theme" "input, completion line"
  smoke_keys Enter
  sleep 1
  smoke_reject 'New branch'

  # form: rows, the selection band on a toggle, the number error line
  smoke_keys ":OpenTUI demo form" Enter
  sleep 2
  smoke_expect 'Autosave'
  contrast "$theme" "form"
  smoke_keys j Space
  contrast "$theme" "form, toggle off"
  smoke_keys j Enter j Enter BSpace 9 9 Enter
  sleep 1
  smoke_expect 'at most 10'
  contrast "$theme" "form, number error"
  smoke_keys Escape
  smoke_keys Escape
  sleep 1
  smoke_reject 'Settings'
  report "$theme"
done
rm -f "$LIVE_TMP/contrast.txt"
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_dialogs: ok"
