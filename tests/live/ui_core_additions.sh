#!/usr/bin/env bash
# Live check in the real config: the core additions of the plan, steps 1-3. A confirm at level warn
# and danger (glyph in the title, `ui.confirm.yn`), a notice that stays until `User CapsLockOff`
# (dismiss_on) and goes with it, a focusable toast with a keys table and its legend, and the legend
# at the bottom, the top and nowhere. On catppuccin (dark), ashes (muted dark) and one_light every
# text cell of title, body and legend reads at 4.5:1 or better. The base46 cache is copied (not
# linked) so switching themes never touches the real one.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
# NVIM_CONFIG_REPO: the nvim config checkout that has scripts/live_lib.sh (default ~/.config/nvim).
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live ui_core_additions: binary not built, skipping"; exit 0; }
live_setup
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
# The config may already have loaded its own copy of opentui.nvim: drop it so the one under test
# (first on the runtimepath) is the one the cases use.
cat > "$LIVE_TMP/cases.lua" <<'LUA'
local root = "__ROOT__"
for name in pairs(package.loaded) do
  if name:match "^opentui" then
    package.loaded[name] = nil
  end
end
-- package.preload wins over lazy.nvim's own loader, so every opentui module comes from `root`
for _, file in ipairs(vim.fn.globpath(root .. "/lua", "opentui/**/*.lua", false, true)) do
  local name = file:sub(#root + 6, -5):gsub("/", "."):gsub("%.init$", "")
  package.preload[name] = function(...)
    return assert(loadfile(file))(name, ...)
  end
end
local ui = require "opentui.ui"
_G.said = {}
_G.case = {}
local function choices()
  return { { key = "y", label = "go on" }, { key = "n", label = "stop", default = true } }
end
function case.warn()
  ui.confirm { id = "live.warn", title = "Heads up", level = "warn", lines = { "The cache is stale." },
    choices = choices(), on_choice = function(k) table.insert(_G.said, "warn:" .. tostring(k)) end }
end
function case.danger()
  ui.confirm { id = "live.danger", title = "Discard", level = "danger", lines = { "3 files will be lost." },
    choices = choices(), on_choice = function(k) table.insert(_G.said, "danger:" .. tostring(k)) end }
end
function case.yn()
  ui.confirm.yn("Delete 3 files?", function(k) table.insert(_G.said, "yn:" .. tostring(k)) end, { level = "danger", title = "Delete" })
end
function case.caps()
  _G.caps = ui.notice({ "caps lock is on" }, { level = "warn", position = "top_right", timeout_ms = false,
    dismiss_on = { event = "User CapsLockOff" }, on_close = function(r) table.insert(_G.said, "caps:" .. r) end })
end
function case.toast()
  _G.tst = ui.toast({ "2 files saved" }, { level = "ok", timeout_ms = false, focusable = true,
    keys = { { key = "<CR>", desc = "open", action = "open" }, { key = "s", desc = "stage", action = "stage" } },
    on_action = function(a) table.insert(_G.said, "act:" .. a) end,
    on_close = function(r) table.insert(_G.said, "toast:" .. r) end })
end
function case.legend(pos)
  require("opentui.config").resolve { auto_build = false, legend = { position = pos } }
end
LUA
sed -i "s|__ROOT__|$root|" "$LIVE_TMP/cases.lua"
live_nvim 160 44
srv="$LIVE_TMP/server"
smoke_keys ":call writefile([v:servername], '$srv')" Enter
rx() { nvim --server "$(cat "$srv")" --remote-expr "$1"; }
colors() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
smoke_keys ":set rtp^=$root" Enter
smoke_keys ":runtime plugin/opentui.lua" Enter
smoke_keys ":luafile $LIVE_TMP/cases.lua" Enter
sleep 1
switch_theme() {
  rx "luaeval('(function() require(\"nvconfig\").base46.theme=\"$1\"; require(\"base46\").load_all_highlights() return 1 end)()')" >/dev/null
  sleep 1.5
}
said() {
  if rx "luaeval('table.concat(_G.said, \" \")')" | grep -qE -- "$1"; then echo "  ok    said /$1/"; return 0; fi
  echo "  FAIL  expected /$1/ among:"; rx "luaeval('table.concat(_G.said, \" \")')" | sed 's/^/        |/'; live_teardown; exit 1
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
# the top border row of the float on screen (the first line with a left-top corner)
top_row() { colors | sed 's/\x1b\[[0-9;:]*m//g' | grep -m1 '╭'; }
bottom_row() { colors | sed 's/\x1b\[[0-9;:]*m//g' | grep -m1 '╰'; }

for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"
  rx "luaeval('(function() _G.said = {}; return 1 end)()')" >/dev/null

  echo "-- confirm, level warn"
  smoke_keys ":lua case.legend('bottom')" Enter
  smoke_keys ":lua case.warn()" Enter; sleep 2
  smoke_expect '⚠ Heads up'
  smoke_expect 'The cache is stale'
  smoke_expect 'esc/q cancel'
  smoke_reject 'E[0-9]+:'
  contrast "$theme" "confirm warn"
  smoke_keys y; sleep 1; said 'warn:y'

  echo "-- confirm, level danger"
  smoke_keys ":lua case.danger()" Enter; sleep 2
  smoke_expect '✖ Discard'
  smoke_expect '3 files will be lost'
  contrast "$theme" "confirm danger"
  smoke_keys n; sleep 1; said 'danger:n'

  echo "-- confirm.yn"
  smoke_keys ":lua case.yn()" Enter; sleep 2
  smoke_expect 'Delete 3 files'
  smoke_expect 'y +yes'
  contrast "$theme" "confirm.yn"
  smoke_keys Escape; sleep 1; said 'yn:nil'

  echo "-- legend at the top, then nowhere"
  smoke_keys ":lua case.legend('top')" Enter
  smoke_keys ":lua case.warn()" Enter; sleep 2
  top_row | grep -q 'Heads up.*cancel' || fail "legend=top: the top border has no legend: $(top_row)"
  bottom_row | grep -q 'cancel' && fail "legend=top: the bottom border still has the legend"
  echo "  ok    legend at the top"
  contrast "$theme" "legend top"
  smoke_keys n; sleep 1
  smoke_keys ":lua case.legend('none')" Enter
  smoke_keys ":lua case.warn()" Enter; sleep 2
  smoke_expect 'Heads up'
  smoke_reject 'esc/q cancel'
  echo "  ok    no legend"
  smoke_keys n; sleep 1
  smoke_keys ":lua case.legend('bottom')" Enter

  echo "-- notice until an event"
  smoke_keys ":lua case.caps()" Enter; sleep 1
  smoke_expect 'caps lock is on'
  smoke_expect '⚠'
  contrast "$theme" "caps notice"
  smoke_keys ":doautocmd User CapsLockOn" Enter; sleep .5
  smoke_expect 'caps lock is on'
  smoke_keys ":doautocmd User CapsLockOff" Enter; sleep .7
  smoke_reject 'caps lock is on'
  said 'caps:event'

  echo "-- focusable toast with keys"
  smoke_keys ":lua case.toast()" Enter; sleep 1
  smoke_expect '2 files saved'
  smoke_expect '⏎ open'
  smoke_expect 's stage'
  smoke_expect 'q close'
  contrast "$theme" "toast keys"
  smoke_keys s; sleep .5; said 'act:stage'
  smoke_keys q; sleep .7
  smoke_reject '2 files saved'
  said 'toast:quit'
  smoke_reject 'E[0-9]+:'
  report "$theme"
done
live_teardown
echo "live ui_core_additions: ok"
