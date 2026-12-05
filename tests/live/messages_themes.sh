#!/usr/bin/env bash
# Live check in the real config: the message takeover on catppuccin, ashes and one_light. The error
# modal, a built-in prompt (`:confirm q`, `:s///c`), the one-line message and the command line read at
# 4.5:1 or better in every cell (tests/live/cells.py), and the keys still do their work. The base46
# cache is copied so switching themes never touches the real one. Needs tmux, python3 and the real
# config (skips without the binary).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck disable=SC2034
LIVE_ISOLATE="base46 sessions"
# shellcheck source=/dev/null
source "${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live messages_themes: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root popup.nvim=${POPUP_DIR:-${HOME}/dev/hosua/nvim/submodules/popup.nvim}"
live_config_from_repo
live_nvim 150 40 --listen "$LIVE_TMP/sock"
trap live_teardown EXIT
rx() { nvim --server "$LIVE_TMP/sock" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
plain() { colors | sed 's/\x1b\[[0-9;:]*m//g'; }
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
fail() { echo "  FAIL $*"; plain; exit 1; }
need() { local i; for i in $(seq 1 40); do case "$(plain)" in *"$1"*) echo "  ok    sees '$1' ($2)"; return 0 ;; esac; sleep 0.15; done; fail "expected '$1' ($2)"; }
gone() { local i; for i in $(seq 1 40); do case "$(plain)" in *"$1"*) sleep 0.15 ;; *) return 0 ;; esac; done; fail "did not expect '$1' ($2)"; }
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; plain; exit 1; }
  sed "s|^|  [$2] |" "$LIVE_TMP/contrast.txt"
}
row_contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" "$3" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; plain; exit 1; }
  sed "s|^|  [$2] |" "$LIVE_TMP/contrast.txt"
}

smoke_keys ":OpenTUI messages on" Enter
sleep 1
[ "$(rx "luaeval('tostring(require(\"opentui.messages\").attached)')")" = "true" ] || fail "the takeover did not attach"
smoke_keys ":edit $LIVE_PROJ/a.txt" Enter
smoke_type "ifoo bar baz foo"
smoke_keys Escape
for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"

  smoke_keys ":foobar" Enter
  need 'E492' "error modal"
  need 'any key' "its legend"
  contrast "$theme" "error modal"
  smoke_type 0
  gone 'E492' "any key closes it"

  smoke_keys ":confirm q" Enter
  need '(C)ancel' "confirm prompt float"
  contrast "$theme" "confirm prompt"
  smoke_type c
  gone '(C)ancel' "the prompt closes on its answer"

  smoke_keys ":s/foo/XX/gc" Enter
  need 'replace with XX' ":s///c prompt float"
  contrast "$theme" ":s///c prompt"
  smoke_type q
  gone 'replace with XX' "q ends it"

  smoke_keys ":echo 'one line message'" Enter
  need 'one line message' "one-line area"
  row_contrast "$theme" "one-line message" 'one line message'
  smoke_keys ":" 
  smoke_type "echo typed"
  need ':echo typed' "command line"
  row_contrast "$theme" "command line" ':echo typed'
  smoke_keys Escape
  smoke_keys ":lua print((string.rep(\"plain listing row\\n\", 60)))" Enter
  need 'j/k move' "pager"
  contrast "$theme" "pager"
  smoke_type q
  gone 'j/k move' "q closes the pager"
  smoke_keys ":digraphs" Enter
  need 'j/k move' "pager with :digraphs (SpecialKey colours)"
  contrast "$theme" "pager :digraphs"
  smoke_type q
  gone 'j/k move' "q closes it"
  smoke_keys ":hi" Enter
  need 'j/k move' "pager with :hi (a colour sample per group)"
  contrast "$theme" "pager :hi"
  smoke_type q
  gone 'j/k move' "q closes it"
done
echo "live messages_themes: ok"
