# Altrobyte IoT Box: a small two-layer grid router for iotbox.kicad_pcb (no external tools). Run with KiCad's Python
# after gen.py:   "%LOCALAPPDATA%\Programs\KiCad\10.0\bin\python.exe" route.py
# GND is not routed: it is the copper plane on both sides (gen.py), stitched with vias at the end.
# Rules: signal 0.25 mm, power 0.6 mm, clearance 0.2 mm (+0.05 safety), vias 0.6/0.3 mm.
import os, sys, math, heapq, time
from array import array
import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
PCB = os.path.join(HERE, 'iotbox.kicad_pcb')
mm, tomm = pcbnew.FromMM, pcbnew.ToMM

G = 0.635                      # grid: a quarter of 2.54 mm, so header pins (ESP32, DRV8833 module) sit on grid lines
CLR, SAFE = 0.2, 0.05
W_SIG, W_PWR = 0.4, 0.8          # founder: no track under 0.4 mm
VIA_D, VIA_DRILL = 0.8, 0.4
EDGE = 1.0
POWER = {'+5V', '+3V3', 'VBAT', 'VBAT_IN', 'V5BB', 'P5V', 'V5_I2C', 'M1A', 'M1B', 'M2A', 'M2B'} | {f'V5_P{i}' for i in range(1, 9)}
VIA_COST, TURN_COST = 12.0, 0.15

FINISH = os.environ.get('FINISH')      # e.g. "VBAT:C22.2": join one pad to its net on an already routed board
if FINISH:
    PCB = os.path.join(HERE, 'best.kicad_pcb')
board = pcbnew.LoadBoard(PCB)
if not FINISH:
    for t in list(board.GetTracks()):
        board.Remove(t)
bb = board.GetBoardEdgesBoundingBox()
BX0, BY0, BX1, BY1 = tomm(bb.GetX()), tomm(bb.GetY()), tomm(bb.GetRight()), tomm(bb.GetBottom())

# put a DRV8833 pin row on the grid
u3 = board.FindFootprintByReference('U3')
p1 = [p for p in u3.Pads() if p.GetNumber() == '1'][0]
py = tomm(p1.GetPosition().y)
u1p = list(board.FindFootprintByReference('U1').Pads())[0]     # x: an ESP32 pad on a grid line
OX = BX0 - ((BX0 - tomm(u1p.GetPosition().x)) % G)
OY = BY0 - ((BY0 - py) % G)
NX = int((BX1 - OX) / G) + 2
NY = int((BY1 - OY) / G) + 2
N = NX * NY
cx = lambda i: OX + i * G
cy = lambda j: OY + j * G
print('grid', NX, 'x', NY, 'x 2')

LAYERS = [pcbnew.F_Cu, pcbnew.B_Cu]
# owner grids: for routing a signal track (sig) and a power track (pwr); 0 free, >0 a net, -1 blocked
own = {k: [array('i', [0]) * N for _ in LAYERS] for k in ('sig', 'pwr')}
HALF = {'sig': W_SIG / 2, 'pwr': W_PWR / 2}

netcode = {}
def nid(name):
    if name not in netcode:
        netcode[name] = len(netcode) + 1
    return netcode[name]


def mark(kind, L, i, j, n):
    a = own[kind][L]; k = j * NX + i
    v = a[k]
    if v == 0:
        a[k] = n
    elif v != n:
        a[k] = -1


def stamp(layers, n, dist_fn, x0, y0, x1, y1, extra_of):
    """mark every cell whose distance to an item is <= the item reach + extra (per grid kind)"""
    for kind in ('sig', 'pwr'):
        ext = extra_of(kind)
        i0 = max(0, int((x0 - ext - OX) / G)); i1 = min(NX - 1, int((x1 + ext - OX) / G) + 1)
        j0 = max(0, int((y0 - ext - OY) / G)); j1 = min(NY - 1, int((y1 + ext - OY) / G) + 1)
        for j in range(j0, j1 + 1):
            yy = cy(j)
            for i in range(i0, i1 + 1):
                if dist_fn(cx(i), yy) <= ext:
                    for L in layers:
                        mark(kind, L, i, j, n)


def rect_dist(x0, y0, x1, y1):
    def f(x, y):
        dx = max(x0 - x, 0, x - x1); dy = max(y0 - y, 0, y - y1)
        return math.hypot(dx, dy)
    return f


def seg_dist(ax, ay, bx, by):
    vx, vy = bx - ax, by - ay; L2 = vx * vx + vy * vy
    def f(x, y):
        t = 0 if L2 == 0 else max(0, min(1, ((x - ax) * vx + (y - ay) * vy) / L2))
        return math.hypot(x - ax - t * vx, y - ay - t * vy)
    return f


# ---- obstacles: board edge, holes, every pad ----
for kind in ('sig', 'pwr'):
    keep = EDGE + HALF[kind]
    R = 6.0 + keep
    for j in range(NY):
        for i in range(NX):
            x, y = cx(i), cy(j)
            out = x < BX0 + keep or x > BX1 - keep or y < BY0 + keep or y > BY1 - keep
            if not out:   # rounded corners (6 mm)
                for (ccx, ccy) in ((BX0 + 6, BY0 + 6), (BX1 - 6, BY0 + 6), (BX0 + 6, BY1 - 6), (BX1 - 6, BY1 - 6)):
                    if abs(x - ccx) <= 6 and abs(y - ccy) <= 6:
                        if ((x < ccx) == (ccx < (BX0 + BX1) / 2)) and ((y < ccy) == (ccy < (BY0 + BY1) / 2)):
                            if math.hypot(x - ccx, y - ccy) > 6 - keep:
                                out = True
            if out:
                for L in (0, 1):
                    own[kind][L][j * NX + i] = -1

pads_by_net = {}
for fp in board.GetFootprints():
    for pd in fp.Pads():
        b = pd.GetBoundingBox()
        x0, y0, x1, y1 = tomm(b.GetX()), tomm(b.GetY()), tomm(b.GetRight()), tomm(b.GetBottom())
        layers = [L for L, lid in enumerate(LAYERS) if pd.IsOnLayer(lid)]
        name = pd.GetNetname()
        hole = pd.GetDrillSizeX() > 0
        if pd.GetAttribute() == pcbnew.PAD_ATTRIB_NPTH or not name:
            n = -1
            if hole and pd.GetAttribute() == pcbnew.PAD_ATTRIB_NPTH:
                r = tomm(pd.GetDrillSizeX()) / 2
                hx, hy = tomm(pd.GetPosition().x), tomm(pd.GetPosition().y)
                x0, y0, x1, y1 = hx - r, hy - r, hx + r, hy + r
            layers = [0, 1]
        else:
            n = nid(name)
        try:
            shape = pd.GetShape(pcbnew.F_Cu)
        except TypeError:
            shape = pd.GetShape()
        if shape == pcbnew.PAD_SHAPE_CIRCLE and abs((x1 - x0) - (y1 - y0)) < 0.01:
            r = (x1 - x0) / 2; pcx, pcy = (x0 + x1) / 2, (y0 + y1) / 2
            dfn = (lambda pcx, pcy, r: (lambda x, y: max(0.0, math.hypot(x - pcx, y - pcy) - r)))(pcx, pcy, r)
        else:
            dfn = rect_dist(x0, y0, x1, y1)
        stamp(layers, n, dfn, x0, y0, x1, y1, lambda k: HALF[k] + CLR + SAFE)
        if n > 0:
            cells = []
            for j in range(max(0, int((y0 - OY) / G)), min(NY - 1, int((y1 - OY) / G) + 1) + 1):
                for i in range(max(0, int((x0 - OX) / G)), min(NX - 1, int((x1 - OX) / G) + 1) + 1):
                    if dfn(cx(i), cy(j)) <= 0.0:
                        try:
                            inside = pd.HitTest(pcbnew.VECTOR2I(mm(cx(i)), mm(cy(j))))
                        except Exception:
                            inside = True
                        if inside:
                            for L in layers:
                                cells.append(L * N + j * NX + i)
            if not cells:   # a pad smaller than the grid: its nearest cell
                i, j = round(((x0 + x1) / 2 - OX) / G), round(((y0 + y1) / 2 - OY) / G)
                cells = [L * N + j * NX + i for L in layers]
            pads_by_net.setdefault(name, []).append(dict(ref=fp.GetReference(), num=pd.GetNumber(), cells=cells,
                                                        cx=(x0 + x1) / 2, cy=(y0 + y1) / 2, layers=layers))

# ---- A* ----
DIRS = [(1, 0, 1.0), (-1, 0, 1.0), (0, 1, 1.0), (0, -1, 1.0), (1, 1, 1.4142), (1, -1, 1.4142), (-1, 1, 1.4142), (-1, -1, 1.4142)]
INF = float('inf')


def free(kind, L, k, n):
    v = own[kind][L][k]
    return v == 0 or v == n


def astar(n, kind, sources, targets, tcenters, box):
    i0, j0, i1, j1 = box
    g = {}
    came = {}
    tset = set(targets)
    h = lambda i, j: min(max(abs(i - ti), abs(j - tj)) + 0.4142 * min(abs(i - ti), abs(j - tj)) for ti, tj in tcenters)
    pq = []
    for s in sources:
        L, k = divmod(s, N)
        if not free(kind, L, k, n):
            continue
        g[s] = 0.0; came[s] = -1
        j, i = divmod(k, NX)
        heapq.heappush(pq, (h(i, j), 0.0, s, -1))
    best = None; pops = 0
    while pq:
        f, gs, s, pdir = heapq.heappop(pq)
        if gs > g.get(s, INF):
            continue
        if s in tset:
            best = s; break
        pops += 1
        if pops > 400000:
            break
        L, k = divmod(s, N); j, i = divmod(k, NX)
        for d, (di, dj, c) in enumerate(DIRS):
            ii, jj = i + di, j + dj
            if ii < i0 or ii > i1 or jj < j0 or jj > j1:
                continue
            kk = jj * NX + ii
            if not free(kind, L, kk, n):
                continue
            if di and dj and not (free(kind, L, j * NX + ii, n) and free(kind, L, jj * NX + i, n)):
                continue
            cost = c
            if (L == 0 and dj and not di) or (L == 1 and di and not dj):
                cost += 0.25                      # top prefers left-right, bottom prefers up-down
            if pdir >= 0 and pdir != d:
                cost += TURN_COST
            ns = L * N + kk; ng = gs + cost
            if ng < g.get(ns, INF):
                g[ns] = ng; came[ns] = s
                heapq.heappush(pq, (ng + h(ii, jj), ng, ns, d))
        # via
        oL = 1 - L
        if free('pwr', 0, k, n) and free('pwr', 1, k, n) and free(kind, oL, k, n):
            ns = oL * N + k; ng = gs + VIA_COST
            if ng < g.get(ns, INF):
                g[ns] = ng; came[ns] = s
                heapq.heappush(pq, (ng + h(i, j), ng, ns, -1))
    if best is None:
        return None
    path = [best]
    while came[path[-1]] != -1:
        path.append(came[path[-1]])
    return path[::-1]


def commit(path, n, name, width):
    """turn a cell path into tracks and vias; mark them as copper of this net"""
    half = width / 2
    pts = []
    for s in path:
        L, k = divmod(s, N); j, i = divmod(k, NX)
        pts.append((L, cx(i), cy(j)))
    net = board.FindNet(name)
    segs = []; vias = []
    start = 0
    for a in range(1, len(pts) + 1):
        if a == len(pts) or pts[a][0] != pts[start][0]:
            run = pts[start:a]
            # merge collinear steps
            keep = [run[0]]
            for b in range(1, len(run) - 1):
                d1 = (round((run[b][1] - run[b - 1][1]) / G), round((run[b][2] - run[b - 1][2]) / G))
                d2 = (round((run[b + 1][1] - run[b][1]) / G), round((run[b + 1][2] - run[b][2]) / G))
                if d1 != d2:
                    keep.append(run[b])
            if len(run) > 1:
                keep.append(run[-1])
            for b in range(len(keep) - 1):
                segs.append((keep[b][0], keep[b][1], keep[b][2], keep[b + 1][1], keep[b + 1][2]))
            if a < len(pts):
                vias.append((pts[a][1], pts[a][2]))
            start = a
    for L, ax, ay, bx, by in segs:
        t = pcbnew.PCB_TRACK(board); t.SetStart(pcbnew.VECTOR2I(mm(ax), mm(ay))); t.SetEnd(pcbnew.VECTOR2I(mm(bx), mm(by)))
        t.SetWidth(mm(width)); t.SetLayer(LAYERS[L]); t.SetNet(net); board.Add(t)
        stamp([L], n, seg_dist(ax, ay, bx, by), min(ax, bx), min(ay, by), max(ax, bx), max(ay, by), lambda k: half + HALF[k] + CLR + SAFE)
    for vx, vy in vias:
        add_via(vx, vy, net, n)
    return path


def add_via(vx, vy, net, n):
    v = pcbnew.PCB_VIA(board); v.SetPosition(pcbnew.VECTOR2I(mm(vx), mm(vy)))
    try:
        v.SetWidth(mm(VIA_D))
    except TypeError:
        v.SetWidth(pcbnew.F_Cu, mm(VIA_D))
    v.SetDrill(mm(VIA_DRILL)); v.SetLayerPair(pcbnew.F_Cu, pcbnew.B_Cu); v.SetNet(net); board.Add(v)
    dfn = (lambda vx, vy: (lambda x, y: max(0.0, math.hypot(x - vx, y - vy) - VIA_D / 2)))(vx, vy)
    stamp([0, 1], n, dfn, vx - VIA_D / 2, vy - VIA_D / 2, vx + VIA_D / 2, vy + VIA_D / 2, lambda k: HALF[k] + CLR + SAFE)


# ---- finish mode: existing copper is an obstacle; route one pad to the rest of its net, save, stop ----
if FINISH:
    for t in board.GetTracks():
        n = nid(t.GetNetname()) if t.GetNetname() else -1
        if t.GetClass() == 'PCB_VIA':
            p_ = t.GetPosition(); vx, vy = tomm(p_.x), tomm(p_.y)
            dfn = (lambda vx, vy: (lambda x, y: max(0.0, math.hypot(x - vx, y - vy) - VIA_D / 2)))(vx, vy)
            stamp([0, 1], n, dfn, vx - VIA_D / 2, vy - VIA_D / 2, vx + VIA_D / 2, vy + VIA_D / 2, lambda k: HALF[k] + CLR + SAFE)
        else:
            a_, b_ = t.GetStart(), t.GetEnd(); ax, ay, bx, by = tomm(a_.x), tomm(a_.y), tomm(b_.x), tomm(b_.y)
            L = 0 if t.GetLayer() == pcbnew.F_Cu else 1; hw = tomm(t.GetWidth()) / 2
            stamp([L], n, seg_dist(ax, ay, bx, by), min(ax, bx), min(ay, by), max(ax, bx), max(ay, by), (lambda hw: (lambda k: hw + HALF[k] + CLR + SAFE))(hw))
    for job in FINISH.split(','):
        name, pad = job.split(':'); ref, num = pad.split('.')
        n = nid(name)
        src = next(e for e in pads_by_net[name] if e['ref'] == ref and e['num'] == num)
        # the copper already joined to this pad (its own island): start from all of it, aim at everything else
        island = set(); pts = [(src['cx'], src['cy'])]; changed = True
        nt = [t for t in board.GetTracks() if t.GetNetname() == name and t.GetClass() != 'PCB_VIA']
        while changed:
            changed = False
            for t in nt:
                if id(t) in island:
                    continue
                ends = [(tomm(t.GetStart().x), tomm(t.GetStart().y)), (tomm(t.GetEnd().x), tomm(t.GetEnd().y))]
                if any(math.hypot(ex - px, ey - py) < 0.8 for ex, ey in ends for px, py in pts):
                    island.add(id(t)); pts += ends; changed = True
        srcc = list(src['cells'])
        for t in nt:
            if id(t) in island:
                a_, b_ = t.GetStart(), t.GetEnd(); L = 0 if t.GetLayer() == pcbnew.F_Cu else 1
                steps = max(1, int(math.hypot(b_.x - a_.x, b_.y - a_.y) / mm(G)))
                for q in range(steps + 1):
                    x = tomm(a_.x + (b_.x - a_.x) * q / steps); y = tomm(a_.y + (b_.y - a_.y) * q / steps)
                    srcc.append(L * N + round((y - OY) / G) * NX + round((x - OX) / G))
        src = dict(src, cells=srcc)
        others = [e for e in pads_by_net[name] if not (e['ref'] == ref and e['num'] == num)
                  and not any(math.hypot(e['cx'] - px, e['cy'] - py) < 0.8 for px, py in pts)]
        tg = [c for e in others for c in e['cells']]
        tc = [(round((e['cx'] - OX) / G), round((e['cy'] - OY) / G)) for e in others]
        for t in nt:   # the net's other tracks are targets too
            if id(t) not in island:
                a_, b_ = t.GetStart(), t.GetEnd(); L = 0 if t.GetLayer() == pcbnew.F_Cu else 1
                steps = max(1, int(math.hypot(b_.x - a_.x, b_.y - a_.y) / mm(G)))
                for q in range(steps + 1):
                    x = tomm(a_.x + (b_.x - a_.x) * q / steps); y = tomm(a_.y + (b_.y - a_.y) * q / steps)
                    tg.append(L * N + round((y - OY) / G) * NX + round((x - OX) / G))
        path = None
        for kind, w in (('pwr', W_PWR), ('sig', W_SIG)):
            path = astar(n, kind, src['cells'], tg, tc, (0, 0, NX - 1, NY - 1))
            if path:
                commit(path, n, name, w); print('finished', job, 'width', w); break
        if not path:
            print('could not finish', job)
    board.Save(os.path.join(HERE, 'best.kicad_pcb'))
    sys.exit(0)

# ---- route every net (power first, then short nets first) ----
nets = [nm for nm in pads_by_net if len(pads_by_net[nm]) > 1]
def span(nm):
    ps = pads_by_net[nm]
    return (max(p['cx'] for p in ps) - min(p['cx'] for p in ps)) + (max(p['cy'] for p in ps) - min(p['cy'] for p in ps))
PRIO = os.path.join(HERE, 'route_priority.txt')
prio = [l.strip() for l in open(PRIO)] if os.path.exists(PRIO) else []
DRV_NETS = {p_.GetNetname() for p_ in u3.Pads() if p_.GetNetname() and p_.GetNetname() != 'GND'}
nets.sort(key=lambda nm: (nm not in DRV_NETS, nm != 'GND', nm not in prio, prio.index(nm) if nm in prio else 0, nm not in POWER, span(nm)))
failed = []
t0 = time.time()
for nm in nets:
    n = nid(nm); kind = 'pwr' if nm in POWER else 'sig'; width = W_PWR if nm in POWER else W_SIG
    pads = pads_by_net[nm]
    done = [pads[0]]; todo = pads[1:]
    tree = set(pads[0]['cells'])
    while todo:
        targets = [c for p in todo for c in p['cells']]
        tcent = [(round((p['cx'] - OX) / G), round((p['cy'] - OY) / G)) for p in todo]
        allc = [c % N for c in list(tree) + targets]
        ii = [c % NX for c in allc]; jj = [c // NX for c in allc]
        path = None; cw = width; ck = kind
        for margin in (20, 60):
            m = int(margin / G)
            box = (max(0, min(ii) - m), max(0, min(jj) - m), min(NX - 1, max(ii) + m), min(NY - 1, max(jj) + m))
            path = astar(n, kind, list(tree), targets, tcent, box)
            if path:
                break
        if not path and kind == 'pwr':   # a narrower track where the wide one cannot pass (into fine-pitch pins)
            for margin in (20, 60):
                m = int(margin / G)
                box = (max(0, min(ii) - m), max(0, min(jj) - m), min(NX - 1, max(ii) + m), min(NY - 1, max(jj) + m))
                path = astar(n, 'sig', list(tree), targets, tcent, box)
                if path:
                    cw = W_SIG; break
        if not path:
            failed.append((nm, [f"{p['ref']}.{p['num']}" for p in todo])); break
        commit(path, n, nm, cw)
        end = path[-1]
        hit = next(p for p in todo if end in set(p['cells']))
        todo.remove(hit); done.append(hit)
        tree |= set(path) | set(hit['cells'])
print(f'routed {len(nets) - len(failed)}/{len(nets)} nets in {time.time() - t0:.0f} s')
for f in failed:
    print('FAILED', f)
if failed:   # next run routes these first
    with open(PRIO, 'w') as fh:
        fh.write(chr(10).join(dict.fromkeys([f[0] for f in failed] + prio)))

# ---- GND: thermal vias in the DRV8833 pad, a via beside every SMD GND pad, then stitching ----
gnd = board.FindNet('GND'); gn = nid('GND')
# ---- GND stitching vias: tie the planes together where there is open copper all around ----
gnd = board.FindNet('GND'); gn = nid('GND'); count = 0
step = int(12 / G)
for j in range(step // 2, NY, step):
    for i in range(step // 2, NX, step):
        for dj in range(0, step, 3):
            for di in range(0, step, 3):
                ii, jj = i + di, j + dj
                if ii >= NX or jj >= NY:
                    continue
                k = jj * NX + ii
                rr = int(1.5 / G)
                if ii - rr < 0 or jj - rr < 0 or ii + rr >= NX or jj + rr >= NY:
                    continue
                if all(own['pwr'][L][(jj + b) * NX + ii + a] == 0 for L in (0, 1) for a in range(-rr, rr + 1) for b in range(-rr, rr + 1)):
                    add_via(cx(ii), cy(jj), gnd, gn); count += 1
                    break
            else:
                continue
            break
print('GND stitching vias', count)
board.Save(PCB)
print('saved')
