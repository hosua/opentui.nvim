#!/usr/bin/env bash
# Live check in the real config: `:OpenTUI demo app` (opentui.ui.app). A handler round trip (Lua
# answers, then pings the app), a refused handler, retitle, resize and log all work; the legend is
# the one the app published; on catppuccin (dark), ashes (muted dark) and one_light every text cell
# of the body, the legend and the title reads at 4.5:1 or better, including the danger-coloured
# error line; the app follows a theme switch; ui.confirm.sync called from `:lua` draws, takes keys
# and answers; and the log shows what the app wrote. Colours need `tmux capture-pane -e`; the
# base46 cache is copied (not linked) so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_app: binary not built, skipping"; exit 0; }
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
# The log goes to the isolated state dir; point it at a file this run owns and read it back.
logf="$LIVE_TMP/opentui.log"
rx "luaeval('(function() require(\"opentui.log\").file = \"$logf\"; _G.otn_said = {}; local n = vim.notify; vim.notify = function(m, ...) table.insert(_G.otn_said, m); return n(m, ...) end return 1 end)()')" >/dev/null
said() {
  if rx "luaeval('table.concat(_G.otn_said, \"\\n\")')" | grep -qE -- "$1"; then echo "  ok    said /$1/"; return 0; fi
  echo "  FAIL  expected /$1/ among the notifications:"; rx "luaeval('table.concat(_G.otn_said, \"\\n\")')" | sed 's/^/        |/'; live_teardown; exit 1
}
fail() { echo "  FAIL $*"; live_teardown; exit 1; }
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
  sed "s/^/  [$(echo "$2" | tr ' ,' '__')] /" "$LIVE_TMP/contrast.txt" >> "$LIVE_TMP/contrast.all"
}
report() {
  awk '/min contrast/ { k=$2; v=$5; if (!(k in m) || v+0 < m[k]+0) m[k]=v } END { printf "  lowest on %s:", t; for (k in m) printf " %s %s", k, m[k]; print "" }' t="$1" "$LIVE_TMP/contrast.all"
  rm -f "$LIVE_TMP/contrast.all"
}

for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"

  smoke_keys ":OpenTUI demo app" Enter
  sleep 2.5
  smoke_expect 'Hello app'
  smoke_expect 'Hello from Lua'
  smoke_expect 'args: \{"greeting":"Hello from Lua"\}'
  for want in 'c call greet' 'x call unknown' 't retitle' 'r resize' 'l log' 'q close'; do smoke_expect "$want"; done
  smoke_reject 'E[0-9]+:'
  contrast "$theme" "app"

  # c: the handler answers, then pings the app
  smoke_keys c
  sleep 1
  smoke_expect 'reply: \{.*"from Lua".*\}'
  smoke_expect 'heard: \{"n":[0-9]+\}'
  said 'opentui demo: greet #[0-9]+ from app'
  contrast "$theme" "app, reply"

  # x: a refused handler is shown in the danger colour
  smoke_keys x
  sleep 1
  smoke_expect 'unknown handler "nope"'
  contrast "$theme" "app, error line"

  # t: the app retitles the float; the title is checked too
  smoke_keys t
  sleep 1
  smoke_expect 'Hello app \([0-9]+\)'
  contrast "$theme" "app, new title"

  # r: the float grows (72 wide, 16 high), the legend stays
  smoke_keys r
  sleep 1
  smoke_expect 'q close'
  smoke_reject 'E[0-9]+:'
  contrast "$theme" "app, resized"

  # the app follows a theme switch made while it is open
  other=ashes; [ "$theme" = ashes ] && other=catppuccin
  switch_theme "$other"
  fgt=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.fg')")
  fgrgb=$(printf '38;2;%d;%d;%d' "0x${fgt:1:2}" "0x${fgt:3:2}" "0x${fgt:5:2}")
  colors | grep -q "$fgrgb" || fail "the open app did not take $other's text colour $fgt after the switch"
  switch_theme "$theme"

  # l: a log line lands in the log file
  smoke_keys l
  sleep 1
  grep -q 'opentui.demo.app: hello app: [0-9]* retitles' "$logf" || { echo "  FAIL the log line is not in $logf:"; cat "$logf" 2>/dev/null; live_teardown; exit 1; }
  echo "  ok    log line written"

  # a dialog on top takes the keyboard: the app hears `focus` and says so
  smoke_expect 'focused: yes'
  rx "luaeval('(function() require(\"opentui.ui\").confirm({ id = \"live.on.top\", title = \"On top\", choices = { { key = \"o\", label = \"ok\" } } }) return 1 end)()')" >/dev/null
  sleep 1.5
  smoke_expect 'On top'
  smoke_expect 'focused: no'
  smoke_keys o
  sleep 1.5
  smoke_reject 'On top'
  smoke_expect 'focused: yes'

  report "$theme"
  smoke_keys q
  sleep 1
  smoke_reject 'Hello app'
  smoke_reject 'E[0-9]+:'
done

# :OpenTUI log shows the log
smoke_keys ":OpenTUI log" Enter
sleep 1
smoke_expect 'opentui log'
smoke_expect 'opentui.demo.app: hello app'
smoke_keys q
sleep 0.5
smoke_reject 'opentui log'

# ui.confirm.sync from :lua: drawn while it waits, takes the key, answers
smoke_keys ":lua _G.otn_k = require('opentui.ui').confirm.sync({ title = 'Sure?', choices = { { key = 'y', label = 'yes' }, { key = 'n', label = 'no', default = true } } })" Enter
sleep 2
smoke_expect 'Sure\?'
smoke_keys n
sleep 1
smoke_reject 'Sure\?'
[ "$(rx "luaeval('_G.otn_k')")" = "n" ] || fail "confirm.sync from :lua did not answer n (got $(rx "luaeval('tostring(_G.otn_k)')"))"
echo "  ok    confirm.sync from :lua answered n"
smoke_reject 'INSERT'
live_teardown
echo "live ui_app: ok"
