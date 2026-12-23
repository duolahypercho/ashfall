# blender -b -P mask_hitman.py   Material map (R skin, G hair, B eyes), 2K, next to the model.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import *
W = os.path.join(here, 'work', 'hitman'); b, P = load(W, 'base_fixed'), load(W, 'pos')
ok = np.abs(P).sum(2) > 1e-6; X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(b, 0, 1) ** (1 / 2.2); r, g, bl = s[..., 0], s[..., 1], s[..., 2]; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
headbox = (np.abs(X) < .11) & (Z > 1.565) & (Z < 1.82) & (Y < .09)
skin = ok & (r > bl * 1.10) & (r > g * 1.02) & (sat > .14) & (mx > .28) & headbox
face = ok & (np.abs(X) < .062) & (Z > 1.64) & (Z < 1.79) & (Y < -.015)          # the whole face: lips, nostrils, lids, brows, stubble
eye = ok & (np.abs(X) < .050) & (np.abs(X) > .018) & (Z > 1.7345) & (Z < 1.7425) & (Y < -.025) & (r < bl * 1.2) & (mx > .2)
skin = (skin | face) & ~eye
hair = ok & (Z > 1.66) & (sat < .25) & (mx < .65) & ~face & ((Z > 1.70) | (Y > .06)) & ~skin
lock = np.load(os.path.join(W, "lock.npy")); hair |= lock; skin &= ~lock          # the lock in front of the forehead
write_mask(os.path.join(here, '..', 'hitman', 'hitman_mask.png'), skin, hair, eye)
print('skin %.4f hair %.3f eyes %.5f' % (skin.mean(), hair.mean(), eye.mean()))
