# <blender python> mask_seiran.py   Material map (R skin, G hair, B eyes), 2K, next to the model.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'seiran', ''); sys.path.insert(0, here)
import riglib as R
b, P = R.load(W, 'base_fixed'), R.load(W, 'pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6
r, g, bl = s[..., 0], s[..., 1], s[..., 2]; mx = s.max(2); ax = np.abs(X)
face = ok & (ax < .068) & (Z > 1.398) & (Z < 1.53) & (Y < -.008)
locks = face & (g >= r * .97) & (mx < .7) & ~((ax < .05) & (Z > 1.476) & (Z < 1.522))      # hair hanging over the face
eye = face & (ax < .046) & (ax > .018) & (Z > 1.4885) & (Z < 1.501) & (bl >= r * .9) & (mx > .25)
skin = ok & (r > g * 1.18) & (r > .38) & (bl < r * .75) & (((ax > .17) & (Z > 1.15) & ((r > g * 1.34) | (ax > .34))) | ((ax < .12) & (Z > 1.30) & (Y < .09)) | (Z < .12))
skin &= ~((np.abs(ax - .315) < .03) & (Z > 1.2) & (r > g * 1.38))                      # copper arm rings
skin &= ~((np.abs(ax - .066) < .02) & (Z > 1.41) & (Z < 1.462) & (Y > .0) & (Y < .09))  # earrings
skin |= face & ~locks & ~eye                                                             # the whole face, lips and nostrils too
hair = ok & (g >= r * .98) & (mx < .75) & ((Z > 1.36) | ((Y > .2) & (Z > .93))) & (~face | locks) & ~skin
R.write_mask(os.path.join(here, '..', 'seiran', 'seiran_mask.png'), skin, hair, eye)
print('skin %.3f hair %.3f eyes %.4f' % (skin.mean(), hair.mean(), eye.mean()))
