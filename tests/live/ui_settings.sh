#!/usr/bin/env bash
# Live check in the real config: the eight toggles and `:OpenTUI settings` (plan step 3). The settings
# form opens and lists the eight; a key press in it changes a rule, applies at once and is saved to the
# (throwaway) state dir; `reset` deletes the file; with the defaults and with `centered_title`, `icons`
# and `legend_position` off alone a focusable toast is drawn as that rule says. On catppuccin (dark),
# ashes (muted dark) and one_light every text cell reads at 4.5:1 or better with contrast_guard on.
# The base46 cache is copied (not linked) so switching themes never touches the real one.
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
local settings = require "opentui.settings"
_G.said = {}
_G.case = {}
function case.toast()
  _G.tst = ui.toast({ "2 files saved" }, { level = "ok", title = "Saved", timeout_ms = false, focusable = true,
    keys = { { key = "<CR>", desc = "open", action = "open" }, { key = "s", desc = "stage", action = "stage" } },
    on_action = function(a) table.insert(_G.said, "act:" .. a) end,
    on_close = function(r) table.insert(_G.said, "toast:" .. r) end })
end
function case.reset()
  settings.reset()
  require("opentui.config").resolve { auto_build = false }
end
function case.rule(id, value)
  settings.set(id, value)
end
function case.file()
  local fh = io.open(settings.path(), "r")
  if not fh then return "none" end
  local t = fh:read("*a"); fh:close()
  return (t:gsub("%s+", " "))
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
fail() { echo "  FAIL $*"; live_teardown; exit 1; }
lua() { rx "luaeval('$1')"; }
contrast() {
  colors | python3 -I "$root/tests/live/cells.py" "$rgb" > "$LIVE_TMP/contrast.txt" || {
    echo "  FAIL contrast on $1 ($2):"; cat "$LIVE_TMP/contrast.txt"; colors | sed 's/\x1b\[[0-9;:]*m//g'; live_teardown; exit 1; }
  sed "s/^/  [$(echo "$2" | tr ' ,' '__')] /" "$LIVE_TMP/contrast.txt" >> "$LIVE_TMP/contrast.all"
}
report() {
  awk '/min contrast/ { k=$2; v=$5; if (!(k in m) || v+0 < m[k]+0) m[k]=v } END { printf "  lowest on %s:", t; for (k in m) printf " %s %s", k, m[k]; print "" }' t="$1" "$LIVE_TMP/contrast.all"
  rm -f "$LIVE_TMP/contrast.all"
}
top_row() { colors | sed 's/\x1b\[[0-9;:]*m//g' | grep -m1 '╭'; }
bottom_row() { colors | sed 's/\x1b\[[0-9;:]*m//g' | grep -m1 '╰'; }
toast_up() { smoke_keys ":lua case.toast()" Enter; sleep 1; }
toast_down() { smoke_keys q; sleep .7; }

for theme in catppuccin ashes one_light; do
  switch_theme "$theme"
  bg=$(rx "luaeval('require(\"opentui.theme\").resolve().tokens.bg')")
  rgb=$(printf '%d,%d,%d' "0x${bg:1:2}" "0x${bg:3:2}" "0x${bg:5:2}")
  echo "== $theme (bg $bg)"
  smoke_keys ":lua case.reset()" Enter

  echo "-- defaults: icons, bottom legend, centred title"
  toast_up
  smoke_expect '⏎ open'
  smoke_expect 's stage'
  top_row | grep -qE '╭─+ Saved ─+╮' || fail "defaults: the title is not centred: $(top_row)"
  bottom_row | grep -q 'q close' || fail "defaults: no legend in the bottom border: $(bottom_row)"
  contrast "$theme" "defaults"
  toast_down

  echo "-- the settings form"
  smoke_keys ":OpenTUI settings" Enter; sleep 3
  smoke_expect 'OpenTUI settings'
  for label in 'Legend position' 'Key icons' 'Contrast guard' 'Confirm danger keys' 'Centred title' 'Meaning colours' 'Error modal' 'Dialog takeover'; do
    smoke_expect "$label"
  done
  smoke_reject 'E[0-9]+:'
  contrast "$theme" "settings form"
  smoke_keys j; sleep .3
  smoke_keys Space; sleep 1
  [ "$(lua 'tostring(require("opentui.settings").rule("icons"))')" = "false" ] || fail "a key press in the form did not turn icons off ($(lua 'case.file()'))"
  saved=$(lua 'case.file()')
  echo "$saved" | grep -q '"icons": false' || fail "the change was not saved: $saved"
  echo "  ok    a key press changed a rule and saved it"
  smoke_keys q; sleep 1

  echo "-- icons off alone: keys as names"
  toast_up
  smoke_expect 'Enter open'
  smoke_reject '⏎ open'
  contrast "$theme" "icons off"
  toast_down
  smoke_keys ":lua case.reset()" Enter

  echo "-- centered_title off alone: the title at the left"
  smoke_keys ":lua case.rule('centered_title', false)" Enter
  toast_up
  top_row | grep -qE '╭ Saved ─+╮' || fail "centered_title off: the title is not at the left: $(top_row)"
  bottom_row | grep -q 'q close' || fail "centered_title off: the legend moved: $(bottom_row)"
  contrast "$theme" "title left"
  toast_down
  smoke_keys ":lua case.reset()" Enter

  echo "-- legend_position top, then none"
  smoke_keys ":lua case.rule('legend_position', 'top')" Enter
  toast_up
  top_row | grep -q 'Saved.*q close' || fail "legend top: the top border has no legend: $(top_row)"
  bottom_row | grep -q 'q close' && fail "legend top: the bottom border still has the legend"
  contrast "$theme" "legend top"
  toast_down
  smoke_keys ":lua case.rule('legend_position', 'none')" Enter
  toast_up
  smoke_expect '2 files saved'
  smoke_reject 'q close'
  echo "  ok    no legend"
  smoke_keys q; sleep .7
  smoke_keys ":lua case.reset()" Enter

  echo "-- contrast_guard off alone: the theme's own colours (a documented loss of contrast)"
  smoke_keys ":lua case.rule('contrast_guard', false)" Enter; sleep 1
  [ "$(lua 'tostring(require("opentui.settings").min_contrast())')" = "0" ] || fail "contrast_guard off: the guard is still on"
  [ "$(lua 'tostring(require("opentui.theme").message().min_contrast)')" = "0" ] || fail "contrast_guard off: mount still sends a contrast"
  toast_up
  smoke_expect '2 files saved'
  smoke_keys q; sleep .7
  smoke_keys ":lua case.reset()" Enter

  echo "-- reset deletes the file"
  smoke_keys ":lua case.rule('icons', false)" Enter
  [ "$(lua 'case.file()')" != "none" ] || fail "nothing was saved"
  smoke_keys ":OpenTUI settings reset" Enter; sleep 1
  [ "$(lua 'case.file()')" = "none" ] || fail "reset left the file: $(lua 'case.file()')"
  [ "$(lua 'tostring(require("opentui.settings").rule("icons"))')" = "true" ] || fail "reset did not bring the default back"
  echo "  ok    reset"
  smoke_reject 'E[0-9]+:'
  report "$theme"
done
live_teardown
echo "live ui_settings: ok"
