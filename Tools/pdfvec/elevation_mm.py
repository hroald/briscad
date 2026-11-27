import sys, collections
# Elevation/section: X east of x0 (mm), Z up from z0 (page y of the ground/floor line), in mm.
f, x0, z0, sc = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4])
minlen = float(sys.argv[5]) if len(sys.argv) > 5 else 150
H = collections.defaultdict(list); V = collections.defaultdict(list); other = []; texts = []
for line in open(f):
    p = line.split()
    if p[0] == 'T':
        x, y = float(p[1]), float(p[2]); s = ' '.join(p[3:]).replace(' ', '')
        texts.append((round((x-x0)*sc), round((y-z0)*sc), s)); continue
    if p[0] != 'L': continue
    fill = line.rstrip().endswith(' f')
    x1,y1,x2,y2 = [float(v) for v in p[1:5]]
    X1,Z1,X2,Z2 = (x1-x0)*sc, (y1-z0)*sc, (x2-x0)*sc, (y2-z0)*sc
    L = ((X1-X2)**2+(Z1-Z2)**2)**0.5
    if L < minlen: continue
    if abs(Z1-Z2) < 2: H[round(Z1/5)*5].append((min(X1,X2), max(X1,X2), fill))
    elif abs(X1-X2) < 2: V[round(X1/5)*5].append((min(Z1,Z2), max(Z1,Z2), fill))
    else: other.append((X1,Z1,X2,Z2,L,fill))
def show(d, name):
    print(f"--- {name}")
    for k in sorted(d):
        segs = sorted(set(d[k]))
        print(f"{k:6.0f}: " + ' '.join(f"[{a:.0f}-{b:.0f}{'f' if fl else ''}]" for a,b,fl in segs))
show(H, "horizontal (Z: X ranges)"); show(V, "vertical (X: Z ranges)")
print("--- other (longest)")
for o in sorted(other, key=lambda o: -o[4])[:30]: print("  %.0f,%.0f -> %.0f,%.0f  len %.0f%s" % (o[0],o[1],o[2],o[3],o[4], ' f' if o[5] else ''))
print("--- text")
for t in sorted(texts, key=lambda t: (-t[1], t[0])): print("  X=%6d Z=%6d  %s" % t)
