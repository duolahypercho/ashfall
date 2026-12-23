# blender -b -P fix_hitman.py   Repairs on the baked maps: the suit reads as fine wool (matte, no leather pebble, no shiny streaks), the light flecks under
# both eyes go, the dotted grain comes off the hair, and teeth and mouth colours are painted into an unused corner (facelib). Then mask_hitman.py, strands.py hitman.
import numpy as np, os, sys, json
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import *
import facelib
W = os.path.join(here, 'work', 'hitman'); base, P, nrm, rm, ao = [load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]
ok = np.abs(P).sum(2) > 1e-6; X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(base, 0, 1) ** (1 / 2.2); mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4); lum = s.mean(2)

black_is_real = (Z > 1.73) & (Z < 1.76) & (np.abs(X) < .08) & (Y < 0)
out, nrm, rm, ao = basic_repairs(base.copy(), nrm, rm, ao, ok, black_is_real)

# ---- the suit (jacket, waistcoat, trousers): wool
headbox = (Z > 1.645) & (np.abs(X) < .12)
suit = ok & (lum < .42) & (sat < .3) & (Z > .085) & (np.abs(X) < .735) & ~headbox
suit &= ~((Z > 1.565) & (np.abs(X) < .045) & (Y < .0))              # under the chin and behind the knot                                  # collar and neck shadow
# the shoulder tops came out as pebbled leather with a glint along the seam: smoothed further, the glint pulled down to the cloth's tone
pads = ok & (Z > 1.47) & (Z < 1.64) & (np.abs(X) > .08) & (np.abs(X) < .34) & (lum < .65) & (sat < .3)
suit |= pads
low = blur(out, suit, 3); big = blur(out, suit, 28)
worn = blur(out, pads, 9); low[pads] = worn[pads]
cloth = np.median(out[suit].reshape(-1, 3), 0); low = np.minimum(low, cloth * 1.35); big = np.minimum(big, cloth * 1.2)
tone = big + (low - big) * .8                                              # folds stay, leather speckle goes
weave = noise(P * 1100.0); fibre = noise(P * 420.0 + 17.0)
twill = np.sin((X + Z * .9 + Y * .4) * (2 * np.pi / .0026)) * (.55 + .9 * noise(P * 160.0 + 3.0))       # a faint diagonal weave, uneven like a real one
out[suit] = np.clip(tone * 1.55 * (1 + .12 * (weave - .5) + .08 * (fibre - .5) + .055 * twill)[..., None], 0, 1)[suit]       # charcoal, so the folds read from the fight camera
n2 = blur(nrm, suit, 3); n2[pads] = blur(nrm, pads, 8)[pads]; n2[..., 0] += (noise(P * 900.0 + 5.0) - .5) * .05; n2[..., 1] += (noise(P * 900.0 + 31.0) - .5) * .05; nrm[suit] = n2[suit]
rm[suit] = np.stack([.83 + .08 * (weave - .5) - .03 * twill, np.zeros_like(weave), np.zeros_like(weave)], -1)[suit]

# ---- collar and lapel edges: along the seam between shirt and suit the folded normals and the occlusion are calmed
area = ok & (np.abs(X) < .105) & (Z > 1.30) & (Z < 1.61) & (Y < .005)
cs = np.clip(out, 0, 1) ** (1 / 2.2); cl = cs.mean(2); red = (cs[..., 0] > cs[..., 1] * 1.35) & (cs[..., 0] > .18); skinlike = (cs[..., 0] > cs[..., 2] * 1.12) & (cs.max(2) - cs.min(2) > .09)
area &= ~red & ~skinlike
pa = P[area]; light = cl[area] > .50; VOX = .0016; o = pa.min(0) - 10 * VOX; q = (pa - o) / VOX; dim = tuple((q.max(0) + 12).astype(int))
acc = np.zeros(dim + (5,), np.float64); ij = tuple(q.astype(int).T)
np.add.at(acc[..., 0], ij, 1.0); np.add.at(acc[..., 1], ij, light.astype(np.float64))
for k in range(3): np.add.at(acc[..., 2 + k], ij, out[area][:, k] * light)
for ax in (0, 1, 2, 0, 1, 2): acc = sum(np.roll(acc, d, ax) for d in (-1, 0, 1)) / 3
v = acc[ij]; share = v[:, 1] / np.maximum(v[:, 0], 1e-12); white = v[:, 2:5] / np.maximum(v[:, 1:2], 1e-12)
seam = (share > .08) & (share < .97); band = np.zeros_like(ok); band[area] = seam
rm[..., 0][band] = .84; ao[band] = np.maximum(ao[band], .75); calm = blur(nrm, ok, 5); nrm[band] = nrm[band] * .35 + calm[band] * .65
shirt = np.zeros_like(ok); shirt[area] = share > .55; ao[shirt] = np.maximum(ao[shirt], .68)
print('seam', int(band.sum()))

# ---- the collar ring (collar against neck and jacket): the seam is redrawn along the mesh itself. Each point of the surface votes shirt, jacket or skin,
# the votes are smoothed over neighbouring points only, so no other layer mixes in; the folded normals and the black occlusion of the crease go
import bpy
bpy.ops.wm.open_mainfile(filepath=os.path.join(W, 'low.blend')); me = bpy.data.objects['hitman'].data; nv, nf = len(me.vertices), len(me.polygons)
co = np.empty(nv * 3, np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
tri = np.empty(nf * 3, np.int32); me.loops.foreach_get('vertex_index', tri); tri = tri.reshape(nf, 3)
tuv = np.empty(nf * 6, np.float32); me.uv_layers[0].data.foreach_get('uv', tuv); tuv = tuv.reshape(nf, 3, 2)
H, WD = out.shape[:2]
def kinds(c):                                                   # shares: skin, shirt, jacket (the red tie counts for none)
    c = np.clip(c, 0, 1) ** (1 / 2.2); l = c.mean(-1); red = (c[..., 0] > c[..., 1] * 1.35) & (c[..., 0] > .18) & (c[..., 2] < c[..., 1] * 1.25)
    skin = (c[..., 0] > c[..., 2] * 1.12) & (c.max(-1) - c.min(-1) > .09) & ~red
    return np.stack([skin, ~skin & ~red & (l > .47), ~skin & ~red & (l <= .47)], -1).astype(np.float32), red
cen = co[tri].mean(1); ring = (np.abs(cen[:, 0]) < .115) & (cen[:, 2] > 1.485) & (cen[:, 2] < 1.64) & (cen[:, 1] > -.12) & (cen[:, 1] < .11)
ids = np.nonzero(ring)[0]; B = np.array([[a, b, 6 - a - b] for a in range(1, 6) for b in range(1, 6 - a)], np.float32) / 6
pts = np.einsum('kj,njc->nkc', B, tuv[ids]); px = out[np.clip((pts[..., 1] * H).astype(int), 0, H - 1), np.clip((pts[..., 0] * WD).astype(int), 0, WD - 1)]
fv = kinds(px)[0].mean(1); V = np.zeros((nv, 3), np.float32); cnt = np.zeros(nv, np.float32)
for k in range(3): np.add.at(V, tri[ids, k], fv); np.add.at(cnt, tri[ids, k], 1)
V /= np.maximum(cnt, 1)[:, None]
ed = np.unique(np.sort(np.concatenate([tri[ids][:, [0, 1]], tri[ids][:, [1, 2]], tri[ids][:, [2, 0]]]), 1), axis=0); deg = np.maximum(np.bincount(ed.ravel(), minlength=nv), 1)[:, None]
for _ in range(9):
    q = np.zeros_like(V); np.add.at(q, ed[:, 0], V[ed[:, 1]]); np.add.at(q, ed[:, 1], V[ed[:, 0]]); V += (q / deg - V) * .55 * (cnt > 0)[:, None]
vote = np.zeros((H, WD, 3), np.float32); done = np.zeros((H, WD), bool)
for f in ids:
    t = tuv[f] * [WD, H]; lo = np.maximum(np.floor(t.min(0) - 3).astype(int), 0); hi = np.minimum(np.ceil(t.max(0) + 3).astype(int), [WD - 1, H - 1])
    jj, ii = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1)); q = np.stack([jj + .5, ii + .5], -1) - t[0]
    e1, e2 = t[1] - t[0], t[2] - t[0]; den = e1[0] * e2[1] - e1[1] * e2[0]
    if abs(den) < 1e-9: continue
    b1 = (q[..., 0] * e2[1] - q[..., 1] * e2[0]) / den; b2 = (e1[0] * q[..., 1] - e1[1] * q[..., 0]) / den; b0 = 1 - b1 - b2
    m = (np.minimum(np.minimum(b0, b1), b2) > -.12) & ~done[ii, jj]
    if not m.any(): continue
    bb = np.clip(np.stack([b0[m], b1[m], b2[m]], -1), 0, 1); bb /= bb.sum(1, keepdims=True); vote[ii[m], jj[m]] = bb @ V[tri[f]]
    done[ii[m], jj[m]] = np.minimum(np.minimum(b0[m], b1[m]), b2[m]) >= -1e-4
ringt = ok & (vote.sum(2) > .05) & (np.abs(X) < .112) & (Z > 1.487) & (Z < 1.637) & (Y > -.12) & (Y < .11)
amt = ringt * ss(1.522, 1.540, Z) * (1 - ss(1.622, 1.637, Z)) * (1 - ss(.082, .098, np.abs(X)))      # the collar band only: the lapels below keep their own edge
now, red = kinds(out); amt = amt * ~red
amt *= 1 - np.clip(blur(red[..., None].astype(np.float32), ok, 4)[..., 0] * 3, 0, 1)
# at the front and sides of the neck the collar is all there is: no jacket can win there, so no dark stub is left between collar and skin
front = (1 - ss(.046, .054, np.abs(X))) * ss(1.550, 1.562, Z) * (1 - ss(.012, .03, Y))
front = np.maximum(front, (1 - ss(.061, .066, np.abs(X))) * ss(1.570, 1.578, Z) * (1 - ss(.042, .055, Y)))          # the fold under the collar beside the neck
vote[..., 2] *= 1 - front; vote[..., 1] += front * 1e-3
vs = vote / np.maximum(vote.sum(2, keepdims=True), 1e-6); win = ss(-.07, .07, vs - np.stack([np.maximum(vs[..., 1], vs[..., 2]), np.maximum(vs[..., 0], vs[..., 2]), np.maximum(vs[..., 0], vs[..., 1])], -1))
win /= np.maximum(win.sum(2, keepdims=True), 1e-6)
tones = [np.median(out[ringt & (now[..., k] > 0)], 0) for k in range(3)]
new = out.copy()
for k in range(3):                                              # a texel of the winning kind keeps its own shading, a stray one takes that kind's tone
    new += (win[..., k] * (1 - now[..., k]))[..., None] * (tones[k] - out)
out = out * (1 - amt[..., None]) + new * amt[..., None]
nrm = nrm * (1 - .88 * amt[..., None]) + np.array([.5, .5, 1], np.float32) * .88 * amt[..., None]
ao = np.where(amt[..., None] > 0, ao + (np.maximum(ao, .86) - ao) * amt[..., None], ao)
rm[..., 0] = rm[..., 0] * (1 - amt) + np.where(win[..., 2] > .5, .84, np.where(win[..., 1] > .5, .72, rm[..., 0])) * amt
print('collar ring triangles', len(ids), 'texels', int((amt > .5).sum()), 'tones', [t.round(3).tolist() for t in tones])

# ---- light flecks under the eyes
for sg in (1, -1):
    area = ok & (np.abs(X - sg * .045) < .030) & (Z > 1.698) & (Z < 1.7365) & (Y < -.0)
    q = np.stack([np.ones(area.sum()), (X[area] - sg * .045) * 30, (Z[area] - 1.72) * 30, ((X[area] - sg * .045) * 30) ** 2, ((Z[area] - 1.72) * 30) ** 2, (X[area] - sg * .045) * (Z[area] - 1.72) * 900], 1)
    col = np.clip(out[area], 0, 1) ** (1 / 2.2); keep = np.ones(len(q), bool)
    for _ in range(6):                                          # a smooth skin tone fitted through everything that is not a fleck or a lash
        C = np.linalg.lstsq(q[keep], col[keep], rcond=None)[0]; d = (col - q @ C).mean(1); keep = (d < .03) & (d > -.06)
    fit = q @ C; d = (col - fit).mean(1)
    spot = np.sqrt(((X[area] - sg * .047) / .024) ** 2 + ((Z[area] - 1.724) / .0125) ** 2); w = (ss(.022, .055, d) * (1 - ss(.4, 1.0, spot)) * (1 - ss(-.032, -.012, Y[area])))[:, None]      # fades out toward the temple, no edge on the cheek
    grain = (noise(P[area] * 1500.0) - .5)[:, None] * .035
    out[area] = np.clip(col * (1 - w) + (fit + grain) * w, 0, 1) ** 2.2
    flat = blur(nrm, ok, 3)[area]; nrm[area] = nrm[area] * (1 - w) + flat * w
    print('flecks', sg, int((w[:, 0] > .3).sum()))

# ---- hair: the dotted grain comes off, strands.py combs strands in afterwards
face = (np.abs(X) < .066) & (Y < -.0) & (Z < 1.80)
hair = ok & (Z > 1.66) & (sat < .25) & (lum < .6) & ~face & ((Z > 1.70) | (Y > .06))
soft = blur(out, hair, 6); n2 = blur(nrm, hair, 5)
out[hair] = soft[hair] + (out - soft)[hair] * .3; nrm[hair] = n2[hair]; rm[..., 0][hair] = .55

eb = ok & (np.abs(X) < .058) & (np.abs(X) > .012) & (Z > 1.73) & (Z < 1.757) & (Y < -.015)
out[eb] = np.clip(out + (out - blur(out, eb, 5)) * .45, .002, 1)[eb]

# ---- the lock on his right forehead: its tip was painted as skin. Whatever stands in front of the forehead there is hair
area = ok & (X < -.036) & (X > -.060) & (Z > 1.762) & (Z < 1.800) & (Y < -.005)
from mathutils import Vector; from mathutils.bvhtree import BVHTree
near = (np.abs(cen[:, 0] + .048) < .03) & (cen[:, 2] > 1.74) & (cen[:, 2] < 1.82) & (cen[:, 1] < .02); tree = BVHTree.FromPolygons([Vector(c) for c in co], tri[near].tolist()); into = Vector((.55, .83, 0)).normalized()
def behind(p):                                                  # skin behind this point: the ray inward leaves the lock and enters the forehead
    p = Vector(p) + into * .0002
    for _ in range(4):
        h, n, _, d = tree.ray_cast(p, into, .010)
        if h is None: return False
        if n.dot(into) < -.05: return True
        p = h + into * .0001
    return False
lock = np.zeros_like(ok); lock[area] = [behind(p) for p in P[area]]; low = P[lock]; low = low[low[:, 2] < np.quantile(low[:, 2], .04)]; end = low.mean(0); far = np.sqrt(((P - end) ** 2 * [1, 1, .6]).sum(2)); lock |= area & (far < .0046) & (Y < end[1] + .0012)      # the very tip rests on the skin
over = blur(lock[..., None].astype(np.float32), ok, 2)[..., 0]; lock = over > .5
dark = np.median(out[ok & (np.abs(X + .050) < .008) & (Z > 1.80) & (Z < 1.82) & (Y < -.01) & (lum < .45)], 0)
w = ss(.3, .7, over)[..., None]; streak = (.8 + .4 * noise(np.stack([X * 1900, Y * 1900, Z * 160], -1)))[..., None]
out = out * (1 - w) + dark * streak * w; rm[..., 0] = rm[..., 0] * (1 - w[..., 0]) + .5 * w[..., 0]; nrm = nrm * (1 - .7 * w) + np.array([.5, .5, 1], np.float32) * .7 * w
np.save(os.path.join(W, "lock.npy"), lock); print("lock", int(lock.sum()), "tone", dark.round(3).tolist())

# ---- under the ears: the ragged little flaps are smoothed away in rig_hitman.py; their outlines go here
neck = ok & (np.abs(X) > .045) & (np.abs(X) < .080) & (Z > 1.655) & (Z < 1.6965) & (Y > .034) & (Y < .086)
cs = np.clip(out, 0, 1) ** (1 / 2.2); skinny = (cs[..., 0] > cs[..., 2] * 1.12) & (cs.max(2) - cs.min(2) > .07)
for sg in (1, -1):
    m = neck & (X * sg > 0); k = m & skinny & (cs.mean(2) > .40); f = lambda e: np.stack([np.ones(e.sum()), Y[e] - .06, Z[e] - 1.675], 1)
    C = np.linalg.lstsq(f(k), cs[k], rcond=None)[0]; fit = f(m) @ C
    w = (ss(.034, .042, Y[m]) * (1 - ss(.070, .080, Y[m])) * ss(1.655, 1.663, Z[m]) * (1 - ss(1.6925, 1.6965, Z[m])))[:, None]; w = w * np.where(skinny[m] | (Y[m] < .066), 1, 0)[:, None]
    out[m] = np.clip(cs[m] * (1 - w) + (fit + (noise(P[m] * 1500.0) - .5)[:, None] * .02) * w, 0, 1) ** 2.2
    nrm[m] = nrm[m] * (1 - w) + np.array([.5, .5, 1], np.float32) * w; ao[m] = ao[m] * (1 - w) + np.maximum(ao[m], .9) * w; print("neck", sg, int(m.sum()), int(k.sum()))

uv = facelib.patches(out, rm, nrm, P)
json.dump(uv, open(os.path.join(W, 'facepatch.json'), 'w'))
for n, a in (('base_fixed', out), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao)): save(W, n, a)
print('suit texels', int(suit.sum()), 'hair', int(hair.sum()))
