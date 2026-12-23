# blender -b -P rig_enma.py   work/enma/low.blend + repaired textures -> work/enma/rigged.blend and ../enma/enma.glb
# The oni's own joints, a mane in chains around a firm head, torn trouser rags on the thighs, two rope tassels, a jaw that opens, a shoulder plate that rides between
# collarbone and upper arm. Three clawed fingers: index, middle, ring (the pinky bones lie beside the ring finger and carry nothing).
import os, sys, math, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib_enma import *

f = Fighter('enma'); f.read()
co = f.co; x, y, z = co.T; ax = np.abs(x); n = f.n
SHIFT = -.27                                                     # body axis over the origin
f.skeleton([('root', 0, -SHIFT, 0), ('hips', 0, .27, 1.22), ('spine', 0, .27, 1.38), ('chest', 0, .28, 1.55), ('neck', 0, .27, 1.86), ('head', 0, .22, 1.97),
    ('clavicle', .08, .27, 1.76), ('upperArm', .40, .30, 1.73), ('foreArm', .66, .325, 1.705), ('hand', .935, .325, 1.705),
    ('fingersA', 1.06, .328, 1.718), ('fingersB', 1.128, .328, 1.705), ('thumb', .97, .28, 1.69), ('weapon', 1.012, .325, 1.665),
    ('index1', 1.055, .268, 1.715), ('index2', 1.12, .263, 1.702), ('index3', 1.170, .263, 1.690), ('middle1', 1.06, .330, 1.720), ('middle2', 1.130, .328, 1.706), ('middle3', 1.185, .328, 1.692),
    ('ring1', 1.055, .390, 1.715), ('ring2', 1.118, .392, 1.700), ('ring3', 1.167, .394, 1.688), ('pinky1', 1.05, .405, 1.712), ('pinky2', 1.11, .408, 1.698), ('pinky3', 1.155, .410, 1.688),
    ('thumb1', .958, .283, 1.690), ('thumb2', 1.010, .235, 1.665), ('thumb3', 1.052, .214, 1.635),
    ('thigh', .165, .275, 1.17), ('shin', .248, .265, .71), ('foot', .295, .325, .19), ('toe', .315, .14, .065)], SHIFT)
J = f.J; add = f.add

base_v = f.sample(f.base); mx, mn = base_v.max(1), base_v.min(1); sat = (mx - mn) / np.maximum(mx, 1e-3)
hairv = f.spread(f.sample(np.load(f.W + 'hairtex.npy').astype(np.float32), False)[:, 0], 5)
armr = np.sqrt((y - .31) ** 2 + (z - 1.72) ** 2)

# ---- what is what -------------------------------------------------------------------------------------------------------------------------
face_box = (ax < .13) & (y < .19) & (z > 1.90) & (z < 2.13)
hairness = ss(.3, .65, hairv) * ~((ax < .09) & (y < .14) & (z > 1.94) & (z < 2.04))
guard = (x > .27) & (x < .62) & (z > 1.62) & (armr > .155) & (z < 2.02) & (hairness < .5)
guard_s = np.clip(f.spread(guard.astype(np.float32), 4) * 1.25 - .1, 0, 1) * (1 - hairness)
tassel = (ax > .03) & (ax < .17) & (y < .022) & (z > .93) & (z < 1.26)
thick = f.thickness((z < 1.22) & (z > .40) & (ax < .65))
rag = (thick < .05) & (z < 1.22) & (z > .40) & ~tassel
rag = (f.spread(rag.astype(np.float32), 3) > .45) & (z < 1.22) & ~tassel

# ---- body ---------------------------------------------------------------------------------------------------------------------------------
limb = ss(-.07, .07, ax - (.43 + .45 * np.maximum(0, 1.66 - z))) * ss(1.40, 1.50, z) * (1 - hairness)
low = 1 - ss(1.14, 1.30, z - .25 * np.clip(ax - .12, 0, .12)); low = np.where(tassel, 0, low)
trunk = (1 - limb) * (1 - low)
hs, sc = ss(1.30, 1.46, z), ss(1.46, 1.66, z)
neck_w = ss(1.82, 1.91, z) * (ax < .2); head_w = ss(1.91, 2.00, z + np.clip(.15 - y, 0, .05))
beard = (hairness > .3) & (y < .16) & (ax < .17) & (z < 1.96) & (z > 1.70)
head_w = np.where(beard, ss(1.72, 1.93, z), head_w); neck_w = np.where(beard, ss(1.68, 1.82, z), neck_w)
head_w = np.where((hairness > .3) & ~beard, ss(1.90, 2.08, z), head_w); neck_w = np.where((hairness > .3) & ~beard, ss(1.84, 2.02, z), neck_w)
upper = np.maximum(neck_w, head_w)
clav = .6 * ss(.10, .34, ax) * ss(1.58, 1.74, z) * (1 - upper) * (1 - hairness)
add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - upper) * (1 - clav))
add('neck', trunk * upper * (1 - head_w)); add('head', trunk * head_w)
fing = [('index', .266), ('middle', .329), ('ring', .392)]
for s, sg in (('L', 1), ('R', -1)):
    side = ss(-.02, .02, x * sg); on = (x * sg > 0).astype(np.float32); P = np.stack([ax, y + SHIFT, z], 1)
    add('clavicle' + s, trunk * hs * sc * clav * on)
    el = ss(-.065, .065, ax - .665); wr = ss(.945, .975, ax); arm = limb * on
    add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
    a, b, c = (np.array(J['thumb%dL' % k]) for k in (1, 2, 3)); tip = c + (c - b) / np.linalg.norm(c - b) * .04
    def seg(p0, p1):
        t = np.clip((P - p0) @ (p1 - p0) / ((p1 - p0) @ (p1 - p0)), 0, 1); return np.linalg.norm(P - p0 - t[:, None] * (p1 - p0), axis=1), t
    d1, t1 = seg(a, b); d2, t2 = seg(b, c); d3, t3 = seg(c, tip)
    dt = np.minimum(np.minimum(d1 + .006, d2), d3); th = (1 - ss(.036, .052, dt)) * ss(.245, .225, y - .035 * ss(1.0, .96, ax)) * ss(.955, .985, ax)
    along_t = np.where((d1 < d2) & (d1 < d3), t1, np.where(d2 < d3, 1 + t2, 2 + t3))
    k1, k2 = ss(.85, 1.15, along_t), ss(1.85, 2.15, along_t)
    add('thumb1' + s, hand * th * (1 - k1)); add('thumb2' + s, hand * th * k1 * (1 - k2)); add('thumb3' + s, hand * th * k1 * k2)
    rest = hand * (1 - th); lane = np.argmin(np.abs((y - .0)[:, None] - np.array([q[1] for q in fing])), 1); kn = np.zeros(n, np.float32)
    for i, (nm, yy) in enumerate(fing):
        jx = [J[nm + str(q) + 'L'].x for q in (1, 2, 3)]; m = rest * (lane == i); k = [ss(-.02, .02, ax - jx[0]), ss(-.012, .012, ax - jx[1]), ss(-.010, .010, ax - jx[2])]
        add(nm + '1' + s, m * k[0] * (1 - k[1])); add(nm + '2' + s, m * k[1] * (1 - k[2])); add(nm + '3' + s, m * k[2]); kn += (lane == i) * k[0]
    add('hand' + s, rest * (1 - kn))
    leg = low * side; knee = 1 - ss(.62, .82, z); ank = 1 - ss(.15, .25, z - .25 * np.clip(.30 - y, 0, .15)); toe = ss(.19, .13, y) * (z < .15)
    add('thigh' + s, leg * np.where(rag, 1.0, 1 - knee)); add('shin' + s, leg * np.where(rag, 0.0, knee * (1 - ank)))
    add('foot' + s, leg * np.where(rag, 0.0, knee * ank * (1 - toe))); add('toe' + s, leg * np.where(rag, 0.0, knee * ank * toe))

# ---- torn rags: three sheets-worth of chains around each thigh ------------------------------------------------------------------------------
names = {1: ('clothA', 'clothB', 'clothC'), -1: ('clothD', 'clothE', 'clothF')}
for s, sg in (('L', 1), ('R', -1)):
    F, O, B = names[sg]
    paths = {F: [(.17 * sg, .07, 1.13), (.22 * sg, .045, .93), (.27 * sg, .035, .74), (.30 * sg, .03, .53)],
             O: [(.34 * sg, .28, 1.13), (.39 * sg, .28, .93), (.42 * sg, .28, .74), (.42 * sg, .28, .53)],
             B: [(.18 * sg, .49, 1.13), (.23 * sg, .52, .93), (.27 * sg, .54, .74), (.29 * sg, .54, .53)]}
    f.chain(F, 'thigh' + s, paths[F], stiff=.45, tie=O); f.chain(O, 'thigh' + s, paths[O], stiff=.45, tie=B); f.chain(B, 'thigh' + s, paths[B], stiff=.45)
    m = rag & (x * sg > 0)
    parts, _ = f.along(list(paths.items()), m, sigma=.06)
    f.take(m * .72 * ss(1.12, .88, z) * ss(.02, .09, ax), parts)

# ---- rope tassels --------------------------------------------------------------------------------------------------------------------------
for nm, sg in (('tailA', 1), ('tailB', -1)):
    path = [(.095 * sg, .02, 1.29), (.097 * sg, -.028, 1.19), (.098 * sg, -.035, 1.09), (.10 * sg, -.04, .96)]
    f.chain(nm, 'hips', path, stiff=.3)
    m = tassel & (x * sg > 0); parts, _ = f.along([(nm, path)], m)
    for b in f.w: f.w[b] = np.where(m, 0, f.w[b])
    free = ss(1.265, 1.16, z)
    add('hips', m * (1 - free))
    for b, v in parts.items(): add(b, m * free * v)

# ---- the mane ------------------------------------------------------------------------------------------------------------------------------
mane = [  # name, parent, path, stiffness
    ('hairA', 'chest', [(0, .52, 1.98), (0, .61, 1.76), (0, .62, 1.54), (0, .57, 1.30)], .25),
    ('hairB', 'chest', [(.21, .50, 1.95), (.26, .56, 1.73), (.28, .54, 1.52), (.27, .50, 1.33)], .25),
    ('hairC', 'chest', [(-.21, .50, 1.95), (-.26, .56, 1.73), (-.28, .54, 1.52), (-.27, .50, 1.33)], .25),
    ('hairD', 'head', [(.24, .28, 2.05), (.36, .31, 1.89), (.43, .34, 1.72)], .4),
    ('hairE', 'head', [(-.24, .28, 2.05), (-.36, .31, 1.89), (-.43, .34, 1.72)], .4),
    ('hairF', 'head', [(0, .36, 2.27), (0, .55, 2.20), (0, .70, 2.02)], .4),
    ('hairG', 'head', [(.22, .38, 2.18), (.34, .52, 2.06), (.40, .60, 1.86)], .35),
    ('hairH', 'head', [(-.22, .38, 2.18), (-.34, .52, 2.06), (-.40, .60, 1.86)], .35),
    ('hairI', 'chest', [(.11, .10, 1.88), (.14, .06, 1.77), (.17, .08, 1.65)], .55),
    ('hairJ', 'chest', [(-.11, .10, 1.88), (-.14, .06, 1.77), (-.17, .08, 1.65)], .55),
    ('hairK', 'head', [(0, .09, 1.90), (0, .05, 1.81), (0, .06, 1.71)], .55)]
for nm, par, path, st in mane: f.chain(nm, par, path, stiff=st)
m = hairness > .02
parts, u = f.along([(q[0], q[2]) for q in mane], m, sigma=.055)
core = np.sqrt((x / .27) ** 2 + ((y - .24) / .25) ** 2 + ((z - 2.08) / .24) ** 2)      # the firm mass around the skull
free = hairness * ss(.95, 1.45, core) * (.25 + .65 * ss(.05, .75, u)) * ~face_box
front = (y < .17) & (z < 1.95)
free = np.where(front, hairness * .8 * ss(1.93, 1.72, z), free)
f.take(free.astype(np.float32), parts)

# ---- face ------------------------------------------------------------------------------------------------------------------------------------
f.bone('face_jaw', 'head', (0, .17, 2.035))
for s, sg in (('L', 1), ('R', -1)):
    f.bone('face_brow' + s, 'head', (.065 * sg, .09, 2.115)); f.bone('face_lid' + s, 'head', (.048 * sg, .095, 2.093)); f.bone('face_mouth' + s, 'head', (.072 * sg, .095, 1.985))
ivory = (base_v[:, 0] > .58) & (base_v[:, 1] > .45)
box = (ax < .135) & (y < .175) & (z > 1.885) & (z < 2.075)
seed = np.zeros(n, np.int8)
seed[box & (z > 2.015) & (ax < .06) & (y < .13)] = 2; seed[box & (z > 2.045)] = 2; seed[box & (y > .15) & (z > 1.995)] = 2
seed[box & (ax < .055) & (y < .11) & (z < 1.952)] = 1; seed[box & ivory & (ax > .07) & (z < 2.04) & (z > 1.93) & (y < .13)] = 1
lab_ = f.grow(seed, box)
jaw = f.spread(((lab_ == 1) & box).astype(np.float32), 3)
jaw = np.maximum(jaw, box * (lab_ == 1) * 1.0 * (ivory))                       # teeth and tusks move as one
jaw *= ss(.175, .12, y)
jaw = np.maximum(jaw, .6 * beard * ss(1.78, 1.90, z) * (z < 1.93))
headw = f.w['head']; take_j = np.minimum(jaw, 1.0).astype(np.float32)
moved = (headw + f.w['neck'] * (z > 1.9)) * take_j
f.w['neck'] = f.w['neck'] * (1 - take_j * (z > 1.9)); f.w['head'] = headw * (1 - take_j); f.w['face_jaw'] = moved
def soft(bone, centre, rad, amount, mask):
    c = np.array(centre); d = np.sqrt((((co - c) / rad) ** 2).sum(1)); share = (amount * np.exp(-d * d * 1.5) * mask).astype(np.float32); got = f.w['head'] * share
    f.w['head'] = f.w['head'] - got; f.w[bone] = f.w.get(bone, 0) + got
for s, sg in (('L', 1), ('R', -1)):
    soft('face_brow' + s, (.065 * sg, .090, 2.125), (.055, .07, .042), .97, (x * sg > .006) & (z > 2.092))
    soft('face_mouth' + s, (.070 * sg, .095, 1.99), (.028, .045, .022), .7, (x * sg > .02) & ~ivory)

f.lids((.6, .35), tone_at=.025); f.lid_offset = (0, SHIFT, 0)

# ---- smooth, four strongest, files -----------------------------------------------------------------------------------------------------------
calm = np.ones(n, np.float32); calm[(ax > 1.0) & (z > 1.5)] = .15; calm[box] = .08; calm[(np.abs(ax - .048) < .032) & (z > 2.062) & (z < 2.108) & (y < .14)] = 0; calm[(z > 2.05) & (ax < .12) & (y < .16)] = .1
belt = (ss(1.215, 1.26, z) * ss(1.43, 1.38, z) * (ax < .42) * (1 - hairness) * ~tassel).astype(np.float32)      # the rope stays round the waist
lift = (.2 + .68 * ss(.30, .54, x)).astype(np.float32)                        # the plate: its neck end stays with the collarbone, its rim goes with the arm
f.finish(calm, fixed=[(belt, {'hips': .8, 'spine': .2}), (guard_s.astype(np.float32), {'clavicleL': 1 - lift, 'upperArmL': lift})])
print('rag vertices', int(rag.sum()), 'tassel', int(tassel.sum()), 'guard', int(guard.sum()), 'mane', int((hairness > .5).sum()), 'jaw', int((jaw > .5).sum()))
out_dir = np.stack([np.zeros(n), y - .31, z - 1.72], 1) / np.maximum(armr, 1e-3)[:, None]           # a little air under the plate
co2 = co + (out_dir * (.018 * guard_s)[:, None]).astype(np.float32); co2[:, 1] += SHIFT; f.me.vertices.foreach_set('co', co2.ravel()); f.me.update()
f.export(emit='emit', emit_strength=1.0)
