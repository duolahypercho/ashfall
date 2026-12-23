# blender -b -P rig_raiken.py   low.blend + repaired textures -> work/raiken/rigged.blend and ../raiken/raiken.glb
# Cuts the coat skirt loose from the trousers, lines it, closes the trousers behind it, builds the shared skeleton with RAIKEN's own joints plus cloth and hair chains, and weights it.
import bpy, bmesh, sys, os, heapq, math, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'raiken', ''); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
sys.path.insert(0, here); import facelib
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['raiken']; me = ob.data
SHIFT = -.035                                                    # puts the ankles and hips over the origin like the shared skeleton
get = lambda col, attr, k, t=np.float32: (lambda a: (col.foreach_get(attr, a), a.reshape(-1, k) if k > 1 else a)[1])(np.empty(len(col) * k, t))
base, rmap, nmap = [np.load(W + q + '_fixed.npy').astype(np.float32) for q in ('base', 'rm', 'normal')]; uvp = facelib.patches(base, rmap, nmap, np.load(W + 'pos.npy').astype(np.float32)); srgb = np.clip(base, 0, 1) ** .4545; H, WD = srgb.shape[:2]
def sample(uv): return srgb[np.clip((uv[:, 1] * H).astype(int), 0, H - 1), np.clip((uv[:, 0] * WD).astype(int), 0, WD - 1)]

# ---- 1. which faces belong to the coat skirt: grow from sure faces of both sides, crossing a crease is expensive ----------------------------
nf = len(me.polygons); fc = get(me.polygons, 'center', 3); fn = get(me.polygons, 'normal', 3); col = sample(get(me.uv_layers[0].data, 'uv', 2).reshape(nf, 3, 2).mean(1))
teal = (col[:, 1] > col[:, 0] * 1.5) & (col[:, 1] > .2); navy = (col[:, 2] > col[:, 1] * 1.1) & (col.max(1) < .62)
zone = (fc[:, 2] > .80) & (fc[:, 2] < 1.02) & ~teal
seed = np.zeros(nf, np.int8)
seed[zone & navy & (fc[:, 2] > .897) & (fc[:, 2] < .985)] = 1; seed[zone & (fc[:, 2] > 1.0)] = 1
seed[zone & (fc[:, 2] < .84)] = 2; seed[zone & (np.abs(fc[:, 0]) < .025) & (fc[:, 1] < 0) & (fc[:, 2] < .965)] = 2
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table()
near = {i: [] for i in np.nonzero(zone)[0].tolist()}
for e in bm.edges:
    if len(e.link_faces) != 2: continue
    a, b = e.link_faces[0].index, e.link_faces[1].index
    if a not in near or b not in near: continue
    d = fc[b] - fc[a]; ang = math.acos(max(-1, min(1, float(fn[a] @ fn[b])))); concave = float(d @ fn[a]) > 0
    c = float(np.linalg.norm(d)) * (1 + (90 * max(0, ang - .15) if concave else .5 * ang)); near[a].append((b, c)); near[b].append((a, c))
lab = np.zeros(nf, np.int8); dist = {}; heap = [(0., int(i), int(seed[i])) for i in np.nonzero(seed)[0]]; heapq.heapify(heap)
while heap:
    d, i, l = heapq.heappop(heap)
    if lab[i]: continue
    lab[i] = l
    for j, c in near[i]:
        if not lab[j]: heapq.heappush(heap, (d + c, j, l))
print('coat faces', (lab == 1).sum(), 'trouser faces', (lab == 2).sum())

# ---- 2. cut, line the coat, close the trousers -------------------------------------------------------------------------------------------
part = bm.faces.layers.int.new('part')                            # 1 coat skirt outside, 2 its lining, 3 trouser top, 0 the rest
for i in np.nonzero(lab == 1)[0].tolist(): bm.faces[i][part] = 1
cut = [e for e in bm.edges if len(e.link_faces) == 2 and {int(lab[f.index]) for f in e.link_faces} == {1, 2}]
bmesh.ops.split_edges(bm, edges=cut)
uvl = bm.loops.layers.uv.active; bm.normal_update()
skirt = [f for f in bm.faces if f[part] == 1 and f.calc_center_median().z < .985]
vn = {v: v.normal.copy() for f in skirt for v in f.verts}
lining = {}
def inner(v):
    if v not in lining:
        p = v.co; edge = any(len(e.link_faces) == 1 for e in v.link_edges); lining[v] = v if edge else bm.verts.new(p - vn[v] * .007)
    return lining[v]
for f in skirt:
    if vn[f.verts[0]].z < -.75 or f.normal.z < -.6: continue        # the under side of the hem stays single
    vs = [inner(l.vert) for l in reversed(f.loops[:])]
    if len(set(vs)) < 3 or all(a is b for a, b in zip(vs, [l.vert for l in reversed(f.loops[:])])): continue
    try: g = bm.faces.new(vs)
    except ValueError: continue
    g[part] = 2; g.smooth = True
    for l, m in zip(g.loops, reversed(f.loops[:])): l[uvl].uv = m[uvl].uv
rim = [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0][part] == 0]
print('cut edges', len(cut), 'trouser rim', len(rim)); up = {}
def rise(v, k):
    if (v, k) not in up:
        p = v.co; y0 = .012; r = math.hypot(p.x / .150, (p.y - y0) / .100) or 1; t = k / 3; z = p.z + max(0, .99 - p.z) * t; s = 1 + (min(1, .98 / r) - 1) * min(1, t * 1.6)
        up[(v, k)] = bm.verts.new((p.x * s, y0 + (p.y - y0) * s, z)) if k else v
    return up[(v, k)]
plain = min((f for f in bm.faces if f[part] == 0 and .70 < f.calc_center_median().z < .76 and abs(f.calc_center_median().x) > .05 and f.calc_center_median().y < -.05 and sample(np.array([f.loops[0][uvl].uv]))[0].min() > .55), key=lambda f: abs(abs(f.calc_center_median().x) - .10)); spot = plain.loops[0][uvl].uv.copy()   # plain trouser cloth
for e in rim:
    lp = e.link_loops[0]; a, b = lp.vert, lp.link_loop_next.vert; ua, ub = lp[uvl].uv.copy(), lp.link_loop_next[uvl].uv.copy()
    for k in range(3):
        g = bm.faces.new((rise(b, k), rise(a, k), rise(a, k + 1), rise(b, k + 1))); g[part] = 3; g.smooth = True
        for l, u in zip(g.loops, (ub, ua, ua, ub)): l[uvl].uv = spot + (u - spot) * .004
MZ, HW = 1.5113, .0255; lipline = lambda q: MZ + 0 * q; facelib.cut_mouth(bm, lipline, HW, -.012, uvp)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()
n = len(me.vertices); co = get(me.vertices, 'co', 3); co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2); prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt)
mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); vp = np.zeros(n, np.int32); vp[tri[prt == 0].ravel()] = 0
for k in (3, 1, 2): vp[tri[prt == k].ravel()] = k
x, y, z = co.T; ax = np.abs(x); mx, mn = c.max(1), c.min(1); print('vertices', n, 'triangles', nf)

# ---- 3. joints (Blender axes, metres) ----------------------------------------------------------------------------------------------------
J = {b: Vector((p[0], -p[2], p[1])) for b, _, p in BONES}; parent = {b: q for b, q, _ in BONES}; order = [b for b, _, _ in BONES]
def put(name, a, b, h):
    if name + 'L' in J: J[name + 'L'] = Vector((a, b, h)); J[name + 'R'] = Vector((-a, b, h))
    else: J[name] = Vector((a, b, h))
for q in (('hips', 0, -.004, .93), ('spine', 0, -.010, 1.04), ('chest', 0, .002, 1.19), ('neck', 0, .028, 1.405), ('head', 0, .016, 1.485),
          ('clavicle', .035, .022, 1.362), ('upperArm', .187, .036, 1.360), ('foreArm', .430, .039, 1.355), ('hand', .660, .034, 1.359), ('fingersA', .748, .034, 1.35), ('fingersB', .787, .034, 1.348), ('thumb', .690, .005, 1.340), ('weapon', .735, .032, 1.326),
          ('index1', .746, .002, 1.350), ('index2', .788, .002, 1.349), ('index3', .817, .002, 1.346), ('middle1', .750, .025, 1.352), ('middle2', .796, .025, 1.350), ('middle3', .828, .026, 1.346),
          ('ring1', .747, .048, 1.350), ('ring2', .789, .048, 1.348), ('ring3', .816, .048, 1.345), ('pinky1', .743, .068, 1.347), ('pinky2', .776, .068, 1.345), ('pinky3', .797, .068, 1.343),
          ('thumb1', .678, .014, 1.345), ('thumb2', .706, -.013, 1.335), ('thumb3', .731, -.032, 1.324), ('thigh', .108, -.002, .90), ('shin', .158, .000, .50), ('foot', .203, .010, .095), ('toe', .211, -.100, .030)): put(*q)
tips = {}
def chain(name, par, pts):
    for i, p in enumerate(pts[:-1]):
        b = name + str(i + 1); order.append(b); parent[b] = par if i == 0 else name + str(i); J[b] = Vector(p)
    tips[name + str(len(pts) - 1)] = Vector(pts[-1]) - Vector(pts[-2])
ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
w = {}
def add(bone, val):
    w[bone] = w.get(bone, 0) + val

# ---- 4. body weights ---------------------------------------------------------------------------------------------------------------------
c[mtag > 0] = (.5, .3, .25); tealv = (c[:, 1] > c[:, 0] * 1.5) & (c[:, 1] > .2); sat = (mx - mn) / np.maximum(mx, 1e-3)
hairv = (z > 1.47) & (sat < .2) & (mx > .2) & ~((ax < .055) & (y < -.03) & (z < 1.60) & (y > -.092)) & (c[:, 2] > c[:, 0] * .88)
limb = ss(-.05, .05, ax - (.187 + .28 * np.maximum(0, 1.335 - z))) * (z > 1.15) * ~tealv
low = 1 - ss(.80, .945, z - .10 * np.clip(ax - .10, 0, .1)); low = np.where(vp == 3, low * .5, low); low[(vp == 1) | (vp == 2)] = 0
trunk = (1 - limb) * (1 - low)
hs, sc = ss(.985, 1.095, z), ss(1.115, 1.265, z); up = ss(1.385, 1.435, z) * (ax < .10); hd = np.maximum(ss(1.452, 1.512, z + np.clip(-.02 - y, 0, .05)), (z > 1.47) * hairv)
up = np.where(tealv, .35 * ss(1.36, 1.44, z), up); hd = np.where(tealv, 0, hd)
clav = .65 * ss(.05, .17, ax) * ss(1.24, 1.33, z) * (1 - up)
add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - np.maximum(up, hd)) * (1 - clav))
add('neck', trunk * np.maximum(up, hd) * (1 - hd)); add('head', trunk * hd)
fing = [('index', .002), ('middle', .025), ('ring', .048), ('pinky', .068)]
for s, sg in (('L', 1), ('R', -1)):
    side = ss(-.012, .012, x * sg); on = (x * sg > 0).astype(np.float32)
    add('clavicle' + s, trunk * hs * sc * clav * on)
    el, wr = ss(-.04, .04, ax - J['foreArmL'].x), ss(-.022, .022, ax - J['handL'].x); arm = limb * on
    add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
    # thumb: distance to its own line against the line of the palm
    a, b = np.array(J['thumb1L']), np.array(J['thumb3L']); p = np.stack([ax, y, z], 1); t = np.clip(((p - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1.5); dt = np.linalg.norm(p - a - t[:, None] * (b - a), axis=1)
    front = ss(.000, -.014, y + .35 * np.clip(ax - .70, 0, .1)) if False else ss(0, 1, (-(y) - .004 + .25 * (.70 - ax)) / .016); th = np.where(t > 0, ss(.030, .020, dt) if False else 1 - ss(.018, .030, dt), 0) * np.maximum(front, ss(.5, 1, t) * (y < -.012))
    tl = t * np.linalg.norm(b - a); l1 = (J['thumb2L'] - J['thumb1L']).length; l2 = l1 + (J['thumb3L'] - J['thumb2L']).length
    k1, k2 = ss(-.008, .008, tl - l1), ss(-.006, .006, tl - l2); add('thumb1' + s, hand * th * (1 - k1)); add('thumb2' + s, hand * th * k1 * (1 - k2)); add('thumb3' + s, hand * th * k1 * k2)
    rest = hand * (1 - th); lane = np.argmin(np.abs(y[:, None] - np.array([f[1] for f in fing])), 1); kn = np.zeros(n, np.float32)
    for i, (f, yy) in enumerate(fing):
        jx = [J[f + str(q) + 'L'].x for q in (1, 2, 3)]; m = rest * (lane == i); k = [ss(-.012, .012, ax - jx[0]), ss(-.007, .007, ax - jx[1]), ss(-.006, .006, ax - jx[2])]
        add(f + '1' + s, m * k[0] * (1 - k[1])); add(f + '2' + s, m * k[1] * (1 - k[2])); add(f + '3' + s, m * k[2]); kn += (lane == i) * k[0]
    add('hand' + s, rest * (1 - kn))
    leg = low * side; kz = z - .12 * (y + .02); knee = 1 - ss(.425, .565, kz); ank = 1 - ss(.075, .125, z - .15 * np.clip(-y - .03, 0, .1)); toe = ss(.085, .12, -y) * (z < .1)
    add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)

# ---- 5. cloth and hair -------------------------------------------------------------------------------------------------------------------
def take(free, parts):                                           # hand a share of each vertex over to a chain
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)
ZS = [1.262, 1.185, 1.105, 1.02, .935, .83]
for s, sg, names in (('L', 1, ('scarfA', 'scarfB')), ('R', -1, ('scarfC', 'scarfD'))):
    m = tealv & (x * sg > .02) & (z < 1.30) & (y > .06); cen = []
    for h in ZS:
        q = co[m & (np.abs(z - h) < .02)]; lo, hi = np.percentile(q[:, 0] * sg, [8, 92]); cen.append([(lo + (hi - lo) * f, float(np.median(q[:, 1]))) for f in (.22, .78)])
    for i, nm in enumerate(names): chain(nm, 'chest', [(cen[k][i][0] * sg, cen[k][i][1], ZS[k]) for k in range(6)])
    xi = np.interp(-z, [-h for h in ZS], [q[0][0] for q in cen]); xo = np.interp(-z, [-h for h in ZS], [q[1][0] for q in cen]); f = ss(0, 1, (x * sg - xi) / (xo - xi)); parts = {}
    lv = [ss(.03, -.03, 0) if False else 1 - ss(-.032, .032, z - h) for h in ZS[:5]]
    for nm, g in zip(names, (1 - f, f)):
        for k in range(5): parts[nm + str(k + 1)] = g * lv[k] * (1 - lv[k + 1] if k < 4 else 1) / np.maximum(lv[0], 1e-6)
    take(m * lv[0], parts)
A = np.radians([-155, -112, -72, -34, 34, 72, 112, 155]); phi = np.arctan2(x, -(y + .012)); sk = (vp == 1) | (vp == 2)      # angle from the front, his left positive
Z2 = [.985, .925]; parts = {}; names = ['cloth' + q for q in 'ABCDEFGH']
for a, nm in zip(A, names):
    pts = []
    for h in (.985, .925, .862):
        q = sk & (vp == 1) & (np.abs(z - max(h, .872)) < .02) & (np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi) < .2); pts.append((float(np.median(x[q])), float(np.median(y[q])), h))
    chain(nm, 'hips', pts)
idx = np.searchsorted(A, phi); a0, a1 = A[(idx - 1) % 8], A[idx % 8]; gap = (a1 - a0) % (2 * np.pi); f = ((phi - a0) % (2 * np.pi)) / gap; f = np.where((idx == 4), (f > .5) * 1., f)   # the front is open: no weight across the slit
l2 = 1 - ss(-.03, .03, z - Z2[1])
for i, nm in enumerate(names):
    g = np.where((idx - 1) % 8 == i, 1 - f, 0) + np.where(idx % 8 == i, f, 0); parts[nm + '1'] = g * (1 - l2); parts[nm + '2'] = g * l2
take(sk * (1 - ss(.962, 1.0, z)), parts)
for s, sg in (('L', 1), ('R', -1)):                               # billow of the trouser legs above the cuff
    ctr = np.array([.160 * sg, .004]); parts = {}; tot = 1e-6; g = {}
    for nm, d in (('pantsF', (0, -1)), ('pantsO', (sg, 0)), ('pantsB', (0, 1))):
        r = np.stack([x - ctr[0], y - ctr[1]], 1); r /= np.maximum(np.linalg.norm(r, axis=1, keepdims=True), 1e-4); g[nm + s] = np.clip(r @ np.array(d), 0, 1) ** 2; tot = tot + g[nm + s]
        o = nm + s; order.append(o + '1'); parent[o + '1'] = 'shin' + s; J[o + '1'] = Vector((ctr[0] + d[0] * .05, ctr[1] + d[1] * .05, .56)); tips[o + '1'] = Vector((d[0] * .05, d[1] * .05, -.12))
    cloth = (vp == 0) & (z > .36) & (z < .66) & (x * sg > .02) & (mx > .3); amt = cloth * .55 * ss(.375, .45, z) * (1 - ss(.50, .62, z)) * np.clip(tot, 0, 1)
    take(amt, {k + '1': v / tot for k, v in g.items()})
C = np.array([0, .005, 1.60]); d = co - C; r = np.linalg.norm(d, axis=1); d = d / np.maximum(r, 1e-4)[:, None]
K = {'hairA': (.35, -.93, .12), 'hairB': (-.45, -.88, .10), 'hairC': (.25, -.30, .92), 'hairD': (-.25, .25, .94), 'hairE': (.95, .10, .15), 'hairF': (-.95, .10, .15), 'hairG': (.30, .88, .35), 'hairH': (-.25, .90, -.35)}
g = {k: np.exp(9 * (d @ (np.array(v) / np.linalg.norm(v)))) for k, v in K.items()}; tot = sum(g.values()); far = ss(.145, .205, r); parts = {}
for k, v in K.items():
    u = np.array(v) / np.linalg.norm(v); chain(k, 'head', [tuple(C + u * q) for q in (.10, .165, .225)]); parts[k + '1'] = g[k] / tot * (1 - far); parts[k + '2'] = g[k] / tot * far
take(hairv * .85 * ss(.105, .165, r), parts)

# ---- face: small bones under the head, moved by the game (not simulated)
fr = (~hairv) & (~tealv) & (y < -.02) & (z > 1.45) & (z < 1.63) & (ax < .09); surf = lambda X, Z: float(y[fr & (np.abs(ax - X) < .006) & (np.abs(z - Z) < .005)].min())
def fbone(name, X, Z, pos=None): order.append(name); parent[name] = 'head'; J[name] = Vector(pos or (X, surf(abs(X), Z), Z))
fp = {}; fbone('face_jaw', 0, 0, (0, .000, 1.530)); inside = mtag > 0
fp['face_jaw'] = facelib.jaw_weight(co, mtag, fr & ~inside, lipline, HW, 1.476, (-.050, -.012))
for s, sg in (('L', 1), ('R', -1)):
    on = fr * (x * sg > 0) * ~inside; bell = lambda X, Z, rx, rz: np.exp(-((x * sg - X) / rx) ** 2 - ((z - Z) / rz) ** 2) * on
    fbone('face_lid' + s, .030 * sg, 1.5715); fp['face_lid' + s] = facelib.lid_weight(co, on * (1 - (mx < .42) * ss(1.5728, 1.5736, z)) * ss(.0160, .0205, ax), sg, .030, 1.5715, .010, .019)
    fbone('face_brow' + s, .029 * sg, 1.5805); fp['face_brow' + s] = bell(.029, 1.5815, .024, .006) * .9 * (1 - fp['face_lid' + s])
    fbone('face_mouth' + s, .0255 * sg, MZ); fp['face_mouth' + s] = bell(.0265, MZ, .009, .008) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); over = np.maximum(tot, 1); take(np.minimum(tot, 1), {k: v / np.maximum(tot, 1e-6) for k, v in fp.items()}); print('face points', int((tot > .3).sum()))

# ---- 6. smooth, four strongest, normalise ------------------------------------------------------------------------------------------------
M = np.stack([np.broadcast_to(np.asarray(w.get(b, 0), np.float32), (n,)) for b in order], 1).astype(np.float32); M = np.clip(M, 0, None)
key = np.unique(np.round(co * 1e5).astype(np.int64), axis=0, return_inverse=True)[1].ravel()                      # nothing splits at uv seams; the cut stays cut
e = np.unique(np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1), axis=0); deg = np.bincount(e.ravel(), minlength=n)[:, None]
free = 1 - .85 * ((z > 1.30) & (ax > .73)) - .85 * fr; free[mtag > 0] = 0                       # fingers are close together: hardly any smoothing there
for _ in range(6):
    q = np.zeros_like(M); np.add.at(q, e[:, 0], M[e[:, 1]]); np.add.at(q, e[:, 1], M[e[:, 0]]); M += (q / np.maximum(deg, 1) - M) * (.5 * free)[:, None]
o4 = np.argsort(-M, 1)[:, :4]; v4 = np.take_along_axis(M, o4, 1); v4[v4 < .01] = 0; print('weight sum before', v4.sum(1).min(), v4.sum(1).max()); v4 /= np.maximum(v4.sum(1, keepdims=True), 1e-6)

arm = bpy.data.armatures.new('Armature'); ar = bpy.data.objects.new('Armature', arm); S.collection.objects.link(ar); bpy.context.view_layer.objects.active = ar; bpy.ops.object.mode_set(mode='EDIT')
for b in order:
    q = arm.edit_bones.new(b); q.head = J[b]; q.tail = J[b] + Vector((0, 0, .03)); q.roll = 0
    if parent[b]: q.parent = arm.edit_bones[parent[b]]
bpy.ops.object.mode_set(mode='OBJECT')
for b, t in tips.items(): arm.bones[b]['tip'] = [t.x, t.z, -t.y]    # Godot axes
for i, b in enumerate(order):
    g = ob.vertex_groups.new(name=b)
    for k in range(4):
        m = np.nonzero((o4[:, k] == i) & (v4[:, k] > 0))[0]
        for q in np.unique(np.round(v4[m, k], 3)): g.add(m[np.round(v4[m, k], 3) == q].tolist(), float(q), 'REPLACE')
ob.modifiers.new('Armature', 'ARMATURE').object = ar; ob.parent = ar; ob.name = me.name = 'Raiken'
for q in list(me.attributes):
    if q.name in ('part', 'mouth'): me.attributes.remove(q)

# ---- 7. material and files ---------------------------------------------------------------------------------------------------------------
def image(name, a, data):
    im = bpy.data.images.new(name, a.shape[1], a.shape[0], alpha=False); im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'; px = np.ones(a.shape[:2] + (4,), np.float32); px[..., :3] = np.clip(a, 0, 1); im.pixels.foreach_set(px.ravel())
    im.filepath_raw = W + name + '.png'; im.file_format = 'PNG'; im.save(); im.pack(); return im
ok = np.abs(np.load(W + 'pos.npy').astype(np.float32)).sum(2) > 1e-6
rm, ao = rmap, np.load(W + 'ao_fixed.npy').astype(np.float32)[..., :1]
base_s = np.where(base <= .0031308, base * 12.92, 1.055 * np.clip(base, 1e-6, 1) ** (1 / 2.4) - .055)
i1 = image('raiken_albedo', base_s, False); i2 = image('raiken_orm', np.concatenate([ao, rm[..., :1], rm[..., 1:2]], 2), True); i3 = image('raiken_normal', nmap, True)
mat = bpy.data.materials.new('raiken'); mat.use_nodes = True; nt = mat.node_tree; p = next(q for q in nt.nodes if q.type == 'BSDF_PRINCIPLED')
def tex(im): t = nt.nodes.new('ShaderNodeTexImage'); t.image = im; return t.outputs[0]
nt.links.new(tex(i1), p.inputs['Base Color']); sep = nt.nodes.new('ShaderNodeSeparateColor'); nt.links.new(tex(i2), sep.inputs[0]); nt.links.new(sep.outputs[1], p.inputs['Roughness']); nt.links.new(sep.outputs[2], p.inputs['Metallic'])
nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex(i3), nm.inputs['Color']); nt.links.new(nm.outputs[0], p.inputs['Normal']); me.materials.clear(); me.materials.append(mat)
bpy.ops.wm.save_as_mainfile(filepath=W + 'rigged.blend')
out = os.path.join(here, '..', 'raiken'); os.makedirs(out, exist_ok=True); bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); ar.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(out, 'raiken.glb'), use_selection=True, export_format='GLB', export_animations=False, export_extras=True, export_yup=True, export_all_influences=False, export_tangents=True, export_image_format='AUTO', export_def_bones=False)
print('bones', len(order), 'glb MB', round(os.path.getsize(os.path.join(out, 'raiken.glb')) / 1e6, 1))
