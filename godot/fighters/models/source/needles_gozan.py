# Needle tufts for the pine crowns of GOZAN, as a function of the place in space: used for the colour and normal map (fix_gozan.py) and the outline (rig_gozan.py).
import numpy as np
from riglib import noise, hash3
CELL = .040
def tufts(P):
    """P: (n, 3). Returns needle 0..1, distance from the tuft's heart 0..1, a random number per tuft."""
    i = np.floor(P / CELL); best = np.full(len(P), 1e9); c = np.zeros_like(P); rnd = np.zeros(len(P))
    for d in np.ndindex(3, 3, 3):
        k = i + np.array(d) - 1; q = (k + np.stack([hash3(k), hash3(k + 17.3), hash3(k + 41.9)], 1)) * CELL; l = np.linalg.norm(P - q, axis=1); m = l < best
        best[m] = l[m]; c[m] = q[m]; rnd[m] = hash3(k[m] + 5.1)
    u = (P - c) / np.maximum(best, 1e-5)[:, None]; o = rnd[:, None] * 37.0
    n = .65 * noise(u * 6.5 + o) + .35 * noise(u * 13 + o)
    return np.clip((n - .46) * 5, 0, 1), np.clip(best / (CELL * .8), 0, 1), rnd

CROWNS = [(.37, .20, 2.54), (.62, .36, 2.67), (.78, .58, 2.51)]
def crown_zone(x, y, z):
    near = np.min(np.stack([np.sqrt((x - a) ** 2 + (y - b) ** 2 + (z - c) ** 2) for a, b, c in CROWNS]), 0)
    return (x > .15) & (z > 2.40) & (near < .32)
