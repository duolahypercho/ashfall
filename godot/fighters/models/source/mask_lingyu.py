# <blender python or blender -b -P> mask_lingyu.py   Material map (R skin, G hair, B eyes), 2K, next to the model.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'lingyu', ''); sys.path.insert(0, here)
import riglib as R
b, P = R.load(W, 'base_fixed'), R.load(W, 'pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6
r, g, bl = s[..., 0], s[..., 1], s[..., 2]; mx = s.max(2); ax = np.abs(X)
face = ok & (ax < .062) & (Z > 1.452) & (Z < 1.60) & (Y < -.012)
locks = face & (mx < .5) & ((ax > .045) | (Z > 1.578))                                   # hair hanging beside the face
eye = face & (ax < .047) & (ax > .016) & (Z > 1.5405) & (Z < 1.5525)
skin = ok & (r > g * 1.07) & (r > .5) & (((Z > 1.38) & (Z < 1.62) & (ax < .09)) | (ax > .66))
skin |= face & ~locks & ~eye                                                             # the whole face, lips and nostrils too
hair = ok & (mx < .5) & (Z > .9) & ((Z > 1.56) | (Y > .08) | ((Z > 1.44) & (ax > .045))) & ~skin & ~eye
R.write_mask(os.path.join(here, '..', 'lingyu', 'lingyu_mask.png'), skin, hair * np.float32(.42), eye)      # part hair: the game's strand gloss at under half strength, and the roughness stays
print('skin %.3f hair %.3f eyes %.5f' % (skin.mean(), hair.mean(), eye.mean()))
