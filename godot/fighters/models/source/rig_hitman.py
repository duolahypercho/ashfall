# blender -b -P rig_hitman.py   work/hitman/low.blend + repaired maps -> work/hitman/rigged.blend and ../hitman/hitman.glb
# The lips are opened and the tie gets a shirt behind it; then joints measured from this body, a jacket whose two fronts and back vent swing (four stiff panels a
# side over the hips), a tie held by its clip, soft wide shoulders, firm hair, face.
import bpy, bmesh, sys, os, json, math, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
from riglib import *
import facelib
W = os.path.join(here, 'work', 'hitman')
bpy.ops.wm.open_mainfile(filepath=os.path.join(W, 'low.blend')); S = bpy.context.scene; ob = bpy.data.objects['hitman']; me = ob.data
base, rmap, nmap, aomap = [load(W, q + '_fixed') for q in ('base', 'rm', 'normal', 'ao')]; uvp = json.load(open(os.path.join(W, 'facepatch.json')))
SR = np.clip(base, 0, 1) ** .4545; TH, TW = SR.shape[:2]
def get(col, attr, k, t=np.float32):
    a = np.empty(len(col) * k, t); col.foreach_get(attr, a); return a.reshape(-1, k) if k > 1 else a
def sample(uv): return SR[np.clip((uv[:, 1] * TH).astype(int), 0, TH - 1), np.clip((uv[:, 0] * TW).astype(int), 0, TW - 1)]
SHIFT = -.05                                                     # hips and ankles over the origin, like the shared skeleton
YC = .045

# ---- 0. the ragged flaps under both ears sink into the neck
co = get(me.vertices, "co", 3); ed = get(me.edges, "vertices", 2, np.int32); ax = np.abs(co[:, 0]); rgb = np.zeros((len(co), 3)); li = get(me.loops, "vertex_index", 1, np.int32); rgb[li] = sample(get(me.uv_layers[0].data, "uv", 2))
fl = ss(.045, .049, ax) * (1 - ss(.078, .084, ax)) * ss(.034, .041, co[:, 1]) * (1 - ss(.076, .084, co[:, 1])) * ss(1.655, 1.662, co[:, 2]) * (1 - ss(1.6935, 1.6965, co[:, 2])) * (rgb.mean(1) > .30)
deg = np.maximum(np.bincount(ed.ravel(), minlength=len(co)), 1)[:, None]; was = co.copy()
for _ in range(400):
    q = np.zeros_like(co); np.add.at(q, ed[:, 0], co[ed[:, 1]]); np.add.at(q, ed[:, 1], co[ed[:, 0]]); co += (q / deg - co) * (fl * .7)[:, None]
me.vertices.foreach_set("co", co.astype(np.float32).ravel()); me.update(); print("under the ears", int((fl > .5).sum()), "points, moved at most", round(float(np.abs(co - was).max()) * 1000, 1), "mm")

# ---- 1. mouth, tie ---------------------------------------------------------------------------------------------------------------------------
MZ, HW = 1.6781, .028; lipline = lambda q: MZ + 0 * q
bm = bmesh.new(); bm.from_mesh(me)
facelib.cut_mouth(bm, lipline, HW, -.028, uvp)
part = bm.faces.layers.int.new('part')                            # 1 the tie
bm.faces.ensure_lookup_table(); bm.normal_update(); uvl = bm.loops.layers.uv.active
def fcol(f): return sample(np.array([tuple(sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / len(f.loops))]))[0]
tie = []
for f in bm.faces:
    f[part] = 0
    c = f.calc_center_median()
    if abs(c.x) < .045 and 1.33 < c.z < 1.60 and c.y < -.02:
        q = fcol(f)
        if q[0] > q[1] * 1.45 and q[0] > q[2] * 1.3 and q[0] > .15: tie.append(f)
white = max((f for f in bm.faces if .035 < abs(f.calc_center_median().x) < .06 and 1.49 < f.calc_center_median().z < 1.53 and f.calc_center_median().y < -.04), key=lambda f: fcol(f).min()).loops[0][uvl].uv.copy()
dup = bmesh.ops.duplicate(bm, geom=tie)['geom']                  # what the tie lies on was never made: a copy of its own face, in shirt white, a little deeper
for g in dup:
    if isinstance(g, bmesh.types.BMVert): g.co.y += .0045
    if isinstance(g, bmesh.types.BMFace):
        g[part] = 2
        for i, l in enumerate(g.loops): l[uvl].uv = white + Vector((math.cos(i * 2.1), math.sin(i * 2.1))) * .0003
for f in tie: f[part] = 1
es = [e for e in bm.edges if len(e.link_faces) == 2 and (e.link_faces[0][part] == 1) != (e.link_faces[1][part] == 1)]
bmesh.ops.split_edges(bm, edges=es)
print('tie faces', len(tie), 'cut edges', len(es))
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()

n = len(me.vertices); co = get(me.vertices, 'co', 3).astype(np.float32); nrm = get(me.vertices, 'normal', 3); nf = len(me.polygons)
tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2); prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt)
mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); tiev = np.zeros(n, bool); tiev[tri[prt == 1].ravel()] = True
backing = np.zeros(n, bool); backing[tri[prt == 2].ravel()] = True
e = np.unique(np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1), axis=0); deg = np.maximum(np.bincount(e.ravel(), minlength=n), 1)
x, y, z = co.T; ax = np.abs(x); mx, mn = c.max(1), c.min(1); sat = (mx - mn) / np.maximum(mx, 1e-3); lum = c.mean(1)
print('vertices', n, 'triangles', nf)

# ---- 2. joints -------------------------------------------------------------------------------------------------------------------------------
sk = Skel(BONES)
for q in (('root', 0, -SHIFT, 0), ('hips', 0, .048, 1.015), ('spine', 0, .043, 1.125), ('chest', 0, .052, 1.285), ('neck', 0, .062, 1.565), ('head', 0, .040, 1.655),
          ('clavicle', .035, .060, 1.490), ('upperArm', .205, .085, 1.500), ('foreArm', .470, .090, 1.506), ('hand', .737, .086, 1.510),
          ('fingersA', .815, .078, 1.512), ('fingersB', .862, .078, 1.511), ('thumb', .772, .048, 1.497), ('weapon', .805, .082, 1.488),
          ('index1', .812, .047, 1.513), ('index2', .858, .048, 1.512), ('index3', .892, .049, 1.510), ('middle1', .815, .079, 1.513), ('middle2', .868, .080, 1.512), ('middle3', .906, .081, 1.510),
          ('ring1', .808, .110, 1.511), ('ring2', .860, .111, 1.509), ('ring3', .895, .113, 1.508), ('pinky1', .795, .136, 1.505), ('pinky2', .836, .138, 1.500), ('pinky3', .866, .140, 1.497),
          ('thumb1', .755, .056, 1.497), ('thumb2', .790, .033, 1.490), ('thumb3', .819, .020, 1.484),
          ('thigh', .098, .046, .955), ('shin', .137, .066, .530), ('foot', .170, .080, .095), ('toe', .183, -.030, .032)): sk.put(*q)
J = sk.J
w = {}
def add(b, v): w[b] = w.get(b, 0) + v * np.ones(n, np.float32)
def take(free, parts):
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)

# ---- 3. what is what -------------------------------------------------------------------------------------------------------------------------
suit = (lum < .45) & (sat < .3)
hairv = (z > 1.66) & (sat < .25) & (mx < .65) & ((z > 1.70) | (y > .08)) & ~((ax < .066) & (y < -.0) & (z < 1.80))
# legs stand free inside the jacket's skirt
under = z < 1.012; par = np.arange(n)
def find(i):
    while par[i] != i: par[i] = par[par[i]]; i = par[i]
    return i
for a, b in e[under[e[:, 0]] & under[e[:, 1]]].tolist():
    ra, rb = find(a), find(b)
    if ra != rb: par[ra] = rb
root = np.array([find(i) for i in range(n)]); legroots = np.unique(root[z < .15]); leg = under & np.isin(root, legroots)
outer = (x / .198) ** 2 + ((y - .052) / .128) ** 2
skirt = (under & ~leg & (ax < .30) & (z > .90)) | (~under & (z < 1.13) & (ax < .30) & (outer > 1.0))
print('leg', int(leg.sum()), 'skirt', int(skirt.sum()), 'hem z', round(float(z[skirt].min()), 3), 'tie z', round(float(z[tiev].min()), 3), round(float(z[tiev].max()), 3))

# ---- 4. body weights -------------------------------------------------------------------------------------------------------------------------
# the arm takes over across a wide slanted band: far out on the shoulder pad at the top, further out still under the arm, so the pad stays and the armpit does not pinch
bx = .228 + .42 * np.maximum(0, 1.475 - z) - .02 * np.clip((z - 1.50) / .08, 0, 1)
half = .074 + .022 * np.clip((1.50 - z) / .12, 0, 1)
limb = ss(-1, 1, (ax - bx) / half) * (z > 1.24)
low = 1 - ss(.885, 1.035, z - .16 * np.clip(ax - .07, 0, .11)); low = np.where(skirt, 0, low)
head = ss(1.628, 1.668, z + np.clip(.0 - y, 0, .05) * .7) * (ax < .14); head = np.where(z > 1.72, 1.0, head)
neck = ss(1.555, 1.615, z) * (ax < .085) * (y > -.05) * (y < .14)
collar = suit & ~hairv & (z < 1.645)
head = np.where(collar, 0, head); neck = np.where(collar, neck * .25, neck)
body_weights(co, J, add, limb.astype(np.float32), low.astype(np.float32), head.astype(np.float32), neck.astype(np.float32), clav=.68, wrist=(-.018, .022))

# ---- 5. jacket skirt -------------------------------------------------------------------------------------------------------------------------
phi = np.arctan2(x, -(y - YC))
ANG = np.radians([22, 70, 122, 168]); ZS = [1.105, 1.045, .975]
def rmed(side, a, h):
    q = skirt & (x * side > 0) & (np.abs(z - h) < .016) & (np.abs(np.abs(phi) - a) < .22)
    if not q.any(): q = skirt & (x * side > 0) & (np.abs(z - h) < .04) & (np.abs(np.abs(phi) - a) < .4)
    r = float(np.percentile(np.hypot(x[q], y[q] - YC), 82)) - .006; return (side * r * math.sin(a), YC - r * math.cos(a), h)
NAMES = {1: ['clothA', 'clothB', 'clothC', 'clothD'], -1: ['clothH', 'clothG', 'clothF', 'clothE']}
for side in (1, -1):
    seq = NAMES[side] if side > 0 else NAMES[side][::-1]
    for nm in seq:
        a = ANG[NAMES[side].index(nm)]; i = seq.index(nm)
        sk.chain(nm, 'hips', [rmed(side, a, h) for h in ZS], stiff=.5, tie=seq[i + 1] if i < 3 else None)
idx = np.clip(np.searchsorted(ANG, np.abs(phi)) - 1, 0, len(ANG) - 2); f = np.clip((np.abs(phi) - ANG[idx]) / (ANG[idx + 1] - ANG[idx]), 0, 1); f = f * f * (3 - 2 * f)
l2 = ss(-.03, .03, ZS[1] - z); parts = {}
for side in (1, -1):
    on = (x * side > 0)
    for i in range(len(ANG)):
        g = (np.where(idx == i, 1 - f, 0) + np.where(idx + 1 == i, f, 0)) * on
        parts[NAMES[side][i] + '1'] = g * (1 - l2); parts[NAMES[side][i] + '2'] = g * l2
take((skirt * ss(1.115, 1.035, z)).astype(np.float32), parts)

# ---- 6. tie: a short stiff ribbon from the knot, the lower it is the more it gives; the clip rides with it ------------------------------------
kd_t = co[tiev]; zt, zb = float(np.percentile(kd_t[:, 2], 98)), float(kd_t[:, 2].min())
def tpt(h):
    q = tiev & (np.abs(z - h) < .016); return (float(np.median(x[q])), float(np.median(y[q])), float(h)) if q.any() else (0.0, float(np.median(kd_t[:, 1])), float(h))
path = [tpt(zt - .02), tpt((zt - .02 + zb) / 2), tpt(zb + .008)]; # the bones stand 5 cm in front of the tie: the game's chest capsule reaches further forward than this chest and would push a tie that lies on it away
sk.chain('ribbonA', 'chest', [(px, py - .055, pz) for px, py, pz in path], stiff=.94)
clip = (ax < .04) & (y < -.03) & (z > zb) & (z < zt - .06) & (lum > .5) & (sat < .2)
dt = np.full(n, 9.0, np.float32)
for i in np.nonzero(clip)[0]: dt[i] = float(np.sqrt(((kd_t - co[i]) ** 2).sum(1)).min())
rides = (tiev | (clip & (dt < .006))) & ~backing
shares, _ = chain_weights(co, path)
take((rides * ss(zt - .025, zt - .085, z) * .65).astype(np.float32), {'ribbonA%d' % (i + 1): v for i, v in enumerate(shares)})

# ---- 7. face ---------------------------------------------------------------------------------------------------------------------------------
inside = mtag > 0; fr = (~hairv) & (y < -.0) & (z > 1.615) & (z < 1.80) & (ax < .075) & ~inside
fp = {}
sk.bone('face_jaw', 'head', (0, .022, 1.715)); fp['face_jaw'] = facelib.jaw_weight(co, mtag, fr, lipline, HW, 1.642, (-.028, .028))
EZ, EX = 1.7426, .0336
for s, sg in (('L', 1), ('R', -1)):
    on = fr * (x * sg > 0); bell = lambda X_, Z_, rx, rz: np.exp(-((x * sg - X_) / rx) ** 2 - ((z - Z_) / rz) ** 2) * on
    sk.bone('face_lid' + s, 'head', (EX * sg, -.035, EZ)); fp['face_lid' + s] = facelib.lid_weight(co, on * (1 - ss(1.7465, 1.7490, z)), sg, EX, EZ, .0090, .019)
    sk.bone('face_brow' + s, 'head', (.034 * sg, -.050, 1.753)); fp['face_brow' + s] = bell(.035, 1.7535, .026, .0062) * .9 * (1 - fp['face_lid' + s])
    sk.bone('face_mouth' + s, 'head', (.030 * sg, -.042, MZ)); fp['face_mouth' + s] = bell(.031, MZ, .009, .008) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); take(np.minimum(tot, 1).astype(np.float32), {k: v / np.maximum(tot, 1e-6) for k, v in fp.items()}); print('face points', int((tot > .3).sum()))

# ---- 8. smooth, four strongest, rigid pieces, files --------------------------------------------------------------------------------------------
calm = np.ones(n, np.float32); calm[(z > 1.40) & (ax > .78)] = .12; calm[fr] = .12; calm[inside] = 0; calm[tiev] = .3
o4, v4 = finalize(sk.order, w, n, co, tri, free=calm, rounds=6)
# the shoulder and the armpit get many more rounds: cloth has no hard joint there
sh = ((z > 1.28) & (ax > .12) & (ax < .34)).astype(np.float32) * ss(1.28, 1.34, z) * ss(.12, .17, ax) * ss(.34, .29, ax) * (z < 1.63)
full = {b: np.zeros(n, np.float32) for b in sk.order}
for k in range(4):
    for i, b in enumerate(sk.order):
        m = o4[:, k] == i; full[b][m] += v4[m, k]
o4, v4 = finalize(sk.order, full, n, co, tri, free=sh, rounds=22)
pieces = [((hairv * ss(1.66, 1.70, z)).astype(np.float32), {'head': 1})]
for s, sg in (('L', 1), ('R', -1)):
    cuff = (x * sg > 0) * ss(.690, .705, ax) * ss(.748, .738, ax) * (z > 1.4) * (lum > .55)
    pieces.append((cuff.astype(np.float32), {'foreArm' + s: .9, 'hand' + s: .1}))
o4, v4 = fixed_pieces(sk.order, o4, v4, pieces)

# the sculpted creases under the arm fold into each other when it is raised: eased a little (the normal map still draws the wrinkles)
pit = (ss(.14, .20, ax) * ss(.36, .30, ax) * ss(1.30, 1.36, z) * ss(1.54, 1.48, z)).astype(np.float32)[:, None]
for _ in range(10):
    q = np.zeros_like(co); np.add.at(q, e[:, 0], co[e[:, 1]]); np.add.at(q, e[:, 1], co[e[:, 0]]); co += (q / deg[:, None] - co) * .5 * pit
    q = np.zeros_like(co); np.add.at(q, e[:, 0], co[e[:, 1]]); np.add.at(q, e[:, 1], co[e[:, 0]]); co -= (q / deg[:, None] - co) * .51 * pit      # and back out, so nothing shrinks
if me.attributes.get('custom_normal'): me.attributes.remove(me.attributes['custom_normal'])
co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
for b in sk.order: J[b] = J[b] + Vector((0, SHIFT, 0))
ar = armature(S, ob, sk, o4, v4, 'Hitman')
export(S, ob, ar, 'hitman', W, os.path.join(here, '..', 'hitman'), base, rmap, aomap, nmap)
