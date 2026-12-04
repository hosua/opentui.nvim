#!/usr/bin/env bash
# ui.confirm.sync in the owner's real config: from a real mapping (<F9>) and from `:lua`, answered
# with y, n and Esc (nil), each time: drawn while it waits, the key reaches it, the value comes back,
# no INSERT mode left behind, the cursor/mode are what they were, and Neovim answers afterwards.
# Written from design/docs/03-lua-api.md ("works from a mapping and :lua"); C-c does nothing, q/Esc cancel.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live confirm_sync_owner: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46" 2>/dev/null || true
live_nvim 150 40
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
rc=0
bad() { echo "  FAIL $*"; smoke_screen | sed 's/^/        |/'; rc=1; }
# the mapping and a probe that records the answer
smoke_keys ":lua _G.otn_ask = function() _G.otn_k = 'unset'; local k = require('opentui.ui').confirm.sync({ title = 'Sure?', lines = { 'really?' }, choices = { { key = 'y', label = 'yes' }, { key = 'n', label = 'no', default = true } } }); _G.otn_k = tostring(k) end" Enter
smoke_keys ":nnoremap <F9> <Cmd>lua _G.otn_ask()<CR>" Enter
smoke_keys ":nnoremap <F10> <Cmd>lua _G.otn_ask(); _G.otn_after = vim.fn.mode()<CR>" Enter

try() { # try <how> <key> <expected>
  local how=$1 key=$2 want=$3
  if [ "$how" = map ]; then smoke_keys F9; else smoke_keys ":lua _G.otn_ask()" Enter; fi
  sleep 2
  smoke_screen | grep -q 'Sure?' || bad "[$how/$key] the dialog is not drawn while sync waits"
  smoke_keys "$key"
  sleep 1.5
  smoke_screen | grep -q 'Sure?' && bad "[$how/$key] the dialog is still on screen after the key"
  local got; got=$(rx "luaeval('_G.otn_k')")
  if [ "$got" = "$want" ]; then echo "  ok    [$how] $key -> $want"; else bad "[$how/$key] answered '$got', wanted '$want'"; fi
  smoke_screen | grep -q 'INSERT' && bad "[$how/$key] INSERT mode left behind"
  smoke_screen | grep -qE 'E[0-9]+:' && bad "[$how/$key] an E-error is on screen"
  [ "$(rx 'mode()')" = n ] || bad "[$how/$key] mode() is '$(rx 'mode()')', not n"
  return 0
}
for how in map lua; do
  try $how y y
  try $how n n
  try $how Escape nil
done
# C-c does nothing here, as everywhere in these windows (house rule): the dialog stays open and the
# wait goes on, however many C-c arrive, one by one or in one burst; then q and Esc cancel (nil).
cc_seq() { # cc_seq <count> <burst|single> <closing key>
  local n=$1 mode=$2 close=$3 i
  smoke_keys F9; sleep 2
  if [ "$mode" = burst ]; then
    # shellcheck disable=SC2046
    smoke_keys $(for i in $(seq 1 "$n"); do printf 'C-c '; done)
  else
    for i in $(seq 1 "$n"); do smoke_keys C-c; done
  fi
  sleep 1
  smoke_screen | grep -q 'Sure?' || bad "[C-c x$n $mode] the dialog closed on C-c"
  [ "$(rx "luaeval('_G.otn_k')")" = unset ] || bad "[C-c x$n $mode] answered '$(rx "luaeval('_G.otn_k')")' on C-c"
  smoke_keys y   # the wait must still be taking keys: y answers
  sleep 1
  if [ "$close" = y ]; then
    [ "$(rx "luaeval('_G.otn_k')")" = y ] && echo "  ok    [C-c x$n $mode] then y -> y" || bad "[C-c x$n $mode] y after C-c answered '$(rx "luaeval('_G.otn_k')")'"
  fi
}
cc_cancel() { # cc_cancel <count> <key>: C-c <count> times, then <key> cancels
  local n=$1 key=$2 i
  smoke_keys F9; sleep 2
  for i in $(seq 1 "$n"); do smoke_keys C-c; done
  sleep 0.5
  smoke_screen | grep -q 'Sure?' || bad "[C-c x$n] the dialog closed on C-c"
  smoke_keys "$key"; sleep 1.5
  smoke_screen | grep -q 'Sure?' && bad "[C-c x$n, $key] the dialog is still open after $key"
  [ "$(rx "luaeval('_G.otn_k')")" = nil ] && echo "  ok    [C-c x$n] then $key -> nil" || bad "[C-c x$n/$key] answered '$(rx "luaeval('_G.otn_k')")'"
  [ "$(rx 'mode()')" = n ] || bad "[C-c x$n/$key] mode() is '$(rx 'mode()')', not n"
}
for n in 1 2 3 5 10; do
  cc_cancel "$n" Escape
done
cc_cancel 1 q
cc_cancel 4 q
cc_seq 3 burst y
cc_seq 2 single y
# the same from `:lua`
smoke_keys ":lua _G.otn_ask()" Enter; sleep 2
smoke_keys C-c; smoke_keys C-c; sleep 0.5
smoke_screen | grep -q 'Sure?' || bad "[lua/C-c] the dialog closed on C-c"
smoke_keys Escape; sleep 1.5
[ "$(rx "luaeval('_G.otn_k')")" = nil ] && echo "  ok    [lua] C-c x2 then Esc -> nil" || bad "[lua/C-c] answered '$(rx "luaeval('_G.otn_k')")'"
# normal editing still works afterwards
smoke_keys i; smoke_type "typed"; smoke_keys Escape
smoke_expect 'typed' || rc=1
live_teardown
[ "$rc" = 0 ] && echo "live confirm_sync_owner: ok" || echo "live confirm_sync_owner: FAIL"
exit "$rc"
