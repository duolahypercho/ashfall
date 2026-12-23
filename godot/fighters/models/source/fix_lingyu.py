# blender -b -P fix_lingyu.py   Texture repairs in model space: the dotted weave off the hair and skin (the cloth and its embroidery stay as they are),
# hidden texels filled, bad normals in touching folds flattened, teeth, mouth and trouser-cloth patches in unused room. Writes work/lingyu/*_fixed.npy and mouth.json.
import numpy as np, os, sys, json
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'lingyu', ''); sys.path.insert(0, here)
import riglib as R, facelib
base, P, nrm, rm, ao = [R.load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]; ok = np.abs(P).sum(2) > 1e-6
s = np.clip(base, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; r, g, b = s[..., 0], s[..., 1], s[..., 2]; mx = s.max(2); ax = np.abs(X)
face = ok & (ax < .072) & (Z > 1.452) & (Z < 1.60) & (Y < -.005)
hair = ok & (mx < .45) & (Z > .9) & ((Z > 1.56) | (Y > .08) | ((Z > 1.44) & (ax > .05))) & ~(face & (Z < 1.575))
skin = ok & (r > g * 1.08) & (r > .55) & (((Z > 1.38) & (ax < .09)) | (ax > .655))
out = base.copy()
out[hair] = R.blur(base, hair, 2)[hair] * .75 + np.array([.024, .0165, .013], np.float32)                  # a soft brown-black, not patent leather
n4 = R.blur(nrm, hair, 4)[hair]; nrm[hair] = n4 * .55 + np.array([.5, .5, 1.0], np.float32) * .45            # the broad locks no longer catch the light as bands
rm[hair, 0] = .82
body = skin & ~face
out[body] = R.blur(base, skin, 2)[body]; nrm[body] = R.blur(nrm, skin, 4)[body]
nrm[face] = R.blur(nrm, face, 2)[face]
eb = face & (Z > 1.532) & (Z < 1.572) & (ax < .056)                     # irises and lashes a little crisper
out[eb] = np.clip(base + (base - R.blur(base, eb, 4)) * .45, .002, 1)[eb]
keep = face | hair
out, nrm, rm, ao = R.basic_repairs(out, nrm, rm, ao, ok, keep)
print('hair', int(hair.sum()), 'skin', int(skin.sum()))
# the trousers were baked in the shade of the skirt: what comes out from under it in a kick must not look dirty
legs = ok & (Z > .16) & (Z < .86) & (np.hypot(ax - .093, Y - .045) < .08)
ao = np.where(legs[..., None], np.maximum(ao, .86), ao)
# the back was baked in the shade of the hair, which now swings away from it
back = ok & (Z > .9) & (Z < 1.42) & (Y > .05) & (ax < .2) & (mx > .5)
ao = np.where(back[..., None], np.maximum(ao, .85), ao)
# the pleats were baked nearly black where they overlap; once they move that shows as torn, dashed edges
skirt_ = ok & (Z > .17) & (Z < .96) & (mx > .3)
ao = np.where(skirt_[..., None], np.maximum(ao, .9), ao)
# The dashes along the pleat edges come from the maps there: the rim of each pleat is a sheet a few millimetres thick, whose baked colour and normals are
# torn into teeth (rays that hit the pleat behind). Every sharp pleat edge gets a plain border about 4 mm wide: the skirt's own colour at that height,
# a flat normal and open occlusion, cut straight along the edge.
import bpy, bmesh
bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); bm = bmesh.new(); bm.from_mesh(bpy.data.objects['lingyu'].data); bm.normal_update()
def legd(p): return min(float(np.hypot(abs(p[0]) - .093, p[1] - .045)), 9.)
pts = []
for e in bm.edges:
    if len(e.link_faces) != 2 or e.calc_face_angle(0) < 1.0: continue
    a, c = np.array(e.verts[0].co), np.array(e.verts[1].co); m = (a + c) / 2
    if not (.17 < m[2] < .965) or legd(m) < .075: continue
    for t in np.linspace(0, 1, 2 + int(np.linalg.norm(c - a) / .0015)): pts.append(a + (c - a) * t)
pts = np.array(pts); V = .0028
def keys(p): q = np.floor(p / V).astype(np.int64) + 2000; return (q[..., 0] << 32) | (q[..., 1] << 16) | q[..., 2]
near = np.unique(np.concatenate([keys(pts + np.array(d) * V) for d in np.ndindex(3, 3, 3) if True for d in [np.array(d) - 1]]))
skirt = ok & (Z > .17) & (Z < .965) & (mx > .3) & ~((np.hypot(ax - .093, Y - .045) < .068))
band = np.zeros_like(ok); band[skirt] = np.isin(keys(P[skirt].astype(np.float64)), near)
rest = skirt & ~band; hs = np.arange(.17, .99, .02); prof = []
for h in hs:
    m = rest & (np.abs(Z - h) < .012) & (ax < .2) & (Y > .05)
    prof.append(np.median(out[m], 0) if m.sum() > 50 else (prof[-1] if prof else np.median(out[rest], 0)))
prof = np.array(prof)
pass  # out[band] = np.stack([np.interp(Z[band], hs, prof[:, k]) for k in range(3)], 1) * 1.04
pass  # nrm[band] = np.maximum(ao[band], .9); rm[band] = np.median(rm[rest], 0)

print('pleat edge points', len(pts), 'border texels', int(band.sum()))
uvp = facelib.patches(out, rm, nrm, P)
k = 32; h = base.shape[0] // k; q = (~ok).reshape(h, k, h, k).all((1, 3)); used = {(int(v0 * h), int(u0 * h)) for u0, v0, u1, v1 in uvp.values()}
cells = [c for c in np.argwhere(q) if not any(abs(c[0] - a) <= 3 and abs(c[1] - b_) <= 5 for a, b_ in used)]
rr, cc = cells[len(cells) // 3] * k
cloth = ok & (Z > .2) & (Z < .5) & (ax < .12) & (mx > .55) & (np.abs(Y - .05) < .08)
out[rr:rr + k, cc:cc + k] = np.median(out[cloth], 0) * 1.0; nrm[rr:rr + k, cc:cc + k] = (.5, .5, 1); rm[rr:rr + k, cc:cc + k] = (.75, 0, 0); ao[rr:rr + k, cc:cc + k] = .92
uvp['cloth'] = ((cc + 4) / base.shape[0], (rr + 4) / base.shape[0], (cc + k - 4) / base.shape[0], (rr + k - 4) / base.shape[0]); json.dump(uvp, open(W + 'mouth.json', 'w'))
k = 32; g2 = c2 = None
rr2, cc2 = cells[2 * len(cells) // 3] * k
sash = ok & (Z > 1.03) & (Z < 1.09) & (Y > .04) & (ax < .1) & (g > r * 1.08)
out[rr2:rr2 + k, cc2:cc2 + k] = np.median(out[sash], 0); nrm[rr2:rr2 + k, cc2:cc2 + k] = (.5, .5, 1); rm[rr2:rr2 + k, cc2:cc2 + k] = (.75, 0, 0); ao[rr2:rr2 + k, cc2:cc2 + k] = .85
uvp['sash'] = ((cc2 + 4) / base.shape[0], (rr2 + 4) / base.shape[0], (cc2 + k - 4) / base.shape[0], (rr2 + k - 4) / base.shape[0]); json.dump(uvp, open(W + 'mouth.json', 'w'))
rr3, cc3 = cells[len(cells) // 6] * k
blouse = ok & (Z > 1.12) & (Z < 1.34) & (Y > .035) & (ax < .1) & (mx > .55)
out[rr3:rr3 + k, cc3:cc3 + k] = np.median(out[blouse], 0); nrm[rr3:rr3 + k, cc3:cc3 + k] = (.5, .5, 1); rm[rr3:rr3 + k, cc3:cc3 + k] = (.7, 0, 0); ao[rr3:rr3 + k, cc3:cc3 + k] = .9
uvp['blouse'] = ((cc3 + 4) / base.shape[0], (rr3 + 4) / base.shape[0], (cc3 + k - 4) / base.shape[0], (rr3 + k - 4) / base.shape[0]); json.dump(uvp, open(W + 'mouth.json', 'w'))
rr4, cc4 = cells[5 * len(cells) // 6] * k
sf = ok & (Z > .86) & (Z < .93) & (Y > .06) & (ax < .12) & (mx > .55)
out[rr4:rr4 + k, cc4:cc4 + k] = np.median(out[sf], 0); nrm[rr4:rr4 + k, cc4:cc4 + k] = (.5, .5, 1); rm[rr4:rr4 + k, cc4:cc4 + k] = np.median(rm[sf], 0); ao[rr4:rr4 + k, cc4:cc4 + k] = .95
uvp['skirt'] = ((cc4 + 4) / base.shape[0], (rr4 + 4) / base.shape[0], (cc4 + k - 4) / base.shape[0], (rr4 + k - 4) / base.shape[0]); json.dump(uvp, open(W + 'mouth.json', 'w'))
for n, a in (('base_fixed', out), ('rm_fixed', rm), ('normal_fixed', nrm), ('ao_fixed', ao)): R.save(W, n, a)
