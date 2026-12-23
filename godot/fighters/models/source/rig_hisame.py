# blender -b -P rig_hisame.py   work/hisame/low.blend + repaired maps -> work/hisame/rigged.blend and ../hisame/hisame.glb
# The lips are opened, the braid and the two long front strands are cut loose from the fur, then: joints measured from this body, a quilted coat in two halves
# (open front, back slit), four stiff hip plates the thighs lift, rigid shoulder guards, bracers and greaves, braid, strands, belt cords, soft fur tips, face.
import bpy, bmesh, sys, os, json, math, numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES
from riglib import *
import facelib
W = os.path.join(here, 'work', 'hisame')
bpy.ops.wm.open_mainfile(filepath=os.path.join(W, 'low.blend')); S = bpy.context.scene; ob = bpy.data.objects['hisame']; me = ob.data
base, rmap, nmap, aomap = [load(W, q + '_fixed') for q in ('base', 'rm', 'normal', 'ao')]; uvp = json.load(open(os.path.join(W, 'facepatch.json')))
SR = np.clip(base, 0, 1) ** .4545; TH, TW = SR.shape[:2]
def get(col, attr, k, t=np.float32):
    a = np.empty(len(col) * k, t); col.foreach_get(attr, a); return a.reshape(-1, k) if k > 1 else a
def sample(uv): return SR[np.clip((uv[:, 1] * TH).astype(int), 0, TH - 1), np.clip((uv[:, 0] * TW).astype(int), 0, TW - 1)]
SHIFT = -.04                                                     # hips and ankles over the origin, like the shared skeleton

# ---- 1. mouth, braid, strands ----------------------------------------------------------------------------------------------------------------
MZ, HW = 1.6866, .0262; lipline = lambda q: MZ + 0 * q
STRAND = [(.068, -.015, 1.755), (.064, -.015, 1.68), (.061, -.026, 1.61), (.058, -.073, 1.53), (.056, -.095, 1.465)]
bm = bmesh.new(); bm.from_mesh(me)
facelib.cut_mouth(bm, lipline, HW, -.035, uvp)
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table(); bm.normal_update()
vc = np.array([v.co for v in bm.verts], np.float32); X, Y, Z = vc.T
def back_of_fur(z):                                              # surface of the fur beside the braid
    m = (np.abs(X) > .05) & (np.abs(X) < .068) & (np.abs(Z - z) < .012) & (Y > 0); return float(Y[m].max()) if m.any() else .16
ladder = np.arange(1.12, 1.74, .01); yf = np.array([back_of_fur(z) if 1.43 < z < 1.71 else (.168 if z <= 1.43 else .125) for z in ladder])
vbraid = (np.abs(X) < .05) & (Z > 1.142) & (Z < 1.70) & (Y > np.interp(Z, ladder, yf) + .002) & ((Z > 1.40) | (Y > .188))
uvl = bm.loops.layers.uv.active
col = np.array([sample(np.array([f.loops[0][uvl].uv]))[0] for f in bm.faces])
grey = (col.max(1) - col.min(1) < .17 * np.maximum(col.max(1), 1e-3)) & (col.max(1) > .32)
dstr = np.minimum(seg_dist(vc, STRAND)[0], seg_dist(vc * np.array([-1, 1, 1], np.float32), STRAND)[0])
vstr = (dstr < .0145) & (Z < 1.70) & (Z > 1.45)
part = bm.faces.layers.int.new('part')                            # 1 braid, 2 front strands, 0 the rest
for f in bm.faces:
    ids = [v.index for v in f.verts]
    if all(vbraid[i] for i in ids): f[part] = 1
    elif all(vstr[i] for i in ids) and grey[f.index]: f[part] = 2
def spot(pt, tag):                                               # uv of a lit, plain face near pt
    fs = sorted((f for f in bm.faces if f[part] == tag), key=lambda f: (f.calc_center_median() - Vector(pt)).length_squared)[:120]
    print('spot', pt, len(fs), tuple(round(v, 3) for v in fs[0].calc_center_median()))
    f = sorted(fs, key=lambda f: -sample(np.array([f.loops[0][uvl].uv]))[0].mean())[len(fs) // 3]; return f.loops[0][uvl].uv.copy()
plain = (spot((.10, .20, 1.52), 0), spot((0, .24, 1.36), 1))
def cut(tag):
    es = [e for e in bm.edges if len(e.link_faces) == 2 and (e.link_faces[0][part] == tag) != (e.link_faces[1][part] == tag)]
    bmesh.ops.split_edges(bm, edges=es)
    rim = [e for e in bm.edges if e.is_boundary and e.link_faces and all(v.co.z > 1.1 and abs(v.co.x) < .1 for v in e.verts) and max(abs(v.co.z - MZ) for v in e.verts) > .01]
    new = bmesh.ops.holes_fill(bm, edges=rim, sides=0)['faces']
    for f in new:                                                 # a fill takes one plain spot of fur or braid: the crease itself is baked dark
        f.smooth = True; owner = [q.face[part] for q in f.loops[0].vert.link_loops if q.face not in new]; f[part] = owner[0] if owner else 0
        o = plain[1 if f[part] == 1 else 0]
        for i, l in enumerate(f.loops): l[uvl].uv = o + Vector((math.cos(i * 2.4), math.sin(i * 2.4))) * .0004
    print('cut', tag, 'edges', len(es), 'filled faces', len(new))
cut(1); cut(2)
# the back under the braid was never made: a piece of the back beside it (same rows of lacquer, same fur) is laid into the groove, a little deeper
bm.faces.ensure_lookup_table()
src = [f for f in bm.faces if f[part] == 0 and .045 < f.calc_center_median().x < .157 and 1.36 < f.calc_center_median().z < 1.675 and f.calc_center_median().y > .115 and f.normal.y > .15]
dup = bmesh.ops.duplicate(bm, geom=src)['geom']
for v in dup:
    if isinstance(v, bmesh.types.BMVert): v.co.x -= .101; v.co.y -= .007
print('back patch faces', len(src))
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.to_mesh(me); bm.free(); me.update()

n = len(me.vertices); co = get(me.vertices, 'co', 3).astype(np.float32); nrm = get(me.vertices, 'normal', 3); nf = len(me.polygons)
tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); uv = get(me.uv_layers[0].data, 'uv', 2); prt = np.empty(nf, np.int32); me.attributes['part'].data.foreach_get('value', prt)
mtag = np.empty(n, np.int32); me.attributes['mouth'].data.foreach_get('value', mtag)
vuv = np.zeros((n, 2), np.float32); vuv[tri.ravel()] = uv; c = sample(vuv); vp = np.zeros(n, np.int32)
for k in (2, 1): vp[tri[prt == k].ravel()] = k
e = np.unique(np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1), axis=0); deg = np.maximum(np.bincount(e.ravel(), minlength=n), 1)
def spread(v, times):
    v = v.astype(np.float32).copy()
    for _ in range(times):
        q = np.zeros_like(v); np.add.at(q, e[:, 0], v[e[:, 1]]); np.add.at(q, e[:, 1], v[e[:, 0]]); v += (q / deg - v) * .5
    return v
x, y, z = co.T; ax = np.abs(x); mx, mn = c.max(1), c.min(1); sat = (mx - mn) / np.maximum(mx, 1e-3); lum = c.mean(1)
print('vertices', n, 'triangles', nf)

# ---- 2. joints -------------------------------------------------------------------------------------------------------------------------------
sk = Skel(BONES)
for q in (('root', 0, -SHIFT, 0), ('hips', 0, .038, 1.02), ('spine', 0, .033, 1.135), ('chest', 0, .045, 1.30), ('neck', 0, .052, 1.585), ('head', 0, .030, 1.668),
          ('clavicle', .035, .052, 1.495), ('upperArm', .205, .068, 1.502), ('foreArm', .470, .066, 1.507), ('hand', .742, .050, 1.508),
          ('fingersA', .832, .048, 1.510), ('fingersB', .872, .048, 1.509), ('thumb', .772, .022, 1.497), ('weapon', .818, .048, 1.488),
          ('index1', .830, .018, 1.512), ('index2', .869, .017, 1.511), ('index3', .895, .017, 1.509), ('middle1', .834, .047, 1.512), ('middle2', .877, .048, 1.511), ('middle3', .905, .048, 1.509),
          ('ring1', .828, .074, 1.510), ('ring2', .868, .075, 1.508), ('ring3', .892, .075, 1.507), ('pinky1', .815, .098, 1.506), ('pinky2', .845, .099, 1.505), ('pinky3', .866, .100, 1.504),
          ('thumb1', .757, .033, 1.497), ('thumb2', .789, .008, 1.490), ('thumb3', .818, -.008, 1.484),
          ('thigh', .112, .037, .965), ('shin', .146, .046, .545), ('foot', .180, .062, .115), ('toe', .192, -.055, .035)): sk.put(*q)
J = sk.J
w = {}
def add(b, v): w[b] = w.get(b, 0) + v * np.ones(n, np.float32)
def take(free, parts):                                           # hand a share of each vertex over to other bones
    for b in w: w[b] = w[b] * (1 - free)
    for b, v in parts.items(): add(b, free * v)

# ---- 3. what is what -------------------------------------------------------------------------------------------------------------------------
armr = np.sqrt((y - .068) ** 2 + (z - 1.502) ** 2)
braid = vp == 1; strand = vp == 2
skin_face = (ax < .085) & (z > 1.63) & (z < 1.82) & (y < .01) & ~strand
greyv = (sat < .18) & (mx > .3)
fur = greyv & (mx > .40) & (z > 1.30) & (z < 1.665) & (ax < .345) & (((ax < .2) & (z > 1.46)) | (armr > .105) | (y > .14)) & ~braid & ~strand & ~skin_face & ~((ax < .045) & (y < .07) & (z > 1.55))
fur_s = spread(fur, 4)
# rigid pieces on the upper arm: the layered shoulder guards (dark lacquer and silver trim lying outside the sleeve)
gd = (ax > .228) & (ax < .462) & (z > 1.40) & (armr > .066) & (lum < .40) & (fur_s < .4)
guard = (spread(gd, 14) > .16) & (ax > .228) & (ax < .462) & (armr > np.interp(ax, [.23, .30, .43], [.086, .080, .070])) & (z > 1.42) & ~((fur_s > .5) & (ax < .262))
guard_s = np.clip(spread(guard, 2) * 1.5 - .15, 0, 1)
# legs stand free inside the coat: whatever hangs below the waist and is not joined to a boot is coat
under = z < .955; par = np.arange(n)
def find(i):
    while par[i] != i: par[i] = par[par[i]]; i = par[i]
    return i
for a, b in e[under[e[:, 0]] & under[e[:, 1]]].tolist():
    ra, rb = find(a), find(b)
    if ra != rb: par[ra] = rb
root = np.array([find(i) for i in range(n)]); legroots = np.unique(root[z < .15]); leg = under & np.isin(root, legroots)
outer = (x / .222) ** 2 + ((y - .035) / .145) ** 2
coat = (under & ~leg & (ax < .46) & (z > .40)) | (~under & (z < 1.16) & (ax < .46) & (outer > 1.0))
print('leg verts', int(leg.sum()), 'coat', int(coat.sum()), 'braid', int(braid.sum()), 'strands', int(strand.sum()), 'guard', int(guard.sum()), 'fur', int(fur.sum()))

# ---- 4. body weights -------------------------------------------------------------------------------------------------------------------------
limb = ss(-.055, .055, ax - (.205 + .55 * np.maximum(0, 1.47 - z))) * (z > 1.25) * (1 - np.clip(fur_s * 1.4, 0, 1) * (ax < .33))
limb = np.where(guard, 1.0, limb)
low = 1 - ss(.90, 1.05, z - .14 * np.clip(ax - .09, 0, .12)); low = np.where(coat, 0, low)
head = ss(1.645, 1.70, z + np.clip(.0 - y, 0, .05) * .9) * (ax < .14); head = np.where(z > 1.73, 1.0, head)
neck = ss(1.565, 1.625, z) * (ax < .085) * (y > -.07) * (y < .13)
head = head * (1 - fur_s * ss(1.70, 1.62, z)); neck = neck * (1 - fur_s)
body_weights(co, J, add, limb.astype(np.float32), low.astype(np.float32), head.astype(np.float32), neck.astype(np.float32), clav=.62)

# the pelt under a guard is carried a little by the arm, so a rising guard pushes it aside and does not cut through it
kdg = KDTree(int(guard.sum()))
for i in np.nonzero(guard)[0]: kdg.insert(co[i], int(i))
kdg.balance()
yld = np.zeros(n, np.float32)
for i in np.nonzero(fur & ~guard & (ax > .14) & (ax < .34) & (z > 1.45))[0]: yld[i] = 1 - ss(.012, .075, kdg.find(co[i])[2])
yld = spread(yld, 6) * .42
for sg_, s_ in ((1, 'L'), (-1, 'R')): take(yld * (x * sg_ > 0), {'upperArm' + s_: np.ones(n, np.float32)})

# ---- 5. coat, hip plates ---------------------------------------------------------------------------------------------------------------------
YC = .038; phi = np.arctan2(x, -(y - YC))                        # from the front, his/her left positive
ANG = np.radians([14, 50, 90, 130, 166]); ZS = [1.05, .905, .77, .645, .52]
dark = (lum < .50) & (sat < .35) | (lum < .34)
pl = coat & (z > .855) & (z < 1.168) & (ax > .045) & dark & ((nrm[:, 0] * x + nrm[:, 1] * (y - YC)) > 0)
plate = coat & (z > .85) & (z < 1.17) & (ax > .04) & (spread(pl, 5) > .33) & (((x / .235) ** 2 + ((y - YC) / .155) ** 2) > 1.0)
def rmed(side, a, h):
    q = coat & (x * side > 0) & (np.abs(z - h) < .02) & (np.abs(np.abs(phi) - a) < .17)
    if not q.any(): q = coat & (x * side > 0) & (np.abs(z - h) < .05)
    r = np.hypot(x[q], y[q] - YC); r = float(np.percentile(r, 80)) - .006; return (side * r * math.sin(a), YC - r * math.cos(a), h)
NAMES = {1: ['clothA', 'clothB', 'clothC', 'clothD', 'clothE'], -1: ['clothJ', 'clothI', 'clothH', 'clothG', 'clothF']}
paths = {}
for side in (1, -1):
    for i, a in enumerate(ANG):
        nm = NAMES[side][i]; paths[nm] = [rmed(side, a, h) for h in ZS]
    seq = NAMES[side] if side > 0 else NAMES[side][::-1]
    for i, nm in enumerate(seq): sk.chain(nm, 'hips', paths[nm], stiff=.42, tie=seq[i + 1] if i < len(seq) - 1 else None)
idx = np.clip(np.searchsorted(ANG, np.abs(phi)) - 1, 0, len(ANG) - 2); f = np.clip((np.abs(phi) - ANG[idx]) / (ANG[idx + 1] - ANG[idx]), 0, 1); f = f * f * (3 - 2 * f)
lv = [ss(-.045, .045, h - z) for h in ZS[:4]]                    # 1 below each joint
parts = {}
for side in (1, -1):
    on = (x * side > 0)
    for i in range(len(ANG)):
        g = (np.where(idx == i, 1 - f, 0) + np.where(idx + 1 == i, f, 0)) * on; nm = NAMES[side][i]
        parts[nm + '1'] = g * (1 - lv[1]); parts[nm + '2'] = g * lv[1] * (1 - lv[2]); parts[nm + '3'] = g * lv[2] * (1 - lv[3]); parts[nm + '4'] = g * lv[2] * lv[3]
take((coat * ss(1.115, 1.00, z)).astype(np.float32), parts)

# four hip plates: one stiff bone each, hinged under the belt, pushed out by the thigh under it
kd = KDTree(int(plate.sum()))
for i in np.nonzero(plate)[0]: kd.insert(co[i], int(i))
kd.balance()
near = np.zeros(n, np.float32)
for i in np.nonzero(coat & ~plate & (z > .87) & (z < 1.14))[0]: near[i] = 1 - ss(.018, .045, kd.find(co[i])[2])
plates = {}
for nm, side, a in (('clothTA', 1, 55), ('clothTB', 1, 128), ('clothTC', -1, 128), ('clothTD', -1, 55)):
    a = math.radians(a)
    sk.chain(nm, 'hips', [(side * .205 * math.sin(a), YC - .140 * math.cos(a), 1.165), (side * .30 * math.sin(a), YC - .20 * math.cos(a), .875)], stiff=.82)
split = ss(math.radians(84), math.radians(100), np.abs(phi))
for side, f_, b_ in ((1, 'clothTA1', 'clothTB1'), (-1, 'clothTD1', 'clothTC1')):
    on = (x * side > 0); plates[f_] = on * (1 - split); plates[b_] = on * split
amount = np.maximum(plate * 1.0, near * .85 * (ax > .06)).astype(np.float32) * ss(1.172, 1.125, z)
take(amount, plates)

# ---- 6. braid, front strands, belt cords, fur tips -------------------------------------------------------------------------------------------
BZ = np.linspace(1.725, 1.150, 9); bp = []
for i, h in enumerate(BZ):
    m = braid & (np.abs(z - h) < .02)
    if not m.any(): m = (ax < .045) & (np.abs(z - h) < .03) & (y > .13)
    lo, hi = np.percentile(y[m], [8, 96]); bp.append((0.0, float((lo + hi) / 2) if h < 1.69 else .150, float(h)))
# the bones run 5 cm inside the braid: the game keeps a braid 16 cm from the chest's axis, and the pelt is deeper than that
sk.chain('braidA', 'head', [(px, py - .052 * float(ss(1.73, 1.60, pz)), pz) for px, py, pz in bp], stiff=.4)
shares, _ = chain_weights(co, bp, soft=.4)
free = (braid * ss(1.700, 1.625, z) + (~braid & (ax < .045) & (y > .15) & (z > 1.69) & (z < 1.73)) * 0).astype(np.float32)
for b in w: w[b] = np.where(braid, 0, w[b])
add('head', braid * (1 - free))
for i, v in enumerate(shares): add('braidA%d' % (i + 1), braid * free * v)
for nm, side in (('hairA', 1), ('hairB', -1)):
    path = [(px * side, py, pz) for px, py, pz in STRAND]; sk.chain(nm, 'head', path, stiff=.5)
    shares, _ = chain_weights(co, path, soft=.4); m = strand & (x * side > 0); free = (m * ss(1.715, 1.655, z)).astype(np.float32)
    for b in w: w[b] = np.where(m, 0, w[b])
    add('head', m * (1 - free) * ss(1.55, 1.64, z)); add('chest', m * (1 - free) * (1 - ss(1.55, 1.64, z)))
    for i, v in enumerate(shares): add('%s%d' % (nm, i + 1), free * v)
red = (c[:, 0] > c[:, 1] * 1.35) & (c[:, 0] > .2)
cords = red & (ax < .065) & (y < -.085) & (z > .97) & (z < 1.172)
for nm, side in (('ribbonA', -1), ('ribbonB', 1)):
    m = cords & ((x > -.003) if side > 0 else (x <= -.003)); pts = []
    for h in (1.17, 1.11, 1.055, 1.0):
        q = m & (np.abs(z - h) < .018)
        pts.append((float(np.median(x[q])), float(np.median(y[q])), h) if q.any() else (side * .02, -.135, h))
    sk.chain(nm, 'hips', pts, stiff=.3)
    shares, _ = chain_weights(co, pts); free = (m * ss(1.168, 1.125, z)).astype(np.float32)
    take(free, {'%s%d' % (nm, i + 1): v for i, v in enumerate(shares)})
# the pelt is firm on the chest; only the points of its lower edge give
TIPS = [('hairfurA', (.10, .185, 1.45), (.115, .225, 1.345)), ('hairfurB', (-.10, .185, 1.45), (-.115, .225, 1.345)), ('hairfurC', (.22, .14, 1.47), (.26, .175, 1.375)),
        ('hairfurD', (-.22, .14, 1.47), (-.26, .175, 1.375)), ('hairfurE', (.18, -.02, 1.46), (.215, -.055, 1.375)), ('hairfurF', (-.18, -.02, 1.46), (-.215, -.055, 1.375))]
pelt = fur & (z < 1.47) & (armr > .09)
for nm, a, b in TIPS:
    sk.chain(nm, 'chest', [a, b], stiff=.66)
    d = np.linalg.norm((co - np.array(b, np.float32)) * np.array([1, 1, 1.4], np.float32), axis=1)
    take((pelt * .75 * np.exp(-(d / .06) ** 2) * ss(1.47, 1.39, z)).astype(np.float32), {nm + '1': np.ones(n, np.float32)})

# ---- 7. face: small bones under the head, posed by the game --------------------------------------------------------------------------------
inside = mtag > 0; fr = (~strand) & (~braid) & (y < -.008) & (z > 1.63) & (z < 1.82) & (ax < .08) & ~inside
fr &= ~(greyv & (ax > .045))
fp = {}
sk.bone('face_jaw', 'head', (0, .012, 1.722)); fp['face_jaw'] = facelib.jaw_weight(co, mtag, fr, lipline, HW, 1.650, (-.030, .025))
EZ, EX = 1.7580, .0312
for s, sg in (('L', 1), ('R', -1)):
    on = fr * (x * sg > 0); bell = lambda X_, Z_, rx, rz: np.exp(-((x * sg - X_) / rx) ** 2 - ((z - Z_) / rz) ** 2) * on
    sk.bone('face_lid' + s, 'head', (EX * sg, -.045, EZ)); fp['face_lid' + s] = facelib.lid_weight(co, on * (1 - ss(1.7616, 1.7640, z)), sg, EX + .0032, EZ, .0098, .021)
    sk.bone('face_brow' + s, 'head', (.033 * sg, -.057, 1.770)); fp['face_brow' + s] = bell(.034, 1.7705, .025, .0065) * .9 * (1 - fp['face_lid' + s])
    sk.bone('face_mouth' + s, 'head', (.027 * sg, -.050, MZ)); fp['face_mouth' + s] = bell(.028, MZ, .009, .008) * .8 * (1 - .6 * fp['face_jaw'])
tot = sum(fp.values()); take(np.minimum(tot, 1).astype(np.float32), {k: v / np.maximum(tot, 1e-6) for k, v in fp.items()}); print('face points', int((tot > .3).sum()))

# ---- 8. smooth, four strongest, rigid pieces, files --------------------------------------------------------------------------------------------
calm = np.ones(n, np.float32); calm[(z > 1.40) & (ax > .80)] = .12; calm[fr] = .12; calm[inside] = 0; calm[plate] = .1; calm[braid | strand] = .35
o4, v4 = finalize(sk.order, w, n, co, tri, free=calm, rounds=6)
cuff = ((ax > .535) & (ax < .742) & (z > 1.38) & (armr < .085)) * 1.0
greave = ((z > .19) & (z < .485) & (ax > .05) & ~coat) * 1.0
pieces = []
for s, sg in (('L', 1), ('R', -1)):
    on = (x * sg > 0)
    # three lames: the one by the collar hangs mostly on the collarbone, the outer one goes with the arm, so a raised arm does not drive the plates into the pelt
    for a0, a1, up in ((0, .292, .56), (.292, .362, .76), (.362, 1, .90)):
        band = ss(a0 - .012, a0 + .012, ax) * (1 - ss(a1 - .012, a1 + .012, ax)) if a0 else 1 - ss(a1 - .012, a1 + .012, ax)
        pieces.append(((guard_s * on * band).astype(np.float32), {'upperArm' + s: up, 'clavicle' + s: 1 - up}))
    pieces.append(((ss(.53, .56, ax) * cuff * on).astype(np.float32), {'foreArm' + s: 1}))
    pieces.append(((ss(.19, .23, z) * ss(.485, .45, z) * greave * on).astype(np.float32), {'shin' + s: 1}))
    pieces.append(((plate * ss(1.13, 1.10, z) * on * (1 - split)).astype(np.float32), {'clothT%s1' % ('A' if sg > 0 else 'D'): 1}))
    pieces.append(((plate * ss(1.13, 1.10, z) * on * split).astype(np.float32), {'clothT%s1' % ('B' if sg > 0 else 'C'): 1}))
o4, v4 = fixed_pieces(sk.order, o4, v4, pieces)

co[:, 1] += SHIFT; me.vertices.foreach_set('co', co.ravel()); me.update()
for b in sk.order: J[b] = J[b] + Vector((0, SHIFT, 0))
ar = armature(S, ob, sk, o4, v4, 'Hisame')
export(S, ob, ar, 'hisame', W, os.path.join(here, '..', 'hisame'), base, rmap, aomap, nmap)
