#!/usr/bin/env bash
# Live check on git-gud's real Status tab (GG=<git-gud checkout>, default the config's submodule): no <C-x> in the legend.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
S=${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts
gg=${GG:-$NVIM_CONFIG_REPO/submodules/git-gud.nvim}
[ -d "$gg/lua" ] || { echo "live gg_status_legend: no git-gud checkout, skipping"; exit 0; }
# shellcheck disable=SC2034
LIVE_ISOLATE="base46"
# shellcheck source=/dev/null
source "$S/live_lib.sh"
[ -x "$root/bin/opentui-nvim" ] || { echo "live gg_status_legend: binary not built, skipping"; exit 0; }
live_setup
trap live_teardown EXIT
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=T GIT_AUTHOR_EMAIL=t@e.com GIT_COMMITTER_NAME=T GIT_COMMITTER_EMAIL=t@e.com
git init -qb main; for f in aa bb cc; do echo old >$f.txt; done; git add -A; git commit -qm i
for f in aa bb cc; do echo new >$f.txt; done
export LIVE_SUBMODULE_OVERRIDES="git-gud.nvim=$gg opentui.nvim=$root popup.nvim=$POPUP_DIR lazydiff.nvim=$HOME/dev/hosua/nvim/submodules/lazydiff.vim"
live_config_from_repo
live_nvim "${LIVE_COLS:-152}" 40 aa.txt
smoke_keys ':GitGud home' Enter; sleep 3
smoke_keys gg; smoke_keys j; smoke_keys j; sleep 1
fails=0
legend() { smoke_screen | grep -E '╰.*close' | head -1; }
l=$(legend); echo "idle:    $l"
case $l in *"<C-"*) echo "  FAIL idle legend has <C-x>"; fails=$((fails + 1)) ;; *) echo "  ok   idle legend has no <C-x>" ;; esac
case $l in *"⏎ select"*) echo "  ok   Status legend shown" ;; *) echo "  FAIL no Status legend"; fails=$((fails + 1)) ;; esac
case $l in *"␣ mark"*) ;; *) echo "live gg_status_legend: this git-gud has no range marks, ranging not checked"; [ "$fails" -eq 0 ] && echo "live gg_status_legend: ok"; exit "$((fails > 0))" ;; esac
smoke_keys V; smoke_keys j; sleep 1
l=$(legend); echo "ranging: $l"
case $l in *"cancel range"*) echo "  ok   ranging legend" ;; *) echo "  FAIL no ranging legend"; fails=$((fails + 1)) ;; esac
case $l in *"<C-"*) echo "  FAIL ranging legend has <C-x>"; fails=$((fails + 1)) ;; *) echo "  ok   ranging legend has no <C-x>" ;; esac
case $l in *"stage"*) echo "  ok   the tab's stage key is listed while ranging" ;; *) echo "  FAIL stage key missing while ranging"; fails=$((fails + 1)) ;; esac
[ "$fails" -eq 0 ] || { echo "live gg_status_legend: $fails failed"; exit 1; }
echo "live gg_status_legend: ok"
