# blender -b -P fix_wukong.py   Texture repairs: the generator's woven dot pattern on fur and skin (tiger stripes, straps, gold keep their edges), unbaked spots,
# folds, eyes. Order: fix -> mask -> strands.py -- wukong 1.2 1.0 -> rig.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'wukong', '')
base, P, nrm, rm, ao = [load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]; ok = np.abs(P).sum(2) > 1e-6
X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
face = ok & (np.abs(X) < .085) & (Z > 1.24) & (Z < 1.46) & (Y < -.06)
eyes = ok & (np.abs(np.abs(X) - .045) < .026) & (np.abs(Z - 1.397) < .014) & (Y < -.06)
soft = blur(base, ok, 3); d = np.abs(base - soft).max(2) / (soft.max(2) + .03); keep = np.maximum(ss(.34, .62, d), eyes.astype(np.float32))[..., None]
out = soft + (base - soft) * keep
ns = blur(nrm, ok, 3); dn = np.linalg.norm(nrm - ns, axis=2); kn = ss(.14, .32, dn)[..., None]; nrm = ns + (nrm - ns) * kn
rm = blur(rm, ok, 3); rm[..., 0] = np.clip(rm[..., 0], .45, 1)
out, nrm, rm, ao = basic_repairs(out, nrm, rm, ao, ok, face)
out[eyes] = np.clip(out + (out - blur(out, eyes, 5)) * .5, .002, 1)[eyes]
# ---- the generator's speckled eyes: clean gold iris, dark pupil, small light
s_ = np.clip(out, 0, 1) ** (1 / 2.2)
ball = eyes & (((s_[..., 1] > s_[..., 0] * .50) & (s_[..., 2] < s_[..., 1] * .85) & (s_[..., 0] > .35)) | (s_.max(2) < .42))
for sg in (1, -1):
    m = ball & (X * sg > 0) & (s_[..., 1] > s_[..., 0] * .55) & (s_[..., 0] > .5)
    c = np.median(P[m], 0); d = np.hypot(P[..., 0] - c[0], (P[..., 2] - c[2]) * 1.15); near_ = blur(ball[..., None].astype(np.float32), ok, 3)[..., 0] > .22
    e = eyes & near_ & (X * sg > 0) & (np.hypot((P[..., 0] - c[0]) / .0165, (P[..., 2] - c[2]) / .0068) < 1)
    rim = ss(.0062, .0088, d)[..., None]; iris = linear((.98, .72, .10)) * (1.0 - .55 * ss(.002, .0075, d)[..., None]); col = iris * (1 - rim) + linear((.33, .13, .07)) * rim
    pup = (1 - ss(.0019, .0030, np.hypot((P[..., 0] - c[0]) * 1.6, P[..., 2] - c[2])))[..., None]; col = col * (1 - pup) + linear((.06, .02, .02)) * pup
    hl = (1 - ss(.0009, .0017, np.hypot(P[..., 0] - c[0] - .0030, P[..., 2] - c[2] - .0032)))[..., None]; col = col * (1 - hl) + .85 * hl
    out[e] = col[e]; rm[e, 0] = .25; nrm[e] = (nrm[e] - .5) * .4 + .5
    print('eye', sg, c.round(4), int(e.sum()))
# ---- gold: warm metal (the generator's is a greenish yellow); fur: golden brown as in the reference instead of yellow
s_ = np.clip(out, 0, 1) ** (1 / 2.2); r_, g_, b_ = s_[..., 0], s_[..., 1], s_[..., 2]; ax = np.abs(X)
where = ((Z > 1.425) & (Z < 1.53) & (ax < .2)) | ((ax > .685) & (ax < .88) & (Z > 1.0)) | ((Z > 1.04) & (Z < 1.20) & (ax < .17) & (Y < -.02)) | ((Z > .71) & (Z < .775) & (ax < .06))
gold = ok & where & ~eyes & (g_ > r_ * .70) & (b_ < g_ * .57) & (r_ > .36)
gold = ok & where & (blur(gold[..., None].astype(np.float32), ok, 3)[..., 0] > .45) & (g_ > r_ * .55)
lum = out @ np.float32((.3, .6, .1)); k = np.clip(lum / (np.median(lum[gold]) + 1e-5), .45, 1.12)
out[gold] = (np.float32((.95, .66, .28)) * k[gold][:, None]).clip(0, 1); rm[gold, 0] = .40; rm[gold, 1] = .7; ao[gold] = np.maximum(ao[gold], .62)
skin = ok & (r_ > g_ * 1.08) & (b_ > g_ * .80) & ((ax > .875) | (Z < .17) | ((ax < .19) & (Z > 1.25) & (Z < 1.47) & (Y < .0)))
red = (r_ > g_ * 1.55) & (b_ > g_ * .75) & (Z < .8)
fur = ok & ~gold & ~eyes & ~skin & ~red & (s_.max(2) > .25) & (g_ > r_ * .55) & (g_ < r_ * .92)
fw = blur(fur[..., None].astype(np.float32), ok, 2)[..., 0] * fur
out = out * (1 - fw[..., None]) + out * np.float32((.87 ** 2.2, .79 ** 2.2, .72 ** 2.2)) * fw[..., None]
save(W, 'gold', gold[..., None].astype(np.float32).repeat(3, 2)); print('gold', int(gold.sum()), 'fur', int(fur.sum()))
for n, a in (('base_fixed', out), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao)): save(W, n, a)
