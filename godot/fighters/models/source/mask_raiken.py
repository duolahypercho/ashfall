# python mask_raiken.py   Material map (R skin, G hair, B eyes), 2K, next to the model.
import numpy as np, os, struct, zlib
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'raiken', ''); L = lambda n: np.load(W + n + '.npy').astype(np.float32)
b, P = L('base_fixed'), L('pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
arm = (np.abs(X) > .17) & (Z > 1.2); face = (np.abs(X) < .1) & (Z > 1.40); chest = (np.abs(X) < .09) & (Y < 0) & (Z > 1.2) & (Z < 1.42)
skin = ok & (s[..., 0] > s[..., 2] * 1.55) & (s[..., 0] > s[..., 1] * 1.10) & (s[..., 0] > .22) & (arm | face | chest)
skin |= ok & (np.abs(X) < .075) & (Z > 1.42) & (Z < 1.60) & (Y < .01) & (s[..., 0] > s[..., 2] * 1.12) & (s[..., 0] > .16)      # the whole face, lips too
eye = ok & (np.abs(X) < .05) & (np.abs(X) > .012) & (Z > 1.553) & (Z < 1.583) & (Y > -.056) & (Y < 0) & ~skin & (mx > .26) & (s[..., 2] > s[..., 0] * .92)
hair = ok & (Z > 1.47) & (sat < .22) & (mx > .2) & ~eye & ~skin & (s[..., 2] > s[..., 0] * .88)
m = np.stack([skin, hair, eye], -1).astype(np.float32)
for _ in range(3): m = (m + np.roll(m, 1, 0) + np.roll(m, -1, 0) + np.roll(m, 1, 1) + np.roll(m, -1, 1)) / 5
m = np.maximum(m, (~ok)[..., None] * 0); m = m.reshape(2048, 2, 2048, 2, 3).mean((1, 3)); a = (np.clip(m, 0, 1) * 255 + .5).astype(np.uint8)[::-1]
raw = b''.join(b'\0' + r.tobytes() for r in a); ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
open(os.path.join(here, '..', 'raiken', 'raiken_mask.png'), 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', a.shape[1], a.shape[0], 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 6)) + ch(b'IEND', b''))
print('skin %.3f hair %.3f eyes %.4f' % (skin.mean(), hair.mean(), eye.mean()))
