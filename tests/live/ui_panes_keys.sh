#!/usr/bin/env bash
# Live check in the real config, rule 07 per widget: in each pane demo (table, tree, preview, tabs and
# each tab) a key that is not in the legend changes nothing (incl. C-c, Tab, digits, Esc), and the
# window stays open; the preview is asked for once per rest of the cursor (a burst of j is one call);
# a lazy node whose on_expand throws, errors, answers with bad nodes or never answers shows an error
# row and the window survives; a window of the pane kinds survives a SIGKILLed host.
# `p` at a width that drops the pane is not in the legend, so it must do nothing either.
set -uo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_panes_keys: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46" 2>/dev/null || true
live_nvim 150 40
fails=0
bad() { echo "  FAIL $*"; fails=$((fails + 1)); }
# the window as text with the selected row marked, without the message and status lines
snap() { tmux -L "$SMOKE_SOCK" capture-pane -p -e | python3 -I "$root/tests/live/sel.py" | grep -v "TERMINAL\|^ *$\|^  :\|opentui demo:\|^  *1$"; }
open() { smoke_keys ":OpenTUI demo $1" Enter; sleep 2.2; [ -z "${2:-}" ] || { smoke_keys "$2"; sleep 1.8; }; }
shut() { tmux -L "$SMOKE_SOCK" send-keys q; sleep 0.7; tmux -L "$SMOKE_SOCK" capture-pane -p | grep -q '╭' && { tmux -L "$SMOKE_SOCK" send-keys q q; sleep 0.7; }; }
# keys <demo> <pre-keys or ""> <key>...: each key from a fresh window must change nothing
inert() {
  local demo=$1 pre=$2 k a b; shift 2
  for k in "$@"; do
    open "$demo" "$pre"; a=$(snap); smoke_keys "$k"; sleep 0.6; b=$(snap)
    tmux -L "$SMOKE_SOCK" capture-pane -p | grep -q '╭' || bad "${demo}[${pre}]: $k closed the window"
    [ "$a" == "$b" ] || bad "${demo}[${pre}]: unlisted key $k changed the window"
    shut
  done
  echo "  inert ${demo}[${pre}]: $*"
}
inert table "" C-c Tab 1 5 l h p z Escape C-f C-b J K za
inert tree "" C-c 1 5 p z Escape Space C-f C-b K
inert preview "" C-c Tab 1 5 z Escape Space l h K za zR
inert tabs 2 C-c Tab 5 9 l h p z Escape C-f J K za
inert tabs 3 C-c Space 5 z Escape x K
# a narrow window drops the pane and `p` from the legend: `p` must not hide the pane for later
open preview ""
smoke_resize 50 24; smoke_keys p; smoke_resize 150 40; sleep 1
snap | grep -q 'ui.lua' && tmux -L "$SMOKE_SOCK" capture-pane -p | grep -qE '│ ui.lua' || bad "preview: p pressed while the pane was dropped hid it for good"
shut
# the preview is asked for once per rest of the cursor
cat > "$LIVE_TMP/prev.lua" <<LUA
local rows = {}
for i = 1, 60 do rows[i] = { id = "r" .. i, label = "row " .. i } end
local calls = {}
require("opentui.ui").list {
  id = "p", title = "Debounce", width = 100, height = 20,
  sections = { { id = "s", title = "rows", rows = rows } },
  preview = { position = "right", on_preview = function(row, cb)
    calls[#calls + 1] = row.id
    vim.fn.writefile(calls, "$LIVE_TMP/calls.txt")
    cb { lines = { "preview of " .. row.id } }
  end },
}
LUA
smoke_keys ":luafile $LIVE_TMP/prev.lua" Enter; sleep 2
tmux -L "$SMOKE_SOCK" send-keys j j j j j j j j j j j j j j j j j j j j; sleep 1.5
[ "$(wc -l < "$LIVE_TMP/calls.txt" 2> /dev/null || echo 0)" -le 1 ] || bad "preview: a burst of 20 j asked for $(wc -l < "$LIVE_TMP/calls.txt") previews"
for _ in $(seq 1 40); do tmux -L "$SMOKE_SOCK" send-keys k; sleep 0.03; done; sleep 1.5
n=$(wc -l < "$LIVE_TMP/calls.txt"); [ "$n" -le 3 ] || bad "preview: 60 quick key presses asked for $n previews"
echo "  debounce: $n on_preview call(s) for 60 key presses"
shut
# a lazy node that fails in every way
cat > "$LIVE_TMP/lazy.lua" <<'LUA'
require("opentui.pane").TIMEOUT_MS = 1500
require("opentui.ui").tree {
  id = "t", title = "Lazy errors",
  rows = {
    { id = "a", label = "a throws", lazy = true }, { id = "b", label = "b err string", lazy = true },
    { id = "c", label = "c never answers", lazy = true }, { id = "d", label = "d bad children", lazy = true },
    { id = "e", label = "e ok", lazy = true },
  },
  on_expand = function(node, cb)
    if node.id == "a" then error("boom") end
    if node.id == "b" then return vim.defer_fn(function() cb(nil, "nope: cannot list") end, 300) end
    if node.id == "c" then return end
    if node.id == "d" then return vim.defer_fn(function() cb { { label = "no id" } } end, 300) end
    vim.defer_fn(function() cb { { id = "e1", label = "child one" } } end, 300)
  end,
}
LUA
smoke_keys ":luafile $LIVE_TMP/lazy.lua" Enter; sleep 2
smoke_keys l; sleep 1; smoke_expect 'callback failed.*boom' > /dev/null || bad "lazy: a throwing on_expand shows no error row"
smoke_keys j l; sleep 1; smoke_expect 'nope: cannot list' > /dev/null || bad "lazy: on_expand(cb(nil, err)) shows no error row"
smoke_keys j l; sleep 0.5; smoke_expect 'Loading…' > /dev/null || bad "lazy: no loading row while on_expand waits"
sleep 2.5; smoke_expect 'timed out' > /dev/null || bad "lazy: an on_expand that never answers does not time out"
smoke_keys j l; sleep 1; smoke_expect 'expected non-empty string' > /dev/null || bad "lazy: bad children show no error row"
smoke_keys j l; sleep 1; smoke_expect 'child one' > /dev/null || bad "lazy: good children are not shown after the others failed"
tmux -L "$SMOKE_SOCK" capture-pane -p | grep -q '╭' || bad "lazy: the window did not survive"
shut
# the host is killed in the middle of a preview request
desc() { ps -eo pid=,ppid= | awk -v root="$1" '{k[$2]=k[$2]" "$1} function w(p,n,i,a){n=split(k[p],a," ");for(i=1;i<=n;i++){print a[i];w(a[i])}} END{w(root)}'; }
for demo in preview tabs; do
  open "$demo" ""
  pane=$(tmux -L "$SMOKE_SOCK" display -p '#{pane_pid}'); host=""
  for p in $(desc "$pane"); do ps -o args= -p "$p" 2> /dev/null | grep -q 'opentui-nvim' && host=$p; done
  tmux -L "$SMOKE_SOCK" send-keys j j; [ -n "$host" ] && kill -9 "$host"; sleep 2
  smoke_keys ":echo 'alive-'.(1+1)" Enter
  smoke_screen | grep -q 'alive-2' || bad "$demo: Neovim is not usable after the host was killed"
  smoke_reject 'E[0-9]+:' > /dev/null || bad "$demo: an error after the host was killed"
  smoke_keys Enter
done
smoke_reject 'E[0-9]+:' > /dev/null || bad "an error on screen"
live_teardown
[ "$fails" -eq 0 ] && echo "live ui_panes_keys: ok" || { echo "live ui_panes_keys: $fails failure(s)"; exit 1; }
