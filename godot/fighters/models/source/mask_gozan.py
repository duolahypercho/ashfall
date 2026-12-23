# blender -b -P mask_gozan.py   Material map of GOZAN (R face, G beard and moss strands, B eyes), 2K. After fix_gozan.py.
import numpy as np, os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import write_mask
W = os.path.join(here, 'work', 'gozan', ''); L = lambda n: np.load(W + n + '.npy').astype(np.float32)
b, P, em = L('base_fixed'), L('pos'), L('emit'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6
eye = ok & (np.abs(np.abs(X) - .056) < .034) & (np.abs(Z - 2.333) < .018) & (Y < -.1) & (em[..., 0] > .9)
face = ok & (np.abs(X) < .12) & (Z > 2.235) & (Z < 2.42) & (Y < -.1) & ~eye                  # the whole stone face, or it gets an orange rim
beard = ok & (np.abs(X) < .3) & (Z > 1.55) & (Z < 2.235) & (Y < -.2) & ((s[..., 1] > s[..., 2] * 1.2) | (s.max(2) > .38))
write_mask(os.path.join(here, '..', 'gozan', 'gozan_mask.png'), face, beard, eye)
print('face %.4f beard %.4f eyes %.5f' % (face.mean(), beard.mean(), eye.mean()))
