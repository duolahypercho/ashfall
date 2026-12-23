# blender -b -P mask_wukong.py   Material map (R bare skin: face, ears, hands, feet; G fur and tiger skin; B eyes), 2K.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); from riglib import *
W = os.path.join(here, 'work', 'wukong', '')
b, P = load(W, 'base_fixed'), load(W, 'pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6
r, g, bl = s[..., 0], s[..., 1], s[..., 2]; ax = np.abs(X)
pink = (r > g * 1.08) & (bl > g * .80)
red = (r > g * 1.6) & (bl > g * .80) & (Z > .3) & (Z < .8)
gold = load(W, 'gold')[..., 0] > .5
eye = ok & (np.abs(ax - .045) < .024) & (np.abs(Z - 1.397) < .012) & (Y < -.06) & (g > r * .55) & (bl < g * .75) & (r > .45)
face = ok & (ax < .062) & (Z > 1.285) & (Z < 1.425) & (Y < -.09) & ~eye
ears = ok & (ax > .09) & (ax < .185) & (Z > 1.33) & (Z < 1.47) & pink
skin = face | ears | (ok & pink & ~red & (((ax > .875) & (Z > .9)) | (Z < .17) | ((ax < .09) & (Z > 1.25) & (Z < 1.45) & (Y < -.06))))
dark = s.max(2) < .42
strap = ok & dark & (Z > .72) & (Z < 1.30) & (ax < .26)
fur = ok & ~skin & ~gold & ~eye & ~red & ~strap
write_mask(os.path.join(here, '..', 'wukong', 'wukong_mask.png'), skin, fur, eye)  # strands.py reads this; rig_wukong.py rewrites it with the fur at FUR_G
np.save(W + 'mask_orig.npy', np.stack([skin, fur, eye], -1).astype(np.float16))
print('skin %.3f fur %.3f eyes %.5f' % (skin.mean(), fur.mean(), eye.mean()))
