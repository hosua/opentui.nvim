#!/usr/bin/env bash
# Live check in the real config: `:OpenTUI demo table|tree|preview|tabs`. Keys do what the legend
# says, and on catppuccin (dark), ashes (muted dark) and one_light every text cell of body and
# legend reads at 4.5:1 or better: the table's selected danger row, the tree's loading row, the
# preview pane (coloured file, diff added/removed/hunk, error), the tab strip on each tab. The
# section token must follow PopupGroup. Colours need `tmux capture-pane -e`; the base46 cache is
# copied (not linked) so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_panes: binary not built, skipping"; exit 0; }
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
  # the section token follows PopupGroup (the fix for flattened section headers)
  sec=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.section')")
  raw=$(rx "luaeval('string.format(\"#%06x\", vim.api.nvim_get_hl(0, { name = \"PopupGroup\", link = false }).fg or 0)')")
  echo "  section token $sec, PopupGroup $raw"
  [ "$(rx "luaeval('vim.api.nvim_get_hl(0, { name = \"OpenTUISection\" }).link')")" = "PopupGroup" ] || fail "OpenTUISection no longer links to PopupGroup"
  # diff colours (contract 06): an added line and a hunk header must not look alike
  add=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.add')")
  rem=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.remove')")
  hunk=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.hunk')")
  echo "  diff tokens: add $add remove $rem hunk $hunk"
  [ "$add" != "$hunk" ] || fail "the hunk header and an added line have the same colour ($add) on $theme"
  [ "$rem" != "$hunk" ] || fail "the hunk header and a removed line have the same colour ($rem) on $theme"
  [ "$add" != "$rem" ] || fail "added and removed lines have the same colour on $theme"

  # table: the first row (a danger row) is under the cursor; then a plain row; then sorted
  smoke_keys ":OpenTUI demo table" Enter
  sleep 2
  smoke_expect 'Processes'
  smoke_expect 'memory ▾'
  contrast "$theme" "table, danger row selected"
  smoke_keys j j j
  contrast "$theme" "table, plain row selected"
  smoke_keys s
  smoke_expect 'uptime ▴'
  smoke_keys Space j
  contrast "$theme" "table, marked row"
  smoke_keys q
  sleep 1
  smoke_reject 'Processes'

  # tree: the loading row of a lazy directory, then its children
  smoke_keys ":OpenTUI demo tree" Enter
  sleep 2
  smoke_expect 'opentui\.nvim'
  contrast "$theme" "tree"
  smoke_keys j j l
  smoke_expect 'Loading…'
  contrast "$theme" "tree, loading row"
  sleep 1.5
  contrast "$theme" "tree, opened"
  smoke_keys q
  sleep 1

  # preview: a coloured file, a diff (added, removed, hunk), an error
  smoke_keys ":OpenTUI demo preview" Enter
  sleep 2.5
  smoke_expect 'preview'
  contrast "$theme" "preview, file"
  smoke_keys j j
  sleep 1.5
  smoke_expect '@@ '
  smoke_expect '\+local pane'
  contrast "$theme" "preview, diff"
  smoke_keys j j
  sleep 1.5
  smoke_expect 'cannot read'
  contrast "$theme" "preview, error"
  smoke_keys q
  sleep 1

  # tabs: the strip and each tab, the busy line, the tree with its pane below
  smoke_keys ":OpenTUI demo tabs" Enter
  sleep 2.5
  smoke_expect '1 Sessions  2 Processes  3 Cleanup'
  contrast "$theme" "tabs, sessions"
  smoke_keys 2
  smoke_keys r
  smoke_expect 'Refreshing processes…'
  contrast "$theme" "tabs, processes busy"
  sleep 1.5
  smoke_keys 3
  sleep 1.5
  contrast "$theme" "tabs, cleanup with pane"
  smoke_keys q
  sleep 1
  smoke_reject '1 Sessions'
  report "$theme"
done
rm -f "$LIVE_TMP/contrast.txt"
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_panes: ok"
