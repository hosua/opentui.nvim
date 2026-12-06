"""Prints every distinct text foreground (r,g,b) on a tmux `capture-pane -p -e` screen, one per line, with the
number of non-blank cells that use it. Usage: tmux capture-pane -p -e | python3 -I fgs.py
Used by tests/smoke/settings_toggles_smoke.sh to see whether a window draws any meaning colour."""
import collections
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "live"))
from cells import parse  # noqa: E402

n = collections.Counter()
for row in parse(sys.stdin.read()):
    for ch, fg, _bg, _b, _r in row:
        if fg and ch.strip():
            n["%d,%d,%d" % fg] += 1
for k, v in n.most_common():
    print(k, v)
