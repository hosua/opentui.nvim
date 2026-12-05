"""Reads `tmux capture-pane -p -e` text, rebuilds the colour of every cell, and checks contrast.

Usage: python3 -I cells.py <default-bg r,g,b> < capture   (prints the lowest contrast per class,
exit 1 when a class of the float is below 4.5: body, legend, and the title in the top border). Used by tests/live/ui_demo.sh and ui_dialogs.sh.
"""
import re, sys, json
def lum(c):
    def f(v):
        v/=255
        return v/12.92 if v<=0.03928 else ((v+0.055)/1.055)**2.4
    r,g,b=c; return 0.2126*f(r)+0.7152*f(g)+0.0722*f(b)
def cr(a,b):
    la,lb=lum(a),lum(b)
    if la<lb: la,lb=lb,la
    return (la+0.05)/(lb+0.05)
def parse(text):
    rows=[]
    fg=bg=None; bold=rev=False
    for line in text.split("\n"):
        cells=[]; i=0
        while i<len(line):
            if line[i]=="\x1b":
                m=re.match(r"\x1b\[([0-9;:]*)m",line[i:])
                if not m: i+=1; continue
                p=[int(x) if x else 0 for x in m.group(1).replace(":",";").split(";")]
                j=0
                while j<len(p):
                    x=p[j]
                    if x==0: fg=bg=None; bold=rev=False
                    elif x==1: bold=True
                    elif x==22: bold=False
                    elif x==7: rev=True
                    elif x==27: rev=False
                    elif x==39: fg=None
                    elif x==49: bg=None
                    elif x==38 and p[j+1]==2: fg=tuple(p[j+2:j+5]); j+=4
                    elif x==48 and p[j+1]==2: bg=tuple(p[j+2:j+5]); j+=4
                    elif x in(38,48) and p[j+1]==5:
                        (fg:=None) if x==38 else (bg:=None); j+=2
                    j+=1
                i+=m.end(); continue
            cells.append((line[i],fg,bg,bold,rev)); i+=1
        rows.append(cells)
    return rows


def check_rows(text, default_bg, pattern):
    """Min contrast of the text cells on the rows whose text matches `pattern` (borderless lines such as
    the command line and the one-line message area)."""
    worst = (99, None)
    for r in parse(text):
        line = "".join(c[0] for c in r)
        if not re.search(pattern, line):
            continue
        for ch, fg, bg, _b, rev in r:
            if not ch.strip() or fg is None:
                continue
            bgc = bg or default_bg
            if rev:
                fg, bgc = bgc, fg
            c = cr(fg, bgc)
            if c < worst[0]:
                worst = (c, (ch, fg, bgc))
    return worst


def check(text, default_bg):
    """Min contrast of the text cells inside the float (rows with a left border) and in the legend row."""
    rows = parse(text)
    worst = {"body": (99, None), "legend": (99, None), "title": (99, None)}
    for r in rows:
        line = "".join(c[0] for c in r)
        # the bottom border row of a float carries its legend, whatever the words are
        legend = "\u2570" in line and any(c.isalpha() for c in line)
        title = "\u256d" in line
        if "\u2502" not in line and not legend and not title:
            continue
        # only the cells between the float's own box characters: the status line or buffer text on
        # the same row (the takeover's modal sits over them) is not part of the float
        box = [i for i, c in enumerate(r) if c[0] in "\u2502\u256d\u256e\u2570\u256f"]
        lo, hi = (box[0], box[-1]) if box else (0, len(r) - 1)
        for ch, fg, bg, _b, rev in r[lo:hi + 1]:
            if not ch.strip() or ch in "\u2502\u256d\u256e\u2570\u256f\u2500" or fg is None:
                continue
            bgc = bg or default_bg
            if rev:
                fg, bgc = bgc, fg
            c = cr(fg, bgc)
            k = "legend" if legend else "title" if title else "body"
            if c < worst[k][0]:
                worst[k] = (c, (ch, fg, bgc))
    return worst


if __name__ == "__main__":
    bg = tuple(int(x) for x in sys.argv[1].split(","))
    if len(sys.argv) > 2:
        # cells.py <bg> <regex of the rows to judge>: borderless rows
        c, at = check_rows(sys.stdin.read(), bg, sys.argv[2])
        print(f"row: min contrast {c:.2f} at {at}")
        sys.exit(1 if c < 4.5 else 0)
    w = check(sys.stdin.read(), bg)
    bad = False
    for k, (c, at) in w.items():
        print(f"{k}: min contrast {c:.2f} at {at}")
        bad = bad or c < 4.5
    sys.exit(1 if bad else 0)
