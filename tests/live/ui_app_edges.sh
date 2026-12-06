#!/usr/bin/env bash
# Live check in the real config: a ui.app at the LEFT edge (position = "left", modal = false) sits at
# column 0 and leaves the cursor in the editor; two modal = false apps (left and right) are open
# together, `:OpenTUI focus <id>` moves the keyboard into the one named (and not the latest), and
# an unknown id says why and moves nothing.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_app_edges: binary not built, skipping"; exit 0; }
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
open_app() { # id greeting position size
  lua "(function() require(\"opentui.ui\").app({ id = \"$1\", title = \"$2\", entry = \"$root/ts/examples/hello-app/app.tsx\", args = { greeting = \"$2\" }, position = \"$3\", size = $4, modal = false }) return 1 end)()" >/dev/null
  sleep 2.5
}
close_app() { lua "(function() require(\"opentui.ui\").open_lists[\"$1\"]:close() return 1 end)()" >/dev/null; sleep 1.5; }
# the editor column of the window that has the cursor, and whether it is a float
cur_col() { lua '(function() return vim.api.nvim_win_get_position(0)[2] end)()'; }
in_float() { lua '(function() return vim.api.nvim_win_get_config(0).relative ~= "" and 1 or 0 end)()'; }
# how many "focused: yes" labels are on screen
yes_count() { smoke_screen | grep -o 'focused: yes' | wc -l; }
# the column of the first corner on the screen line that holds $1
corner_of() { smoke_screen | grep -m1 "$1" | awk '{ i = index($0, "╭"); print i - 1 }'; }

echo "== left edge, modal = false"
smoke_keys ":enew" Enter
smoke_keys ":call setline(1, 'editor text')" Enter
open_app live.left "Left app" left 0.3
check 'Left app'
check 'focused: no'
smoke_screen | grep -m1 '╭' | grep -q '^╭' || fail "the window does not start at column 0"
echo "  ok    the left window starts at column 0"
[ "$(in_float)" = "0" ] || fail "the cursor is in the float"
echo "  ok    the cursor stayed in the editor"
smoke_type 'Aedit'
smoke_keys Escape
sleep 0.5
rx "getline(1)" | grep -q 'editor textedit' || fail "the editor did not take the typing: $(rx "getline(1)")"
echo "  ok    the editor took the keys"

echo "== two modal = false apps, focus by id"
open_app live.right "Right app" right 0.3
check 'Left app'
check 'Right app'
[ "$(yes_count)" = "0" ] || fail "an app says focused: yes with the cursor in the editor"
[ "$(in_float)" = "0" ] || fail "the cursor moved into the latest app"
echo "  ok    both open, the cursor is in the editor"
# the right app is the latest: `:OpenTUI focus` alone would take it, so name the left one
smoke_keys ":OpenTUI focus live.left" Enter
sleep 1.5
[ "$(yes_count)" = "1" ] || fail "expected exactly one focused: yes, got $(yes_count)"
[ "$(rx 'mode()')" = "t" ] || fail "mode is $(rx 'mode()')"
[ "$(cur_col)" = "0" ] || fail "the cursor is not in the left window (column $(cur_col))"
echo "  ok    focus live.left: terminal mode in the window at column 0"
smoke_keys q
sleep 1.5
nocheck 'Left app'
check 'Right app'
[ "$(rx 'mode()')" = "n" ] || fail "mode after closing the left app is $(rx 'mode()')"
[ "$(in_float)" = "0" ] || fail "the cursor did not return to the editor"
echo "  ok    closing the left app handed the cursor back; the right one stays"

echo "== focus the other one by id, and an unknown id"
open_app live.left "Left app" left 0.3
smoke_keys ":OpenTUI focus live.right" Enter
sleep 1.5
[ "$(yes_count)" = "1" ] || fail "expected exactly one focused: yes, got $(yes_count)"
[ "$(cur_col)" -ge 80 ] || fail "the cursor is not in the right window (column $(cur_col))"
echo "  ok    focus live.right: the cursor is in the window on the right"
smoke_keys C-\\ C-n
sleep 0.5
# back to an ordinary window (the first one that is not a float), then name an app that is not open
lua '(function() for _, w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative == "" then vim.api.nvim_set_current_win(w) break end end return 1 end)()' >/dev/null
[ "$(in_float)" = "0" ] || fail "could not return to the editor window"
smoke_keys ":OpenTUI focus live.nope" Enter
sleep 1
check 'no open window "live.nope"'
[ "$(in_float)" = "0" ] || fail "an unknown id moved the cursor into an app"
[ "$(rx 'mode()')" = "n" ] || fail "an unknown id changed the mode to $(rx 'mode()')"
echo "  ok    an unknown id says why and moves nothing"
close_app live.left
close_app live.right
nocheck 'Right app'
smoke_reject 'E[0-9]+:' >/dev/null || fail "an error showed"
live_teardown
echo "live ui_app_edges: ok"
