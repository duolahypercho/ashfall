# blender -b -P rig_wukong.py   low.blend + repaired textures -> work/wukong/rigged.blend and ../wukong/wukong.glb
# The tiger-skin skirt and red rags are cut loose from the thighs (skirt lined, body closed under it), the long tail gets ten bones found along the mesh,
# the fur tips of head, beard, mane, shoulders and forearms get firm little chains, the lips are opened with teeth behind them.
import bpy, bmesh, sys, os, math, heapq, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
from riglib import *
import facelib
W = os.path.join(here, 'work', 'wukong', ''); OUT = os.path.join(here, '..', 'wukong')
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['wukong']; me = ob.data
SHIFT = -.085                                                    # puts the ankles and hips over the origin like the shared skeleton
get = lambda col, attr, k, t=np.float32: (lambda a: (col.foreach_get(attr, a), a.reshape(-1, k) if k > 1 else a)[1])(np.empty(len(col) * k, t))
base, rmap, nmap, ao = [load(W, q + '_fixed') for q in ('base', 'rm', 'normal', 'ao')]; uvp = facelib.patches(base, rmap, nmap, load(W, 'pos')); R = base.shape[0]
srgb_ = np.clip(base, 0, 1) ** (1 / 2.2)
goldm_ = load(W, 'gold')[..., 0] > .5
def sample_gold(uv): return goldm_[np.clip((uv[:, 1] * R).astype(int), 0, R - 1), np.clip((uv[:, 0] * R).astype(int), 0, R - 1)]
def sample(uv): return srgb_[np.clip((uv[:, 1] * R).astype(int), 0, R - 1), np.clip((uv[:, 0] * R).astype(int), 0, R - 1)]
co = get(me.vertices, 'co', 3); co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
n0 = len(co); ed = get(me.edges, 'vertices', 2, np.int32)

# ---- 1. the tail: walk the surface from its tip; rings of equal distance give the middle line -----------------------------------------------
tipm = (co[:, 0] > .52) & (co[:, 1] > .42) & (co[:, 2] < .5)
tip = int(np.nonzero(tipm)[0][np.argmax(co[tipm, 2])])
ln = np.linalg.norm(co[ed[:, 0]] - co[ed[:, 1]], axis=1); adj = [[] for _ in range(n0)]
for (a, b), l in zip(ed.tolist(), ln.tolist()): adj[a].append((b, l)); adj[b].append((a, l))
geo = np.full(n0, 9.); geo[tip] = 0; heap = [(0., tip)]
while heap:
    d, i = heapq.heappop(heap)
    if d > geo[i] or d > 1.8: continue
    for j, l in adj[i]:
        if d + l < geo[j]: geo[j] = d + l; heapq.heappush(heap, (d + l, j))
line_ = []; radius = []
for k in range(90):
    m = (geo >= k * .02) & (geo < (k + 1) * .02)
    c = co[m].mean(0); r = float(np.percentile(np.linalg.norm(co[m] - c, axis=1), 80))
    if k > 20 and (r > .085 or c[1] < .10): break
    line_.append(c); radius.append(r)
base_end = len(line_) * .02; line_ = np.array(line_[::-1])          # from the root to the tip
line_ = np.concatenate([line_[:1] + (np.array([0, .065, .685]) - line_[0]), line_]) if np.linalg.norm(line_[0] - (0, .065, .685)) > .06 else line_
for _ in range(3): line_[1:-1] = (line_[:-2] + 2 * line_[1:-1] + line_[2:]) / 4
seg = np.linalg.norm(np.diff(line_, axis=0), axis=1); arc = np.concatenate([[0], np.cumsum(seg)]); LT = float(arc[-1])
at = lambda s: np.array([np.interp(s, arc, line_[:, i]) for i in range(3)])
print('tail length', round(LT, 3), 'radius', round(float(np.median(radius)), 3), 'root', line_[0].round(3), 'tip', line_[-1].round(3))
def along(p):
    """distance to the middle line and the place along it, for points p."""
    d = np.full(len(p), 9., np.float32); s = np.zeros(len(p), np.float32)
    for i in range(len(line_) - 1):
        a, e = line_[i], line_[i + 1] - line_[i]; t = np.clip(((p - a) @ e) / max(float(e @ e), 1e-9), 0, 1); q = np.linalg.norm(p - a - t[:, None] * e, axis=1); m = q < d; d[m] = q[m]; s[m] = arc[i] + t[m] * seg[i]
    return d, s
tdv, tsv = along(co)
tailv = (geo < base_end) & (tdv < .11)
tailv |= (tdv < .072) & (co[:, 1] > .13) & (geo < base_end + .25) & (np.abs(co[:, 0]) < .12)
print('tail vertices', int(tailv.sum()))

# ---- 2. skirt and rags: grow from sure cloth and sure fur, crossing a crease is expensive ---------------------------------------------------
nf = len(me.polygons); fc = get(me.polygons, 'center', 3); fn = get(me.polygons, 'normal', 3); vi = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); col = sample(get(me.uv_layers[0].data, 'uv', 2).reshape(nf, 3, 2).mean(1))
cx, cy, cz = fc.T; r_, g_, b_ = col.T; tailf = tailv[vi].sum(1) >= 2
red = (r_ > g_ * 1.55) & (b_ > g_ * .75) & (cz > .30) & (cz < .74) & (np.abs(cx) < .22) & ~tailf
zone = (cz > .34) & (cz < .745) & (np.abs(cx) < .36) & ~tailf
stripe = zone & (col.max(1) < .36) & (cz > .46) & (np.abs(cx) > .03)
white = zone & (b_ > .55) & (r_ > .75) & (cz > .43) & (cz < .66)
phi_ = np.arctan2(cx, -(cy - .0)); bins = np.linspace(-np.pi, np.pi, 25); mid = (bins[:-1] + bins[1:]) / 2; hz = np.full(24, np.nan)
for i in range(24):
    m = (stripe | white) & (phi_ >= bins[i]) & (phi_ < bins[i + 1])
    if m.sum() > 6: hz[i] = np.percentile(cz[m], 2)
ok_ = ~np.isnan(hz); hz = np.interp(mid, mid[ok_], hz[ok_], period=2 * np.pi); zh = np.interp(phi_, mid, hz, period=2 * np.pi)
print('tiger hem heights', np.round(hz[::2], 2))
seed = np.zeros(nf, np.int8)
seed[stripe | red] = 1; seed[zone & (cz > .70)] = 1
seed[zone & ~red & (cz < zh - .02)] = 2; seed[tailf] = 2
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table()
near = {i: [] for i in np.nonzero(zone)[0].tolist()}
for e in bm.edges:
    if len(e.link_faces) != 2: continue
    a, b = e.link_faces[0].index, e.link_faces[1].index
    if a not in near or b not in near: continue
    d = fc[b] - fc[a]; ang = math.acos(max(-1, min(1, float(fn[a] @ fn[b])))); concave = float(d @ fn[a]) > 0
    c = float(np.linalg.norm(d)) * (1 + (25 * max(0, ang - .35) if concave else .3 * ang)) * (1 + 14 * float(np.linalg.norm(col[a] - col[b]) > .16 and min(col[a].max(), col[b].max()) > .4)); near[a].append((b, c)); near[b].append((a, c))
lab = np.zeros(nf, np.int8); heap = [(0., int(i), int(seed[i])) for i in np.nonzero(seed * zone)[0]]; heapq.heapify(heap)
while heap:
    d, i, l = heapq.heappop(heap)
    if lab[i]: continue
    lab[i] = l
    for j, c in near[i]:
        if not lab[j]: heapq.heappush(heap, (d + c, j, l))
lab[red] = 1; lab[stripe] = 1; lab[white & (cz > zh - .03)] = 1          # no fringe or rag tips left on the legs
part = bm.faces.layers.int.new('part')                          # 1 tiger skin, 2 its lining, 3 closed body under it, 4 red rags
for i in np.nonzero(lab == 1)[0].tolist(): bm.faces[i][part] = 4 if red[i] else 1
print('tiger faces', int(((lab == 1) & ~red).sum()), 'rag faces', int(((lab == 1) & red).sum()), 'fur faces', int((lab == 2).sum()))
uvl = bm.loops.layers.uv.active
tl = bm.verts.layers.int.new('tail')
bm.verts.ensure_lookup_table()
for i in np.nonzero(tailv)[0].tolist(): bm.verts[i][tl] = 1
cloth = lambda f: f[part] in (1, 4)
cut = [e for e in bm.edges if len(e.link_faces) == 2 and cloth(e.link_faces[0]) != cloth(e.link_faces[1]) and all(v.co.z < .725 for v in e.verts)]
cut += [e for e in bm.edges if len(e.link_faces) == 2 and cloth(e.link_faces[0]) and cloth(e.link_faces[1]) and e.link_faces[0][part] != e.link_faces[1][part] and all(v.co.z < .69 for v in e.verts)]
bmesh.ops.split_edges(bm, edges=cut); bm.normal_update()
skirt = [f for f in bm.faces if f[part] == 1 and f.calc_center_median().z < .72]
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
beltv = np.array([v.co for v in bm.verts if .745 < v.co.z < .775 and abs(v.co.x) < .25 and not v[tl]]); BY = float((beltv[:, 1].min() + beltv[:, 1].max()) / 2); BX, BD = float(np.abs(beltv[:, 0]).max()) * .86, float(np.ptp(beltv[:, 1])) / 2 * .82
# ---- upper legs under the skirt: what the generator made there is torn; replace it by two tubes in the profile of the real thigh, and a hip block
def axis(sg, h): return Vector((sg * float(np.interp(h, [.385, .665], [.175, .112])), float(np.interp(h, [.385, .665], [-.020, -.008])), h))
NS = 28; prof = {}
for sg in (1, -1):
    pts = np.array([v.co - axis(sg, v.co.z) for v in bm.verts if .37 < v.co.z < .47 and v.co.x * sg > .03 and not v[tl] and not any(cloth(f) for f in v.link_faces)])
    ang = np.arctan2(pts[:, 1], pts[:, 0]); rad = np.hypot(pts[:, 0], pts[:, 1]); r_ = np.full(NS, np.nan)
    for i in range(NS):
        m = np.abs((ang - i / NS * 2 * np.pi + np.pi) % (2 * np.pi) - np.pi) < np.pi / NS
        if m.sum() > 3: r_[i] = np.percentile(rad[m], 55)
    okk = ~np.isnan(r_); r_ = np.interp(np.arange(NS), np.nonzero(okk)[0], r_[okk], period=NS); r_ = (np.roll(r_, 1) + 2 * r_ + np.roll(r_, -1)) / 4; prof[sg] = np.clip(r_, .05, .115)
    print('thigh radius', sg, round(float(prof[sg].mean()), 3))
def under(f):
    if cloth(f) or any(v[tl] for v in f.verts): return False
    c = f.calc_center_median()
    if not (.455 < c.z < .712 and abs(c.x) < .34): return False
    sg = 1 if c.x > 0 else -1; d = c - axis(sg, c.z); far = math.hypot(d.x, d.y) > 1.32 * prof[sg][int(round(math.atan2(d.y, d.x) / (2 * math.pi) * NS)) % NS]
    return far or c.z > min(.66, float(np.interp(math.atan2(c.x, -c.y), mid, hz, period=2 * math.pi)) + .015)
gone = [f for f in bm.faces if under(f)]; print('torn faces replaced', len(gone))
bmesh.ops.delete(bm, geom=gone, context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS'); bm.verts.ensure_lookup_table()
def tube(sg, levels, radius, u0, u1):
    rings = []
    for h in levels:
        c = axis(sg, h); rings.append([bm.verts.new(c + Vector((math.cos(i / NS * 2 * math.pi), math.sin(i / NS * 2 * math.pi), 0)) * radius(i % NS, h)) for i in range(NS)])
    for j in range(len(rings) - 1):
        for i in range(NS):
            q = (i + 1) % NS; f = bm.faces.new((rings[j][i], rings[j][q], rings[j + 1][q], rings[j + 1][i])); f[part] = 3; f.smooth = True
            va, vb = [(levels[k] - .39) / .36 for k in (j, j + 1)]
            for l, (ui, vv) in zip(f.loops, ((i, va), (i + 1, va), (i + 1, vb), (i, vb))): l[uvl].uv = (u0 + (u1 - u0) * ui / NS, 2 + vv)      # v above 2 marks the fur strip
    return rings
for sg, u0, u1 in ((1, .002, .498), (-1, .502, .998)):
    R0 = prof[sg]
    tube(sg, [.40, .44, .49, .54, .59, .64, .69, .735], lambda i, h: float(np.interp(h, [.40, .46, .56, .735], [R0[i] * .93, R0[i] * 1.03, R0[i] * .9 + .01, .09])), u0, u1)
core = []
for h, k, kd in ((.485, .22, .30), (.52, .36, .55), (.585, .56, .72), (.66, .80, .80), (.72, .90, .90), (.765, .88, .88)):
    core.append([bm.verts.new((BX * k * math.cos(i / NS * 2 * math.pi), (BY + .03) * (1 - ss(.60, .72, h)) + BY * ss(.60, .72, h) + BD * kd * math.sin(i / NS * 2 * math.pi), h)) for i in range(NS)])
for j in range(len(core) - 1):
    for i in range(NS):
        q = (i + 1) % NS; f = bm.faces.new((core[j][i], core[j][q], core[j + 1][q], core[j + 1][i])); f[part] = 3; f.smooth = True
        for l, (ui, vv) in zip(f.loops, ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))): l[uvl].uv = (ui / NS, 2 + .3 + vv * .12)
f = bm.faces.new(core[0][::-1]); f[part] = 3
for l in f.loops: l[uvl].uv = (.5 + l.vert.co.x, 2.5 + l.vert.co.y)
print('cut edges', len(cut))

# ---- 3. lips ----------------------------------------------------------------------------------------------------------------------------------
MZ, HW = 1.2942, .0405
lipline = lambda q: MZ + .0172 * (q / .039) ** 2
facelib.cut_mouth(bm, lipline, HW, -.17, uvp, scale=1.15)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()
n = len(me.vertices); co = get(me.vertices, 'co', 3); nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2)
prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt); mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
tv = np.empty(n, np.int32); me.attributes['tail'].data.foreach_get('value', tv); me.attributes.remove(me.attributes['tail']); tv = tv > 0
strip = uv[:, 1] > 1.5
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = np.where(strip[:, None], 0, uv); c = sample(vuv); c[mtag > 0] = (.5, .3, .3)
vp = np.zeros(n, np.int32)
for k in (3, 4, 1, 2): vp[tri[prt == k].ravel()] = k
x, y, z = co.T; ax = np.abs(x); r_, g_, b_ = c.T; print('vertices', n, 'triangles', nf)
pink = (r_ > g_ * 1.08) & (b_ > g_ * .80); gold = sample_gold(vuv)
crown = gold & (z > 1.435) & (z < 1.53) & (ax < .17) & (y < .12)

# ---- 4. joints (Blender axes, metres) ---------------------------------------------------------------------------------------------------------
sk = Skel(BONES); P0 = lambda X_, Y_, Z_: (X_, Y_ + SHIFT, Z_)
for q in (('hips', 0, -.005, .72), ('spine', 0, -.008, .82), ('chest', 0, .004, .965), ('neck', 0, .022, 1.215), ('head', 0, -.005, 1.29),
          ('clavicle', .05, .015, 1.175), ('upperArm', .235, .022, 1.155), ('foreArm', .575, .028, 1.142), ('hand', .895, .024, 1.142),
          ('thigh', .112, -.008, .665), ('shin', .175, -.020, .385), ('foot', .228, .012, .105), ('toe', .245, -.110, .035)): sk.put(*q)
FG = {'index': [(1.008, .066, 1.156), (1.052, .067, 1.148), (1.090, .068, 1.140), (1.122, .068, 1.133)], 'middle': [(1.012, .109, 1.162), (1.068, .108, 1.155), (1.116, .108, 1.146), (1.164, .108, 1.137)],
      'ring': [(1.010, .153, 1.158), (1.056, .156, 1.150), (1.096, .158, 1.142), (1.134, .158, 1.135)], 'pinky': [(1.002, .192, 1.148), (1.040, .196, 1.142), (1.070, .197, 1.136), (1.098, .197, 1.130)],
      'thumb': [(.932, .038, 1.118), (.957, .006, 1.095), (.975, -.012, 1.076), (.990, -.024, 1.056)]}
for f, p in FG.items():
    for i in range(3): sk.put(f + str(i + 1), *P0(*p[i]))
sk.put('fingersA', *P0(1.012, .109, 1.162)); sk.put('fingersB', *P0(1.068, .108, 1.155)); sk.put('thumb', *P0(.945, .022, 1.105)); sk.put('weapon', *P0(.978, .098, 1.120))

# ---- 5. body weights ---------------------------------------------------------------------------------------------------------------------------
w = {}
def add(b, v): w[b] = w.get(b, 0) + v
def take(free, parts):
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)
limb = ss(-.055, .055, ax - (.235 + .30 * np.maximum(0, 1.11 - z))) * (z > .93)
low = 1 - ss(.645, .775, z - .10 * np.clip(ax - .08, 0, .1)); low = np.where(vp == 3, low * .5, low); low[(vp == 1) | (vp == 2) | (vp == 4) | tv] = 0
trunk = (1 - limb) * (1 - low)
hs, sc = ss(.77, .87, z), ss(.88, 1.04, z)
mane_back = (y > .075) & (z < 1.30) & (z > .9)
up = ss(1.19, 1.25, z) * (ax < .17); hd = ss(1.245, 1.31, z + np.clip(-.05 - y, 0, .05) * .5) * (ax < .22)
up = np.where(mane_back, up * .6, up); hd = np.where(mane_back, hd * ss(1.22, 1.33, z), hd)
hd = np.where(crown, 1, hd); up = np.where(crown, 1, up)
clav = .6 * ss(.08, .21, ax) * ss(1.03, 1.14, z) * (1 - up)
add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - np.maximum(up, hd)) * (1 - clav))
add('neck', trunk * np.maximum(up, hd) * (1 - hd)); add('head', trunk * hd)
for s, sg in (('L', 1), ('R', -1)):
    side = ss(-.012, .012, x * sg); on = (x * sg > 0).astype(np.float32)
    add('clavicle' + s, trunk * hs * sc * clav * on)
    el, wr = ss(-.055, .055, ax - .575), ss(-.025, .025, ax - .897); arm = limb * on
    add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
    q = np.stack([x * sg, y, z], 1).astype(np.float32); dist = []; shares = []
    for f, p in FG.items():
        pts = [tuple(sk.J['handL'])] + [P0(*a) for a in p]; d = np.full(n, 9.)
        for i in range(1, 4):
            a, b = np.array(pts[i]), np.array(pts[i + 1]); t = np.clip(((q - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1); d = np.minimum(d, np.linalg.norm(q - a - t[:, None] * (b - a), axis=1))
        dist.append(d); shares.append(chain_weights(q, pts, .22)[0])
    near_ = np.argmin(dist, 0); used = np.zeros(n)
    for i, f in enumerate(FG):
        m = (near_ == i) * ss(.945 if f == 'thumb' else .985, .975 if f == 'thumb' else 1.012, ax + (.05 if f == 'thumb' else 0) * 0) * (dist[i] < .05)
        for k in (1, 2, 3): add(f + str(k) + s, hand * m * shares[i][k]); used = used + m * shares[i][k]
    add('hand' + s, hand * (1 - used))
    leg = low * side; knee = 1 - ss(.33, .45, z - .1 * y); ank = 1 - ss(.095, .165, z); toe = ss(.085, .135, -y) * (z < .11)
    add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)

# ---- 6. skirt, rags, tail ----------------------------------------------------------------------------------------------------------------------
def sheet(sel, names, angles, heights, ties, stiff, cy0):
    """A ring or row of chains for the vertices sel; blends by angle round the axis (x 0, y cy0) and by height."""
    phi = np.arctan2(x, -(y - cy0)); A = np.radians(angles); m = len(A)
    for i, (a, nm) in enumerate(zip(A, names)):
        da = np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi); pts = []
        for h in heights:
            for wa, wz in ((.25, .03), (.5, .06), (.9, .12), (3.2, .3)):
                q = sel & (da < wa) & (np.abs(z - h) < wz)
                if q.sum() > 8: break
            pts.append((float(np.median(x[q])), float(np.median(y[q])), h))
        sk.chain(nm, 'hips', pts, stiff=stiff, tie=ties.get(nm))
    g = np.zeros((m, n))
    order_ = np.argsort(A); SA = A[order_]; idx = np.searchsorted(SA, phi); lo, hi = order_[(idx - 1) % m], order_[idx % m]
    gap = (A[hi] - A[lo]) % (2 * np.pi); f = np.clip(((phi - A[lo]) % (2 * np.pi)) / np.where(gap == 0, 1, gap), 0, 1)
    for i in range(m): g[i] = np.where(lo == i, 1 - f, 0) + np.where(hi == i, f, 0)
    parts = {}
    l2 = 1 - ss(-.035, .035, z - heights[1])
    for i, nm in enumerate(names): parts[nm + '1'] = g[i] * (1 - l2); parts[nm + '2'] = g[i] * l2
    take(sel * (1 - ss(heights[0] - .045, heights[0] + .01, z)), parts)
tig = ((vp == 1) | (vp == 2)) & ~tv
nmz = ['cloth' + q for q in 'ABCDEFGH']
sheet(tig, nmz, [-160, -112, -72, -32, 32, 72, 112, 160], [.715, .60, .485], {nmz[i]: nmz[i + 1] for i in range(7) if i != 3}, .42, BY)
rag = (vp == 4) & ~tv; front = rag & (y < BY); back = rag & (y >= BY)
sheet(front, ['sleeveRA', 'sleeveRB', 'sleeveRC'], [-32, 0, 32], [.69, .55, .40], {'sleeveRA': 'sleeveRB', 'sleeveRB': 'sleeveRC'}, .5, BY)
sheet(back, ['sleeveSA', 'sleeveSB'], [155, -155], [.69, .55, .42], {'sleeveSA': 'sleeveSB'}, .5, BY)
# the tail: ten bones along its middle line
NT = 10; pts = [tuple(at(LT * i / NT)) for i in range(NT + 1)]
sk.chain('tail', 'hips', pts, stiff=.55)
_, sv = along(co); bone = sv / (LT / NT)
parts = {}
for i in range(NT):
    up_ = ss(i - .4, i + .4, bone) if i else 1.; dn = ss(i + .6, i + 1.4, bone) if i < NT - 1 else 0.
    parts['tail' + str(i + 1)] = np.clip(up_ - dn, 0, 1) * np.ones(n)
root = ss(.0, .11, sv)                                               # the first centimetres still belong to the hips
for b in w: w[b] = np.where(tv, 0, w[b])
add('hips', tv * (1 - root))
for b, v in parts.items(): add(b, tv * root * v)

# ---- 7. fur tips: firm chains, only what sticks out moves --------------------------------------------------------------------------------------
skinv = pink & (ax < .19) & (y < .0) & (z > 1.24) & (z < 1.47)
fur = ~crown & ~skinv & (mtag == 0) & (vp == 0) & ~tv & ~(gold & (ax > .68) & (ax < .88))
H = np.array([0, -.035, 1.385])
def tuft(names_dirs, parent, centre, lengths, sel, ramp, amount, stiff=.85, sharp=7):
    """Chains from `centre` outwards in the given directions; vertices of sel move more the farther out they are (ramp = (from, to) metres)."""
    d = co - centre; r = np.linalg.norm(d, axis=1); du = d / np.maximum(r, 1e-4)[:, None]
    g = {k: np.exp(sharp * (du @ (np.array(v) / np.linalg.norm(v)))) for k, v in names_dirs.items()}; tot = sum(g.values()); far = ss(lengths[1] - .025, lengths[1] + .025, r); parts = {}
    for k, v in names_dirs.items():
        u = np.array(v) / np.linalg.norm(v); sk.chain(k, parent, [tuple(centre + u * q) for q in lengths], stiff=stiff); parts[k + '1'] = g[k] / tot * (1 - far); parts[k + '2'] = g[k] / tot * far
    take(sel * amount * ss(ramp[0], ramp[1], r), parts)
headfur = fur & (z > 1.24) & (ax < .24) & ((y > -.09) | (z > 1.47) | (ax > .09))
tuft({'hairA': (0, -.45, .89), 'hairB': (0, .45, .89), 'hairC': (.8, .1, .6), 'hairD': (-.8, .1, .6), 'hairE': (.92, -.25, -.3), 'hairF': (-.92, -.25, -.3), 'hairG': (.2, .95, .1), 'hairH': (-.2, .95, .1)},
     'head', H, (.11, .155, .205), headfur & ~((ax > .085) & (ax < .2) & (z > 1.32) & (z < 1.47) & (y < .02) & pink), (.13, .215), .75)
beard = fur & (z < 1.275) & (z > 1.16) & (y < -.11) & (ax < .09)
sk.chain('hairI', 'head', [(0, -.16, 1.27), (0, -.175, 1.225), (0, -.18, 1.18)], stiff=.85); take(beard * ss(1.275, 1.19, z) * .7, {'hairI1': ss(1.21, 1.25, z), 'hairI2': 1 - ss(1.21, 1.25, z)})
mane = fur & (z > .95) & (z < 1.25) & (y > .085) & (ax < .2)
for nm, tx in (('hairJ', .075), ('hairK', -.075)): sk.chain(nm, 'neck', [(tx, .10, 1.25), (tx * 1.1, .16, 1.14), (tx * 1.2, .175, 1.03)], stiff=.65, tie='hairK' if nm == 'hairJ' else None)
gl = ss(-.05, .05, x); l2 = 1 - ss(1.10, 1.17, z)
take(mane * .8 * ss(.085, .175, y) * (1 - ss(1.2, 1.25, z)), {'hairJ1': gl * (1 - l2), 'hairJ2': gl * l2, 'hairK1': (1 - gl) * (1 - l2), 'hairK2': (1 - gl) * l2})
for s, sg, a, b in (('L', 1, 'pantsL', 'pantsM'), ('R', -1, 'pantsN', 'pantsO')):
    sh = fur & (x * sg > .2) & (x * sg < .52) & (z > 1.0)
    sk.chain(a, 'upperArm' + s, [(.33 * sg, .045, 1.20), (.37 * sg, .08, 1.25), (.41 * sg, .10, 1.28)], stiff=1.)
    rad = np.hypot(y - .025, z - 1.145); up_ = ss(1.12, 1.19, z + y * .5)
    far = ss(.11, .15, rad); take(sh * .6 * ss(.095, .15, rad) * up_ * ss(.22, .28, ax) * (1 - ss(.46, .53, ax)), {a + '1': 1 - far, a + '2': far})
    fa = fur & (x * sg > .55) & (x * sg < .72) & (z > .9)
    sk.chain(b, 'foreArm' + s, [(.62 * sg, .04, 1.07), (.633 * sg, .045, 1.043), (.645 * sg, .048, 1.02)], stiff=1.)
    far = ss(.10, .135, rad); take(fa * .7 * ss(.075, .13, rad) * (1 - ss(1.09, 1.14, z)) * ss(.55, .60, ax), {b + '1': 1 - far, b + '2': far})

# ---- 8. face ------------------------------------------------------------------------------------------------------------------------------------
fr = (y < -.11) & (z > 1.235) & (z < 1.475) & (ax < .10) & (pink | (mtag > 0) | ((ax < .05) & (z < 1.41) & (z > 1.27))) & ~crown
surf = lambda X_, Z_: float(y[fr & (np.abs(ax - X_) < .008) & (np.abs(z - Z_) < .007)].min())
def fbone(name, X_, Z_, pos=None): sk.bone(name, 'head', pos or (X_, surf(abs(X_), Z_), Z_))
inside = mtag > 0; fp = {}
EX, EZ = .045, 1.3975
sk.bone('face_jaw', 'head', (0, -.075, 1.325)); fp['face_jaw'] = facelib.jaw_weight(co, mtag, fr & ~inside, lipline, HW, 1.262, (-.155, -.10), scale=1.3)
for s, sg in (('L', 1), ('R', -1)):
    on = fr * (x * sg > 0) * ~inside; bell = lambda X_, Z_, rx, rz: np.exp(-((x * sg - X_) / rx) ** 2 - ((z - Z_) / rz) ** 2) * on
    fbone('face_lid' + s, EX * sg, EZ + .009); fp['face_lid' + s] = facelib.lid_weight(co, on.astype(np.float32), sg, EX, EZ + .0075, .015, .024, 1.4)
    fbone('face_brow' + s, EX * sg, 1.42); fp['face_brow' + s] = bell(EX, 1.421, .030, .010) * .9 * (1 - fp['face_lid' + s])
    fbone('face_mouth' + s, .045 * sg, 1.313); fp['face_mouth' + s] = bell(.047, 1.313, .016, .014) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); over = np.maximum(tot, 1); take(np.minimum(tot, 1), {k: v / np.maximum(tot, 1e-6) for k, v in fp.items()}); print('face points', int((tot > .3).sum()))

free = np.ones(n); free[(z > .95) & (ax > .95)] = .35; free[fr] = .18; free[mtag > 0] = 0; free[crown] = 0; free[tv] = .6
o4, v4 = finalize(sk.order, w, n, co, tri, free, rounds=6)
# the headband moves with the head only
hi = sk.order.index('head'); o4[crown] = (hi, 0, 0, 0); v4[crown] = (1, 0, 0, 0)
ar = armature(S, ob, sk, o4, v4, 'Wukong')
V0 = .875; H0 = int(R * V0); HT = R - H0
def squeeze(a):
    f = (np.arange(H0) + .5) / H0 * R - .5; i = np.clip(np.floor(f).astype(int), 0, R - 2); t = np.clip(f - i, 0, 1)[:, None, None].astype(np.float32); return a[i] * (1 - t) + a[i + 1] * t
P_ = load(W, 'pos'); m = (np.abs(P_[..., 2] - .33) < .06) & (np.abs(P_[..., 0]) > .08) & (np.abs(P_[..., 0]) < .3); thigh = base[m]; lum = thigh.sum(1); order_ = np.argsort(lum)
lo, md, hi = [thigh[order_[int(len(order_) * a):int(len(order_) * b)]].mean(0) for a, b in ((.08, .3), (.4, .6), (.72, .94))]
uu, vv = np.meshgrid((np.arange(R) + .5) / R, (np.arange(HT) + .5) / HT); Q = lambda su, sv, o: noise(np.stack([uu * su + np.sin(vv * 23 + uu * 90) * .35, vv * sv, uu * 0 + o], -1).astype(np.float32))
g1, g2, g3 = Q(700, 26, 1), Q(260, 9, 2), Q(50, 4, 3); t = np.clip((.55 * g1 + .30 * g2 + .15 * g3 - .5) * 2.4 + .5, 0, 1)[..., None]
sb = np.where(t < .5, lo + (md - lo) * (t * 2), md + (hi - md) * (t * 2 - 1)).astype(np.float32)
h_ = (.7 * g1 + .3 * g2); gx = np.gradient(h_, axis=1) * 3.0; gy = np.gradient(h_, axis=0) * 1.0
nv = np.stack([-gx, -gy, np.ones_like(gx)], -1); nv /= np.linalg.norm(nv, axis=-1, keepdims=True)
B = np.concatenate([squeeze(base), sb]); N_ = np.concatenate([squeeze(nmap), (nv * .5 + .5).astype(np.float32)])
sr = np.zeros((HT, R, 3), np.float32); sr[..., 0] = .72; RM = np.concatenate([squeeze(rmap), sr]); AO = np.concatenate([squeeze(ao), np.ones((HT, R, 3), np.float32) * .85])
mo = load(W, 'mask_orig'); sm = np.zeros((HT, R, 3), np.float32); sm[..., 1] = 1
M = np.concatenate([squeeze(mo), sm]); M[..., 1] *= .45; write_mask(os.path.join(OUT, 'wukong_mask.png'), M[..., 0], M[..., 1], M[..., 2])
uvd = ob.data.uv_layers[0].data; u_ = get(uvd, 'uv', 2); u_[:, 1] = np.where(u_[:, 1] > 1.5, V0 + (1 - V0) * np.clip(u_[:, 1] - 2, .01, .99), u_[:, 1] * V0); uvd.foreach_set('uv', u_.ravel())
export(S, ob, ar, 'wukong', W, OUT, B, RM, AO, N_)
