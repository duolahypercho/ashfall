# blender -b -P mask_enma.py   Material map of ENMA (R hide and skin, G mane, B eyes), 2K, next to the model. After fix_enma.py.
import numpy as np, os, struct, zlib
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'enma', ''); L = lambda n: np.load(W + n + '.npy').astype(np.float32)
b, P = L('base_fixed'), L('pos'); s = np.clip(b, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; ok = np.abs(P).sum(2) > 1e-6; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
hair = (L('hairtex')[..., 0] > .5) & (s[..., 0] > s[..., 1] * 1.35)
armr = np.sqrt((Y - .31) ** 2 + (Z - 1.72) ** 2); guard = (X > .27) & (X < .60) & (Z > 1.62) & (armr > .16)
eye = ok & (np.abs(np.abs(X) - .048) < .018) & (np.abs(Z - 2.079) < .012) & (Y < .12) & (s[..., 1] > .55)
cuff = (np.abs(X) > .855) & (np.abs(X) < .945) & (armr > .075)
skin = ok & ~hair & ~guard & ~eye & ~cuff & ((Z < .52) | (Z > 1.46) | ((np.abs(X) > .46) & (Z > 1.3))) & (mx < .72)
face = ok & (np.abs(X) < .125) & (Z > 1.925) & (Z < 2.135) & (Y < .15) & ~hair & ~eye      # the whole face, lips and nostrils too
skin = skin | face
m = np.stack([skin, hair, eye], -1).astype(np.float32)
for _ in range(3): m = (m + np.roll(m, 1, 0) + np.roll(m, -1, 0) + np.roll(m, 1, 1) + np.roll(m, -1, 1)) / 5
m = m.reshape(2048, 2, 2048, 2, 3).mean((1, 3)); a = (np.clip(m, 0, 1) * 255 + .5).astype(np.uint8)[::-1]
raw = b''.join(b'\0' + r.tobytes() for r in a); ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
os.makedirs(os.path.join(here, '..', 'enma'), exist_ok=True)
open(os.path.join(here, '..', 'enma', 'enma_mask.png'), 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', a.shape[1], a.shape[0], 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 6)) + ch(b'IEND', b''))
print('skin %.3f hair %.3f eyes %.5f' % (skin.mean(), hair.mean(), eye.mean()))
