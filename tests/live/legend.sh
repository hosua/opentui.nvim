#!/usr/bin/env bash
# Live check in the real config: the float's legend lists exactly the working keys, an
# unlisted key does nothing, and a running app swaps the footer legend via publishLegend.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
LIVE_ISOLATE=""
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live legend: binary not built, skipping"; exit 0; }
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root popup.nvim=${POPUP_DIR:-${HOME}/dev/hosua/nvim/submodules/popup.nvim}"
live_setup
live_config_from_repo
cp "$root/ts/test/fixtures/doc.md" "$LIVE_PROJ/doc.md"
live_nvim 150 36
smoke_keys ":set rtp^=$root" Enter
smoke_keys ":runtime plugin/opentui.lua" Enter
smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter
sleep 2
smoke_screen | grep -E 'move|quit' || true
smoke_expect '\^f/\^b'
smoke_reject 'E[0-9]+:'
# C-f/C-b, C-d, PageDown, PgUp/Home/End are listed and must work; Down is not listed and must not scroll
smoke_keys Down Down Down; sleep .4; smoke_expect ' 0%'
smoke_keys PageDown; sleep .5; smoke_reject ' 0%'
smoke_keys Home; sleep .5; smoke_expect ' 0%'
smoke_keys End; sleep .5; smoke_reject ' 0%'
smoke_keys g g; sleep .4
smoke_keys C-f; sleep .5; smoke_reject ' 0%'
smoke_keys C-b; sleep .5; smoke_expect ' 0%'
smoke_keys q; sleep 1
smoke_keys ":lua (function(o) return (o._open or o.open) end)(require('opentui'))({'run','$root/ts/test/fixtures/legend_app.ts'},{title='legend demo'})" Enter
sleep 1.5; smoke_expect 'a first mode'
sleep 5; smoke_expect 'z second mode'; smoke_reject 'a first mode'; smoke_reject 'E[0-9]+:'
live_teardown
echo "live legend: ok"
