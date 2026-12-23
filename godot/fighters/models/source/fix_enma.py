# blender -b -P fix_enma.py   Texture repairs for ENMA: unbaked texels, inward normals in folds, the generator's fine dot weave on skin and mane; crack glow map.
# Writes base_fixed, normal_fixed, rm_fixed, ao_fixed and emit.npy in work/enma/.
import numpy as np, os
W = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'work', 'enma', '')
L = lambda n: np.load(W + n + '.npy').astype(np.float32)
base, P, nrm, rm, ao = L('base'), L('pos'), L('normal'), L('rm'), L('ao'); ok = np.abs(P).sum(2) > 1e-6
X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(base, 0, 1) ** (1 / 2.2)

def blur(a, m, r, times=1):                                    # mean over texels of the same mask, so nothing bleeds in from other parts
    w = m.astype(np.float32); a = a * w[..., None]
    for _ in range(times):
        for ax in (0, 1):
            k = 2 * r + 1
            def box(q): c = np.cumsum(np.concatenate([np.zeros_like(np.take(q, range(k), ax)), q], ax), ax, dtype=np.float64); n = q.shape[ax]; c = np.moveaxis(c, ax, 0); o = (c[k:] - c[:-k]) / k; return np.moveaxis(np.roll(o, -r, 0), 0, ax).astype(np.float32)
            a, w = box(a), box(w)
    return a / np.maximum(w, 1e-4)[..., None]
def fill(a, good):
    levels = []; w = good.astype(np.float32); q = a * w[..., None]
    while q.shape[0] > 1:
        levels.append((q, w)); h = q.shape[0] // 2; q = q.reshape(h, 2, h, 2, -1).sum((1, 3)); w = w.reshape(h, 2, h, 2).sum((1, 3)); k = np.maximum(w, 1); q = q / k[..., None]; w = np.minimum(w, 1)
    r = q
    for q, w in reversed(levels): r = np.where(w[..., None] > 0, q, r.repeat(2, 0).repeat(2, 1))
    return r

# ---- how red is the neighbourhood in space (3 cm cells, 9 cm window): the mane is red all over, a crack is a thin line in grey skin
red = ok & (s[..., 0] > s[..., 1] * 1.55) & (s[..., 0] > s[..., 2] * 1.2) & (s[..., 0] > .18)
dim = np.array((90, 40, 90)); idx = np.clip(((P[ok] - [-1.35, -.2, -.05]) / .03).astype(int), 0, dim - 1); cnt = np.zeros(tuple(dim) + (2,))
np.add.at(cnt, tuple(idx.T), np.stack([np.ones(len(idx)), red[ok]], 1))
g = cnt.copy()
for ax in range(3): g = g + np.roll(g, 1, ax) + np.roll(g, -1, ax)
dens = np.zeros(ok.shape, np.float32); dens[ok] = (g[..., 1] / np.maximum(g[..., 0], 1))[tuple(idx.T)]
armr = np.sqrt((Y - .31) ** 2 + (Z - 1.72) ** 2)
guard = ok & (X > .27) & (X < .60) & (Z > 1.62) & (armr > .16)
hair = ok & (dens > .48) & (Z > 1.22) & (np.abs(X) < .55) & (s[..., 0] > s[..., 1] * 1.3) & ~((np.abs(X) < .085) & (Z > 1.945) & (Z < 2.02) & (Y < .14))
np.save(W + 'hairtex.npy', hair.astype(np.float16)[..., None].repeat(3, 2))

# ---- glow of the cracks
headbox = (np.abs(X) < .36) & (Z > 1.88)
region = (Z < .55) | (Z > 1.45) | ((np.abs(X) > .5) & (Z > 1.3))
crack = red & ~hair & region & ~((X > .26) & (X < .60) & (Z > 1.62) & (armr > .125)) & ~headbox & (dens < .46)
glow = np.clip((s[..., 0] / np.maximum(s[..., 1], 1e-3) - 1.5) / .6, 0, 1) * np.clip((s[..., 0] - .2) / .25, 0, 1) * crack
eyes = ok & (np.abs(np.abs(X) - .048) < .018) & (np.abs(Z - 2.079) < .012) & (Y > .093) & (Y < .128) & (s[..., 1] > .55) & (s[..., 1] > s[..., 2] * 1.12)
em = np.zeros_like(base); em[..., 0] = glow * .38; em[..., 1] = glow * .024; em[..., 2] = glow * .021; em[eyes] = (.7, .42, .08)
np.save(W + 'emit.npy', em.astype(np.float16)); print('crack texels', int((glow > .3).sum()), 'eye texels', int(eyes.sum()), 'hair', int(hair.sum()))

# ---- the generator's dot weave on skin and mane: smooth small differences only, keep cracks, folds and strand edges
teethface = (np.abs(X) < .12) & (Z > 1.93) & (Z < 2.13) & (Y < .14)
smooth = ok & ~teethface & ~guard & (hair | (Z < .5) | ((np.abs(X) > .45) & (Z > 1.45)) | ((Z > 1.42) & (np.abs(X) <= .45)))
def soften(a, thr, r=3):
    b = blur(a, ok, r, 2); d = np.abs(a - b).max(2, keepdims=True); k = np.clip(1.6 - d / thr, 0, 1)
    return np.where(smooth[..., None], a + (b - a) * k * .85, a)
srgb = soften(s, .09); out = np.clip(srgb, 0, 1) ** 2.2
out = out * (1 - .24 * blur(glow[..., None], ok, 2))                      # the painted cracks calmer at rest too
nrm = soften(nrm, .10); rm2 = soften(rm, .12); rm = rm2
rm[..., 0] = np.where(ok & ~hair, np.clip(rm[..., 0] + .08 * smooth, 0, 1), rm[..., 0])      # the hide is not wet

# ---- hidden spots that the bake rays missed (and the space between islands) take the colour of their surroundings
face = (Z > 1.9) & (Z < 2.15) & (np.abs(X) < .14) & (Y < .2)
black = ok & (out.max(2) < .006) & ~face
grow = blur(black[..., None].astype(np.float32), ok, 3, 2)[..., 0] > .12
good = ok & ~grow & (out.max(2) > .002); out = fill(out, good); nrm = fill(nrm, good)
bad = blur((nrm[..., 2] < .68)[..., None].astype(np.float32), np.ones_like(ok), 3, 2)[..., 0] > .12
nrm[~good | bad] = (.5, .5, 1); print('filled', round(float((~good & ok).mean()), 4), 'normals flattened', round(float((bad & ok).mean()), 4))
np.save(W + 'rm_fixed.npy', fill(rm, good).astype(np.float16)); np.save(W + 'ao_fixed.npy', fill(ao, ok).astype(np.float16))
np.save(W + 'base_fixed.npy', out.astype(np.float16)); np.save(W + 'normal_fixed.npy', nrm.astype(np.float16))
