# <blender python> fix_hisame.py   Repairs on the baked maps: unbaked spots and folded normals, the generator's woven pattern taken off the hair and braid,
# sharper eyes, and teeth and mouth colours painted into an unused corner of the maps (facelib). Then: mask_hisame.py, strands.py hisame.
import numpy as np, os, sys, json
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import *
import facelib
W = os.path.join(here, 'work', 'hisame'); base, P, nrm, rm, ao = [load(W, n) for n in ('base', 'pos', 'normal', 'rm', 'ao')]
ok = np.abs(P).sum(2) > 1e-6; X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(base, 0, 1) ** (1 / 2.2); mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)

black_is_real = (Z > 1.73) & (Z < 1.80) & (np.abs(X) < .08) & (Y < 0)                 # lashes and brows
out, nrm, rm, ao = basic_repairs(base.copy(), nrm, rm, ao, ok, black_is_real)

# ---- hair and braid: the weave comes off, strands.py combs real strands in afterwards
grey = ok & (sat < .17) & (mx > .3)
face = (np.abs(X) < .066) & (Y < .0) & (Z < 1.80) & (Z > 1.64)
head = grey & (Z > 1.695) & ~face
braid = ok & (np.abs(X) < .062) & (Y > .135) & (Z > 1.12) & (Z < 1.78) & (sat < .2)
strand = grey & (np.abs(X) > .046) & (np.abs(X) < .085) & (Y < -.005) & (Z > 1.46) & (Z < 1.76) & ~face & (mx > .45)
hair = head | braid | strand
soft = blur(out, hair, 6); n2 = blur(nrm, hair, 6)
out[hair] = soft[hair] + (out - soft)[hair] * .22; nrm[hair] = n2[hair]; rm[..., 0][hair] = .56

eb = ok & (np.abs(X) < .055) & (np.abs(X) > .012) & (Z > 1.745) & (Z < 1.776) & (Y < -.03)
out[eb] = np.clip(out + (out - blur(out, eb, 5)) * .5, .002, 1)[eb]

# the upper lids were painted almost as dark as the brows: skin again, so a shut eye reads as a lid and not as a smear
face_ = ok & (Y < -.02)
for sg in (1, -1):
    tone = np.median(out[face_ & (np.abs(X - sg * .031) < .010) & (Z > 1.776) & (Z < 1.781)], 0)
    lidline = 1.7598 - .004 * ((X - sg * .0312) / .016) ** 2
    amt = face_ * ss(-.0004, .0012, Z - lidline) * (1 - ss(1.7640, 1.7658, Z)) * (1 - ss(.011, .017, np.abs(X - sg * .0312)))
    out = out * (1 - .85 * amt[..., None]) + tone * np.array([.86, .78, .76], np.float32) * .85 * amt[..., None]
# ---- under the coat: trousers and lining were baked almost black and fully occluded, which shows as holes in the open front. Dark, but cloth
gn = load(W, 'gnormal'); legr = np.hypot(np.abs(X) - .135, Y - .045)
under = ok & (Z > .40) & (Z < 1.00) & (np.abs(X) < .34)
trousers = under & (legr < .140) & (sat < .3) & (mx < .50) & ~((np.abs(X) > .17) & (Z < .50))
lining = under & ~trousers & ((gn[..., 0] * X + gn[..., 1] * (Y - .038)) < -.04) & (np.hypot(X, Y - .038) > .09) & (mx < .62)
weave = noise(P * 700.0); fold = noise(np.stack([X * 38, Y * 38, Z * 9], -1).astype(np.float32)); fine = noise(np.stack([X * 120, Y * 120, Z * 28], -1).astype(np.float32) + 7.0)
twill = np.sin((X + Z + Y * .5) * (2 * np.pi / .004))
shade = (.66 + .50 * fold + .22 * fine + .14 * (weave - .5) + .07 * twill)[..., None]
tl = np.clip(out, 0, 1) ** (1 / 2.2); own = (tl.mean(2) / np.maximum(np.median(tl[trousers].mean(1)), 1e-3))[..., None]
tc = linear(np.array([.255, .265, .305])) * shade * np.clip(own, .7, 1.35); out[trousers] = tc[trousers]
lc = linear(np.array([.36, .345, .335])) * shade; out[lining] = lc[lining]
rm[..., 0][trousers | lining] = .86; rm[..., 1][trousers | lining] = 0; ao[trousers | lining] = np.maximum(ao[trousers | lining], .72)
print('trousers', int(trousers.sum()), 'lining', int(lining.sum()))

# ---- the outer corners of the eyes: the liner ran far up and back and smeared over the shut lid
for sg in (1, -1):
    corner = ok & (Y < -.015) & (sg * X > .040) & (sg * X < .060) & (Z > 1.7575) & (Z < 1.7665)
    tone = np.median(out[ok & (Y < -.015) & (np.abs(sg * X - .047) < .008) & (Z > 1.738) & (Z < 1.744)], 0)
    amt = corner * ss(1.7575, 1.7595, Z) * (1 - ss(1.7645, 1.7665, Z)) * ss(.040, .044, sg * X) * (1 - ss(.055, .060, sg * X))
    out = out * (1 - .8 * amt[..., None]) + tone * .9 * .8 * amt[..., None]
for sg in (1, -1):                                              # the tip of the liner wing: softer, it has to fold away with the lid
    wing = ok & (Y < -.015) & (sg * X > .042) & (sg * X < .060) & (Z > 1.752) & (Z < 1.763)
    tone = np.median(out[ok & (Y < -.015) & (np.abs(sg * X - .049) < .008) & (Z > 1.740) & (Z < 1.746)], 0)
    amt = wing * ss(.043, .050, sg * X) * (1 - ss(.055, .060, sg * X)) * ss(1.752, 1.7545, Z) * (1 - ss(1.7605, 1.763, Z)) * .72
    out = out * (1 - amt[..., None]) + tone * amt[..., None]
uv = facelib.patches(out, rm, nrm, P)
json.dump(uv, open(os.path.join(W, 'facepatch.json'), 'w'))
for n, a in (('base_fixed', out), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao)): save(W, n, a)
print('hair texels', int(hair.sum()), 'eyes', int(eb.sum()), uv)
