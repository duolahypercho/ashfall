# blender -b -P mask_kuroha.py   Material map in the ORIGINAL uv layout (R scales and beak, G feathers, B eyes). rig_kuroha.py rewrites it for its own layout.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'kuroha', '')
b, P = load(W, 'base_fixed'), load(W, 'pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6; mx, mn = s.max(2), s.min(2)
ax = np.abs(X)
eye = ok & (Z > 1.70) & (ax < .09) & (Y < .13) & (s[..., 2] > s[..., 1] * 1.35) & (s[..., 2] > .42)
beakline = 1.72 + np.minimum(0, Y - .048) * .45
beak = ok & (ax < .045) & (Y < .045) & (Z > beakline - .045) & (Z < beakline + .045)
wrap = ok & (Z > .14) & (Z < .46) & (mx > .42)
scales = ok & (((Z < .53) & ~wrap) | ((ax > .745) & (Z > 1.3))) & (mx < .75)
purple = (s[..., 2] > s[..., 1] * 1.3) & (mx > .34)
feather = ok & ~beak & ~eye & (((Z > 1.63) & (ax < .3)) | ((ax > .235) & (ax <= .745) & (Z > 1.0)) | ((Z > .55) & (Z < .86) & ~purple) | ((Y > .235) & (ax < .16) & (Z > .55) & (Z < 1.02) & ~purple))
write_mask(os.path.join(here, '..', 'kuroha', 'kuroha_mask.png'), scales | beak, feather, eye)
np.save(W + 'mask_orig.npy', np.stack([scales | beak, feather, eye], -1).astype(np.float16))
print('scales %.3f feathers %.3f eyes %.5f' % ((scales | beak).mean(), feather.mean(), eye.mean()))
