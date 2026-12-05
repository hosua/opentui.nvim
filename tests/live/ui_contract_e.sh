#!/usr/bin/env bash
# Consumer contracts on the compiled host, not its reducer or a mocked RPC.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
export LIVE_ISOLATE="base46 sessions"
# shellcheck source=/dev/null
source "${NVIM_CONFIG_REPO:-$HOME/.config/nvim}/scripts/live_lib.sh"
live_setup
export SMOKE_SOCK
export REVIEW_ROOT="$root"
cp -r "$LIVE_REAL_DATA/base46" "$LIVE_TMP/data/nvim/base46"
export LIVE_SUBMODULE_OVERRIDES="opentui.nvim=$root popup.nvim=${POPUP_DIR:-${HOME}/dev/hosua/nvim/submodules/popup.nvim}"
live_config_from_repo
live_nvim 190 42 --listen "$LIVE_TMP/sock"
trap live_teardown EXIT
python3 "$root/tests/live/fixtures/review_contract.py"
