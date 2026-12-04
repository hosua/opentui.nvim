#!/usr/bin/env bash
# Live check: :OpenTUI md in the user's real nvim config (leader, theme, plugins loaded),
# plugin put on the rtp by hand because the config does not load it yet. Needs bin/opentui-nvim.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
LIVE_ISOLATE=""
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live md: binary not built, skipping"; exit 0; }
live_setup
cp "$root/ts/test/fixtures/doc.md" "$LIVE_PROJ/doc.md"
live_nvim 140 36
smoke_keys ":set rtp^=$root" Enter
smoke_keys ":runtime plugin/opentui.lua" Enter
smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter
sleep 2
smoke_screen > "$LIVE_TMP/screen.txt"
cat "$LIVE_TMP/screen.txt"
smoke_expect 'Fixture document'
smoke_expect 'j/k move'
smoke_reject 'E[0-9]+:'
smoke_reject 'INSERT --'
smoke_keys G; smoke_expect 'Paragraph 30'
smoke_keys g g; smoke_expect 'Fixture document'
smoke_keys q; sleep 1
smoke_reject 'Fixture document'
smoke_reject 'E[0-9]+:'
live_teardown
echo "live md: ok"
