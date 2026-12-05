#!/usr/bin/env bash
# Live check in the real config for wave E, on catppuccin, ashes and one_light:
# (1) a filter list: `/` narrows rows as you type, the query line shows `N of M`, Enter keeps it, Esc clears it;
# (2) a danger key with marked rows names every marked row;
# (3) a tree table: a cell of its own colour, an intro line, a fold, `S` reverses, legend in contrast;
# (4) a page viewer app on MdView: Tab picks a link, Enter follows it, H goes back;
# (5) h:add_tab / h:remove_tab on an open tabs window.
# Every state is checked at 4.5:1 (tests/live/cells.py). The base46 cache is copied so switching
# themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_wave_e: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
live_nvim 150 40
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
plain() { colors | sed 's/\x1b\[[0-9;:]*m//g'; }
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
fail() { echo "  FAIL $*"; plain; live_teardown; exit 1; }
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; plain; live_teardown; exit 1; }
  sed "s/^/  [$2] /" "$LIVE_TMP/contrast.txt"
}
need() { case "$(plain)" in *"$1"*) ;; *) fail "expected '$1' ($2)" ;; esac; }
never() { case "$(plain)" in *"$1"*) fail "did not expect '$1' ($2)" ;; *) ;; esac; }

cat > "$LIVE_TMP/filter.lua" <<LUA
_G.otn_marks = nil
_G.otn_filter = require("opentui.ui").list {
  id = "wave_e.filter", title = "Docs", search = "filter", multi = true, select_desc = "open",
  on_select = function() end, on_action = function(a, ctx) _G.otn_marks = vim.deepcopy(ctx.marked) end,
  keys = { { key = "D", desc = "remove", action = "remove", danger = true } },
  sections = {
    { id = "lua", title = "Lua", rows = { { id = "r1", label = "string functions" }, { id = "r2", label = "table functions" }, { id = "r3", label = "os library" } } },
    { id = "js", title = "JavaScript", rows = { { id = "r4", label = "Array.prototype.map" }, { id = "r5", label = "String.prototype.trim" } } },
  },
}
LUA
cat > "$LIVE_TMP/table.lua" <<LUA
_G.otn_table = require("opentui.ui").table {
  id = "wave_e.table", title = "Processes", multi = true, search = true,
  intro = { "3 processes", { segs = { { "1 zombie", "warn" } } } },
  columns = { { id = "name", title = "name", fill = true }, { id = "kind", title = "kind" }, { id = "mem", title = "mem", align = "right" } },
  rows = {
    { id = "p1", cells = { name = "nvim", kind = "nvim", mem = "90" }, sort = { mem = 90 }, cell_hl = { kind = "ok" }, expanded = true,
      children = { { id = "p2", cells = { name = "typescript-language-server", kind = "lsp", mem = "30" }, sort = { mem = 30 }, cell_hl = { kind = "danger" } },
                   { id = "p3", cells = { name = "bun", kind = "job", mem = "5" }, sort = { mem = 5 }, cell_hl = { kind = "warn" } } } },
    { id = "p4", cells = { name = "zombie", kind = "zombie", mem = "0" }, sort = { mem = 0 }, hl = "warn" },
  },
  on_select = function() end,
}
LUA
cat > "$LIVE_TMP/viewer.lua" <<LUA
_G.otn_viewer = require("opentui.ui").app { id = "wave_e.viewer", title = "Pages", entry = "$root/tests/live/fixtures/mdview_app.tsx", args = {}, handlers = {} }
LUA
cat > "$LIVE_TMP/tabs.lua" <<LUA
_G.otn_tabs = require("opentui.ui").tabs {
  id = "wave_e.tabs", title = "Windows",
  tabs = { { id = "a", title = "Alpha", spec = { rows = { { id = "n1", label = "alpha node" } } } },
           { id = "b", title = "Beta", spec = { rows = { { id = "n2", label = "beta node" } } } } },
}
LUA

for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"

  # (1) filter list
  smoke_keys ":luafile $LIVE_TMP/filter.lua" Enter
  sleep 2
  need 'string functions' "filter list opens"
  need '/ filter' "legend says filter"
  smoke_keys /
  smoke_keys s t r
  sleep 0.6
  need '/str' "query line"
  need '2 of 5' "match count"
  never 'os library' "filtered away"
  need '⏎ keep' "prompt legend"
  contrast "$theme" "filter prompt"
  smoke_keys Enter
  sleep 0.4
  need '/str' "kept query"
  need 'esc clear filter' "legend after keeping"
  smoke_keys Escape
  sleep 0.4
  need 'os library' "Esc clears the filter"
  # (2) danger key names every marked row
  smoke_keys j Space j Space D
  sleep 1.5
  need '2 marked rows:' "danger confirm counts the marks"
  need 'string functions' "confirm names the first"
  need 'table functions' "confirm names the second"
  contrast "$theme" "danger confirm with marks"
  smoke_keys n
  sleep 0.8
  smoke_keys q
  sleep 1

  # (3) tree table
  smoke_keys ":luafile $LIVE_TMP/table.lua" Enter
  sleep 2
  need '3 processes' "table intro"
  need '1 zombie' "styled intro"
  need '▾ nvim' "fold chevron"
  need 'typescript-language-server' "child row"
  contrast "$theme" "tree table, cell colours and intro"
  smoke_keys j j S
  sleep 0.5
  need 'S reverse' "legend lists S"
  smoke_keys Tab
  sleep 0.5
  contrast "$theme" "tree table after a fold and S"
  smoke_keys q
  sleep 1

  # (4) page viewer
  smoke_keys ":luafile $LIVE_TMP/viewer.lua" Enter
  sleep 3
  need 'Page A' "viewer opens"
  contrast "$theme" "page viewer"
  smoke_keys Tab Enter
  sleep 1
  need 'Page B' "Tab then Enter follows the link"
  smoke_keys H
  sleep 1
  need 'Page A' "H goes back"
  smoke_keys q
  sleep 1

  # (5) tabs added and removed while open
  smoke_keys ":luafile $LIVE_TMP/tabs.lua" Enter
  sleep 2
  need 'Alpha' "tabs open"
  rx "luaeval('(function() _G.otn_tabs:add_tab { id = \"g\", title = \"Gamma\", spec = { rows = { { id = \"n3\", label = \"gamma node\" } } }, select = true } return 1 end)()')" >/dev/null
  sleep 1
  need '3 Gamma' "added tab on the strip"
  need 'gamma node' "added tab selected"
  contrast "$theme" "tabs after add_tab"
  rx "luaeval('(function() _G.otn_tabs:remove_tab(\"g\") return 1 end)()')" >/dev/null
  sleep 1
  never 'Gamma' "removed tab is gone"
  smoke_keys q
  sleep 1
done
rm -f "$LIVE_TMP/contrast.txt"
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_wave_e: ok"
