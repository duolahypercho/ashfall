# <blender python> fix_seiran.py   Texture repairs in model space: the generator's dotted weave off the hair and skin, hidden texels filled, bad normals
# in touching folds flattened, teeth and mouth colours painted into unused room. Writes work/seiran/*_fixed.npy and mouth.json.
import numpy as np, os, sys, json
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'seiran', ''); sys.path.insert(0, here)
import riglib as R, facelib
base, P, nrm, rm, ao = [R.load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]; ok = np.abs(P).sum(2) > 1e-6
s = np.clip(base, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; r, g, b = s[..., 0], s[..., 1], s[..., 2]; mx = s.max(2)
ax_ = np.abs(X)
face = ok & (np.abs(X) < .075) & (Z > 1.398) & (Z < 1.53) & (Y < -.005)
hair = ok & (g >= r * .98) & (mx < .75) & ((Z > 1.36) | ((Y > .2) & (Z > .93))) & ~face
skin = ok & (r > g * 1.22) & (r > .4) & (b < r * .72)
brows = face & (Z > 1.506)
out = base.copy()
out[hair] = R.blur(base, hair, 2)[hair]; nrm[hair] = R.blur(nrm, hair, 4)[hair]
body = skin & ~face
out[body] = R.blur(base, skin, 2)[body]; nrm[body] = R.blur(nrm, skin, 4)[body]; rm[body] = R.blur(rm, skin, 4)[body]
nrm[face] = R.blur(nrm, face, 2)[face]
eb = face & (Z > 1.478) & (Z < 1.522) & (np.abs(X) < .055)               # irises and lashes a little crisper
out[eb] = np.clip(base + (base - R.blur(base, eb, 4)) * .45, .002, 1)[eb]
out, nrm, rm, ao = R.basic_repairs(out, nrm, rm, ao, ok, brows | (face & (Z > 1.485)))
print('hair', int(hair.sum()), 'skin', int(skin.sum()))
# shoulders and upper arms were baked in the shade of the cape, which now moves off them
sh = ok & (ax_ > .12) & (ax_ < .40) & (Z > 1.13) & (Z < 1.42)
ao = np.where(sh[..., None], np.maximum(ao, .82), ao)
uvp = facelib.patches(out, rm, nrm, P); json.dump(uvp, open(W + 'mouth.json', 'w'))
free = ~ok; k = 32; h = base.shape[0] // k; q = free.reshape(h, k, h, k).all((1, 3)); used = {(int(v0 * h), int(u0 * h)) for u0, v0, u1, v1 in uvp.values()}
cells = [c for c in np.argwhere(q) if not any(abs(c[0] - a) <= 3 and abs(c[1] - b) <= 5 for a, b in used)]
rr, cc = cells[len(cells) // 3] * k
cloth = ok & (Z > .5) & (Z < .72) & (r > g * 1.03) & (mx > .6)
out[rr:rr + k, cc:cc + k] = np.median(out[cloth], 0) * .42; nrm[rr:rr + k, cc:cc + k] = (.5, .5, 1); rm[rr:rr + k, cc:cc + k] = (.85, 0, 0); ao[rr:rr + k, cc:cc + k] = .5
uvp['cloth'] = ((cc + 4) / base.shape[0], (rr + 4) / base.shape[0], (cc + k - 4) / base.shape[0], (rr + k - 4) / base.shape[0]); json.dump(uvp, open(W + 'mouth.json', 'w'))
for n, a in (('base_fixed', out), ('rm_fixed', rm), ('normal_fixed', nrm), ('ao_fixed', ao)): R.save(W, n, a)
