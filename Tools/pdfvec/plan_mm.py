import sys, collections
# Usage: mm.py dump.txt x0 y0 scale [minlen]  -> lines and text in mm, X east of x0, Y south of y0 (page y decreasing).
f, x0, y0, sc = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4])
minlen = float(sys.argv[5]) if len(sys.argv) > 5 else 200
H = collections.defaultdict(list); V = collections.defaultdict(list); other = []; texts = []
for line in open(f):
    p = line.split()
    if p[0] == 'T':
        x, y = float(p[1]), float(p[2]); s = ' '.join(p[3:]).replace(' ', '')
        texts.append((round((x-x0)*sc), round((y0-y)*sc), s))
        continue
    if p[0] != 'L': continue
    fill = line.rstrip().endswith(' f')
    x1,y1,x2,y2 = [float(v) for v in p[1:5]]
    X1,Y1,X2,Y2 = (x1-x0)*sc, (y0-y1)*sc, (x2-x0)*sc, (y0-y2)*sc
    L = ((X1-X2)**2+(Y1-Y2)**2)**0.5
    if L < minlen: continue
    if abs(Y1-Y2) < 2: H[round(Y1/5)*5].append((min(X1,X2), max(X1,X2), fill))
    elif abs(X1-X2) < 2: V[round(X1/5)*5].append((min(Y1,Y2), max(Y1,Y2), fill))
    else: other.append((X1,Y1,X2,Y2,L,fill))
def show(d, name):
    print(f"--- {name}")
    for k in sorted(d):
        segs = sorted(d[k])
        desc = ' '.join(f"[{a:.0f}-{b:.0f}{'f' if fl else ''}]" for a,b,fl in segs)
        print(f"{k:6.0f}: {desc}")
show(H, "horizontal (Y: X ranges)")
show(V, "vertical (X: Y ranges)")
print("--- other")
for o in sorted(other, key=lambda o: -o[4])[:40]: print("  %.0f,%.0f -> %.0f,%.0f  len %.0f%s" % (o[0],o[1],o[2],o[3],o[4], ' f' if o[5] else ''))
print("--- text")
for t in sorted(texts, key=lambda t: (t[1], t[0])): print("  X=%6d Y=%6d  %s" % t)
