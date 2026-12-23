"""Painted PBR materials, evaluated per texel from the 3D position (Godot axes, metres), so there are no UV seams.
Colours are sRGB. height is in metres and becomes the normal map."""
import math
import numpy as np


def _hash(ix, iy, iz, seed):
    h = (ix * 374761393 + iy * 668265263 + iz * 1274126177 + seed * 1103515245) & 0xffffffff
    h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff
    return ((h ^ (h >> 16)) & 0xffffff).astype(np.float32) / 0xffffff


def vnoise(p, seed=0):
    i = np.floor(p).astype(np.int64); f = (p - i).astype(np.float32)
    f = f * f * (3 - 2 * f)
    x, y, z = i[:, 0], i[:, 1], i[:, 2]
    def c(dx, dy, dz): return _hash(x + dx, y + dy, z + dz, seed)
    fx, fy, fz = f[:, 0], f[:, 1], f[:, 2]
    a = c(0, 0, 0) + (c(1, 0, 0) - c(0, 0, 0)) * fx; b = c(0, 1, 0) + (c(1, 1, 0) - c(0, 1, 0)) * fx
    d = c(0, 0, 1) + (c(1, 0, 1) - c(0, 0, 1)) * fx; e = c(0, 1, 1) + (c(1, 1, 1) - c(0, 1, 1)) * fx
    u = a + (b - a) * fy; v = d + (e - d) * fy
    return u + (v - u) * fz


def fbm(p, scale, octaves=4, seed=0):
    """scale: number or 3-vector of cycles per metre. About 0..1, mean 0.5."""
    q = p * np.asarray(scale, np.float32)
    s = 0.0; a = 0.5; tot = 0.0
    for o in range(octaves):
        s = s + a * vnoise(q * (2.03 ** o) + o * 17.3, seed + o); tot += a; a *= 0.55
    return s / tot


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    t = np.asarray(t, np.float32)
    a = np.asarray(a, np.float32); b = np.asarray(b, np.float32)
    if t.ndim == 1 and (a.ndim == 2 or b.ndim == 2 or a.shape == (3,) or b.shape == (3,)): t = t[:, None]
    return a + (b - a) * t


class Ctx:
    def __init__(self, P, N, L, ao, edge, T, model):
        self.P, self.N, self.L, self.ao, self.edge, self.T, self.model = P, N, L, ao, edge, T, model
        self.n = len(P)


class Out:
    def __init__(self, c, base, rough, metal):
        self.base = np.empty((c.n, 3), np.float32); self.base[:] = base
        self.rough = np.empty(c.n, np.float32); self.rough[:] = rough
        self.metal = np.empty(c.n, np.float32); self.metal[:] = metal
        self.height = np.zeros(c.n, np.float32); self.emis = np.zeros((c.n, 3), np.float32)


def scratches(c, seed=3, density=0.72):
    """Thin random hairlines in three directions, 0..1."""
    s = 0.0
    for k, sc in enumerate(((900, 900, 35), (35, 700, 700), (600, 40, 600))):
        n = fbm(c.P + (c.P[:, [1, 2, 0]] * 0.31), sc, 2, seed + k * 11)
        s = np.maximum(s, smooth(density, density + 0.08, n))
    return s * smooth(0.45, 0.65, fbm(c.P, 14, 2, seed + 40))


def grime(c, o, amount=0.5, colour=(0.13, 0.09, 0.06), rough=0.75):
    d = smooth(0.95, 0.35, c.ao) * amount + smooth(0.56, 0.75, fbm(c.P, 22, 4, 71)) * amount * 0.35
    d = np.clip(d, 0, 1)
    o.base = mix(o.base, colour, d); o.rough = mix(o.rough, rough, d); o.metal = o.metal * (1 - 0.6 * d)


def wear_mask(c, gain=1.0, seed=5):
    return np.clip(c.edge * gain * smooth(0.3, 0.62, fbm(c.P, 60, 3, seed)) * 1.6, 0, 1)


# ---- metals -----------------------------------------------------------------------------------------------------------
def metal(c, colour, rough, wear_colour=(0.78, 0.78, 0.8), wear_rough=0.22, brushed=True, pit=0.0, rust=0.0, mottling=0.14, scratch=0.5, dirt=0.45):
    o = Out(c, colour, rough, 1.0)
    m = fbm(c.P, 18, 5, 2)
    o.base *= (1 + (m - 0.5) * 2 * mottling)[:, None]
    o.rough += (fbm(c.P, 40, 4, 9) - 0.5) * 0.22
    if brushed:
        b = fbm(c.P, (2500, 2500, 30), 3, 13)
        o.base *= (1 + (b - 0.5) * 0.22)[:, None]; o.rough += (b - 0.5) * 0.12
        o.height += (b - 0.5) * 2.0e-5
    s = scratches(c) * scratch
    o.base = mix(o.base, wear_colour, s * 0.5); o.rough = mix(o.rough, 0.2, s); o.height -= s * 3e-5
    if pit:
        p = smooth(0.62, 0.78, fbm(c.P, 230, 3, 21))
        o.height -= p * pit; o.rough += p * 0.2; o.base *= (1 - p * 0.35)[:, None]
        o.height += (fbm(c.P, 55, 3, 23) - 0.5) * pit * 2.5
    if rust:
        r = np.clip(smooth(0.52, 0.72, fbm(c.P, 16, 5, 31)) * (0.3 + smooth(1.0, 0.5, c.ao)) * rust * 2, 0, 1)
        o.base = mix(o.base, mix((0.22, 0.085, 0.035), (0.38, 0.18, 0.07), fbm(c.P, 120, 3, 33)), r)
        o.rough = mix(o.rough, 0.8, r); o.metal *= 1 - 0.75 * r
    w = wear_mask(c)
    o.base = mix(o.base, wear_colour, w * 0.85); o.rough = mix(o.rough, wear_rough, w); o.metal = mix(o.metal, 1.0, w)
    grime(c, o, dirt)
    return o


def steel(c): return metal(c, (0.56, 0.57, 0.6), 0.27, (0.86, 0.87, 0.9), 0.16, dirt=0.25)


def blade(c):
    """Naginata blade: polished steel with a wavy temper line by the edge and a darker flat toward the spine."""
    o = metal(c, (0.66, 0.68, 0.72), 0.24, (0.88, 0.9, 0.93), 0.12, dirt=0.2, scratch=0.35, mottling=0.06)
    z = c.P[:, 2]; y = c.P[:, 1]
    edge_y = np.interp(z, c.model.blade_z, c.model.blade_edge)
    d = y - edge_y
    if getattr(c.model, 'double_edge', False): d = -np.abs(y) - edge_y
    wave = 0.012 + 0.004 * np.sin(z * 95) + 0.002 * np.sin(z * 231 + 1.3) + (fbm(c.P, 90, 3, 8) - 0.5) * 0.004
    ha = smooth(wave + 0.0015, wave - 0.0015, d)
    o.base = mix(o.base, (0.82, 0.83, 0.86), ha * 0.85); o.rough = mix(o.rough, 0.34, ha)
    line = np.exp(-((d - wave) / 0.0012) ** 2)
    o.base = mix(o.base, (0.92, 0.93, 0.95), line * 0.7)
    grain = fbm(c.P, (300, 700, 120), 4, 51)
    o.base *= (1 + (grain - 0.5) * 0.14 * (1 - ha))[:, None]
    return o


def black_iron(c): return metal(c, (0.17, 0.165, 0.17), 0.46, (0.55, 0.53, 0.5), 0.3, brushed=False, pit=1.2e-4, rust=0.25, dirt=0.3)
def club_iron(c): return metal(c, (0.15, 0.14, 0.14), 0.5, (0.6, 0.57, 0.52), 0.28, brushed=False, pit=4.0e-4, rust=0.75, mottling=0.3, dirt=0.4)
def gunmetal(c): return metal(c, (0.34, 0.35, 0.38), 0.38, (0.75, 0.76, 0.78), 0.24, brushed=False, mottling=0.04, scratch=0.45, dirt=0.18)
def chrome(c): return metal(c, (0.78, 0.79, 0.8), 0.14, (0.9, 0.9, 0.92), 0.1, mottling=0.05, dirt=0.4)


def gold(c):
    o = metal(c, (0.93, 0.71, 0.3), 0.26, (1.0, 0.86, 0.52), 0.14, brushed=False, mottling=0.12, scratch=0.4, dirt=0.6)
    t = smooth(0.5, 0.75, fbm(c.P, 28, 4, 61)) * 0.5
    o.base = mix(o.base, (0.55, 0.38, 0.14), t); o.rough += t * 0.15
    o.height += (fbm(c.P, 160, 3, 63) - 0.5) * 8e-5
    return o


def brass(c): return metal(c, (0.72, 0.56, 0.3), 0.33, (0.95, 0.8, 0.5), 0.18, brushed=False, mottling=0.18, dirt=0.7)


# ---- lacquer, paint, plastic ------------------------------------------------------------------------------------------
def coated(c, colour, rough, under=(0.3, 0.18, 0.1), under_metal=0.0, under_rough=0.55, chip=0.0, vary=0.1):
    o = Out(c, colour, rough, 0.0)
    o.base *= (1 + (fbm(c.P, 12, 4, 4) - 0.5) * 2 * vary)[:, None]
    o.rough += (fbm(c.P, 25, 4, 6) - 0.5) * 0.18
    s = scratches(c, 9, 0.73)
    o.rough += s * 0.22; o.base = mix(o.base, np.clip(np.asarray(colour) * 1.7 + 0.08, 0, 1), s * 0.35); o.height -= s * 2e-5
    w = wear_mask(c, 1.0, 15)
    if chip:
        w = np.maximum(w, smooth(0.74 - chip * 0.07, 0.77 - chip * 0.07, fbm(c.P, 130, 5, 27)) * smooth(0.45, 0.65, fbm(c.P, 11, 3, 28)))
    w = smooth(0.3, 0.6, w)
    o.base = mix(o.base, under, w); o.rough = mix(o.rough, under_rough, w); o.metal = w * under_metal
    o.height -= w * 6e-5
    o.height += (fbm(c.P, 300, 2, 29) - 0.5) * 1.5e-5
    grime(c, o, 0.4)
    return o


def lacquer_black(c): return coated(c, (0.055, 0.048, 0.05), 0.17, (0.33, 0.07, 0.05), vary=0.2)
def lacquer_red(c): return coated(c, (0.3, 0.028, 0.03), 0.19, (0.22, 0.11, 0.06), chip=0.3, vary=0.18)
def paint_olive(c): return coated(c, (0.23, 0.25, 0.14), 0.52, (0.42, 0.43, 0.45), 0.9, 0.3, chip=0.9, vary=0.16)
def paint_red(c): return coated(c, (0.55, 0.05, 0.05), 0.2, (0.5, 0.5, 0.52), 0.9, 0.3, chip=0.35, vary=0.1)
def paint_yellow(c): return coated(c, (0.85, 0.62, 0.08), 0.45, (0.3, 0.3, 0.3), 0.8, 0.35, chip=0.7)
def cream(c): return coated(c, (0.85, 0.8, 0.66), 0.42, (0.5, 0.42, 0.3), vary=0.06)


def polymer(c):
    o = Out(c, (0.13, 0.13, 0.14), 0.52, 0.0)
    g = fbm(c.P, 520, 2, 41)
    o.height += (g - 0.5) * 1.6e-4; o.rough += (g - 0.5) * 0.15
    o.base *= (1 + (fbm(c.P, 14, 3, 42) - 0.5) * 0.3)[:, None]
    w = wear_mask(c, 0.8, 43)
    o.base = mix(o.base, (0.2, 0.2, 0.21), w); o.rough = mix(o.rough, 0.35, w)
    grime(c, o, 0.3, (0.16, 0.13, 0.1))
    return o


def rubber(c):
    o = polymer(c); o.rough += 0.2
    return o


def void(c):
    return Out(c, (0.012, 0.012, 0.014), 0.9, 0.0)


def lens(c):
    o = Out(c, (0.05, 0.11, 0.2), 0.05, 0.9)
    r = np.sqrt(c.L[:, 0] ** 2 + c.L[:, 1] ** 2)
    o.base = mix(o.base, (0.35, 0.18, 0.4), smooth(0.45, 0.75, fbm(c.P, 40, 2, 44)) * 0.6)
    return o


def laser_red(c):
    o = Out(c, (0.6, 0.02, 0.02), 0.1, 0.0); o.emis[:] = (1.0, 0.08, 0.05)
    return o


def lamp(c):
    o = Out(c, (0.95, 0.75, 0.35), 0.18, 0.0); o.emis[:] = (0.9, 0.55, 0.16)
    return o


def lamp_red(c):
    o = Out(c, (0.9, 0.12, 0.08), 0.12, 0.0); o.emis[:] = (0.8, 0.06, 0.03)
    return o


# ---- organic ----------------------------------------------------------------------------------------------------------
def wood_(c, dark, light, rough, ring=55.0, axis=2):
    face = np.abs(c.N[:, axis]) > 0.75
    if face.any() and not face.all():
        o = Out(c, dark, rough, 0.0)
        for s, ax in ((face, 2 if axis != 2 else 0), (~face, axis)):
            r = wood_(Ctx(c.P[s], c.N[s], c.L[s], c.ao[s], c.edge[s], c.T[s], c.model), dark, light, rough, ring, ax)
            o.base[s] = r.base; o.rough[s] = r.rough; o.metal[s] = r.metal; o.height[s] = r.height
        return o
    if face.all(): axis = 2 if axis != 2 else 0
    o = Out(c, dark, rough, 0.0)
    p = c.P
    warp = np.stack([fbm(p, 7, 3, 81), fbm(p, 7, 3, 82), fbm(p, 7, 3, 83)], 1) - 0.5
    q = p + warp * 0.03
    sc = [ring * 2.2] * 3; sc[axis] = ring * 0.07
    g = fbm(q, sc, 4, 84)
    sc2 = [ring * 11] * 3; sc2[axis] = ring * 0.4
    pores = fbm(q, sc2, 2, 85)
    o.base = mix(dark, light, smooth(0.34, 0.68, g))
    o.base *= (1 - smooth(0.6, 0.74, pores) * 0.45)[:, None]
    o.base *= (1 + (fbm(p, 9, 3, 86) - 0.5) * 0.45)[:, None]
    o.rough += (g - 0.5) * 0.25 + smooth(0.6, 0.74, pores) * 0.2
    o.height += -smooth(0.6, 0.74, pores) * 6e-5 + (g - 0.5) * 5e-5
    s = scratches(c, 19, 0.74)
    o.base = mix(o.base, np.clip(np.asarray(light) * 1.4, 0, 1), s * 0.4); o.rough += s * 0.2
    w = wear_mask(c, 0.9, 87)
    o.base = mix(o.base, np.clip(np.asarray(light) * 1.35, 0, 1), w * 0.7); o.rough = mix(o.rough, 0.6, w)
    grime(c, o, 0.45)
    return o


def walnut(c): return wood_(c, (0.13, 0.065, 0.032), (0.36, 0.2, 0.09), 0.34)
def oak_dark(c): return wood_(c, (0.11, 0.07, 0.045), (0.27, 0.18, 0.1), 0.55, ring=45)
def mahogany(c): return wood_(c, (0.16, 0.045, 0.028), (0.4, 0.15, 0.08), 0.24, ring=30, axis=0)


def cord(c, colour, rough=0.75, freq=1400.0, worn=0.5):
    """Woven silk or cotton."""
    o = Out(c, colour, rough, 0.0)
    a = np.sin((c.P[:, 0] + c.P[:, 1] + c.P[:, 2]) * freq); b = np.sin((c.P[:, 0] - c.P[:, 1] + c.P[:, 2] * 1.3) * freq)
    w = a * b
    o.height += w * 8e-5
    o.base *= (1 + w * 0.13 + (fbm(c.P, 40, 4, 91) - 0.5) * 0.45)[:, None]
    d = smooth(0.5, 0.75, fbm(c.P, 18, 4, 92)) * worn
    o.base = mix(o.base, np.asarray(colour) * 0.45 + 0.03, d); o.rough = mix(o.rough, 0.45, d)
    grime(c, o, 0.5)
    return o


def silk_violet(c): return cord(c, (0.22, 0.1, 0.33))
def silk_red(c): return cord(c, (0.55, 0.06, 0.07))
def silk_blue(c): return cord(c, (0.08, 0.13, 0.3))
def tassel_red(c): return cord(c, (0.6, 0.07, 0.07), 0.6, 500.0, 0.2)
def rope_straw(c): return cord(c, (0.68, 0.55, 0.32), 0.9, 700.0, 0.4)
def felt_green(c): return cord(c, (0.05, 0.3, 0.17), 0.95, 2600.0, 0.3)
def paper(c): return cord(c, (0.9, 0.88, 0.8), 0.88, 2200.0, 0.1)


def leather_(c, colour, rough=0.55):
    o = Out(c, colour, rough, 0.0)
    g = fbm(c.P, 330, 3, 93); g2 = fbm(c.P, 95, 3, 94)
    o.height += (np.abs(g - 0.5) * -3.5e-4) + (g2 - 0.5) * 2e-4
    o.base *= (1 + (g2 - 0.5) * 0.4)[:, None]
    w = np.clip(wear_mask(c, 0.9, 95) + smooth(0.58, 0.8, fbm(c.P, 20, 4, 96)) * 0.4, 0, 1)
    o.base = mix(o.base, np.clip(np.asarray(colour) * 1.9 + 0.05, 0, 1), w * 0.6); o.rough = mix(o.rough, 0.38, w)
    grime(c, o, 0.5)
    return o


def leather(c): return leather_(c, (0.2, 0.11, 0.06))
def leather_black(c): return leather_(c, (0.055, 0.04, 0.034), 0.68)


def jade(c):
    o = Out(c, (0.25, 0.62, 0.45), 0.1, 0.0)
    w = np.stack([fbm(c.L, 14, 4, 101), fbm(c.L, 14, 4, 102), fbm(c.L, 14, 4, 103)], 1) - 0.5
    q = c.L + w * 0.09
    m = fbm(q, 22, 5, 104)
    o.base = mix((0.07, 0.34, 0.24), (0.45, 0.78, 0.6), smooth(0.3, 0.7, m))
    milk = smooth(0.55, 0.78, fbm(q, 34, 4, 105))
    o.base = mix(o.base, (0.82, 0.93, 0.82), milk * 0.8)
    vein = np.exp(-((fbm(q, 17, 4, 106) - 0.5) / 0.012) ** 2)
    o.base = mix(o.base, (0.03, 0.17, 0.12), vein * 0.6)
    o.emis[:] = o.base * (0.12 + 0.55 * milk + 0.1 * m)[:, None]
    o.rough += vein * 0.15
    return o


def jade_dim(c):
    o = jade(c); o.emis *= 0.25
    return o


def feather_steel(c):
    """Black iridescent blade-feather: barbs run back and out from the shaft, violet and teal sheen."""
    o = Out(c, (0.085, 0.08, 0.12), 0.28, 0.85)
    z = c.L[:, 2]
    y = c.L[:, 1] - 0.028 * np.clip((z - 0.052) / 0.308, 0, 1) ** 2      # the vane curves up toward the tip
    ph = (z - np.abs(y) * 1.35) * 2 * math.pi / 0.0075 + (fbm(c.P, 120, 2, 111) - 0.5) * 3
    barb = np.sin(ph)
    split = smooth(0.62, 0.75, fbm(np.stack([c.L[:, 0], (z - np.abs(y) * 1.35), np.sign(y)], 1), (1, 90, 1), 2, 112))
    o.height += (np.abs(barb) ** 0.5) * 2.2e-4 - split * 3e-4
    hue = smooth(0.35, 0.65, fbm(c.L, (30, 30, 9), 3, 113))
    o.base = mix((0.1, 0.075, 0.17), (0.05, 0.13, 0.15), hue)
    o.base *= (1 + barb * 0.18 - split * 0.5)[:, None]
    o.rough += barb * 0.07
    half = np.interp(z, c.model.blade_z, c.model.blade_edge)
    rim = smooth(0.72, 0.98, np.abs(y) / np.maximum(half, 1e-4))
    o.base = mix(o.base, (0.55, 0.5, 0.68), rim * 0.85); o.rough = mix(o.rough, 0.14, rim)
    return o


def quill(c): return metal(c, (0.24, 0.21, 0.3), 0.22, (0.7, 0.65, 0.8), 0.15, mottling=0.2, dirt=0.3)


def fan_silk(c):
    """Painted folding fan: pale jade silk, darker rim, gold wind swirls; polar coordinates about the pivot."""
    o = Out(c, (0.72, 0.85, 0.74), 0.55, 0.0)
    y, z = c.P[:, 1], c.P[:, 2]
    r = np.sqrt(y * y + z * z); a = np.arctan2(y, z)
    wash = fbm(c.P, 16, 4, 121)
    o.base = mix((0.83, 0.88, 0.76), (0.34, 0.6, 0.5), smooth(0.17, 0.33, r + (wash - 0.5) * 0.09))
    o.base = mix(o.base, (0.06, 0.24, 0.22), smooth(0.296, 0.299, r))
    gold_c = np.array((0.88, 0.68, 0.28), np.float32)
    g = np.zeros(c.n, np.float32)
    for (ay, rr, size, spin) in ((0.55, 0.245, 0.05, 1), (-0.15, 0.225, 0.062, -1), (-0.75, 0.25, 0.04, 1)):
        cy, cz = rr * math.sin(ay), rr * math.cos(ay)
        dy, dz = y - cy, z - cz
        d = np.sqrt(dy * dy + dz * dz); th = np.arctan2(dy, dz) * spin
        sp = ((d / size) * 2.2 - th / (2 * math.pi)) % 1.0
        g = np.maximum(g, smooth(0.16, 0.07, np.abs(sp - 0.5)) * smooth(size, size * 0.7, d))
    for k, (r0, amp, fq) in enumerate(((0.175, 0.012, 7.0), (0.192, 0.009, 9.0), (0.278, 0.006, 11.0))):
        d = np.abs(r - r0 - amp * np.sin(a * fq + k * 2.1))
        g = np.maximum(g, smooth(0.0022, 0.0009, d) * smooth(0.3, 0.55, fbm(c.P, 14, 2, 130 + k)))
    g = np.maximum(g, smooth(0.0018, 0.0008, np.abs(r - 0.293)))
    o.base = mix(o.base, gold_c, g); o.metal = g * 0.85; o.rough = mix(o.rough, 0.3, g)
    w = np.sin(y * 3200) * np.sin(z * 3200)
    o.height += w * 4e-5 + g * 8e-5
    o.base *= (1 + w * 0.05 + (fbm(c.P, 70, 3, 122) - 0.5) * 0.2)[:, None]
    grime(c, o, 0.2, (0.3, 0.24, 0.16))
    return o


# ---- stone ------------------------------------------------------------------------------------------------------------
def rock(c, moss=0.75):
    o = Out(c, (0.33, 0.32, 0.3), 0.82, 0.0)
    a = fbm(c.P, 5, 5, 131); b = fbm(c.P, 38, 4, 132)
    o.base = mix((0.2, 0.2, 0.19), (0.46, 0.44, 0.4), smooth(0.3, 0.7, a))
    o.base *= (1 + (b - 0.5) * 0.6)[:, None]
    speck = smooth(0.68, 0.8, fbm(c.P, 140, 2, 133))
    o.base = mix(o.base, (0.66, 0.64, 0.58), speck * 0.6)
    crack = np.exp(-((fbm(c.P, 6.5, 5, 134) - 0.5) / 0.007) ** 2) * smooth(0.45, 0.65, fbm(c.P, 4, 3, 141)) * 0.8
    o.base *= (1 - crack * 0.65)[:, None]
    o.height += (b - 0.5) * 0.008 + (fbm(c.P, 170, 3, 135) - 0.5) * 0.0015 - crack * 0.006
    lich = smooth(0.62, 0.7, fbm(c.P, 11, 5, 136))
    o.base = mix(o.base, (0.55, 0.56, 0.4), lich * 0.6)
    mm = smooth(0.25, 0.75, c.N[:, 1] + (fbm(c.P, 9, 4, 137) - 0.5) * 2.4) * moss
    mm = np.maximum(mm, smooth(0.8, 0.3, c.ao) * moss * smooth(0.45, 0.6, fbm(c.P, 14, 3, 139)))
    mg = fbm(c.P, 90, 4, 138)
    o.base = mix(o.base, mix((0.09, 0.15, 0.04), (0.32, 0.4, 0.11), mg), mm)
    o.rough = mix(o.rough, 0.95, mm); o.height += mm * (mg - 0.3) * 0.012
    w = wear_mask(c, 0.8, 140) * (1 - mm)
    o.base = mix(o.base, (0.58, 0.55, 0.5), w * 0.6)
    o.base *= (0.45 + 0.55 * c.ao)[:, None]
    return o


# ---- slot reel --------------------------------------------------------------------------------------------------------
def _seg(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = np.clip(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy), 0, 1)
    return np.hypot(px - ax - dx * t, py - ay - dy * t)


def reel(c):
    """Eight faces round the drum: coin, desk, heart, skull, twice. Face k is in front after a turn of +k*45 deg about X."""
    o = cream(c)
    y, z, x = c.L[:, 1], c.L[:, 2], c.L[:, 0]
    ang = np.arctan2(y, z) % (2 * math.pi)
    k = np.floor(ang / (math.pi / 4) + 0.5).astype(int) % 8
    r = np.sqrt(y * y + z * z)
    v = ((ang - k * math.pi / 4 + math.pi) % (2 * math.pi) - math.pi) / (math.pi / 8)   # -1..1 up the face
    u = x / (c.model.reel_w / 2)
    u = u * (c.model.reel_w / 2) / (c.model.reel_r * math.pi / 8)
    sym = k % 4
    front = r > c.model.reel_r * 0.97

    def put(mask, colour, metal_=0.0, rough=0.3):
        m = mask & front
        o.base[m] = colour; o.metal[m] = metal_; o.rough[m] = rough

    d = np.hypot(u, v)
    s = sym == 0       # coin
    put(s & (d < 0.72), (0.88, 0.66, 0.16), 0.9)
    put(s & (np.abs(d - 0.56) < 0.045), (0.55, 0.37, 0.06), 0.9)
    put(s & (np.maximum(np.abs(u), np.abs(v)) < 0.19), (0.45, 0.3, 0.05), 0.9)
    s = sym == 1       # desk
    top = (np.abs(u) < 0.76) & (v > 0.02) & (v < 0.3)
    legs = (np.abs(np.abs(u) - 0.56) < 0.13) & (v > -0.6) & (v <= 0.02)
    drawer = (u > 0.02) & (u < 0.5) & (v > -0.26) & (v <= 0.02)
    put(s & (top | legs | drawer), (0.42, 0.18, 0.07))
    put(s & (np.abs(u - 0.26) < 0.07) & (np.abs(v + 0.11) < 0.035), (0.9, 0.7, 0.2), 0.9)
    put(s & top & (v > 0.2), (0.06, 0.4, 0.22))
    s = sym == 2       # heart
    hx, hy = u / 0.62, (v + 0.08) / 0.62
    h = (hx * hx + hy * hy - 0.62) ** 3 - hx * hx * hy ** 3
    put(s & (h < 0), (0.76, 0.05, 0.08))
    put(s & (np.hypot(u + 0.27, v - 0.17) < 0.1), (1.0, 0.7, 0.7))
    s = sym == 3       # skull
    head = (np.hypot(u, v - 0.14) < 0.5) | ((np.abs(u) < 0.27) & (v > -0.6) & (v < -0.1))
    put(s & head, (0.2, 0.16, 0.24))
    eyes = (np.hypot(np.abs(u) - 0.2, v - 0.08) < 0.13) | ((np.abs(u) < 0.07) & (v > -0.19) & (v < -0.05)) | ((np.abs(((u + 0.27) % 0.135) - 0.067) < 0.016) & (np.abs(u) < 0.25) & (v > -0.57) & (v < -0.34))
    put(s & eyes, (0.92, 0.87, 0.72))
    put(np.abs(np.abs(v) - 1.0) < 0.035, (0.5, 0.36, 0.1), 0.9)
    o.base[front] *= (1 - 0.35 * smooth(0.55, 1.0, np.abs(v[front])))[:, None]
    return o


# ---- desk: fine dark mahogany under clear lacquer ---------------------------------------------------------------------
def _mahogany(c, tone, seed=0):
    o = Out(c, tone, 0.14, 0.0)
    warp = (fbm(c.P, 2.5, 2, 151 + seed) - 0.5) * 0.012
    end = np.abs(c.N[:, 0]) > 0.75                        # on the end faces the grain runs along Z, elsewhere along X
    g = np.zeros(c.n, np.float32); pores = np.zeros(c.n, np.float32); ribbon = np.zeros(c.n, np.float32)
    for s, sc in ((end, (260, 260, 7)), (~end, (7, 260, 260))):
        if not s.any(): continue
        q = c.P[s] + warp[s][:, None]
        g[s] = fbm(q, sc, 3, 152 + seed); pores[s] = fbm(q, tuple(v * 3 if v > 100 else v * 5 for v in sc), 2, 153 + seed)
        ribbon[s] = fbm(q, tuple(v / 9 if v > 100 else v / 3 for v in sc), 3, 154 + seed)
    o.base *= (1 + (g - 0.5) * 0.22 + (ribbon - 0.5) * 0.2)[:, None]
    o.base *= (1 - smooth(0.66, 0.78, pores) * 0.14)[:, None]
    o.rough += (fbm(c.P, 9, 3, 155) - 0.5) * 0.06 + scratches(c, 156, 0.76) * 0.14
    o.height += (g - 0.5) * 8e-6
    w = wear_mask(c, 0.6, 157)
    o.base = mix(o.base, np.asarray(tone) * 1.7, w * 0.45); o.rough = mix(o.rough, 0.3, w)
    o.base *= (0.72 + 0.28 * c.ao)[:, None]
    return o


def desk_wood(c): return _mahogany(c, (0.205, 0.068, 0.042))
def desk_drawer(c): return _mahogany(c, (0.27, 0.098, 0.052), 20)
def desk_trim(c): return _mahogany(c, (0.135, 0.044, 0.03), 40)


# ---- rifle: clean, separate finishes ----------------------------------------------------------------------------------
def _clean(c, colour, rough, metal_, wear=(0.82, 0.83, 0.85), wear_gain=1.0, grain=0.04):
    o = Out(c, colour, rough, metal_)
    g = fbm(c.P, 700, 2, 161)
    o.base *= (1 + (g - 0.5) * grain + (fbm(c.P, 5, 2, 162) - 0.5) * 0.05)[:, None]
    o.rough += (g - 0.5) * 0.04
    o.height += (g - 0.5) * 1.0e-5
    s = scratches(c, 163, 0.77)
    o.base = mix(o.base, wear, s * 0.25)
    w = smooth(0.22, 0.6, c.edge) * smooth(0.36, 0.56, fbm(c.P, 55, 3, 164)) * wear_gain
    o.base = mix(o.base, wear, w); o.rough = mix(o.rough, 0.26, w); o.metal = mix(o.metal, 1.0, w)
    o.base *= (0.8 + 0.2 * c.ao)[:, None]
    return o


def anodised(c): return _clean(c, (0.36, 0.39, 0.45), 0.4, 0.9)
def anodised_black(c): return _clean(c, (0.21, 0.215, 0.235), 0.34, 0.85, wear_gain=0.7)
def mag_steel(c): return _clean(c, (0.30, 0.30, 0.31), 0.47, 0.85)
def worn_steel(c): return _clean(c, (0.47, 0.46, 0.45), 0.34, 1.0, wear_gain=0.9)


def furniture(c):
    """Moulded polymer in a warm stone grey."""
    o = _clean(c, (0.34, 0.29, 0.23), 0.62, 0.0, wear=(0.47, 0.42, 0.35), wear_gain=0.6, grain=0.06)
    g = fbm(c.P, 520, 2, 165)
    o.height += (g - 0.5) * 1.4e-4
    o.metal[:] = 0.0
    return o


# ---- strap ------------------------------------------------------------------------------------------------------------
def webbing(c): return cord(c, (0.42, 0.35, 0.2), 0.9, 1700.0, 0.35)
def webbing_dark(c): return cord(c, (0.11, 0.11, 0.09), 0.85, 1500.0, 0.5)
def rope_old(c): return cord(c, (0.42, 0.34, 0.2), 0.92, 700.0, 0.6)


# ---- spear head: polished flats, one straight ground bevel along each edge --------------------------------------------
def spear_steel(c):
    o = _clean(c, (0.50, 0.52, 0.56), 0.26, 1.0, wear=(0.9, 0.91, 0.94), grain=0.03)
    w = -np.interp(c.P[:, 2], c.model.blade_z, c.model.blade_edge)
    d = w - np.abs(c.P[:, 1])
    bevel = smooth(np.minimum(0.0135, w * 0.45), np.minimum(0.0115, w * 0.38), d)
    o.base = mix(o.base, (0.82, 0.84, 0.88), bevel); o.rough = mix(o.rough, 0.17, bevel)
    brushed = fbm(c.P, (2500, 2500, 40), 2, 166)
    o.base *= (1 + (brushed - 0.5) * 0.08)[:, None]
    return o


# ---- the raised slab --------------------------------------------------------------------------------------------------
def slab(c):
    o = rock(c, 0.0)
    band = c.P[:, 1] + 0.22 * c.P[:, 2] + (fbm(c.P, 3, 3, 171) - 0.5) * 0.12
    layer = fbm(np.stack([band, band * 0, band * 0], 1), (13, 1, 1), 2, 172)
    o.base *= (1 + (layer - 0.5) * 0.3)[:, None]
    o.base = mix(o.base, o.base * np.array((1.08, 1.0, 0.9), np.float32), smooth(0.52, 0.68, layer))
    crack = np.exp(-((fbm(c.P, (6, 4, 6), 5, 177) - 0.5) / 0.009) ** 2) * smooth(0.42, 0.6, fbm(c.P, 3, 3, 178))
    o.base *= (1 - crack * 0.6)[:, None]; o.height -= crack * 0.008
    fresh = smooth(1.55, 1.85, c.P[:, 1]) * smooth(0.6, 0.2, c.N[:, 1])
    o.base = mix(o.base, o.base * 1.3, fresh)
    soil = smooth(0.42, 0.05, c.P[:, 1] + (fbm(c.P, 14, 3, 173) - 0.5) * 0.3)
    o.base = mix(o.base, (0.17, 0.11, 0.065), soil * 0.85); o.rough = mix(o.rough, 0.95, soil)
    n = fbm(c.P, 11, 4, 174)
    moss = np.maximum(smooth(0.3, 0.65, c.N[:, 1] + (n - 0.5) * 1.3),
                      smooth(1.72, 1.9, c.P[:, 1] + (n - 0.5) * 0.55) * smooth(0.4, 0.52, fbm(c.P, 24, 3, 175)))
    mg = fbm(c.P, 95, 4, 176)
    o.base = mix(o.base, mix((0.08, 0.14, 0.03), (0.33, 0.42, 0.1), mg), moss)
    o.rough = mix(o.rough, 0.95, moss); o.height += moss * (mg - 0.3) * 0.012
    return o


def soil(c):
    o = Out(c, (0.2, 0.135, 0.08), 0.95, 0.0)
    a = fbm(c.P, 17, 4, 181); b = fbm(c.P, 90, 3, 182)
    o.base *= (0.6 + 0.8 * a)[:, None]; o.base *= (1 + (b - 0.5) * 0.6)[:, None]
    o.height += (b - 0.5) * 0.008 + (a - 0.5) * 0.01
    o.base *= (0.5 + 0.5 * c.ao)[:, None]
    return o


# ---- second set -------------------------------------------------------------------------------------------------------
def holy_gold(c):
    o = gold(c)
    o.base = mix(o.base, (1.0, 0.76, 0.3), 0.45)
    o.metal *= 0.72; o.rough = o.rough + 0.04
    return o


def arc(c):
    """The live line inside the thunderbolt."""
    o = Out(c, (0.55, 0.8, 1.0), 0.15, 0.0)
    f = fbm(c.P, 140, 3, 201)
    o.emis[:] = mix((0.25, 0.55, 1.0), (0.92, 0.97, 1.0), smooth(0.4, 0.65, f))
    return o


def arc_core(c):
    """Dark blue crystal the live lines run over."""
    o = Out(c, (0.03, 0.06, 0.16), 0.07, 0.4)
    v = np.exp(-((fbm(c.P, (90, 90, 40), 4, 202) - 0.5) / 0.012) ** 2)
    o.emis[:] = (v * 0.75)[:, None] * np.array((0.3, 0.6, 1.0), np.float32)
    o.base = mix(o.base, (0.3, 0.55, 0.9), v)
    return o


def basalt(c):
    o = Out(c, (0.19, 0.2, 0.215), 0.72, 0.0)
    a = fbm(c.P, 7, 5, 211); b = fbm(c.P, 55, 4, 212)
    o.base = mix((0.24, 0.25, 0.27), (0.5, 0.48, 0.45), smooth(0.32, 0.68, a))
    o.base *= (1 + (b - 0.5) * 0.55)[:, None]
    o.base = mix(o.base, (0.55, 0.53, 0.48), smooth(0.7, 0.8, fbm(c.P, 170, 2, 213)) * 0.45)
    crack = np.exp(-((fbm(c.P, (11, 11, 6), 5, 214) - 0.5) / 0.009) ** 2) * smooth(0.42, 0.6, fbm(c.P, 5, 3, 215))
    o.base *= (1 - crack * 0.6)[:, None]
    o.height += (b - 0.5) * 0.006 + (fbm(c.P, 200, 3, 216) - 0.5) * 0.0012 - crack * 0.005
    w = smooth(0.12, 0.55, c.edge) * smooth(0.35, 0.6, fbm(c.P, 40, 3, 217))
    o.base = mix(o.base, (0.56, 0.54, 0.5), w * 0.7); o.rough = mix(o.rough, 0.55, w)
    n = fbm(c.P, 16, 4, 218)
    moss = np.maximum(smooth(0.82, 0.55, c.ao) * smooth(0.4, 0.55, n), smooth(0.62, 0.7, fbm(c.P, 6.5, 4, 219)) * smooth(0.4, 0.6, n))
    moss = np.maximum(moss, crack * smooth(0.46, 0.56, n))
    # the hands keep the stone bare and polished
    held = np.maximum(smooth(0.16, 0.09, np.abs(c.P[:, 2])), smooth(0.14, 0.08, np.abs(c.P[:, 2] + 0.3)))
    moss *= 1 - held
    mg = fbm(c.P, 120, 4, 220)
    o.base = mix(o.base, mix((0.14, 0.24, 0.04), (0.5, 0.62, 0.14), mg), moss)
    o.rough = mix(o.rough, 0.95, moss); o.height += moss * (mg - 0.3) * 0.008
    o.base = mix(o.base, o.base * 0.75, held); o.rough = mix(o.rough, 0.42, held)
    o.base *= (0.55 + 0.45 * c.ao)[:, None]
    return o


def root_wood(c): return wood_(c, (0.09, 0.055, 0.032), (0.27, 0.18, 0.1), 0.8, ring=60)


def jade_blade(c):
    """Clear green stone with a light standing inside it: brightest along the ridge, clouds and veins deeper in."""
    o = Out(c, (0.2, 0.62, 0.45), 0.07, 0.0)
    q = c.P * np.array((1, 1, 0.45), np.float32)
    w = np.stack([fbm(q, 24, 4, 221), fbm(q, 24, 4, 222), fbm(q, 24, 4, 223)], 1) - 0.5
    q = q + w * 0.05
    m = fbm(q, 40, 5, 224)
    half = np.interp(c.P[:, 2], c.model.blade_z, c.model.blade_edge)
    u = np.clip(np.abs(c.P[:, 1]) / np.maximum(half, 1e-4), 0, 1)
    o.base = mix((0.04, 0.3, 0.2), (0.34, 0.75, 0.55), smooth(0.3, 0.7, m))
    milk = smooth(0.54, 0.76, fbm(q, 65, 4, 225))
    o.base = mix(o.base, (0.78, 0.93, 0.8), milk * 0.65)
    edge = smooth(0.55, 0.95, u)
    o.base = mix(o.base, (0.55, 0.92, 0.72), edge * 0.55)      # thin stone at the edge looks lighter
    vein = np.exp(-((fbm(q, 30, 4, 226) - 0.5) / 0.012) ** 2)
    o.base = mix(o.base, (0.02, 0.18, 0.12), vein * 0.5)
    core = smooth(0.5, 0.0, u)
    line = np.exp(-(u / 0.11) ** 2)
    o.base *= (1 - 0.3 * np.exp(-((u - 0.34) / 0.14) ** 2))[:, None]
    o.base = mix(o.base, (0.8, 1.0, 0.86), line * 0.7)
    glow = core * (0.08 + 0.2 * smooth(0.35, 0.7, m)) + line * 0.55 + edge * 0.12 + milk * 0.08
    o.emis[:] = glow[:, None] * np.array((0.25, 0.85, 0.55), np.float32)
    o.rough += vein * 0.1
    return o


def silk_jade(c): return cord(c, (0.07, 0.3, 0.23), 0.65, 1800.0, 0.3)
def tassel_jade(c): return cord(c, (0.12, 0.5, 0.38), 0.55, 900.0, 0.2)


def satin(c):
    # part metal on purpose: the game reflects little from the camera side, and a full metal blade turns black
    o = _clean(c, (0.66, 0.68, 0.72), 0.3, 0.45, wear=(0.9, 0.91, 0.94), grain=0.02)
    b = fbm(c.P, (60, 3000, 90), 2, 231)
    o.base *= (1 + (b - 0.5) * 0.14)[:, None]; o.rough += (b - 0.5) * 0.1; o.height += (b - 0.5) * 6e-6
    return o


def ground_edge(c):
    o = _clean(c, (0.86, 0.88, 0.92), 0.2, 0.5, grain=0.02)
    return o


def g10(c):
    """Layered grip scales: dark olive-black with a fine weave."""
    o = Out(c, (0.115, 0.13, 0.11), 0.55, 0.0)
    g = (fbm(c.P, 1100, 2, 234) - 0.5) * 2.0
    layer = fbm(c.P, (900, 120, 40), 3, 232)
    o.base *= (1 + g * 0.18 + (layer - 0.5) * 0.7)[:, None]; o.height += g * 9e-5
    w = smooth(0.15, 0.6, c.edge) * smooth(0.35, 0.6, fbm(c.P, 70, 3, 233))
    o.base = mix(o.base, (0.3, 0.3, 0.25), w * 0.8); o.rough = mix(o.rough, 0.36, w)
    o.base *= (0.7 + 0.3 * c.ao)[:, None]
    return o


def kydex(c):
    o = polymer(c)
    o.base *= 1.45
    return o


def pistol_slide(c): return _clean(c, (0.36, 0.38, 0.43), 0.34, 0.55, wear_gain=1.0)
def fitting(c): return _clean(c, (0.46, 0.46, 0.47), 0.34, 0.55, wear_gain=0.9)


# keyboard --------------------------------------------------------------------------------------------------------------
def _rainbow(t):
    h = (t % 1.0) * 6.0
    return np.clip(np.stack([np.abs(h - 3) - 1, 2 - np.abs(h - 2), 2 - np.abs(h - 4)], 1), 0, 1).astype(np.float32)


def _cracks(c, o, at_z, slope):
    d = np.abs(c.P[:, 2] - at_z - slope * c.P[:, 1] - (fbm(c.P, 55, 4, 245) - 0.5) * 0.045)
    k = smooth(0.0019, 0.0006, d)
    o.base = mix(o.base, (0.012, 0.01, 0.012), k); o.emis *= (1 - k)[:, None]; o.height -= k * 0.0009
    rim = smooth(0.005, 0.002, d) * (1 - k)
    o.base = mix(o.base, (0.42, 0.4, 0.44), rim * 0.35)


def kb_case(c):
    o = coated(c, (0.13, 0.125, 0.14), 0.44, (0.4, 0.38, 0.4), chip=0.9, vary=0.2)
    _cracks(c, o, 0.325, 0.35); _cracks(c, o, 0.02, -0.5)
    return o


def _cap(c, colour):
    o = keycap(c)
    s = o.emis.sum(1) < 0.05
    o.base[s] = np.asarray(colour, np.float32) * (0.6 + 0.4 * c.ao[s])[:, None] * (1 + (fbm(c.P[s], 120, 3, 246) - 0.5) * 0.35)[:, None]
    return o


def cap_lime(c): return _cap(c, (0.45, 0.66, 0.12))
def cap_pink(c): return _cap(c, (0.75, 0.2, 0.45))
def cap_bone(c): return _cap(c, (0.66, 0.6, 0.45))


def kb_plate(c):
    o = Out(c, (0.05, 0.05, 0.06), 0.3, 0.6)
    dead = smooth(0.42, 0.55, fbm(c.P, (20, 14, 14), 3, 244))             # patches of dead lights
    o.emis[:] = _rainbow(c.P[:, 2] * 2.1 + 0.05) * (0.12 + 0.36 * dead)[:, None]
    grime(c, o, 0.7)
    return o


def keycap(c):
    o = Out(c, (0.13, 0.125, 0.145), 0.45, 0.0)
    hue = _rainbow(c.P[:, 2] * 2.1 + 0.05)
    side = smooth(0.8, 0.45, np.abs(c.N[:, 0]))
    low = smooth(-0.0225, -0.0165, c.P[:, 0])                 # light spills up the skirt from the plate
    o.emis[:] = hue * (side * low * 0.55)[:, None]
    o.base = mix(o.base, hue * 0.3, side * low)
    # a made-up legend on the top: a few strokes picked by where the key sits
    top = (c.N[:, 0] < -0.85)
    keys = np.asarray(c.model.key_centres, np.float32)
    idx = np.zeros(c.n, np.int32)
    for s0 in range(0, c.n, 40000):
        s = slice(s0, s0 + 40000)
        d = ((c.P[s][:, None, 1:3] - keys[None, :, :]) ** 2).sum(2)
        idx[s] = d.argmin(1)
    du = c.P[:, 2] - keys[idx, 1]; dv = c.P[:, 1] - keys[idx, 0]
    k = (idx * 7 + idx // 5 * 3) % 7
    du = du * 1.35; dv = dv * 1.35
    g = np.where(k == 0, (np.abs(du) < 0.0012) & (np.abs(dv) < 0.0045),
        np.where(k == 1, (np.abs(dv) < 0.0012) & (np.abs(du) < 0.0045),
        np.where(k == 2, np.abs(np.hypot(du, dv) - 0.0034) < 0.0011,
        np.where(k == 3, (np.abs(np.abs(du) - np.abs(dv)) < 0.0012) & (np.abs(du) < 0.004),
        np.where(k == 4, ((np.abs(du + 0.002) < 0.001) & (np.abs(dv) < 0.0042)) | ((np.abs(dv - 0.0032) < 0.001) & (np.abs(du) < 0.0028)),
        np.where(k == 5, (np.abs(np.abs(dv) - 0.0022) < 0.0009) & (np.abs(du) < 0.0036),
                 (np.abs(np.abs(du) + dv * 0.8 - 0.0016) < 0.0011) & (dv > -0.0032)))))))
    mark = top & g
    faded = mark & (fbm(c.P, 260, 2, 247) > 0.6)
    o.base[mark] = 0.8; o.emis[mark] = hue[mark] * 0.6
    o.base[faded] = 0.2; o.emis[faded] = 0
    worn = top & (fbm(c.P, 45, 3, 241) > 0.56)                # shine where the claws live
    o.rough[worn] = 0.22; o.base[worn] = o.base[worn] * 1.25
    o.base *= (1 + (fbm(c.P, 300, 2, 242) - 0.5) * 0.15)[:, None]
    w = smooth(0.2, 0.6, c.edge)
    o.base = mix(o.base, (0.4, 0.38, 0.42), w * 0.5)
    o.base *= (0.6 + 0.4 * c.ao)[:, None]
    grime(c, o, 0.55, (0.2, 0.15, 0.09), 0.6)
    _cracks(c, o, 0.325, 0.35)
    return o


def duct_tape(c):
    o = cord(c, (0.55, 0.56, 0.58), 0.42, 2500.0, 0.3)
    o.metal[:] = 0.35
    o.height += (fbm(c.P, 60, 3, 243) - 0.5) * 0.0008
    return o


def sticker_lime(c): return coated(c, (0.62, 0.85, 0.12), 0.3, (0.75, 0.75, 0.7), chip=1.0)
def sticker_pink(c): return coated(c, (0.95, 0.2, 0.55), 0.3, (0.75, 0.75, 0.7), chip=1.0)


# chair -----------------------------------------------------------------------------------------------------------------
def _hide(c, colour, rough):
    """Synthetic leather that has been lived in: grain, creases, flaking where it rubs."""
    o = Out(c, colour, rough, 0.0)
    g = fbm(c.P, 260, 3, 251); crease = np.exp(-((fbm(c.P, (14, 26, 14), 4, 252) - 0.5) / 0.012) ** 2)
    o.height += np.abs(g - 0.5) * -3.5e-4 - crease * 0.0003
    o.base *= (1 + (fbm(c.P, 11, 4, 253) - 0.5) * 0.22 - crease * 0.06)[:, None]
    flake = smooth(0.7, 0.74, fbm(c.P, 90, 5, 254)) * smooth(0.55, 0.66, fbm(c.P, 7, 3, 255))
    flake = np.maximum(flake, smooth(0.2, 0.6, c.edge) * smooth(0.42, 0.6, fbm(c.P, 40, 3, 256)))
    o.base = mix(o.base, (0.45, 0.4, 0.34), flake * 0.8); o.rough = mix(o.rough, 0.85, flake); o.height -= flake * 3e-4
    shine = smooth(0.52, 0.75, fbm(c.P, 6, 3, 257))
    o.rough = o.rough - shine * 0.14
    o.base *= (0.55 + 0.45 * c.ao)[:, None]
    return o


def hide_plum(c): return _hide(c, (0.29, 0.11, 0.36), 0.52)
def hide_black(c): return _hide(c, (0.095, 0.09, 0.11), 0.5)
def hide_lime(c): return _hide(c, (0.5, 0.74, 0.1), 0.5)
def stitch(c): return cord(c, (0.72, 0.9, 0.3), 0.7, 3000.0, 0.3)


def foam(c):
    o = Out(c, (0.86, 0.7, 0.3), 0.95, 0.0)
    a = fbm(c.P, 260, 3, 258); b = fbm(c.P, 45, 3, 259)
    pit = smooth(0.52, 0.72, a)
    o.base = np.asarray((0.74, 0.62, 0.34), np.float32) * np.ones((c.n, 1), np.float32)
    o.base *= (1 - pit * 0.25 + (b - 0.5) * 0.4)[:, None]
    o.height += -pit * 0.0018 + (b - 0.5) * 0.004
    o.base *= (0.6 + 0.4 * c.ao)[:, None]
    return o


def chair_plastic(c): return coated(c, (0.085, 0.085, 0.095), 0.38, (0.28, 0.28, 0.3), chip=0.45, vary=0.12)


def dark_soil(c):
    o = soil(c)
    o.base *= np.array((0.62, 0.64, 0.68), np.float32)
    o.base = mix(o.base, (0.3, 0.27, 0.22), smooth(0.68, 0.76, fbm(c.P, 75, 2, 260)) * 0.8)
    return o


# ---- second pass: the game mirrors little toward the camera, so worn and coated metal keeps part of its light ----------
def _lit(o, c, metal_k, bright, wear=(0.8, 0.8, 0.82), wear_k=0.8):
    o.metal = o.metal * metal_k
    o.base = np.clip(o.base * bright, 0, 1).astype(np.float32)
    w = smooth(0.18, 0.55, c.edge) * smooth(0.34, 0.55, fbm(c.P, 45, 3, 301)) * wear_k
    o.base = mix(o.base, wear, w); o.rough = mix(o.rough, 0.24, w)
    return o


def iron_lit(c): return _lit(black_iron(c), c, 0.45, 2.0, (0.66, 0.63, 0.58))
def club_lit(c):
    o = _lit(club_iron(c), c, 0.22, 2.25, (0.62, 0.56, 0.48), 0.55)
    o.rough = np.clip(o.rough + 0.08, 0, 1)
    return o
def gun_lit(c): return _lit(gunmetal(c), c, 0.55, 1.05, (0.66, 0.67, 0.7), 0.5)


def gold_lit(c):
    o = gold(c)
    o.base = mix(o.base, (1.0, 0.76, 0.3), 0.45); o.metal *= 0.7; o.rough = o.rough + 0.03
    return o


def brass_lit(c):
    o = brass(c)
    o.base = mix(o.base, (0.95, 0.72, 0.34), 0.4); o.metal *= 0.7
    return o


def blade_lit(c): return _lit(blade(c), c, 0.6, 1.08, (0.92, 0.93, 0.95))
def spear_lit(c):
    o = _lit(spear_steel(c), c, 0.25, 1.38, (0.95, 0.96, 0.98))
    o.rough = np.clip(o.rough + 0.07, 0, 1)
    return o


def haft_iron(c):
    o = _lit(black_iron(c), c, 0.22, 2.7, (0.7, 0.67, 0.6))
    o.rough = np.clip(o.rough + 0.08, 0, 1)
    return o


def haft_wood(c):
    o = oak_dark(c)
    o.base = np.clip(o.base * 1.7, 0, 1).astype(np.float32); o.rough = np.clip(o.rough + 0.06, 0, 1)
    return o
def anod_lit(c): return _lit(anodised(c), c, 0.62, 1.15)
def anod_black_lit(c): return _lit(anodised_black(c), c, 0.55, 1.45)
def mag_lit(c): return _lit(mag_steel(c), c, 0.55, 1.25)
def steel_lit(c): return _lit(worn_steel(c), c, 0.6, 1.08)


# ---- knife -------------------------------------------------------------------------------------------------------------
def _grind(c, o, amount):
    """Fine scratches running the way the stone ran: across the blade."""
    s = fbm(c.P, (60, 260, 2600), 2, 311)
    s2 = fbm(c.P, (60, 90, 900), 3, 312)
    o.base *= (1 + (s - 0.5) * amount + (s2 - 0.5) * amount * 0.6)[:, None]
    o.rough += (s - 0.5) * 0.18 + (fbm(c.P, 70, 4, 313) - 0.5) * 0.2
    o.height += (s - 0.5) * 8e-6


def kn_flat(c):
    o = _clean(c, (0.45, 0.48, 0.53), 0.32, 0.35, wear=(0.85, 0.87, 0.9), wear_gain=0.8, grain=0.03)
    _grind(c, o, 0.14)
    sc = scratches(c, 314, 0.74)
    o.base = mix(o.base, (0.78, 0.8, 0.84), sc * 0.5); o.rough = mix(o.rough, 0.2, sc)
    d = smooth(0.55, 0.75, fbm(c.P, 30, 4, 315)); o.base *= (1 - d * 0.18)[:, None]; o.rough += d * 0.12
    return o


def kn_bevel(c):
    o = _clean(c, (0.9, 0.93, 0.98), 0.14, 0.3, wear=(0.98, 0.99, 1.0), grain=0.02)
    _grind(c, o, 0.18)
    o.rough = np.clip(o.rough - 0.04, 0.07, 1)
    return o


def kn_edge(c):
    return _clean(c, (1.0, 1.0, 1.0), 0.07, 0.3, grain=0.0)


def kn_groove(c): return _clean(c, (0.14, 0.15, 0.17), 0.45, 0.6, wear_gain=0.3)
def kn_fitting(c): return _clean(c, (0.3, 0.29, 0.28), 0.38, 0.55, wear=(0.8, 0.78, 0.74), wear_gain=1.1, grain=0.06)


def kn_grip(c):
    """Canvas laminate: olive-brown layers, a diamond checker cut into it, polished where the hand rubs."""
    o = Out(c, (0.2, 0.175, 0.11), 0.68, 0.0)
    layer = fbm(c.P, (260, 420, 30), 3, 321)
    weave = fbm(c.P, 1300, 2, 322)
    o.base *= (1 + (layer - 0.5) * 0.9 + (weave - 0.5) * 0.45)[:, None]
    a = (c.P[:, 2] + c.P[:, 1]) / 0.0052; b = (c.P[:, 2] - c.P[:, 1]) / 0.0052
    groove = np.maximum(smooth(0.36, 0.48, np.abs(a % 1.0 - 0.5)), smooth(0.36, 0.48, np.abs(b % 1.0 - 0.5)))
    zone = smooth(0.052, 0.044, np.abs(c.P[:, 2] + 0.002)) * smooth(0.45, 0.75, np.abs(c.N[:, 0]))
    groove = groove * zone
    o.height += -groove * 6e-4 + (weave - 0.5) * 6e-5
    o.base *= (1 - groove * 0.55)[:, None]
    high = np.clip(smooth(0.12, 0.5, c.edge) + zone * (1 - groove) * smooth(0.52, 0.7, fbm(c.P, 55, 3, 323)), 0, 1)
    o.base = mix(o.base, (0.45, 0.39, 0.26), high * 0.65); o.rough = mix(o.rough, 0.34, high)
    o.base *= (0.55 + 0.45 * c.ao)[:, None]
    return o


# ---- sheath -------------------------------------------------------------------------------------------------------------
def sh_leather(c):
    o = leather_(c, (0.27, 0.14, 0.07), 0.55)
    scuff = smooth(0.56, 0.72, fbm(c.P, (60, 90, 35), 4, 331))
    o.base = mix(o.base, (0.55, 0.36, 0.2), scuff * 0.55); o.rough = mix(o.rough, 0.75, scuff)
    dark = smooth(0.5, 0.7, fbm(c.P, 26, 3, 332))
    o.base *= (1 - dark * 0.35)[:, None]
    return o


def sh_edge(c):
    o = leather_(c, (0.42, 0.25, 0.13), 0.4)
    o.base *= (1 + (fbm(c.P, (100, 100, 400), 2, 333) - 0.5) * 0.5)[:, None]
    return o


def sh_strap(c): return leather_(c, (0.15, 0.08, 0.045), 0.5)
def sh_thread(c): return cord(c, (0.82, 0.68, 0.42), 0.7, 3000.0, 0.45)
def sh_brass(c): return _clean(c, (0.68, 0.52, 0.27), 0.33, 0.65, wear=(0.95, 0.82, 0.5), grain=0.08)


# ---- pistol --------------------------------------------------------------------------------------------------------------
def ps_slide(c):
    o = _clean(c, (0.46, 0.5, 0.58), 0.28, 0.3, wear=(0.96, 0.97, 1.0), wear_gain=1.0, grain=0.03)
    w = smooth(0.14, 0.45, c.edge) * smooth(0.3, 0.48, fbm(c.P, 70, 3, 341))
    o.base = mix(o.base, (0.96, 0.97, 1.0), w); o.rough = mix(o.rough, 0.22, w)
    holster = smooth(0.6, 0.78, fbm(c.P, (40, 110, 18), 4, 342))
    o.base = mix(o.base, (0.55, 0.57, 0.61), holster * 0.45); o.rough = mix(o.rough, 0.27, holster)
    return o


def ps_black(c): return _clean(c, (0.14, 0.145, 0.16), 0.4, 0.45, wear=(0.7, 0.71, 0.74), grain=0.05)
def ps_barrel(c): return _clean(c, (0.72, 0.73, 0.76), 0.2, 0.55, wear=(0.95, 0.95, 0.97), grain=0.03)
def ps_dot(c): return Out(c, (0.8, 0.95, 0.75), 0.4, 0.0)


def ps_frame(c):
    o = _clean(c, (0.23, 0.19, 0.145), 0.62, 0.0, wear=(0.44, 0.37, 0.27), wear_gain=0.8, grain=0.08)
    o.metal[:] = 0.0
    o.height += (fbm(c.P, 700, 2, 343) - 0.5) * 5e-5
    d = smooth(0.55, 0.75, fbm(c.P, 35, 4, 344)); o.base *= (1 - d * 0.22)[:, None]
    return o


def ps_stipple(c):
    o = ps_frame(c)
    bump = fbm(c.P, 700, 2, 345)
    o.height += (bump - 0.5) * 6e-4
    o.base *= (0.72 + 0.4 * bump)[:, None]
    o.rough += 0.12
    return o


# ---- the maul ------------------------------------------------------------------------------------------------------------
def maul_stone(c):
    """Grey-olive rock in the same range as the mountain spirit's own body."""
    o = Out(c, (0.45, 0.44, 0.39), 0.8, 0.0)
    a = fbm(c.P, 6, 5, 351); b = fbm(c.P, 45, 4, 352)
    o.base = mix((0.42, 0.42, 0.39), (0.8, 0.75, 0.63), smooth(0.3, 0.7, a))
    o.base *= (1 + (b - 0.5) * 0.55)[:, None]
    band = c.P[:, 2] * 0.9 + c.P[:, 1] * 0.35 + (fbm(c.P, 4, 3, 353) - 0.5) * 0.16
    layer = fbm(np.stack([band, band * 0, band * 0], 1), (22, 1, 1), 2, 354)
    o.base *= (1 + (layer - 0.5) * 0.45)[:, None]
    o.base = mix(o.base, (0.78, 0.76, 0.66), smooth(0.7, 0.8, fbm(c.P, 140, 2, 355)) * 0.45)
    crack = np.exp(-((fbm(c.P, 8, 5, 356) - 0.5) / 0.01) ** 2) * smooth(0.4, 0.6, fbm(c.P, 4, 3, 357))
    o.base *= (1 - crack * 0.65)[:, None]
    o.height += (b - 0.5) * 0.008 + (fbm(c.P, 180, 3, 358) - 0.5) * 0.0015 - crack * 0.007 + (layer - 0.5) * 0.004
    w = smooth(0.12, 0.5, c.edge) * smooth(0.35, 0.6, fbm(c.P, 30, 3, 359))
    o.base = mix(o.base, (0.82, 0.78, 0.68), w * 0.6)
    n = fbm(c.P, 13, 4, 360)
    moss = np.maximum(smooth(0.86, 0.55, c.ao) * smooth(0.36, 0.52, n), smooth(0.56, 0.66, fbm(c.P, 5.5, 4, 361)) * smooth(0.42, 0.56, n))
    moss = np.maximum(moss, crack * smooth(0.44, 0.54, n))
    mg = fbm(c.P, 100, 4, 362)
    o.base = mix(o.base, mix((0.19, 0.24, 0.08), (0.46, 0.52, 0.21), mg), moss)
    o.rough = mix(o.rough, 0.95, moss); o.height += moss * (mg - 0.3) * 0.012
    o.base *= (0.5 + 0.5 * c.ao)[:, None]
    return o


def maul_root(c):
    """Old bark: long ridges following the twist, pale where hands and stone have rubbed it."""
    o = Out(c, (0.3, 0.21, 0.12), 0.75, 0.0)
    ang = np.arctan2(c.P[:, 1], c.P[:, 0]) - c.P[:, 2] * 5.0
    r = np.hypot(c.P[:, 0], c.P[:, 1])
    q = np.stack([np.cos(ang) * r, np.sin(ang) * r, c.P[:, 2] * 0.09], 1).astype(np.float32)
    g = fbm(q, (150, 150, 150), 4, 371)
    o.base = mix((0.22, 0.165, 0.115), (0.43, 0.35, 0.25), smooth(0.34, 0.68, g))
    o.base *= (1 + (fbm(c.P, 12, 4, 372) - 0.5) * 0.45)[:, None]
    o.height += (g - 0.5) * 0.007 + (fbm(c.P, 260, 2, 373) - 0.5) * 0.001
    held = np.maximum(smooth(0.15, 0.08, np.abs(c.P[:, 2])), smooth(0.13, 0.07, np.abs(c.P[:, 2] + 0.3)))
    o.base = mix(o.base, (0.6, 0.46, 0.28), held * 0.4); o.rough = mix(o.rough, 0.42, held)
    moss = smooth(0.8, 0.5, c.ao) * smooth(0.48, 0.62, fbm(c.P, 18, 4, 374)) * (1 - held)
    o.base = mix(o.base, (0.3, 0.42, 0.1), moss)
    o.base *= (0.55 + 0.45 * c.ao)[:, None]
    return o


def tear_edge(c):
    """The torn lip of the cover: pale woven backing with dark in the fold."""
    o = cord(c, (0.2, 0.17, 0.15), 0.9, 2400.0, 0.3)
    o.base *= (0.35 + 0.65 * c.ao)[:, None]
    return o


# ---- the gambler's desk ------------------------------------------------------------------------------------------------
def desk_white(c):
    o = Out(c, (0.86, 0.85, 0.83), 0.42, 0.0)
    o.base *= (1 + (fbm(c.P, 6, 4, 401) - 0.5) * 0.14)[:, None]
    ring = np.exp(-((fbm(c.P, 9, 4, 402) - 0.62) / 0.012) ** 2)                            # old drink rings and smears
    o.base = mix(o.base, (0.55, 0.42, 0.28), ring * 0.45)
    s = scratches(c, 403, 0.73); o.base = mix(o.base, (0.55, 0.53, 0.5), s * 0.5); o.rough += s * 0.2
    chip = np.clip(smooth(0.2, 0.55, c.edge) * smooth(0.45, 0.6, fbm(c.P, 38, 3, 404)) + smooth(0.73, 0.76, fbm(c.P, 30, 5, 405)), 0, 1)
    o.base = mix(o.base, (0.66, 0.47, 0.27), chip); o.rough = mix(o.rough, 0.7, chip); o.height -= chip * 5e-4
    o.base *= (0.72 + 0.28 * c.ao)[:, None]
    return o


def desk_ply(c):
    o = wood_(c, (0.55, 0.37, 0.2), (0.82, 0.62, 0.38), 0.5, ring=38, axis=0)
    o.base = np.clip(o.base * 1.08, 0, 1).astype(np.float32)
    return o


def desk_pad(c): return cord(c, (0.16, 0.52, 0.5), 0.9, 1800.0, 0.35)
def desk_leg(c): return coated(c, (0.68, 0.7, 0.74), 0.4, (0.36, 0.36, 0.38), 0.5, 0.35, chip=0.7, vary=0.08)
def desk_accent(c): return coated(c, (0.52, 0.8, 0.1), 0.36, (0.4, 0.4, 0.42), 0.4, 0.35, chip=0.6)
def desk_tin(c): return _clean(c, (0.82, 0.83, 0.86), 0.28, 0.6, grain=0.05)


def _can(c, colour, band):
    o = _clean(c, colour, 0.28, 0.35, wear=(0.85, 0.86, 0.9), wear_gain=0.6, grain=0.03)
    y = c.P[:, 1]
    stripe = smooth(0.5, 0.62, np.sin((y + np.arctan2(c.N[:, 2], c.N[:, 0]) * 0.011) * 150))     # a slanted band, no lettering
    o.base = mix(o.base, band, stripe)
    return o


def can_lime(c): return _can(c, (0.55, 0.86, 0.08), (0.06, 0.07, 0.08))
def can_violet(c): return _can(c, (0.5, 0.2, 0.82), (0.92, 0.9, 0.95))
def can_orange(c): return _can(c, (0.96, 0.44, 0.06), (0.95, 0.85, 0.2))


def desk_led(c):
    o = Out(c, (0.8, 0.8, 0.85), 0.2, 0.0)
    hue = _rainbow(c.P[:, 0] * 0.34 + c.P[:, 2] * 0.55 + 0.78)
    o.base = np.clip(hue * 0.75 + 0.2, 0, 1).astype(np.float32)
    o.emis[:] = np.clip(hue * 0.9 + 0.06, 0, 1)
    return o


def run(key, c):
    return globals()[key](c)
