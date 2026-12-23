# python fix_raiken.py   Texture repairs, painted in model space so seams stay invisible: one clean bolt per trouser leg, hair strands instead of weave, sharper eyes.
import numpy as np, os
W = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'work', 'raiken', '')
L = lambda n: np.load(W + n + '.npy').astype(np.float32)
base, P, nrm = L('base'), L('pos'), L('normal'); ok = np.abs(P).sum(2) > 1e-6
s = np.clip(base, 0, 1) ** (1 / 2.2); X, Y, Z = P[..., 0], P[..., 1], P[..., 2]; mx, mn = s.max(2), s.min(2); sat = (mx - mn) / np.maximum(mx, 1e-4)

def hash3(i): v = np.sin(i[..., 0] * 127.1 + i[..., 1] * 311.7 + i[..., 2] * 74.7) * 43758.5453; return v - np.floor(v)
def noise(p):
    i = np.floor(p); f = p - i; f = f * f * (3 - 2 * f); r = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * (f[..., 2] if dz else 1 - f[..., 2])
                r = r + w * hash3(i + np.array([dx, dy, dz], np.float32))
    return r
def blur(a, m, r, times=2):                                    # mean over texels of the same mask, so nothing bleeds in from other parts
    w = m.astype(np.float32); a = a * w[..., None]
    for _ in range(times):
        for ax in (0, 1):
            k = 2 * r + 1
            def box(q): c = np.cumsum(np.concatenate([np.zeros_like(np.take(q, range(k), ax)), q], ax), ax, dtype=np.float64); n = q.shape[ax]; c = np.moveaxis(c, ax, 0); o = (c[k:] - c[:-k]) / k; return np.moveaxis(np.roll(o, -r, 0), 0, ax).astype(np.float32)
            a, w = box(a), box(w)
    return a / np.maximum(w, 1e-4)[..., None]

# ---- trousers
leg = ok & (Z > .33) & ((Z < .853) | ((Z < .886) & (np.abs(X) > .15) & (Y > -.065)))   # the coat hem hangs lower in front
leg &= (np.abs(X) < .36); teal = (s[..., 1] > s[..., 0] * 1.5)
warm = blur(((mx > .5) & leg)[..., None].astype(np.float32), ok, 24)[..., 0]
cloth = leg & ~teal & ((Z > .415) | ((Z > .362) & (warm > .3)) | (mx > .42) | (s[..., 2] > s[..., 0] * 1.12))
navy = cloth & (s[..., 2] > s[..., 1] * 1.10) & (mx < .62)
near = blur(navy[..., None].astype(np.float32), cloth, 16)[..., 0] > .012      # also the pale smears around the old stripes
clean = cloth & ~near
q = np.stack([X + .4, Y + .3, Z - .3], -1) / .02; dim = (42, 34, 32); acc = np.zeros(dim + (4,), np.float64)
np.add.at(acc, tuple(np.clip(q[clean].astype(int), 0, np.array(dim) - 1).T), np.concatenate([base[clean], np.ones((clean.sum(), 1), np.float32)], 1))
for _ in range(14):                                             # spread the clean cloth colour into the holes
    g = acc.copy()
    for ax in range(3): g = g + np.roll(g, 1, ax) + np.roll(g, -1, ax)
    e = acc[..., 3] < 200; acc[e] = (g / 27)[e]
g = acc.copy()
for ax in range(3): g = (g * 2 + np.roll(g, 1, ax) + np.roll(g, -1, ax)) / 4
avg = g[..., :3] / np.maximum(g[..., 3:], 1e-6)
def tri(q):
    q = q - .5; i = np.floor(q).astype(int); f = q - i; r = 0
    for d in np.ndindex(2, 2, 2):
        w = np.prod(np.where(np.array(d), f, 1 - f), -1); r = r + w[..., None] * avg[tuple(np.clip(i + d, 0, np.array(dim) - 1).T)]
    return r
hole = cloth & near; p = P[hole]; out = base.copy(); mott = .80 + .16 * noise(p * 45) + .14 * noise(p * 130) + .10 * noise(p * 500)
out[hole] = tri(q[hole]) * mott[:, None]
# the bolt: (sideways cm, height m) on the outside of each leg
bolt = np.array([(.2, .93), (3.6, .93), (1.0, .742), (3.9, .768), (.3, .592), (2.7, .618), (-1.9, .425), (-.7, .553), (-3.0, .53), (-.9, .69), (-3.4, .664)], np.float32) * [.013, 1]
d2 = np.full(P.shape[:2], 9., np.float32); m = cloth & (np.abs(X) > .1) & (Z < .872); a = np.stack([Y[m] - .035, Z[m]], -1); ins = np.zeros(len(a), bool); dist = np.full(len(a), 9.)
for i in range(len(bolt)):
    u, v = bolt[i], bolt[(i + 1) % len(bolt)]; e = v - u; t = np.clip(((a - u) @ e) / (e @ e), 0, 1); dist = np.minimum(dist, np.linalg.norm(a - u - t[:, None] * e, axis=1))
    c = (u[1] > a[:, 1]) != (v[1] > a[:, 1]); ins ^= c & (a[:, 0] < (v[0] - u[0]) * (a[:, 1] - u[1]) / (v[1] - u[1] + 1e-9) + u[0])
sd = np.where(ins, -dist, dist); outer = np.clip((np.abs(X[m]) - .155) / .02, 0, 1)
navyc = np.median(base[navy], 0); col = out[m]; shade = (col.mean(1) / np.median(base[clean].mean(1)))[:, None] ** .6
ink = np.clip(.5 - sd / .0011, 0, 1) * outer; trim = np.clip(.5 - (np.abs(sd - .0045) - .0014) / .001, 0, 1) * outer
col = col * (1 - .16 * trim[:, None]); out[m] = col * (1 - ink[:, None]) + navyc * shade * (.9 + .2 * noise(P[m] * 300))[:, None] * ink[:, None]

# ---- hair
eye = (np.abs(X) < .05) & (Z > 1.548) & (Z < 1.60) & (Y > -.055) & (Y < 0)
hair = ok & (Z > 1.47) & (sat < .2) & (mx > .22) & ~eye & (s[..., 2] > s[..., 0] * .9)
hair |= ok & (Z > 1.5) & (sat < .4) & ~eye & (blur(hair[..., None].astype(np.float32), ok, 9)[..., 0] > .6) & ((np.abs(X) > .07) | (Y > 0) | (Z > 1.62))
soft = blur(out, hair, 7); c0 = np.array([0, .03, 1.60], np.float32); d = P[hair] - c0; r = np.linalg.norm(d, axis=1, keepdims=True); d = d / r
st = .55 * noise(np.concatenate([d[:, :2] * 95, d[:, 2:] * 95 + r * 14], 1)) + .45 * noise(np.concatenate([d[:, :2] * 230, d[:, 2:] * 230 + r * 25], 1))
tip = np.clip((r[:, 0] - .1) / .12, 0, 1); out[hair] = soft[hair] * (.68 + .64 * st)[:, None] * (1 + .10 * tip)[:, None]
n2 = blur(nrm, hair, 7); nrm[hair] = n2[hair]

# ---- eyes and brows
eb = ok & (np.abs(X) < .06) & (Z > 1.545) & (Z < 1.60) & (Y < 0) & ~hair
out[eb] = np.clip(out + (out - blur(out, eb, 5)) * .5, 0.002, 1)[eb]
# ---- hidden spots that the bake rays missed (and the space between islands) take the colour of their surroundings
def fill(a, good):
    levels = []; w = good.astype(np.float32); q = a * w[..., None]
    while q.shape[0] > 1:
        levels.append((q, w)); h = q.shape[0] // 2; q = q.reshape(h, 2, h, 2, -1).sum((1, 3)); w = w.reshape(h, 2, h, 2).sum((1, 3)); k = np.maximum(w, 1); q = q / k[..., None]; w = np.minimum(w, 1)
    r = q
    for q, w in reversed(levels): r = np.where(w[..., None] > 0, q, r.repeat(2, 0).repeat(2, 1))
    return r
face = (Z > 1.5) & (np.abs(X) < .075) & (Y < .03)                 # brows and lashes really are black
black = ok & (out.max(2) < .016) & ~face; print("black by regions", [(z0, int((black & (Z > z0) & (Z < z0 + .2)).sum())) for z0 in (0, .2, .4, .6, .8, 1., 1.2, 1.4, 1.6)])
grow = blur(black[..., None].astype(np.float32), ok, 3)[..., 0] > .10
good = ok & ~((grow & ~face) & (Z > .36)) & (out.max(2) > .0035); out = fill(out, good); nrm = fill(nrm, good); bad = blur((nrm[..., 2] < .70)[..., None].astype(np.float32), np.ones_like(ok), 3)[..., 0] > .12      # folds that touch each other bake normals pointing inwards
nrm[~good | bad] = (.5, .5, 1); print("normals flattened", round(float((bad & ok).mean()), 4))
np.save(W + "rm_fixed.npy", fill(L("rm"), good).astype(np.float16)); np.save(W + "ao_fixed.npy", fill(L("ao"), ok).astype(np.float16)); print("filled", round(float((~good).mean()), 3))
np.save(W + 'base_fixed.npy', out.astype(np.float16)); np.save(W + 'normal_fixed.npy', nrm.astype(np.float16)); print('trouser', cloth.sum(), 'repaired', hole.sum(), 'hair', hair.sum(), 'eyes', eb.sum())
