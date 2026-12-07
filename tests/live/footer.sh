#!/usr/bin/env bash
# Live check in the real config: the float's footer legend is trimmed to the window width
# (no clipping, corners intact, quit kept), re-trimmed on a live resize, and a published
# legend trims too.
set -uo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
LIVE_ISOLATE=""
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live footer: binary not built, skipping"; exit 0; }
fail=0
chk() { if "$@"; then echo "ok   $*" | cut -c1-120; else echo "FAIL $*"; fail=1; smoke_screen; fi; }
# border_ok: the footer line has both bottom corners and the top line both top corners
border_ok() { local s; s=$(smoke_screen); echo "$s" | grep -q '╰.*╯' && echo "$s" | grep -q '╭.*╮'; }
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root popup.nvim=${POPUP_DIR:-${HOME}/dev/hosua/nvim/submodules/popup.nvim}"
live_setup
live_config_from_repo
cp "$root/ts/test/fixtures/doc.md" "$LIVE_PROJ/doc.md"
for w in 50 60 80 160; do
  echo "== $w cols"
  live_nvim "$w" 30
  smoke_keys ":set rtp^=$root" Enter
  smoke_keys ":runtime plugin/opentui.lua" Enter
  smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
  smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter
  sleep 2
  smoke_screen | grep -E '╰|╭' | cut -c1-170
  chk border_ok
  chk smoke_expect 'Esc quit'
  chk smoke_reject 'E[0-9]+:'
  smoke_keys j j j; sleep .4; chk smoke_reject ' 0%'
  smoke_keys g g; sleep .4; chk smoke_expect ' 0%'
  smoke_keys q; sleep 1; chk smoke_reject 'Fixture document'
  smoke_stop
done
echo "== every listed key, 160 cols"
live_nvim 160 30
smoke_keys ":set rtp^=$root" Enter
smoke_keys ":runtime plugin/opentui.lua" Enter
smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter; sleep 2
smoke_keys G; sleep .4; chk smoke_expect 'Paragraph 30'
smoke_keys g g; sleep .4; chk smoke_expect ' 0%'
smoke_keys C-d; sleep .4; chk smoke_reject ' 0%'
smoke_keys C-u; sleep .4; chk smoke_expect ' 0%'
smoke_keys C-f; sleep .4; chk smoke_reject ' 0%'
smoke_keys C-b; sleep .4; chk smoke_expect ' 0%'
smoke_keys 5 j; sleep .4; chk smoke_reject ' 0%'
smoke_keys g g; sleep .3
smoke_keys / Section ' ' 7 Enter; sleep .5; chk smoke_expect 'Section 7'
smoke_keys n; sleep .4; chk smoke_expect '/Section 7'
smoke_keys N; sleep .4
smoke_keys Escape; sleep 1; chk smoke_reject 'Fixture document'
smoke_stop
echo "== resize while open"
live_nvim 160 30
smoke_keys ":set rtp^=$root" Enter
smoke_keys ":runtime plugin/opentui.lua" Enter
smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
smoke_keys ":OpenTUI md $LIVE_PROJ/doc.md" Enter; sleep 2
chk smoke_expect 'C-f/C-b page'
for w in 60 45 100 160; do
  tmux -L "$SMOKE_SOCK" resize-window -x "$w" -y 30; sleep 1.2
  echo "-- resized to $w"; smoke_screen | grep -E '╰|╭' | cut -c1-170
  chk border_ok; chk smoke_expect 'Esc quit'; chk smoke_reject 'E[0-9]+:'
done
chk smoke_expect 'C-f/C-b page'
smoke_keys q; sleep 1; smoke_stop
echo "== published legend"
for w in 60 140; do
  live_nvim "$w" 30
  smoke_keys ":set rtp^=$root" Enter
  smoke_keys ":runtime plugin/opentui.lua" Enter
  smoke_keys ':lua require("opentui").setup({auto_build=false})' Enter
  smoke_keys ":lua (function(o) return (o._open or o.open) end)(require('opentui'))({'run','$root/ts/test/fixtures/wide_legend_app.ts'},{title='wide'})" Enter
  sleep 5; smoke_screen | grep -E '╰|╭' | cut -c1-170
  chk border_ok; chk smoke_expect 'x close'; chk smoke_reject 'E[0-9]+:'
  [ "$w" = 140 ] && chk smoke_expect 'a alpha one'
  [ "$w" = 60 ] && chk smoke_reject 'z zulu twenty six'
  smoke_stop
done
live_teardown
exit $fail
