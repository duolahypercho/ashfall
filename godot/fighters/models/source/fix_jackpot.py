# python fix_jackpot.py (or blender -b -P)   Texture repairs: the generator's dot weave on the hair locks and the skin, unbaked spots, normals in touching folds.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'jackpot', '')
base, P, nrm, rm, ao = [load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]; ok = np.abs(P).sum(2) > 1e-6
X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(base, 0, 1) ** (1 / 2.2); r, g, b = s[..., 0], s[..., 1], s[..., 2]; mx, mn = s.max(2), s.min(2)
ax = np.abs(X)
hair = ok & (Z > .98) & (ax < .24) & (g > r * 1.02) & (mx > .2)
eyes = (ax > .025) & (ax < .095) & (Z > 1.135) & (Z < 1.185) & (Y < -.02)
# ---- the weave: take it out where the difference to the neighbourhood is small (dots), keep it where it is large (strand edges)
for m, lo, hi, amount in ((hair, .16, .34, 1.0), (ok & ~hair & ~eyes & (Z > .98) & (r > b * 1.08) & (mx > .3), .07, .16, .55), (ok & (((ax > .29) & (Z > .84)) | (Z < .145)) & (mx > .2), .07, .16, .55)):
    soft = blur(base, m, 4); d = np.abs(base - soft).max(2) / (soft.max(2) + .012); w = (1 - ss(lo, hi, d))[..., None] * m[..., None] * amount
    base = base + (soft - base) * w
    ns = blur(nrm, m, 4); dn = np.linalg.norm(nrm - ns, axis=2); wn = (1 - ss(lo * .6, hi * .8, dn))[..., None] * m[..., None] * amount; nrm = nrm + (ns - nrm) * wn
    rs = blur(rm, m, 4); rm = np.where(m[..., None], rm + (rs - rm) * amount, rm)
rm[..., 0] = np.where(hair, np.clip(rm[..., 0], .5, 1), rm[..., 0]); rm[..., 1] = np.where(hair, 0, rm[..., 1])
base, nrm, rm, ao = basic_repairs(base, nrm, rm, ao, ok, eyes)
under = ok & (ax < .2) & (Z > .50) & (Z < .63)                                  # the crevice under the hem opens in play: no black there
ao = np.where(under[..., None], np.maximum(ao, .62), ao)
# ---- the seat and waist of the trousers, seen once the hem swings: clean cloth where the bake left dark smears
s = np.clip(base, 0, 1) ** (1 / 2.2); r, g, b = s[..., 0], s[..., 1], s[..., 2]; maroon = (r > g * 1.17) & (b > g * .95) & (s.max(2) < .66)
pants = ok & ~maroon & (ax < .2) & (Z > .46) & (Z < .63) & ~((ax < .05) & (Y < -.02))
col = np.median(base[pants & (s.max(2) > .45)], 0); dark = blur((pants & (base.mean(2) < col.mean() * .7))[..., None].astype(np.float32), ok, 3)[..., 0]
w = (ss(.05, .45, dark) * pants * ss(.46, .50, Z))[..., None]
base = base + (col * (.82 + .2 * noise(P * 260) + .16 * noise(P * 900))[..., None] - base) * w; nrm = nrm + (np.array((.5, .5, 1), np.float32) - nrm) * w * .8; ao = np.where(pants[..., None], np.maximum(ao, .8), ao); rm[..., 0] = np.where(pants, np.maximum(rm[..., 0], .8), rm[..., 0])
# ---- the gold chain, medal and cord braid: the generator painted brown metal with black occlusion
reg = ok & (ax < .085) & (Y < -.008) & (Z > .73) & (Z < .955)
gold = reg & (r > .34) & (b < g * .80) & (r - b > .14) & (g > r * .55)
gold = reg & ~maroon & (gold | (blur(gold[..., None].astype(np.float32), ok, 4)[..., 0] > .30))
luma = base.mean(2); shade = np.clip(luma / np.median(luma[gold]), .35, 1.6) ** .5
base = np.where(gold[..., None], np.clip(np.array((.90, .65, .25), np.float32) * shade[..., None], 0, 1), base)
ao = np.where(gold[..., None], np.maximum(ao, .75), ao); rm[..., 0] = np.where(gold, np.clip(rm[..., 0], .28, .42), rm[..., 0]); rm[..., 1] = np.where(gold, .85, rm[..., 1])
print('gold texels', int(gold.sum()), 'seat texels', int((w[..., 0] > .5).sum()))
for n, a in (('base_fixed', base), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao)): save(W, n, a)
print('hair texels', int(hair.sum()))
