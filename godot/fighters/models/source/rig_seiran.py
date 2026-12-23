# blender -b -P rig_seiran.py    low.blend + repaired textures -> work/seiran/rigged.blend and ../seiran/seiran.glb
# Cuts the ponytail, the leaf skirt, the shoulder cape and the sash end loose, lines the sheets, closes what lay under them, opens the mouth,
# builds the shared skeleton with SEIRAN's own joints plus chains and face bones, and weights it. Run after fix, mask and strands.
import bpy, bmesh, sys, os, math, json, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'seiran', ''); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
import riglib as R, facelib
import lib_seiran as K
from seg_seiran import segment
ss = R.ss; get = K.get
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); S = bpy.context.scene; ob = bpy.data.objects['seiran']; me = ob.data
SHIFT = -.05                                                      # puts the ankles and hips over the origin like the shared skeleton
base0 = R.load(W, 'base'); lab = segment(me, base0)
base = R.load(W, 'base_fixed'); srgb = np.clip(base, 0, 1) ** .4545; H, WD = srgb.shape[:2]
def sample(uv): return srgb[np.clip((uv[:, 1] * H).astype(int), 0, H - 1), np.clip((uv[:, 0] * WD).astype(int), 0, WD - 1)]

# ---- 1. cut loose, close, line, open the mouth ------------------------------------------------------------------------------------------------
# parts: 0 body, 1 ponytail, 2 leaf skirt, 3 cape, 4 sash end, 5 trousers, 6 front strands, 7 earrings, 9 trouser top under the skirt
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); part = bm.faces.layers.int.new('part'); bm.faces.layers.int.new('fill'); bm.faces.ensure_lookup_table()      # layers first: adding one later drops face references
for f in bm.faces: f[part] = int(lab[f.index])
def split(a, b, e):
    p = (e.verts[0].co + e.verts[1].co) / 2; s = {a[part], b[part]}
    if 1 in s: return p.z < 1.56 or p.y > .19
    if 4 in s: return p.z < .935
    if s == {2, 5} or s == {2, 0}: return p.z < .955
    if s == {3, 0}: return p.z < 1.35 and abs(p.x) < .29
    if 6 in s: return p.z < 1.485
    if 7 in s: return p.z < 1.446
    return False
def decide(own, other, p):
    if own in (1, 4): return None
    if own in (2, 3) and other in (0, 5): return None
    if own in (0, 5) and other == 2: return 'rise' if p.z < .955 else 'fill'
    return 'fill'
fill, rise = K.cut_loose(bm, part, split, decide)
sheets = [f for f in bm.faces if f[part] in (2, 3, 4)]
# the trousers go on up under the skirt to the belt
uvl = bm.loops.layers.uv.active; up = {}
def lift(v, k):
    if (v, k) not in up:
        p = v.co; y0 = .03; r = math.hypot(p.x / .14, (p.y - y0) / .095) or 1; t = k / 3; z = p.z + max(0, .975 - p.z) * t; s = 1 + (min(1, .97 / r) - 1) * min(1, t * 1.6)
        up[(v, k)] = bm.verts.new((p.x * s, y0 + (p.y - y0) * s, z)) if k else v
    return up[(v, k)]
uvp = json.load(open(W + 'mouth.json')); cu = uvp['cloth']; cloth_uv = Vector(((cu[0] + cu[2]) / 2, (cu[1] + cu[3]) / 2))
quads = []
for e in rise:
    lp = e.link_loops[0]; a, b = lp.vert, lp.link_loop_next.vert; ua, ub = lp[uvl].uv.copy(), lp.link_loop_next[uvl].uv.copy()
    for k in range(3):
        q = [lift(b, k), lift(a, k), lift(a, k + 1), lift(b, k + 1)]
        try: g = bm.faces.new(q)
        except ValueError: continue
        g[part] = 9; g.smooth = True
        for l, u in zip(g.loops, (ub, ua, ua, ub)): l[uvl].uv = cloth_uv + (u - ua) * .02
K.close(bm, part, [e for e in fill if e.is_valid])
K.line(bm, part, [f for f in sheets if f.is_valid and f[part] == 2], .006)
K.line(bm, part, [f for f in sheets if f.is_valid and f[part] == 3], .004)
K.line(bm, part, [f for f in sheets if f.is_valid and f[part] == 4], .003)
bm.normal_update()
MZ, HW = 1.4418, .0196; lipline = lambda q: MZ + 0 * q; facelib.cut_mouth(bm, lipline, HW, -.02, uvp, scale=.82)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()

n = len(me.vertices); co = get(me.vertices, 'co', 3); nf = len(me.polygons); tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2)
prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt); flg = np.empty(nf, np.int32); me.attributes['fill'].data.foreach_get('value', flg); np.save(W + 'tmp/fill.npy', flg); mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); vp = np.zeros(n, np.int32)
for k in (0, 9, 5, 2, 3, 4, 6, 7, 1): vp[tri[prt == k].ravel()] = k
np.save(W + "tmp/prt.npy", prt)
c[mtag > 0] = (.5, .3, .25)
x, y, z = co.T; ax = np.abs(x); r_, g_, b_ = c.T; mx = c.max(1); print('vertices', n, 'triangles', nf)

# the baggy trousers under the skirt are wider than the leg the skirt is pushed away from: draw them in where nobody sees them
under = ((vp == 5) | (vp == 9) | ((vp == 0) & (c[:, 0] > .45))) & (z > .55) & (z < .93)
for sg in (1, -1):
    t = np.clip((.90 - z) / (.90 - .485), 0, 1); axc = np.stack([sg * (.092 + .040 * t), .038 + .010 * t], 1); d = co[:, :2] - axc; rad = np.linalg.norm(d, axis=1)
    m = under & (x * sg > 0); pull = ss(.56, .70, z) * np.maximum(0, rad - .082) * .92; k = 1 - pull / np.maximum(rad, 1e-4)
    co[m, :2] = (axc + d * k[:, None])[m]
x, y, z = co.T; ax = np.abs(x)

# ---- 2. joints (Blender axes, metres, the model as it stands before SHIFT) ---------------------------------------------------------------------
sk = R.Skel(BONES)
for q in (('hips', 0, .040, .915), ('spine', 0, .034, 1.015), ('chest', 0, .032, 1.135), ('neck', 0, .052, 1.335), ('head', 0, .030, 1.418),
          ('clavicle', .030, .048, 1.305), ('upperArm', .160, .063, 1.300), ('foreArm', .388, .072, 1.298), ('hand', .612, .062, 1.299),
          ('index1', .686, .044, 1.301), ('index2', .728, .042, 1.301), ('index3', .759, .042, 1.300), ('middle1', .692, .064, 1.302), ('middle2', .735, .064, 1.302), ('middle3', .767, .064, 1.301),
          ('ring1', .690, .083, 1.301), ('ring2', .729, .084, 1.301), ('ring3', .759, .085, 1.300), ('pinky1', .686, .099, 1.299), ('pinky2', .721, .100, 1.299), ('pinky3', .745, .100, 1.299),
          ('fingersA', .690, .070, 1.301), ('fingersB', .730, .070, 1.301), ('thumb', .650, .032, 1.292), ('thumb1', .638, .040, 1.292), ('thumb2', .664, .022, 1.290), ('thumb3', .689, .019, 1.289), ('weapon', .672, .055, 1.278),
          ('thigh', .092, .038, .900), ('shin', .132, .048, .485), ('foot', .172, .062, .090), ('toe', .188, -.060, .028)): sk.put(*q)
tips = dict(index=(.784, .042, 1.300), middle=(.792, .064, 1.301), ring=(.783, .085, 1.300), pinky=(.763, .100, 1.299), thumb=(.710, .008, 1.288))

# chains ----------------------------------------------------------------------------------------------------------------------------------------
def med(q, f=(50, 50, 50)): return tuple(float(np.percentile(co[q, i], f[i])) for i in range(3))
# ponytail: six masses side by side, outer ones and inner ones at different depths, tied so it keeps its volume
pony = vp == 1; HS = [1.60, 1.47, 1.34, 1.21, 1.09, .975]
COLS_ = [('braidA', -.140, 50), ('braidB', -.085, 22), ('braidC', -.040, 82), ('braidD', .040, 82), ('braidE', .085, 22), ('braidF', .130, 50)]
pt = {}
for nm, cx, yq in COLS_:
    pts = [(cx * .30, .170 + (yq - 50) * .0006, 1.665)]
    for h in HS:
        q = pony & (np.abs(z - h) < .05) & (np.abs(x - cx) < .06)
        if q.sum() < 30: q = pony & (np.abs(z - h) < .07) & (np.abs(x - cx) < .12)
        if q.sum() < 30: pts.append((pts[-1][0], pts[-1][1], h)); continue
        w_ = .75 if h > 1.55 else 1.0; pts.append((cx * .45 if h > 1.55 else float(np.clip(np.median(x[q]), cx - .035, cx + .035)), float(np.percentile(y[q], yq)) * w_ + pts[-1][1] * (1 - w_), h))
    pt[nm] = pts
order_ = [c_[0] for c_ in COLS_]
for i, nm in enumerate(order_): sk.chain(nm, 'head', pt[nm], stiff=.45, tie=order_[i + 1] if i + 1 < len(order_) else None)
# loose strands before the ears
strands = []
for s_, sg in (('L', 1), ('R', -1)):
    nm = 'hairStrand' + s_; pts = [(.070 * sg, -.026, 1.515), (.082 * sg, -.046, 1.465), (.084 * sg, -.044, 1.405)]; sk.chain(nm, 'head', pts, stiff=.45); strands.append((nm, pts, sg))
    nm = 'hairEar' + s_; sk.chain(nm, 'head', [(.0625 * sg, .050, 1.458), (.0625 * sg, .050, 1.418)], stiff=.15)
# cape: a panel behind, a flap over each arm pit (a sheet), the two front lapels
cape = vp == 3
def path(q0, hs, cx=None):
    pts = []
    for h in hs:
        q = q0 & (np.abs(z - h) < .03)
        pts.append((float(np.median(x[q])) if cx is None else cx, float(np.percentile(y[q], 60)), h) if q.sum() > 8 else (pts[-1][0], pts[-1][1], h))
    return pts
backq = cape & (y > .06) & (ax < .17)
capeR = path(cape & (x < -.14) & (y > .035), [1.315, 1.235, 1.155]); capeB = path(backq, [1.345, 1.245, 1.145], 0.0); capeL = path(cape & (x > .14) & (y > .035), [1.315, 1.235, 1.155])
sk.chain('clothCapeA', 'clavicleR', capeR, stiff=.82, tie='clothCapeB'); sk.chain('clothCapeB', 'chest', capeB, stiff=.7, tie='clothCapeC'); sk.chain('clothCapeC', 'clavicleL', capeL, stiff=.82)
fronts = []
for s_, sg in (('l', 1), ('r', -1)):
    nm = 'clothFront_' + s_; pts = [(.070 * sg, -.018, 1.355), (.165 * sg, -.035, 1.305)]; sk.chain(nm, 'chest', pts, stiff=.9); fronts.append((nm, pts))
# leaf skirt: eight panels, open between D and E at the front
CY = .035
ANG = np.radians([-157, -113, -68, -24, 24, 68, 113, 157]); phi = np.arctan2(x, -(y - CY)); skirt_v = vp == 2
skirt = []
for i, a in enumerate(ANG):
    pts = []
    for h in (.950, .855, .755, .645):
        near = np.abs((phi - a + np.pi) % (2 * np.pi) - np.pi) < .24
        q = skirt_v & near & (np.abs(z - max(h, .69)) < .025)
        if q.sum() < 6: q = skirt_v & near & (np.abs(z - h) < .08)
        rad = np.percentile(np.hypot(x[q], y[q] - CY), 80) if q.sum() > 3 else math.hypot(pts[-1][0], pts[-1][1] - CY)
        pts.append((float(math.sin(a) * rad), float(CY - math.cos(a) * rad), h))
    nm = 'cloth' + 'ABCDEFGH'[i]; skirt.append((nm, pts))
    sk.chain(nm, 'hips', pts, stiff=.36, tie=None if i == 3 else 'cloth' + 'ABCDEFGH'[(i + 1) % 8])
# sash end on her left hip
sash = vp == 4
spts = [(float(np.median(x[q])), float(np.median(y[q])), h) for h, q in ((h, sash & (np.abs(z - h) < .03)) for h in (.925, .865, .805, .755))]
sk.chain('ribbonSash', 'hips', spts, stiff=.45)
# billow of the trouser legs above the gathered cuff
pants = []
for s_, sg in (('L', 1), ('R', -1)):
    ctr = np.array([.150 * sg, .062])
    for nm, d in (('pantsF', (0, -1)), ('pantsO', (sg, 0)), ('pantsB', (0, 1))):
        pts = [(ctr[0] + d[0] * .055, ctr[1] + d[1] * .055, .50), (ctr[0] + d[0] * .095, ctr[1] + d[1] * .095, .30)]; sk.chain(nm + s_, 'shin' + s_, pts, stiff=.4)
print('chains built; bones', len(sk.order))

# ---- 3. weights ---------------------------------------------------------------------------------------------------------------------------------
w = K.Weights(n)
K.body_weights(co, sk.J, tips, w.add, n)
# arm rings are solid metal
copper = (r_ > g_ * 1.33) & (ax > .28) & (ax < .345) & (z > 1.2)
for s_, sg in (('L', 1), ('R', -1)): w.take((copper & (x * sg > 0)).astype(np.float32), {'upperArm' + s_: 1})
# the cape rides the shoulders, it does not wrap round the upper arm
for s_, sg in (('L', 1), ('R', -1)):
    m = cape & (x * sg > 0); q = w.get('upperArm' + s_, np.zeros(n)); move = q * m * .75; w['upperArm' + s_] = q - move; w.add('clavicle' + s_, move * .7); w.add('chest', move * .3)
# ponytail: the tie and the curls above it stay with the head
free = ss(0, 1, (1.665 - z) / .15) * ss(.155, .195, y + np.clip(1.45 - z, 0, 1))
w.take(pony.astype(np.float32), {'head': 1}); K.hang(w, co, [(k_, pt[k_]) for k_ in order_], pony * free, sigma=.042)
strandv = vp == 6; w.take(strandv.astype(np.float32), {'head': 1})
for nm, pts, sg in strands: K.hang(w, co, [(nm, pts)], strandv * (x * sg > 0) * ss(1.528, 1.455, z) if False else strandv * (x * sg > 0) * (1 - ss(1.455, 1.528, z)), sigma=.02)
earv = vp == 7
for s_, sg in (('L', 1), ('R', -1)):
    m = earv & (x * sg > 0); w.take(m.astype(np.float32), {'head': 1}); a_ = m * (1 - ss(1.448, 1.462, z)); w.take(a_.astype(np.float32), {'hairEar' + s_ + '1': 1})
K.hang(w, co, [('clothCapeA', capeR), ('clothCapeB', capeB), ('clothCapeC', capeL)], cape * (y > .015) * (1 - ss(1.25, 1.345, z)) * .9, sigma=.04)
K.hang(w, co, fronts, cape * (y <= .015) * ss(.085, .15, ax) * (1 - ss(1.34, 1.375, z)) * .7, sigma=.03)
w.take(skirt_v.astype(np.float32), {'hips': 1})
K.ring(w, co, skirt, ANG, (0, CY), skirt_v * (1 - ss(.905, .965, z)), gap=3)
w.take(sash.astype(np.float32), {'hips': 1}); K.hang(w, co, [('ribbonSash', spts)], sash * (1 - ss(.89, .945, z)), sigma=.05)
legcloth = ((vp == 0) | (vp == 5)) & (z > .22) & (z < .64) & (r_ > .45)
for s_, sg in (('L', 1), ('R', -1)):
    d = np.stack([x - .150 * sg, y - .062], 1); d /= np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-4)
    g = {nm + s_: np.clip(d @ np.array(v_), 0, 1) ** 2 for nm, v_ in (('pantsF', (0, -1)), ('pantsO', (sg, 0)), ('pantsB', (0, 1)))}; tot = sum(g.values()) + 1e-6
    amt = legcloth * (x * sg > 0) * .5 * ss(.23, .33, z) * (1 - ss(.46, .63, z)) * np.clip(tot, 0, 1)
    w.take(amt.astype(np.float32), {k_ + '1': v / tot for k_, v in g.items()})

# ---- 4. face ------------------------------------------------------------------------------------------------------------------------------------
inside = mtag > 0; hairish = (g_ >= r_ * .97) & (mx < .7)
fr = (ax < .07) & (y < .0) & (z > 1.385) & (z < 1.54) & (vp == 0)
skinf = fr & ~(hairish & ((z > 1.522) | (ax > .05))) & ~inside
def bell(cx, cz, rx, rz, side): return np.exp(-(((x * side - cx) / rx) ** 2 + ((z - cz) / rz) ** 2) ** 2) * skinf
def fbone(nm, cx, cz, at): sk.bone(nm, 'head', at)
fp = {}; sk.bone('face_jaw', 'head', (0, .005, 1.460))
fp['face_jaw'] = facelib.jaw_weight(co, mtag, skinf, lipline, HW, 1.402, (-.020, .012), scale=.82)
for s_, sg in (('L', 1), ('R', -1)):
    sk.bone('face_lid' + s_, 'head', (.032 * sg, -.040, 1.5003)); fp['face_lid' + s_] = facelib.lid_weight(co, skinf * (1 - (mx < .42) * ss(1.5045, 1.506, z)), sg, .032, 1.4978, .0085, .019, scale=1.05)
    sk.bone('face_brow' + s_, 'head', (.029 * sg, -.050, 1.5125)); fp['face_brow' + s_] = bell(.031, 1.5128, .022, .0055, sg) * .9 * (1 - fp['face_lid' + s_])
    sk.bone('face_mouth' + s_, 'head', (.0196 * sg, -.040, MZ)); fp['face_mouth' + s_] = bell(.020, MZ, .0075, .0065, sg) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); w.take(np.minimum(tot, 1).astype(np.float32), {k_: v / np.maximum(tot, 1e-6) for k_, v in fp.items()}); print('face points', int((tot > .3).sum()))

# ---- 5. smooth, four strongest, skeleton, files -----------------------------------------------------------------------------------------------
co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
for b in sk.J: sk.J[b] = sk.J[b] + Vector((0, SHIFT, 0))
sk.J['root'] = Vector((0, 0, 0))
free_ = 1 - .85 * ((z > 1.2) & (ax > .67)) - .85 * fr - .6 * earv; free_ = np.clip(free_, 0, 1); free_[mtag > 0] = 0
o4, v4 = R.finalize(sk.order, w, n, co, tri, free=free_, rounds=5)
ar = R.armature(S, ob, sk, o4, v4, 'Seiran')
me.attributes.remove(me.attributes['fill']); R.export(S, ob, ar, 'seiran', W.rstrip('/'), os.path.join(here, '..', 'seiran'), base, R.load(W, 'rm_fixed'), R.load(W, 'ao_fixed'), R.load(W, 'normal_fixed'))
