# blender -b -P rig_gozan.py   work/gozan/low.blend + repaired textures -> work/gozan/rigged.blend and ../gozan/gozan.glb
# The golem: the hands are turned palm-down; the body is cut into stone plates along its crevices, each plate on one bone, with thickness at its edges and a dark
# smooth-weighted stone body inside; beads, papers, front cloth and tassels are cut loose; chains for beads, beard, papers, cloth, tassels, pine crowns and fern.
import bpy, bmesh, os, sys, json, math, heapq, numpy as np
from mathutils import Vector
from mathutils.kdtree import KDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib_enma import *

f = Fighter('gozan'); S = f.S
patches = json.load(open(f.W + 'patches.json'))

# ---- 0. hands palm-down: the generator built them standing on edge (thumb down). The hand plates are turned about the arm axis at the end,
# after the body is cut at the wrist, so nothing is twisted; until then everything is measured on the model as it came.
ROLL, YC, ZC = math.radians(-75), .25, 2.03
def roll(p, amount):
    a = ROLL * amount; dy, dz = p[..., 1] - YC, p[..., 2] - ZC; q = p.copy()
    q[..., 1] = YC + np.cos(a) * dy - np.sin(a) * dz; q[..., 2] = ZC + np.sin(a) * dy + np.cos(a) * dz; return q
f.read(); co = f.co; x, y, z = co.T; ax = np.abs(x); n = f.n
def R(p): return tuple(float(v) for v in roll(np.array(p, np.float64), 1.0))

# ---- 1. joints ---------------------------------------------------------------------------------------------------------------------------
SHIFT = -.10
raw = {'index': ((1.275, .25, 1.945), (1.37, .25, 1.937), (1.455, .25, 1.932), (1.535, .25, 1.928)),      # nearest the thumb
       'middle': ((1.285, .25, 2.040), (1.39, .25, 2.040), (1.48, .25, 2.040), (1.565, .25, 2.040)),
       'ring': ((1.275, .25, 2.120), (1.37, .25, 2.125), (1.46, .25, 2.130), (1.550, .25, 2.132))}
raw_thumb = ((1.12, .16, 1.965), (1.17, .10, 1.915), (1.215, .06, 1.860), (1.26, .035, 1.805))
fingers = {k: tuple(R(p) for p in v) for k, v in raw.items()}; thumb = tuple(R(p) for p in raw_thumb)
rows = [('root', 0, -SHIFT, 0), ('hips', 0, .10, 1.22), ('spine', 0, .10, 1.43), ('chest', 0, .10, 1.66), ('neck', 0, .03, 2.14), ('head', 0, -.02, 2.22),
    ('clavicle', .16, .14, 2.02), ('upperArm', .55, .20, 2.05), ('foreArm', .86, .24, 2.035), ('hand', 1.11, .25, 2.03),
    ('fingersA', *fingers['middle'][0]), ('fingersB', *fingers['middle'][1]), ('thumb', *thumb[0]), ('weapon', 1.22, .25, 1.96),
    ('thigh', .29, .08, 1.12), ('shin', .40, .07, .66), ('foot', .43, .13, .24), ('toe', .43, -.08, .08)]
for nm, p in fingers.items(): rows += [(nm + str(k + 1), *p[k]) for k in range(3)]
rows += [('pinky' + str(k + 1), fingers['ring'][k][0], fingers['ring'][k][1] + .03, fingers['ring'][k][2]) for k in range(3)]
rows += [('thumb' + str(k + 1), *thumb[k]) for k in range(3)]
f.skeleton(rows, SHIFT)

c = f.sample(f.base); r, g, b = c.T; mx, mn = c.max(1), c.min(1); sat = (mx - mn) / np.maximum(mx, 1e-3)
def clean(m, times=4, at=.5): return f.spread(m.astype(np.float32), times) > at
thick = f.thickness(np.ones(n, bool))

# ---- the pine's outline: the needle tufts stick out
from needles_gozan import tufts, crown_zone
crown = crown_zone(x, y, z) & (lambda q: (q[:, 1] > q[:, 0] * .93) & (q[:, 1] > q[:, 2] * 1.2))(f.sample(f.base))
nd, rr, rnd = tufts(co[crown].astype(np.float64)); co = co.copy(); co[crown] += (f.nrm[crown] * ((nd - .35) * .022 + (rnd - .5) * .016)[:, None]).astype(np.float32)
f.co = co; x, y, z = co.T; ax = np.abs(x); f.me.vertices.foreach_set('co', co.ravel()); f.me.update(); print('crown points', int(crown.sum()))

# ---- 2. what is what ---------------------------------------------------------------------------------------------------------------------
tan = (r > g * 1.02) & (g > b * 1.08) & (r - b > .09) & (mx > .34) & (sat < .62)
green = (g > r * .93) & (g > b * 1.25) & (mx > .18)
BEADS = [(.282, 2.150), (.302, 2.072), (.275, 1.990), (.222, 1.902), (.160, 1.815), (.060, 1.748), (-.062, 1.742), (-.158, 1.808), (-.228, 1.900), (-.272, 1.990), (-.296, 2.072), (-.290, 2.150)]
from mathutils.bvhtree import BVHTree
bvh = BVHTree.FromPolygons([tuple(v) for v in co], [tuple(t) for t in f.tri.tolist()])
beads = []; part = np.full(n, -1, np.int32); R_BEAD = .064
for i, (bx, bz) in enumerate(BEADS):
    ys = [h[0].y for dx, dz in ((0, 0), (.02, 0), (-.02, 0), (0, .02), (0, -.02)) for h in [bvh.ray_cast(Vector((bx + dx, -1.5, bz + dz)), Vector((0, 1, 0)), 2)] if h[0] is not None]
    centre = np.array([bx, min(ys) + R_BEAD * .9, bz]); d = np.linalg.norm(co - centre, axis=1); m = (d < R_BEAD * 1.13) & ~green; part[m] = 100 + i; beads.append(centre)
paper = clean((mx > .56) & (sat < .24) & (z > .9) & (z < 1.34) & (np.abs(y - .1) > .2) & (ax < .62), 3, .4) & (z > .9) & (z < 1.34)
tassel = clean(tan & (ax > .42) & (z > .93) & (z < 1.30) & (y > -.22) & (y < .46), 6, .45) & (ax > .42) & (z < 1.31) & (z > .93) & ~paper
apron = clean(tan & (ax < .24) & (y < -.17) & (z > .55) & (z < 1.275), 6, .45) & (ax < .25) & (y < -.15) & (z < 1.28) & ~paper
rope = clean(tan & (z > 1.24) & (z < 1.55), 5, .4) & (z > 1.24) & (z < 1.55) & ~paper
part[paper] = 1; part[apron] = 2; part[tassel] = 3
# ---- soft things that stay attached
beard = (ax < .30) & (z > 1.53) & (z < 2.235) & (y < -.17) & (part < 0) & clean(green | (thick < .035) | ((mx > .36) & (z > 2.0) & (ax < .17)), 3, .35)
crowns = [(.37, .20, 2.54), (.62, .36, 2.67), (.78, .58, 2.51)]
pine = (x > .15) & (z > 2.40) & clean(green, 3, .4)
pine |= (x > .15) & (z > 2.52)
dc = np.stack([np.linalg.norm(co - np.array(q), axis=1) for q in crowns], 1); pine &= dc.min(1) < .30
fc = np.array((-.68, .30, 2.20)); fern = (x < -.42) & (z > 2.13) & clean(green, 3, .4) & (np.linalg.norm((co - fc) / [1, 1, .8], axis=1) < .36) & ((thick < .045) | (z > 2.27))

# ---- 3. stone plates: every stone vertex gets one bone; uncertain ones are filled in without crossing crevices ----------------------------
names, caps = [], []
def cap(bone, p0, p1, rad, side=0):
    names.append(bone); caps.append((np.array(p0, np.float64), np.array(p1, np.float64), rad, side))
cap('head', (0, -.04, 2.31), (0, -.04, 2.42), .15); cap('neck', (0, .08, 2.14), (0, .02, 2.21), .14)
cap('chest', (-.2, .1, 1.90), (.2, .1, 1.90), .40); cap('spine', (-.1, .08, 1.56), (.1, .08, 1.56), .34); cap('hips', (-.18, .1, 1.17), (.18, .1, 1.17), .34)
for s, sg in (('L', 1), ('R', -1)):
    M = lambda p: (p[0] * sg, p[1], p[2])
    cap('clavicle' + s, M((.36, .2, 2.14)), M((.46, .22, 2.16)), .24, sg); cap('upperArm' + s, M((.66, .22, 2.05)), M((.79, .23, 2.04)), .22, sg)
    cap('foreArm' + s, M((.93, .25, 2.03)), M((1.06, .25, 2.03)), .22, sg); cap('hand' + s, M((1.16, .25, 2.02)), M((1.22, .25, 2.02)), .17, sg)
    for nm, p in raw.items():
        for k in range(3): cap(nm + str(k + 1) + s, M(p[k]), M(p[k + 1]), .052, sg)
    for k in range(3): cap('thumb%d%s' % (k + 1, s), M(raw_thumb[k]), M(raw_thumb[k + 1]), .068, sg)
    cap('thigh' + s, M((.29, .08, 1.0)), M((.37, .08, .80)), .25, sg); cap('shin' + s, M((.41, .08, .56)), M((.43, .11, .36)), .23, sg)
    cap('foot' + s, M((.43, .18, .14)), M((.43, .04, .12)), .21, sg); cap('toe' + s, M((.43, -.14, .08)), M((.43, -.20, .07)), .12, sg)
score = np.full((n, len(names)), 99.0, np.float32)
for i, (p0, p1, rad, side) in enumerate(caps):
    t = np.clip((co - p0) @ (p1 - p0) / ((p1 - p0) @ (p1 - p0)), 0, 1); score[:, i] = np.linalg.norm(co - p0 - t[:, None] * (p1 - p0), axis=1) / rad
    if side: score[:, i] = np.where(x * side > 0, score[:, i], 99)
    if names[i][:-2] in fingers or names[i].startswith('thumb'): score[:, i] = np.where(ax > 1.1, score[:, i], 99)
order_ = np.argsort(score, 1); s1 = np.take_along_axis(score, order_[:, :1], 1)[:, 0]; s2 = np.take_along_axis(score, order_[:, 1:2], 1)[:, 0]
seed = np.where((s1 < .72 * s2) | (s1 < .45), order_[:, 0] + 1, 0).astype(np.int8)
lab_ = f.grow(seed, np.ones(n, bool), bend=25.0).astype(np.int32) - 1
lab_ = np.where(lab_ < 0, order_[:, 0], lab_)
for _ in range(8):                                                # majority of the neighbours: no saw-toothed borders, no crumbs
    votes = np.zeros((n, len(names)), np.float32); oh = np.eye(len(names), dtype=np.float32)
    np.add.at(votes, f.e[:, 0], oh[lab_[f.e[:, 1]]]); np.add.at(votes, f.e[:, 1], oh[lab_[f.e[:, 0]]]); votes[np.arange(n), lab_] += 1.5; lab_ = votes.argmax(1)
# the arms are blocks with straight joints; the big shoulder rocks (pine, fern) stay on the collarbone and never swing over the head
L_ = lambda b_: names.index(b_); digit = np.array([b_.startswith(('index', 'middle', 'ring', 'thumb')) for b_ in names])
for s_, sg in (('L', 1), ('R', -1)):
    side = x * sg > 0
    lab_[side & (ax > .24) & (ax < .74) & (z > 2.06)] = L_('clavicle' + s_); lab_[side & (ax > .44) & (ax < .64) & (z > 1.74)] = L_('clavicle' + s_)
    lab_[side & (ax >= .64) & (ax < .74) & (z <= 2.06) & (z > 1.6)] = L_('upperArm' + s_); lab_[side & (ax >= .74) & (ax < .87) & (z > 1.6)] = L_('upperArm' + s_)
    lab_[side & (ax >= .87) & (ax < 1.11) & (z > 1.6)] = L_('foreArm' + s_); lab_[side & (ax >= 1.11) & (z > 1.6) & ~digit[lab_]] = L_('hand' + s_)
lab_[rope] = np.where(z[rope] < 1.42, names.index('hips'), names.index('spine')); lab_[rope] = names.index('hips')
lab_[pine] = names.index('clavicleL'); lab_[fern] = names.index('clavicleR')
lab_[beard] = names.index('chest')
trunk = (x > .2) & (z > 2.34) & ~pine; lab_[trunk] = names.index('clavicleL')
lab_[beard & (z > 2.17)] = names.index('head'); beard &= z <= 2.17
part[beard] = 4; part[pine] = 5; part[fern] = 6

# ---- 4. cut ------------------------------------------------------------------------------------------------------------------------------
me = f.me; tri = f.tri
keyv = np.where(part >= 0, 1000 + part, lab_)                                   # what a vertex belongs to for the cut
papers_c = co.copy()
kf = keyv[tri]; fkey = np.where(kf[:, 1] == kf[:, 2], kf[:, 1], kf[:, 0])
# crumbs: a patch of a few faces that would fly off on its own joins its largest neighbour
def islands(fkey):
    ed = np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1); fid = np.tile(np.arange(len(tri)), 3)
    o_ = np.lexsort((ed[:, 1], ed[:, 0])); ed, fid = ed[o_], fid[o_]; pair = (ed[1:] == ed[:-1]).all(1); A, B = fid[:-1][pair], fid[1:][pair]
    up = np.arange(len(tri))
    def find(i):
        while up[i] != i: up[i] = up[up[i]]; i = up[i]
        return i
    for a_, b_ in zip(A[fkey[A] == fkey[B]].tolist(), B[fkey[A] == fkey[B]].tolist()):
        ra, rb = find(a_), find(b_)
        if ra != rb: up[ra] = rb
    root = np.array([find(i) for i in range(len(tri))]); size = np.bincount(root, minlength=len(tri))
    best = {}
    for a_, b_ in zip(np.concatenate([A, B]).tolist(), np.concatenate([B, A]).tolist()):
        ra, rb = root[a_], root[b_]
        if ra != rb and size[ra] < (300 if fkey[a_] < 1000 else 500 if fkey[a_] in (1004, 1006) else 0) and size[rb] > size[ra] and (ra not in best or size[rb] > best[ra][0]): best[ra] = (size[rb], fkey[b_])
    out = fkey.copy()
    for ra, (_, k) in best.items(): out[root == ra] = k
    return out, len(best)
for _ in range(3): fkey, moved_ = islands(fkey); print('crumbs joined', moved_)
cen = co[tri].mean(1); lip = 2.243 - 4.0 * cen[:, 0] ** 2                        # the lip line under the moustache
jawf = (np.abs(cen[:, 0]) < .078) & (cen[:, 1] < -.14) & (cen[:, 2] < lip) & (cen[:, 2] > 2.135) & (fkey < 1100)
jawf &= ~((fkey >= 1001) & (fkey <= 1003)); fkey = np.where(jawf, 2000, fkey); print('jaw block faces', int(jawf.sum()))
BUST = names.index('chest')
bust_keys = [names.index(k) for k in ('head', 'neck', 'chest', 'spine', 'clavicleL', 'clavicleR')]
fkey = np.where(np.isin(fkey, bust_keys + [1006]), BUST, fkey)      # the fern stays joined: cut loose it left a hole
ed = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]); ek = np.sort(ed, 1); fk3 = np.tile(fkey, 3)
o_ = np.lexsort((ek[:, 1], ek[:, 0])); ek, fk3 = ek[o_], fk3[o_]; pair = (ek[1:] == ek[:-1]).all(1); border = ek[1:][pair & (fk3[1:] != fk3[:-1])]
bd_deg = np.bincount(border.ravel(), minlength=n)
relaxed = co.copy(); sink = np.zeros(n)
jawv = np.zeros(n, bool); jawv[tri[fkey == 2000].ravel()] = True
for _ in range(4):
    q = np.zeros_like(relaxed); np.add.at(q, border[:, 0], relaxed[border[:, 1]]); np.add.at(q, border[:, 1], relaxed[border[:, 0]])
    m = (bd_deg == 2) & (part < 0) & ~jawv; relaxed[m] += (q[m] / 2 - relaxed[m]) * .5
co_cut = relaxed
# a vertex is doubled for every plate that uses it: a face can then never stretch between two bones
corner = np.stack([tri.ravel(), np.repeat(fkey, 3)], 1); uniq, inv = np.unique(corner, axis=0, return_inverse=True); newtri = inv.reshape(-1, 3)
srcv = uniq[:, 0].astype(np.int64); nkey = uniq[:, 1].astype(np.int32)
loopuv = f.uv.reshape(-1, 3, 2).astype(np.float32)
verts = co_cut[srcv].copy(); faces = newtri.tolist(); uvs = loopuv.reshape(-1, 2).tolist()
# thickness at the plate edges: walls go inward from every open edge of a stone plate
half = np.concatenate([newtri[:, [0, 1]], newtri[:, [1, 2]], newtri[:, [2, 0]]]); keys_ = np.sort(half, 1)
_, einv, ecount = np.unique(keys_, axis=0, return_inverse=True, return_counts=True)
nt_ = len(newtri); hk = np.arange(len(half)); face_ = hk % nt_; side_ = hk // nt_
open_ = ecount[einv.ravel()] == 1; rim = half[open_]; face_, side_ = face_[open_], side_[open_]
wanted = (nkey[rim[:, 0]] < 1000) & (np.maximum(thick[srcv[rim[:, 0]]], thick[srcv[rim[:, 1]]]) > .02)
wanted = (nkey[rim[:, 0]] < 1000) | (nkey[rim[:, 0]] == 2000); wanted &= np.maximum(thick[srcv[rim[:, 0]]], thick[srcv[rim[:, 1]]]) > .02
rc = co[srcv[rim[:, 0]]]; wanted &= ~((rc[:, 1] < -.03) & (rc[:, 2] > 2.08) & (np.abs(rc[:, 0]) < .28))      # no walls among the moss strands round the face
lip_ = (nkey[rim[:, 0]] == 2000) & (co[srcv[rim[:, 0]], 2] > 2.20) & (co[srcv[rim[:, 1]], 2] > 2.20)      # the top edge of the jaw stone
wanted = (wanted & ~((np.abs(co[srcv[rim[:, 0]], 0]) < .55) & (co[srcv[rim[:, 0]], 2] > 1.45))) | lip_
rim, face_, side_ = rim[wanted], face_[wanted], side_[wanted]
u0, v0, u1, v1 = patches['stone']; down = {}; newsrc, newkey, extra_v = [], [], []
def lower(v):
    if v not in down:
        k = srcv[v]; d = min(.045, max(.015, float(thick[k]) * .4)); down[v] = len(verts) + len(extra_v)
        extra_v.append(co_cut[k] + np.array((0, .007, .011), np.float32) if nkey[v] == 2000 else co_cut[k] - f.nrm[k] * d); newsrc.append(k); newkey.append(nkey[v])   # the jaw top edge reaches up behind the moustache
    return down[v]
for (a_, b_), fi, k0 in zip(rim.tolist(), face_.tolist(), side_.tolist()):
    da, db = lower(a_), lower(b_)                                 # the wall wears the rock of the face it hangs from
    ua, ub, uc = (tuple(loopuv[fi, (k0 + i) % 3]) for i in range(3)); ud = tuple((loopuv[fi, (k0 + 1) % 3] + loopuv[fi, (k0 + 2) % 3]) / 2)
    faces += [[b_, a_, da], [b_, da, db]]; uvs += [ub, ua, uc, ub, uc, ud]
verts = np.concatenate([verts, np.array(extra_v, np.float32)]); srcv = np.concatenate([srcv, newsrc]).astype(np.int64); nkey = np.concatenate([nkey, newkey]).astype(np.int32)
new = bpy.data.meshes.new('plates'); new.from_pydata(verts.tolist(), [], faces); new.update(); assert len(new.vertices) == len(verts) and len(new.polygons) == len(faces)
new.uv_layers.new(name=me.uv_layers[0].name).data.foreach_set('uv', np.array(uvs, np.float32).ravel())
new.polygons.foreach_set('use_smooth', np.ones(len(faces), bool))
for mat in me.materials: new.materials.append(mat)
dark = me.materials[0].copy(); dark.name = 'gozan_inner'; new.materials.append(dark)
def box_uv(v, fs):                                                # tiling stone laid on from the side each face looks to, 1.55 m per repeat
    P = v[np.array(fs)]; nn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); ax_ = np.abs(nn).argmax(1)
    pick_ = np.array([[1, 2], [0, 2], [0, 1]])[ax_]; return (np.take_along_axis(P, pick_[:, None, :].repeat(3, 1), 2) / 1.55).astype(np.float32).reshape(-1, 2)
mi = np.zeros(len(faces), np.int32); mi[len(newtri):] = len(new.materials) - 1; new.polygons.foreach_set('material_index', mi)
uva = np.array(uvs, np.float32); uva[len(newtri) * 3:] = box_uv(verts, faces[len(newtri):]); new.uv_layers[0].data.foreach_set('uv', uva.ravel())
f.ob.data = new; new.name = 'gozan_plates'; me = f.me = new
kind = np.zeros(len(faces), np.int32); fk = nkey[np.array(faces)[:, 0]]; kind[(fk == 1004) | (fk == 1006)] = 3; kind[fk == 2000] = 4
sunk = np.zeros(n, bool); sunk[sink > 0] = True; kind[(kind == 0) & sunk[srcv[np.array(faces)]].any(1)] = 2; kind[len(newtri):] = 1
new.attributes.new('dbg', 'INT', 'FACE').data.foreach_set('value', kind)
print('plate vertices', len(verts), 'rim faces', len(faces) - len(newtri))

# ---- 5. the inner stone body and the backs of the beads ----------------------------------------------------------------------------------
def new_object(name, verts, faces, uvs):
    m2 = bpy.data.meshes.new(name); m2.from_pydata([tuple(v) for v in verts], [], [tuple(t) for t in faces]); m2.update()
    layer = m2.uv_layers.new(name=f.me.uv_layers[0].name); layer.data.foreach_set('uv', np.array(uvs, np.float32).ravel())
    for p in m2.polygons: p.use_smooth = True
    m2.attributes.new('dbg', 'INT', 'FACE').data.foreach_set('value', np.full(len(m2.polygons), {'mass': 5, 'core': 6, 'mouth': 8, 'joint': 6}.get(name, 7), np.int32))
    o = bpy.data.objects.new(name, m2); S.collection.objects.link(o); return o
rockv = (part < 0) & ~pine & ~fern & ~beard & ~rope & ~((x > .2) & (z > 2.34))
# beads: a ball behind each cut-out front
balls = []
u0, v0, u1, v1 = patches['bead']
for i, centre in enumerate(beads):
    bb = bmesh.new(); bmesh.ops.create_icosphere(bb, subdivisions=3, radius=R_BEAD * .9); vs = [np.array(v.co) + centre for v in bb.verts]; bb.verts.index_update()
    fs = [[v.index for v in q.verts] for q in bb.faces]; bb.free()
    uvs = []
    for t in fs:
        p = (vs[t[0]] - centre) / (R_BEAD * .9); a = u0 + (u1 - u0) * (p[0] * .4 + .5); b_ = v0 + (v1 - v0) * (p[2] * .4 + .5); uvs += [(a, b_), (a + .004, b_), (a, b_ + .004)]
    balls.append(new_object('ball%d' % i, vs, fs, uvs)); balls[-1].data.materials.append(me.materials[0])
# joint stones: a rough ball of rock in every big joint, never outside the body at rest, wearing the texture of the nearest rock face
cent = co[tri].mean(1); ck = KDTree(len(tri)); rockf = rockv[tri].all(1)
for i in np.nonzero(rockf)[0]: ck.insert(cent[i], int(i))
ck.balance(); uvt = f.uv.reshape(-1, 3, 2)
rng = np.random.default_rng(7); core_w = []
def core(a_, b_, rad, bone):
    """An ellipsoid of rough rock from a_ to b_ (a ball if they are the same), inside the body at rest, wholly on one bone."""
    a_, b_ = np.array(a_, np.float64), np.array(b_, np.float64); mid = (a_ + b_) / 2; axis = b_ - a_; half = np.linalg.norm(axis) / 2
    ex = axis / (2 * half) if half > 1e-4 else np.array((1.0, 0, 0)); ey = np.cross((0, 0, 1.0) if abs(ex[2]) < .9 else (0, 1.0, 0), ex); ey /= np.linalg.norm(ey); ez = np.cross(ex, ey)
    bb = bmesh.new(); bmesh.ops.create_icosphere(bb, subdivisions=4, radius=1.0); bb.verts.index_update()
    dirs = np.array([v.co for v in bb.verts]); fs = [[v.index for v in q.verts] for q in bb.faces]; bb.free(); vs = []
    for d_ in dirs:
        off = (ex * d_[0] * (half + rad[0]) + ey * d_[1] * rad[1] + ez * d_[2] * rad[2]) * (1 + .26 * (noise(d_ * 2.7 + mid * 9) - .5) + .10 * (noise(d_ * 8 + mid * 5) - .5)); ln = np.linalg.norm(off); u = off / ln
        hit = bvh.ray_cast(Vector(mid), Vector(u), 1.2)
        if hit[0] is not None: ln = min(ln, max(.04, hit[3] - .025))
        vs.append(mid + u * ln)
    o = new_object('core', vs, fs, box_uv(np.array(vs), fs)); o.data.materials.append(dark); balls.append(o); core_w.append((len(vs), bone))
from riglib import noise
for s_, sg in (('L', 1), ('R', -1)):
    M = lambda q: (q[0] * sg, q[1], q[2])
    core(M((.56, .2, 2.05)), M((.56, .2, 2.05)), (.27, .26, .26), 'clavicle' + s_)          # shoulder ball
    core(M((.30, .18, 2.05)), M((.50, .2, 2.06)), (.16, .24, .24), 'clavicle' + s_)
    core(M((.64, .22, 2.05)), M((.82, .24, 2.035)), (.12, .21, .21), 'upperArm' + s_)
    core(M((.87, .24, 2.035)), M((.87, .24, 2.035)), (.19, .19, .19), 'foreArm' + s_)        # elbow
    core(M((.92, .25, 2.03)), M((1.06, .25, 2.03)), (.10, .17, .17), 'foreArm' + s_)
    core(M((1.12, .25, 2.03)), M((1.12, .25, 2.03)), (.14, .14, .14), 'hand' + s_)           # wrist
    core(M((.30, .08, 1.08)), M((.30, .08, 1.08)), (.23, .24, .22), 'thigh' + s_)           # hip
    core(M((.32, .08, .98)), M((.38, .07, .76)), (.10, .21, .21), 'thigh' + s_)
    core(M((.40, .07, .66)), M((.40, .07, .66)), (.21, .21, .21), 'shin' + s_)              # knee
    core(M((.42, .09, .55)), M((.43, .12, .36)), (.10, .19, .19), 'shin' + s_)
    core(M((.43, .12, .24)), M((.43, .12, .24)), (.18, .2, .15), 'foot' + s_)               # ankle
# the trunk is a solid body of the same rock: what a gap shows is stone with moss in its cracks, never the void
emf = f.sample(np.load(f.W + 'emit.npy').astype(np.float32), False)[:, 0][tri].max(1) > .1      # the mass wears rock without the glowing seams
ck = KDTree(len(tri))
for i in np.nonzero(rockf & ~emf)[0]: ck.insert(cent[i], int(i))
ck.balance()
green_f = rockf & (lambda q: (q[:, 1] > q[:, 2] * 1.25) & (q[:, 1] > .2))(c[tri].mean(1))
mk = KDTree(len(tri))
for i in np.nonzero(green_f)[0]: mk.insert(cent[i], int(i))
mk.balance(); print('mossy faces', int(green_f.sum()))
from riglib import noise
mass_w = []
def mass(centre, rad, bone=None):
    bb = bmesh.new(); bmesh.ops.create_icosphere(bb, subdivisions=5, radius=1.0); bb.verts.index_update()
    dirs = np.array([v.co for v in bb.verts]); fs = [[v.index for v in q.verts] for q in bb.faces]; bb.free(); centre = np.array(centre, np.float64)
    lump = noise(dirs * 2.6 + centre) - .5; fine = noise(dirs * 7.0 + centre * 3) - .5; vs = []
    for d_, l1, l2 in zip(dirs, lump, fine):
        off = d_ * np.array(rad) * (1 + .22 * l1 + .10 * l2); ln = np.linalg.norm(off); u = off / ln
        hit = bvh.ray_cast(Vector(centre), Vector(u), 1.5)
        if hit[0] is not None: ln = min(ln, max(.03, hit[3] - (.10 if (part[tri[hit[2]]] == 4).any() or hit[0].z > 2.12 else .065) + .02 * l2))
        vs.append(centre + u * ln)
    uvs = box_uv(np.array(vs), fs)
    o = new_object('mass', vs, fs, uvs); o.data.materials.append(dark); balls.append(o); core_w.append((len(vs), bone or 'trunk'))
mass((0, .10, 1.22), (.42, .33, .22), 'hips'); mass((0, .08, 1.48), (.43, .32, .25)); mass((0, .07, 1.74), (.52, .35, .30)); mass((0, .07, 1.96), (.57, .35, .27))
mass((0, .06, 2.05), (.36, .24, .15)); mass((0, .03, 2.15), (.09, .09, .10), 'neck')
for s_, sg in (('L', 1), ('R', -1)): mass((.44 * sg, .18, 2.02), (.31, .29, .28), 'clavicle' + s_); mass((.28 * sg, .0, 2.09), (.17, .17, .14), 'clavicle' + s_)
# inside the mouth: a dark stone behind the jaw block
u0, v0, u1, v1 = patches['stone']
bb = bmesh.new(); bmesh.ops.create_icosphere(bb, subdivisions=2, radius=1.0); bb.verts.index_update()
vs = [np.array(v.co) * (.07, .03, .045) + (0, -.118, 2.215) for v in bb.verts]; fs = [[v.index for v in q.verts] for q in bb.faces]; bb.free()
o = new_object('mouth', vs, fs, [(u0, v0), (u0 + .004, v0), (u0, v0 + .004)] * len(fs)); o.data.materials.append(me.materials[0]); balls.append(o); core_w.append((len(vs), 'head'))
n_main = len(me.vertices); counts = [len(o.data.vertices) for o in balls]
bpy.ops.object.select_all(action='DESELECT')
for o in balls: o.select_set(True)
f.ob.select_set(True); bpy.context.view_layer.objects.active = f.ob
# join keeps the active object's vertices first and the others in the order of the scene
base_i = n_main; bpy.ops.object.join(); me = f.ob.data; f.me = me
print('joined', n_main, counts, len(me.vertices))

# ---- 6. weights --------------------------------------------------------------------------------------------------------------------------
f.read(); N = f.n; co2 = f.co; X, Y, Z = co2.T
M_old = len(co)                                                  # vertices of the model before the cut
is_main = np.arange(N) < n_main
src_all = np.zeros(N, np.int64); src_all[:n_main] = srcv
extra = co2[n_main:]
kd = KDTree(M_old)
for i in range(M_old): kd.insert(co[i], i)
kd.balance()
src_all[n_main:] = [kd.find(v)[1] for v in extra]
nkey_all = np.full(N, -1, np.int32); nkey_all[:n_main] = nkey; nkey_all[n_main:] = lab_[src_all[n_main:]]
lab2 = np.where(nkey_all < 1000, np.minimum(nkey_all, len(names) - 1), lab_[src_all]); part2 = np.where(nkey_all >= 1000, nkey_all - 1000, -1)
W = np.zeros((N, len(names)), np.float32); W[np.arange(N), lab2] = 1
bust = is_main & (nkey_all == BUST)
W[bust] = np.eye(len(names), dtype=np.float32)[lab_[src_all[bust]]]
keep = bust & (co2[:, 1] < -.08) & (co2[:, 2] > 2.20) & (np.abs(co2[:, 0]) < .17)          # the face itself is the head, whole
W[keep] = 0; W[keep, names.index('head')] = 1
# doubled and coincident points move together: average over points, not over the split vertices
_, pid = np.unique(np.round(co2 * 2000).astype(np.int64), axis=0, return_inverse=True); pid = pid.ravel(); np_ = pid.max() + 1
be_ = f.e[bust[f.e[:, 0]] & bust[f.e[:, 1]]]; pe = pid[be_]
Wp = np.zeros((np_, len(names)), np.float32); cnt = np.zeros(np_); np.add.at(Wp, pid[bust], W[bust]); np.add.at(cnt, pid[bust], 1); Wp /= np.maximum(cnt, 1)[:, None]
degp = np.zeros(np_); np.add.at(degp, pe.ravel(), 1); fixp = np.zeros(np_, bool); fixp[pid[keep]] = True; mv = (degp > 0) & ~fixp
for _ in range(30):
    q = np.zeros_like(Wp); np.add.at(q, pe[:, 0], Wp[pe[:, 1]]); np.add.at(q, pe[:, 1], Wp[pe[:, 0]]); Wp[mv] += (q[mv] / degp[mv, None] - Wp[mv]) * .65
W[bust] = Wp[pid[bust]]
f.n = N
for i, b_ in enumerate(names): f.add(b_, W[:, i])
pick = lambda m: (m[src_all] & is_main)
def rigid(mask, bone):
    for b_ in list(f.w): f.w[b_] = np.where(mask, 0, f.w[b_])
    f.w[bone] = f.w.get(bone, 0) + mask.astype(np.float32)

at_ = n_main + sum(counts[:12])
for cnt, bone in core_w:
    m = np.zeros(N, bool); m[at_:at_ + cnt] = True; at_ += cnt
    if bone == 'trunk':                                           # one rock body over spine, chest and neck
        rigid(m, 'spine'); up1 = ss(1.55, 1.75, co2[:, 2]); up2 = ss(2.08, 2.22, co2[:, 2])
        f.take(m.astype(np.float32), {'spine': 1 - up1, 'chest': up1 * (1 - up2), 'neck': up1 * up2})
    else: rigid(m, bone)
# beads: a chain down each side, resting on the chest; every bead whole on one bone
bead_m = [part2 == 100 + i for i in range(12)]
start = n_main
for i in range(12): bead_m[i][start:start + counts[i]] = True; start += counts[i]
for side, sg, idx in (('braidA', 1, (0, 1, 2, 3, 4, 5)), ('braidB', -1, (11, 10, 9, 8, 7, 6))):
    p = [beads[i] for i in idx]
    pts = [tuple((p[0] + p[1]) / 2), tuple(p[2]), tuple((p[3] + p[4]) / 2), tuple(p[5])]
    f.chain(side, 'chest', pts, stiff=.55, tie='braidB' if side == 'braidA' else None)
    for k, i in enumerate(idx): rigid(bead_m[i], 'chest' if k < 1 else side + ('1' if k < 3 else '2' if k < 5 else '3'))

# papers
pap = part2 == 1; letters = iter('ABCDEFGH')
for front in (True, False):
    for lo, hi in ((.32, .7), (0, .32), (-.32, 0), (-.7, -.32)):
        m = pap & (X >= lo) & (X < hi) & ((Y < .1) == front); name = 'ribbon' + next(letters)
        if m.sum() < 30: print('paper missing', name, int(m.sum())); continue
        def at(h): q = co2[m & (np.abs(Z - h) < .05)]; q = q if len(q) else co2[m]; return (float(np.median(q[:, 0])), float(np.median(q[:, 1])), h)
        top = float(np.percentile(Z[m], 97)); bot = float(np.percentile(Z[m], 2)); mid = (top + bot) / 2
        f.chain(name, 'hips', [at(top), at(mid), at(bot)], stiff=.45)
        rigid(m, 'hips'); free = ss(top, top - .09, Z); low = ss(mid + .04, mid - .04, Z)
        f.take((m * free).astype(np.float32), {name + '1': 1 - low, name + '2': low})
# front cloth
ap = part2 == 2; cols = {}
for name, cx in (('clothA', .12), ('clothB', 0.0), ('clothC', -.12)):
    pts = []
    for h in (1.27, 1.05, .84, .62):
        q = co2[ap & (np.abs(Z - h) < .06) & (np.abs(X - cx) < .07)]; q = q if len(q) else co2[ap & (np.abs(Z - h) < .1)]
        pts.append((cx, float(np.median(q[:, 1])), h))
    cols[name] = pts
    f.chain(name, 'hips', pts, stiff=.35, tie={'clothA': 'clothB', 'clothB': 'clothC'}.get(name))
rigid(ap, 'hips'); parts, _ = f.along([(k, v) for k, v in cols.items()], ap, sigma=.035)
f.take((ap * ss(1.25, 1.10, Z)).astype(np.float32), parts)
# tassels
tas = part2 == 3; letters = iter('ABCD')
for sg in (1, -1):
    for front in (True, False):
        name = 'tail' + next(letters); m = tas & (X * sg > 0) & ((Y < .18) == front)
        if m.sum() < 30: print('tassel missing', name, int(m.sum())); continue
        def at(h): q = co2[m & (np.abs(Z - h) < .05)]; q = q if len(q) else co2[m]; return (float(np.median(q[:, 0])), float(np.median(q[:, 1])), h)
        top = float(np.percentile(Z[m], 98)); bot = float(np.percentile(Z[m], 2))
        f.chain(name, 'hips', [at(top), at((top + bot) / 2), at(bot)], stiff=.4)
        rigid(m, 'hips'); low = ss((top + bot) / 2 + .05, (top + bot) / 2 - .05, Z); f.take((m * ss(top - .02, top - .12, Z)).astype(np.float32), {name + '1': 1 - low, name + '2': low})
# beard
bd = part2 == 4
mane = [('hairA', [(0, -.27, 2.17), (0, -.35, 1.97), (0, -.37, 1.78), (0, -.36, 1.57)]),
        ('hairB', [(.14, -.25, 2.17), (.16, -.31, 1.98), (.15, -.33, 1.80)]), ('hairC', [(-.14, -.25, 2.17), (-.16, -.31, 1.98), (-.15, -.33, 1.80)])]
for nm, path in mane: f.chain(nm, 'head', path, stiff=.45)
rigid(bd, 'head'); hs = ss(1.98, 2.14, Z)
parts, _ = f.along(mane, bd, sigma=.05); f.take((bd * .85 * ss(2.16, 1.86, Z)).astype(np.float32), parts)
# pine crowns
pn = part2 == 5; dcl = np.stack([np.linalg.norm(co2 - np.array(q), axis=1) for q in crowns], 1); which = dcl.argmin(1)
for k, (name, root) in enumerate((('wingA', (.46, .24, 2.46)), ('wingB', (.54, .31, 2.55)), ('wingC', (.62, .42, 2.46)))):
    f.chain(name, 'clavicleL', [root, crowns[k]], stiff=.6)
    reach = np.linalg.norm(np.array(crowns[k]) - np.array(root))
    d_root = np.linalg.norm(co2 - np.array(root), axis=1)
    f.take((pn * (which == k) * ss(.06, max(.12, reach), d_root)).astype(np.float32), {name + '1': 1.0})
# fern
fr = pick(fern)
tipsF = [('wingD', (-.64, .06, 2.29)), ('wingE', (-.98, .30, 2.28)), ('wingF', (-.62, .56, 2.27)), ('wingG', (-.66, .28, 2.45))]
root = np.array((-.66, .30, 2.17))
tv = np.stack([(np.array(t) - root) / np.linalg.norm(np.array(t) - root) for _, t in tipsF], 1); d = co2 - root; dist = np.linalg.norm(d, axis=1); wf = (d / np.maximum(dist, 1e-4)[:, None]) @ tv; which = wf.argmax(1)
for k, (name, tip) in enumerate(tipsF):
    f.chain(name, 'clavicleR', [tuple(root + (np.array(tip) - root) * .15), tip], stiff=.5)
    f.take((fr * (which == k) * ss(.07, .26, dist)).astype(np.float32), {name + '1': 1.0})

# ---- face: under the brow ridge the stone face stays with the head; chin, lower lip and the top of the beard drop with the jaw --------------
f.bone('face_jaw', 'head', (0, -.08, 2.285))
for s, sg in (('L', 1), ('R', -1)):
    f.bone('face_brow' + s, 'head', (.22 * sg, -.17, 2.368)); f.bone('face_lid' + s, 'head', (.056 * sg, -.17, 2.345)); f.bone('face_mouth' + s, 'head', (.07 * sg, -.20, 2.245))
front = is_main & (Y < -.12)
rigid((nkey_all == 2000), 'face_jaw')
def soft(bone, centre, rad, amount, mask):
    d = np.sqrt((((co2 - np.array(centre)) / rad) ** 2).sum(1)); got = f.w['head'] * (np.minimum(1, amount * np.exp(-d * d * 1.5)) * mask).astype(np.float32)
    f.w['head'] = f.w['head'] - got; f.w[bone] = f.w.get(bone, 0) + got
for s, sg in (('L', 1), ('R', -1)):
    soft('face_brow' + s, (.075 * sg, -.20, 2.376), (.085, .09, .045), 1.4, (front * (X * sg > .006) * ss(2.342, 2.384, Z)).astype(np.float32))      # fading down to the eye: no fold
    soft('face_mouth' + s, (.07 * sg, -.22, 2.243), (.035, .05, .022), .7, front & (X * sg > .02))

f.co = co2

# ---- the forearm stones ride a stiff bone of their own: view.gd spreads the wrist's roll over every vertex of foreArm, which would wring the rock
for s_, sg in (('L', 1), ('R', -1)):
    f.chain('pantsArm' + s_, 'foreArm' + s_, [(.87 * sg, .24, 2.035), (1.11 * sg, .25, 2.03)], stiff=1.0)
    w_ = f.w.pop('foreArm' + s_, None)
    if w_ is not None: f.add('pantsArm' + s_ + '1', w_)

# ---- files ---------------------------------------------------------------------------------------------------------------------------------
calm = np.zeros(N, np.float32); calm[is_main & (np.abs(X) < .14) & (Y < -.1) & (Z > 2.34) & (Z < 2.42)] = .6                                   # plates are rigid; only chains and the face are softened
soft_v = (part2 == 4) | (part2 == 5) | pick(fern) | (part2 == 2); calm[soft_v] = .5; calm[(np.abs(np.abs(X) - .056) < .045) & (Z > 2.30) & (Z < 2.36) & (Y < -.1)] = 0
f.co = co2
f.finish(calm)
handy = np.array([b_.startswith(('hand', 'index', 'middle', 'ring', 'pinky', 'thumb', 'fingers', 'weapon')) for b_ in f.order])
turn = (f.v4 * handy[f.o4]).sum(1)                                # how much of each vertex belongs to a hand
moved = roll(co2.astype(np.float64), turn).astype(np.float32); moved[:, 1] += SHIFT
# the head sits a little forward and higher than it was generated, so the face clears the shoulder rocks in the fight camera
HEAD = np.array((0, -.085, .05), np.float32)
def headfield(p): return 1 - ss(1.0, 1.9, np.linalg.norm((p - (0, -.15, 2.27)) / (.22, .26, .19), axis=-1))
shift = (headfield(co2)[:, None] * HEAD[None]).astype(np.float32)
def lowfield(p): return .42 * np.maximum(0, p[..., 2] - 2.03) * ss(.22, .42, -p[..., 0]) * (1 - ss(.80, .95, -p[..., 0]))          # the camera-side shoulder
shift[:, 2] -= lowfield(co2).astype(np.float32)
froot = np.array((-.66, .30, 2.17)); fern_low = float(lowfield(froot))
free_ = pick(fern) * ss(.08, .22, np.linalg.norm(co2 - froot, axis=1))        # the fern's fronds ride down whole, its root stays with the rock
shift[:, 2] = shift[:, 2] * (1 - free_) - fern_low * free_
for i in range(12):                                               # beads move whole, or they turn into eggs
    shift[bead_m[i]] = headfield(beads[i]) * HEAD - np.array((0, 0, lowfield(beads[i])))
moved += shift
for b_ in f.order:
    if b_ == 'neck' or b_ == 'head' or b_.startswith(('face_', 'hairA', 'hairB', 'hairC')):
        here_ = np.array((f.J[b_].x, f.J[b_].y - SHIFT, f.J[b_].z)); f.J[b_] = f.J[b_] + Vector(tuple(float(q) for q in HEAD * headfield(here_)))
    if b_.startswith(('wingD', 'wingE', 'wingF', 'wingG')): f.J[b_] = f.J[b_] - Vector((0, 0, fern_low))
me.vertices.foreach_set('co', moved.astype(np.float32).ravel()); me.update()
f.co = co; f.tri = tri; f.uv = loopuv.reshape(-1, 2); f.lids((.9, .4)); f.lid_offset = tuple(float(q) for q in np.array((0, SHIFT, 0)) + HEAD)
print('beads', [int(m.sum()) for m in bead_m], 'paper', int(paper.sum()), 'cloth', int(apron.sum()), 'tassel', int(tassel.sum()), 'beard', int(beard.sum()), 'pine', int(pine.sum()), 'fern', int(fern.sum()))
f.export(emit='emit', emit_strength=1.0, inner='gozan_inner')
