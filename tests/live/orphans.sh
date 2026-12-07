#!/usr/bin/env bash
# Orphan check: after an OpenTUI window closes (or its Neovim goes away), no process of THAT
# Neovim may be left running. Every nvim here carries a unique OT_ORPHAN_TAG in its environment, and
# leftovers are found by that tag in /proc/<pid>/environ, so a host belonging to another Neovim
# (the owner's) is never counted and nothing is ever killed by pattern. The only processes
# killed are the tagged leftovers of this script's own runs, after they are counted.
#
#   close   :OpenTUI demo, q            -> expect 0 left
#   quitwin :OpenTUI demo, :qa!         -> expect 0 left
#   hangup  :OpenTUI demo, tmux server killed (terminal emulator closed) -> reported as `hangup`
#   hangupapp  the same with a `run <app.ts>` window (legend_app fixture)
#   control :terminal sleep, tmux server killed (no OpenTUI at all)      -> same baseline
#   dialogs :OpenTUI demo confirm/input/form each answered or cancelled, then :qa! -> expect 0 left
#   quitdialog :OpenTUI demo input, :qa! with the dialog open        -> expect 0 left
#   panes   :OpenTUI demo table/tree/preview/tabs each closed with q, then :qa! -> expect 0 left
#   quitpane :OpenTUI demo tabs, :qa! with the window open (and a preview request in flight) -> expect 0 left
#   app     :OpenTUI demo app (a ui.app) closed with q, then :qa!       -> expect 0 left
#   quitapp :OpenTUI demo app, :qa! with the app open, a handler call in flight -> expect 0 left
#   hostkill the host is SIGKILLed while the window is open: nvim must stay usable
# Also counted: every `nvim --embed` that was a descendant of the test's own tmux pane while the
# window was open and is still alive afterwards (a child Neovim that outlived its parent), found by
# a process-tree snapshot, so it is counted even when it dropped the tag.
# N runs per case via ORPHAN_RUNS (default 2). Exit 1 when close/quitwin leave anything, or
# when hangup leaves more than control does (the plugin made it worse than plain Neovim).
set -uo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
[ -x "$root/bin/opentui-nvim" ] || { echo "live orphans: binary not built, skipping"; exit 0; }
# shellcheck source=/dev/null
source "$root/tests/smoke/lib.sh"
runs=${ORPHAN_RUNS:-2}
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false }
LUA

tagged() { # pids of processes whose environment carries tag $1
  local p
  for p in /proc/[0-9]*; do
    [ -r "$p/environ" ] || continue
    cat "$p/environ" 2>/dev/null | tr '\0' '\n' | grep -qx "OT_ORPHAN_TAG=$1" && echo "${p#/proc/}"
  done
}
descendants() { # pids below $1 (not $1 itself), from one ps snapshot
  ps -eo pid=,ppid= | awk -v root="$1" '
    { kids[$2] = kids[$2] " " $1 }
    function walk(p, n, i, a) { n = split(kids[p], a, " "); for (i = 1; i <= n; i++) { print a[i]; walk(a[i]) } }
    END { walk(root) }'
}
embed_left() { # of the pids in $1, those still alive that are `nvim --embed`: print them
  local p
  for p in $1; do
    ps -o args= -p "$p" 2>/dev/null | grep -q 'nvim.* --embed' && echo "$p"
  done
}
left_over() { # print leftovers of tag $1 (pid + command), kill them (they are ours), echo count
  local pids n=0
  pids=$(tagged "$1")
  # shellcheck disable=SC2046
  pids=$(printf '%s\n' $pids $(embed_left "$2") | sort -un | tr '\n' ' ')
  for p in $pids; do
    n=$((n + 1)); echo "    left: $(ps -o pid=,ppid=,etime=,args= -p "$p" | cut -c1-150)" >&2
  done
  # shellcheck disable=SC2086
  [ -n "$pids" ] && kill $pids 2>/dev/null
  echo "$n"
}
start() { # start <tag> <cmd...>: nvim in its own tmux server, hermetic, tagged
  local tag=$1; shift
  SMOKE_SOCK="ot-orphan-$tag"
  smoke_start 140 40 env OT_ORPHAN_TAG="$tag" XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" \
    XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" "$@"
}
total_left() { echo "$1" | awk '{s+=$1} END {print s+0}'; }

declare -A result
for case in close quitwin dialogs quitdialog panes quitpane app quitapp hangup hangupapp control hostkill; do
  sum=0
  for i in $(seq 1 "$runs"); do
    tag="$$-$case-$i"
    case $case in
      hangupapp)
        start "$tag" nvim
        smoke_keys ":lua (function(o) return (o._open or o.open) end)(require('opentui'))({'run','$root/ts/test/fixtures/legend_app.ts'},{title='legend demo'})" Enter
        sleep 2.5; smoke_expect 'legend demo' >/dev/null || echo "    (app window not up, run $i)" ;;
      dialogs)
        start "$tag" nvim
        smoke_keys ":OpenTUI demo confirm" Enter; sleep 2; smoke_keys y; sleep 1
        smoke_keys ":OpenTUI demo input" Enter; sleep 2; smoke_keys Escape; sleep 1
        smoke_keys ":OpenTUI demo form" Enter; sleep 2; smoke_keys C-s; sleep 1 ;;
      panes)
        start "$tag" nvim
        for kind in table tree preview tabs; do
          smoke_keys ":OpenTUI demo $kind" Enter; sleep 2.5; smoke_keys q; sleep 1
        done ;;
      app)
        start "$tag" nvim
        smoke_keys ":OpenTUI demo app" Enter; sleep 2.5; smoke_expect 'Hello from Lua' >/dev/null || echo "    (app not up, run $i)"
        smoke_keys c; sleep 0.5; smoke_keys q; sleep 1 ;;
      quitapp) start "$tag" nvim; smoke_keys ":OpenTUI demo app" Enter; sleep 2.5; smoke_keys c; smoke_expect 'Hello from Lua' >/dev/null || echo "    (app not up in $case run $i)" ;;
      quitpane) start "$tag" nvim; smoke_keys ":OpenTUI demo tabs" Enter; sleep 1.5; smoke_keys 3; sleep 0.3; smoke_expect 'Session manager' >/dev/null || echo "    (tabs not up in $case run $i)" ;;
      quitdialog) start "$tag" nvim; smoke_keys ":OpenTUI demo input" Enter; sleep 2.5; smoke_expect 'New branch' >/dev/null || echo "    (dialog not up in $case run $i)" ;;
      control) start "$tag" nvim; smoke_keys ":terminal sleep 600" Enter; sleep 1 ;;
      *) start "$tag" nvim; smoke_keys ":OpenTUI demo" Enter; sleep 2.5; smoke_expect 'OpenTUI demo' >/dev/null || echo "    (window not up in $case run $i)" ;;
    esac
    pane=$(tmux -L "$SMOKE_SOCK" display -p '#{pane_pid}' 2>/dev/null)
    tree=$([ -n "$pane" ] && descendants "$pane" | tr '\n' ' ')
    case $case in
      close) smoke_keys q; sleep 1; smoke_keys ":qa!" Enter ;;
      quitwin | quitdialog | quitpane | quitapp) smoke_keys C-\\ C-n; smoke_keys ":qa!" Enter ;;
      dialogs | panes | app) smoke_keys ":qa!" Enter ;;
      hangup | hangupapp | control) smoke_stop ;;
      hostkill)
        host=$(tagged "$tag" | while read -r p; do ps -o pid=,args= -p "$p"; done | awk '/opentui-nvim/ {print $1; exit}')
        [ -n "$host" ] && kill -9 "$host"
        sleep 1.5
        smoke_screen | grep -E 'E[0-9]+:' && echo "    (error on screen after host kill, run $i)"
        smoke_keys ":echo 'alive'" Enter
        smoke_expect 'alive' >/dev/null || echo "    FAIL nvim unusable after the host was killed (run $i)"
        smoke_keys C-\\ C-n; smoke_keys ":qa!" Enter ;;
    esac
    sleep 1.5
    n=$(left_over "$tag" "$tree")
    sum=$((sum + n))
    smoke_stop
  done
  result[$case]=$sum
  echo "orphans $case: $sum leftover process(es) over $runs run(s)"
done
rm -rf "$tmp"
rc=0
[ "${result[close]}" -eq 0 ] || { echo "FAIL: close left processes behind"; rc=1; }
[ "${result[quitwin]}" -eq 0 ] || { echo "FAIL: quitting with the window open left processes behind"; rc=1; }
[ "${result[dialogs]}" -eq 0 ] || { echo "FAIL: answering or cancelling a dialog left processes behind"; rc=1; }
[ "${result[quitdialog]}" -eq 0 ] || { echo "FAIL: quitting with a dialog open left processes behind"; rc=1; }
[ "${result[panes]}" -eq 0 ] || { echo "FAIL: closing a table, tree, preview or tabs window left processes behind"; rc=1; }
[ "${result[quitpane]}" -eq 0 ] || { echo "FAIL: quitting with a tabs window open left processes behind"; rc=1; }
[ "${result[app]}" -eq 0 ] || { echo "FAIL: closing an app window left processes behind"; rc=1; }
[ "${result[quitapp]}" -eq 0 ] || { echo "FAIL: quitting with an app window open left processes behind"; rc=1; }
[ "${result[hostkill]}" -eq 0 ] || { echo "FAIL: killing the host left processes behind"; rc=1; }
[ "${result[hangupapp]}" -le "${result[control]}" ] || { echo "FAIL: hangup with an app window leaves more than plain Neovim"; rc=1; }
[ "${result[hangup]}" -le "${result[control]}" ] || { echo "FAIL: hangup leaves more than plain Neovim (${result[hangup]} > ${result[control]})"; rc=1; }
[ "$rc" -eq 0 ] && echo "live orphans: ok"
exit "$rc"
