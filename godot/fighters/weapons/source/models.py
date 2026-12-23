"""The weapons. Godot axes: the shaft / barrel / blade runs along +Z, up is +Y, metres, origin in the main hand."""
import math, random
import numpy as np
from mathutils import Vector, Matrix
from kit import (Model, V, X, Y, Z, loft, lathe, tube, helix, torus, box, extrude, ball, stud, frame, emit, fbm)

TAU = 2 * math.pi
RX = lambda a: Matrix.Rotation(a, 4, 'X')
RY = lambda a: Matrix.Rotation(a, 4, 'Y')
RZ = lambda a: Matrix.Rotation(a, 4, 'Z')
T = lambda x, y, z: Matrix.Translation((x, y, z))


def about(point, m):
    return Matrix.Translation(point) @ m @ Matrix.Translation(-V(point))


def lin(a, b, n):
    return [a + (b - a) * i / (n - 1) for i in range(n)]


def wrap(part, z0, z1, r, pitch, cord, mat, sq=(1, 1), cross=True):
    """Two opposed spiral cords: the diamond wrap of a grip."""
    turns = (z1 - z0) / pitch
    for d in ((1, -1) if cross else (1,)):
        path = helix(z0, z1, r, turns, 22, 0.0, sq)
        if d < 0: path = [V((p.x, -p.y, p.z)) for p in path]
        tube(part, path, cord, 7, mat, flat=0.55, up=(1, 0, 0))


def tassel(part, at, n, length, spread, mat, seed=1, thick=0.0022, down=V((0, -1, 0))):
    rnd = random.Random(seed)
    at = V(at)
    for i in range(n):
        a = TAU * i / n + rnd.random() * 0.3
        side = down.orthogonal().normalized(); side2 = down.cross(side)
        out = side * math.cos(a) + side2 * math.sin(a)
        pts, L = [], length * (0.85 + 0.3 * rnd.random())
        for k in range(7):
            t = k / 6
            pts.append(at + out * (0.006 + spread * math.sin(t * 1.9) * (0.4 + 0.6 * rnd.random())) + down * (L * t))
        tube(part, pts, [thick] * 5 + [thick * 0.8, thick * 0.3], 5, mat)


# =====================================================================================================================
def naginata():
    m = Model('naginata')
    shaft = m.part('shaft')
    oval = (0.86, 1.08)
    lathe(shaft, [(s, 0.0172) for s in lin(-0.775, 0.79, 24)], 32, 'lacquer_black', squash=oval)
    # grips: violet-black cord over ray-skin, where each hand sits
    for z0, z1 in ((-0.66, -0.44), (-0.11, 0.13)):
        lathe(shaft, [(z0, 0.0172), (z0 + 0.003, 0.0182), (z1 - 0.003, 0.0182), (z1, 0.0172)], 32, 'leather_black', squash=oval)
        wrap(shaft, z0 + 0.006, z1 - 0.006, 0.0186, 0.03, 0.0036, 'silk_blue', oval)
        for z in (z0, z1):
            lathe(shaft, [(z - 0.008, 0.0172), (z - 0.006, 0.0212), (z - 0.002, 0.0222), (z + 0.002, 0.0222), (z + 0.006, 0.0212), (z + 0.008, 0.0172)], 32, 'brass', squash=oval)
    # reinforcing rings along the upper shaft
    for z in (0.30, 0.345, 0.60, 0.645, 0.69):
        lathe(shaft, [(z - 0.007, 0.017), (z - 0.005, 0.0195), (z + 0.005, 0.0195), (z + 0.007, 0.017)], 32, 'black_iron', squash=oval)
    # end cap (ishizuki): faceted iron with a brass ring and a point
    cap = m.part('end_cap')
    lathe(cap, [(-0.85, 0.001), (-0.842, 0.008), (-0.815, 0.02), (-0.785, 0.022), (-0.783, 0.0195), (-0.77, 0.0195)], 8, 'black_iron', phase=TAU / 16)
    for z in (-0.783, -0.764):
        torus(cap, (0, 0, z), 0.0196, 0.0035, 'brass', 40, 10, sq=oval)
    # collar (habaki seat, guard disc, habaki)
    col = m.part('collar')
    lathe(col, [(0.755, 0.0175), (0.758, 0.022), (0.80, 0.0235), (0.803, 0.021), (0.808, 0.024), (0.812, 0.0175)], 32, 'gold', squash=oval)
    lathe(col, [(0.812, 0.02), (0.814, 0.046), (0.817, 0.050), (0.825, 0.050), (0.828, 0.046), (0.83, 0.018)], 48, 'black_iron', squash=(0.8, 1.05))
    torus(col, (0, 0, 0.821), 0.0495, 0.0028, 'gold', 56, 8, sq=(0.8, 1.05))
    for k in range(10):
        a = TAU * k / 10
        ball(col, (0.0285 * math.cos(a), 0.036 * math.sin(a), 0.829), 0.0042, 'gold', 2, (1, 1, 0.55))
    loft(col, [[V((x * s, y * s + 0.004, z)) for x, y in ((0, -0.031), (-0.0085, -0.02), (-0.0095, 0.018), (-0.005, 0.026), (0.005, 0.026), (0.0095, 0.018), (0.0085, -0.02))] for z, s in ((0.828, 1.0), (0.862, 0.97), (0.872, 0.9))], 'gold')
    # red cord under the collar, two tassels
    cords = m.part('cords')
    for z in (0.735, 0.744, 0.753):
        torus(cords, (0, 0, z), 0.0188, 0.0042, 'silk_red', 36, 8, sq=oval)
    for sx in (-1, 1):
        tube(cords, [(sx * 0.016, -0.014, 0.744), (sx * 0.02, -0.04, 0.738), (sx * 0.018, -0.062, 0.732)], 0.0035, 8, 'silk_red')
        ball(cords, (sx * 0.018, -0.068, 0.731), 0.0085, 'gold', 2, (1, 1.3, 1))
        tassel(cords, (sx * 0.018, -0.075, 0.731), 16, 0.095, 0.011, 'tassel_red', seed=3 + sx)
    # blade: edge toward -Y, spine toward +Y, the point sweeping up
    blade = m.part('blade')
    z0, z1 = 0.86, 1.35
    rings, bz, be = [], [], []
    for i in range(90):
        t = i / 89
        z = z0 + (z1 - z0) * t
        sweep = 0.062 * max(0.0, t - 0.25) ** 2 / 0.5625
        yb = -0.026 - 0.016 * math.sin(math.pi * min(1.0, t / 0.86)) ** 1.4 + sweep * 0.55
        yt = 0.022 + sweep * 1.05 - 0.004 * math.sin(math.pi * t)
        if t > 0.74:                                    # the point: the edge climbs to meet the spine
            u = (t - 0.74) / 0.26
            yb = yb + (yt - 0.0004 - yb) * u ** 2.1
        th = 0.0058 * (1 - max(0.0, t - 0.8) / 0.2 * 0.85)
        h = yt - yb
        groove = 0.45 if 0.06 < t < 0.66 else 1.0
        half = [(th * 0.42, yb + h * 0.2), (th, yb + h * 0.54), (th * 0.96, yb + h * 0.60), (th * groove, yb + h * 0.68), (th * groove, yb + h * 0.79), (th * 0.95, yb + h * 0.87), (th * 0.72, yt - h * 0.03)]
        ring = [(0.0, yb)] + half + [(0.0, yt)] + [(-x, y) for x, y in half[::-1]]
        rings.append([V((x, y, z)) for x, y in ring]); bz.append(z); be.append(yb)
    loft(blade, rings, 'blade')
    lathe(blade, [(0.82, 0.008), (0.87, 0.007)], 8, 'blade')       # the tang inside the habaki
    m.blade_z, m.blade_edge = bz, be
    m.empty('grip2', (0, 0, -0.55)); m.empty('base', (0, -0.02, 0.86)); m.empty('tip', (0, 0.058, 1.35)); m.empty('butt', (0, 0, -0.85))
    return m, dict(edge_r=0.0025, ao_dist=0.05)


# =====================================================================================================================
def fan():
    m = Model('fan')
    N_RIB, SPAN = 13, 2.0
    step = SPAN / (N_RIB - 1)
    pivot_part = m.part('pivot')
    for i in range(N_RIB):
        a = -1.0 + i * step
        guard = i in (0, N_RIB - 1)
        rib = m.part('rib_%02d' % i)
        rib.rot_x = -a
        x = (i - (N_RIB - 1) / 2) * 0.0011
        if guard:
            x += 0.0022 if i else -0.0022
            pts = [(-0.04, -0.006), (-0.043, 0.0), (-0.04, 0.006), (0.0, 0.0085), (0.05, 0.0055), (0.12, 0.0062), (0.24, 0.008), (0.31, 0.0095), (0.33, 0.007), (0.338, 0.0), (0.33, -0.007), (0.31, -0.0095), (0.24, -0.008), (0.12, -0.0062), (0.05, -0.0055), (0.0, -0.0085)]
            extrude(rib, pts, 0.0036, 'lacquer_black', 'zy', x, 0.0009, 2)
            side = 0.0022 if i else -0.0022
            for z0, z1 in ((0.02, 0.1), (0.13, 0.26)):
                extrude(rib, [(z0, 0.0), (z0 + 0.012, 0.0028), (z1 - 0.012, 0.0028), (z1, 0.0), (z1 - 0.012, -0.0028), (z0 + 0.012, -0.0028)], 0.0012, 'gold', 'zy', x + side, 0.0004, 1)
            for z in (0.112, 0.275, 0.3, 0.318):
                ball(rib, (x + side, 0, z), 0.0036, 'gold', 2, (0.45, 1, 1))
            extrude(rib, [(0.31, -0.0095), (0.335, -0.0072), (0.346, 0.0), (0.335, 0.0072), (0.31, 0.0095), (0.318, 0.0)], 0.005, 'gold', 'zy', x, 0.001, 1)
        else:
            pts = [(-0.035, -0.0045), (-0.039, 0.0), (-0.035, 0.0045), (0.0, 0.0055), (0.05, 0.0028), (0.12, 0.0034), (0.2, 0.0027), (0.318, 0.0016), (0.318, -0.0016), (0.2, -0.0027), (0.12, -0.0034), (0.05, -0.0028), (0.0, -0.0055)]
            extrude(rib, pts, 0.0018, 'walnut', 'zy', x, 0.0005, 2)
            for z in (0.062, 0.083, 0.104):                       # pierced work shown as gold inlay
                ball(rib, (x, 0, z), 0.0022, 'gold', 2, (0.6, 0.8, 1.7))
        if i == N_RIB - 1: continue
        silk = m.part('silk_%02d' % i, parent=rib.name)
        silk.rot_x = 0.0
        NA, NR = 8, 18
        r0, r1 = 0.118, 0.322
        for face, off, flip in ((0, 0.00045, False), (1, -0.00045, True)):
            verts, faces = [], []
            for k in range(NR + 1):
                r = r0 + (r1 - r0) * k / NR
                for j in range(NA + 1):
                    f = j / NA
                    pleat = (1 - abs(2 * f - 1)) * 0.0075 * (r / r1)
                    ang = step * f
                    rr = r + (0.0025 * math.sin(math.pi * f) if k == NR else 0.0)
                    verts.append(V((x + pleat + off + f * 0.0011, rr * math.sin(ang), rr * math.cos(ang))))
            for k in range(NR):
                for j in range(NA):
                    a0 = k * (NA + 1) + j
                    q = [a0, a0 + 1, a0 + NA + 2, a0 + NA + 1]
                    faces.append(q[::-1] if flip else q)
            emit(silk, verts, faces, 'fan_silk', recalc=False)
        tube(silk, [V((x + (1 - abs(2 * f - 1)) * 0.0075 + f * 0.0011, (r1 + 0.0025 * math.sin(math.pi * f)) * math.sin(step * f), (r1 + 0.0025 * math.sin(math.pi * f)) * math.cos(step * f))) for f in lin(0, 1, 9)], 0.0012, 6, 'gold')
    for sx in (-1, 1):
        lathe(pivot_part, [(0.0, 0.0065), (0.0022, 0.0075), (0.0038, 0.0055), (0.0048, 0.0018), (0.0052, 0.0)], 24, 'gold', axis='x', xf=about((0, 0, 0), RY(0 if sx > 0 else math.pi)) if sx < 0 else T(0.0098, 0, 0))
    lathe(pivot_part, [(-0.0125, 0.0025), (0.0125, 0.0025)], 12, 'brass', axis='x')
    tl = m.part('tassel')
    torus(tl, (-0.0155, -0.004, 0.0), 0.005, 0.0011, 'gold', 24, 8, axis='x')
    tube(tl, [(-0.0155, -0.009, 0), (-0.017, -0.025, -0.003), (-0.016, -0.042, -0.002)], 0.0016, 6, 'silk_red')
    ball(tl, (-0.016, -0.048, -0.002), 0.0068, 'jade_dim', 3)
    lathe(tl, [(-0.058, 0.0045), (-0.054, 0.005), (-0.052, 0.002)], 12, 'gold', axis='y', centre=(-0.016, 0, -0.002))
    tassel(tl, (-0.016, -0.058, -0.002), 14, 0.06, 0.008, 'tassel_red', 7, 0.0011)
    m.empty('tip', (0, 0, 0.338)); m.empty('base', (0, 0, 0)); m.empty('butt', (0, 0, -0.04))
    return m, dict(edge_r=0.0012, ao_dist=0.015)


# =====================================================================================================================
def staff():
    m = Model('staff')
    BASE, END = -0.64, 0.74
    mid = m.part('shaft_mid', (0, 0, BASE))
    lathe(mid, [(s, 0.0195) for s in lin(BASE, END, 16)], 36, 'lacquer_red')
    # twin gold dragons of inlay winding up the shaft: a long helix still reads as one when the middle is stretched
    for hand, ph in ((1, 0.0), (1, math.pi)):
        turns, n = 3.0, 90
        for off, rad in ((0.0, 0.0032), (0.42, 0.0013)):
            pts = [V((0.0194 * math.cos(ph + off + TAU * turns * i / n), 0.0194 * math.sin(ph + off + TAU * turns * i / n), BASE + (END - BASE) * i / n)) for i in range(n + 1)]
            tube(mid, pts, rad, 5, 'gold', flat=0.6, up=(math.cos(ph + off), math.sin(ph + off), 0))

    def cap(part, z0, z1, flip):
        """z0 is where it meets the shaft, z1 the outer end."""
        L = abs(z1 - z0); s = 1 if z1 > z0 else -1
        def Zs(u): return z0 + s * u * L
        def lp(prof, seg, mat, **kw):
            pr = [(Zs(u), r) + tuple(rest) for u, r, *rest in prof]
            if s < 0: pr = [(p[0], p[1]) for p in pr][::-1]
            lathe(part, pr, seg, mat, **kw)
        lp([(0.0, 0.0195), (0.02, 0.028), (0.06, 0.029), (0.09, 0.0245), (0.13, 0.0245), (0.16, 0.0285), (0.80, 0.0285), (0.84, 0.033), (0.90, 0.034), (0.93, 0.029), (0.965, 0.03), (0.99, 0.022), (1.0, 0.0)], 40, 'gold')
        for u in (0.005, 0.105, 0.155, 0.19, 0.775, 0.81, 0.93):
            torus(part, (0, 0, Zs(u)), 0.0298 if u > 0.14 else 0.0255, 0.0024, 'gold', 36, 6)
        for u in (0.115, 0.865):
            for k in range(20):
                a = TAU * k / 20
                r = 0.0252 if u < 0.5 else 0.034
                ball(part, (r * math.cos(a), r * math.sin(a), Zs(u)), 0.0032, 'gold', 2)
        for k in range(5):                       # cloud scrolls chased round the collar
            for row, u0 in enumerate((0.33, 0.63)):
                a0 = TAU * (k + 0.5 * row) / 5
                for hand in (1, -1):
                    pts = []
                    for j in range(26):
                        t = j / 25
                        rho = 0.0125 * (1 - 0.78 * t); th = hand * (t * 4.6 - 0.4)
                        da = (hand * 0.0125 - hand * rho * math.cos(th)) / 0.029
                        pts.append(V((0.0292 * math.cos(a0 + da), 0.0292 * math.sin(a0 + da), Zs(u0) + s * rho * math.sin(th) * hand)))
                    tube(part, pts[::1], [0.0024] * 20 + [0.002, 0.0018, 0.0016, 0.0013, 0.001, 0.0007], 5, 'gold')

    cap(m.part('cap_base', (0, 0, BASE)), BASE, -0.85, True)
    cap(m.part('cap_tip', (0, 0, END)), END, 0.95, False)
    m.empty('grip2', (0, 0, -0.45)); m.empty('base', (0, 0, BASE)); m.empty('tip', (0, 0, 0.95), 'cap_tip'); m.empty('butt', (0, 0, -0.85))
    return m, dict(edge_r=0.0022, ao_dist=0.04)


# =====================================================================================================================
def screws(part, pts, r, axis, mat='black_iron'):
    for p in pts:
        lathe(part, [(0, r), (r * 0.5, r * 0.85), (r * 0.55, r * 0.35), (r * 0.25, r * 0.3), (r * 0.2, 0.0)], 12, mat, centre=p, axis=axis)


def rifle():
    """A made-up carbine: faceted receiver, side-folding skeleton stock, slotted handguard, box magazine."""
    m = Model('rifle')
    b = m.part('body')
    BORE = 0.085
    # upper and lower receiver
    extrude(b, [(-0.075, 0.062), (-0.075, 0.108), (-0.055, 0.12), (0.2, 0.12), (0.215, 0.108), (0.215, 0.062)], 0.046, 'gunmetal', 'zy', 0, 0.004)
    extrude(b, [(-0.07, 0.064), (-0.068, 0.028), (-0.02, 0.022), (0.052, 0.022), (0.06, 0.004), (0.142, 0.004), (0.15, 0.03), (0.21, 0.05), (0.212, 0.064)], 0.04, 'polymer', 'zy', 0, 0.0035)
    for sx in (-1, 1):
        screws(b, [(sx * 0.0232 - (0.0006 if sx < 0 else 0), y, z) for y, z in ((0.047, -0.05), (0.048, 0.035), (0.078, 0.2), (0.075, -0.055))], 0.0045, 'x')
        extrude(b, [(0.085, 0.015), (0.135, 0.015), (0.138, 0.045), (0.088, 0.045)], 0.0025, 'gunmetal', 'zy', sx * 0.0205, 0.001, 1)
        extrude(b, [(-0.06, 0.096), (0.02, 0.096), (0.028, 0.108), (-0.052, 0.108)], 0.002, 'black_iron', 'zy', sx * 0.0233, 0.0008, 1)
    box(b, (-0.0222, 0.088, 0.07), (0.004, 0.03, 0.078), 'void', 0.0015)              # ejection port
    extrude(b, [(0.03, 0.068), (0.112, 0.068), (0.112, 0.062), (0.03, 0.062)], 0.008, 'gunmetal', 'zy', -0.024, 0.002)
    ball(b, (0.023, 0.052, 0.0), 0.0065, 'black_iron', 3, (0.5, 1, 1))
    extrude(b, [(-0.002, 0.05), (0.028, 0.05), (0.03, 0.056), (0.0, 0.056)], 0.004, 'black_iron', 'zy', 0.0225, 0.001)
    # top rail
    box(b, (0, 0.124, 0.165), (0.022, 0.008, 0.47), 'black_iron', 0.0015)
    for i in range(34):
        box(b, (0, 0.1305, -0.058 + i * 0.0132), (0.026, 0.006, 0.0078), 'black_iron', 0.0012, 1)
    # pistol grip (the origin is in the middle of it)
    rings = []
    for k, t in enumerate(lin(0, 1, 18)):
        y = 0.03 - 0.125 * t
        zc = -0.006 - 0.036 * t - 0.004 * math.sin(t * math.pi)
        w = 0.0165 + 0.002 * math.sin(t * math.pi); d = 0.024 + 0.002 * t - 0.002 * math.sin(t * 3 * math.pi) * (t < 0.66)
        if t > 0.96: w *= 1.12; d *= 1.1
        rings.append([V((w * math.copysign(abs(math.cos(a)) ** 0.6, math.cos(a)), y, zc + d * math.copysign(abs(math.sin(a)) ** 0.6, math.sin(a)))) for a in lin(0, TAU, 29)[:-1]])
    loft(b, rings, 'polymer')
    for sx in (-1, 1):
        for i in range(6):
            for j in range(3):
                t = 0.22 + i * 0.11
                ball(b, (sx * 0.0178, 0.03 - 0.125 * t, -0.016 - 0.036 * t + j * 0.01), 0.0028, 'rubber', 1, (0.5, 1, 1))
    # trigger guard
    tube(b, [(0, 0.022, 0.014), (0, -0.004, 0.02), (0, -0.012, 0.034), (0, -0.012, 0.055), (0, -0.002, 0.066), (0, 0.012, 0.07)], 0.0042, 10, 'polymer', flat=2.0, up=(0, 1, 0))
    trig = m.part('trigger', (0, 0.022, 0.035))
    extrude(trig, [(0.03, 0.024), (0.041, 0.024), (0.038, 0.01), (0.04, -0.004), (0.045, -0.006), (0.038, -0.008), (0.031, 0.002), (0.029, 0.014)], 0.006, 'black_iron', 'zy', 0, 0.0015)
    # handguard with slots, barrel, muzzle brake
    hg = [(math.cos(a) * 0.028, BORE + math.sin(a) * 0.033) for a in lin(0, TAU, 9)[:-1]]
    loft(b, [[V((x * s, BORE + (y - BORE) * s, z)) for x, y in [(px * math.cos(TAU / 16) - (py - BORE) * math.sin(TAU / 16), BORE + px * math.sin(TAU / 16) + (py - BORE) * math.cos(TAU / 16)) for px, py in hg]] for z, s in ((0.215, 1.0), (0.22, 1.04), (0.46, 1.04), (0.475, 0.9))], 'polymer')
    for k in (0, 2, 4, 6):
        a = TAU * k / 8
        n = V((math.cos(a), math.sin(a), 0))
        for i in range(4):
            c = V((0, BORE, 0.25 + i * 0.058)) + V((n.x * 0.027, n.y * 0.032, 0))
            size = (0.006, 0.013, 0.038) if abs(n.x) > 0.5 else (0.013, 0.006, 0.038)
            box(b, c, size, 'void', 0.0028)
    for k in (5,):
        for i in range(12):
            box(b, (0, BORE - 0.0355, 0.235 + i * 0.019), (0.022, 0.006, 0.01), 'black_iron', 0.001, 1)
    lathe(b, [(0.21, 0.019), (0.24, 0.0155), (0.48, 0.0135), (0.49, 0.0105), (0.55, 0.0105)], 28, 'gunmetal', centre=(0, BORE, 0))
    lathe(b, [(0.536, 0.0125), (0.54, 0.019), (0.615, 0.019), (0.62, 0.0165), (0.62, 0.0075), (0.6, 0.006), (0.6, 0.0)], 32, 'black_iron', centre=(0, BORE, 0))
    for i in range(3):
        for sx in (-1, 1):
            box(b, (sx * 0.0172, BORE + 0.002, 0.556 + i * 0.019), (0.005, 0.02, 0.009), 'void', 0.002)
    box(b, (0, 0.108, 0.45), (0.018, 0.024, 0.02), 'black_iron', 0.0025)
    box(b, (0, 0.132, 0.45), (0.005, 0.026, 0.007), 'black_iron', 0.001)
    # optic
    opt = m.part('optic')
    AX = 0.172
    lathe(opt, [(-0.04, 0.019), (-0.036, 0.0235), (-0.012, 0.0235), (-0.008, 0.018), (0.07, 0.018), (0.082, 0.026), (0.118, 0.027), (0.12, 0.0235), (0.11, 0.022)], 36, 'gunmetal', centre=(0, AX, 0))
    lathe(opt, [(0.109, 0.0215), (0.112, 0.012), (0.113, 0.0)], 36, 'lens', centre=(0, AX, 0))
    lathe(opt, [(-0.041, 0.0), (-0.0405, 0.012), (-0.039, 0.0185)], 36, 'lens', centre=(0, AX, 0))
    for z in (0.008, 0.052):
        box(opt, (0, 0.143, z), (0.028, 0.02, 0.018), 'black_iron', 0.0025)
        torus(opt, (0, AX, z), 0.019, 0.0045, 'black_iron', 36, 8)
    lathe(opt, [(AX + 0.012, 0.011), (AX + 0.03, 0.011), (AX + 0.032, 0.0095), (AX + 0.034, 0.0)], 20, 'gunmetal', centre=(0, 0, 0.03), axis='y')
    lathe(opt, [(0.012, 0.011), (0.03, 0.011), (0.033, 0.0)], 20, 'gunmetal', centre=(0, AX, 0.03), axis='x', xf=about((0, AX, 0.03), RY(math.pi)))
    # laser module under the handguard's left side
    las = m.part('laser')
    box(las, (0.039, BORE, 0.41), (0.02, 0.026, 0.07), 'gunmetal', 0.004)
    lathe(las, [(0.444, 0.0085), (0.452, 0.0085), (0.453, 0.0065), (0.449, 0.006)], 20, 'black_iron', centre=(0.039, BORE, 0))
    lathe(las, [(0.448, 0.006), (0.4505, 0.0)], 20, 'laser_red', centre=(0.039, BORE, 0))
    screws(las, [(0.0492, BORE, 0.39), (0.0492, BORE, 0.43)], 0.0035, 'x')
    # magazine: a curved box
    mag = m.part('magazine', (0, 0.012, 0.1))
    rings = []
    for k, t in enumerate(lin(0, 1, 26)):
        y = 0.045 - 0.225 * t; bend = 0.052 * max(0.0, t - 0.2) ** 2
        zc = 0.101 + bend; d = 0.033; w = 0.0135
        if t > 0.955: w = 0.0165; d = 0.037
        rot = 0.45 * max(0.0, t - 0.2)
        sec = [(-w, -d), (-w, -d * 0.45), (-w * 0.72, -d * 0.3), (-w * 0.72, d * 0.2), (-w, d * 0.35), (-w, d * 0.8), (-w * 0.5, d), (w * 0.5, d), (w, d * 0.8), (w, d * 0.35), (w * 0.72, d * 0.2), (w * 0.72, -d * 0.3), (w, -d * 0.45), (w, -d)]
        rings.append([V((x, y + z * math.sin(rot), zc + z * math.cos(rot))) for x, z in sec])
    loft(mag, rings, lambda i, j: 'black_iron' if i >= 23 else 'gunmetal')
    for t in (0.45, 0.62, 0.79):
        y = 0.045 - 0.225 * t; bend = 0.052 * max(0.0, t - 0.2) ** 2
        for sx in (-1, 1):
            box(mag, (sx * 0.0136, y, 0.101 + bend), (0.003, 0.007, 0.052), 'black_iron', 0.001, 1, rot=RX(-0.45 * (t - 0.2)))
    # bolt: carrier seen through the port and the charging handle
    bolt = m.part('bolt', (-0.02, 0.088, 0.07))
    lathe(bolt, [(0.038, 0.0125), (0.04, 0.014), (0.072, 0.014), (0.074, 0.011), (0.1, 0.011), (0.102, 0.009)], 24, 'chrome', centre=(-0.0125, 0.088, 0))
    tube(bolt, [(-0.02, 0.098, 0.048), (-0.038, 0.098, 0.048)], 0.0042, 12, 'black_iron')
    lathe(bolt, [(-0.05, 0.004), (-0.048, 0.0085), (-0.036, 0.0085), (-0.034, 0.004)], 16, 'black_iron', centre=(0, 0.098, 0.048), axis='x')
    # stock: hinge, two struts, cheek rest, butt pad
    st = m.part('stock', (0, 0.085, -0.075))
    box(st, (0, 0.082, -0.083), (0.04, 0.05, 0.022), 'black_iron', 0.004)
    lathe(st, [(0.052, 0.0075), (0.112, 0.0075)], 16, 'gunmetal', centre=(0.021, 0, -0.083), axis='y')
    tube(st, [(0, 0.098, -0.09), (0, 0.1, -0.16), (0, 0.1, -0.272)], 0.0115, 16, 'gunmetal')
    tube(st, [(0, 0.062, -0.092), (0, 0.04, -0.17), (0, 0.004, -0.272)], 0.009, 14, 'gunmetal')
    extrude(st, [(-0.125, 0.108), (-0.14, 0.126), (-0.245, 0.126), (-0.262, 0.108)], 0.032, 'polymer', 'zy', 0, 0.006, 3)
    extrude(st, [(-0.264, 0.122), (-0.29, 0.12), (-0.292, -0.014), (-0.27, -0.02), (-0.258, 0.0), (-0.262, 0.06)], 0.036, 'polymer', 'zy', 0, 0.006, 3)
    extrude(st, [(-0.289, 0.118), (-0.299, 0.11), (-0.301, -0.008), (-0.291, -0.016)], 0.038, 'rubber', 'zy', 0, 0.003)
    for i in range(9):
        box(st, (0, 0.1 - i * 0.0128, -0.3015), (0.034, 0.004, 0.003), 'rubber', 0.001, 1)
    screws(st, [(0.0158, 0.116, -0.16), (0.0158, 0.116, -0.23)], 0.004, 'x')
    m.empty('grip2', (0, 0.05, 0.34)); m.empty('muzzle', (0, BORE, 0.622)); m.empty('eject', (-0.026, 0.09, 0.07))
    m.empty('tip', (0, BORE, 0.62)); m.empty('butt', (0, 0.05, -0.30)); m.empty('laser_point', (0.039, BORE, 0.452))
    finish = {'magazine': {'gunmetal': 'mag_steel', 'black_iron': 'anodised_black'}, 'optic': {'gunmetal': 'anodised_black', 'black_iron': 'anodised_black'},
              '*': {'gunmetal': 'anodised', 'black_iron': 'worn_steel', 'polymer': 'furniture', 'chrome': 'worn_steel'}}
    for part in m.parts.values():
        part.fmat = [finish.get(part.name, {}).get(k, finish['*'].get(k, k)) for k in part.fmat]
    st = m.parts['stock']; st.fmat = ['anodised' if k == 'anodised' else k for k in st.fmat]
    return m, dict(edge_r=0.002, ao_dist=0.035)


# =====================================================================================================================
def bazooka():
    """A made-up shoulder launcher; the tube passes over the right shoulder, above the trigger grip."""
    m = Model('bazooka')
    AY, SEG = 0.115, 56
    b = m.part('tube')
    c = (0, AY, 0)
    lathe(b, [(-0.33, 0.056), (-0.32, 0.062), (0.62, 0.062), (0.63, 0.056)], SEG, 'paint_olive', centre=c)
    # muzzle bell with a dark mouth
    lathe(b, [(0.62, 0.063), (0.66, 0.07), (0.735, 0.079), (0.75, 0.076), (0.75, 0.066), (0.70, 0.058), (0.62, 0.055)], SEG, 'gunmetal', centre=c)
    lathe(b, [(0.625, 0.055), (0.627, 0.0)], SEG, 'void', centre=c)
    # venturi at the back
    lathe(b, [(-0.45, 0.084), (-0.437, 0.089), (-0.425, 0.084), (-0.33, 0.056), (-0.31, 0.05), (-0.33, 0.046), (-0.435, 0.076), (-0.45, 0.08)], SEG, 'black_iron', centre=c)
    lathe(b, [(-0.335, 0.047), (-0.333, 0.0)], SEG, 'void', centre=c)
    for z, mat, w in ((-0.31, 'black_iron', 0.018), (-0.11, 'black_iron', 0.012), (0.2, 'black_iron', 0.012), (0.42, 'paint_yellow', 0.03), (0.475, 'paint_red', 0.01), (0.60, 'black_iron', 0.022)):
        lathe(b, [(z - w, 0.0615), (z - w + 0.002, 0.066), (z + w - 0.002, 0.066), (z + w, 0.0615)], SEG, mat, centre=c)
        if mat == 'black_iron':
            for k in range(10):
                a = TAU * k / 10
                ball(b, (0.0658 * math.cos(a), AY + 0.0658 * math.sin(a), z), 0.0048, 'gunmetal', 2)
    # shoulder pad
    for k in range(1):
        rings = []
        for z, s in ((-0.27, 0.9), (-0.25, 1.0), (-0.14, 1.0), (-0.12, 0.9)):
            outer = [V((0.079 * s * math.cos(a), AY + 0.079 * s * math.sin(a), z)) for a in lin(math.radians(200), math.radians(340), 20)]
            inner = [V((0.061 * math.cos(a), AY + 0.061 * math.sin(a), z)) for a in lin(math.radians(340), math.radians(200), 20)]
            rings.append(outer + inner)
        loft(b, rings, 'leather')
    # trigger grip at the origin, front grip at +0.34
    g = m.part('grips')
    for zc, lean in ((0.0, 0.03), (0.34, 0.008)):
        rings = []
        for t in lin(0, 1, 16):
            y = 0.036 - 0.13 * t; z = zc - lean * t
            w = 0.017 + 0.002 * math.sin(t * math.pi); d = 0.022 - 0.002 * math.sin(t * 9.4) * (t < 0.7)
            if t > 0.93: w *= 1.2; d *= 1.2
            rings.append([V((w * math.cos(a), y, z + d * math.sin(a))) for a in lin(0, TAU, 25)[:-1]])
        loft(g, rings, 'polymer')
        box(g, (0, 0.042, zc), (0.036, 0.02, 0.085), 'gunmetal', 0.005)
        screws(g, [(0.0182, 0.042, zc - 0.022), (0.0182, 0.042, zc + 0.022)], 0.004, 'x')
    box(g, (0, 0.036, 0.17), (0.024, 0.02, 0.26), 'gunmetal', 0.004)
    tube(g, [(0, 0.03, 0.018), (0, -0.008, 0.028), (0, -0.014, 0.055), (0, 0.0, 0.07), (0, 0.032, 0.072)], 0.0045, 10, 'black_iron', flat=1.8, up=(0, 1, 0))
    extrude(g, [(0.028, 0.032), (0.042, 0.032), (0.039, 0.014), (0.045, -0.004), (0.036, -0.006), (0.03, 0.012)], 0.007, 'black_iron', 'zy', 0, 0.0015)
    # sight box on the left of the tube
    s = m.part('sight')
    box(s, (0.074, AY + 0.028, 0.08), (0.022, 0.03, 0.04), 'black_iron', 0.004)
    box(s, (0.098, AY + 0.052, 0.08), (0.046, 0.052, 0.11), 'gunmetal', 0.01, 3)
    lathe(s, [(0.13, 0.019), (0.15, 0.022), (0.152, 0.018), (0.142, 0.0165)], 32, 'black_iron', centre=(0.098, AY + 0.052, 0))
    lathe(s, [(0.141, 0.017), (0.146, 0.0)], 32, 'lens', centre=(0.098, AY + 0.052, 0))
    lathe(s, [(0.008, 0.02), (0.028, 0.017)], 32, 'rubber', centre=(0.098, AY + 0.052, 0))
    lathe(s, [(0.009, 0.015), (0.007, 0.0)], 32, 'lens', centre=(0.098, AY + 0.052, 0))
    lathe(s, [(AY + 0.076, 0.012), (AY + 0.092, 0.011), (AY + 0.095, 0.0)], 20, 'black_iron', centre=(0.098, 0, 0.06), axis='y')
    screws(s, [(0.1212, AY + 0.066, 0.045), (0.1212, AY + 0.066, 0.115), (0.1212, AY + 0.038, 0.115), (0.1212, AY + 0.038, 0.045)], 0.004, 'x')
    # sling: 3 cm webbing on the left side, two swivels, a slide buckle and a keeper
    sl = m.part('sling')
    za, zb, ya, x = -0.27, 0.53, AY - 0.03, -0.079

    def hang(t):
        return V((x - 0.012 * 4 * t * (1 - t), ya - 0.022 - 0.155 * 4 * t * (1 - t), za + (zb - za) * t))

    def band(t0, t1, n, width, thick, mat, lift=0.0, part=sl):
        rings = []
        for i in range(n):
            t = t0 + (t1 - t0) * i / (n - 1)
            d = (hang(min(1, t + 0.005)) - hang(max(0, t - 0.005))).normalized()
            up = V((0, d.z, -d.y)).normalized()
            if up.y < 0: up = -up
            side = d.cross(up).normalized()
            c = hang(t) - side * lift
            hw, ht = width / 2, thick / 2
            rings.append([c + up * a + side * b_ for a, b_ in ((-hw, -ht * 0.5), (-hw * 0.9, -ht), (hw * 0.9, -ht), (hw, -ht * 0.5), (hw, ht * 0.5), (hw * 0.9, ht), (-hw * 0.9, ht), (-hw, ht * 0.5))])
        loft(part, rings, mat)
    band(0.0, 1.0, 64, 0.03, 0.004, 'webbing')
    for z in (za, zb):
        box(b, (-0.063, ya, z), (0.012, 0.024, 0.034), 'black_iron', 0.003)
        torus(b, (x, ya - 0.008, z), 0.014, 0.0032, 'black_iron', 28, 8, axis='x')
        box(sl, tuple(hang(0.0 if z == za else 1.0) + V((0, -0.002, 0.012 if z == za else -0.012))), (0.008, 0.028, 0.03), 'leather', 0.002)
    for t in (0.27, 0.33):
        band(t - 0.006, t + 0.006, 3, 0.043, 0.01, 'black_iron')
    for up_ in (1, -1):
        rail = []
        for i in range(8):
            t = 0.264 + 0.072 * i / 7
            d = (hang(t + 0.005) - hang(t - 0.005)).normalized(); up = V((0, d.z, -d.y)).normalized()
            if up.y < 0: up = -up
            rail.append(hang(t) + up * (0.0195 * up_))
        tube(sl, rail, 0.0032, 8, 'black_iron')
    band(0.30 - 0.004, 0.30 + 0.004, 3, 0.04, 0.007, 'black_iron')
    band(0.72, 0.745, 5, 0.034, 0.009, 'leather')
    # the rocket: its head shows in the mouth
    r = m.part('rocket', (0, AY, 0.66))
    lathe(r, [(0.36, 0.028), (0.37, 0.036), (0.58, 0.036), (0.60, 0.03), (0.63, 0.033), (0.66, 0.052), (0.72, 0.052), (0.735, 0.049)], 48, 'paint_olive', centre=c)
    lathe(r, [(0.735, 0.049), (0.77, 0.042), (0.80, 0.028), (0.82, 0.012), (0.83, 0.0)], 48, 'paint_red', centre=c)
    for z, mat in ((0.665, 'brass'), (0.718, 'paint_yellow'), (0.58, 'brass'), (0.38, 'brass')):
        torus(r, (0, AY, z), 0.0525 if z > 0.65 else 0.036, 0.0024, mat, 48, 8)
    lathe(r, [(0.828, 0.006), (0.842, 0.004), (0.846, 0.0)], 16, 'chrome', centre=c)
    lathe(r, [(0.34, 0.02), (0.36, 0.028)], 32, 'black_iron', centre=c)
    for k in range(4):
        a = TAU * k / 4 + TAU / 8
        extrude(r, [(0.34, 0.02), (0.345, 0.052), (0.375, 0.052), (0.43, 0.03)], 0.003, 'gunmetal', 'zy', 0, 0.001, 1, xf=T(0, AY, 0) @ RZ(a))
    m.empty('grip2', (0, -0.02, 0.34)); m.empty('muzzle', (0, AY, 0.75)); m.empty('eject', (0, AY, -0.45))
    m.empty('tip', (0, AY, 0.75)); m.empty('butt', (0, AY, -0.45))
    return m, dict(edge_r=0.003, ao_dist=0.06)


# =====================================================================================================================
def slot_machine():
    """Stands on the floor, faces +Z. About as tall as the gambler's shoulder plus the marquee."""
    m = Model('slot_machine')
    m.reel_r, m.reel_w = 0.135, 0.128
    W, D = 0.56, 0.40
    ry = 0.72
    b = m.part('cabinet')
    # foot and lower body
    box(b, (0, 0.035, 0.0), (W + 0.04, 0.07, D + 0.05), 'black_iron', 0.014, 3)
    box(b, (0, 0.11, 0.0), (W - 0.05, 0.08, D - 0.05), 'walnut', 0.012, 3)
    box(b, (0, 0.33, 0.0), (W, 0.36, D), 'paint_red', 0.026, 4)
    # front panel of the belly: framed, with a gilt medallion
    box(b, (0, 0.33, D / 2 + 0.004), (W - 0.12, 0.24, 0.012), 'lacquer_black', 0.004)
    for y, wdt, h in ((0.452, W - 0.1, 0.014), (0.208, W - 0.1, 0.014)):
        box(b, (0, y, D / 2 + 0.012), (wdt, h, 0.012), 'gold', 0.0045)
    for sx in (-1, 1):
        box(b, (sx * (W / 2 - 0.057), 0.33, D / 2 + 0.012), (0.014, 0.252, 0.012), 'gold', 0.0045)
    torus(b, (0, 0.33, D / 2 + 0.012), 0.072, 0.008, 'gold', 48, 8)
    torus(b, (0, 0.33, D / 2 + 0.011), 0.056, 0.0035, 'gold', 48, 6)
    pts = []
    for k in range(10):
        a = TAU * k / 10 + TAU / 4
        r = 0.05 if k % 2 == 0 else 0.022
        pts.append((r * math.cos(a), 0.33 + r * math.sin(a)))
    extrude(b, pts, 0.012, 'gold', 'xy', D / 2 + 0.012, 0.0035)
    # button ledge
    extrude(b, [(-0.02, 0.51), (D / 2 + 0.055, 0.51), (D / 2 + 0.062, 0.535), (D / 2 - 0.01, 0.575), (-0.02, 0.575)], W + 0.01, 'chrome', 'zy', 0, 0.008, 3)
    for i, mat in enumerate(('lamp_red', 'lamp', 'lamp_red', 'cream')):
        bx = -0.16 + i * 0.08
        xf = T(bx, 0.556, D / 2 + 0.028) @ RX(0.52)
        lathe(b, [(0.0, 0.026), (0.008, 0.025), (0.01, 0.021)], 28, 'gold', axis='y', xf=xf)
        lathe(b, [(0.006, 0.019), (0.019, 0.0175), (0.024, 0.01), (0.025, 0.0)], 28, mat, axis='y', xf=xf)
    # window housing: two pillars, lintel, sill, dark back
    y0, y1 = 0.575, 0.87
    for sx in (-1, 1):
        box(b, (sx * (W / 2 - 0.035), (y0 + y1) / 2, 0.0), (0.07, y1 - y0, D), 'paint_red', 0.018, 4)
        box(b, (sx * (W / 2 - 0.066), (y0 + y1) / 2, D / 2 - 0.004), (0.018, y1 - y0, 0.022), 'chrome', 0.006, 3)
    box(b, (0, (y0 + y1) / 2, -D / 2 + 0.02), (W - 0.1, y1 - y0, 0.04), 'void', 0.004)
    box(b, (0, y0 + 0.012, D / 2 - 0.006), (W - 0.12, 0.024, 0.026), 'chrome', 0.007, 3)
    box(b, (0, y1 - 0.012, D / 2 - 0.006), (W - 0.12, 0.024, 0.026), 'chrome', 0.007, 3)
    for sx in (-1, 1):
        box(b, (sx * 0.072, ry, D / 2 - 0.012), (0.009, 0.26, 0.012), 'chrome', 0.003)
        extrude(b, [(sx * 0.212, ry - 0.014), (sx * 0.19, ry), (sx * 0.212, ry + 0.014)], 0.008, 'gold', 'xy', D / 2 + 0.012, 0.002)
    # upper body and marquee
    box(b, (0, 0.92, 0.0), (W, 0.1, D), 'paint_red', 0.022, 4)
    box(b, (0, 0.92, D / 2 + 0.004), (W - 0.1, 0.055, 0.012), 'cream', 0.004)
    for i in range(7):
        ball(b, (-0.18 + i * 0.06, 0.92, D / 2 + 0.012), 0.014, 'gold' if i % 2 else 'lamp_red', 2, (1, 1, 0.45))
    arch = [(-W / 2 + 0.01, 0.97)] + [((W / 2 - 0.01) * math.cos(a), 0.99 + 0.16 * math.sin(a)) for a in lin(math.pi, 0, 36)] + [(W / 2 - 0.01, 0.97)]
    extrude(b, arch, D - 0.08, 'paint_red', 'xy', 0.0, 0.016, 4)
    inner = [((W / 2 - 0.065) * math.cos(a), 0.995 + 0.115 * math.sin(a)) for a in lin(math.pi, 0, 36)]
    extrude(b, inner, 0.02, 'lacquer_black', 'xy', D / 2 - 0.035, 0.004)
    tube(b, [V((x, y, D / 2 - 0.028)) for x, y in inner] + [V((inner[0][0], inner[0][1], D / 2 - 0.028))], 0.009, 10, 'gold')
    for k in range(17):
        a = math.pi * (0.03 + 0.94 * k / 16)
        x, y = (W / 2 - 0.033) * math.cos(a), 0.992 + 0.14 * math.sin(a)
        lathe(b, [(D / 2 - 0.045, 0.019), (D / 2 - 0.033, 0.017)], 20, 'chrome', centre=(x, y, 0))
        ball(b, (x, y, D / 2 - 0.03), 0.0135, 'lamp', 2)
    for k in range(11):                        # sunburst behind the star
        a = math.pi * (0.06 + 0.88 * k / 10)
        tube(b, [(0.05 * math.cos(a), 1.01 + 0.035 * math.sin(a), D / 2 - 0.025), (0.17 * math.cos(a), 1.0 + 0.092 * math.sin(a), D / 2 - 0.025)], [0.002, 0.0065], 8, 'gold')
    star = [((0.047 if k % 2 == 0 else 0.02) * math.cos(TAU * k / 10 + TAU / 4), 1.035 + (0.047 if k % 2 == 0 else 0.02) * math.sin(TAU * k / 10 + TAU / 4)) for k in range(10)]
    extrude(b, star, 0.014, 'gold', 'xy', D / 2 - 0.018, 0.004)
    lathe(b, [(1.15, 0.05), (1.165, 0.045), (1.175, 0.025)], 32, 'chrome', axis='y')
    ball(b, (0, 1.2, 0), 0.038, 'lamp_red', 4)
    # coin slot, tray, side vents, corner studs
    box(b, (0.17, 0.492, D / 2 + 0.012), (0.05, 0.028, 0.02), 'chrome', 0.006)
    box(b, (0.17, 0.492, D / 2 + 0.022), (0.03, 0.005, 0.006), 'void', 0.001)
    extrude(b, [(D / 2 - 0.01, 0.15), (D / 2 + 0.075, 0.15), (D / 2 + 0.09, 0.19), (D / 2 + 0.076, 0.19), (D / 2 + 0.066, 0.165), (D / 2 - 0.01, 0.165)], 0.3, 'chrome', 'zy', 0, 0.006, 3)
    for sx in (-1, 1):
        extrude(b, [(D / 2 - 0.01, 0.15), (D / 2 + 0.082, 0.15), (D / 2 + 0.094, 0.2), (D / 2 - 0.01, 0.2)], 0.014, 'chrome', 'zy', sx * 0.155, 0.004)
        for i in range(5):
            box(b, (sx * (W / 2 + 0.001), 0.26 + i * 0.04, -0.02), (0.006, 0.014, D * 0.55), 'black_iron', 0.0025)
        for y in (0.17, 0.49, 0.6, 0.85, 0.945):
            ball(b, (sx * (W / 2 - 0.022), y, D / 2 + 0.001), 0.009, 'gold', 2, (1, 1, 0.6))
    for i in range(5):
        lathe(b, [(0.0, 0.024), (0.006, 0.0245), (0.008, 0.02), (0.006, 0.006), (0.0075, 0.0)], 24, 'gold', axis='y', xf=T(-0.07 + i * 0.033 + (i % 2) * 0.01, 0.166 + (i % 3) * 0.004, D / 2 + 0.035 + (i % 2) * 0.018) @ RX(0.12 * (i - 2)) @ RZ(0.1 * (i % 3 - 1)))
    # reels: 8 flat faces, symbols painted
    for i in range(3):
        cx = (i - 1) * 0.142
        reel = m.part('reel_%d' % (i + 1), (cx, ry, 0.03))
        hw = m.reel_w / 2
        prof = [(-hw, 0.02, 'chrome'), (-hw, m.reel_r - 0.006, 'gold'), (-hw + 0.004, m.reel_r + 0.002, 'gold'), (-hw + 0.009, m.reel_r, 'reel')] + [(x, m.reel_r, 'reel') for x in lin(-hw + 0.02, hw - 0.02, 8)] + [(hw - 0.009, m.reel_r, 'gold'), (hw - 0.004, m.reel_r + 0.002, 'gold'), (hw, m.reel_r - 0.006, 'chrome'), (hw, 0.02)]
        lathe(reel, prof, 48, 'reel', centre=(cx, ry, 0.03), axis='x')
    # lever on the side at the gambler's right of the front
    hub = (W / 2 + 0.035, 0.6, 0.03)
    lathe(b, [(W / 2 - 0.005, 0.07), (W / 2 + 0.03, 0.066), (W / 2 + 0.042, 0.045), (W / 2 + 0.045, 0.0)], 40, 'chrome', centre=(0, 0.6, 0.03), axis='x')
    lv = m.part('lever', hub)
    hub = V(hub)
    lathe(lv, [(hub.x, 0.034), (hub.x + 0.035, 0.032), (hub.x + 0.045, 0.018), (hub.x + 0.048, 0.0)], 32, 'gold', centre=(0, hub.y, hub.z), axis='x')
    a0, a1 = hub + V((0.025, 0, 0)), hub + V((0.055, 0.34, 0.035))
    tube(lv, [a0, a0.lerp(a1, 0.3), a0.lerp(a1, 0.7), a1], [0.015, 0.013, 0.012, 0.011], 24, 'chrome')
    lathe(lv, [(0.0, 0.017), (0.02, 0.019), (0.03, 0.014)], 28, 'gold', xf=frame(a1 - (a1 - a0).normalized() * 0.02, a1 - a0, (1, 0, 0)))
    ball(lv, a1 + (a1 - a0).normalized() * 0.042, 0.048, 'paint_red', 4)
    m.empty('tip', (0, 1.238, 0)); m.empty('base', (0, 0, 0))
    m.empty('reels', (0, ry, 0.03 + m.reel_r)); m.empty('tray', (0, 0.17, D / 2 + 0.04)); m.empty('lever_knob', tuple(a1 + (a1 - a0).normalized() * 0.042 - hub), 'lever')
    return m, dict(edge_r=0.004, ao_dist=0.07)


# =====================================================================================================================
def desk():
    """JACKPOT's desk: a cheap white gaming desk on open metal legs, lit strip, cables, empty cans. The long side runs along X
    and the camera sees it end on, so the ends are open and bright. Top surface 0.845 high, pivot on the floor."""
    m = Model('desk')
    b = m.part('desk')
    W, D, H = 1.9, 0.9, 0.84
    TOP = H + 0.005
    # top: chipboard core, white laminate, pale wood edge band
    box(b, (0, TOP - 0.028, 0), (W, 0.046, D), 'desk_ply', 0.012, 3)
    box(b, (0, TOP - 0.004, 0), (W - 0.016, 0.008, D - 0.016), 'desk_white', 0.0035, 2)
    box(b, (0.02, TOP + 0.0004, -0.13), (0.95, 0.0022, 0.36), 'desk_pad', 0.0008, 1)           # a long mouse mat where the hands land
    for sx in (-1, 1):
        for sz in (-1, 1):
            torus(b, (sx * 0.83, TOP + 0.0005, sz * 0.34), 0.028, 0.005, 'desk_leg', 24, 6, axis='y')   # cable holes' rings
    # open leg frames at both ends: slanted uprights, a long foot, a short head bar
    for sx in (-1, 1):
        x = sx * 0.82
        tube(b, [(x, 0.028, -0.4), (x, 0.028, 0.4)], 0.028, 12, 'desk_leg')
        for sz in (-1, 1):
            ball(b, (x, 0.028, sz * 0.41), 0.034, 'desk_accent', 3, (1, 0.8, 1))
        for z0, z1 in ((-0.27, 0.2), (0.27, -0.2)):                                             # an X of two bars
            tube(b, [(x + sx * (0.014 if z0 < 0 else -0.014), 0.04, z0), (x + sx * (0.014 if z0 < 0 else -0.014), 0.79, z1 * 1.3)], 0.024, 12, 'desk_leg')
        box(b, (x, 0.415, 0), (0.058, 0.05, 0.05), 'desk_accent', 0.012, 3)
        box(b, (x, 0.782, 0), (0.07, 0.03, D - 0.2), 'desk_leg', 0.008, 2)
    tube(b, [(-0.82, 0.415, 0), (0.82, 0.415, 0)], 0.018, 10, 'desk_leg')
    tube(b, [(-0.82, 0.7, 0.2), (0.82, 0.7, 0.2)], 0.014, 8, 'desk_leg')
    # light strip all round, just under the edge
    y = TOP - 0.062
    for sz in (-1, 1):
        tube(b, [(x, y, sz * (D / 2 - 0.018)) for x in lin(-W / 2 + 0.02, W / 2 - 0.02, 24)], 0.0115, 8, 'desk_led')
    for sx in (-1, 1):
        tube(b, [(sx * (W / 2 - 0.018), y, z) for z in lin(-D / 2 + 0.02, D / 2 - 0.02, 16)], 0.0115, 8, 'desk_led')
    # what lives on it: empty cans kept to the far edge and the corners, a headset stand, crumbs of a life
    pr = m.part('table_things')
    rnd = random.Random(4)

    def can(at, mat, lay=None):
        xf = T(*at) if lay is None else T(*at) @ RY(lay) @ RZ(math.pi / 2) @ T(0, -0.06, 0)
        lathe(pr, [(0.0, 0.022), (0.006, 0.03), (0.012, 0.033)], 24, 'desk_tin', axis='y', xf=xf)
        lathe(pr, [(0.012, 0.0332), (0.04, 0.0334, ), (0.102, 0.0334), (0.114, 0.033)], 24, mat, axis='y', xf=xf)
        lathe(pr, [(0.114, 0.033), (0.122, 0.028), (0.125, 0.0285), (0.1262, 0.026), (0.122, 0.024), (0.122, 0.0)], 24, 'desk_tin', axis='y', xf=xf)
        box(pr, (0.004, 0.1238, 0.0), (0.017, 0.002, 0.011), 'desk_leg', 0.0006, 1, xf=xf)
    for x, z, mat in ((-0.78, 0.3, 'can_lime'), (-0.69, 0.34, 'can_violet'), (-0.73, 0.22, 'can_orange'), (0.62, 0.33, 'can_violet'), (0.8, 0.28, 'can_lime'), (0.84, -0.3, 'can_orange'), (-0.86, -0.28, 'can_lime')):
        can((x, TOP, z), mat)
    can((0.7, TOP + 0.033, 0.21), 'can_orange', 0.7)
    for x, z, mat, a in ((-0.55, 0.52, 'can_lime', 0.4), (0.3, -0.5, 'can_violet', 2.4), (0.98, 0.2, 'can_orange', 1.2), (-0.96, -0.12, 'can_violet', -0.8)):
        can((x, 0.033, z), mat, a)
    for i in range(5):                                        # sticky notes and a flat snack box
        box(pr, (-0.6 + 0.02 * i, TOP + 0.001 + i * 0.0006, 0.1 + 0.05 * i), (0.06, 0.0012, 0.06), ('can_lime', 'can_orange')[i % 2], 0.0004, 1, rot=RY(rnd.uniform(-0.5, 0.5)))
    box(pr, (0.43, TOP + 0.02, 0.29), (0.2, 0.038, 0.15), 'desk_ply', 0.006, 2, rot=RY(0.3))
    # the cable mess: down from the back, loops, a power strip on the floor
    cables = m.part('table_things')
    for k, (mat, x0) in enumerate((('rubber', -0.5), ('desk_accent', -0.15), ('rubber', 0.2), ('can_violet', 0.48), ('rubber', 0.66), ('desk_accent', -0.68))):
        pts = [V((x0, TOP + 0.004, 0.34)), V((x0 + 0.02, TOP + 0.006, 0.45)), V((x0 + 0.03, TOP - 0.06, 0.49))]
        for i in range(1, 15):
            t = i / 14
            pts.append(V((x0 + (0.05 - x0 * 0.6) * t + 0.09 * math.sin(t * 7 + k * 2), TOP - 0.06 - (TOP - 0.09) * t ** 0.8 + 0.07 * math.sin(t * 9 + k) * t * (1 - t), 0.49 - 0.16 * t + 0.07 * math.sin(t * 11 + k * 3))))
        pts += [V((0.0 + 0.05 * k - 0.12, 0.03, 0.28))]
        tube(cables, pts, 0.0085 if k % 3 else 0.012, 7, mat)
    box(cables, (0.02, 0.03, 0.28), (0.34, 0.038, 0.07), 'desk_white', 0.01, 2, rot=RY(0.12))
    for i in range(4):
        box(cables, (-0.1 + 0.075 * i, 0.055, 0.266 + 0.009 * i), (0.04, 0.022, 0.032), 'rubber', 0.006, 1, rot=RY(0.12))
    for x, z in ((-0.78, -0.33), (0.79, -0.3)):               # loops spilling off the ends, where the camera looks
        pts = [V((x, TOP + 0.01, z))] + [V((x * (1.2 + 0.09 * math.sin(i * 0.9)), TOP - 0.02 - 0.5 * math.sin(math.pi * i / 16) , z + 0.3 * i / 16 + 0.04 * math.sin(i * 1.7))) for i in range(1, 16)] + [V((x, TOP - 0.05, z + 0.34))]
        tube(cables, pts, 0.009, 7, 'rubber')
    m.empty('tip', (0, H, 0)); m.empty('base', (0, 0, 0))
    return m, dict(edge_r=0.004, ao_dist=0.1)


# =====================================================================================================================
def jade_orb():
    m = Model('jade_orb')
    R = 0.108
    core = m.part('core')

    def carve(u):
        lon = math.atan2(u.y, u.x); lat = math.asin(max(-1, min(1, u.z)))
        cloud = math.sin(5 * lon + 3.2 * math.sin(3 * lat + lon)) * math.cos(lat)
        g = max(0.0, 1 - abs(cloud) * 7)
        return 1.0 - 0.028 * g + 0.006 * math.sin(9 * lat + 4 * lon)
    ball(core, (0, 0, 0), R, 'jade', 5, disp=carve)
    ring = m.part('rings')
    for ax, ang, r in (('z', 0.0, R * 1.03), ):
        torus(ring, (0, 0, 0), r, 0.0042, 'gold', 120, 10, xf=RX(0.45) @ RY(0.2))
        torus(ring, (0, 0, 0), r + 0.0045, 0.0015, 'gold', 120, 6, xf=RX(0.45) @ RY(0.2))
    for k in range(24):
        a = TAU * k / 24
        p = (RX(0.45) @ RY(0.2)) @ V((R * 1.078 * math.cos(a), R * 1.078 * math.sin(a), 0))
        ball(ring, p, 0.0042 if k % 3 else 0.007, 'gold' if k % 3 else 'jade', 2)
    for s in (-1, 1):
        d = (RX(0.45) @ RY(0.2)) @ V((0, 0, s))
        xf = frame(d * R * 0.985, d)
        lathe(ring, [(0.0, 0.036), (0.006, 0.033), (0.01, 0.02), (0.019, 0.012), (0.026, 0.0)], 32, 'gold', xf=xf)
        side = d.orthogonal().normalized(); side2 = d.cross(side)
        for k in range(8):                       # lotus petals lying on the stone
            a = TAU * k / 8
            rings = []
            for t in lin(0, 1, 9):
                th = 0.2 + 0.36 * t
                half = 0.34 * math.sin(math.pi * min(1.0, 0.18 + 0.82 * t)) ** 0.8 + 0.008
                sec = []
                for f, h in ((-1, 1.008), (-0.5, 1.035), (0, 1.028), (0.5, 1.035), (1, 1.008), (0, 0.995)):
                    ph = a + f * half
                    sec.append((d * math.cos(th) + (side * math.cos(ph) + side2 * math.sin(ph)) * math.sin(th)) * R * h * 1.01)
                rings.append(sec)
            loft(ring, rings, 'gold')
    m.empty('tip', (0, 0, R)); m.empty('base', (0, 0, 0))
    return m, dict(edge_r=0.0015, ao_dist=0.03)


# =====================================================================================================================
def feather_blade():
    m = Model('feather_blade')
    blade = m.part('vane')
    z0, z1 = 0.052, 0.36
    rings, bz, be = [], [], []
    notches = ((0.3, 0.016), (0.47, 0.011), (0.66, 0.018), (0.8, 0.008))
    N = 150
    for i in range(N):
        t = i / (N - 1)
        z = z0 + (z1 - z0) * t
        w = 0.043 * math.sin(math.pi * min(1.0, 0.1 + t * 0.86)) ** 0.75 * (1 - max(0, t - 0.72) / 0.28) ** 0.55 + 0.0016 * (1 - t)
        lift = 0.028 * t * t
        up, dn = w * 0.82, w * 1.08
        for at, depth in notches:
            if 0 <= t - at < 0.05: dn *= 1 - (depth / 0.043) * (1 - (t - at) / 0.05)
            if 0 <= t - at - 0.09 < 0.045: up *= 1 - (depth / 0.05) * (1 - (t - at - 0.09) / 0.045)
        th = 0.0038 * (1 - t * 0.75) + 0.0006
        sec = [(0, up), (th * 0.35, up * 0.7), (th * 0.75, up * 0.38), (th, 0.0035), (th * 1.15, 0), (th, -0.0035), (th * 0.75, -dn * 0.38), (th * 0.35, -dn * 0.7), (0, -dn)]
        sec = sec + [(-x, y) for x, y in sec[-2:0:-1]]
        rings.append([V((x, y + lift, z)) for x, y in sec]); bz.append(z); be.append(max(up, dn))
    loft(blade, rings, 'feather_steel')
    m.blade_z, m.blade_edge = bz, be
    q = m.part('quill')
    spine = [V((0, 0.028 * ((z - z0) / (z1 - z0)) ** 2 if z > z0 else 0.0, z)) for z in lin(-0.05, 0.345, 60)]
    tube(q, spine, [0.0078] * 10 + [max(0.0008, 0.0062 * (1 - k / 50) + 0.0006) for k in range(50)], 14, 'quill', flat=0.85, up=(1, 0, 0))
    wrap(q, -0.046, 0.042, 0.0078, 0.016, 0.0024, 'silk_violet', (1, 0.88))
    for z in (-0.05, 0.047):
        lathe(q, [(z - 0.006, 0.0078), (z - 0.004, 0.0108), (z + 0.004, 0.0108), (z + 0.006, 0.0078)], 28, 'gunmetal')
    lathe(q, [(-0.082, 0.0), (-0.074, 0.0055), (-0.06, 0.0085), (-0.054, 0.0078)], 24, 'gunmetal')
    torus(q, (0, 0, -0.091), 0.0095, 0.0022, 'gunmetal', 32, 10, axis='x')
    tl = m.part('tassel')
    for k, (dz, dy, L) in enumerate(((-0.03, -0.022, 0.07), (-0.045, -0.006, 0.055))):
        a = V((0, -0.005, -0.098))
        tube(tl, [a, a + V((0, dy * 0.5, dz * 0.5)), a + V((0, dy, dz))], 0.0012, 6, 'silk_violet')
        xf = frame(a + V((0, dy, dz)), V((0, dy * 1.2, dz)))
        lathe(tl, [(0.0, 0.0022), (0.004, 0.0036), (0.008, 0.002)], 12, 'gold', xf=xf)
        for s in range(9):
            ang = TAU * s / 9
            tube(tl, [xf @ V((0.0015 * math.cos(ang), 0.0015 * math.sin(ang), 0.006)), xf @ V((0.006 * math.cos(ang), 0.006 * math.sin(ang), 0.03)), xf @ V((0.0048 * math.cos(ang + 0.3), 0.0048 * math.sin(ang + 0.3), 0.04 + L * 0.3))], [0.001, 0.0009, 0.0003], 5, 'silk_violet')
    m.empty('tip', (0, 0.028, 0.36)); m.empty('base', (0, 0, 0.052)); m.empty('butt', (0, 0, -0.09))
    return m, dict(edge_r=0.0008, ao_dist=0.015)


# =====================================================================================================================
def kanabo():
    """Enma's iron-shod club: eight faces, rows of studs, leather grip."""
    m = Model('kanabo')
    b = m.part('club')
    def rad(z): return 0.046 + 0.05 * max(0.0, min(1.0, (z - 0.26) / 0.9)) ** 0.85
    prof = [(0.255, 0.03)] + [(z, rad(z)) for z in lin(0.27, 1.2, 30)] + [(1.225, rad(1.2) - 0.008), (1.245, rad(1.2) - 0.03)]
    lathe(b, prof, 8, 'club_iron', phase=TAU / 16)
    rnd = random.Random(9)
    for row in range(9):
        z = 0.42 + row * 0.092
        for k in range(8):
            a = TAU * (k + 0.5) / 8 + TAU / 16 - TAU / 16 + (row % 2) * 0.0
            a = TAU * k / 8 + TAU / 8
            zz = z + (row * 0 + k % 2) * 0.042
            if zz > 1.17: continue
            n = V((math.cos(a), math.sin(a), 0))
            r = rad(zz) * math.cos(TAU / 16)
            stud(b, n * (r - 0.002) + V((0, 0, zz)), n, 0.0175, 0.036 * rnd.uniform(0.85, 1.08), 'club_iron', 12)
    # crown
    lathe(b, [(1.24, 0.05), (1.255, 0.045), (1.268, 0.02), (1.272, 0.0)], 8, 'black_iron', phase=TAU / 16)
    stud(b, (0, 0, 1.262), (0, 0, 1), 0.024, 0.052, 'club_iron', 12)
    for k in range(6):
        a = TAU * k / 6
        stud(b, (0.047 * math.cos(a), 0.047 * math.sin(a), 1.228), (math.cos(a) * 0.55, math.sin(a) * 0.55, 0.85), 0.017, 0.042, 'club_iron', 12)
    bands = m.part('bands')
    for z in (0.29, 0.345, 0.785, 1.195):
        r = rad(z) + 0.004
        lathe(bands, [(z - 0.022, r - 0.006), (z - 0.018, r + 0.003), (z - 0.01, r + 0.001), (z + 0.01, r + 0.001), (z + 0.018, r + 0.004), (z + 0.022, r - 0.006)], 8, 'black_iron', phase=TAU / 16)
        if z != 0.785:
            for k in range(16):
                a = TAU * k / 16
                rr = (r + 0.002) * (math.cos(TAU / 16) if k % 2 == 0 else 1.0) if True else r
                ball(bands, (rr * math.cos(a + TAU / 16 * 0), rr * math.sin(a), z), 0.0062, 'brass', 2)
    g = m.part('grip')
    lathe(g, [(z, 0.0265 + 0.004 * max(0, z - 0.14) / 0.12) for z in lin(-0.31, 0.262, 30)], 24, 'leather_black')
    wrap(g, -0.3, 0.2, 0.0275, 0.048, 0.0058, 'leather')
    for z in (-0.305, 0.215, 0.255):
        lathe(g, [(z - 0.012, 0.027), (z - 0.008, 0.036), (z + 0.008, 0.036), (z + 0.012, 0.027)], 40, 'brass')
    lathe(g, [(-0.372, 0.02), (-0.36, 0.042), (-0.34, 0.046), (-0.325, 0.036), (-0.315, 0.03)], 32, 'black_iron')
    torus(g, (0, 0, -0.405), 0.036, 0.008, 'black_iron', 48, 12, axis='x')
    cords = m.part('cords')
    for z in (0.228, 0.236):
        torus(cords, (0, 0, z), 0.033, 0.005, 'silk_red', 40, 8)
    tube(cords, [(0, -0.034, 0.232), (0, -0.075, 0.22), (0, -0.1, 0.2)], 0.0048, 10, 'silk_red')
    ball(cords, (0, -0.112, 0.195), 0.015, 'brass', 3)
    tassel(cords, (0, -0.125, 0.195), 26, 0.14, 0.02, 'tassel_red', 11, 0.0032)
    m.empty('grip2', (0, 0, -0.22)); m.empty('base', (0, 0, 0.27)); m.empty('tip', (0, 0, 1.31)); m.empty('butt', (0, 0, -0.45))
    return m, dict(edge_r=0.0045, ao_dist=0.09)


# =====================================================================================================================
def spear():
    """Enma's thrown spear: broad iron leaf, red horsehair, long butt spike. Origin at the balance."""
    m = Model('spear')
    s = m.part('shaft')
    lathe(s, [(z, 0.0215) for z in lin(-0.92, 0.78, 30)], 28, 'oak_dark')
    wrap(s, -0.13, 0.13, 0.0222, 0.03, 0.0044, 'leather')
    for z in (-0.145, 0.145, -0.55, 0.5, 0.56):
        lathe(s, [(z - 0.012, 0.021), (z - 0.009, 0.0262), (z + 0.009, 0.0262), (z + 0.012, 0.021)], 28, 'black_iron')
    lathe(s, [(-1.1, 0.0), (-1.06, 0.012), (-0.93, 0.026), (-0.915, 0.031), (-0.9, 0.0222)], 8, 'black_iron')
    lathe(s, [(0.74, 0.022), (0.76, 0.033), (0.775, 0.029), (0.86, 0.022), (0.875, 0.03), (0.89, 0.018)], 36, 'black_iron')
    for k in range(10):
        a = TAU * k / 10
        ball(s, (0.031 * math.cos(a), 0.031 * math.sin(a), 0.765), 0.0055, 'brass', 2)
    head = m.part('head')
    rings, bz, be = [], [], []
    for i in range(70):
        t = i / 69
        z = 0.88 + 0.36 * t
        if t < 0.34: w = 0.024 + (0.085 - 0.024) * math.sin(t / 0.34 * math.pi / 2) ** 1.6
        else: w = 0.085 * (1 - (t - 0.34) / 0.66) ** 0.8 + 0.0004
        if 0.04 < t < 0.14: w *= 1 - 0.22 * math.sin((t - 0.04) / 0.1 * math.pi)
        th = 0.0145 * (1 - t * 0.85)
        sec = [(0, w), (th * 0.28, w * 0.78), (th * 0.55, w * 0.5), (th * 0.5, w * 0.2), (th, 0.006), (th * 1.06, 0)]
        sec = sec + [(x, -y) for x, y in sec[-2::-1]]
        sec = sec + [(-x, y) for x, y in sec[-2:0:-1]]
        rings.append([V((x, y, z)) for x, y in sec]); bz.append(z); be.append(-w)
    loft(head, rings, 'spear_steel')
    m.blade_z, m.blade_edge = bz, be
    m.double_edge = True
    tl = m.part('tassel')
    for z in (0.792, 0.803):
        torus(tl, (0, 0, z), 0.03, 0.0055, 'silk_red', 36, 8)
    for i in range(46):
        a = TAU * i / 46
        n = V((math.cos(a), math.sin(a), 0))
        L = 0.16 + 0.05 * ((i * 7) % 5) / 5
        tube(tl, [n * 0.03 + V((0, 0, 0.8)), n * 0.055 + V((0, 0, 0.77)), n * 0.062 + V((0, -0.008, 0.8 - L * 0.6)), n * 0.05 + V((0, -0.02, 0.8 - L))], [0.0035, 0.0032, 0.0022, 0.0006], 5, 'tassel_red')
    m.empty('base', (0, 0, 0.88)); m.empty('tip', (0, 0, 1.24)); m.empty('butt', (0, 0, -1.1))
    return m, dict(edge_r=0.003, ao_dist=0.05)


# =====================================================================================================================
def coin():
    m = Model('coin')
    c = m.part('coin')
    R = 0.068
    prof = [(-0.0035, 0.0), (-0.0035, R - 0.014), (-0.006, R - 0.012), (-0.0072, R - 0.008), (-0.0062, R - 0.001), (-0.004, R), (0.004, R), (0.0062, R - 0.001), (0.0072, R - 0.008), (0.006, R - 0.012), (0.0035, R - 0.014), (0.0035, 0.0)]
    lathe(c, prof, 120, 'gold', axis='x')
    for k in range(96):                               # reeding
        a = TAU * k / 96
        box(c, (0, R * math.cos(a), R * math.sin(a)), (0.0085, 0.0028, 0.0022), 'gold', 0.0006, 1, rot=RX(a))
    for sx in (-1, 1):
        x = sx * 0.0038
        torus(c, (x, 0, 0), R - 0.02, 0.0018, 'gold', 96, 8, axis='x')
        pts = [((0.032 if k % 2 == 0 else 0.0135) * math.sin(TAU * k / 10), (0.032 if k % 2 == 0 else 0.0135) * math.cos(TAU * k / 10)) for k in range(10)]
        extrude(c, [(z, y) for z, y in pts], 0.0042, 'gold', 'zy', x, 0.0016, 2)
        for k in range(28):
            a = TAU * k / 28
            ball(c, (x, (R - 0.028) * math.cos(a), (R - 0.028) * math.sin(a)), 0.0025, 'gold', 2, (0.7, 1, 1))
    m.empty('tip', (0, 0, R)); m.empty('base', (0, 0, 0))
    return m, dict(edge_r=0.0012, ao_dist=0.012)


# =====================================================================================================================
def _rock(part, centre, r, seed, scale=(1, 1, 1), sub=5, mat='rock', rot=None):
    rnd = random.Random(seed)
    planes = []
    for k in range(15):
        n = V((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1))).normalized()
        planes.append((n, rnd.uniform(0.72, 0.96)))

    def disp(u):
        k = 1.06
        for n, d in planes:
            c = u.dot(n)
            if c > 0.05: k = min(k, d / c)
        return k + 0.075 * fbm(u * 2.6, 4, seed) + 0.022 * fbm(u * 9.0, 3, seed + 5)
    xf = None
    if rot is not None: xf = about(V(centre), rot)
    ball(part, centre, r, mat, sub, scale, disp, xf)


def boulder():
    m = Model('boulder')
    _rock(m.part('rock'), (0, 0, 0), 0.38, 3, (1.0, 0.94, 1.03), 5)
    moss = m.part('pebbles')
    rnd = random.Random(8)
    for i in range(7):
        a, e = rnd.uniform(0, TAU), rnd.uniform(-0.9, 1.0)
        d = V((math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e)))
        _rock(moss, d * 0.315, rnd.uniform(0.055, 0.1), 40 + i, (1, 0.8, 1), 4)
    m.empty('tip', (0, 0, 0.38)); m.empty('base', (0, 0, 0))
    return m, dict(edge_r=0.012, ao_dist=0.16)


def stone_wall():
    """Gozan's wall: one slab of layered rock driven up out of the ground. Size is the game's hit box (sim.gd):
    0.5 along X (w.x +- 0.25), 2.0 tall. Depth along Z is not simulated; 1.3 m."""
    from mathutils import noise as N_
    m = Model('stone_wall')
    b = m.part('slab')
    HX, HZ, H = 0.245, 0.64, 2.0
    # the broken upper edge, along Z
    CREST = [(-0.66, 1.42), (-0.55, 1.66), (-0.47, 1.58), (-0.36, 1.88), (-0.27, 1.77), (-0.17, 1.83), (-0.06, 1.99), (0.02, 1.86), (0.1, 1.71), (0.2, 1.93), (0.27, 2.0), (0.35, 1.8), (0.44, 1.84), (0.53, 1.62), (0.66, 1.5)]

    def crest(z):
        return float(np.interp(z, [c[0] for c in CREST], [c[1] for c in CREST]))

    def section(a, y):
        """Half extents of the cross-section at angle a and height y."""
        ca, sa = math.cos(a), math.sin(a)
        x = HX * math.copysign(abs(ca) ** 0.45, ca); z = HZ * math.copysign(abs(sa) ** 0.55, sa)
        band = y + 0.22 * z + 0.05 * N_.noise(V((z * 2.1, y * 1.3, 3.0)))
        step = N_.noise(V((math.floor(band / 0.17) * 7.31 + 0.5, 1.7, 9.2)))         # each bed sticks out its own amount
        seam = abs((band / 0.17) % 1.0 - 0.5) * 2.0
        k = 1.0 + 0.17 * step - 0.1 * max(0.0, seam - 0.82) / 0.18
        block = N_.voronoi(V((x * 3.0, y * 3.4 + z * 1.1, z * 3.2)))[0]
        k += 0.16 * (block[1] - block[0]) - 0.07 + 0.05 * fbm((x * 9, y * 9, z * 9), 4, 7)
        taper = 1.0 - 0.1 * (y / H) + 0.12 * max(0.0, 1 - y / 0.35)
        crack = 0.0
        for zc, lean, y0 in ((-0.2, 0.16, 0.75), (0.26, -0.1, 0.0)):
            if y > y0:
                d = abs(z - (zc + lean * (y - 1.0) + 0.07 * N_.noise(V((y * 6.0, zc, 0.0)))))
                crack = max(crack, max(0.0, 1 - d / 0.035))
        return V((x * k * taper * (1 - 0.45 * crack), 0, z * (1 + 0.45 * (k - 1)) * taper))

    NU, NV = 100, 66
    rings = []
    for i in range(NV + 1):
        t = i / NV
        ring = []
        for j in range(NU):
            a = TAU * j / NU
            z0 = section(a, 1.0).z
            top = crest(z0) + 0.05 * fbm((math.cos(a) * 5, z0 * 9, math.sin(a) * 5), 3, 11)
            y = -0.08 + t * (top + 0.08)
            p3 = section(a, max(0.0, y))
            ring.append(V((p3.x, y, p3.z)))
        rings.append(ring)
    top = rings[-1]
    def ridge(z):                                   # one jagged line along Z where both faces of the break meet
        return crest(z) + 0.13 * fbm((z * 13, 0.7, 2.0), 4, 13)
    for k, f in ((1, 0.35), (2, 0.7), (3, 1.0)):
        ring = []
        for v in top:
            wobble = 0.0 if f == 1.0 else 0.06 * fbm((v.x * 16, v.z * 16, k), 3, 19)
            ring.append(V((v.x * (1 - f) + 0.02 * fbm((v.z * 20, k, 1.0), 2, 23), v.y + (ridge(v.z) - v.y) * f + wobble, v.z)))
        rings.append(ring)
    loft(b, rings, 'slab', caps=False)
    # the ground it broke through: tipped plates and clods
    rnd = random.Random(31)
    g = m.part('ground')
    for k in range(15):
        a = TAU * k / 15 + rnd.uniform(-0.15, 0.15)
        out = V((math.cos(a) * 0.3, 0, math.sin(a) * 0.72))
        n = V((math.cos(a), 0, math.sin(a) * 0.45)).normalized()
        w, L = rnd.uniform(0.09, 0.17), rnd.uniform(0.14, 0.27)
        tilt = rnd.uniform(0.3, 0.75)
        pts = [(-w, -0.04), (w, -0.04), (w * 0.8, L * 0.55), (w * rnd.uniform(-0.1, 0.4), L), (-w * 0.55, L * rnd.uniform(0.6, 0.85))]
        yaw = math.atan2(n.x, n.z)
        extrude(g, pts, rnd.uniform(0.035, 0.065), 'soil', 'xy', 0.0, 0.012, 2, xf=T(out.x, 0.015, out.z) @ RY(yaw) @ RX(math.pi / 2 - tilt))
    for k in range(34):
        a = rnd.uniform(0, TAU); r = rnd.uniform(1.0, 1.45)
        s = rnd.uniform(0.022, 0.07)
        _rock(g, (math.cos(a) * 0.32 * r, s * 0.4, math.sin(a) * 0.72 * r), s, 300 + k, (1, 0.72, 1), 2, 'slab' if k % 3 == 0 else 'soil')
    # straw rope tied round it, following the rock, with folded paper
    rope = m.part('rope')

    def round_rock(a, y, off):
        best = 0
        p3 = section(a, y)
        n = V((math.cos(a) / HX, 0, math.sin(a) / HZ)).normalized()
        return V((p3.x, y, p3.z)) + n * off

    height = lambda a: 1.13 - 0.07 * math.sin(a) + 0.015 * math.sin(2 * a)
    path = []
    for k in range(120):
        a = TAU * k / 120
        near = [round_rock(a + d, height(a), 0.028) for d in (-0.09, -0.045, 0, 0.045, 0.09)]     # a rope bridges hollows
        path.append(V((max(near, key=lambda v: abs(v.x)).x, height(a), max(near, key=lambda v: abs(v.z)).z)))
    for s in range(3):
        strand = []
        for k in range(241):
            f = k / 2.0; i = int(f) % 120; j = (i + 1) % 120
            p3 = path[i].lerp(path[j], f - int(f))
            t = (path[j] - path[i - 1]).normalized(); side = t.cross(Y).normalized()
            ph = k / 240 * TAU * 26 + s * TAU / 3
            strand.append(p3 + Y * (0.017 * math.sin(ph)) + side * (0.017 * math.cos(ph)))
        tube(rope, strand, 0.02, 6, 'rope_straw', caps=False)
    sh = m.part('streamers')
    for a in (TAU / 4, TAU / 4 + 1.25, TAU / 4 - 1.25, -TAU / 4 + 0.6, -TAU / 4 - 0.6, 0.02, math.pi - 0.02):
        y0 = height(a) - 0.025
        n = V((math.cos(a) / HX, 0, math.sin(a) / HZ)).normalized()
        side = Y.cross(n).normalized()
        front = max(round_rock(a + d, y0 - h, 0.0).dot(n) for d in (-0.05, 0, 0.05) for h in (0.0, 0.08, 0.16, 0.24))
        base = round_rock(a, y0, 0.0); base += n * (front - base.dot(n) + 0.03)
        for seg in range(4):
            off = side * (0.036 if seg % 2 else -0.012) + Y * (-seg * 0.062) + n * (seg * 0.003)
            quad = [base + off + side * u - Y * v for u, v in ((-0.03, 0.0), (0.033, 0.0), (0.027, 0.075), (-0.036, 0.075))]
            loft(sh, [[q - n * 0.002 for q in quad], [q + n * 0.002 for q in quad]], 'paper')
    m.empty('tip', (0, H, 0)); m.empty('base', (0, 0, 0))
    return m, dict(edge_r=0.009, ao_dist=0.14)


ALL = dict(naginata=naginata, fan=fan, staff=staff, rifle=rifle, bazooka=bazooka, slot_machine=slot_machine, desk=desk,
           jade_orb=jade_orb, feather_blade=feather_blade, kanabo=kanabo, spear=spear, coin=coin, boulder=boulder, stone_wall=stone_wall)
