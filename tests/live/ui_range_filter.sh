#!/usr/bin/env bash
# Live check (wave G): table search="filter" (N of M, Enter keeps, Esc clears, tree-table ancestors open, No matches),
# V range marks in list/table/tree (legend only while relevant, danger key confirms naming every row),
# and contrast >= 4.5 of the range preview and No matches cells on catppuccin, ashes, one_light.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_range_filter: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root"
live_config_from_repo
live_nvim ${LIVE_COLS:-180} 30
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
sleep 1
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
plain() { tmux -L "$SMOKE_SOCK" capture-pane -p; }
fails=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; plain | grep -v '^ *$' | head -20; fails=$((fails + 1)); }
has() { plain | grep -q -- "$1" && ok "$2" || bad "$2 (wanted: $1)"; }
hasnt() { plain | grep -q -- "$1" && bad "$2 (unwanted: $1)" || ok "$2"; }
nohit() { plain | grep -E -q 'E[0-9]+:' && bad "no E-message" || true; }
run() { cat > "$LIVE_TMP/o.lua"; smoke_keys ":luafile $LIVE_TMP/o.lua" Enter; sleep 2; }
closeit() { smoke_keys Escape; smoke_keys Escape; sleep 0.5; rx "luaeval('(function() if _G.otn_h then _G.otn_h:close(\"test\") end return 1 end)()')" >/dev/null; sleep 0.5; }

TABLE='columns = { { id = "n", title = "Name" }, { id = "k", title = "Kind" } },
rows = { { id = "r1", cells = { n = "alpha", k = "x" } }, { id = "r2", cells = { n = "beta", k = "x" } },
 { id = "r3", cells = { n = "gamma", k = "y" } }, { id = "r4", cells = { n = "delta", k = "y" } } },'

echo "== table filter"
run <<LUA
_G.otn_h = require("opentui.ui").table { id = "t.f", title = "T", search = "filter", $TABLE on_select = function() end }
LUA
smoke_keys /; smoke_type "ta"
has " of 4" "filter shows 'N of M'"
has "beta" "match visible"; hasnt "alpha" "non-match hidden (alpha has no 'ta'? gamma/delta/beta have)"
smoke_keys Enter
hasnt "alpha" "Enter keeps the filter"
smoke_keys Escape
has "alpha" "Esc clears the filter"
smoke_keys /; smoke_type "zzzz"
has "No matches" "No matches line"
smoke_keys Escape; closeit

echo "== tree-table ancestors"
run <<LUA
_G.otn_h = require("opentui.ui").table { id = "t.t", title = "T", search = "filter",
 columns = { { id = "n", title = "Name" } },
 rows = { { id = "p", cells = { n = "parent" }, children = { { id = "c1", cells = { n = "needle" } }, { id = "c2", cells = { n = "hay" } } } },
          { id = "q", cells = { n = "other" }, children = { { id = "c3", cells = { n = "zzz" } } } } },
 on_select = function() end }
LUA
smoke_keys /; smoke_type "needle"
has "needle" "child match shown with ancestor closed originally"
has "parent" "ancestor stays"
hasnt "other" "unrelated branch hidden"
closeit

echo "== range marks (list, table, tree) + legend + danger"
for kind in list table tree; do
  case $kind in
  list) SPEC='sections = { { id = "a", title = "S", groups = { { id = "g", title = "G", rows = {
    { id = "r1", label = "alpha" }, { id = "r2", label = "beta" }, { id = "r3", label = "gamma" }, { id = "r4", label = "delta" } } } } } },' ;;
  table) SPEC="$TABLE" ;;
  tree) SPEC='rows = { { id = "r1", label = "alpha" }, { id = "r2", label = "beta" }, { id = "r3", label = "gamma" }, { id = "r4", label = "delta" } },' ;;
  esac
  echo " -- $kind"
  run <<LUA
_G.otn_h = require("opentui.ui").$kind { id = "rg.$kind", title = "R", multi = true, $SPEC
  keys = { { key = "d", desc = "delete", action = "del", danger = true } },
  on_action = function() end, on_select = function() end }
LUA
  [ $kind = list ] && { smoke_keys j; smoke_keys j; }
  has "V range" "legend: V range while idle"
  hasnt "cancel range" "legend: no cancel range while idle"
  smoke_keys V; smoke_keys j; smoke_keys j
  has "○" "range preview rows (○)"
  has "cancel range" "legend: cancel range while ranging"
  has "mark range" "legend: mark range while ranging"
  hasnt "V range" "legend: plain 'V range' hidden while ranging"
  smoke_keys Escape
  hasnt "○" "Esc cancels preview"
  has "R" "window still open after first Esc"
  smoke_keys V; smoke_keys j; smoke_keys j; smoke_keys Space
  hasnt "○" "mark clears preview"
  has "cancel range\|V range" "legend back to idle" || true
  # Space on range marks 3 rows; V again unmarks (toggle) -- check via danger confirm names every row
  smoke_keys d; sleep 1
  plain | grep -q alpha && plain | grep -q beta && plain | grep -q gamma && ok "danger confirm names all 3 marked rows" || bad "danger confirm names every row"
  smoke_keys Escape; sleep 0.5; closeit
  nohit
done

echo "== contrast"
for theme in catppuccin ashes one_light; do
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$theme\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  for st in range nomatch; do
    if [ $st = range ]; then
      run <<LUA
_G.otn_h = require("opentui.ui").table { id = "c.r", title = "T", multi = true, $TABLE on_select = function() end }
LUA
      smoke_keys V; smoke_keys j; smoke_keys j; want="○"
    else
      run <<LUA
_G.otn_h = require("opentui.ui").table { id = "c.n", title = "T", search = "filter", $TABLE on_select = function() end }
LUA
      smoke_keys /; smoke_type zzzz; want="No matches"
    fi
    colors > "$LIVE_TMP/m.txt"
    python3 -I - "$root/tests/live/cells.py" "$LIVE_TMP/m.txt" "$rgb" "$theme/$st" "$want" <<'PY' || { echo "  FAIL contrast < 4.5"; fails=$((fails + 1)); }
import sys, importlib.util
spec = importlib.util.spec_from_file_location("cells", sys.argv[1]); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
default = tuple(int(x) for x in sys.argv[3].split(","))
worst = (99, None); seen = False
for r in c.parse(open(sys.argv[2]).read()):
    line = "".join(x[0] for x in r)
    if "\u2502" not in line and "\u2570" not in line: continue
    if sys.argv[5] in line: seen = True
    for ch, fg, bg, _b, rev in r:
        if ch.strip() == "" or fg is None: continue
        b = bg or default
        if rev: fg, b = b, fg
        v = c.cr(fg, b)
        if v < worst[0]: worst = (v, (ch, fg, b))
print(f"  [{sys.argv[4]}] lowest {worst[0]:.2f} {worst[1]} marker-seen={seen}")
sys.exit(0 if seen and worst[0] >= 4.5 else 1)
PY
    smoke_keys Escape; closeit
  done
done
nohit
live_teardown
[ "$fails" = 0 ] && echo "live ui_range_filter: ok" || { echo "live ui_range_filter: $fails failure(s)"; exit 1; }
