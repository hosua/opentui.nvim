#!/usr/bin/env bash
# Run a command in a detached tmux on a private socket, press keys, print the screen.
# For README captures and smoke checks of any TUI (vhs/ffmpeg-free).
#
#   tmux-capture.sh [-w COLS] [-h ROWS] [-k "KEYS"]... [-s SECONDS] [-e] -- CMD [ARGS...]
#
#   -w, -h  window size (default 100x30)
#   -k      keys sent to tmux send-keys, one -k per step, e.g. -k G -k "/ n e e d l e Enter"
#   -s      seconds to wait after start and after each step (default 1)
#   -e      keep colour escapes in the capture
#
# Exit code: 0, or 2 on bad usage.
set -euo pipefail

cols=100 rows=30 wait=1 esc=() steps=()
usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
while getopts "w:h:k:s:e" o; do
  case $o in
    w) cols=$OPTARG ;;
    h) rows=$OPTARG ;;
    k) steps+=("$OPTARG") ;;
    s) wait=$OPTARG ;;
    e) esc=(-e) ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -gt 0 ] || usage

sock="otn-capture-$$"
trap 'tmux -L "$sock" kill-server 2>/dev/null || true' EXIT
tmux -L "$sock" -f /dev/null new-session -d -x "$cols" -y "$rows" "$@"
sleep "$wait"
for step in "${steps[@]}"; do
  # shellcheck disable=SC2086  # one word per key, on purpose
  tmux -L "$sock" send-keys $step
  sleep "$wait"
done
tmux -L "$sock" capture-pane -p "${esc[@]}"
