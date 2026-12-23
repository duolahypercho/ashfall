# blender -b -P rig_lingyu.py    low.blend + repaired textures -> work/lingyu/rigged.blend and ../lingyu/lingyu.glb
# Cuts the long hair, the pleated skirt, the side ribbons and the sash ends loose, closes what lay under them, builds the fitted trousers on up
# under the skirt, opens the mouth, and weights the shared skeleton with LINGYU's own joints, chains and face bones. Run after fix, mask and strands.
import bpy, bmesh, sys, os, math, json, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'lingyu', ''); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
import riglib as R, facelib
import lib_seiran as K
from seg_lingyu import segment, LEG
ss = R.ss; get = K.get
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['lingyu']; me = ob.data
SHIFT = -.045                                                     # puts the ankles and hips over the origin like the shared skeleton
lab = segment(me, R.load(W, 'base'))
base = R.load(W, 'base_fixed'); srgb = np.clip(base, 0, 1) ** .4545; H, WD = srgb.shape[:2]
def sample(uv): return srgb[np.clip((uv[:, 1] * H).astype(int), 0, H - 1), np.clip((uv[:, 0] * WD).astype(int), 0, WD - 1)]
uvp = json.load(open(W + 'mouth.json'))

# ---- 1. cut loose, close, line, open the mouth ------------------------------------------------------------------------------------------------
# parts: 0 body, 1 long hair, 2 skirt, 4 sash ends, 5 trousers, 6 strands, 8 side ribbons, 9 trousers built on under the skirt
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); part = bm.faces.layers.int.new('part'); bm.faces.layers.int.new('fill'); bm.faces.ensure_lookup_table()      # layers first: adding one later drops face references
for f in bm.faces: f[part] = int(lab[f.index])
def split(a, b, e):
    p = (e.verts[0].co + e.verts[1].co) / 2; s = {a[part], b[part]}
    if 1 in s: return p.z < 1.235               # above this the hair stays one with the shoulders, as modelled: no hole to patch there
    if 8 in s: return p.z < 1.00
    if 4 in s: return p.z < .975
    if s == {2, 5}: return True
    if s == {2, 0}: return p.z < .26
    return False
def decide(own, other, p):
    if own in (1, 4, 8): return None
    if own == 5 and other == 2: return 'fill' if p.z < .53 else None
    return 'fill'
fill, rise = K.cut_loose(bm, part, split, decide)
# the torn rim left on the back where the hair was taken off: rounded along itself
rim = [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0][part] in (0, 2) and all(v.co.y > .03 and .80 < v.co.z < 1.45 and abs(v.co.x) < .14 for v in e.verts)]
nb = {}
for e in rim:
    a_, b_ = e.verts; nb.setdefault(a_, []).append(b_); nb.setdefault(b_, []).append(a_)
for _ in range(24):
    new = {v: v.co * .5 + sum((u.co for u in q), Vector()) / len(q) * .5 for v, q in nb.items() if len(q) == 2}
    for v, c_ in new.items(): v.co = c_
uvl = bm.loops.layers.uv.active; cu = uvp['cloth']; kv = uvp['skirt']; skirt_uv = Vector(((kv[0] + kv[2]) / 2, (kv[1] + kv[3]) / 2)); bv = uvp['blouse']; sv = uvp['sash']; blouse_uv = Vector(((bv[0] + bv[2]) / 2, (bv[1] + bv[3]) / 2)); sash_uv = Vector(((sv[0] + sv[2]) / 2, (sv[1] + sv[3]) / 2)); cloth_uv = Vector(((cu[0] + cu[2]) / 2, (cu[1] + cu[3]) / 2))
# the trousers go on up each leg under the skirt: a clean tube per thigh, its lower end inside the trouser leg
hip, knee = Vector(LEG[0]), Vector(LEG[1]); SEG = 24
tf = [f for f in bm.faces if f[part] == 5 and max(v.co.z for v in f.verts) > .565]
bmesh.ops.bisect_plane(bm, geom=list({v for f in tf for v in f.verts}) + list({e for f in tf for e in f.edges}) + tf, plane_co=(0, 0, .565), plane_no=(0, 0, 1))
bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[part] == 5 and f.calc_center_median().z > .565], context='FACES')
def axis_at(h, sg):
    t = min(1.0, max(0.0, (hip.z - h) / (hip.z - knee.z))); a_ = hip.lerp(knee, t); return a_.x * sg, a_.y
def width(sg, hm=.543):                                                    # the trouser leg where the tube takes over, per direction around it
    ax_, ay_ = axis_at(hm, sg); ring_ = [None] * SEG
    for q in range(SEG):
        d = (math.cos(q * 2 * math.pi / SEG), math.sin(q * 2 * math.pi / SEG)); rs = []
        for v in bm.verts:
            if hm - .023 < v.co.z < hm + .023 and v.co.x * sg > 0:
                px, py = v.co.x - ax_, v.co.y - ay_; r_ = math.hypot(px, py)
                if .02 < r_ < .068 and (px * d[0] + py * d[1]) / r_ > .955: rs.append(r_)
        ring_[q] = max(rs) if rs else .055
    return [(ring_[q - 1] + 2 * ring_[q] + ring_[(q + 1) % SEG]) / 4 for q in range(SEG)]
RINGS = [(.515, 0), (.55, 0), (.58, .10), (.61, .40), (.68, .75), (.74, .90), (.80, 1), (.855, 1), (.90, 1), (.94, 1), (.962, 1)]
TOPR = {.80: .073, .855: .076, .90: .077, .94: .070, .962: .045}
for sg in (1, -1):
    rows = []; low0 = width(sg); inside = {h: width(sg, h) for h, _ in RINGS if h < .53}
    for h, t_ in RINGS:
        low = inside.get(h, low0)
        ax_, ay_ = axis_at(h, sg); rad_t = TOPR.get(h, .066 + (.073 - .066) * min(1, max(0, (h - .61) / .19)))
        rad = [(low[q] * (.965 if h >= .53 else .86)) * (1 - t_) + rad_t * t_ for q in range(SEG)]
        rows.append([bm.verts.new((ax_ + rad[q] * math.cos(q * 2 * math.pi / SEG), ay_ + rad[q] * math.sin(q * 2 * math.pi / SEG), h)) for q in range(SEG)])
    top = bm.verts.new((hip.x * sg, hip.y, .972))
    faces = [(rows[i][q], rows[i][(q + 1) % SEG], rows[i + 1][(q + 1) % SEG], rows[i + 1][q]) for i in range(len(rows) - 1) for q in range(SEG)] + [(rows[-1][q], rows[-1][(q + 1) % SEG], top) for q in range(SEG)]
    for vs in faces:
        g = bm.faces.new(vs); g[part] = 9; g.smooth = True
        for l in g.loops: l[uvl].uv = cloth_uv + Vector(((l.vert.co.x - sg * .09) * .02, (l.vert.co.z - .75) * .01))
K.close(bm, part, [e for e in fill if e.is_valid], paint=lambda own, p: cloth_uv if own == 5 else (sash_uv if 1.04 < p.z < 1.095 else skirt_uv if p.z < 1.0 else blouse_uv) if own in (0, 2) and .8 < p.z < 1.47 and p.y > .02 else None)
out_ = lambda f: f.normal.x * f.calc_center_median().x + f.normal.y * (f.calc_center_median().y - .04) > 0
K.line(bm, part, [f for f in bm.faces if f[part] == 4], .003)
# where the hair tips lay on the back, the fill is laid flush into the surface around it
fl = bm.faces.layers.int['fill']
inner_ = [v for v in bm.verts if v.link_faces and all(f[fl] == 1 and f[part] in (0, 2) for f in v.link_faces) and .84 < v.co.z < 1.03 and v.co.y > .03 and abs(v.co.x) < .15]
if inner_:
    q_ = np.array([v.co for v in inner_]); lo, hi = q_.min(0) - .035, q_.max(0) + .035
    ref = np.array([v.co for v in bm.verts if lo[0] < v.co.x < hi[0] and lo[2] < v.co.z < hi[2] and v.co.y > .05 and v.link_faces and all(f[fl] == 0 and f[part] in (0, 2) for f in v.link_faces)])
    A = lambda p: np.stack([np.ones(len(p)), p[:, 0], p[:, 2], p[:, 0] ** 2, p[:, 2] ** 2, p[:, 0] * p[:, 2]], 1)
    keep = np.ones(len(ref), bool)
    for _ in range(4):                                            # the outer skin only, not what lies behind it
        co_ = np.linalg.lstsq(A(ref[keep]), ref[keep, 1], rcond=None)[0]; res = ref[:, 1] - A(ref) @ co_; keep = res > -.006
    for v, y_ in zip(inner_, A(q_) @ co_): v.co.y = float(y_) - .001
    print('tip patch verts', len(inner_), 'fitted to', int(keep.sum()))
    mid_ = (q_.min(0) + q_.max(0)) / 2; half = (q_.max(0) - q_.min(0)) / 2 + .022; NR, NA = 7, 32
    def at_(r, k):
        a_ = k * 2 * math.pi / NA; p = np.array([[mid_[0] + half[0] * r * math.cos(a_), 0, mid_[2] + half[2] * r * math.sin(a_)]])
        return (p[0, 0], float((A(p) @ co_)[0]) + (.003 if r < .85 else .003 - (r - .85) * .02), p[0, 2])
    rows = [[bm.verts.new(at_(i / NR, k)) for k in range(NA)] for i in range(1, NR + 1)]; c0 = bm.verts.new(at_(0, 0))
    quads = [(c0, rows[0][k], rows[0][(k + 1) % NA]) for k in range(NA)] + [(rows[i][k], rows[i + 1][k], rows[i + 1][(k + 1) % NA], rows[i][(k + 1) % NA]) for i in range(NR - 1) for k in range(NA)]
    for vs in quads:
        g = bm.faces.new(vs); g[part] = 2; g.smooth = True; g.normal_update()
        if g.normal.y < 0: g.normal_flip()
        for l in g.loops: l[uvl].uv = skirt_uv + Vector(((l.vert.co.x - mid_[0]) * .02, (l.vert.co.z - mid_[2]) * .02))
painted = 0
for f in bm.faces:
    c_ = f.calc_center_median()
    if f[part] in (0, 2) and f[fl] == 0 and .86 < c_.z < 1.0 and c_.y > .05 and abs(c_.x) < .15:
        q_ = sample(np.array([l[uvl].uv for l in f.loops] + [sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / len(f.loops)]))
        if q_.max(1).min() < .62 and not (q_[:, 1] > q_[:, 0] * 1.08).all():
            for l in f.loops: l[uvl].uv = skirt_uv + Vector((l.vert.co.x * .01, (l.vert.co.z - .93) * .01))
            painted += 1
print('dark faces repainted', painted)
# the rim of a pleat turns right round: each side keeps its own normal
sharp = 0
for e in bm.edges:
    if len(e.link_faces) == 2 and all(f[part] in (2, 4, 8) for f in e.link_faces) and e.calc_face_angle(0) > .9: e.smooth = False; sharp += 1
print('sharp edges', sharp)
bm.normal_update()
MZ, HW = 1.490, .0242; lipline = lambda q: MZ + 0 * q; facelib.cut_mouth(bm, lipline, HW, -.015, uvp, scale=.95)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()

n = len(me.vertices); co = get(me.vertices, 'co', 3); nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2)
prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt); flg = np.empty(nf, np.int32); me.attributes['fill'].data.foreach_get('value', flg); np.save(W + 'tmp/fill.npy', flg); mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); vp = np.zeros(n, np.int32)
for k in (0, 9, 5, 2, 4, 8, 6, 1): vp[tri[prt == k].ravel()] = k
np.save(W + 'tmp/prt.npy', prt); c[mtag > 0] = (.5, .3, .25)
x, y, z = co.T; ax = np.abs(x); r_, g_, b_ = c.T; mx = c.max(1); print('vertices', n, 'triangles', nf)

# ---- 2. joints (Blender axes, metres, the model as it stands before SHIFT) ---------------------------------------------------------------------
sk = R.Skel(BONES)
for q in (('hips', 0, .042, .935), ('spine', 0, .042, 1.040), ('chest', 0, .045, 1.170), ('neck', 0, .056, 1.400), ('head', 0, .040, 1.470),
          ('clavicle', .030, .055, 1.355), ('upperArm', .158, .064, 1.350), ('foreArm', .410, .066, 1.349), ('hand', .665, .062, 1.351),
          ('index1', .752, .047, 1.350), ('index2', .786, .047, 1.350), ('index3', .812, .047, 1.350), ('middle1', .755, .064, 1.351), ('middle2', .793, .064, 1.351), ('middle3', .822, .064, 1.350),
          ('ring1', .755, .081, 1.350), ('ring2', .789, .081, 1.350), ('ring3', .814, .081, 1.349), ('pinky1', .750, .095, 1.349), ('pinky2', .773, .095, 1.349), ('pinky3', .793, .095, 1.349),
          ('fingersA', .754, .068, 1.350), ('fingersB', .790, .068, 1.350), ('thumb', .700, .030, 1.343), ('thumb1', .687, .032, 1.343), ('thumb2', .716, .024, 1.340), ('thumb3', .740, .017, 1.339), ('weapon', .730, .055, 1.330),
          ('thigh', .085, .040, .920), ('shin', .095, .046, .500), ('foot', .110, .056, .090), ('toe', .122, -.055, .028)): sk.put(*q)
tips = dict(index=(.834, .047, 1.349), middle=(.844, .064, 1.349), ring=(.833, .081, 1.348), pinky=(.809, .095, 1.348), thumb=(.761, .008, 1.338))

# chains ----------------------------------------------------------------------------------------------------------------------------------------
def column(q, hs, win=.04, x0=None, pct=50):
    """Joints down a hanging part: the middle of its points at each height."""
    pts = []
    for h in hs:
        m = q & (np.abs(z - h) < win)
        if m.sum() < 8: m = q & (np.abs(z - h) < win * 2.5)
        if m.sum() < 4: pts.append((pts[-1][0], pts[-1][1], h)); continue
        pts.append((float(np.median(x[m])) if x0 is None else x0, float(np.percentile(y[m], pct)), h))
    return pts
# long hair: five masses side by side, tied to each other, lying on the back and sliding over it (braid: it keeps out of the back and chest)
hairv = vp == 1; HS = [1.545, 1.43, 1.31, 1.19, 1.07, .955]; hairs = []
for i, cx in enumerate((-.085, -.043, 0.0, .043, .085)):
    nm = 'braidHair' + 'ABCDE'[i]; pts = []
    for h in HS:
        m = hairv & (np.abs(z - h) < .05) & (np.abs(x - cx) < .035)
        if m.sum() < 10: m = hairv & (np.abs(z - h) < .09) & (np.abs(x - cx) < .07)
        pts.append((cx * (.75 if h > 1.48 else 1), float(np.median(y[m])) if m.sum() > 3 else pts[-1][1], h))
    hairs.append((nm, pts))
for i, (nm, pts) in enumerate(hairs): sk.chain(nm, 'head', pts, stiff=.45, tie=hairs[i + 1][0] if i < 4 else None)
strands = []
for s_, sg in (('L', 1), ('R', -1)):
    nm = 'hairStrand' + s_; pts = [(.066 * sg, -.022, 1.545), (.076 * sg, -.030, 1.495), (.074 * sg, -.026, 1.445)]; sk.chain(nm, 'head', pts, stiff=.5); strands.append((nm, pts, sg))
# pleated skirt: twelve panels, five bones each; open at the front and slit at the back
CY = .040; skirtv = vp == 2; phi = np.arctan2(x, -(y - CY)); ANG = np.radians([-164, -134, -104, -74, -45, -17, 17, 45, 74, 104, 134, 164])
SH = [.945, .80, .65, .50, .35, .19]; skirt = []
for i, a in enumerate(ANG):
    pts = []
    for h in SH:
        near = np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi) < .17; m = skirtv & near & (np.abs(z - max(h, .21)) < .025)
        if m.sum() < 6: m = skirtv & near & (np.abs(z - h) < .08)
        rad = float(np.percentile(np.hypot(x[m], y[m] - CY), 70)) if m.sum() > 3 else math.hypot(pts[-1][0], pts[-1][1] - CY)
        pts.append((math.sin(a) * rad, CY - math.cos(a) * rad, h))
    skirt.append(('cloth' + 'ABCDEFGHIJKL'[i], pts))
for i, (nm, pts) in enumerate(skirt): sk.chain(nm, 'hips', pts, stiff=.36, tie=None if i in (5, 11) else skirt[i + 1][0])
# the two long ribbons at the sides and the two ends of the front sash
ribbons = []
for s_, sg in (('L', 1), ('R', -1)):
    nm = 'ribbon' + s_; pts = column((vp == 8) & (x * sg > 0), [1.02, .885, .75, .615, .48, .345, .21]); sk.chain(nm, 'hips', pts, stiff=.34); ribbons.append((nm, pts, sg))
sashes = []
for s_, sg in (('L', 1), ('R', -1)):
    nm = 'ribbonSash' + s_; pts = column((vp == 4) & (x * sg > -.004), [.985, .915, .845, .775], x0=.016 * sg, pct=30); sk.chain(nm, 'hips', pts, stiff=.45); sashes.append((nm, pts, sg))
print('chains built; bones', len(sk.order))

# ---- 3. weights ---------------------------------------------------------------------------------------------------------------------------------
w = K.Weights(n)
K.body_weights(co, sk.J, tips, w.add, n)
under = ss(1.27, 1.45, z); w.take(hairv.astype(np.float32), {'head': under, 'chest': 1 - under}); K.hang(w, co, hairs, hairv * (1 - ss(1.13, 1.27, z)), sigma=.02)
strandv = vp == 6; w.take(strandv.astype(np.float32), {'head': 1})
for nm, pts, sg in strands: K.hang(w, co, [(nm, pts)], strandv * (x * sg > 0) * (1 - ss(1.49, 1.55, z)), sigma=.02)
w.take(skirtv.astype(np.float32), {'hips': 1}); K.ring(w, co, skirt, ANG, (0, CY), skirtv * (1 - ss(.85, .945, z)), gap={5: .80, 11: .76})
for nm, pts, sg in ribbons:
    m = (vp == 8) & (x * sg > 0); w.take(m.astype(np.float32), {'hips': 1}); K.hang(w, co, [(nm, pts)], m * (1 - ss(.93, 1.03, z)))
m = vp == 4; w.take(m.astype(np.float32), {'hips': 1}); K.hang(w, co, [(a, b) for a, b, _ in sashes], m * (1 - ss(.93, .99, z)), sigma=.008)

# ---- 4. face ------------------------------------------------------------------------------------------------------------------------------------
inside = mtag > 0
fr = (ax < .066) & (y < -.008) & (z > 1.44) & (z < 1.60) & (vp == 0)
skinf = fr & ~((mx < .45) & ((ax > .048) | (z > 1.578))) & ~((ax > .036) & (mx < .66) & (z < 1.53)) & ~inside
def bell(cx, cz, rx, rz, side): return np.exp(-(((x * side - cx) / rx) ** 2 + ((z - cz) / rz) ** 2) ** 2) * skinf
fp = {}; sk.bone('face_jaw', 'head', (0, .010, 1.510))
fp['face_jaw'] = facelib.jaw_weight(co, mtag, skinf, lipline, HW, 1.452, (-.012, .020), scale=.95)
for s_, sg in (('L', 1), ('R', -1)):
    sk.bone('face_lid' + s_, 'head', (.031 * sg, -.030, 1.552)); fp['face_lid' + s_] = facelib.lid_weight(co, skinf * (1 - (mx < .55) * ss(1.5585, 1.560, z)), sg, .031, 1.5515, .011, .0185, scale=1.05)
    sk.bone('face_brow' + s_, 'head', (.027 * sg, -.040, 1.566)); fp['face_brow' + s_] = bell(.029, 1.5662, .022, .0055, sg) * .9 * (1 - fp['face_lid' + s_])
    sk.bone('face_mouth' + s_, 'head', (.0242 * sg, -.030, MZ)); fp['face_mouth' + s_] = bell(.0245, MZ, .0085, .0075, sg) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); w.take(np.minimum(tot, 1).astype(np.float32), {k_: v / np.maximum(tot, 1e-6) for k_, v in fp.items()}); print('face points', int((tot > .3).sum()))

# ---- 5. smooth, four strongest, skeleton, files -----------------------------------------------------------------------------------------------
co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
for b in sk.J: sk.J[b] = sk.J[b] + Vector((0, SHIFT, 0))
for b in sk.J:
    if b == 'root' or b.startswith('prop'): sk.J[b] = Vector((0, 0, 0))
free_ = 1 - .85 * ((z > 1.25) & (ax > .73)) - .85 * fr - .5 * ((vp == 8) | (vp == 4)); free_ = np.clip(free_, 0, 1); free_[mtag > 0] = 0
# The pleat rims are side walls a few millimetres wide, cut into teeth by the reduction: with their own normals they shade as ragged dark dashes.
# The whole skirt therefore takes the normals of a smooth surface (the pleats' broad folds stay, the teeth are gone; the normal map keeps the embroidery).
me.update(); nv = len(me.vertices)
vn = get(me.vertex_normals, 'vector', 3).astype(np.float64); P_ = co.astype(np.float64)
rad = np.stack([P_[:, 0], P_[:, 1] - (CY + SHIFT), np.zeros(nv)], 1); rad /= np.maximum(np.linalg.norm(rad, axis=1, keepdims=True), 1e-6); rad[:, 2] = .18; rad /= np.linalg.norm(rad, axis=1, keepdims=True)
fcen = get(me.polygons, 'center', 3); sel = (prt == 2) | (np.isin(prt, (0, 2)) & (fcen[:, 2] > .84) & (fcen[:, 2] < 1.01) & (fcen[:, 1] > .05 + SHIFT) & (np.abs(fcen[:, 0]) < .16)); ed = np.unique(np.sort(np.concatenate([tri[sel][:, [0, 1]], tri[sel][:, [1, 2]], tri[sel][:, [2, 0]]]), 1), axis=0)
weld = np.unique(np.round(P_ / .0022).astype(np.int64), axis=0, return_inverse=True)[1].ravel()           # both sides of a rim count as one place
ns = vn * np.where((vn * rad).sum(1, keepdims=True) < -.3, -1.0, 1.0)
a_, b_ = weld[ed[:, 0]], weld[ed[:, 1]]; nw = weld.max() + 1
acc = np.zeros((nw, 3)); np.add.at(acc, weld[np.unique(tri[sel])], ns[np.unique(tri[sel])])
for _ in range(24):
    q = acc.copy(); np.add.at(q, a_, acc[b_]); np.add.at(q, b_, acc[a_]); acc = q / np.maximum(np.linalg.norm(q, axis=1, keepdims=True), 1e-9)
smooth = acc[weld] * .55 + rad * .45; smooth /= np.maximum(np.linalg.norm(smooth, axis=1, keepdims=True), 1e-9)
ln = get(me.corner_normals, 'vector', 3).astype(np.float64); fnr = get(me.polygons, 'normal', 3).astype(np.float64); li = tri.ravel()
want = smooth[li]; side = np.where(((np.repeat(fnr, 3, 0) * rad[li]).sum(1) < -.6) & np.repeat(prt == 2, 3) & (P_[li, 2] < .84), -1.0, 1.0)            # the hidden inner side keeps facing in
m_ = np.repeat(sel, 3); ln[m_] = want[m_] * side[m_, None]
me.normals_split_custom_set(ln.tolist()); me.update(); print('skirt normals set', int(m_.sum()))
o4, v4 = R.finalize(sk.order, w, n, co, tri, free=free_, rounds=5)
ar = R.armature(S, ob, sk, o4, v4, 'Lingyu')
me.attributes.remove(me.attributes['fill']); R.export(S, ob, ar, 'lingyu', W.rstrip('/'), os.path.join(here, '..', 'lingyu'), base, R.load(W, 'rm_fixed'), R.load(W, 'ao_fixed'), R.load(W, 'normal_fixed'))
