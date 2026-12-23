# blender -b -P fix_gozan.py   Texture repairs for GOZAN: unbaked texels, inward normals, the generator's dot weave on the stone; glow map of the cracks and eyes;
# two small patches in unused texture space (dark inner stone, bead wood) for the faces rig_gozan.py adds. Writes *_fixed.npy, emit.npy, patches.json.
import numpy as np, os, sys, json
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from riglib import blur, fill, noise
W = os.path.join(here, 'work', 'gozan', ''); L = lambda n: np.load(W + n + '.npy').astype(np.float32)
base, P, nrm, rm, ao = L('base'), L('pos'), L('normal'), L('rm'), L('ao'); ok = np.abs(P).sum(2) > 1e-6
X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; s = np.clip(base, 0, 1) ** (1 / 2.2); mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)
r, g, b = s[..., 0], s[..., 1], s[..., 2]

stone = ok & (sat < .28) & (Z < 2.45)
def soften(a, thr, m, rad=3):
    q = blur(a, ok, rad); d = np.abs(a - q).max(2, keepdims=True); k = np.clip(1.6 - d / thr, 0, 1)
    return np.where(m[..., None], a + (q - a) * k * .85, a)
out = np.clip(soften(s, .085, stone), 0, 1) ** 2.2; nrm = soften(nrm, .11, stone); rm = soften(rm, .12, stone)
rm[..., 0] = np.where(stone, np.clip(rm[..., 0] + .10, 0, 1), rm[..., 0])                   # dry stone

# ---- glow: the orange seams and the eyes (the rope is pale tan, the seams are saturated)
warm = ok & (r > g * 1.22) & (g > b * 1.05) & (r > .42) & (sat > .55) & ~((Z > .55) & (Z < 1.52) & (np.abs(Y - .1) > .24)) & ~((Z > 2.45) | ((Z > 2.28) & (X > .3)))
glow = np.clip((sat - .55) / .25, 0, 1) * np.clip((r - .42) / .25, 0, 1) * warm
eyes = ok & (np.abs(np.abs(X) - .056) < .034) & (np.abs(Z - 2.333) < .018) & (Y < -.1) & (r > g * 1.15) & (g > b * 1.2) & (r > .5)
em = np.zeros_like(base); em[..., 0] = glow * .75; em[..., 1] = glow * .25; em[..., 2] = glow * .02; em[eyes] = (1.0, .5, .05)
print('glow texels', int((glow > .3).sum()), 'eyes', int(eyes.sum()))

black = ok & (out.max(2) < .0022)
grow = blur(black[..., None].astype(np.float32), ok, 3)[..., 0] > .12
good = ok & ~grow; out = fill(out, good); nrm = fill(nrm, good)
bad = blur((nrm[..., 2] < .68)[..., None].astype(np.float32), np.ones_like(ok), 3)[..., 0] > .12
nrm[~good | bad] = (.5, .5, 1); print('filled', round(float((~good & ok).mean()), 4), 'normals flattened', round(float((bad & ok).mean()), 4))
rm = fill(rm, good); ao = fill(ao, ok)

# ---- patches
H = base.shape[0]
for k in (128, 96, 64, 48, 32, 24):
    free = (~ok)[:H // k * k, :H // k * k].reshape(H // k, k, H // k, k).all((1, 3)); spots = np.argwhere(free)
    if len(spots) >= 2: break
print("patch size", k)
assert len(spots) >= 2, 'no free texture space'
rng = np.random.default_rng(3); patches = {}
for name, (y, x), col, rough in (('stone', spots[0], (.022, .020, .018), .92), ('bead', spots[-1], (.050, .030, .020), .55)):
    y, x = y * k, x * k; gy, gx = np.mgrid[0:k, 0:k]; q = np.stack([gx, gy, gx * 0], -1) / 9.0
    n = .65 + .5 * noise(q) + .3 * noise(q * 3.1)
    out[y:y + k, x:x + k] = np.array(col, np.float32) * n[..., None]; rm[y:y + k, x:x + k] = (rough, 0, 0); nrm[y:y + k, x:x + k] = (.5, .5, 1); ao[y:y + k, x:x + k] = 1; em[y:y + k, x:x + k] = 0
    patches[name] = [(x + k // 5) / H, (y + k // 5) / H, (x + k - k // 5) / H, (y + k - k // 5) / H]
# ---- the pine: tufts of needles instead of the generator's smooth leaves
from needles_gozan import tufts, crown_zone
pine = ok & crown_zone(X, Y, Z) & (g > r * .93) & (g > b * 1.2)
q = P[pine].astype(np.float64); nd, rr, rnd = (np.concatenate(v) for v in zip(*[tufts(q[i:i + 300000]) for i in range(0, len(q), 300000)]))
tip = nd * np.clip((rr - .35) / .5, 0, 1)
col = np.array((.010, .028, .008)) + np.array((.055, .135, .028)) * nd[:, None] + np.array((.150, .230, .050)) * tip[:, None]
out[pine] = col * (.7 + .6 * rnd)[:, None]
hh = np.zeros(ok.shape, np.float32); hh[pine] = .005 * nd + .010 * (1 - rr ** 2)
size = np.linalg.norm(np.roll(P, -1, 1) - np.roll(P, 1, 1), axis=2) / 2; size = np.where(pine & (size < .004) & (size > 5e-5), size, 1e9)
gx = (np.roll(hh, -1, 1) - np.roll(hh, 1, 1)) / 2 / size; gy = (np.roll(hh, -1, 0) - np.roll(hh, 1, 0)) / 2 / size
edge = ~(np.roll(pine, 1, 0) & np.roll(pine, -1, 0) & np.roll(pine, 1, 1) & np.roll(pine, -1, 1)); gx[edge] = 0; gy[edge] = 0
v = nrm[pine] * 2 - 1; v[:, 0] -= np.clip(gx[pine], -1.2, 1.2); v[:, 1] -= np.clip(gy[pine], -1.2, 1.2); v /= np.linalg.norm(v, axis=1, keepdims=True); nrm[pine] = v * .5 + .5
rm[..., 0] = np.where(pine, .75, rm[..., 0]); print('pine texels', int(pine.sum()))
# ---- a tiling stone of the same grain for what the generator never made (plate edges, the inner body): 1024 px over 1.55 m, the texel size of the model
T = 1024; yy, xx = np.mgrid[0:T, 0:T] / T
def pn(cells, seed):                                             # value noise that repeats
    g = np.random.default_rng(seed).random((cells, cells)); fx, fy = xx * cells, yy * cells; ix, iy = fx.astype(int) % cells, fy.astype(int) % cells; tx, ty = fx % 1, fy % 1; tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    a, b, c, d = g[iy, ix], g[iy, (ix + 1) % cells], g[(iy + 1) % cells, ix], g[(iy + 1) % cells, (ix + 1) % cells]
    return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty
rockm = stone & (Z < 2.0) & ~(g > b * 1.2); mossm = ok & (g > r * .93) & (g > b * 1.25) & (Z < 2.1) & (mx > .25)
sc = np.percentile(out[rockm], [20, 50, 85], axis=0); mc = np.percentile(out[mossm], [35, 75], axis=0); print('stone tones', sc.round(3).tolist(), 'moss', mc.round(3).tolist())
big = .5 * pn(7, 1) + .3 * pn(17, 2) + .2 * pn(43, 3); mid = .6 * pn(64, 4) + .4 * pn(149, 5); fine = .5 * pn(256, 6) + .5 * pn(512, 7)
k = np.clip((big - .5) * 2.2 + (mid - .5) * 1.4 + .5, 0, 1)[..., None]
tile = np.where(k < .5, sc[0] + (sc[1] - sc[0]) * (k * 2), sc[1] + (sc[2] - sc[1]) * (k * 2 - 1)) * (.82 + .36 * fine)[..., None]
speck = np.clip((pn(190, 8) * pn(61, 9) - .45) * 6, 0, 1)[..., None]; tile = tile + (sc[2] * 1.6 - tile) * speck * .6
moss = np.clip((.55 * pn(9, 10) + .3 * pn(31, 11) + .15 * pn(128, 12) - .57) * 9, 0, 1)[..., None]
tile = tile * (1 - moss) + (mc[0] + (mc[1] - mc[0]) * np.clip((pn(300, 13) - .3) * 2, 0, 1)[..., None]) * moss
ridge = 1 - np.abs(pn(23, 14) * 2 - 1); hh = .006 * ridge ** 3 + .010 * big + .004 * mid + .0012 * fine + .003 * moss[..., 0] * pn(230, 15)
tile = tile * (1 - .35 * np.clip((ridge - .86) * 7, 0, 1))[..., None]
gx = (np.roll(hh, -1, 1) - np.roll(hh, 1, 1)) / (2 * 1.55 / T); gy = (np.roll(hh, -1, 0) - np.roll(hh, 1, 0)) / (2 * 1.55 / T); tn = np.stack([-gx, -gy, np.ones_like(gx)], -1); tn /= np.linalg.norm(tn, axis=-1, keepdims=True)
np.save(W + 'tile_base.npy', tile.astype(np.float16)); np.save(W + 'tile_normal.npy', (tn * .5 + .5).astype(np.float16)); np.save(W + 'tile_orm.npy', np.stack([np.ones((T, T)), .86 - .08 * fine, np.zeros((T, T))], -1).astype(np.float16))
json.dump(patches, open(W + 'patches.json', 'w')); print(patches)
for n, a in (('base_fixed', out), ('normal_fixed', nrm), ('rm_fixed', rm), ('ao_fixed', ao), ('emit', em)): np.save(W + n + '.npy', a.astype(np.float16))
