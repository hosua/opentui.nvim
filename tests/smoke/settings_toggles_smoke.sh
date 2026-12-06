#!/usr/bin/env bash
# The eight toggles (plan step 3, section 4), each turned off ALONE, checked on the screen of a real nvim in
# tmux with BOTH renderers (the TUI host "opentui" and the Lua "popup" fallback), plus the messages
# takeover pair (error_modal, dialog_takeover), the saved file and feature independence.
# Hermetic: XDG dirs are throwaway, so the real stdpath("state") is never written.
set -eu  # no pipefail: `plain | grep -q` closes the pipe early
export LC_ALL=C.UTF-8
cd "$(dirname "$0")/../.."
root=$(pwd)
source tests/smoke/lib.sh
if [ ! -x bin/opentui-nvim ]; then
  echo "settings toggles smoke: bin/opentui-nvim is not built (run make build), skipping"
  exit 0
fi
tmp=$(mktemp -d)
mkdir -p "$tmp/c/nvim"
cat > "$tmp/c/nvim/init.lua" <<LUA
vim.opt.runtimepath:prepend("$root")
dofile("$root/tests/deps.lua").setup("$root")
vim.o.termguicolors = true
_G.attach_calls = 0
local real = vim.ui_attach
vim.ui_attach = function(...) _G.attach_calls = _G.attach_calls + 1 return real(...) end
-- a pale page and a pale muted group: the contrast guard has something to correct
vim.o.background = "light"
vim.cmd "hi Normal guifg=#202020 guibg=#ffffff"
vim.cmd "hi NonText guifg=#e0e0e0"
vim.cmd "hi Comment guifg=#e0e0e0"
vim.cmd "runtime plugin/opentui.lua"
_G.notes = {}
local rn = vim.notify
vim.notify = function(m, ...) table.insert(_G.notes, tostring(m)) return rn(m, ...) end
require("opentui").setup { auto_build = false, messages = { enabled = (vim.env.T3_MESSAGES == "1"), timeout_ms = 60000 } }
LUA
srv="$tmp/server"
FAILS=0
# a failed check is counted and the run goes on, so one run reports every broken toggle (the window is
# closed again by the next step); the borders and the last rows are enough to see what was drawn
fail() { FAILS=$((FAILS + 1)); echo "  FAIL $*"; plain | grep -E '╭|╰|^[^~ ]' | head -6 | sed 's/^/        |/'; }
rx() { timeout 15 nvim --server "$(cat "$srv")" --remote-expr "$1"; }
lua() { printf 'return %s' "$1" > "$tmp/q.lua"; rx "luaeval('dofile([[$tmp/q.lua]])')"; }
start() { # start [env...]
  smoke_start 130 40 env "$@" XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" XDG_CACHE_HOME="$tmp/x" nvim
  smoke_keys ":call writefile([v:servername], '$srv')" Enter
}
colours() { tmux -L "$SMOKE_SOCK" capture-pane -p -e; }
plain() { smoke_screen | sed 's/\x1b\[[0-9;:]*m//g'; }
row() { plain | grep -m1 "$1" || true; }
open() { # open <renderer>
  smoke_keys ":lua require('opentui.ui').list(require('opentui.demo').spec{renderer='$1'})" Enter
  sleep 3
}
# host list: q closes (legend "q close"); popup list: Esc (legend "q/Esc dismiss"). A stray q in the editor would record a macro.
close() { if [ "${r:-}" = popup ]; then smoke_keys Escape; else smoke_keys q; fi; sleep 1; }
rule() { lua "(function() require('opentui.settings').set('$1', $2) return 1 end)()" > /dev/null; }
reset() { smoke_keys ":OpenTUI settings reset" Enter; sleep 1; }
fg() { colours | python3 -I tests/smoke/fg_at.py "$1" "${2:-255,255,255}" | awk '{print $1}'; }
ratio() { colours | python3 -I tests/smoke/fg_at.py "$1" "${2:-255,255,255}" | awk '{print $2}'; }

if [ -z "${SKIP_MATRIX:-}" ]; then
start
for r in opentui popup; do
  echo "== renderer $r"
  echo "-- defaults"
  open "$r"
  plain | grep -qE '╭─+ OpenTUI demo ─+╮' || fail "$r defaults: title not centred"
  plain | grep -E '╰.*q' | grep -q . || fail "$r defaults: no bottom legend"
  plain | grep -q '⏎' || fail "$r defaults: no key icons"
  close

  echo "-- centered_title off alone"
  rule centered_title false
  open "$r"
  plain | grep -qE '╭ OpenTUI demo ─+╮' || fail "$r centered_title off: title not left: $(row '╭')"
  plain | grep -E '╰.*q' | grep -q . || fail "$r centered_title off: legend moved"
  plain | grep -q '⏎' || fail "$r centered_title off: icons changed too"
  close; reset

  echo "-- legend_position top / none"
  rule legend_position "'top'"
  open "$r"
  row '╭' | grep -qE 'OpenTUI demo.* q' || fail "$r legend top: legend not in top border: $(row '╭')"
  plain | grep -E '╰.*(q close|q/Esc)' | grep -q . && fail "$r legend top: legend still at the bottom"
  close
  rule legend_position "'none'"
  open "$r"
  plain | grep -E '╭|╰' | grep -qE '(q close|q/Esc|⏎ select)' && fail "$r legend none: a legend is drawn"
  plain | grep -q 'OpenTUI demo' || fail "$r legend none: title gone"
  close; reset

  echo "-- icons off alone"
  rule icons false
  open "$r"
  plain | grep -q '⏎' && fail "$r icons off: ⏎ still drawn"
  plain | grep -q '␣' && fail "$r icons off: ␣ still drawn"
  plain | grep -qE 'Enter|Space|CR' || fail "$r icons off: no key names"
  plain | grep -qE '╭─+ OpenTUI demo ─+╮' || fail "$r icons off: title moved"
  close; reset

  echo "-- danger_confirm: on asks, off acts at once"
  open "$r"
  smoke_keys D; sleep 1
  plain | grep -qE 'may lose work|discard|Discard' || fail "$r danger_confirm on: no question"
  smoke_keys n; sleep .5; close
  rule danger_confirm false
  open "$r"
  lua '(function() _G.notes = {} return 1 end)()' > /dev/null
  smoke_keys D; sleep 1
  plain | grep -qE 'may lose work' && fail "$r danger_confirm off: still asked"
  lua 'table.concat(_G.notes, "|")' | grep -q 'action "discard"' || fail "$r danger_confirm off: the key did not run: $(lua 'table.concat(_G.notes, "|")')"
  close; reset

  echo "-- meaning_colors: the danger row is coloured, off it is the text colour"
  open "$r"
  on_d=$(fg 'danger'); on_w=$(fg 'working tree')
  [ "$on_d" != "none" ] && [ "$on_d" != "$on_w" ] || fail "$r meaning on: danger row ($on_d) is not coloured against plain ($on_w)"
  close
  rule meaning_colors false
  open "$r"
  off_d=$(fg 'danger'); off_w=$(fg 'working tree')
  [ "$off_d" = "$off_w" ] || fail "$r meaning off: danger row $off_d differs from a plain row $off_w"
  close; reset

  echo "-- contrast_guard: on keeps the legend text >= 4.5, off lets the theme's own colour through"
  hl_on=$(ratio 'tag')
  [ -n "$hl_on" ] || fail "$r contrast: no legend text found"
  rule contrast_guard false
  open "$r"
  off_r=$(ratio 'tag')
  echo "  legend ratio: guard-off $off_r"
  close; reset
  open "$r"
  on_r=$(ratio 'tag')
  echo "  legend ratio: guard-on $on_r"
  awk -v a="$on_r" 'BEGIN{exit !(a>=4.5)}' || fail "$r contrast on: legend text $on_r < 4.5"
  close
done

# the same toggles on a ui.confirm: both renderers draw their own confirm window
for r in opentui popup; do
  echo "== confirm, renderer $r"
  ask() {
    smoke_keys ":lua require('opentui.ui').confirm{ id = 'smoke.c', renderer = '$r', title = 'Heads up', level = 'danger', lines = { 'The cache is stale.' }, choices = { { key = 'y', label = 'go on' }, { key = 'n', label = 'stop', default = true } }, on_choice = function() end }" Enter
    sleep 3
  }
  shut() { smoke_keys n; sleep 1; }
  ask
  plain | grep -qE '╭─+ .*Heads up ─+╮' || fail "$r confirm defaults: title not centred: $(row '╭')"
  plain | grep -E '╰.*y' | grep -q . || fail "$r confirm defaults: no bottom legend: $(row '╰')"
  tcol=$(fg 'Heads up'); bcol=$(fg 'cache is stale')
  [ "$tcol" != "$bcol" ] || fail "$r confirm defaults: the danger title ($tcol) is not coloured against the body ($bcol)"
  shut
  rule centered_title false; ask
  plain | grep -qE '╭ .*Heads up ─+╮' || fail "$r confirm centered_title off: title not left: $(row '╭')"
  shut; reset
  rule legend_position "'top'"; ask
  row '╭' | grep -qE 'Heads up.*y ' || fail "$r confirm legend top: not in the top border: $(row '╭')"
  plain | grep -E '╰.*(y go|go on)' | grep -q . && fail "$r confirm legend top: still at the bottom: $(row '╰')"
  shut
  rule legend_position "'none'"; ask
  plain | grep -E '╭|╰' | grep -qE '(y go|go on|esc|q cancel)' && fail "$r confirm legend none: a legend is drawn"
  shut; reset
  rule icons false; ask
  plain | grep -q '⏎' && fail "$r confirm icons off: ⏎ drawn"
  plain | grep -qE 'Enter' || fail "$r confirm icons off: no key names: $(row '╰')"
  shut; reset
  rule meaning_colors false; ask
  tcol=$(fg 'Heads up'); bcol=$(fg 'cache is stale')
  [ "$tcol" = "$bcol" ] || fail "$r confirm meaning off: the title is still coloured ($tcol vs body $bcol)"
  shut; reset
done
smoke_stop
fi

echo "== meaning_colors off in the popup fallback's table, tree, tabs, preview and form (and list)"
start
tok=$(lua '(function() local t = require("opentui.theme").resolve().tokens return table.concat({ t.danger, t.warn, t.ok }, " ") end)()')
rgbs=""
for h in $tok; do rgbs="$rgbs $(printf '%d,%d,%d' "0x${h:1:2}" "0x${h:3:2}" "0x${h:5:2}")"; done
echo "  danger/warn/ok text colours:$rgbs"
meaning_cells() { # meaning_cells <kind>: how many text cells use a danger, warn or ok colour
  smoke_keys ":OpenTUI demo $1 popup" Enter; sleep 2.5
  local out n=0 c
  out=$(colours | python3 -I tests/smoke/fgs.py)
  for c in $rgbs; do n=$((n + $(echo "$out" | awk -v c="$c" '$1 == c { s += $2 } END { print s + 0 }'))); done
  smoke_keys Escape; sleep .5; smoke_keys Escape; sleep .5
  echo "$n"
}
declare -A on_n
for k in list table tree tabs preview form; do on_n[$k]=$(meaning_cells $k); done
echo "  coloured cells with meaning_colors on: $(for k in list table tree tabs preview form; do printf '%s=%s ' $k "${on_n[$k]}"; done)"
for k in list table tabs preview; do
  [ "${on_n[$k]}" -gt 0 ] || fail "popup $k: the demo draws no meaning colour with meaning_colors on, so the check proves nothing"
done
rule meaning_colors false
for k in list table tree tabs preview form; do
  n=$(meaning_cells $k)
  [ "$n" = "0" ] || fail "popup $k with meaning_colors off still draws $n cells in a danger, warn or ok colour"
done
smoke_stop

echo "== contrast_guard on the theme tokens (muted dim text on a pale page)"
start
on=$(lua 'tostring(require("opentui.settings").min_contrast())')
rule contrast_guard false
off=$(lua 'tostring(require("opentui.settings").min_contrast())')
[ "$on" = "4.5" ] && [ "$off" = "0" ] || fail "min_contrast on=$on off=$off"
dim_off=$(lua 'require("opentui.theme").resolve().tokens.dim')
# the legend text group follows Comment (#e0e0e0 here): off means the theme's own colour, not popup.nvim's guarded one
pf_off=$(lua 'string.format("#%06x", vim.api.nvim_get_hl(0, { name = "PopupFooter", link = false }).fg)')
echo "  PopupFooter guard-off $pf_off"
[ "$pf_off" = "#e0e0e0" ] || fail "contrast_guard off: PopupFooter is $pf_off, not the theme's #e0e0e0 (popup.highlights still guards at 4.5)"
reset
dim_on=$(lua 'require("opentui.theme").resolve().tokens.dim')
echo "  dim token: guard-on $dim_on guard-off $dim_off"
[ "$dim_off" = "#e0e0e0" ] || fail "guard off should keep the theme colour #e0e0e0, got $dim_off"
[ "$dim_on" != "#e0e0e0" ] || fail "guard on did not correct the pale muted colour"
smoke_stop

echo "== the saved file"
start
state="$tmp/s/nvim/opentui/settings.json"
rule icons false
[ -f "$state" ] || fail "no settings.json at $state"
grep -q '"icons": false' "$state" || fail "icons not saved: $(cat "$state")"
[ "$(grep -c ':' "$state")" = "1" ] || fail "more than the changed rule saved: $(cat "$state")"
for f in "$tmp"/s/nvim/opentui/*.tmp; do [ -e "$f" ] && fail "temp file left behind: $f"; done
rule legend_position "'top'"
[ "$(grep -c ':' "$state")" = "2" ] || fail "second rule not saved: $(cat "$state")"
smoke_stop
echo "-- saved values win over setup() (setup says icons=true, file says false)"
start
[ "$(lua 'tostring(require("opentui.settings").rule("icons"))')" = "false" ] || fail "saved value did not win"
[ "$(lua 'require("opentui.settings").rule("legend_position")')" = "top" ] || fail "saved legend_position did not win"
smoke_keys ":OpenTUI settings reset" Enter; sleep 1
[ ! -e "$state" ] || fail "reset left the file"
[ "$(lua 'tostring(require("opentui.settings").rule("icons"))')" = "true" ] || fail "reset did not restore the default"
smoke_stop
echo "-- a corrupt file is ignored with one warning"
printf '{"icons": fal' > "$state"
start
# the file is read at the first use of a rule, and the one warning waits at a hit-enter prompt
smoke_keys ":lua require('opentui.settings').get(); require('opentui.settings').get()" Enter
smoke_keys Enter
lua 'tostring(require("opentui.settings").rule("icons"))' | grep -q true || fail "corrupt file changed a rule"
lua 'tostring(require("opentui.settings").rule("legend_position"))' | grep -q bottom || fail "corrupt file changed a rule"
cnt=$(lua '(function() local o = vim.api.nvim_exec2("messages", {output=true}).output local c = 0 for _ in o:gmatch("ignoring") do c = c + 1 end return c end)()')
[ "$cnt" = "1" ] || fail "expected one warning, got $cnt: $(lua 'vim.api.nvim_exec2("messages", {output=true}).output')"
smoke_stop

rm -f "$state"
echo "== independence: only ui.list loads no settings UI / messages"
for r in opentui popup; do
  start
  smoke_keys ":lua require('opentui.ui').list(require('opentui.demo').spec{renderer='$r'})" Enter; sleep 3
  for m in opentui.messages opentui.settings_ui opentui.messages.init opentui.messages.model; do
    [ "$(lua "tostring(package.loaded['$m'] ~= nil)")" = "false" ] || fail "$r: calling ui.list loaded $m"
  done
  echo "  $r: opentui.settings loaded by ui.list: $(lua "tostring(package.loaded['opentui.settings'] ~= nil)")"
  [ "$(lua 'tostring(_G.attach_calls)')" = "0" ] || fail "$r: vim.ui_attach called without messages.enabled"
  smoke_stop
done

echo "== messages takeover toggles"
export T3_MESSAGES=1
echo "-- both off: vim.ui_attach is never called"
mkdir -p "$tmp/s/nvim/opentui"
printf '{"error_modal": false, "dialog_takeover": false}' > "$tmp/s/nvim/opentui/settings.json"
start T3_MESSAGES=1
sleep 1
[ "$(lua 'tostring(_G.attach_calls)')" = "0" ] || fail "both off: vim.ui_attach called $(lua 'tostring(_G.attach_calls)') times"
[ "$(lua 'tostring(package.loaded["opentui.messages"] ~= nil and require("opentui.messages").attached)')" != "true" ] || fail "attached with both off"
smoke_keys ":echoerr 'boom both off'" Enter; sleep 1
plain | grep -q 'boom both off' || fail "vanilla error not shown with both off"
smoke_keys Enter
echo "-- turning one on at run time attaches; both off again detaches"
rule error_modal true
sleep 1
[ "$(lua 'tostring(require("opentui.messages").attached)')" = "true" ] || fail "error_modal on did not attach"
rule error_modal false
sleep 1
[ "$(lua 'tostring(require("opentui.messages").attached)')" = "false" ] || fail "both off did not detach"
smoke_stop
rm -f "$tmp/s/nvim/opentui/settings.json"

echo "-- error_modal on waits for a key; off goes by as a toast and swallows no key"
start T3_MESSAGES=1
sleep 1
[ "$(lua 'tostring(require("opentui.messages").attached)')" = "true" ] || fail "takeover did not attach (is another consumer loaded?)"
smoke_keys ":echoerr 'boom on'" Enter; sleep 1.5
plain | grep -q 'boom on' || fail "error_modal on: error not drawn"
plain | grep -qE '╭|╰' || fail "error_modal on: not in a float"
smoke_keys Escape; sleep 1
plain | grep -q 'boom on' && fail "error_modal on: Esc did not close it"
rule error_modal false
smoke_keys ":echoerr 'boom off'" Enter; sleep 1.5
plain | grep -q 'boom off' || fail "error_modal off: error not drawn"
echo "  screen with error_modal off:"; plain | grep -n 'boom off' | head -2
# no key is swallowed: a key typed now acts (i enters insert mode)
smoke_keys i; sleep .5
plain | grep -qE 'INSERT' || fail "error_modal off: the next key was swallowed"
smoke_keys Escape
smoke_stop

echo "-- dialog_takeover: on draws a dialog float, off draws plain lines; Neovim still reads the keys"
for mode in true false; do
  start T3_MESSAGES=1
  sleep 1
  rule dialog_takeover "$mode"
  smoke_keys ":enew" Enter
  smoke_type "ihello"; smoke_keys Escape
  smoke_keys ":confirm q" Enter; sleep 1.5
  echo "  dialog_takeover=$mode screen bottom:"; plain | tail -9 | sed 's/^/    /'
  if [ "$mode" = true ]; then
    plain | grep -qE '╭.*╮' || fail "dialog_takeover on: no dialog float"
  else
    plain | grep -qE '╭.*(Save|Confirm|Discard|Changes)' && fail "dialog_takeover off: still a dialog float"
    plain | grep -qiE 'save changes|\[Y\]es|&Yes' || fail "dialog_takeover off: no plain prompt"
  fi
  smoke_keys c; sleep 1   # Cancel: Neovim reads the key itself
  plain | grep -qiE 'save changes' && fail "dialog_takeover=$mode: key c did not answer the prompt"
  smoke_stop
done
smoke_rmdir "$tmp"
if [ "$FAILS" -gt 0 ]; then echo "settings toggles smoke: $FAILS check(s) FAILED"; exit 1; fi
echo "settings toggles smoke: ok"
