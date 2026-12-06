#!/usr/bin/env bash
# Live check: the cells of a list row that a search matched read at 4.5:1 against what is under them,
# on catppuccin, ashes and one_light (a match painted light-on-yellow was 2.1-2.9:1 on the light themes).
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_match: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
live_nvim 120 30
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
cat > "$LIVE_TMP/open_list.lua" <<LUA
_G.otn_list = require("opentui.ui").list {
  id = "match.list", title = "Keymaps", section_style = "inline", columns = 1, search = true, %SEARCH%
  row_columns = { mode = 5, lhs_max = 22 }, select_desc = "jump", on_select = function() end,
  sections = { { id = "a", title = "Custom", groups = { { id = "g1", title = "General", rows = {
    { id = "r1", mode = "n", lhs = "<leader>a", label = "local alpha" },
    { id = "r2", mode = "n", lhs = "<leader>b", label = "other beta" },
    { id = "r3", mode = "i", lhs = "<leader>c", label = "local gamma" } } } } } },
}
LUA
for search in "" 'search_mode = "filter",'; do
for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  sed "s/%SEARCH%/$search/" "$LIVE_TMP/open_list.lua" > "$LIVE_TMP/o.lua"
  smoke_keys ":luafile $LIVE_TMP/o.lua" Enter
  sleep 2
  sleep 1
  smoke_keys / l o c a l
  [ -z "$search" ] && { smoke_keys Enter; }
  sleep 1
  colors > "$LIVE_TMP/m.txt"; [ -n "${DEBUG:-}" ] && sed "s/\x1b\[[0-9;:]*m//g" "$LIVE_TMP/m.txt" | grep -v "^ *$" | head -20
  python3 -I - "$root/tests/live/cells.py" "$LIVE_TMP/m.txt" "$rgb" "$theme/$search" <<'PY' || { echo "  FAIL match cells below 4.5:1"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
import sys, importlib.util
spec = importlib.util.spec_from_file_location("cells", sys.argv[1]); c = importlib.util.module_from_spec(spec); spec.loader.exec_module(c)
default = tuple(int(x) for x in sys.argv[3].split(","))
worst = (99, None)
for r in c.parse(open(sys.argv[2]).read()):
    line = "".join(x[0] for x in r)
    if "local" not in line or "\u2502" not in line: continue
    i = line.index("local")
    for ch, fg, bg, _b, rev in r[i:i + 5]:
        if fg is None: continue
        b = bg or default
        if rev: fg, b = b, fg
        v = c.cr(fg, b)
        if v < worst[0]: worst = (v, (ch, fg, b))
print(f"  [{sys.argv[4]}] lowest match cell {worst[0]:.2f} {worst[1]}")
sys.exit(0 if worst[0] >= 4.5 else 1)
PY
  smoke_keys Escape q
  sleep 1
done
done
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_match: ok"
