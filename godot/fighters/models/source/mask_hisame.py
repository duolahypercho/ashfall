# <blender python> mask_hisame.py   Material map (R skin, G hair and fur, B eyes), 2K, next to the model.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import *
W = os.path.join(here, 'work', 'hisame'); b, P = load(W, 'base_fixed'), load(W, 'pos')
ok = np.abs(P).sum(2) > 1e-6; X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(b, 0, 1) ** (1 / 2.2); r, g, bl = s[..., 0], s[..., 1], s[..., 2]; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
headbox = (np.abs(X) < .11) & (Z > 1.60) & (Z < 1.84) & (Y < .09); hands = (np.abs(X) > .73) & (Z > 1.4)
skin = ok & (r > bl * 1.10) & (r > g * 1.04) & (sat > .15) & (mx > .3) & (headbox | hands)
skin |= ok & (np.abs(X) < .060) & (Z > 1.652) & (Z < 1.795) & (Y < -.012)          # the whole face: lips, nostrils, lids, brows
eye = ok & (np.abs(X) < .047) & (np.abs(X) > .015) & (Z > 1.749) & (Z < 1.759) & (Y < -.03) & (r < bl * 1.25) & (mx > .2)
skin &= ~eye
face = (np.abs(X) < .062) & (Y < .0) & (Z < 1.80) & (Z > 1.64)
grey = ok & (sat < .17) & (mx > .3) & ~skin & ~face
armr = np.sqrt((Y - .068) ** 2 + (Z - 1.505) ** 2)
fur = grey & (Z > 1.30) & (Z < 1.66) & (np.abs(X) < .34) & (mx > .42) & ((np.abs(X) < .19) & (Z > 1.45) | (armr > .1) | (Y > .14))
hair = (grey & (Z > 1.695)) | (ok & (np.abs(X) < .062) & (Y > .135) & (Z > 1.12) & (Z < 1.78) & (sat < .2)) | (grey & (np.abs(X) > .046) & (np.abs(X) < .085) & (Y < -.005) & (Z > 1.46) & (Z < 1.76) & (mx > .45)) | fur
write_mask(os.path.join(here, '..', 'hisame', 'hisame_mask.png'), skin, hair, eye)
print('skin %.4f hair %.3f eyes %.5f' % (skin.mean(), hair.mean(), eye.mean()))
