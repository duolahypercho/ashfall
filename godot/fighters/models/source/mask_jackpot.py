# blender -b -P mask_jackpot.py   Material map (R skin: whole face, ears, neck, arms, hands, feet, claws; G hair; B eyes), 2K, next to the model.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'jackpot', '')
b, P = load(W, 'base_fixed'), load(W, 'pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6; r, g, bl = s[..., 0], s[..., 1], s[..., 2]; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
ax = np.abs(X)
eye = ok & (((ax - .060) / .025) ** 2 + ((Z - 1.158) / .0125) ** 2 < 1) & (Y < -.025) & (((r > .62) & (g > r * .70)) | (mx < .45))
maroon = (r > g * 1.18) & (bl > g * .97) & (mx < .62)
band = ok & (Z > 1.19) & (ax < .17) & (sat < .10) & (g <= r * 1.035) & (mx > .3)
hair = ok & (Z > .98) & (ax < .24) & (g > r * 1.035) & (mx > .18) & ~eye
face = (Z > 1.022) & (~maroon | ((ax < .115) & (Y < .0) & (Z > 1.04)))
neck = (Z > .90) & (Z <= 1.022) & (ax < .075) & ~maroon & ~((r > .4) & (bl < g * .8))
arms = (ax > .285) & (Z > .80)
feet = Z < .136
skin = ok & ~hair & ~eye & ~band & (face | neck | arms | feet)
write_mask(os.path.join(here, '..', 'jackpot', 'jackpot_mask.png'), skin, hair, eye)
print('skin %.3f hair %.3f eyes %.5f' % (skin.mean(), hair.mean(), eye.mean()))
