#!/usr/bin/env bash
# Live check in the real config: a ui.app at the right edge with modal = false. The window is on
# the right and opens without the cursor; the editor takes keys (the app does not hear them) and
# the app says `focused: no`; `:OpenTUI focus` and `focus_key` move the keyboard in (`focused: yes`)
# and the app's own `q` closes it, handing the cursor back; a bottom window spans the width; the
# window follows a resize of the terminal; a modal window (the default) still takes the cursor.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_app_placement: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
live_nvim 160 44
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
lua() { rx "luaeval('$1')"; }
fail() { echo "  FAIL $*"; smoke_screen | sed 's/^/        |/'; live_teardown; exit 1; }
check() { smoke_expect "$1" >/dev/null || fail "expected /$1/"; echo "  ok    expect /$1/"; }
nocheck() { smoke_reject "$1" >/dev/null || fail "/$1/ should not be on screen"; echo "  ok    reject /$1/"; }
# the screen column (0-based) of the first top-left corner of a float
corner_col() { smoke_screen | grep -m1 '╭' | awk '{ i = index($0, "╭"); print i - 1 }'; }
open_app() { # position size modal focus_key
  lua "(function() require(\"opentui.ui\").app({ id = \"live.side\", title = \"Side\", entry = \"$root/ts/examples/hello-app/app.tsx\", args = { greeting = \"Side app\" }, position = \"$1\", size = $2, modal = $3, focus_key = $4 }) return 1 end)()" >/dev/null
  sleep 2.5
}
in_float() { lua '(function() return vim.api.nvim_win_get_config(0).relative ~= "" and 1 or 0 end)()'; }

echo "== right, modal = false"
smoke_keys ":enew" Enter
smoke_keys ":call setline(1, 'editor text')" Enter
open_app right 0.4 false '"<C-w>m"'
check 'Side app'
check 'focused: no'
col=$(corner_col)
[ "$col" -ge 80 ] || fail "the window is not on the right (corner at column $col of 160)"
echo "  ok    the window starts at column $col"
[ "$(in_float)" = "0" ] || fail "the cursor is in the float ($(in_float))"
echo "  ok    the cursor stayed in the editor"
[ "$(rx 'mode()')" = "n" ] || fail "mode is $(rx 'mode()')"

# the editor still takes keys; the app does not hear them
smoke_type 'Aedit'
smoke_keys Escape
sleep 0.5
rx "getline(1)" | grep -q 'editor textedit' || fail "the editor did not take the typing: $(rx "getline(1)")"
echo "  ok    the editor took the keys"
check 'focused: no'
check 'Side app'

# :OpenTUI focus
smoke_keys ":OpenTUI focus" Enter
sleep 1.5
check 'focused: yes'
[ "$(rx 'mode()')" = "t" ] || fail "after :OpenTUI focus the mode is $(rx 'mode()')"
echo "  ok    :OpenTUI focus: terminal mode in the app"

# the app's q closes it and the cursor is back in the editor
smoke_keys q
sleep 1.5
nocheck 'Side app'
[ "$(rx 'mode()')" = "n" ] || fail "mode after close is $(rx 'mode()')"

echo "== focus_key"
open_app right 40 false '"<C-w>m"'
check 'focused: no'
smoke_keys C-w m
sleep 1.5
check 'focused: yes'
smoke_keys q
sleep 1.5
nocheck 'Side app'
# the key is gone with the window
[ "$(lua '(function() return vim.fn.maparg("<C-w>m", "n") == "" and 1 or 0 end)()')" = "1" ] || fail "focus_key is still mapped after the window closed"
echo "  ok    focus_key removed on close"

echo "== a resize of the terminal moves a right window"
open_app right 40 false 'nil'
before=$(corner_col)
smoke_resize 120 44
sleep 1
after=$(corner_col)
[ "$after" -lt "$before" ] || fail "the window did not follow the resize ($before -> $after)"
echo "  ok    corner $before -> $after"
smoke_resize 160 44
lua '(function() require("opentui.ui").open_lists["live.side"]:close() return 1 end)()' >/dev/null
sleep 1.5
nocheck 'Side app'

echo "== bottom spans the width"
open_app bottom 0.3 false 'nil'
check 'Side app'
smoke_screen | grep -m1 '╭' | grep -qE '^╭.*╮$' || fail "the bottom window does not span the width"
echo "  ok    spans the width"
lua '(function() require("opentui.ui").open_lists["live.side"]:close() return 1 end)()' >/dev/null
sleep 1.5

echo "== modal (the default) takes the cursor"
open_app center 'nil' true 'nil'
check 'focused: yes'
[ "$(rx 'mode()')" = "t" ] || fail "mode with a modal app is $(rx 'mode()')"
smoke_keys q
sleep 1.5
nocheck 'Side app'
smoke_reject 'E[0-9]+:' >/dev/null || fail "an error showed"
live_teardown
echo "live ui_app_placement: ok"
