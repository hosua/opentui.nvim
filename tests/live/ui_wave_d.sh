#!/usr/bin/env bash
# Live check in the real config for wave D: on catppuccin (dark), ashes (muted dark) and one_light,
# (1) a grouped, inline list with a `dim` row and a disabled row reads at 4.5:1 in title, legend
# and body (dim was 1.5:1 on catppuccin); (2) an app whose title is set to danger with
# h:set_title(text, { danger = true }) stays red (hue within reach of the danger token, not pale)
# and reads at 4.5:1; (3) a plain retitle puts the normal title back; (4) closing the list returns
# the cursor to the window it was opened from. Colours need `tmux capture-pane -e`; the base46 cache
# is copied so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_wave_d: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
live_nvim 160 44
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
fail() { echo "  FAIL $*"; live_teardown; exit 1; }
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
  sed "s/^/  [$2] /" "$LIVE_TMP/contrast.txt"
}

cat > "$LIVE_TMP/open_list.lua" <<LUA
local ui = require "opentui.ui"
_G.otn_origin = vim.api.nvim_get_current_win()
_G.otn_list = ui.list {
  id = "wave_d.list", title = "Keymaps", section_style = "inline", columns = 1,
  row_columns = { mode = 5, lhs_max = 22 }, label_min = 24, intro_title = "How to read this list",
  intro = { { segs = { { "n", "mode" }, { "ormal", "desc" }, { " · ", "desc", true }, { "<C-x>", "key" }, { " Ctrl+x", "desc" } } } },
  select_desc = "jump", on_select = function() end,
  sections = { { id = "a", title = "Custom", subtitle = "lua/mappings.lua", groups = {
    { id = "g1", title = "General", rows = {
      { id = "r1", mode = "n", lhs = ";", label = "enter command mode" },
      { id = "r2", mode = "n", lhs = "<leader>q", label = "dim row: set by a plugin", hl = "dim" },
      { id = "r3", mode = "i", lhs = "<C-s>", label = "disabled row: not available here", disabled = true } } } } } },
}
LUA
cat > "$LIVE_TMP/open_app.lua" <<LUA
_G.otn_app = require("opentui.ui").app { id = "wave_d.app", title = "Hello app", entry = "$root/ts/examples/hello-app/app.tsx", args = {}, handlers = {} }
LUA

for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"

  smoke_keys ":luafile $LIVE_TMP/open_list.lua" Enter
  sleep 2
  smoke_expect 'How to read this list'
  smoke_expect 'Custom \(3\)  ·  lua/mappings.lua'
  smoke_expect 'General'
  smoke_expect 'jump'
  contrast "$theme" "grouped list, dim and disabled rows"
  smoke_keys j j j
  contrast "$theme" "grouped list, a group title selected"
  smoke_keys q
  sleep 1
  smoke_reject 'How to read this list'
  [ "$(rx "luaeval('vim.api.nvim_get_current_win() == _G.otn_origin')")" = "v:true" ] \
    || [ "$(rx "luaeval('tostring(vim.api.nvim_get_current_win() == _G.otn_origin)')")" = "true" ] \
    || fail "closing the list did not return the cursor to the window it was opened from"

  smoke_keys ":luafile $LIVE_TMP/open_app.lua" Enter
  sleep 2.5
  smoke_expect 'Hello app'
  contrast "$theme" "app"
  rx "luaeval('(function() _G.otn_app:set_title(\"Delete everything?\", { danger = true }) return 1 end)()')" >/dev/null
  sleep 1
  smoke_expect 'Delete everything\?'
  contrast "$theme" "app, danger title"
  # the danger title keeps a red hue: its foreground is red-dominant, not a pale pink or the text colour
  colors > "$LIVE_TMP/danger.txt"
  python3 -I - "$root/tests/live" "$LIVE_TMP/danger.txt" <<'PY' || fail "the danger title is not red on $theme"
import sys, importlib.util
spec = importlib.util.spec_from_file_location("cells", sys.argv[1] + "/cells.py")
cells = importlib.util.module_from_spec(spec); spec.loader.exec_module(cells)
rows = cells.parse(open(sys.argv[2]).read())
for r in rows:
    line = "".join(c[0] for c in r)
    if "Delete everything?" in line:
        fgs = [c[1] for c in r if c[0].strip() and c[1] and c[0] in "Delete everything?"]
        r_, g_, b_ = max(fgs, key=lambda f: f[0] - max(f[1], f[2]))
        print(f"  [danger title] fg rgb {r_},{g_},{b_}")
        sys.exit(0 if r_ > 1.3 * g_ and r_ > 1.3 * b_ else 1)
sys.exit(1)
PY
  rx "luaeval('(function() _G.otn_app:set_title(\"Hello app\") return 1 end)()')" >/dev/null
  sleep 1
  plain=$(colors | sed 's/\x1b\[[0-9;:]*m//g')
  case "$plain" in *'Hello app'*) ;; *) fail "the plain retitle did not show" ;; esac
  contrast "$theme" "app, plain title again"
  smoke_keys q
  sleep 1
  smoke_reject 'Hello app'
done
rm -f "$LIVE_TMP/contrast.txt" "$LIVE_TMP/danger.txt"
smoke_reject 'E[0-9]+:'
live_teardown
echo "live ui_wave_d: ok"
