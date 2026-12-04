#!/usr/bin/env bash
# Adversarial live check of ui.app handlers, resize, crash and focus, in a real Neovim (hermetic:
# the plugin only, no user config; the owner-config confirm.sync check is tests/live/ui_app.sh).
# Written from design/docs/05-rpc-protocol.md (call, resize_request) and DECISIONS.md (ui.app):
#   - an unknown handler, one that throws, one that returns a function or a cycle: the app gets an
#     error and Lua stays up; `__index` is not a handler
#   - a handler that waits 5 s with vim.wait does not freeze Neovim (it answers remote calls)
#   - resize clamps (500x500 -> at most columns-2 by lines-cmdheight-3; 1x1 -> 28x6)
#   - the app dying mid-call: Lua says so, on_close gets "error"/exit reason, nothing is left behind
#   - on_close fires once
# Usage: tests/live/ui_app_adversarial.sh [probe.tsx]   (default: tests/live/fixtures/probe_app.tsx)
set -uo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_app_adversarial: binary not built, skipping"; exit 0; }
# shellcheck source=/dev/null
source "$root/tests/smoke/lib.sh"
entry=${1:-$root/tests/live/fixtures/probe_app.tsx}
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
tag="otadv-$$"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
_G.closed = {}
_G.calls = {}
function _G.open_entry(path)
  return require("opentui.ui").app { id = "bad", entry = path, on_close = function(r) table.insert(_G.closed, "bad:" .. tostring(r)) end }
end
function _G.open_probe()
  return require("opentui.ui").app {
    id = "probe",
    title = "Probe",
    entry = "$entry",
    args = { who = "tester" },
    handlers = {
      ok = function(p) table.insert(_G.calls, "ok"); return { got = p } end,
      throw = function() table.insert(_G.calls, "throw"); error("boom from handler") end,
      fn = function() return function() end end,
      cyc = function() local t = {}; t.self = t; return t end,
      slow = function() table.insert(_G.calls, "slow"); vim.wait(5000); return "late" end,
      busy = function() table.insert(_G.calls, "busy"); local t = vim.uv.hrtime(); while vim.uv.hrtime() - t < 3e9 do end; return "spun" end,
    },
    on_close = function(reason) table.insert(_G.closed, tostring(reason)) end,
  }
end
LUA
srv="$tmp/server"
check() { # check <desc> <cmd...>
  local d=$1; shift
  if "$@"; then echo "  ok    $d"; else echo "  FAIL  $d"; smoke_screen | sed 's/^/        |/'; rc=1; fi
}
rc=0
echo "-- ui.confirm.sync with no UI attached (headless) must not hang (03-lua-api: a vim.fn.confirm replacement)"
for r in opentui popup; do
  cat > "$tmp/hl.lua" <<HL
require("opentui.ui").confirm.sync({ title = "x", renderer = "$r", choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } } })
HL
  timeout 15 env XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" nvim --headless -c "luafile $tmp/hl.lua" -c qa >/dev/null 2>&1
  hrc=$?
  check "headless confirm.sync (renderer $r) returns instead of waiting for ever (rc $hrc; 124 = hung)" test "$hrc" != 124
done
rx() { nvim --server "$srv" --remote-expr "$1" 2>&1; }
screen_has() { smoke_screen | grep -qE -- "$1"; }
wait_for() { local _; for _ in $(seq 1 "${2:-20}"); do screen_has "$1" && return 0; sleep 0.25; done; return 1; }
# shellcheck disable=SC2329
screen_lacks() { ! smoke_screen | grep -qE -- "$1"; }
tagged() { local p; for p in /proc/[0-9]*; do [ -r "$p/environ" ] 2>/dev/null || continue; tr '\0' '\n' < "$p/environ" 2>/dev/null | grep -qx "OT_ADV_TAG=$tag" && echo "${p#/proc/}"; done; }

smoke_start 140 40 env OT_ADV_TAG="$tag" XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim --listen "$srv"
sleep 1
open() { smoke_keys ":lua open_probe()" Enter; sleep 3; }
open
check "the probe app is up" screen_has 'res: none'
check "args reach the app as one object" screen_has 'args: \{"who":"tester"\}'

echo "-- handler results"
smoke_keys 1; sleep 1;  check "ok handler answers with data" screen_has 'res: OK \{"got":\{"a":1\}\}'
smoke_keys 2; sleep 1;  check "a handler that throws is an error in the app" screen_has 'res: ERR .*boom from handler'
smoke_keys 3; sleep 1;  check "an unknown handler is an error naming the declared ones" screen_has 'res: ERR unknown handler "nope"'
smoke_keys 4; sleep 1;  check "a function result is an error, not a crash" screen_has 'res: ERR .*not data'
smoke_keys 5; sleep 1;  check "a cyclic result is an error, not a crash" screen_has 'res: ERR .*(contains itself|not data)'
smoke_keys i; sleep 1;  check "__index is not a handler" screen_has 'res: ERR unknown handler "__index"'
check "the window is still open after all errors" screen_has 'res: ERR'
smoke_reject 'E[0-9]+:' >/dev/null || { echo "  FAIL  E-error on screen"; rc=1; }
check "nvim answers remotely" test "$(rx '1+1')" = 2

echo "-- a slow handler (vim.wait 5 s) does not freeze Neovim"
smoke_keys 6
sleep 1
t0=$(date +%s.%N)
out=$(timeout 3 nvim --server "$srv" --remote-expr '2+2' 2>&1)
t1=$(date +%s.%N)
check "remote-expr answers while the handler waits (got '$out' in $(printf '%.2f' "$(echo "$t1 - $t0" | bc)")s)" test "$out" = 4
sleep 6
echo "  (after the 5 s wait)"
smoke_screen | grep -E 'res:' | sed 's/^/        |/'

echo "-- a busy-looping handler (3 s): Neovim is unavailable only while it spins, and recovers"
smoke_keys 7
sleep 5
check "nvim recovered after the spin" test "$(rx '3+3')" = 6
smoke_screen | grep -E 'res:' | sed 's/^/        |/'

echo "-- resize clamps"
smoke_keys 8; wait_for "res: OK .*width" 20
smoke_screen | grep -E 'res:' | sed 's/^/        |/'
check "500x500 is clamped to columns-2 by lines-cmdheight-3 (138x36)" bash -c "$(declare -f smoke_screen screen_has); SMOKE_SOCK=$SMOKE_SOCK; screen_has 'res: OK .*\"width\":138' && screen_has 'res: OK .*\"height\":36'"
smoke_keys 9; sleep 1.5
fh=$(rx 'luaeval("(function() for _, w in ipairs(vim.api.nvim_list_wins()) do local c = vim.api.nvim_win_get_config(w); if c.relative ~= \"\" then return c.height end end return -1 end)()")')
check "1x1 is raised to 28x6: the float is 6 rows high (got $fh)" test "$fh" = 6
smoke_screen | sed 's/^/        |/' | head -12

smoke_keys 8; sleep 1.5
echo "-- the app dies mid-call (the handler it is waiting on takes 5 s)"
smoke_keys k
sleep 7
check "the window is gone" screen_lacks 'Probe'
check "on_close fired exactly once" test "$(rx 'len(luaeval("_G.closed"))')" = 1
echo "        closed=$(rx 'luaeval("table.concat(_G.closed, \",\")")')"
echo "        messages:"; rx 'execute("messages")' | sed 's/^/        m|/'
check "nvim is still alive" test "$(rx '5+5')" = 10
sleep 6
left=$(for p in $(tagged); do ps -o pid=,args= -p "$p"; done | grep -v 'nvim --listen' | grep -c 'opentui-nvim' || true)
check "no opentui-nvim host left behind (found $left)" test "$left" = 0

echo "-- entries that cannot load"
printf 'export default 42;\n' > "$tmp/notfn.tsx"
printf 'import {{{ nope\n' > "$tmp/syntax.tsx"
printf 'export default function main() { throw new Error("entry exploded"); }\n' > "$tmp/throws.tsx"
: > "$tmp/c/state_marker"
for f in notfn syntax; do
  smoke_keys ":lua open_entry('$tmp/$f.tsx')" Enter; sleep 3.5
  echo "  [$f] screen:"; smoke_screen | grep -v '^~* *$' | head -8 | sed 's/^/        |/'
  smoke_keys Enter; smoke_keys Escape
  echo "  [$f] closed=$(rx 'luaeval("table.concat(_G.closed, \",\")")')"
done
smoke_keys ":lua open_entry('$tmp/missing.tsx')" Enter; sleep 1
echo "  [missing] screen bottom:"; smoke_screen | tail -4 | sed 's/^/        |/'
smoke_keys Enter
echo "-- reopen after a crash works, and closing with q fires on_close once more"
open
check "the app opens again" screen_has 'res: none'
smoke_keys q; sleep 1
check "on_close fired for q (last reason is quit)" test "$(rx 'luaeval("_G.closed[#_G.closed]")')" = quit
echo "        closed=$(rx 'luaeval("table.concat(_G.closed, \",\")")')"

echo "-- an entry whose component throws while rendering: the window must end (q or exit), not stay up"
smoke_keys ":lua open_entry('$tmp/throws.tsx')" Enter; sleep 4
smoke_keys q; sleep 1.5
nbad=$(rx 'luaeval("#vim.tbl_filter(function(r) return r:find(\"^bad:\") ~= nil end, _G.closed)")')
check "on_close fired for all three bad entries incl. the render error (got $nbad of 3)" test "$nbad" = 3
smoke_keys ":qa!" Enter
sleep 2
smoke_stop
sleep 4
left=$(tagged 2>/dev/null | wc -l)
for p in $(tagged 2>/dev/null); do ps -o pid=,stat=,args= -p "$p" | cut -c1-150 | sed 's/^/        left: /'; done
check "nothing tagged left after :qa! (left $left)" test "$left" = 0
smoke_rmdir "$tmp"
exit $rc
