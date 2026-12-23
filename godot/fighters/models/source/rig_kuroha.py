# blender -b -P rig_kuroha.py   low.blend + repaired textures -> work/kuroha/rigged.blend and ../kuroha/kuroha.glb
# The fused wing sheet below the arm is cut away and rebuilt as separate overlapping feathers; the waistcoat skirt is cut loose from the feathered thighs
# and lined, the body closed under it; the three tags and their cords are new pieces; the beak is opened along the mouth line.
import bpy, bmesh, sys, os, math, heapq, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
from riglib import *
from facelib import lid_weight
W = os.path.join(here, 'work', 'kuroha', ''); OUT = os.path.join(here, '..', 'kuroha')
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['kuroha']; me = ob.data
SHIFT = -.175                                                    # puts the ankles and hips over the origin like the shared skeleton
get = lambda col, attr, k, t=np.float32: (lambda a: (col.foreach_get(attr, a), a.reshape(-1, k) if k > 1 else a)[1])(np.empty(len(col) * k, t))
base0 = load(W, 'base'); base = load(W, 'base_fixed'); R = base.shape[0]; pos = load(W, 'pos')
s0 = np.clip(base0, 0, 1) ** (1 / 2.2)
def sample(img, uv): return img[np.clip((uv[:, 1] * R).astype(int), 0, R - 1), np.clip((uv[:, 0] * R).astype(int), 0, R - 1)]
co = get(me.vertices, 'co', 3); co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()

# ---- 1. waistcoat skirt: grow from sure cloth and sure feathers, crossing a crease is expensive -------------------------------------------
nf = len(me.polygons); fc = get(me.polygons, 'center', 3); fn = get(me.polygons, 'normal', 3); col = sample(s0, get(me.uv_layers[0].data, 'uv', 2).reshape(nf, 3, 2).mean(1))
cx, cy, cz = fc.T
trim = (col[:, 2] > col[:, 1] * 1.3) & (col.max(1) > .47)
zone = (cz > .76) & (cz < 1.15) & (np.abs(cx) < .30)
# the hem: the lowest purple trim in every direction; nothing below it is skirt
phi_ = np.arctan2(cx, -cy); bins = np.linspace(-np.pi, np.pi, 37); mid = (bins[:-1] + bins[1:]) / 2; hz = np.full(36, np.nan)
for i in range(36):
    m = trim & zone & (cz < 1.02) & (cz > .80) & (phi_ >= bins[i]) & (phi_ < bins[i + 1])
    if m.sum() > 4: hz[i] = np.percentile(cz[m], 3)
ok_ = ~np.isnan(hz); hz = np.interp(mid, mid[ok_], hz[ok_], period=2 * np.pi); zh = np.interp(phi_, mid, hz, period=2 * np.pi)
seed = np.zeros(nf, np.int8)
seed[zone & (cz > 1.03) & (cy < .02) & (np.abs(cx) < .15)] = 1
seed[zone & (cz > 1.04) & (cy > .02) & (np.abs(cx) < .12)] = 1
seed[zone & trim & (cz < 1.02)] = 1
seed[zone & (cz < zh - .012)] = 2
print('hem heights', np.round(hz[::3], 2))
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table()
near = {i: [] for i in np.nonzero(zone)[0].tolist()}
for e in bm.edges:
    if len(e.link_faces) != 2: continue
    a, b = e.link_faces[0].index, e.link_faces[1].index
    if a not in near or b not in near: continue
    d = fc[b] - fc[a]; ang = math.acos(max(-1, min(1, float(fn[a] @ fn[b])))); concave = float(d @ fn[a]) > 0
    c = float(np.linalg.norm(d)) * (1 + (40 * max(0, ang - .2) if concave else .6 * ang)) * (1 + 1.5 * float(abs(col[a].max() - col[b].max()) > .08)); near[a].append((b, c)); near[b].append((a, c))
lab = np.zeros(nf, np.int8); heap = [(0., int(i), int(seed[i])) for i in np.nonzero(seed)[0]]; heapq.heapify(heap)
while heap:
    d, i, l = heapq.heappop(heap)
    if lab[i]: continue
    lab[i] = l
    for j, c in near[i]:
        if not lab[j]: heapq.heappush(heap, (d + c, j, l))
print('skirt faces', int((lab == 1).sum()), 'feather faces', int((lab == 2).sum()))
part = bm.faces.layers.int.new('part')                          # 1 skirt, 2 lining, 3 closed body under it, 4 lower beak, 5/6 beak inside
for i in np.nonzero(lab == 1)[0].tolist(): bm.faces[i][part] = 1
uvl = bm.loops.layers.uv.active

# ---- 2. tags and cords: lay the fused ones flat into the skirt ----------------------------------------------------------------------------
vuv_ = {}
for f in bm.faces:
    for l in f.loops: vuv_[l.vert] = l[uvl].uv.copy()
vs = list(vuv_); vp_ = np.array([v.co for v in vs], np.float32); vc = sample(s0, np.array([vuv_[v] for v in vs], np.float32))
X, Y, Z = vp_.T
front = (np.abs(X) < .15) & (Y < -.075) & (Z > .95) & (Z < 1.168)
nrm_ = np.array([v.normal for v in vs], np.float32)
ref = (np.abs(X) < .17) & (Y < -.04) & (Z > .93) & (Z < 1.165) & (nrm_[:, 1] < -.55) & (vc.max(1) < .30)
A = lambda x, z: np.stack([np.ones_like(x), x, z, x * x, z * z, x * z], 1)
coef = np.linalg.lstsq(A(X[ref], Z[ref] - 1.05), Y[ref], rcond=None)[0]
surf = lambda x, z: A(np.atleast_1d(np.float64(x)), np.atleast_1d(np.float64(z)) - 1.05) @ coef
yfit = surf(X, Z)
fused = (np.abs(X) < .105) & (Z > 1.08) & (Z < 1.166)
for x_, z1, z0 in ((-.0825, 1.135, 1.022), (0, 1.093, .984), (.084, 1.135, 1.022)): fused |= (np.abs(X - x_) < .045) & (Z > z0 - .014) & (Z < z1 + .01)
fused &= front & (Y < yfit)
for i in np.nonzero(fused)[0]: vs[i].co.y = max(float(yfit[i]) - .002, vs[i].co.y)
print('tag points laid flat', int(fused.sum()), 'skirt front y at 1.05', float(surf(0, 1.05)[0]))

# ---- 3. beak: cut along the mouth line -----------------------------------------------------------------------------------------------------
ML = np.array([(-.30, 1.655), (-.245, 1.668), (-.222, 1.686), (-.195, 1.700), (-.165, 1.712), (-.127, 1.721), (-.10, 1.726)])
line = lambda y: float(np.interp(y, ML[:, 0], ML[:, 1]))
beakf = [f for f in bm.faces if all(abs(v.co.x) < .05 and v.co.y < -.118 and abs(v.co.z - line(v.co.y)) < .045 and v.co.z > 1.645 for v in f.verts)]
bv = {v for f in beakf for v in f.verts}
for v in bv: v.co.z -= line(v.co.y)
r = bmesh.ops.bisect_plane(bm, geom=list(bv) + list({e for f in beakf for e in f.edges}) + beakf, dist=2e-5, plane_co=(0, 0, 0), plane_no=(0, 0, 1))
cut = [e for e in r['geom_cut'] if isinstance(e, bmesh.types.BMEdge)]; new = {v for e in cut for v in e.verts}
for v in bv | new: v.co.z += line(v.co.y)
bmesh.ops.split_edges(bm, edges=cut); bm.normal_update()
jawf = [f for f in bm.faces if all(abs(v.co.x) < .05 and v.co.y < -.118 and 1.635 < v.co.z <= line(v.co.y) + 1e-4 for v in f.verts) and f.calc_center_median().z < line(f.calc_center_median().y)]
for f in jawf: f[part] = 4
rim = [e for e in bm.edges if e.is_boundary and all(abs(v.co.x) < .05 and v.co.y < -.11 and abs(v.co.z - line(v.co.y)) < 3e-4 for v in e.verts)]
up_ = [e for e in rim if e.link_faces[0][part] != 4]; lo = [e for e in rim if e.link_faces[0][part] == 4]
RIM = [[v.co.copy() for v in {v for e in es for v in e.verts}] for es in (up_, lo)]
print('beak cut edges', len(cut), 'jaw faces', len(jawf), 'rim', len(up_), len(lo))

# ---- 3b. upper lids -------------------------------------------------------------------------------------------------------------------------
from mathutils.bvhtree import BVHTree
ps0 = np.clip(base0, 0, 1) ** (1 / 2.2)
vio0 = (np.abs(pos).sum(2) > 1e-6) & (pos[..., 2] > 1.70) & (np.abs(pos[..., 0]) < .09) & (pos[..., 1] + SHIFT < -.045) & (ps0[..., 2] > ps0[..., 1] * 1.35) & (ps0[..., 2] > .42)
eyepts = pos[vio0]; bvh = BVHTree.FromBMesh(bm)
LIDS = {}
for s_, sg in (('L', 1), ('R', -1)):
    q = eyepts[eyepts[:, 0] * sg > .012]; x0, x1 = np.percentile(q[:, 0] * sg, [.7, 99.3]); zlo, zhi = np.percentile(q[:, 2], [.7, 99.3])
    cols = 12; xs = np.linspace(x0 - .0035, x1 + .0035, cols); top = []; bot = []
    for xa in xs:
        m = np.abs(q[:, 0] * sg - np.clip(xa, x0 + .002, x1 - .002)) < .0022
        top.append(float(np.percentile(q[m, 2], 98)) if m.sum() > 4 else float(zhi)); bot.append(float(np.percentile(q[m, 2], 2)) if m.sum() > 4 else float(zlo))
    top = np.convolve(np.pad(top, 1, 'edge'), [.25, .5, .25], 'valid') + .0022; bot = np.convolve(np.pad(bot, 1, 'edge'), [.25, .5, .25], 'valid') - .0028
    T_ = float((top - bot).max()); LIDS[s_] = (sg, xs, top, bot, T_)
    print('lid', s_, 'eye x', round(float(x0), 4), round(float(x1), 4), 'travel', round(T_, 4))
def eye_surface(x, z):
    hit = bvh.ray_cast(Vector((x, -.6, z)), Vector((0, 1, 0)))
    return hit[0].y if hit[0] is not None else None
LIDGEO = {}
for s_, (sg, xs, top, bot, T_) in LIDS.items():
    NR = 7; grid = np.zeros((len(xs), NR, 3))
    for i, xa in enumerate(xs):
        prev_y = None
        for j in range(NR):
            v = j / (NR - 1); zz = float(top[i] - v * (top[i] - bot[i]))
            ys_ = [eye_surface(xa * sg + dx, zz + dz) for dx in (-.0012, 0, .0012) for dz in (-.0012, 0, .0012)]
            ys_ = [a for a in ys_ if a is not None]; yy = (min(ys_) if ys_ else prev_y) - .0016; prev_y = yy + .0016
            grid[i, j] = (xa * sg, yy, zz)
    for i in range(len(xs)):                                   # a lid is smooth: no notches from the brow feathers
        for j in range(1, NR - 1): grid[i, j, 1] = min(grid[i, j, 1], (grid[i, j - 1, 1] + grid[i, j + 1, 1]) / 2)
    LIDGEO[s_] = (grid, top, bot, T_)

# ---- 4. wing: take the fused sheet below the arm away --------------------------------------------------------------------------------------
gone = []
for f in bm.faces:
    c = f.calc_center_median()
    if 1.0 < c.z < (1.432 if .29 < abs(c.x) < .73 else 1.405) and abs(c.x) > (.232 if c.z > 1.33 else (.208 if c.z > 1.17 else .26)) and abs(c.y - .005) < .12 and f[part] != 1: gone.append(f)
print('wing sheet faces removed', len(gone))
bmesh.ops.delete(bm, geom=gone, context='FACES')
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
loose = []; seen = set()                                          # slivers left by the cut
for f0 in bm.faces:
    if f0 in seen: continue
    st = [f0]; isle = []; seen.add(f0)
    while st:
        f = st.pop(); isle.append(f)
        for e in f.edges:
            for g in e.link_faces:
                if g not in seen: seen.add(g); st.append(g)
    if len(isle) < 1500 and all(abs(f.calc_center_median().x) > .22 for f in isle): loose += isle
bmesh.ops.delete(bm, geom=loose, context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')

# ---- 5. skirt: cut loose, lining, body closed under it -------------------------------------------------------------------------------------
bm.edges.ensure_lookup_table()
cut = [e for e in bm.edges if len(e.link_faces) == 2 and (e.link_faces[0][part] == 1) != (e.link_faces[1][part] == 1) and all(.74 < v.co.z < 1.13 for v in e.verts)]
bmesh.ops.split_edges(bm, edges=cut); bm.normal_update()
skirt = [f for f in bm.faces if f[part] == 1 and f.calc_center_median().z < 1.12]
vn = {v: v.normal.copy() for f in skirt for v in f.verts}
lining = {}
def inner(v):
    if v not in lining:
        edge_ = any(len(e.link_faces) == 1 for e in v.link_edges); lining[v] = v if edge_ else bm.verts.new(v.co - vn[v] * .006)
    return lining[v]
for f in skirt:
    if vn[f.verts[0]].z < -.75 or f.normal.z < -.6: continue
    ls = f.loops[:]; vv = [inner(l.vert) for l in reversed(ls)]
    if len(set(vv)) < 3 or all(a is b.vert for a, b in zip(vv, reversed(ls))): continue
    try: g = bm.faces.new(vv)
    except ValueError: continue
    g[part] = 2; g.smooth = True
    for l, m in zip(g.loops, reversed(ls)): l[uvl].uv = m[uvl].uv
rimb = [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0][part] == 0 and all(.74 < v.co.z < 1.12 and abs(v.co.x) < .3 for v in e.verts)]
upm = {}
def rise(v, k):
    if (v, k) not in upm:
        p = v.co; r_ = math.hypot(p.x / .115, p.y / .080) or 1; t = k / 3; z = p.z + max(0, 1.12 - p.z) * t; s = 1 + (min(1, .97 / r_) - 1) * min(1, t * 1.7)
        upm[(v, k)] = bm.verts.new((p.x * s, p.y * s, z)) if k else v
    return upm[(v, k)]
dark = next(f for f in bm.faces if f[part] == 0 and .66 < f.calc_center_median().z < .72 and f.calc_center_median().y < -.04); spot = dark.loops[0][uvl].uv.copy()
for e in rimb:
    lp = e.link_loops[0]; a, b = lp.vert, lp.link_loop_next.vert; ua, ub = lp[uvl].uv.copy(), lp.link_loop_next[uvl].uv.copy()
    for k in range(3):
        try: g = bm.faces.new((rise(b, k), rise(a, k), rise(a, k + 1), rise(b, k + 1)))
        except ValueError: continue
        g[part] = 3; g.smooth = True
        for l, u in zip(g.loops, (ub, ua, ua, ub)): l[uvl].uv = spot + (u - spot) * .02
print('skirt cut edges', len(cut), 'body rim', len(rimb))

# ---- 6. new pieces: feathers, tags, cords ----------------------------------------------------------------------------------------------------
NEW = []                                                          # weights of every new vertex
nid = bm.verts.layers.int.new('nid')
def vert(p, w):
    v = bm.verts.new(p); NEW.append(w); v[nid] = len(NEW); return v
V0 = .875                                                          # the old maps take v 0..V0, the strip with the new surfaces the rest
def suv(col, s, t): return ((col + .5 + s * .47) / 8, V0 + (1 - V0) * (.015 + .97 * t))
def face(vv, uvs, tag, smooth=True):
    f = bm.faces.new(vv); f[part] = tag; f.smooth = smooth
    for l, u in zip(f.loops, uvs): l[uvl].uv = (u[0], u[1])
    return f
ELBOW = .475
def armw(x, side):
    k = float(ss(-.045, .045, x - ELBOW)); return {'upperArm' + side: 1 - k, 'foreArm' + side: k}
# wing chains: name, root x, tip (x, z), base bone
CH = [('UA', .315, (.320, 1.175), 'upperArm'), ('UB', .420, (.475, 1.075), 'upperArm'), ('FA', .510, (.585, 1.045), 'foreArm'), ('FB', .575, (.700, 1.040), 'foreArm'), ('FC', .665, (.805, 1.215), 'foreArm')]
ZR = 1.478
def chainmix(x):
    xs = [c[1] for c in CH]
    if x <= xs[0]: return {CH[0][0]: 1.}
    if x >= xs[-1]: return {CH[-1][0]: 1.}
    i = int(np.searchsorted(xs, x)) - 1; k = (x - xs[i]) / (xs[i + 1] - xs[i]); return {CH[i][0]: 1 - k, CH[i + 1][0]: k}
T = [0, .09, .2, .34, .5, .65, .78, .88, .95]; HW = [.34, .62, .86, .98, 1., .93, .76, .52, .30]
def feather(side, root, tip, width, y, col, follow, bend=.010):
    """follow(t) -> weights. A thin closed blade with a raised shaft; weights depend only on the place along it, so it never stretches sideways."""
    sg = 1 if side == 'L' else -1
    a = Vector((root[0] * sg, y, root[1])); b = Vector((tip[0] * sg, y + .004, tip[1])); d = b - a; p = Vector((-d.z, 0, d.x)).normalized() * sg
    b = b + p * float(rng.uniform(-.007, .007)) + d * float(rng.uniform(-.035, .02)); d = b - a
    rings = []; uvr = []
    for t, h in zip(T, HW):
        c = a + d * t + p * (math.sin(math.pi * t) * bend * float(rng.uniform(.6, 1.6))); w2 = width * h / 2; th = .0036 * (1 - .65 * t); wt = follow(t)
        ragged = [float(1 - (rng.uniform(.18, .34) if rng.random() < .16 and t > .3 else rng.uniform(-.06, .07))) for _ in range(2)]
        ring = []
        for s, dy in ((-1, 0), (-.5, -th * .8), (0, -th), (.5, -th * .8), (1, 0), (.5, th * .5), (0, th * .6), (-.5, th * .5)):
            ring.append(vert(c + p * (w2 * s * (.86 if s < 0 else 1.14) * (ragged[s > 0] if abs(s) == 1 else 1)) + Vector((0, dy + .0016 * s * s, 0)), wt))
        rings.append(ring); uvr.append([suv(col, s, t) for s in (-1, -.5, 0, .5, 1, .5, 0, -.5)])
    end = vert(b, follow(1.0))
    for i in range(len(rings) - 1):
        for k in range(8):
            q = (k + 1) % 8; vv = (rings[i][k], rings[i + 1][k], rings[i + 1][q], rings[i][q]); uu = (uvr[i][k], uvr[i + 1][k], uvr[i + 1][q], uvr[i][q])
            face(vv if sg > 0 else vv[::-1], uu if sg > 0 else uu[::-1], 10)
    for k in range(8):
        q = (k + 1) % 8; vv = (rings[-1][k], end, rings[-1][q]); uu = (uvr[-1][k], suv(col, 0, 1), uvr[-1][q]); face(vv if sg > 0 else vv[::-1], uu if sg > 0 else uu[::-1], 10)
    face(rings[0] if sg > 0 else rings[0][::-1], uvr[0] if sg > 0 else uvr[0][::-1], 10)
def long_follow(side, x):
    arm, mix = armw(x, side), chainmix(x)
    def f(t):
        k1 = float(ss(.10, .42, t)); k2 = float(ss(.48, .74, t)); w = {b: v * (1 - k1) for b, v in arm.items()}
        for c, v in mix.items(): w['wing' + side + c + '1'] = v * k1 * (1 - k2); w['wing' + side + c + '2'] = v * k1 * k2
        return w
    return f
def short_follow(side, x, amount):
    arm, mix = armw(x, side), chainmix(x)
    def f(t):
        k = float(ss(.45, .95, t)) * amount; w = {b: v * (1 - k) for b, v in arm.items()}
        for c, v in mix.items(): w['wing' + side + c + '1'] = v * k
        return w
    return f
LONG = [((.262, 1.470), (.256, 1.232), .058), ((.292, 1.476), (.292, 1.212), .064), ((.326, 1.480), (.340, 1.172), .072), ((.362, 1.480), (.394, 1.128), .076), ((.398, 1.482), (.445, 1.084), .078),
        ((.448, 1.482), (.518, 1.058), .082), ((.498, 1.486), (.580, 1.043), .082), ((.542, 1.486), (.660, 1.006), .084), ((.588, 1.488), (.716, 1.060), .078), ((.634, 1.490), (.772, 1.147), .070),
        ((.688, 1.492), (.815, 1.262), .056), ((.728, 1.494), (.852, 1.388), .040)]
rng = np.random.default_rng(7)
for side in 'LR':
    for i, (a, b, wd) in enumerate(LONG):
        col_ = (3 + i % 3) if .40 < b[0] < .80 and i % 2 else i % 3
        feather(side, a, b, wd, .005 + (.0045 if i % 2 else -.0035), col_, long_follow(side, a[0]))
        if i < len(LONG) - 1:                                     # a shorter one fills the step to the next
            a2, b2, w2 = LONG[i + 1]; feather(side, ((a[0] + a2[0]) / 2, 1.48), ((b[0] + b2[0]) / 2 - .012, (b[1] + b2[1]) / 2 + .075), (wd + w2) / 2 * .95, .0055, (i + 1) % 3, long_follow(side, (a[0] + a2[0]) / 2))
    for y, col0, shift, lift in ((-.0125, 0, 0, 0), (.0215, 1, .018, .012)):        # two layers of shorter ones over the roots: front and back
        for i, x in enumerate(np.arange(.256, .80, .036)):
            x = float(x) + shift; z = float(np.interp(x, [.25, .40, .55, .70, .80], [1.335, 1.305, 1.285, 1.330, 1.405])) + lift + float(rng.uniform(-.012, .012)); x0 = x - .012 - .07 * float(ss(.38, .80, x))
            feather(side, (x0, 1.488), (x, z), .056, y, (col0 + i) % 3 if rng.random() > .2 else 3 + i % 3, short_follow(side, x0, .55), .006)
        for i, x in enumerate(np.arange(.262, .77, .030)):        # coverts hard against the arm
            x = float(x) + shift * .7; z = 1.412 + float(rng.uniform(-.014, .010)) + .03 * float(ss(.62, .77, x)); x0 = x - .010 - .045 * float(ss(.38, .80, x))
            feather(side, (x0, 1.500), (x, z), .040, y * 1.35, (col0 + i + 1) % 3, short_follow(side, x0, .12), .004)
for s_, (grid, top, bot, T_) in LIDGEO.items():
    sg = 1 if s_ == 'L' else -1; nc, nr = grid.shape[:2]; vv = []
    for i in range(nc):
        col_v = []
        for j in range(nr):
            k = j / (nr - 1) * (top[i] - bot[i]) / T_            # share of the bone's way: all rows lie at the top line when the eye is open
            p_ = Vector(grid[i, j]) + Vector((0, .2 * T_ * k + .0022 * (1 - j / (nr - 1)) + .0012, T_ * k))
            col_v.append(vert(p_, {'head': 1 - float(k), 'face_lid' + s_: float(k)}))
        vv.append(col_v)
    for i in range(nc - 1):
        for j in range(nr - 1):
            quad = (vv[i][j], vv[i + 1][j], vv[i + 1][j + 1], vv[i][j + 1]); uvq = [suv(1, -.6 + 1.2 * a / (nc - 1), .42 + .25 * (1 - b / (nr - 1))) for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))]
            face(quad[::-1] if sg > 0 else quad, uvq[::-1] if sg > 0 else uvq, 11)
# the inside of the beak: a palate, a floor with a low tongue, a throat wall behind them
def beak_sheet(pts, dip, lift, wt):
    pts = sorted(pts, key=lambda v: v.y); ys = np.linspace(pts[0].y + .012, pts[-1].y, 11); rows = []
    for yy in ys:
        side_pts = []
        for sg_ in (1, -1):
            c_ = [v for v in pts if v.x * sg_ >= -1e-4]; c_.sort(key=lambda v: v.y); a_ = np.array([(v.y, v.x, v.z) for v in c_])
            side_pts.append(Vector((float(np.interp(yy, a_[:, 0], a_[:, 1])) * .93, float(yy), float(np.interp(yy, a_[:, 0], a_[:, 2])) + lift)))
        L_, R_ = side_pts; rows.append([vert(L_, wt), vert(L_.lerp(R_, .3) + Vector((0, 0, dip * .7)), wt), vert(L_.lerp(R_, .5) + Vector((0, 0, dip * .45)), wt), vert(L_.lerp(R_, .7) + Vector((0, 0, dip * .7)), wt), vert(R_, wt)])
    return rows
def facing(vv, tag, want):
    f = face(vv, [(0, 0)] * len(vv), tag); f.normal_update()
    if f.normal.dot(want) < 0: f.normal_flip()
palate = beak_sheet(RIM[0], .004, -.0006, {'head': 1.}); floor = beak_sheet(RIM[1], -.008, .0004, {'face_jaw': 1.})
for rows, tag, want in ((palate, 5, Vector((0, 0, -1))), (floor, 6, Vector((0, 0, 1)))):
    for i in range(len(rows) - 1):
        for j in range(4): facing((rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]), tag, want)
for j in range(4): facing((palate[-1][j], palate[-1][j + 1], floor[-1][j + 1], floor[-1][j]), 5, Vector((0, -1, 0)))
# tags and their cords
TAG = [('TA', -.0815, 1.133, 1.026, -6), ('TB', .000, 1.092, .986, 0), ('TC', .083, 1.133, 1.026, 6)]
TAGPTS = {}
def tube(pts, rad, wts, col, tag):
    n = 7; rings = []
    for i, (p, w) in enumerate(zip(pts, wts)):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized(); u = d.cross(Vector((0, 1, 0))).normalized(); q = d.cross(u)
        rings.append([vert(p + (u * math.cos(a) + q * math.sin(a)) * rad, w) for a in [2 * math.pi * k / n for k in range(n)]])
    for i in range(len(rings) - 1):
        for k in range(n):
            j = (k + 1) % n; a, b = i / (len(rings) - 1), (i + 1) / (len(rings) - 1)
            face((rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]), (suv(col, k / n * 2 - 1, .1 + .9 * a), suv(col, (k + 1) / n * 2 - 1, .1 + .9 * a), suv(col, (k + 1) / n * 2 - 1, .1 + .9 * b), suv(col, k / n * 2 - 1, .1 + .9 * b)), tag)
for nm, x, z1, z0, tilt in TAG:
    y1 = float(surf(x, z1)[0]) - .016; y0 = float(surf(x, z0)[0]) - .020
    ktop = Vector((x * .35, float(surf(x * .3, 1.172)[0]) - .022, 1.192)); ttop = Vector((x, y1, z1 - .012)); tbot = Vector((x + math.sin(math.radians(tilt)) * (z1 - z0), y0, z0))
    TAGPTS[nm] = (ktop, ttop, tbot)
    ts = (0, .2, .4, .6, .8, 1)
    tube([ktop.lerp(ttop, t) + Vector((0, -.006 * math.sin(math.pi * t), 0)) for t in ts], .0075, [{'hips': 1 - float(ss(0, .5, t)), 'cloth' + nm + '1': float(ss(0, .5, t))} for t in ts], 7, 12)
    top = Vector((x, y1, z1)); d = (tbot - top).normalized(); side_ = d.cross(Vector((0, -1, 0))).normalized(); nb = Vector((0, -1, 0)); L = z1 - z0
    ring = lambda t, inset, dy: [vert(top + d * (L * t) + side_ * (sx * (.0285 - inset)) + nb * dy, {'cloth' + nm + '2': 1.}) for sx in (-1, 1)]
    r = [ring(0, .003, .004), ring(.04, 0, .0055), ring(.96, 0, .0055), ring(1, .003, .004), ring(1, .003, -.004), ring(.96, 0, -.0055), ring(.04, 0, -.0055), ring(0, .003, -.004)]
    tz = (0, .04, .96, 1, 1, .96, .04, 0)
    for i in range(8):
        a, b = r[i], r[(i + 1) % 8]; ta, tb = tz[i], tz[(i + 1) % 8]
        face((a[0], a[1], b[1], b[0]), (suv(6, -1, 1 - ta), suv(6, 1, 1 - ta), suv(6, 1, 1 - tb), suv(6, -1, 1 - tb)), 11, False)
    for k, order_ in ((0, range(8)), (1, range(7, -1, -1))):
        face([r[i][k] for i in order_], [suv(6, k * 2 - 1, .5)] * 8, 11, False)
dk = suv(7, 0, .02)
for f in bm.faces:
    if f[part] in (5, 6):
        for l in f.loops: l[uvl].uv = dk
    elif f[part] < 10:
        for l in f.loops: l[uvl].uv.y *= V0
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()
for e in me.edges: e.use_edge_sharp = False
n = len(me.vertices); co = get(me.vertices, 'co', 3); nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3)
prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt); newid = np.empty(n, np.int32); me.attributes['nid'].data.foreach_get('value', newid); me.attributes.remove(me.attributes['nid'])
vp = np.zeros(n, np.int32)
for k in (3, 1, 2, 4, 5, 6): vp[tri[prt == k].ravel()] = k
x, y, z = co.T; ax = np.abs(x); old = newid == 0; print('vertices', n, 'triangles', nf, 'new vertices', int((~old).sum()))

# ---- 7. joints (Blender axes, metres, ankles and hips over the origin) -----------------------------------------------------------------------
sk = Skel(BONES); P0 = lambda X_, Y_, Z_: (X_, Y_ + SHIFT, Z_)       # hand and finger points were measured before the shift
for q in (('hips', 0, .004, .985), ('spine', 0, .000, 1.12), ('chest', 0, .012, 1.29), ('neck', 0, .020, 1.545), ('head', 0, .000, 1.655),
          ('clavicle', .045, .012, 1.485), ('upperArm', .215, .006, 1.505), ('foreArm', ELBOW, .006, 1.508), ('hand', .740, .006, 1.502),
          ('thigh', .100, .004, .945), ('shin', .150, -.004, .555), ('foot', .186, .008, .125), ('toe', .192, -.085, .040)): sk.put(*q)
FG = {'index': [(.834, .146, 1.490), (.880, .139, 1.484), (.917, .135, 1.473), (.952, .133, 1.447)], 'middle': [(.838, .180, 1.505), (.884, .181, 1.503), (.925, .181, 1.497), (.978, .181, 1.482)],
      'ring': [(.834, .214, 1.490), (.880, .224, 1.484), (.917, .230, 1.473), (.952, .233, 1.447)], 'pinky': [(.792, .208, 1.468), (.820, .224, 1.446), (.843, .235, 1.431), (.868, .240, 1.405)],
      'thumb': [(.782, .160, 1.466), (.810, .140, 1.446), (.838, .127, 1.428), (.864, .122, 1.398)]}
for f, p in FG.items():
    for i in range(3): sk.put(f + str(i + 1), *P0(*p[i]))
sk.put('fingersA', *P0(.838, .180, 1.505)); sk.put('fingersB', *P0(.884, .181, 1.503)); sk.put('thumb', *P0(.800, .148, 1.455)); sk.put('weapon', *P0(.825, .175, 1.470))

# ---- 8. body weights -------------------------------------------------------------------------------------------------------------------------
w = {}
def add(b, v): w[b] = w.get(b, 0) + v
limb = ss(-.035, .035, ax - (.212 + .35 * np.maximum(0, 1.465 - z))) * (z > 1.30)
low = 1 - ss(.90, 1.04, z - .10 * np.clip(ax - .08, 0, .1)); low = np.where(vp == 3, low * .5, low); low[(vp == 1) | (vp == 2)] = 0
trunk = (1 - limb) * (1 - low)
hs, sc = ss(1.07, 1.19, z), ss(1.20, 1.36, z)
collar = (z > 1.50) & (z < 1.668) & (np.hypot(x, y - .01) > .088) & ((y > -.075) | (z < 1.59))
up = ss(1.53, 1.60, z) * (ax < .14) * ~collar; hd = ss(1.615, 1.69, z) * ~collar
clav = .6 * ss(.07, .19, ax) * ss(1.36, 1.47, z) * (1 - up)
add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - np.maximum(up, hd)) * (1 - clav))
add('neck', trunk * np.maximum(up, hd) * (1 - hd)); add('head', trunk * hd)
for s, sg in (('L', 1), ('R', -1)):
    side = ss(-.012, .012, x * sg); on = (x * sg > 0).astype(np.float32)
    add('clavicle' + s, trunk * hs * sc * clav * on)
    el, wr = ss(-.05, .05, ax - ELBOW), ss(-.022, .022, ax - .742); arm = limb * on
    add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
    q = np.stack([x * sg, y, z], 1).astype(np.float32); dist = []; shares = []
    for f, p in FG.items():
        pts = [tuple(sk.J['handL'])] + [P0(*a) for a in p]
        d = np.full(n, 9.)
        for i in range(1, 4):
            a, b = np.array(pts[i]), np.array(pts[i + 1]); t = np.clip(((q - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1); d = np.minimum(d, np.linalg.norm(q - a - t[:, None] * (b - a), axis=1))
        dist.append(d); shares.append(chain_weights(q, pts, .22)[0])
    near_ = np.argmin(dist, 0); used = np.zeros(n)
    for i, f in enumerate(FG):
        m = (near_ == i) * ss(.775, .805, ax) * (dist[i] < .05)
        for k in (1, 2, 3): add(f + str(k) + s, hand * m * shares[i][k]); used = used + m * shares[i][k]
    add('hand' + s, hand * (1 - used))
    leg = low * side; knee = 1 - ss(.50, .63, z - .15 * y); ank = 1 - ss(.105, .165, z); toe = ss(.070, .115, -y) * (z < .12)
    add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)
def take(free, parts):
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)

# ---- 9. skirt, tail, crest -------------------------------------------------------------------------------------------------------------------
ANG = np.radians([-155, -112, -72, -34, 34, 72, 112, 155]); phi = np.arctan2(x, -y); skm = ((vp == 1) | (vp == 2)) & old
names = ['cloth' + q for q in 'ABCDEFGH']; HS = [1.115, .995, .865]
for i, (a, nm) in enumerate(zip(ANG, names)):
    da = np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi); pts = []
    for h in HS:
        q = skm & (vp == 1) & (da < .25) & (np.abs(z - max(h, .90)) < .025)
        if not q.any(): q = skm & (vp == 1) & (da < .5) & (np.abs(z - max(h, .93)) < .06)
        pts.append((float(np.median(x[q])), float(np.median(y[q])), h))
    sk.chain(nm, 'hips', pts, stiff=.34, tie=(names[i + 1] if i not in (3, 7) else None))
idx = np.searchsorted(ANG, phi); a0, a1 = ANG[(idx - 1) % 8], ANG[idx % 8]; gap = (a1 - a0) % (2 * np.pi); f_ = ((phi - a0) % (2 * np.pi)) / gap
f_ = np.where((idx == 0) | (idx == 8), (f_ > .5) * 1., f_)           # the notch at the back stays open
l2 = 1 - ss(-.035, .035, z - HS[1]); parts = {}
for i, nm in enumerate(names):
    g = np.where((idx - 1) % 8 == i, 1 - f_, 0) + np.where(idx % 8 == i, f_, 0); parts[nm + '1'] = g * (1 - l2); parts[nm + '2'] = g * l2
take(skm * (1 - ss(1.055, 1.115, z)), parts)
for nm, (ktop, ttop, tbot) in TAGPTS.items(): sk.chain('cloth' + nm, 'hips', [tuple(ktop), tuple(ttop), tuple(tbot)], stiff=.25)
tn = [('tailA', .065), ('tailB', 0), ('tailC', -.065)]
for i, (nm, tx) in enumerate(tn): sk.chain(nm, 'hips', [(tx * .7, .055, .985), (tx, .125, .80), (tx * 1.4, .235, .57)], stiff=.5, tie=tn[i + 1][0] if i < 2 else None)
tail = old & ~skm & (ax < .15) & (z < 1.01) & (z > .45)
amt = ss(.068 + .03 * np.clip(.8 - z, 0, .2), .14, y) * tail; l2 = 1 - ss(.76, .85, z); gA = ss(.015, .065, x); gC = ss(.015, .065, -x); gB = 1 - gA - gC
parts = {}
for nm, g in (('tailA', gA), ('tailB', gB), ('tailC', gC)): parts[nm + '1'] = g * (1 - l2); parts[nm + '2'] = g * l2
take(amt, parts)
hm = old & (z > 1.74) & (z < 1.82) & (ax < .08); CY = float(np.median(y[hm])); C = np.array([0, CY, 1.765]); d = co - C; r = np.linalg.norm(d, axis=1); du = d / np.maximum(r, 1e-4)[:, None]
K = {'hairA': (.0, -.45, .89), 'hairB': (.0, .35, .94), 'hairC': (.75, .45, .48), 'hairD': (-.75, .45, .48), 'hairE': (0, .97, .10), 'hairF': (0, .75, -.66)}
g = {k: np.exp(7 * (du @ (np.array(v) / np.linalg.norm(v)))) for k, v in K.items()}; tot = sum(g.values()); far = ss(.135, .175, r); parts = {}
for k, v in K.items():
    u = np.array(v) / np.linalg.norm(v); sk.chain(k, 'head', [tuple(C + u * q) for q in (.095, .150, .215)], stiff=.85); parts[k + '1'] = g[k] / tot * (1 - far); parts[k + '2'] = g[k] / tot * far
crest = old & (z > 1.66) & ((y > CY - .03) | (z > 1.855))
take(crest * .9 * ss(.100, .165, r), parts)
print('head centre y', round(CY, 3), 'crest reach', round(float(r[crest].max()), 3))

# ---- 10. face bones ---------------------------------------------------------------------------------------------------------------------------
ps = np.clip(base0, 0, 1) ** (1 / 2.2)
vio = (np.abs(pos).sum(2) > 1e-6) & (pos[..., 2] > 1.70) & (np.abs(pos[..., 0]) < .09) & (pos[..., 1] + SHIFT < -.045) & (ps[..., 2] > ps[..., 1] * 1.35) & (ps[..., 2] > .5)
eyes = pos[vio]; el_ = eyes[eyes[:, 0] > .012]; er_ = eyes[eyes[:, 0] < -.012]
ex = float((np.median(el_[:, 0]) - np.median(er_[:, 0])) / 2); ey = float(np.median(eyes[:, 1])) + SHIFT; ez = float(np.median(eyes[:, 2])); print('eyes at', round(ex, 3), round(ey, 3), round(ez, 3))
sk.bone('face_jaw', 'head', (0, -.095, 1.722))
for s, sg in (('L', 1), ('R', -1)):
    sk.bone('face_lid' + s, 'head', (ex * sg, ey + .004, ez + .008)); sk.bone('face_brow' + s, 'head', (ex * sg, ey - .004, ez + .028))
    bw = .8 * np.exp(-((x - ex * sg) / .028) ** 2 - ((z - ez - .030) / .016) ** 2 - ((y - ey) / .035) ** 2) * old * (z > ez + .008)
    sk.extra.setdefault('face_lid' + s, {})['travel'] = LIDS[s][4]; take(np.clip(bw, 0, .8), {'face_brow' + s: 1.})
jaw = ((vp == 4) | (vp == 6)).astype(np.float32)
throat = old * (ax < .05) * ss(-.135, -.11, y) * (1 - ss(-.11, -.08, y)) * ss(1.655, 1.675, z) * (1 - ss(1.69, 1.715, z)) * .35
take(np.maximum(jaw, throat), {'face_jaw': 1.})

# ---- 11. wing chains and the new pieces -----------------------------------------------------------------------------------------------------
for s, sg in (('L', 1), ('R', -1)):
    nmz = ['wing' + s + c_[0] for c_ in CH]
    for i, (cn, rx, tip, bone) in enumerate(CH):
        a = Vector((rx * sg, .006, ZR)); b = Vector((tip[0] * sg, .007, tip[1]))
        tie = nmz[i + 1] if i + 1 < len(CH) and CH[i + 1][3] == bone else None       # never across the elbow: the two halves pass over each other
        sk.chain(nmz[i], bone + s, [tuple(a.lerp(b, .16)), tuple(a.lerp(b, .58)), tuple(b)], stiff=.5, tie=tie)
for b in sk.order:
    w[b] = np.where(old, w.get(b, 0), 0).astype(np.float32)
for i in np.nonzero(~old)[0]:
    for b, v in NEW[newid[i] - 1].items(): w[b][i] = v
free = np.ones(n); free[(z > 1.3) & (ax > .80)] = .12; free[~old] = 0; free[vp >= 4] = 0; free[np.hypot(ax - ex, z - ez) < .03] *= .25
o4, v4 = finalize(sk.order, w, n, co, tri, free, rounds=6)
ar = armature(S, ob, sk, o4, v4, 'Kuroha')

# ---- 12. textures: the old maps in the lower 7/8, the new surfaces in the strip above ------------------------------------------------------
H0 = int(R * V0); HT = R - H0; CW = R // 8
def squeeze(a):
    f = (np.arange(H0) + .5) / H0 * R - .5; i = np.clip(np.floor(f).astype(int), 0, R - 2); t = np.clip(f - i, 0, 1)[:, None, None].astype(np.float32); return a[i] * (1 - t) + a[i + 1] * t
feat = base[(np.abs(pos[..., 0]) > .3) & (np.abs(pos[..., 0]) < .7) & (pos[..., 2] > 1.1) & (pos[..., 2] < 1.35)]
med = np.median(feat, 0); tagc = np.median(base0[(np.abs(pos[..., 0]) < .12) & (pos[..., 2] > 1.0) & (pos[..., 2] < 1.12) & (pos[..., 1] < .10) & (s0.max(2) > .6)], 0)
ropec = np.median(base[(np.abs(pos[..., 0]) < .12) & (pos[..., 2] > 1.185) & (pos[..., 2] < 1.23) & (pos[..., 1] < .10) & (s0[..., 2] > s0[..., 1] * 1.3)], 0)
print('feather colour', srgb(med).round(3), 'tag', srgb(tagc).round(3), 'rope', srgb(ropec).round(3))
sb = np.zeros((HT, R, 3), np.float32); sn = np.zeros((HT, R, 3), np.float32) + (.5, .5, 1); sn = sn.astype(np.float32); sr = np.zeros((HT, R, 3), np.float32); sa = np.ones((HT, R, 3), np.float32); sm = np.zeros((HT, R, 3), np.float32)
tt = (np.clip(((np.arange(HT) + .5) / HT - .015) / .97, 0, 1)[:, None] * np.ones((1, CW))).astype(np.float32); uu = (np.clip(((np.arange(CW) + .5) / CW - .5) / .47, -1, 1)[None] * np.ones((HT, 1))).astype(np.float32)
P2 = np.stack([uu, tt, 0 * tt], -1)
for k in range(8):
    g1 = noise(P2 * np.float32((9, 3, 1)) + k * 17); g2 = noise(P2 * np.float32((40, 60, 1)) + k * 31)
    sl = slice(k * CW, (k + 1) * CW)
    if k < 6:
        tone = (.78, 1.0, 1.28, .88, 1.12, .70)[k]; dark = med * np.float32((.60, .60, .80)) * tone
        purple = np.array([dark[0] * 1.5, dark[1] * .95, dark[2] * 2.0]); blue = np.array([dark[0] * .8, dark[1] * 1.2, dark[2] * 1.9])
        mixp = (ss(.3, .9, tt) * ss(.35, .75, g1) * (1. if k >= 3 else .25))[..., None]; mixb = (ss(.4, .8, noise(P2 * np.float32((3, 5, 1)) + k * 7)) * .5)[..., None]
        col_ = (dark * (1 - mixp) + purple * mixp) * (1 - mixb) + blue * mixb
        au = np.abs(uu); shaft = np.exp(-(uu / (.075 * (1 - .75 * tt) + .012)) ** 2)
        barb = np.sin(2 * np.pi * (tt * 58 - au * 13 + g1 * .9 + noise(P2 * np.float32((25, 30, 1)) + k) * .5)); split = ss(.93, 1., np.sin(2 * np.pi * (tt * 7.3 - au * 1.7 + k * .37))) * ss(.45, .9, au)
        shade = (1 + .24 * barb + .22 * (g2 - .5) + .30 * (g1 - .5)) * (1 - .28 * ss(.72, 1., au)) * (1 + .12 * ss(.90, .99, au)) * (1 - .35 * split) * (.62 + .38 * ss(0, .45, tt)) * (1 + .10 * (uu > 0))
        col_ = col_ * shade[..., None] * (1 + 1.3 * shaft * (1 - .6 * tt))[..., None]
        height = .35 * barb * (1 - shaft) + 2.2 * shaft - 1.5 * split
        gx = np.gradient(height, axis=1) * CW / 190; gy = np.gradient(height, axis=0) * HT / 260
        nv = np.stack([-gx * .22, -gy * .22, np.ones_like(gx)], -1); nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
        sb[:, sl] = col_; sn[:, sl] = nv * .5 + .5; sr[:, sl, 0] = .70 + .16 * g2; sa[:, sl] = (.60 + .40 * ss(0, .5, tt))[..., None]; sm[:, sl, 1] = 1
    elif k == 6:
        col_ = tagc * (.90 + .16 * g2 + .10 * noise(P2 * np.float32((7, 9, 1))))[..., None] * (1 - .18 * ss(.86, 1., np.abs(uu)))[..., None]
        hole = np.hypot(uu * .30, (tt - .90) * .55) < .035; col_ = np.where(hole[..., None], col_ * .12, col_)
        sb[:, sl] = col_; sr[:, sl, 0] = .8
    else:
        twist = np.sin(2 * np.pi * (tt * 16 + uu * 1.5)); col_ = ropec * (.82 + .30 * np.abs(twist) + .12 * (g2 - .5))[..., None]
        col_ = np.where((tt < .06)[..., None], np.array([.095, .020, .018]), col_)
        sb[:, sl] = col_; sr[:, sl, 0] = .75
fm = blur(load(W, 'mask_orig')[..., 1:2].repeat(3, 2), np.ones(pos.shape[:2], bool), 2)[..., :1]
base = base * (1 - fm) + base * np.float32((.56, .55, .74)) * fm
B = np.concatenate([squeeze(base), sb]); N_ = np.concatenate([squeeze(load(W, 'normal_fixed')), sn]); RM = np.concatenate([squeeze(load(W, 'rm_fixed')), sr]); AO = np.concatenate([squeeze(load(W, 'ao_fixed')), sa])
M = np.concatenate([squeeze(load(W, 'mask_orig')), sm]); M[..., 1] *= .3
write_mask(os.path.join(OUT, 'kuroha_mask.png'), M[..., 0], M[..., 1], M[..., 2])
export(S, ob, ar, 'kuroha', W, OUT, B, RM, AO, N_)
