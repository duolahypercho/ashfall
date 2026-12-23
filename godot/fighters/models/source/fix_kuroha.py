# blender -b -P fix_kuroha.py   Texture repairs: the generator's dot weave on feathers and scales, unbaked spots, folds, eyes; the fused tags and cords painted
# out of the skirt (rig_kuroha.py builds them as their own pieces). Order: fix -> mask -> strands.py -- kuroha 0.6 0.9 -> rig.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'kuroha', '')
base, P, nrm, rm, ao = [load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]; ok = np.abs(P).sum(2) > 1e-6
X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
s = np.clip(base, 0, 1) ** (1 / 2.2); mx = s.max(2)
violet = ok & (Z > 1.70) & (np.abs(X) < .09) & (Y < .13) & (s[..., 2] > s[..., 1] * 1.35) & (s[..., 2] > .42)
# ---- the dot weave: take it out where the difference to the neighbourhood is small (dots), keep it where it is large (edges, trim)
soft = blur(base, ok, 3); d = np.abs(base - soft).max(2) / (soft.max(2) + .012); keep = np.maximum(ss(.22, .45, d), violet.astype(np.float32))[..., None]
out = soft + (base - soft) * keep
ns = blur(nrm, ok, 3); dn = np.linalg.norm(nrm - ns, axis=2); kn = ss(.09, .22, dn)[..., None]; nrm = ns + (nrm - ns) * kn
rs = blur(rm, ok, 3); rm = rs.copy(); rm[..., 0] = np.clip(rm[..., 0], .42, 1)
out, nrm, rm, ao = basic_repairs(out, nrm, rm, ao, ok, violet)
# ---- eyes
eye = blur(violet[..., None].astype(np.float32), ok, 4)[..., 0] > .15
out[eye] = np.clip(out + (out - blur(out, eye, 5)) * .5, .002, 1)[eye]
# ---- tags and cords: paint the skirt under them as plain cloth
s = np.clip(out, 0, 1) ** (1 / 2.2); mx = s.max(2)
front = ok & (np.abs(X) < .135) & (Y < .10)
tag = front & (Z > .965) & (Z < 1.145) & (mx > .40)
cord = front & (Z > 1.06) & (Z < 1.168) & (np.abs(X) < .10) & (s[..., 2] > s[..., 1] * 1.22) & (mx > .22)
gone = front & (blur((tag | cord)[..., None].astype(np.float32), ok, 5)[..., 0] > .08) & (Z > .95) & (Z < 1.17)
cloth = front & (Z > .93) & (Z < 1.14) & (mx < .30) & ~gone
col = np.median(out[cloth], 0); print('cloth colour', col, 'tag texels', int(tag.sum()), 'cord', int(cord.sum()))
out[gone] = col * (.85 + .3 * noise(P[gone] * 260))[:, None]; nrm[gone] = (.5, .5, 1); rm[gone, 0] = .85
for n, a in (('base_fixed', out), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao)): save(W, n, a)
