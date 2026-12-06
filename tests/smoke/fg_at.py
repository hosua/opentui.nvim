"""Prints the foreground (r,g,b or "none") of the first cell of the first occurrence of a literal text on
the screen, and the contrast against that cell's background (or the one given) when there is one.

Usage: tmux capture-pane -p -e | python3 -I fg_at.py <text> [page-bg r,g,b]
Reads colours with the parser of tests/live/cells.py. Used by tests/smoke/settings_toggles_smoke.sh.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "live"))
from cells import cr, parse  # noqa: E402

needle = sys.argv[1]
page = tuple(int(x) for x in sys.argv[2].split(",")) if len(sys.argv) > 2 else None
for row in parse(sys.stdin.read()):
    text = "".join(c[0] for c in row)
    i = text.find(needle)
    if i < 0:
        continue
    ch, fg, bg, _bold, _rev = row[i]
    bg = bg or page
    ratio = f"{cr(fg, bg):.2f}" if fg and bg else "?"
    print(("%d,%d,%d" % fg) if fg else "none", ratio)
    sys.exit(0)
print("absent -")
sys.exit(2)
