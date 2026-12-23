# blender -b -P rig_jackpot.py   low.blend + repaired textures -> work/jackpot/rigged.blend and ../jackpot/jackpot.glb
# Splits the grin along the bite, builds the shared skeleton with the gremlin's own short body, face bones and chains, weights and exports.
# Gold chain, hoodie cords and trouser cords already stand free in the model (attached only at the top), so they are only weighted.
import bpy, bmesh, sys, os, math, heapq, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import barycentric_transform
from mathutils.kdtree import KDTree
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'jackpot', ''); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
import facelib
from riglib import ss, srgb as to_srgb, load, Skel, chain_weights, finalize, armature, export, noise, fixed_pieces, write_png
from rig import BONES
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['jackpot']; me = ob.data
SHIFT = -.068                                                    # ankles and hips over the origin like the shared skeleton
get = lambda col, attr, k, t=np.float32: (lambda a: (col.foreach_get(attr, a), a.reshape(-1, k) if k > 1 else a)[1])(np.empty(len(col) * k, t))
base, rm, nrm, ao, pos = [load(W, q) for q in ('base_fixed', 'rm_fixed', 'normal_fixed', 'ao_fixed', 'pos')]
uvp = facelib.patches(base, rm, nrm, pos); srgb = to_srgb(np.clip(base, 0, 1)); H, WD = srgb.shape[:2]
def sample(uv): return srgb[np.clip((uv[:, 1] * H).astype(int), 0, H - 1), np.clip((uv[:, 0] * WD).astype(int), 0, WD - 1)]

# ---- 1. the grin: split upper and lower teeth along the bite, a dark mouth behind them -------------------------------------------------------
HW = .064; lipline = lambda q: 1.0793 + .0212 * (np.abs(q) / .072) ** 2.6
bm = bmesh.new(); bm.from_mesh(me)
nose = [v for v in bm.verts if abs(v.co.x) < .027 and v.co.y < -.108 and 1.055 < v.co.z < 1.17]      # the nose hangs over the bite: out of the way while cutting
for v in nose: v.co.z += 1
facelib.cut_mouth(bm, lipline, HW, -.02, uvp, teeth=False, depth=.03)
for v in bm.verts:
    if v.co.z > 1.9: v.co.z -= 1
# finer skin around the eyes so a lid has an edge to close with, and the bulging eyeballs a little deeper so the lid passes in front
eyes = lambda v, k: ((abs(v.co.x) - .061) / (.026 * k)) ** 2 + ((v.co.z - 1.160) / (.020 * k)) ** 2
bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if all(eyes(v, 1.3) < 1 and v.co.y < -.045 for v in e.verts)], cuts=1, use_grid_fill=True)
for v in bm.verts:
    q = ((abs(v.co.x) - .061) / .022) ** 2 + ((v.co.z - 1.1575) / .0105) ** 2
    if q < 1 and v.co.y < -.045: v.co.y += .004 * min(1, (1 - q) * 2)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])

# ---- 1b. the hoodie hem comes loose from the trousers: cut where the two cloths meet, line the hem, run the trousers up under it -------------
uvl = bm.loops.layers.uv.active; part = bm.faces.layers.int.new('part'); bm.normal_update(); bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table(); nfb = len(bm.faces)
fc = np.array([f.calc_center_median() for f in bm.faces], np.float32); fn = np.array([f.normal for f in bm.faces], np.float32)
col = sample(np.array([sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / 3 for f in bm.faces], np.float32))
red = (col[:, 0] > col[:, 1] * 1.17) & (col[:, 2] > col[:, 1] * .95) & (col.max(1) < .66)
zone = (fc[:, 2] > .500) & (fc[:, 2] < .625) & (np.abs(fc[:, 0]) < .27)
seed = np.zeros(nfb, np.int8); seed[zone & red & (fc[:, 2] > .568)] = 1; seed[zone & (fc[:, 2] > .610)] = 1; seed[zone & ~red & (fc[:, 2] < .535)] = 2; seed[zone & (fc[:, 2] < .512)] = 2
near = {i: [] for i in np.nonzero(zone)[0].tolist()}
for e in bm.edges:
    if len(e.link_faces) != 2: continue
    a, b = e.link_faces[0].index, e.link_faces[1].index
    if a not in near or b not in near: continue
    d = fc[b] - fc[a]; ang = math.acos(max(-1, min(1, float(fn[a] @ fn[b])))); concave = float(d @ fn[a]) > 0
    c_ = float(np.linalg.norm(d)) * (1 + (25 * max(0, ang - .25) if concave else .3 * ang) + (6 if red[a] != red[b] else 0)); near[a].append((b, c_)); near[b].append((a, c_))
lab = np.zeros(nfb, np.int8); heap = [(0., int(i), int(seed[i])) for i in np.nonzero(seed)[0]]; heapq.heapify(heap)
while heap:
    d, i, l = heapq.heappop(heap)
    if lab[i]: continue
    lab[i] = l
    for j, c_ in near[i]:
        if not lab[j]: heapq.heappush(heap, (d + c_, j, l))
for _ in range(3):                                               # a smooth edge: a face goes with most of its neighbours
    new = lab.copy()
    for i, nb in near.items():
        q = [lab[j] for j, _c in nb if lab[j]]
        if len(q) == 3 and q.count(3 - lab[i]) >= 2: new[i] = 3 - lab[i]
    lab = new
for i in np.nonzero(lab == 1)[0].tolist(): bm.faces[i][part] = 1
cut = [e for e in bm.edges if len(e.link_faces) == 2 and {int(lab[f.index]) for f in e.link_faces} == {1, 2}]
bmesh.ops.split_edges(bm, edges=cut); bm.normal_update()
skirt = [f for f in bm.faces if (f[part] == 1 or (f.index < nfb and lab[f.index] == 0 and red[f.index] and f.calc_center_median().z > .61 and abs(f.calc_center_median().x) < .23)) and .50 < f.calc_center_median().z < .685]
for f in skirt: f[part] = 1
vn = {v: v.normal.copy() for f in skirt for v in f.verts}; lining = {}
def inner(v):
    if v not in lining:
        edge = any(len(e.link_faces) == 1 for e in v.link_edges); lining[v] = v if edge else bm.verts.new(v.co - vn[v] * .006)
    return lining[v]
for f in skirt:
    loops = list(f.loops)[::-1]; vs = [inner(l.vert) for l in loops]
    if len(set(vs)) < 3 or all(a is l.vert for a, l in zip(vs, loops)): continue
    try: g = bm.faces.new(vs)
    except ValueError: continue
    g[part] = 2; g.smooth = True
    for l, m in zip(g.loops, loops): l[uvl].uv = m[uvl].uv
rim = [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0][part] == 0 and all(.49 < v.co.z < .63 and abs(v.co.x) < .26 for v in e.verts)]
plain = min((f for f in bm.faces if f[part] == 0 and f.is_valid and .34 < f.calc_center_median().z < .46 and .05 < abs(f.calc_center_median().x) < .12 and f.normal.y < -.8 and sample(np.array([f.loops[0][uvl].uv]))[0].min() > .42), key=lambda f: abs(f.calc_center_median().z - .42)); spot = plain.loops[0][uvl].uv.copy()
print('hem: cut', len(cut), 'edges, trouser rim', len(rim), 'lining faces', sum(1 for f in bm.faces if f[part] == 2)); up = {}
def rise(v, k):
    if (v, k) not in up:
        p = v.co; t = k / 3; r = math.hypot(p.x / .100, (p.y - .060) / .078) or 1; q = 1 + (min(1, .95 / r) - 1) * min(1, t * 1.7)
        up[(v, k)] = bm.verts.new((p.x * q, .060 + (p.y - .060) * q, p.z + max(0, .640 - p.z) * t)) if k else v
    return up[(v, k)]
for e in rim:
    lp = e.link_loops[0]; a, b = lp.vert, lp.link_loop_next.vert; ua, ub = lp[uvl].uv.copy(), lp.link_loop_next[uvl].uv.copy()
    for k in range(3):
        g = bm.faces.new((rise(b, k), rise(a, k), rise(a, k + 1), rise(b, k + 1))); g[part] = 3; g.smooth = True
        for l, u in zip(g.loops, (ub, ua, ua, ub)): l[uvl].uv = spot + (u - spot) * .02
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.normal_update()
# ---- 1c. loose crumbs left by the reduction ------------------------------------------------------------------------------------------------
seen, crumbs = set(), []
for v in bm.verts:
    if v in seen: continue
    st, comp = [v], [v]; seen.add(v)
    while st:
        for e in st.pop().link_edges:
            for o in e.verts:
                if o not in seen: seen.add(o); st.append(o); comp.append(o)
    if len(comp) < 60: crumbs += comp
print('loose crumb vertices removed', len(crumbs)); bmesh.ops.delete(bm, geom=crumbs, context='VERTS')

# ---- 1d. upper lids that can close: a thin shell that waits behind the lid fold and slides down over the eye ---------------------------------
bm.faces.ensure_lookup_table(); tree = BVHTree.FromBMesh(bm)
def ray(x, z):                                                   # first thing that is not hair, from just in front of the eye
    o = Vector((x, -.097, z))
    for _ in range(8):
        hit, nm, i, d = tree.ray_cast(o, Vector((0, 1, 0)), .08)
        if hit is None: return .0, None, None
        f = bm.faces[i]; p = [v.co for v in f.verts]; uv_ = [l[uvl].uv for l in f.loops]
        t = barycentric_transform(hit, p[0], p[1], p[2], uv_[0].to_3d(), uv_[1].to_3d(), uv_[2].to_3d())
        c_ = sample(np.array([(t.x, t.y)]))[0]
        if not (c_[1] > c_[0] * 1.03): return hit.y, c_, (t.x, t.y)
        o = hit + Vector((0, .0006, 0))
    return .0, None, None
def isball(c_): return c_ is not None and ((c_[0] > .70 and c_[1] > c_[0] * .74 and c_[2] < c_[1] * .87) or c_.max() < .22)
eyes_, T = {}, 0.
for s_, sg in (('L', 1), ('R', -1)):
    xs, zt, zb = [], [], []
    for a in np.arange(.030, .095, .0015):
        zz = [z for z in np.arange(1.135, 1.186, .0006) if ((a - .061) / .030) ** 2 + ((z - 1.158) / .017) ** 2 < 1 and isball(ray(sg * a, z)[1])]
        if len(zz) > 6: xs.append(a); zt.append(np.percentile(zz, 97)); zb.append(np.percentile(zz, 3))
    xs = np.array(xs); x0, x1 = xs.min(), xs.max(); X_, rx = (x0 + x1) / 2, (x1 - x0) / 2 + .0015
    pt = np.polyfit(xs, zt, 2); pb = np.polyfit(xs, zb, 2); hmax = max(np.polyval(pt, a) - np.polyval(pb, a) for a in xs)
    eyes_[s_] = (sg, X_, rx, pt, pb); T = max(T, float(hmax) + .0062); print('eye', s_, 'centre', round(float(X_), 4), 'half width', round(float(rx), 4), 'opening', round(float(hmax), 4))
T = round(T, 4); NX, NZ = 21, 14; lidc = []; lw = bm.verts.layers.float.new('lw'); bm.faces.ensure_lookup_table(); tree = BVHTree.FromBMesh(bm)
free_ = np.abs(pos).sum(2) <= 1e-6; k_ = 64; used = [(int(v0 * H) // k_, int(u0 * WD) // k_) for u0, v0, u1, v1 in uvp.values()]
blocks = free_[:H // k_ * k_, :WD // k_ * k_].reshape(H // k_, k_, WD // k_, k_).all((1, 3))
for r_, c_ in used: blocks[max(0, r_ - 1):r_ + 2, max(0, c_ - 2):c_ + 3] = False
br, bc = np.argwhere(blocks)[len(np.argwhere(blocks)) // 3] * k_
shells = {}; recess = 0.
for s_, (sg, X_, rx, pt, pb) in eyes_.items():
    grid = np.zeros((NZ, NX, 3)); wl = 1 - np.linspace(0, 1, NZ)
    for i, t in enumerate(np.linspace(-1.06, 1.06, NX)):
        a = X_ + t * rx; ac = min(max(a, X_ - rx * .93), X_ + rx * .93); top = np.polyval(pt, ac); bot = np.polyval(pb, ac)
        if abs(t) > .93: m_ = (top + bot) / 2; h_ = (top - bot) * max(.25, 1 - (abs(t) - .93) * 5); top, bot = m_ + h_ / 2, m_ - h_ / 2
        for j, v_ in enumerate(np.linspace(0, 1, NZ)):
            z = bot - .0032 + (top + .0036 - bot + .0032) * v_; w_ = wl[j]; rz = z + w_ * T
            ball = []
            for q in np.linspace(0, 1, 9):
                zz = z + q * w_ * T
                if zz <= top + .0004:
                    y_, c__, _ = ray(sg * a, max(zz, bot))
                    if c__ is not None: ball.append(y_ - .2 * T * w_ * q - .0012)
            y0, c0, _ = ray(sg * a, z)
            if not ball: ball = [y0 - .0008 if c0 is not None else -.070]
            sky = ray(sg * a, rz)
            need = sky[0] + .0010 - .2 * T * w_ if (sky[1] is not None and rz > top + .0004) else -.2
            grid[j, i] = (sg * a, max(min(ball), need, -.092), z)
    for _ in range(3):                                           # an even surface
        g = grid[:, :, 1]; g[1:-1] = (g[:-2] + 2 * g[1:-1] + g[2:]) / 4; g[:, 1:-1] = (g[:, :-2] + 2 * g[:, 1:-1] + g[:, 2:]) / 4
    shells[s_] = grid
    # the bulging eyeball steps back where the closing lid would cut into it
    gx = np.abs(grid[0, :, 0]); order_ = np.argsort(gx); move = {}
    for v in bm.verts:
        a = v.co.x * sg
        if not (X_ - rx < a < X_ + rx and v.co.y < -.045): continue
        top = np.polyval(pt, a); bot = np.polyval(pb, a)
        if not (bot - .001 < v.co.z < top + .001): continue
        need = -9.
        cz = np.array([[np.interp(a, gx[order_], grid[j, order_, k]) for k in (1, 2)] for j in range(NZ)])
        for l_ in np.linspace(.1, 1, 10):                        # every stage of a blink
            zz = cz[:, 1] + (1 - l_) * wl * T; yy = cz[:, 0] + (1 - l_) * .2 * T * wl; o_ = np.argsort(zz)
            if zz[o_][0] <= v.co.z <= zz[o_][-1]: need = max(need, np.interp(v.co.z, zz[o_], yy[o_]) + .0011)
        if need > v.co.y: move[v] = min(.009, need - v.co.y)
    for v, d_ in move.items(): v.co.y += d_; recess = max(recess, d_)
print('lid travel', T, 'eyeball stepped back at most', round(float(recess), 4))
sk_lid = {}
lidcol = []
for s_, (sg, X_, rx, pt, pb) in eyes_.items():
    for t in np.linspace(-.5, .5, 7):
        a = X_ + t * rx; y_, c__, u_ = ray(sg * a, np.polyval(pt, a) + .0028)
        if u_ is not None: lidcol.append(base[min(H - 1, int(u_[1] * H)), min(WD - 1, int(u_[0] * WD))])
lidcol = np.median(np.array(lidcol), 0); print('lid colour', lidcol.round(3))
vv = (np.arange(k_) + .5) / k_; uu = vv
g_ = np.stack(np.meshgrid(uu, vv), -1); g3 = np.concatenate([g_, g_[..., :1] * 0], -1)
grain = noise(g3 * np.array((38, 22, 1))) * .22 + noise(g3 * np.array((90, 75, 1))) * .14
fold = 1 - .22 * np.exp(-((g_[..., 1] - .55 - .06 * np.sin(g_[..., 0] * 6)) / .035) ** 2) - .15 * np.exp(-((g_[..., 1] - .80) / .03) ** 2)
lash = .28 + .72 * ss(.05, .17, g_[..., 1])
base[br:br + k_, bc:bc + k_] = lidcol * ((.82 + grain) * fold * lash)[..., None]; rm[br:br + k_, bc:bc + k_] = (.38, 0, 0); nrm[br:br + k_, bc:bc + k_] = (.5, .5, 1); ao[br:br + k_, bc:bc + k_] = .9
lid_block = (br, bc, k_)
for s_, (sg, X_, rx, pt, pb) in eyes_.items():
    grid = shells[s_]; wl = 1 - np.linspace(0, 1, NZ); vs = [[bm.verts.new((float(p[0]), float(p[1] + .2 * T * wl[j]), float(p[2] + T * wl[j]))) for p in row] for j, row in enumerate(grid)]
    for j, row in enumerate(vs):
        for v in row: v[lw] = float(wl[j])
    for j in range(NZ - 1):
        for i in range(NX - 1):
            q = [(j, i), (j, i + 1), (j + 1, i + 1), (j + 1, i)]
            if sg < 0: q = q[::-1]
            f = bm.faces.new([vs[a][b] for a, b in q]); f.smooth = True; f[part] = 4 if s_ == 'L' else 5
            for l, (a, b) in zip(f.loops, q): l[uvl].uv = ((bc + 3 + (k_ - 6) * b / (NX - 1)) / WD, (br + 2 + (k_ - 5) * a / (NZ - 1)) / H)
# ---- 1e. the waistband, seen when the hem lifts: its own strip of clean trouser cloth, on the run-up and on the band where the two were joined --
blocks[max(0, br // k_ - 1):br // k_ + 2, max(0, bc // k_ - 2):bc // k_ + 3] = False
for wide in (4, 3, 2, 1):
    q = np.argwhere(np.all([blocks[:, i:blocks.shape[1] - wide + 1 + i] for i in range(wide)], 0))
    if len(q): break
wr, wc = q[len(q) // 2] * k_; ww = wide * k_
edge = {v for f in bm.faces if f[part] == 3 for v in f.verts if v.co.z < .60}
kd_ = KDTree(len(edge))
for i, v in enumerate(edge): kd_.insert(v.co, i)
kd_.balance()
band_ = [f for f in bm.faces if f[part] == 3 or (f[part] == 0 and .48 < f.calc_center_median().z < .64 and abs(f.calc_center_median().x) < .24 and all(kd_.find(v.co)[2] < .013 and v.co.z < .63 for v in f.verts) and not (abs(f.calc_center_median().x) < .05 and f.calc_center_median().y < -.02))]
cc = []
for f in band_:
    if f[part] == 0:
        c_ = sample(np.array([sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / 3]))[0]
        if c_.mean() > .4: cc.append(base[min(H - 1, int(f.loops[0][uvl].uv.y * H)), min(WD - 1, int(f.loops[0][uvl].uv.x * WD))])
pl = sample(np.array([f.loops[0][uvl].uv for f in bm.faces if f[part] == 0 and .34 < f.calc_center_median().z < .48 and abs(f.calc_center_median().x) < .16]))
cloth = np.median(pl[pl.mean(1) > .38], 0); cloth = np.where(cloth <= .04045, cloth / 12.92, ((cloth + .055) / 1.055) ** 2.4); print('waistband faces', len(band_), 'colour', cloth.round(3), 'strip', ww)
g2 = np.stack(np.meshgrid((np.arange(ww) + .5) / ww, (np.arange(k_) + .5) / k_), -1); g3 = np.concatenate([g2, g2[..., :1] * 0], -1)
base[wr:wr + k_, wc:wc + ww] = cloth * (.84 + .2 * noise(g3 * np.array((70, 16, 1))) + .14 * noise(g3 * np.array((190, 45, 1))))[..., None]; rm[wr:wr + k_, wc:wc + ww] = (.88, 0, 0); nrm[wr:wr + k_, wc:wc + ww] = (.5, .5, 1); ao[wr:wr + k_, wc:wc + ww] = .85
for f in band_:
    m_ = f.calc_center_median(); am = math.atan2(m_.x, -(m_.y - .06))
    for l in f.loops:
        d_ = (math.atan2(l.vert.co.x, -(l.vert.co.y - .06)) - am + math.pi) % (2 * math.pi) - math.pi; u_ = min(1, max(0, (am + d_ + math.pi) / (2 * math.pi)))
        l[uvl].uv = ((wc + 3 + (ww - 6) * u_) / WD, (wr + 3 + (k_ - 6) * min(1, max(0, (l.vert.co.z - .48) / .17))) / H)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()
srgb = to_srgb(np.clip(base, 0, 1))
n = len(me.vertices); co = get(me.vertices, 'co', 3); nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2)
mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); c[mtag > 0] = (.45, .25, .2)
x, y, z = co.T.copy(); ax = np.abs(x); r, g, bl = c.T; mx, mn = c.max(1), c.min(1); sat = (mx - mn) / np.maximum(mx, 1e-3); print('vertices', n, 'triangles', nf)

# ---- 2. what is what -------------------------------------------------------------------------------------------------------------------------
maroon = (r > g * 1.17) & (bl > g * .95) & (mx < .66)
ee = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]); ee = np.concatenate([ee, ee[:, ::-1]]); deg = np.maximum(np.bincount(ee[:, 0], minlength=n), 1)
for _ in range(4): maroon = np.where((z > .50) & (z < .66), np.bincount(ee[:, 0], maroon[ee[:, 1]].astype(float), n) / deg > .5, maroon)     # a clean hem line: dirt and shadow spots do not make teeth
prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt); vp = np.zeros(n, np.int32)
for q in (3, 1, 2, 4, 5): vp[tri[prt == q].ravel()] = q
band = (z > 1.19) & (ax < .17) & (sat < .11) & (g <= r * 1.035) & (mx > .3)
hairv = (z > .98) & (ax < .25) & (g > r * 1.03) & ~band
gold = (r > .34) & (bl < g * .80) & (r - bl > .14) & (g > r * .55)
cordsL = gold & (x > .036) & (x < .085) & (y < -.008) & (z > .72) & (z < .935)
cordsR = gold & (x < -.036) & (x > -.085) & (y < -.008) & (z > .72) & (z < .935)
neck_chain = gold & (ax < .040) & (y < -.012) & (z > .80) & (z < .95)
strap = (ax < .05) & (y < -.0235) & (z > .425) & (z < .550) & ~maroon
nosev = (ax < .028) & (y < -.095) & (z > 1.055) & (z < 1.17) & (mtag == 0) & ~hairv

# ---- 3. joints (Blender axes, metres, before the shift) ---------------------------------------------------------------------------------------
sk = Skel(BONES); J = sk.J
for q in (('hips', 0, .070, .530), ('spine', 0, .068, .620), ('chest', 0, .066, .735), ('neck', 0, .055, .972), ('head', 0, .035, 1.065),
          ('clavicle', .034, .064, .912), ('upperArm', .150, .072, .924), ('foreArm', .335, .079, .927), ('hand', .505, .080, .926), ('fingersA', .575, .078, .927), ('fingersB', .620, .078, .925), ('thumb', .535, .036, .904), ('weapon', .552, .074, .902),
          ('index1', .575, .043, .927), ('index2', .623, .042, .925), ('index3', .659, .041, .917), ('middle1', .577, .065, .930), ('middle2', .636, .065, .928), ('middle3', .677, .065, .917),
          ('ring1', .578, .089, .930), ('ring2', .644, .090, .928), ('ring3', .684, .091, .916), ('pinky1', .572, .120, .922), ('pinky2', .620, .122, .920), ('pinky3', .655, .123, .911),
          ('thumb1', .520, .055, .913), ('thumb2', .540, .028, .896), ('thumb3', .562, .009, .874), ('thigh', .068, .070, .500), ('shin', .092, .068, .300), ('foot', .108, .074, .093), ('toe', .122, -.045, .032)): sk.put(*q)
w = {}
def add(bone, val): w[bone] = w.get(bone, 0) + val
def take(free, parts):                                           # hand a share of each vertex over to chains or face bones
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)

# ---- 4. body weights ---------------------------------------------------------------------------------------------------------------------------
hoodie = ((vp == 1) | (vp == 2) | (maroon & (z > .615) & (vp == 0))) & (z < 1.06) & (ax < .34)
limb = ss(-.03, .03, ax - (.152 + .55 * np.maximum(0, .885 - z))) * (z > .76) * (z < 1.02) * ~(cordsL | cordsR)
low = (1 - ss(.440, .575, z)) * ~hoodie * (ax < .32); low = np.where(strap | (vp == 3), 0, low)
trunk = (1 - limb) * (1 - low)
hs, sc = ss(.565, .650, z) * (hoodie | (z > .66)), ss(.680, .790, z)      # the trousers under the hoodie stay on the hips
up = ss(.945, .995, z) * (ax < .085); hd = np.maximum(ss(1.028, 1.082, z + np.clip(.02 - y, 0, .055)), (z > .995) * (hairv | band))
up = np.where(hoodie, .3 * ss(.97, 1.03, z) * (ax < .08), up); hd = np.where(hoodie, 0, hd); hd = np.maximum(hd, (z > 1.07) * 1.)
clav = .6 * ss(.04, .14, ax) * ss(.835, .905, z) * (1 - up) * (z < .99)
add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - np.maximum(up, hd)) * (1 - clav))
add('neck', trunk * np.maximum(up, hd) * (1 - hd)); add('head', trunk * hd)
lanes = np.array([.043, .065, .0825, .0990, .122]); owner = ['index', 'middle', 'ring', 'ring', 'pinky']      # five fingers in the model, four in the skeleton
lane = np.argmin(np.abs(y[:, None] - lanes), 1)
for s, sg in (('L', 1), ('R', -1)):
    side = ss(-.010, .010, x * sg); on = (x * sg > 0).astype(np.float32)
    add('clavicle' + s, trunk * hs * sc * clav * on)
    el, wr = ss(-.028, .028, ax - .335), ss(-.018, .018, ax - .505); arm = limb * on
    add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
    p = np.stack([ax, y, z], 1); pts = [np.array(J['thumb1L']), np.array(J['thumb2L']), np.array(J['thumb3L']), np.array((.583, -.004, .852))]
    d = np.full(n, 9.); tl = np.zeros(n); run = 0.
    for i in range(3):
        a, b = pts[i], pts[i + 1]; e = b - a; t = np.clip((p - a) @ e / (e @ e), 0, 1); q = np.linalg.norm(p - a - t[:, None] * e, axis=1); m = q < d; d[m] = q[m]; tl[m] = run + t[m] * np.linalg.norm(e); run += np.linalg.norm(e)
    l1 = np.linalg.norm(pts[1] - pts[0]); l2 = l1 + np.linalg.norm(pts[2] - pts[1])
    th = (1 - ss(.017, .026, d)) * (1 - ss(.046, .056, y)) * ss(-.004, .012, tl)
    k1, k2 = ss(-.008, .008, tl - l1), ss(-.006, .006, tl - l2); add('thumb1' + s, hand * th * (1 - k1)); add('thumb2' + s, hand * th * k1 * (1 - k2)); add('thumb3' + s, hand * th * k1 * k2)
    rest = hand * (1 - th); kn = np.zeros(n, np.float32)
    for f in ('index', 'middle', 'ring', 'pinky'):
        mine = np.isin(lane, [i for i, o in enumerate(owner) if o == f]); jx = [J[f + str(q) + 'L'].x for q in (1, 2, 3)]; m = rest * mine
        k = [ss(-.012, .012, ax - jx[0]), ss(-.007, .007, ax - jx[1]), ss(-.006, .006, ax - jx[2])]
        add(f + '1' + s, m * k[0] * (1 - k[1])); add(f + '2' + s, m * k[1] * (1 - k[2])); add(f + '3' + s, m * k[2]); kn += mine * k[0]
    add('hand' + s, rest * (1 - kn))
    leg = low * side; knee = 1 - ss(.262, .345, z + .25 * (y - .068)); ank = 1 - ss(.078, .122, z); toe = ss(.028, .062, -y) * (z < .09)
    add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)

# ---- 5. chains ----------------------------------------------------------------------------------------------------------------------------------
# hair locks: eight masses, firm at the scalp; the headband stays on the head
C = np.array([0, .045, 1.195]); d = co - C; rad = np.linalg.norm(d, axis=1); u = d / np.maximum(rad, 1e-4)[:, None]
K = {'hairA': (.45, -.70, .55), 'hairB': (-.45, -.70, .55), 'hairC': (.40, .0, .92), 'hairD': (-.40, .10, .91), 'hairE': (.85, .45, .05), 'hairF': (-.85, .45, .05), 'hairG': (.30, .85, .42), 'hairH': (-.25, .80, -.52)}
gk = {k: np.exp(9 * (u @ (np.array(v) / np.linalg.norm(v)))) for k, v in K.items()}; tot = sum(gk.values()); far = ss(.140, .180, rad); parts = {}
for k, v in K.items():
    q = np.array(v) / np.linalg.norm(v); sk.chain(k, 'head', [tuple(C + q * t) for t in (.095, .145, .200)], stiff=.35); parts[k + '1'] = gk[k] / tot * (1 - far); parts[k + '2'] = gk[k] / tot * far
amt = hairv * (z > 1.0) * .9 * ss(.108, .170, rad) * (1 - ss(1.0, 1.25, ax / .2))
front = ss(.045, -.005, y) * (1 - ss(.135, .185, ax)) * (1 - ss(1.285, 1.33, z))
amt = amt * (1 - front) + front * .16 * hairv * ss(.165, .205, rad); take(amt, parts)
# ears: three springy bones each; nose: one, only the hooked end moves
ear = (ax > .122) & (y > .025) & (z > 1.035) & (z < 1.27) & ~hairv & ~band & ~maroon
for s, sg in (('L', 1), ('R', -1)):
    pts = [(.135 * sg, .072, 1.140), (.225 * sg, .145, 1.160), (.315 * sg, .225, 1.182), (.430 * sg, .312, 1.190)]
    sk.chain('hair_ear' + s, 'head', pts, stiff=.6); sh, _ = chain_weights(co, pts)
    take(ear * (x * sg > 0) * ss(.135, .215, ax), {'hair_ear%s%d' % (s, i + 1): sh[i] for i in range(3)})
sk.chain('hair_nose', 'head', [(0, -.090, 1.140), (0, -.150, 1.082)], stiff=.7)
take(nosev * .75 * ss(.102, .145, -y), {'hair_nose1': 1.})

# hood on the back
for s, sg in (('A', 1), ('B', -1)):
    sk.chain('cloth_hood' + s, 'chest', [(.052 * sg, .160, .985), (.060 * sg, .212, .920), (.035 * sg, .222, .830)], stiff=.4, tie='cloth_hoodB' if s == 'A' else None)
hood = maroon & (z > .80) & (z < 1.045) & (ax < .135) & (y > .130)
fa = ss(-.04, .04, x); lv = ss(.895, .945, z); amt = hood * ss(.135, .195, y) * .85
take(amt, {'cloth_hoodA1': fa * lv, 'cloth_hoodA2': fa * (1 - lv), 'cloth_hoodB1': (1 - fa) * lv, 'cloth_hoodB2': (1 - fa) * (1 - lv)})
# hem and pocket belly: a closed ring of eight panels around the thin body
cy = .058; phi = np.arctan2(x, -(y - cy)); rr = np.hypot(x, y - cy); hem = hoodie & (z > .50) & (z < .72) & (ax < .25)
A = np.radians([-157.5, -112.5, -67.5, -22.5, 22.5, 67.5, 112.5, 157.5]); names = ['cloth' + q for q in 'ABCDEFGH']
rmax = []
for a in A:
    m = hem & (np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi) < .25) & (z < .66); rmax.append(float(np.percentile(rr[m], 85)))
for i, (a, nm) in enumerate(zip(A, names)):
    sk.chain(nm, 'spine', [(math.sin(a) * rmax[i] * k, cy - math.cos(a) * rmax[i] * k, h) for h, k in ((.690, .92), (.618, 1.0), (.548, .97))], stiff=.45, tie=names[(i + 1) % 8])
idx = np.searchsorted(A, phi) % 8; i0 = (idx - 1) % 8; gap = (A[idx] - A[i0]) % (2 * np.pi); f = ((phi - A[i0]) % (2 * np.pi)) / gap; l2 = 1 - ss(.590, .645, z); parts = {}
for i, nm in enumerate(names):
    q = np.where(i0 == i, 1 - f, 0) + np.where(idx == i, f, 0); parts[nm + '1'] = q * (1 - l2); parts[nm + '2'] = q * l2
take(hem * (1 - ss(.590, .715, z)) * .78 * (1 - limb), parts)
# rolled sleeves: the hanging underside, front and back half
for s, sg in (('L', 1), ('R', -1)):
    for q, yy in (('A', .040), ('B', .112)):
        sk.chain('sleeve' + s + q, 'upperArm' + s, [(.215 * sg, yy, .885), (.262 * sg, yy, .835)], stiff=.45, tie='sleeve' + s + 'B' if q == 'A' else None)
    sl = maroon & (x * sg > .17) & (ax < .33) & (z > .80) & (z < .93); fb = ss(.055, .100, y)
    take(sl * .6 * ss(.195, .255, ax) * ss(-.01, .05, .915 - z), {'sleeve%sA1' % s: 1 - fb, 'sleeve%sB1' % s: fb})
# baggy trouser legs above the cuffs
for s, sg in (('L', 1), ('R', -1)):
    ctr = np.array([.102 * sg, .070]); g_, tot = {}, 1e-6
    for nm, dd in (('pantsF', (0, -1)), ('pantsO', (sg, 0)), ('pantsB', (0, 1))):
        q = np.stack([x - ctr[0], y - ctr[1]], 1); q /= np.maximum(np.linalg.norm(q, axis=1, keepdims=True), 1e-4); g_[nm + s] = np.clip(q @ np.array(dd), 0, 1) ** 2; tot = tot + g_[nm + s]
        sk.chain(nm + s, 'shin' + s, [(ctr[0] + dd[0] * .04, ctr[1] + dd[1] * .04, .285), (ctr[0] + dd[0] * .08, ctr[1] + dd[1] * .08, .185)], stiff=.4)
    leg = (x * sg > .012) & (z > .135) & (z < .33) & ~maroon & (r - bl < .2)
    take(leg * .6 * ss(.140, .200, z) * (1 - ss(.255, .325, z)) * np.clip(tot, 0, 1), {k + '1': v / tot for k, v in g_.items()})
# things that swing on the chest and at the waist
def ribbon(name, par, pts, mask, z_top, z_full, stiff):
    sk.chain(name, par, pts, stiff=stiff); sh, _ = chain_weights(co, pts)
    take(mask * ss(0, 1, (z_top - z) / (z_top - z_full)), {name + str(i + 1): sh[i] for i in range(len(sh))})
ribbon('ribbon_chain', 'chest', [(0, -.008, .945), (0, -.032, .905), (0, -.050, .866), (0, -.062, .808)], neck_chain, .945, .885, .15)
ribbon('ribbon_cordL', 'chest', [(.055, -.008, .925), (.056, -.028, .872), (.057, -.045, .815), (.057, -.058, .752)], cordsL, .925, .875, .2)
ribbon('ribbon_cordR', 'chest', [(-.055, -.008, .925), (-.056, -.028, .872), (-.057, -.045, .815), (-.057, -.058, .752)], cordsR, .925, .875, .2)
for s, sg in (('L', 1), ('R', -1)):
    ribbon('ribbon_strap' + s, 'hips', [(.022 * sg, -.028, .552), (.022 * sg, -.031, .495), (.023 * sg, -.032, .438)], strap & (x * sg > 0), .552, .515, .2)

# ---- 6. face ------------------------------------------------------------------------------------------------------------------------------------
skin = (mtag > 0) | (~hairv & ~band & (z > 1.035) & (y < .03) & (ax < .125))
jw = facelib.jaw_weight(co, mtag, skin & ~nosev, lipline, HW, 1.040, (-.040, .005)) * .68 * (~nosev)
sk.bone('face_jaw', 'head', (0, .004, 1.112))
fp = {'face_jaw': jw}
bell = lambda X, Z, rx, rz, sg: skin * (mtag == 0) * (x * sg > 0) * (y < -.02) * (1 - ss(.25, 1.0, np.hypot((ax - X) / rx, (z - Z) / rz)))
for s, sg in (('L', 1), ('R', -1)):
    sk.bone('face_lid' + s, 'head', (.060 * sg, -.040, 1.158)); sk.extra.setdefault('face_lid' + s, {})['travel'] = float(T)
    lid = facelib.lid_weight(co, skin & ~nosev & (vp == 0), sg, .060, 1.1690, .021, .029); fp['face_lid' + s] = lid * .12      # the fold only breathes; the shell closes
    sk.bone('face_brow' + s, 'head', (.056 * sg, -.072, 1.196)); fp['face_brow' + s] = bell(.054, 1.196, .050, .021, sg) * .95 * (1 - lid) * ~nosev
    sk.bone('face_mouth' + s, 'head', (.072 * sg, -.050, 1.100)); fp['face_mouth' + s] = bell(.072, 1.100, .030, .026, sg) * .85 * (1 - .6 * jw)
tot = sum(fp.values()); over = np.maximum(tot, 1); tot = np.minimum(tot, 1)
take(tot, {k: v / np.maximum(sum(fp.values()), 1e-6) for k, v in fp.items()})

# ---- 7. smooth, four strongest, skeleton, files ---------------------------------------------------------------------------------------------------
free = 1 - .85 * (ax > .57) - .8 * skin - .8 * (cordsL | cordsR | neck_chain | strap); free = np.clip(free, 0, 1); free[mtag > 0] = 0
o4, v4 = finalize(sk.order, w, n, co, tri, free=free, rounds=5)
kd = KDTree(int((vp == 1).sum()))
for i in np.nonzero(vp == 1)[0].tolist(): kd.insert(Vector(co[i].tolist()), i)
kd.balance()
for i in np.nonzero(vp == 2)[0].tolist():                        # the lining moves exactly with the cloth outside it
    j = kd.find(Vector(co[i].tolist()))[1]; o4[i] = o4[j]; v4[i] = v4[j]
lwv = np.empty(n, np.float32); me.attributes['lw'].data.foreach_get('value', lwv)
for q, s_ in ((4, 'L'), (5, 'R')):
    for i in np.nonzero(vp == q)[0].tolist():
        o4[i] = (sk.order.index('face_lid' + s_), sk.order.index('head'), 0, 0); v4[i] = (lwv[i], 1 - lwv[i], 0, 0)
co2 = co.copy(); co2[:, 1] += SHIFT; me.vertices.foreach_set('co', co2.ravel()); me.update()
for b in sk.order:
    if b != 'root': J[b] = J[b] + Vector((0, SHIFT, 0))
# the lid shells wait folded (their rest faces look inwards), so their normals are those of the SHUT shape
co3 = co2.copy(); sh = (vp == 4) | (vp == 5); co3[sh] -= np.stack([0 * lwv, .2 * T * lwv, T * lwv], 1)[sh]
vn = get(me.vertices, "normal", 3); acc = np.zeros_like(vn); tsh = tri[sh[tri].all(1)]
fn_ = np.cross(co3[tsh[:, 1]] - co3[tsh[:, 0]], co3[tsh[:, 2]] - co3[tsh[:, 0]])
for k in range(3): np.add.at(acc, tsh[:, k], fn_)
vn[sh] = acc[sh] / np.maximum(np.linalg.norm(acc[sh], axis=1, keepdims=True), 1e-12); print("shell faces", len(tsh), "normals toward the front", float((vn[sh][:, 1] < 0).mean()))
me.normals_split_custom_set_from_vertices(vn.tolist())
ar = armature(S, ob, sk, o4, v4, 'Jackpot')
export(S, ob, ar, 'jackpot', W, os.path.join(here, '..', 'jackpot'), base, rm, ao, nrm)
br, bc, k_ = lid_block; mp = os.path.join(here, '..', 'jackpot', 'jackpot_mask.png'); mi = bpy.data.images.load(mp); mi.colorspace_settings.name = 'Non-Color'
a = np.empty(mi.size[0] * mi.size[1] * 4, np.float32); mi.pixels.foreach_get(a); a = a.reshape(mi.size[1], mi.size[0], 4); f_ = H // mi.size[0]; a[br // f_:(br + k_) // f_, bc // f_:(bc + k_) // f_, :3] = (1, 0, 0)
write_png(mp, (np.clip(a[..., :3], 0, 1) * 255 + .5).astype(np.uint8))
print('chains', sum(1 for e in sk.order if e.endswith('1') and e.split('_')[0] in ('cloth', 'hair', 'ribbon', 'sleeve', 'pants') or e.startswith(('hair', 'cloth', 'sleeve', 'pants')) and e.endswith('1')))
print('moved by jaw', int((jw > .1).sum()), 'lids', int((fp['face_lidL'] > .3).sum()), 'ear', int(ear.sum()), 'nose', int(nosev.sum()), 'cords', int(cordsL.sum()), int(cordsR.sum()), 'chain', int(neck_chain.sum()), 'straps', int(strap.sum()))
