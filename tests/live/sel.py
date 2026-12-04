import sys,re,collections
# reads tmux capture -e on stdin; prints plain lines, marking lines whose text bg differs from the window's body bg with '>>'
raw=sys.stdin.read().split('\n')
out=[];info=[]
for ln in raw:
    bg=None;fg=None;cells=[];i=0
    pos=0
    for m in re.finditer(r'\x1b\[([0-9;:]*)m|([^\x1b])',ln):
        if m.group(2) is None:
            p=re.split(r'[;:]',m.group(1)) if m.group(1) else ['0']
            j=0
            while j<len(p):
                c=p[j]
                if c in('0',''): bg=None;fg=None
                elif c=='49': bg=None
                elif c=='39': fg=None
                elif c=='48' and j+1<len(p):
                    if p[j+1]=='2':
                        q=[x for x in p[j+2:] if x!='']; bg=tuple(q[-3:]); j+=1+len(p[j+2:])
                    else: bg=('i',p[j+2] if j+2<len(p) else ''); j+=2
                elif c=='38' and j+1<len(p):
                    if p[j+1]=='2':
                        q=[x for x in p[j+2:] if x!='']; fg=tuple(q[-3:]); j+=1+len(p[j+2:])
                    else: fg=('i',p[j+2] if j+2<len(p) else ''); j+=2
                j+=1
        else:
            cells.append((m.group(2),bg,fg))
    out.append(cells)
# find box interior
cnt=collections.Counter()
for cells in out:
    s=''.join(c[0] for c in cells)
    if '│' in s:
        a=s.index('│');b=s.rindex('│')
        for ch,bg,fg in cells[a+1:b]:
            if ch!=' ': cnt[bg]+=1
body=cnt.most_common(1)[0][0] if cnt else None
for cells in out:
    s=''.join(c[0] for c in cells).rstrip()
    mark='  '
    if '│' in s:
        a=s.index('│');b=s.rindex('│')
        bgs=collections.Counter(bg for ch,bg,fg in cells[a+1:b] if ch!=' ')
        if bgs and bgs.most_common(1)[0][0]!=body: mark='>>'
    print(mark+s)
