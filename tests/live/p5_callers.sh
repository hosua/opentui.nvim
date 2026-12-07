#!/usr/bin/env bash
# Live check (phase 5): the deprecated opentui.open still drives keymap-helper's legacy editor,
# warns once per session, and :OpenTUI md never warns. Needs bin/opentui-nvim.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
LIVE_ISOLATE=""
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live p5: binary not built, skipping"; exit 0; }
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root popup.nvim=${POPUP_DIR:-${HOME}/dev/hosua/nvim/submodules/popup.nvim}"
live_setup
live_config_from_repo
cp "$root/ts/test/fixtures/doc.md" "$LIVE_PROJ/doc.md"
kh=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/submodules/keymap-helper.nvim
live_nvim 140 36
smoke_keys ':lua _G.DEPN=0; local d=vim.deprecate; vim.deprecate=function(...) _G.DEPN=_G.DEPN+1; return d(...) end' Enter
# 1. :OpenTUI md first: no notice
smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter
sleep 2
smoke_screen > "$LIVE_TMP/s1.txt"; cat "$LIVE_TMP/s1.txt"
smoke_expect 'Fixture document'
smoke_reject 'deprecated'
smoke_reject 'E[0-9]+:'
smoke_keys q; sleep 1
# 2. keymap-helper legacy editor -> opentui.open -> notice
smoke_keys ':lua require("keymap-helper.tui").edit()' Enter
sleep 3
smoke_screen > "$LIVE_TMP/s2.txt"; cat "$LIVE_TMP/s2.txt"
smoke_reject 'E[0-9]+:'
smoke_keys q; sleep 1
smoke_keys ":lua vim.fn.writefile({tostring(DEPN)}, '$LIVE_TMP/depn')" Enter; sleep 1
[ "$(cat "$LIVE_TMP/depn")" = 1 ] || { echo "FAIL deprecate count $(cat "$LIVE_TMP/depn")"; exit 1; }
# 3. second call: still works, no second notice
smoke_keys ':lua require("keymap-helper.tui").edit()' Enter
sleep 3
smoke_screen > "$LIVE_TMP/s3.txt"; cat "$LIVE_TMP/s3.txt"
smoke_reject 'E[0-9]+:'
smoke_keys q; sleep 1
smoke_keys ":lua vim.fn.writefile({tostring(DEPN)}, '$LIVE_TMP/depn')" Enter; sleep 1
[ "$(cat "$LIVE_TMP/depn")" = 1 ] || { echo "FAIL deprecate count $(cat "$LIVE_TMP/depn")"; exit 1; }
live_teardown
echo "live p5: ok"
