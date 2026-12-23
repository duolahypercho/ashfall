"""Second set: see DESIGN_MOVES.md sections 3 and 4. Same axes: long axis +Z, up +Y, origin in the main hand."""
import math, random
import numpy as np
from mathutils import Vector, Matrix
from kit import (Model, V, X, Y, Z, loft, lathe, tube, helix, torus, box, extrude, ball, stud, frame, emit, fbm)
from models import TAU, RX, RY, RZ, T, about, lin, wrap, tassel, screws, _rock


def superellipse(hw, hh, z, n=28, e=0.6, cx=0.0, cy=0.0):
    out = []
    for i in range(n):
        a = TAU * i / n
        c, s = math.cos(a), math.sin(a)
        out.append(V((cx + hw * math.copysign(abs(c) ** e, c), cy + hh * math.copysign(abs(s) ** e, s), z)))
    return out


# =====================================================================================================================
def vajra():
    """Raiken's two-ended thunderbolt."""
    m = Model('vajra')
    g = m.part('grip')
    lathe(g, [(z, 0.0138 + 0.0022 * math.cos(z / 0.05 * math.pi / 2)) for z in lin(-0.05, 0.05, 15)], 40, 'holy_gold')
    for z in (-0.04, -0.032, 0.032, 0.04):
        torus(g, (0, 0, z), 0.0156, 0.0022, 'holy_gold', 40, 8)
    torus(g, (0, 0, 0), 0.0163, 0.0032, 'holy_gold', 40, 10)
    for k in range(10):
        a = TAU * k / 10
        ball(g, (0.0176 * math.cos(a), 0.0176 * math.sin(a), 0), 0.0034, 'holy_gold', 2)
    for s, name in ((1, 'head_front'), (-1, 'head_back')):
        h = m.part(name)
        def Zs(z): return s * z
        def lp(prof, seg, mat, **kw):
            pr = [(Zs(z), r) for z, r in prof]
            if s < 0: pr = pr[::-1]
            lathe(h, pr, seg, mat, **kw)
        lp([(0.048, 0.0138), (0.052, 0.021), (0.058, 0.0225), (0.062, 0.017), (0.068, 0.026), (0.078, 0.0285), (0.082, 0.022), (0.086, 0.012)], 40, 'holy_gold')
        torus(h, (0, 0, Zs(0.055)), 0.0222, 0.002, 'holy_gold', 40, 8)
        for k in range(16):                                  # lotus petals cupping the core
            a = TAU * (k + 0.5) / 16
            rings = []
            for t in lin(0, 1, 7):
                r = 0.0205 + 0.0095 * math.sin(math.pi * t * 0.8); half = 0.17 * math.sin(math.pi * min(1, 0.2 + 0.8 * t)) + 0.01
                z = Zs(0.064 + 0.03 * t)
                rings.append([V((rr * math.cos(a + f * half), rr * math.sin(a + f * half), z)) for f, rr in ((-1, r), (0, r + 0.0032), (1, r), (0, r - 0.0012))])
            loft(h, rings, 'holy_gold')
        # the core and its live line
        lp([(0.084, 0.0065), (0.096, 0.0095), (0.14, 0.0078), (0.178, 0.0045), (0.19, 0.0022)], 8, 'arc_core')
        for hand in (0.0, math.pi):
            tube(h, [V(((0.0099 - 0.006 * t) * math.cos(hand + t * 5.5), (0.0099 - 0.006 * t) * math.sin(hand + t * 5.5), Zs(0.09 + 0.096 * t))) for t in lin(0, 1, 40)], 0.00135, 6, 'arc')
        # four prongs bow out and close over it, meeting at the point
        for k in range(4):
            a = TAU * k / 4 + TAU / 8
            d = V((math.cos(a), math.sin(a), 0))
            pts, rad = [], []
            for t in lin(0, 1, 28):
                r = 0.017 + 0.03 * math.sin(math.pi * min(1.0, t * 1.04)) ** 0.9 * (1 - 0.15 * t) - 0.0165 * max(0, t - 0.78) / 0.22
                pts.append(d * r + V((0, 0, Zs(0.077 + 0.119 * t))))
                rad.append(0.0062 * (1 - 0.6 * t) + 0.0007)
            tube(h, pts, rad, 10, 'holy_gold', flat=0.62, up=tuple(d))
            # a small bud where each prong springs from the lotus
            ball(h, tuple(pts[3] + d * 0.003), 0.0055, 'holy_gold', 2, (1, 1, 1.5))
        lp([(0.183, 0.0028), (0.19, 0.0075), (0.197, 0.0058), (0.21, 0.0)], 8, 'holy_gold')   # the point they close on
    m.empty('tip', (0, 0, 0.21)); m.empty('butt', (0, 0, -0.21)); m.empty('base', (0, 0, 0.085)); m.empty('hang', (0, 0.018, 0))
    return m, dict(size=1024, edge_r=0.0012, ao_dist=0.02)


# =====================================================================================================================
def column(part, p0, p1, radius, seed, mat='basalt', sides=6, rings=22, jag0=0.0, jag1=0.035, rough=0.08, twist=0.0):
    """A basalt column: a prism with chamfered arrises, lumpy faces and broken ends. radius: fn(t)."""
    rnd = random.Random(seed)
    p0, p1 = V(p0), V(p1)
    axis = (p1 - p0).normalized()
    a0 = axis.orthogonal().normalized(); b0 = axis.cross(a0)
    corner = [TAU * k / sides + rnd.uniform(-0.18, 0.18) for k in range(sides)]
    stretch = [rnd.uniform(0.86, 1.14) for k in range(sides)]
    profile = []
    for k in range(sides):
        ca = (math.cos(corner[k]) * stretch[k], math.sin(corner[k]) * stretch[k])
        n = (k + 1) % sides
        cb = (math.cos(corner[n]) * stretch[n], math.sin(corner[n]) * stretch[n])
        for f in (0.09, 0.36, 0.64, 0.91):
            profile.append((ca[0] + (cb[0] - ca[0]) * f, ca[1] + (cb[1] - ca[1]) * f))
    j0 = [rnd.uniform(-1, 1) for _ in range(sides)]; j1 = [rnd.uniform(-1, 1) for _ in range(sides)]
    out = []
    for i in range(rings + 1):
        t = i / rings
        r = radius(t) if callable(radius) else radius
        ring = []
        for m_, (x, y) in enumerate(profile):
            d = a0 * x + b0 * y
            if twist: d = Matrix.Rotation(twist * t, 3, axis) @ d
            q = p0.lerp(p1, t)
            end = 0.0
            if i == 0: end = -jag0 * (0.5 + 0.5 * j0[m_ // 4] + 1.2 * fbm((m_ * 0.7, seed, 1.0), 2, seed))
            if i == rings: end = jag1 * (j1[m_ // 4] + 0.8 * fbm((m_ * 0.7, seed, 4.0), 2, seed))
            v = q + d * r + axis * end
            k = 1.0 + rough * 2.2 * fbm(v * 9.0, 4, seed) + rough * fbm(v * 31.0, 2, seed + 3)
            ring.append(q + d * r * k + axis * end)
        out.append(ring)
    for ring, sign, push in ((out[0], -1, jag0), (out[-1], 1, jag1)):          # close the ends with a broken dome
        c = sum(ring, V()) / len(ring)
        inner = [c + (v - c) * 0.55 + axis * sign * push * (0.5 + fbm(v * 23.0, 3, seed + 9)) for v in ring]
        tipr = [c + (v - c) * 0.08 + axis * sign * push * (0.7 + fbm(v * 17.0, 2, seed + 11)) for v in ring]
        if sign < 0: out = [tipr, inner] + out
        else: out = out + [inner, tipr]
    loft(part, out, mat)


def stone_maul():
    """One split boulder gripped by the roots of the twisted trunk that serves as its shaft, roped like the arena's stones."""
    from mathutils import noise as N_
    m = Model('stone_maul')
    C = V((0, 0, 1.2))
    SC = V((0.285, 0.445, 0.305))
    rnd = random.Random(44)
    planes = []
    for k in range(17):
        n = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1))).normalized()
        planes.append((n, rnd.uniform(0.76, 0.98)))
    planes += [(V((0, -1, 0)), 0.93), (V((0, 1, 0)), 0.95)]                    # two broad striking faces
    CUT = V((0.3, 0.1, 0.95)).normalized()

    def radius(u):
        k = 1.12
        for n, d in planes:
            c = u.dot(n)
            if c > 0.05: k = min(k, d / c)
        bed = u.z * 0.9 + u.y * 0.35 + 0.1 * N_.noise(u * 2.4)                  # broken beds, each standing out its own amount
        k += 0.085 * N_.noise(V((math.floor(bed / 0.2) * 5.7 + 0.3, 2.1, 7.7)))
        k -= 0.05 * max(0.0, abs((bed / 0.2) % 1.0 - 0.5) * 2.0 - 0.8) / 0.2
        split = abs(u.dot(CUT) - 0.1 - 0.11 * fbm(u * 2.6, 3, 5))              # the great split
        k *= 1.0 - 0.6 * max(0.0, 1 - split / 0.13) ** 0.6
        return k + 0.07 * fbm(u * 3.3, 4, 9) + 0.028 * fbm(u * 11.0, 3, 15)

    def surf(u, out=0.0):
        u = V(u).normalized()
        k = radius(u)
        return C + V((u.x * SC.x * k, u.y * SC.y * k, u.z * SC.z * k)) + V((u.x / SC.x, u.y / SC.y, u.z / SC.z)).normalized() * out
    head = m.part('head')
    ball(head, C, 1.0, 'maul_stone', 5, (SC.x, SC.y, SC.z), radius)
    for i, (d, s, sc) in enumerate((((0.5, 0.75, 0.6), 0.085, (1.2, 1, 0.55)), ((-0.8, -0.5, 0.35), 0.075, (0.6, 1.2, 1)), ((-0.3, 0.8, -0.55), 0.07, (1, 0.7, 1.2)), ((0.85, -0.45, -0.3), 0.065, (0.55, 1.1, 1)), ((0.1, -0.35, 0.95), 0.08, (1.1, 1.2, 0.5)))):
        u = V(d).normalized()
        _rock(head, surf(u, -0.035), s, 700 + i, sc, 3, 'maul_stone')            # slabs half broken off it
    shaft = m.part('shaft')

    def gnarl(z, ph, base):
        return base + 0.006 * math.sin(z * 17 + ph) + 0.005 * N_.noise(V((z * 9, ph, 0.0)))

    def strand(part, phase, r_off, thick, z0, z1, turns, seed, sides=9, n=56):
        pts, rad = [], []
        for i in range(n + 1):
            t = i / n; z = z0 + (z1 - z0) * t
            a = phase + turns * TAU * (z - z0) / 1.45
            swell = 1.0 + 0.5 * smooth01((z - 0.7) / 0.3)
            r = gnarl(z, phase, r_off) * swell
            pts.append(V((r * math.cos(a), r * math.sin(a), z)))
            rad.append(thick * (1 + 0.17 * N_.noise(V((z * 13, seed, 1.0))) + 0.09 * N_.noise(V((z * 41, seed, 3.0)))) * (1 + 0.25 * (swell - 1)))
        tube(part, pts, rad, sides, 'maul_root')
    lathe(shaft, [(-0.4, 0.035), (-0.3, 0.043), (0.5, 0.04), (1.02, 0.07)], 12, 'maul_root')
    for k in range(3):
        strand(shaft, TAU * k / 3, 0.03, 0.038, -0.42, 1.04, 1.15, k)
    for k in range(3):                                        # thin roots wound over the thick ones
        strand(shaft, TAU * k / 3 + 1.1, 0.064, 0.0085, -0.2 + 0.25 * k, 1.0, 1.5, 9 + k, 6, 40)
    for zc, a in ((0.34, 0.8), (0.62, 3.7)):                   # knots
        ball(shaft, (0.052 * math.cos(a), 0.052 * math.sin(a), zc), 0.033, 'maul_root', 3, (1, 1, 1.5), lambda u: 1 + 0.18 * fbm(u * 3, 3, 2))
    # the roots that take hold of the stone, lying on its faces
    grip = m.part('roots')
    for k in range(5):
        a = TAU * k / 5 + 0.5 + rnd.uniform(-0.25, 0.25)
        start = V((0.072 * math.cos(a), 0.072 * math.sin(a), 0.9))
        u0 = V((math.cos(a) * 0.55, math.sin(a) * 0.62, -0.85)).normalized()
        u1 = V((math.cos(a + rnd.uniform(-0.7, 0.7)) * 1.0, math.sin(a + rnd.uniform(-0.7, 0.7)) * 0.9, rnd.uniform(-0.3, 0.45))).normalized()
        pts = [start, start.lerp(surf(u0, 0.02), 0.55)]
        for i in range(22):
            t = i / 21
            u = (u0.lerp(u1, t) + V((N_.noise(V((t * 2.2, k, 0.0))), N_.noise(V((t * 2.2, k, 5.0))), 0)) * 0.11).normalized()
            pts.append(surf(u, 0.019 * (1 - t) + 0.002 * t))
        for _ in range(3):                                       # a root spans hollows rather than following every chip
            for i in range(2, len(pts) - 1): pts[i] = (pts[i - 1] + pts[i] * 2 + pts[i + 1]) / 4
        tube(grip, pts, [0.034 * (1 - i / (len(pts) - 1)) ** 0.9 + 0.004 for i in range(len(pts))], 9, 'maul_root')
        if k % 2 == 0:                                        # a side root
            q = 8
            ub = (pts[q] - C); ub = V((ub.x / SC.x, ub.y / SC.y, ub.z / SC.z)).normalized()
            side = [pts[q]] + [surf((ub + V((0.12 * j * math.sin(k), -0.1 * j, 0.11 * j * math.cos(k * 2)))).normalized(), 0.004 - 0.001 * j) for j in range(1, 6)]
            tube(grip, side, [0.014, 0.011, 0.009, 0.007, 0.005, 0.002], 6, 'maul_root')
    # the torn end: the trunk breaks into roots that still hold earth and pebbles
    base = m.part('torn_end')
    _rock(base, (0, 0, -0.42), 0.062, 83, (0.95, 1.0, 1.1), 4, 'soil')
    for k in range(10):
        a = TAU * k / 10 + rnd.uniform(-0.2, 0.2)
        d = V((math.cos(a), math.sin(a), 0))
        p3 = d * 0.045 + V((0, 0, -0.37))
        pts = [p3 - d * 0.02 + V((0, 0, 0.07)), p3]
        for j in range(1, 6):
            p3 = p3 + d * rnd.uniform(-0.004, 0.028) * (1 if j < 4 else -0.4) + V((rnd.uniform(-0.012, 0.012), rnd.uniform(-0.012, 0.012), -rnd.uniform(0.02, 0.042)))
            pts.append(p3)
        thick = 0.021 if k % 2 == 0 else 0.012
        tube(base, pts, [thick * (1 - 0.9 * j / 6) for j in range(7)], 6, 'maul_root')
    for k in range(9):
        a = rnd.uniform(0, TAU); z = rnd.uniform(-0.5, -0.37)
        _rock(base, (0.07 * math.cos(a), 0.07 * math.sin(a), z), rnd.uniform(0.016, 0.032), 600 + k, (1, 0.8, 1.2), 2, 'maul_stone' if k % 3 == 0 else 'soil')
    # straw rope where the roots leave the trunk, and round the boulder's waist; folded paper hangs from it
    rope = m.part('rope')

    def twist(path, thick, wraps):
        n = len(path) - 1
        for s in range(2):
            pts = []
            for i, q in enumerate(path):
                t = (path[min(i + 1, n)] - path[max(i - 1, 0)]).normalized()
                e1 = t.orthogonal().normalized(); e2 = t.cross(e1)
                ph = i / n * TAU * wraps + s * math.pi
                pts.append(q + e1 * (thick * 0.6 * math.cos(ph)) + e2 * (thick * 0.6 * math.sin(ph)))
            tube(rope, pts, thick, 6, 'rope_straw', caps=False)

    def waist(a):
        return surf((math.cos(a), math.sin(a), -0.5 + 0.04 * math.sin(2 * a)), 0.014)
    path = [waist(TAU * i / 72) for i in range(73)]
    for i in range(1, 72): path[i] = (path[i - 1] + path[i] * 2 + path[i + 1]) / 4          # a rope bridges the hollows
    twist(path, 0.017, 30)
    twist([V((0.106 * math.cos(TAU * i / 40), 0.106 * math.sin(TAU * i / 40), 0.84 + 0.008 * math.sin(TAU * i / 40))) for i in range(41)], 0.013, 18)
    sh = m.part('streamers')
    def side_x(y, z, sx):
        x = SC.x
        for _ in range(8):
            x = abs(surf((sx * x / SC.x, y / SC.y, (z - C.z) / SC.z)).x)
        return x
    for sx in (-1, 1):                                        # zigzag paper on the two faces the camera sees
        for z0 in (C.z - 0.15,):
            for seg in range(4):
                zc = z0 + (0.042 if seg % 2 else -0.01)
                y0, y1 = 0.03 - seg * 0.07, 0.03 - seg * 0.07 - 0.085
                quad = []
                for y, dz in ((y0, -0.034), (y0, 0.036), (y1, 0.03), (y1, -0.04)):
                    quad.append(V((sx * (max(side_x(y, zc + dz, sx), 0.0) + 0.036 + seg * 0.002), y, zc + dz)))
                loft(sh, [[q - V((0.0018, 0, 0)) for q in quad], [q + V((0.0018, 0, 0)) for q in quad]], 'paper')
    m.empty('grip2', (0, 0, -0.3)); m.empty('tip', (0, -0.36, 1.2)); m.empty('butt', (0, 0, -0.56)); m.empty('head_centre', (0, 0, 1.2))
    return m, dict(edge_r=0.01, ao_dist=0.15)


# =====================================================================================================================
def jian():
    """Lingyu's floating jade sword."""
    m = Model('jian')
    blade = m.part('blade')
    z0, z1 = 0.075, 0.80
    rings, bz, be = [], [], []
    for i in range(110):
        t = i / 109
        z = z0 + (z1 - z0) * t
        w = 0.0205 - 0.0045 * t - 0.0012 * math.sin(math.pi * t)
        if t > 0.86: w *= max(0.02, 1 - ((t - 0.86) / 0.14) ** 1.7)
        th = 0.0052 * (1 - 0.45 * t) * (1 if t < 0.95 else max(0.15, (1 - t) / 0.05))
        half = [(th * 0.34, w * 0.8), (th * 0.62, w * 0.5), (th * 0.82, w * 0.2), (th, 0.0)]
        sec = [(0, w)] + half + [(x, -y) for x, y in half[-2::-1]] + [(0, -w)] + [(-x, -y) for x, y in half[:-1]] + [(-x, y) for x, y in half[::-1]]
        rings.append([V((x, y, z)) for x, y in sec]); bz.append(z); be.append(w)
    loft(blade, rings, 'jade_blade')
    m.blade_z, m.blade_edge = bz, be
    guard = m.part('guard')
    for sx in (-1, 1):                                        # the guard: a downswept pair of wings on each side of the blade
        pts = [(0.052, 0.0), (0.066, sx * 0.012), (0.082, sx * 0.022), (0.072, sx * 0.031), (0.058, sx * 0.043), (0.038, sx * 0.047), (0.047, sx * 0.034), (0.05, sx * 0.022), (0.043, sx * 0.01), (0.045, 0.0)]
        extrude(guard, pts, 0.017, 'holy_gold', 'zy', 0, 0.0028, 2)
    for face in (-1, 1):
        ball(guard, (face * 0.0095, 0, 0.064), 0.0085, 'jade', 3, (0.45, 1, 1))
        torus(guard, (face * 0.0095, 0, 0.064), 0.0093, 0.0017, 'holy_gold', 28, 8, axis='x')
        for sx in (-1, 1):
            tube(guard, [(face * 0.0088, sx * 0.012, 0.06), (face * 0.0092, sx * 0.025, 0.064), (face * 0.009, sx * 0.033, 0.055), (face * 0.0088, sx * 0.028, 0.048), (face * 0.0088, sx * 0.023, 0.053)], [0.0016, 0.0016, 0.0013, 0.001, 0.0006], 6, 'holy_gold')
    loft(guard, [superellipse(0.0092, 0.0155, z, 24, 0.7) for z in (0.043, 0.049)] + [superellipse(0.0075, 0.013, 0.05, 24, 0.7)], 'holy_gold')
    h = m.part('handle')
    lathe(h, [(z, 0.0122 + 0.0015 * math.sin(math.pi * (z + 0.07) / 0.115)) for z in lin(-0.07, 0.045, 16)], 28, 'silk_jade', squash=(0.82, 1.12))
    wrap(h, -0.064, 0.04, 0.0137, 0.022, 0.0017, 'silk_jade', (0.82, 1.12))
    for z in (-0.068, -0.012, 0.042):
        lathe(h, [(z - 0.005, 0.012), (z - 0.003, 0.0158), (z + 0.003, 0.0158), (z + 0.005, 0.012)], 32, 'holy_gold', squash=(0.82, 1.12))
    lathe(h, [(-0.103, 0.0), (-0.101, 0.0065), (-0.094, 0.0125), (-0.086, 0.017), (-0.078, 0.0165), (-0.073, 0.0125), (-0.068, 0.013)], 32, 'holy_gold', squash=(0.75, 1.15))
    ball(h, (0, 0, -0.087), 0.0085, 'jade', 3, (1.7, 0.85, 0.85))
    torus(h, (0, 0, -0.109), 0.0068, 0.0019, 'holy_gold', 24, 8, axis='x')
    tl = m.part('tassel', (0, 0, -0.114))
    tube(tl, [(0, -0.001, -0.113), (0, -0.012, -0.122), (0, -0.03, -0.128)], 0.0017, 8, 'silk_jade')
    ball(tl, (0, -0.036, -0.13), 0.0085, 'jade', 3)
    torus(tl, (0, -0.036, -0.13), 0.0088, 0.0012, 'holy_gold', 24, 6, axis='y')
    lathe(tl, [(-0.053, 0.0065), (-0.048, 0.007), (-0.044, 0.0028)], 16, 'holy_gold', axis='y', centre=(0, 0, -0.13))
    tassel(tl, (0, -0.052, -0.13), 26, 0.095, 0.01, 'tassel_jade', 5, 0.0011, V((0, -0.93, -0.36)).normalized())
    m.empty('tip', (0, 0, 0.80)); m.empty('butt', (0, 0, -0.15)); m.empty('base', (0, 0, 0.075))
    return m, dict(size=1024, edge_r=0.0012, ao_dist=0.02)


# =====================================================================================================================
KNIFE_Z0, KNIFE_Z1 = 0.07, 0.235
PLUNGE = 0.0865


def _curve(t, pts):
    return float(np.interp(t, [a for a, _ in pts], [b for _, b in pts]))


def knife_outline(z):
    """(spine y, edge y) along the blade: clip point, deep belly. The point is at y 0.0038."""
    t = max(0.0, min(1.0, (z - KNIFE_Z0) / (KNIFE_Z1 - KNIFE_Z0)))
    top = _curve(t, [(0, 0.0185), (0.56, 0.019), (0.62, 0.0158), (0.72, 0.0112), (0.84, 0.0082), (0.93, 0.0062), (1.0, 0.0039)])
    bot = _curve(t, [(0, -0.020), (0.09, -0.020), (0.13, -0.0235), (0.5, -0.0245), (0.66, -0.0232), (0.78, -0.0185), (0.88, -0.0117), (0.95, -0.005), (1.0, 0.0037)])
    return top, min(bot, top - 0.0002)


def knife():
    """A full-tang fighting knife: saber-ground clip point, steel guard and striker pommel, layered canvas scales."""
    m = Model('knife')
    blade = m.part('blade')
    zs = sorted(set(lin(KNIFE_Z0, KNIFE_Z1, 70) + [PLUNGE - 0.0022, PLUNGE - 0.001, PLUNGE, PLUNGE + 0.001]))
    rings = []
    for z in zs:
        top, bot = knife_outline(z)
        h = top - bot
        t = (z - KNIFE_Z0) / (KNIFE_Z1 - KNIFE_Z0)
        th = 0.0031 * (1 - 0.8 * max(0.0, t - 0.7) / 0.3)
        ground = z >= PLUNGE
        grind = bot + h * (0.5 if ground else 0.015)                 # ground flat below the line, ricasso left square before it
        strip = bot + min(0.0048, h * 0.3) if ground else bot + h * 0.008
        edge_t = th * 0.2 if ground else th
        swedge = 0.16 if t > 0.56 else 1.0
        sw_y = top - min(0.0062, h * 0.45) if t > 0.56 else top - 0.0016
        side = [(edge_t, strip), (th, grind), (th, max(grind + 0.0003, sw_y)), (th * swedge, top)]
        rings.append([V((0, bot, z))] + [V((x, y, z)) for x, y in side] + [V((-x, y, z)) for x, y in side[::-1]])
    names = ['kn_edge', 'kn_bevel', 'kn_flat', 'kn_bevel', 'kn_flat', 'kn_bevel', 'kn_flat', 'kn_bevel', 'kn_edge']
    loft(blade, rings, lambda i, j: names[j] if zs[i] >= PLUNGE else 'kn_flat')
    for sx in (-1, 1):                                           # fuller: a narrow dark groove with bright lips
        for y, mat, r in ((0.0083, 'kn_groove', 0.0017), (0.0104, 'kn_edge', 0.00055), (0.0062, 'kn_edge', 0.00055)):
            tube(blade, [V((sx * 0.00305, y, z)) for z in lin(0.092, 0.15, 8)], [r * 0.2] + [r] * 6 + [r * 0.2], 6, mat, flat=0.35, up=(0, 1, 0))
    for k in range(5):                                           # thumb serrations on the spine
        extrude(blade, [(0.076 + k * 0.0048, 0.018), (0.0776 + k * 0.0048, 0.0208), (0.0792 + k * 0.0048, 0.018)], 0.0058, 'kn_bevel', 'zy', 0, 0.00035, 1)
    g = m.part('guard')
    extrude(g, [(0.062, 0.0215), (0.0705, 0.023), (0.0705, -0.022), (0.077, -0.0325), (0.0735, -0.0345), (0.065, -0.028), (0.061, -0.02)], 0.0155, 'kn_fitting', 'zy', 0, 0.0016, 1)
    h = m.part('handle')

    def profile(t):
        top = _curve(t, [(0, 0.0165), (0.25, 0.0185), (0.6, 0.0175), (1, 0.0155)])
        bot = _curve(t, [(0, -0.0235), (0.1, -0.018), (0.24, -0.0205), (0.36, -0.0165), (0.5, -0.0208), (0.62, -0.0168), (0.76, -0.0215), (0.9, -0.0185), (1, -0.019)])
        half = _curve(t, [(0, 0.0098), (0.18, 0.0094), (0.45, 0.0115), (0.8, 0.0098), (1, 0.0085)])
        return top, bot, half
    core, scales = [], {1: [], -1: []}
    for i in range(64):
        t = i / 63
        z = -0.055 + 0.117 * t
        top, bot, half = profile(t)
        core.append([V((x, y, z)) for x, y in ((0.0029, bot - 0.0009), (0.0029, top + 0.0009), (-0.0029, top + 0.0009), (-0.0029, bot - 0.0009))])
        for sx in (1, -1):
            sec = [(0.0027, top), (half * 0.66, top - 0.0004), (half, top - 0.0058), (half * 1.04, (top + bot) / 2), (half, bot + 0.0058), (half * 0.66, bot + 0.0004), (0.0027, bot)]
            scales[sx].append([V((sx * x, y, z)) for x, y in sec])
    loft(h, core, 'kn_fitting')
    for sx in (1, -1):
        loft(h, scales[sx], 'kn_grip')
        for z in (-0.038, 0.002, 0.042):
            t = (z + 0.055) / 0.117
            top, bot, half = profile(t)
            x = half * 1.04
            lathe(h, [(sx * (x - 0.0012), 0.0054), (sx * (x + 0.0009), 0.0052), (sx * (x + 0.001), 0.0032), (sx * (x + 0.0001), 0.0028), (sx * (x - 0.0002), 0.0)], 14, 'kn_fitting', centre=(0, -0.001, z), axis='x')
    extrude(h, [(-0.0655, 0.012), (-0.061, 0.0175), (-0.054, 0.0175), (-0.054, -0.0245), (-0.059, -0.0248), (-0.0655, -0.02), (-0.068, -0.006)], 0.0145, 'kn_fitting', 'zy', 0, 0.0018, 1)
    for sx in (-1, 1):
        torus(h, (sx * 0.0074, -0.01, -0.0598), 0.0032, 0.0009, 'kn_bevel', 18, 6, axis='x')
        lathe(h, [(sx * 0.0068, 0.0029), (sx * 0.0071, 0.0)], 14, 'void', centre=(0, -0.01, -0.0598), axis='x')
    m.empty('tip', (0, 0.0038, KNIFE_Z1)); m.empty('butt', (0, 0, -0.068)); m.empty('base', (0, 0, KNIFE_Z0))
    return m, dict(size=1024, edge_r=0.0007, ao_dist=0.01)


def knife_sheath():
    """A worn leather sheath with a welted, stitched seam, rivets, a metal chape and two strap loops. Same origin as the knife."""
    m = Model('knife_sheath')
    s = m.part('sheath')

    def edges(z):
        if z <= 0.205:
            top, bot = knife_outline(z)
            return top + 0.0062, bot - 0.0068
        u = (z - 0.205) / 0.04
        top, bot = knife_outline(0.205)
        return (top + 0.0062) * (1 - u) + 0.0095 * u, (bot - 0.0068) * (1 - u) + (-0.0045) * u
    zs = lin(0.064, 0.246, 44)
    rings = []
    for z in zs:
        top, bot = edges(z)
        th = 0.0068 if z > 0.092 else 0.0092
        th *= 1.0 if z < 0.232 else 0.8
        sec = [(0.0018, top), (th * 0.8, top - 0.0025), (th, top - 0.0075), (th * 1.06, (top + bot) / 2), (th, bot + 0.0095), (th * 0.55, bot + 0.0062), (0.0021, bot + 0.0052), (0.0021, bot)]
        rings.append([V((x, y, z)) for x, y in sec] + [V((-x, y, z)) for x, y in sec[::-1]])
    loft(s, rings, lambda i, j: 'sh_edge' if j in (6, 7, 8, 14, 15) else 'sh_leather')
    loft(s, [superellipse(0.0036, 0.019, z, 24, 0.35) for z in (0.0632, 0.0646)], 'void')
    for sx in (-1, 1):                                       # saddle stitching in two rows, rivets at the ends of them
        for row in ('low', 'high'):
            z = 0.071
            while z < 0.236:
                top, bot = edges(z)
                y = bot + 0.0026 if row == 'low' else top - 0.0036
                x = sx * (0.0025 if row == 'low' else 0.0064)
                z2 = z + 0.0046
                top2, bot2 = edges(z2)
                y2 = bot2 + 0.0026 if row == 'low' else top2 - 0.0036
                tube(s, [V((x, y, z)), V((x + sx * 0.0004, (y + y2) / 2, (z + z2) / 2)), V((x, y2, z2))], [0.00035, 0.00072, 0.00035], 5, 'sh_thread')
                z += 0.0072
        for z, dy in ((0.074, 0.0105), (0.105, 0.0027), (0.19, 0.0027), (0.23, 0.0027)):
            top, bot = edges(z)
            x = 0.0021 if dy < 0.005 else 0.0096
            lathe(s, [(sx * x, 0.0036), (sx * (x + 0.0012), 0.0033), (sx * (x + 0.0021), 0.0018), (sx * (x + 0.0023), 0.0)], 14, 'sh_brass', centre=(0, bot + dy, z), axis='x')
    ch = []
    for z, k, ref in ((0.2285, 1.0, 0.2285), (0.239, 1.0, 0.238), (0.247, 1.0, 0.246), (0.2495, 0.6, 0.246)):
        top, bot = edges(ref)
        ch.append(superellipse(0.0077 * k, ((top - bot) / 2 + 0.0016) * k, z, 24, 0.45, 0, (top + bot) / 2))
    loft(s, ch, 'sh_brass')
    for z, w in ((0.097, 0.017), (0.182, 0.013)):            # strap loops for the rig, one with a buckle
        rows = []
        for zz, k in ((z - w / 2, 0.985), (z - w / 2 + 0.0015, 1.0), (z + w / 2 - 0.0015, 1.0), (z + w / 2, 0.985)):
            top, bot = edges(zz)
            rows.append(superellipse(0.0092 * k, ((top - bot) / 2 + 0.0012) * k, zz, 32, 0.5, 0, (top + bot) / 2))
        loft(s, rows, 'sh_strap')
    for sx in (-1, 1):
        for dz in (-0.0065, 0.0065):
            box(s, (sx * 0.0102, 0.001, 0.097 + dz), (0.0022, 0.02, 0.0028), 'sh_brass', 0.0007, 1)
        for dy in (-0.0088, 0.0108):
            box(s, (sx * 0.0102, dy, 0.097), (0.0022, 0.0028, 0.0158), 'sh_brass', 0.0007, 1)
        box(s, (sx * 0.0108, 0.001, 0.097), (0.0016, 0.0024, 0.015), 'sh_brass', 0.0005, 1)
    m.empty('mouth', (0, 0, 0.064)); m.empty('mount', (0.013, 0, 0.145))
    return m, dict(size=1024, edge_r=0.001, ao_dist=0.01)


# =====================================================================================================================
def pistol():
    """A made-up compact pistol for the hip: slim faceted slide with cut serrations, open ejection port, stippled frame."""
    m = Model('pistol')
    BORE = 0.052
    sl = m.part('slide', (0, BORE, 0.04))
    HW, CUT, PORT0, PORT1 = 0.0112, 0.0099, 0.026, 0.061

    def sect(z, cut, port, shrink=0.0, lean_=False):
        hw, hs = HW - shrink, (CUT if cut else HW) - shrink
        right = [(-hw, 0.0385), (-hw, 0.0437), (-hs, 0.0452), (-hs, 0.0592), (-hw, 0.0603), (-hw + 0.0036, 0.066 - shrink), (-0.0016, 0.0668 - shrink)]
        if port:
            right[3:7] = [(-hw, 0.0502), (-0.0048, 0.0506), (-0.0048, 0.0628), (0.0022, 0.0666)]
        left = [(-x, y) for x, y in ((-hw, 0.0385), (-hw, 0.0437), (-hs, 0.0452), (-hs, 0.0592), (-hw, 0.0603), (-hw + 0.0036, 0.066 - shrink), (-0.0016, 0.0668 - shrink))]
        return [V((x, y, z + (y - 0.052) * (0.28 if lean_ else 0.0))) for x, y in right + left[::-1]]
    marks = [(-0.0352, False, False, 0.0022), (-0.033, False, False, 0.0)]
    z = -0.028
    for k in range(7):                                        # rear serrations, cut into the flanks
        marks += [(z, False, False, 0), (z + 0.0002, True, False, 0), (z + 0.0026, True, False, 0), (z + 0.0028, False, False, 0)]
        z += 0.0047
    marks += [(PORT0, False, False, 0), (PORT0 + 0.0003, False, True, 0), (PORT1, False, True, 0), (PORT1 + 0.0003, False, False, 0)]
    z = 0.108
    for k in range(5):
        marks += [(z, False, False, 0), (z + 0.0002, True, False, 0), (z + 0.0024, True, False, 0), (z + 0.0026, False, False, 0)]
        z += 0.0046
    marks += [(0.1405, False, False, 0), (0.1475, False, False, 0.0024)]
    loft(sl, [sect(z, c, pt, sh, -0.0285 < z < 0.0048 or 0.1075 < z < 0.1312) for z, c, pt, sh in marks], 'ps_slide')
    lathe(sl, [(0.1478, 0.0086), (0.1488, 0.008), (0.1488, 0.0068)], 28, 'ps_slide', centre=(0, BORE, 0))
    # rear face: the breech plate
    box(sl, (0, 0.0525, -0.0356), (0.013, 0.016, 0.0012), 'ps_black', 0.0004, 1)
    # sights: low and small
    extrude(sl, [(-0.029, 0.066), (-0.029, 0.0705), (-0.022, 0.0705), (-0.018, 0.066)], 0.0145, 'ps_black', 'zy', 0, 0.0007, 1)
    box(sl, (0, 0.0702, -0.0262), (0.0036, 0.0022, 0.008), 'void', 0.0003, 1)
    extrude(sl, [(0.132, 0.0665), (0.134, 0.0705), (0.1385, 0.0705), (0.14, 0.0665)], 0.0032, 'ps_black', 'zy', 0, 0.0006, 1)
    ball(sl, (0, 0.0692, 0.1338), 0.00085, 'ps_dot', 2)
    for sx in (-1, 1):
        ball(sl, (sx * 0.0045, 0.069, -0.0291), 0.0007, 'ps_dot', 2)
    for z in (-0.02,):
        box(sl, (0.0112, 0.0418, z), (0.0009, 0.0022, 0.009), 'ps_black', 0.0003, 1)
    fr = m.part('frame')
    lathe(fr, [(0.012, 0.0068), (0.016, 0.0074), (0.062, 0.0074), (0.064, 0.0062), (0.1492, 0.0062), (0.1502, 0.0054), (0.15, 0.0042), (0.142, 0.004), (0.142, 0.0)], 28, 'ps_barrel', centre=(0, BORE, 0))
    lathe(fr, [(0.134, 0.0042), (0.1435, 0.004), (0.1445, 0.0026), (0.1445, 0.0)], 16, 'ps_barrel', centre=(0, BORE - 0.0118, 0))
    # upper frame: rails under the slide, dust cover with accessory slots, beavertail
    extrude(fr, [(-0.047, 0.031), (-0.044, 0.0375), (0.141, 0.0375), (0.141, 0.029), (0.134, 0.0215), (0.07, 0.0215), (0.064, 0.016), (0.012, 0.016), (-0.03, 0.016), (-0.036, 0.025)], 0.0208, 'ps_frame', 'zy', 0, 0.0013, 1)
    for k in range(4):
        box(fr, (0, 0.0208, 0.082 + k * 0.0105), (0.0188, 0.0028, 0.0052), 'ps_frame', 0.0006, 1)
    for sx in (-1, 1):
        box(fr, (sx * 0.0106, 0.0352, 0.05), (0.0008, 0.0016, 0.16), 'void', 0.0002, 1)
    # grip: raked, swelling at the palm, slight flare at the mouth
    def gsec(y, front, back, half):
        cz, d = (front + back) / 2, (front - back) / 2
        pts = []
        for i in range(32):
            a = TAU * i / 32
            c, s = math.cos(a), math.sin(a)
            pts.append(V((half * math.copysign(abs(c) ** 0.45, c), y, cz + d * math.copysign(abs(s) ** 0.62, s))))
        return pts
    table = [(0.022, 0.017, -0.034, 0.0112), (0.012, 0.0115, -0.033, 0.0124), (0.002, 0.009, -0.0325, 0.0134), (-0.014, 0.0045, -0.036, 0.0142), (-0.03, 0.0, -0.0415, 0.0145), (-0.046, -0.0045, -0.0455, 0.0136), (-0.06, -0.0085, -0.0495, 0.0134), (-0.069, -0.0095, -0.053, 0.0145)]
    rings = [gsec(*row) for row in table]

    def gmat(i, j):
        a = (j + 0.5) / 32 * 360
        side = a < 52 or a > 308 or 128 < a < 232
        strap = 68 < a < 112 or 248 < a < 292
        return 'ps_stipple' if (side and 1 <= i <= 5) or (strap and 1 <= i <= 5) else 'ps_frame'
    loft(fr, rings, gmat)
    # trigger guard: a squared loop with a hooked front
    extrude(fr, [(0.006, 0.0175), (0.066, 0.0175), (0.064, 0.008), (0.0665, -0.004), (0.061, -0.0125), (0.052, -0.0162), (0.022, -0.0165), (0.007, -0.012), (-0.002, -0.004), (0.0045, -0.001), (0.011, -0.0078), (0.023, -0.0118), (0.05, -0.0116), (0.0575, -0.0085), (0.0605, -0.0025), (0.058, 0.01), (0.006, 0.012)], 0.0105, 'ps_frame', 'zy', 0, 0.001, 1)
    for sx in (-1, 1):                                        # controls, pins
        extrude(fr, [(0.012, 0.029), (0.03, 0.028), (0.044, 0.0345), (0.04, 0.0362), (0.028, 0.0322), (0.012, 0.0335)], 0.0016, 'ps_black', 'zy', sx * 0.0112, 0.0004, 1)
        for y, z, r in ((0.027, -0.012, 0.0022), (0.0245, 0.0585, 0.0019), (0.027, 0.004, 0.0016)):
            lathe(fr, [(sx * 0.0098, r), (sx * 0.0112, r * 0.85), (sx * 0.0114, r * 0.4), (sx * 0.011, 0.0)], 12, 'ps_barrel', centre=(0, y, z), axis='x')
    lathe(fr, [(0.0118, 0.0042), (0.0152, 0.0038), (0.0155, 0.0)], 18, 'ps_black', centre=(0, 0.0035, -0.001), axis='x')
    trig = m.part('trigger', (0, 0.013, 0.024))
    extrude(trig, [(0.022, 0.0165), (0.0295, 0.0165), (0.0265, 0.008), (0.0255, -0.001), (0.0285, -0.0078), (0.0325, -0.0095), (0.027, -0.0104), (0.022, -0.0055), (0.0202, 0.002), (0.021, 0.01)], 0.0052, 'ps_black', 'zy', 0, 0.0009, 1)
    box(trig, (0, -0.001, 0.0228), (0.0014, 0.013, 0.0018), 'ps_barrel', 0.0003, 1, rot=RX(-0.06))
    mag = m.part('magazine', (0, -0.07, -0.024))
    extrude(mag, [(-0.047, -0.062), (-0.017, -0.062), (-0.012, -0.022), (-0.034, -0.022)], 0.017, 'ps_slide', 'zy', 0, 0.0012, 1)
    extrude(mag, [(-0.0545, -0.0695), (-0.008, -0.0695), (-0.006, -0.0728), (-0.011, -0.0768), (-0.0535, -0.0768), (-0.0565, -0.073)], 0.0275, 'ps_black', 'zy', 0, 0.0016, 1)
    m.empty('muzzle', (0, BORE, 0.15)); m.empty('eject', (-0.015, 0.063, 0.04)); m.empty('grip2', (0, -0.028, -0.004))
    m.empty('tip', (0, BORE, 0.15)); m.empty('butt', (0, -0.075, -0.035))
    return m, dict(size=1024, edge_r=0.0008, ao_dist=0.012)


# =====================================================================================================================
def keyboard():
    """Jackpot's weapon of choice. Held at the near end; keys face -X (towards the camera), the long side runs along +Z."""
    m = Model('keyboard')
    body = m.part('case')
    Z0, Z1, HW = -0.045, 0.395, 0.073
    outline = [(Z0 + 0.012, HW), (Z1 - 0.03, HW), (Z1 - 0.022, HW - 0.008), (Z1 - 0.012, HW), (Z1, HW - 0.012), (Z1, -HW + 0.03), (Z1 - 0.016, -HW + 0.02), (Z1 - 0.008, -HW + 0.006),
               (Z1 - 0.022, -HW), (Z0 + 0.012, -HW), (Z0, -HW + 0.012), (Z0, HW - 0.012)]                  # one corner is broken off
    extrude(body, outline, 0.022, 'kb_case', 'zy', -0.002, 0.005, 3)
    for z, y, sz, sy in ((0.175, HW - 0.0045, 0.42, 0.008), (0.175, -HW + 0.0045, 0.42, 0.008), (Z0 + 0.0055, 0, 0.009, 0.128), (Z1 - 0.008, 0.016, 0.009, 0.09)):
        box(body, (-0.0145, y, z), (0.008, sy, sz), 'kb_case', 0.0025, 2)
    box(body, (-0.0138, 0, 0.175), (0.002, 0.126, 0.412), 'kb_plate', 0.0006, 1)
    for k in range(5):
        screws(body, [(0.009, -0.05 + 0.025 * k, Z0 + 0.02 + (k % 2) * 0.01)], 0.004, 'x', 'fitting')
    box(body, (0.01, 0, 0.3), (0.004, 0.11, 0.028), 'kb_case', 0.0016)
    # layout: five rows across Y, keys along Z
    rows = [[1] * 17, [1.5] + [1] * 13 + [1.6], [1.8] + [1] * 12 + [2.3], [2.3] + [1] * 11 + [2.8], [1.4, 1.4, 1.4, 6.4, 1.4, 1.4, 1.4, 1.4]]
    keys = []
    rnd = random.Random(17)
    length, start = 0.404, -0.027
    for r, row in enumerate(rows):
        y = 0.05 - r * 0.0245
        unit = length / sum(row)
        z = start
        for w in row:
            keys.append((r, y, z + w * unit / 2, w * unit - 0.003))
            z += w * unit
    m.key_centres = [(y, z) for r, y, z, w in keys]
    loose = [3, 9, 20, 27, 36, 41, 48, 55, 62, 66]
    gone = [14, 33, 51]
    n = 0
    for i, (r, y, z, w) in enumerate(keys):
        if i in gone:                                        # a key long lost: the switch shows
            box(body, (-0.0185, y, z), (0.01, 0.0125, 0.0125), 'kb_case', 0.0015)
            box(body, (-0.0245, y, z), (0.006, 0.0075, 0.0022), 'paint_red', 0.0006, 1)
            box(body, (-0.0245, y, z), (0.006, 0.0022, 0.0075), 'paint_red', 0.0006, 1)
            continue
        if i in loose:
            part = m.part('key_%02d' % n, (-0.022, y, z)); n += 1
        else:
            part = m.part('keys')
        tilt = RX(rnd.uniform(-0.05, 0.05) if i % 13 != 4 else rnd.uniform(0.11, 0.17) * rnd.choice((-1, 1)))
        def ring(x, sy, sz):
            return [about(V((-0.022, y, z)), tilt) @ V((x, y + sy * math.copysign(abs(math.cos(a)) ** 0.35, math.cos(a)), z + sz * math.copysign(abs(math.sin(a)) ** 0.35, math.sin(a)))) for a in lin(0, TAU, 21)[:-1]]
        sink = rnd.uniform(0, 0.0012)
        odd = {6: 'cap_lime', 24: 'cap_pink', 39: 'cap_bone', 45: 'cap_lime', 58: 'cap_bone', 29: 'cap_bone'}.get(i, 'keycap')
        loft(part, [ring(-0.0165, 0.0105, w / 2), ring(-0.0195, 0.0104, w / 2 - 0.0002), ring(-0.027 + sink, 0.0084, w / 2 - 0.0022), ring(-0.0282 + sink, 0.0072, w / 2 - 0.0034), ring(-0.0272 + sink, 0.003, max(0.002, w / 2 - 0.0075))], odd)
    # repairs and decoration: tape round the cracked end, shapes stuck on the back, the torn cable
    deco = m.part('deco')
    for z, a in ((0.338, 0.06), ):
        for x, sy, t in ((0.0098, 0.149, 0.0012),):
            box(deco, (x, 0, z), (t, sy, 0.034), 'duct_tape', 0.0004, 1, rot=RX(a))
        for sy in (-1, 1):
            box(deco, (-0.002, sy * (HW + 0.0004), z), (0.0245, 0.0012, 0.033), 'duct_tape', 0.0004, 1)
    star = [((0.03 if k % 2 == 0 else 0.013) * math.sin(TAU * k / 10) + 0.14, (0.03 if k % 2 == 0 else 0.013) * math.cos(TAU * k / 10)) for k in range(10)]
    extrude(deco, star, 0.0008, 'sticker_lime', 'zy', 0.0093, 0.0002, 1)
    extrude(deco, [(0.21, -0.02), (0.248, -0.03), (0.242, 0.0), (0.262, 0.012), (0.226, 0.008), (0.215, 0.032), (0.205, 0.004), (0.19, -0.008)], 0.0008, 'sticker_pink', 'zy', 0.0093, 0.0002, 1)
    cable = [V((0.0, 0.03, Z1 - 0.01))]
    cable += [V((0.0, 0.03, Z1 + 0.012)), V((0.002, 0.026, Z1 + 0.03))]
    for k in range(1, 60):
        t = k / 59
        cable.append(V((0.002 + 0.011 * math.sin(t * TAU * 5), 0.026 - 0.11 * t + 0.011 * math.cos(t * TAU * 5) - 0.011, Z1 + 0.035 + 0.03 * math.sin(t * math.pi))))
    cable += [cable[-1] + V((0, -0.02, -0.012))]
    tube(deco, cable, 0.0036, 8, 'rubber')
    lathe(deco, [(Z1 - 0.004, 0.0052), (Z1 + 0.01, 0.0048), (Z1 + 0.018, 0.0037)], 16, 'rubber', centre=(0, 0.03, 0))
    end = cable[-1]
    d = (cable[-1] - cable[-2]).normalized()
    for k in range(5):
        tube(deco, [end - d * 0.002, end + d * 0.01 + V((0.004 * math.cos(k * 1.3), 0.004 * math.sin(k * 1.3), 0.0)), end + d * 0.016 + V((0.009 * math.cos(k * 1.3), 0.009 * math.sin(k * 1.3), 0.002))], [0.0009, 0.0008, 0.0006], 5, 'paint_yellow' if k % 2 else 'paint_red')
    m.empty('tip', (0, 0, Z1)); m.empty('butt', (0, 0, Z0)); m.empty('grip2', (0, 0, 0.36))
    return m, dict(edge_r=0.0016, ao_dist=0.02)


# =====================================================================================================================
def chair():
    """A racing-style chair cut down to goblin size. Faces +Z; the origin is on the floor under the middle."""
    m = Model('chair')
    SEAT_Y = 0.37
    base = m.part('base')
    wheels = m.part('wheels')
    lathe(base, [(0.075, 0.055), (0.13, 0.05), (0.14, 0.036), (0.2, 0.033), (0.205, 0.024), (0.33, 0.022), (0.34, 0.035)], 32, 'chair_plastic', axis='y')
    lathe(base, [(0.2, 0.028), (0.27, 0.028), (0.275, 0.022)], 32, 'fitting', axis='y')
    for k in range(5):
        a = TAU * k / 5 + 0.3
        d = V((math.sin(a), 0, math.cos(a))); side = Y.cross(d)
        rings = []
        for t, hw, y0, y1 in ((0.0, 0.034, 0.078, 0.128), (0.3, 0.028, 0.078, 0.118), (0.75, 0.02, 0.07, 0.096), (1.0, 0.021, 0.064, 0.092)):
            c = d * (0.02 + 0.27 * t)
            rings.append([c + side * sx * hw * f + Y * y for sx, f, y in ((1, 1.0, y0), (1, 0.72, y1), (-1, 0.72, y1), (-1, 1.0, y0))])
        loft(base, rings, 'chair_plastic')
        hub = d * 0.285
        lathe(wheels, [(0.035, 0.009), (0.07, 0.008)], 16, 'fitting', centre=hub, axis='y')
        yaw = a + (k * 1.7 % 2.6) - 1.3                      # each caster trails its own way
        r = V((math.cos(yaw), 0, -math.sin(yaw)))
        xf = frame(hub + V((0, 0.033, 0)), r)
        for off in (-0.02, 0.02):
            lathe(wheels, [(off - 0.011, 0.012), (off - 0.0105, 0.028), (off - 0.007, 0.033), (off + 0.007, 0.033), (off + 0.0105, 0.028), (off + 0.011, 0.012)], 28, 'rubber', xf=xf)
            lathe(wheels, [(off - 0.012, 0.0), (off - 0.0118, 0.013), (off + 0.0118, 0.013), (off + 0.012, 0.0)], 20, 'hide_lime' if k == 2 else 'chair_plastic', xf=xf)
        lathe(wheels, [(-0.03, 0.006), (0.03, 0.006)], 12, 'fitting', xf=xf)
        ball(wheels, hub + V((0, 0.052, 0)), 0.02, 'chair_plastic', 3, (1, 1.1, 1))
    seat = m.part('seat', (0, SEAT_Y - 0.04, 0))
    box(seat, (0, 0.338, -0.01), (0.19, 0.022, 0.2), 'chair_plastic', 0.006)
    tube(seat, [(0.09, 0.335, 0.0), (0.155, 0.327, 0.02), (0.2, 0.33, 0.055)], 0.007, 12, 'fitting')
    ball(seat, (0.205, 0.332, 0.062), 0.016, 'chair_plastic', 3, (1, 0.8, 1.4))

    SU = 40

    def seat_torn(u, z):
        du, dz = (u + 0.66) / 0.24, (z - 0.085) / 0.062
        du, dz = du * 0.9 - dz * 0.44, du * 0.44 + dz * 0.9
        r = math.hypot(du * 1.3, dz)
        return smooth01((1.0 + 0.45 * fbm((math.atan2(dz, du) * 2.2, 3.0, 0.3), 3, 3) - r) / 0.36 + 0.3)

    def seat_section(z, hw, top, bol, n=12):
        """Cross-section of the seat pan at depth z: flat middle, raised side bolsters."""
        pts = []
        for i in range(SU + 1):
            u = -1 + 2 * i / SU
            b = smooth01((abs(u) - 0.56) / 0.22) * (1 - smooth01((abs(u) - 0.9) / 0.1))
            d = seat_torn(u, z)
            dip = -0.015 * d + (0.007 * fbm((u * hw * 60, z * 60, 0.5), 3, 35) if d > 0.4 else 0.0) + 0.004 * math.exp(-((d - 0.08) / 0.07) ** 2)
            pts.append(V((u * hw, top + bol * b - 0.02 * smooth01((abs(u) - 0.86) / 0.14) + dip, z)))
        under = [V((hw * 0.98 * (1 - 2 * i / 10), 0.348 + 0.014 * abs(1 - 2 * i / 10) ** 3, z)) for i in range(11)]
        return pts + under

    zs = [(-0.175, 0.19, 0.385, 0.025), (-0.165, 0.2, 0.41, 0.045), (-0.08, 0.212, 0.408, 0.055), (0.04, 0.215, 0.41, 0.05), (0.13, 0.21, 0.418, 0.035), (0.185, 0.2, 0.412, 0.02), (0.21, 0.185, 0.385, 0.008)]
    zz = [q[0] for q in zs]
    fine = sorted(set([round(v, 4) for v in zz] + [round(v, 4) for v in lin(0.02, 0.15, 14)]))
    cols = [seat_section(z, *(float(np.interp(z, zz, [q[k] for q in zs])) for k in (1, 2, 3))) for z in fine]
    def seat_mat(i, j):
        if j >= SU: return 'hide_black'
        u = -1 + 2 * (j + 0.5) / SU
        d = seat_torn(u, (fine[i] + fine[min(i + 1, len(fine) - 1)]) / 2)
        if d > 0.8: return 'foam'
        if d > 0.16: return 'tear_edge'
        if abs(u) < 0.42: return 'hide_plum'
        return 'hide_lime' if 0.6 < abs(u) < 0.68 else 'hide_black'
    loft(seat, cols, seat_mat)
    for u in (-0.42, 0.42):
        j = int(round((u + 1) / 2 * SU))
        tube(seat, [c[j] + V((0, 0.0012, 0)) for c in cols[1:-1]], 0.0028, 5, 'stitch')
    for k in (-1, 1):
        tube(seat, [V((-0.11, 0.4105, k * 0.052)), V((0, 0.4105, k * 0.052 + 0.004)), V((0.11, 0.4105, k * 0.052))], 0.0022, 6, 'stitch')
    # armrests
    for sx in (-1, 1):
        x = sx * 0.248
        tube(seat, [(sx * 0.1, 0.338, -0.03), (sx * 0.215, 0.338, -0.03), (x, 0.355, -0.03), (x, 0.515, -0.03)], 0.015, 14, 'chair_plastic')
        box(seat, (x, 0.45, -0.03), (0.036, 0.07, 0.044), 'chair_plastic', 0.008)
        loft(seat, [superellipse(hw, hh, z, 24, 0.55, x, y) for z, hw, hh, y in ((-0.13, 0.02, 0.008, 0.527), (-0.11, 0.032, 0.017, 0.528), (0.08, 0.033, 0.017, 0.528), (0.11, 0.022, 0.009, 0.526))], 'hide_black')
    # the back rest: profile by height, leaning back a little
    heights = [(0.405, 0.16, 0.0), (0.45, 0.17, 0.0), (0.54, 0.152, 0.005), (0.63, 0.165, 0.0), (0.73, 0.205, -0.004), (0.81, 0.215, -0.006), (0.86, 0.18, -0.004), (0.9, 0.122, 0.0), (0.97, 0.128, 0.004), (1.025, 0.108, 0.006), (1.05, 0.07, 0.004)]

    def lean(y):
        return -0.155 - 0.13 * (y - 0.4)

    def interp(y, i):
        ys = [h[0] for h in heights]                           # Catmull-Rom, so the sides have no facets
        k = max(0, min(len(ys) - 2, int(np.searchsorted(ys, y)) - 1))
        t = max(0.0, min(1.0, (y - ys[k]) / (ys[k + 1] - ys[k])))
        p = [heights[max(0, min(len(ys) - 1, k + d))][i] for d in (-1, 0, 1, 2)]
        return 0.5 * (2 * p[1] + (p[2] - p[0]) * t + (2 * p[0] - 5 * p[1] + 4 * p[2] - p[3]) * t * t + (3 * p[1] - p[0] - 3 * p[2] + p[3]) * t * t * t)

    TEARS = ((0.55, 0.735, 0.34, 0.055, 1), (-0.2, 0.556, 0.25, 0.032, 2))     # across, height, half sizes

    def torn(u, y):
        """How deep into a rip this point of the back is, 0..1, with a ragged outline."""
        d = 0.0
        for cu, cy, ru, ry, seed in TEARS:
            du, dy = (u - cu) / ru, (y - cy) / ry
            if abs(du) > 1.8 or abs(dy) > 1.8: continue
            du2, dy2 = du * 0.8 + dy * 0.6, (dy * 0.8 - du * 0.6) * 1.35                    # slashed on a slant
            r = math.hypot(du2, dy2 * 1.25)
            edge = 1.0 + 0.45 * fbm((math.atan2(dy2, du2) * 2.2, seed, 0.3), 3, seed)
            d = max(d, smooth01((edge - r) / 0.36 + 0.3))
        return d

    def front(u, y):
        hw, push = interp(y, 1), interp(y, 2)
        b = smooth01((abs(u) - 0.52) / 0.24) * (1 - smooth01((abs(u) - 0.9) / 0.1))
        lumbar = 0.022 * math.exp(-((y - 0.5) / 0.055) ** 2) * max(0, 1 - abs(u) / 0.55)
        d = torn(u, y)
        dip = -0.017 * d
        if d > 0.4: dip += 0.0075 * fbm((u * hw * 60, y * 60, 0.5), 3, 31) + 0.003 * fbm((u * hw * 170, y * 170, 2.5), 2, 33)     # lumpy foam
        lip = 0.0045 * math.exp(-((d - 0.08) / 0.07) ** 2)                               # the cover curls up at the rim
        return V((u * hw, y, lean(y) + 0.032 + push + 0.055 * b * (1 - 0.6 * smooth01((y - 0.88) / 0.1)) - 0.02 * smooth01((abs(u) - 0.86) / 0.14) + lumbar + dip + lip))

    ys = sorted(set([h[0] for h in heights] + [round(v, 4) for v in lin(0.405, 1.05, 30)] + [round(v, 4) for v in lin(0.515, 0.595, 11)] + [round(v, 4) for v in lin(0.655, 0.815, 21)]))
    NU = 48
    rings = []
    for y in ys:
        hw = interp(y, 1)
        face = [front(-1 + 2 * i / NU, y) for i in range(NU + 1)]
        back = [V((hw * 0.98 * (1 - 2 * i / 12), y, lean(y) - 0.026 - 0.02 * (1 - (1 - 2 * i / 12) ** 2))) for i in range(13)]
        rings.append(face + back)

    def back_mat(i, j):
        if j >= NU:
            b = j - NU
            if b in (3, 8): return 'hide_lime'
            return 'hide_plum' if 3 < b < 8 and i > len(ys) * 0.55 else 'hide_black'
        u = -1 + 2 * (j + 0.5) / NU
        d = torn(u, (ys[i] + ys[min(i + 1, len(ys) - 1)]) / 2)
        if d > 0.8: return 'foam'
        if d > 0.16: return 'tear_edge'
        if abs(abs(u) - 0.54) < 0.04: return 'hide_lime'
        return 'hide_plum' if abs(u) < 0.5 else 'hide_black'
    loft(seat, rings, back_mat)
    def seam(points, radius_):
        run = []
        for uu, yy in points + [(None, None)]:
            if uu is None or torn(uu, yy) > 0.1:
                if len(run) > 1: tube(seat, run, radius_, 5, 'stitch')
                run = []
            else: run.append(front(uu, yy) + V((0, 0, 0.0013)))
    for u in (-0.47, 0.47):
        seam([(u, y) for y in lin(0.42, 1.02, 44)], 0.0028)
    for y in (0.6, 0.66, 0.72):
        seam([(u, y) for u in lin(-0.45, 0.45, 24)], 0.0021)
    for sx in (-1, 1):                                       # the two slots every racing back has
        c = front(sx * 0.42, 0.83)
        ring = [c + V((0.02 * math.cos(a), 0.036 * math.sin(a), 0.004)) for a in lin(0, TAU, 29)]
        tube(seat, ring, 0.0065, 8, 'chair_plastic', caps=False)
        ball(seat, c + V((0, 0, -0.003)), 0.02, 'void', 3, (0.9, 1.7, 0.3))
    # head cushion with its strap
    hy = 0.945
    loft(seat, [[V((x, hy + dy * math.copysign(abs(math.sin(a)) ** 0.7, math.sin(a)), front(0, hy).z + 0.012 + dz * math.cos(a))) for a in lin(0, TAU, 21)[:-1]] for x, dy, dz in ((-0.085, 0.012, 0.008), (-0.072, 0.034, 0.02), (-0.03, 0.038, 0.024), (0.03, 0.038, 0.024), (0.072, 0.034, 0.02), (0.085, 0.012, 0.008))], 'hide_black')
    ball(seat, (0, hy, front(0, hy).z + 0.0355), 0.02, 'hide_lime', 3, (1.25, 1.0, 0.18))
    for sx in (-1, 1):
        tube(seat, [front(sx * 0.3, 0.945) + V((-sx * 0.01, 0, 0.008)), front(sx * 0.8, 0.95) + V((0, 0, 0.004)), V((sx * interp(0.95, 1) * 1.01, 0.952, lean(0.95) - 0.01))], 0.0045, 8, 'hide_black', flat=2.0, up=(0, 1, 0))
    # recline joints
    for sx in (-1, 1):
        lathe(seat, [(sx * 0.165, 0.042), (sx * 0.19, 0.038), (sx * 0.196, 0.022), (sx * 0.197, 0.0)], 28, 'chair_plastic', centre=(0, 0.42, -0.155), axis='x')
        if sx > 0: screws(seat, [(0.197, 0.42, -0.155)], 0.011, 'x', 'fitting')
    # flaps of the cover, still attached at the rim, folded back over the hole
    for u0, y0, u1, y1, ut, yt in ((0.34, 0.79, 0.55, 0.81, 0.47, 0.752), (0.83, 0.69, 0.87, 0.74, 0.66, 0.705), (-0.36, 0.585, -0.2, 0.592, -0.29, 0.562)):
        a_, b_ = front(u0, y0) + V((0, 0, 0.002)), front(u1, y1) + V((0, 0, 0.002))
        c_ = front(ut, yt) + V((0, 0, 0.026))
        up = V((0, 0, 0.0022))
        emit(seat, [a_, b_, c_, a_ + up, b_ + up, c_ + up], [[0, 1, 2], [5, 4, 3], [0, 3, 4, 1], [1, 4, 5, 2], [2, 5, 3, 0]], 'hide_plum')

    m.empty('grip', (0, 1.04, lean(1.04)), 'seat'); m.empty('tip', (0, 1.05, lean(1.05))); m.empty('sit', (0, 0.42, 0.0), 'seat')
    return m, dict(edge_r=0.003, ao_dist=0.07)


def smooth01(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


ALL = dict(vajra=vajra, stone_maul=stone_maul, jian=jian, knife=knife, knife_sheath=knife_sheath, pistol=pistol, keyboard=keyboard, chair=chair)
