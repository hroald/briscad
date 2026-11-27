import sys, collections
# Finds vertical line pairs separated by a given mm width (at 1:100, 1 pt = 35.276 mm) and reports page x of the left one,
# and horizontal line pairs separated by a given depth.
f, wmm, dmm = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
sc = 35.276
V = collections.defaultdict(float); H = collections.defaultdict(float)
for line in open(f):
    p = line.split()
    if p[0] != 'L': continue
    x1,y1,x2,y2 = map(float, p[1:5])
    if abs(x1-x2) < 0.05 and abs(y1-y2) > 20: V[round(x1,1)] += abs(y1-y2)
    if abs(y1-y2) < 0.05 and abs(x1-x2) > 20: H[round(y1,1)] += abs(x1-x2)
def pairs(d, mm, name):
    ks = sorted(d)
    out = []
    for a in ks:
        for b in ks:
            if abs((b-a)*sc - mm) < 15: out.append((d[a]+d[b], a, b))
    out.sort(reverse=True)
    print(name, [(round(a,1), round(b,1), round(t)) for t,a,b in out[:6]])
pairs(V, wmm, "vertical pairs x (left,right,total len)")
pairs(H, dmm, "horizontal pairs y (low,high,total len)")
