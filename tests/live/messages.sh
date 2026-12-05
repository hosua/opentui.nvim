#!/usr/bin/env bash
# Live check of the message takeover in a real TUI: nvim --clean plus this checkout, isolated XDG dirs,
# a private tmux server (see tests/live/msgs.py). Every kind is drawn, prompts are answered by their
# normal keys (and match vanilla), any key dismisses and still acts, a fault detaches, 1000 echos stay
# fast, cmdheight 0 and 1, nothing attaches headless.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v tmux >/dev/null || { echo "live messages: tmux is missing, skipping"; exit 0; }
exec python3 "$root/tests/live/msgs.py" "$@"
