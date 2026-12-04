#!/usr/bin/env bash
# Run a headless Neovim test suite under a hard time limit (`timeout`, KILL to its process group), so a spec
# that spins (or waits for ever) fails the run instead of hanging it, and no Neovim or host process
# is left behind. Usage: run-nvim-tests.sh <suite dir under tests/> [seconds, default 300]
#
# The limit is SIGKILL to the whole group: a Neovim stuck in its event loop does not answer TERM.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
suite=${1:?usage: run-nvim-tests.sh <suite> [seconds]}
limit=${2:-${NVIM_TEST_TIMEOUT:-300}}
tmp=$(mktemp -d)
export XDG_CONFIG_HOME=$tmp/config XDG_DATA_HOME=$tmp/data XDG_STATE_HOME=$tmp/state XDG_CACHE_HOME=$tmp/cache
cd "$root" || exit 2
# `timeout` runs nvim in a process group of its own and, when the limit passes, sends KILL to the
# whole group (hosts included); when nvim ends first nothing is left waiting, no `sleep` either.
timeout -s KILL "$limit" nvim --headless -u NONE -l tests/run.lua "$suite" &
pid=$!
wait "$pid"
rc=$?
# Anything the suite started that is still in the group goes too.
kill -KILL -- "-$pid" 2>/dev/null
rm -rf "$tmp"
if [ "$rc" -eq 137 ]; then
  echo "run-nvim-tests: the $suite suite was killed (spinning or hung)" >&2
fi
exit "$rc"
