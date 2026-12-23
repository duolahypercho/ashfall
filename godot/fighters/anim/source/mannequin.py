# A plain mannequin skinned to the skeleton: tapered tubes with blended joints. Three materials: suit, skin, accent.
import math
from mathutils import Vector
from rig import BONES, IDX, REST, FINGERS, V

SUIT, SKIN, ACCENT = 0, 1, 2


class Builder:
    def __init__(self):
        self.co, self.weights, self.faces, self.mats = [], [], [], []

    def tube(self, rings, mat, seg=12, up=Vector((0, 1, 0))):
        """rings: [(centre, radius_a, radius_b, {bone: weight}, material?)], a across `up`, b along the other axis."""
        start = len(self.co)
        n = len(rings)
        for i, r in enumerate(rings):
            c, ra, rb, w = r[:4]
            d = (rings[min(i + 1, n - 1)][0] - rings[max(i - 1, 0)][0]).normalized()
            ref = up if abs(d.dot(up)) < 0.9 else Vector((0, 0, 1))
            a = ref.cross(d).normalized(); b = d.cross(a)
            for k in range(seg):
                t = 2 * math.pi * k / seg
                self.co.append(c + a * math.cos(t) * ra + b * math.sin(t) * rb)
                self.weights.append(w)
        for i in range(n - 1):
            m = rings[i + 1][4] if len(rings[i + 1]) > 4 else mat
            for k in range(seg):
                q = [start + i * seg + k, start + i * seg + (k + 1) % seg, start + (i + 1) * seg + (k + 1) % seg, start + (i + 1) * seg + k]
                self.faces.append(q); self.mats.append(m)
        self.faces.append([start + k for k in reversed(range(seg))]); self.mats.append(rings[0][4] if len(rings[0]) > 4 else mat)
        self.faces.append([start + (n - 1) * seg + k for k in range(seg)]); self.mats.append(rings[-1][4] if len(rings[-1]) > 4 else mat)

    def limb(self, a, b, radii, bone, parent, mat, seg=12, ts=None, blend=0.16, mats=None):
        """A tapered limb from a to b with rounded ends, blended with the parent bone at its root."""
        ts = ts or [-0.07, -0.02, 0.08, blend, 0.34, 0.55, 0.75, 0.9, 1.0, 1.05]
        rings = []
        for j, t in enumerate(ts):
            x = min(max(t, 0), 1) * (len(radii) - 1)
            i = min(int(x), len(radii) - 2)
            r = radii[i] + (radii[i + 1] - radii[i]) * (x - i)
            if j == 0 or j == len(ts) - 1: r *= 0.55
            u = 1.0 if t >= blend else max(0.0, min(1.0, 0.5 + 0.5 * t / blend))
            w = {bone: u}
            if u < 1 and parent: w[parent] = 1 - u
            else: w = {bone: 1.0}
            ring = (a.lerp(b, t), r, r, w)
            if mats: ring += (mats(t),)
            rings.append(ring)
        self.tube(rings, mat, seg)

    def ball(self, c, rx, ry, rz, bone, mat, seg=14, stacks=9):
        rings = []
        for i in range(stacks):
            t = -math.pi / 2 + math.pi * (i + 0.5) / stacks
            rings.append((c + Vector((0, math.sin(t) * ry, 0)), math.cos(t) * rx, math.cos(t) * rz, {bone: 1.0}))
        self.tube(rings, mat, seg, up=Vector((0, 0, 1)))


def build():
    m = Builder()
    r = lambda n: REST[IDX[n]]
    # torso: one loft, elliptical, weights sliding from hips to chest
    T = [(0.855, 0.075, 0.07, {'hips': 1}), (0.89, 0.128, 0.098, {'hips': 1}), (0.95, 0.135, 0.103, {'hips': 1}), (1.01, 0.122, 0.094, {'hips': 0.6, 'spine': 0.4}),
         (1.07, 0.113, 0.090, {'spine': 0.9, 'hips': 0.1}), (1.14, 0.122, 0.096, {'spine': 0.6, 'chest': 0.4}), (1.21, 0.142, 0.106, {'chest': 0.8, 'spine': 0.2}),
         (1.29, 0.170, 0.115, {'chest': 1}), (1.35, 0.172, 0.108, {'chest': 1}), (1.395, 0.125, 0.085, {'chest': 1}), (1.43, 0.055, 0.052, {'chest': 0.6, 'neck': 0.4})]
    rings = [(Vector((0, y, -0.004)), rx, rz, w) for y, rx, rz, w in T]
    m.tube(rings, SUIT, 20, up=Vector((0, 0, 1)))
    # sash
    m.tube([(Vector((0, y, -0.004)), rx, rz, {'hips': 0.7, 'spine': 0.3}) for y, rx, rz in ((0.975, 0.136, 0.105), (0.99, 0.142, 0.110), (1.035, 0.136, 0.106), (1.05, 0.124, 0.097))], ACCENT, 20, up=Vector((0, 0, 1)))
    # neck and head
    m.limb(Vector((0, 1.40, -0.012)), Vector((0, 1.50, 0.0)), [0.052, 0.047], 'neck', 'chest', SKIN)
    head = Vector((0, 1.608, 0.010))
    m.ball(head, 0.096, 0.130, 0.108, 'head', SKIN)
    m.ball(head + Vector((0, 0.045, -0.02)), 0.104, 0.098, 0.112, 'head', ACCENT)          # hair cap
    m.ball(head + Vector((0, -0.002, 0.084)), 0.070, 0.017, 0.030, 'head', ACCENT)          # brow and eyes: shows where it looks
    m.ball(head + Vector((0, -0.035, 0.108)), 0.016, 0.022, 0.018, 'head', SKIN)            # nose
    for s in ('L', 'R'):
        S = 1 if s == 'L' else -1
        m.limb(r('clavicle' + s), r('upperArm' + s), [0.062, 0.062], 'clavicle' + s, 'chest', SUIT)
        m.ball(r('upperArm' + s), 0.064, 0.060, 0.060, 'upperArm' + s, SUIT)
        m.limb(r('upperArm' + s), r('foreArm' + s), [0.058, 0.052, 0.042], 'upperArm' + s, 'clavicle' + s, SKIN)
        m.limb(r('foreArm' + s), r('hand' + s), [0.044, 0.046, 0.028], 'foreArm' + s, 'upperArm' + s, SKIN, mats=lambda t: ACCENT if t > 0.5 else SKIN)
        # palm: a flat tube from the wrist to the knuckles
        w, k = r('hand' + s), r('fingersA' + s)
        m.tube([(w.lerp(k, t), a, b, {'hand' + s: 1.0} if t > 0.1 else {'hand' + s: 0.6, 'foreArm' + s: 0.4}) for t, a, b in ((-0.02, 0.030, 0.022), (0.3, 0.044, 0.022), (0.75, 0.047, 0.019), (1.02, 0.045, 0.015))], SKIN, 12, up=Vector((0, 0, 1)))
        for name, z, dx, seg in FINGERS:
            x = 0.0
            chain = [name + str(i + 1) + s for i in range(3)]
            start = r(chain[0])
            pts = [(start, 0.0115, {chain[0]: 0.6, 'hand' + s: 0.4})]
            for i in range(3):
                a = start + Vector((S * x, 0, 0)); b = start + Vector((S * (x + seg[i]), 0, 0))
                rad = 0.0105 - i * 0.0012
                pts.append((a.lerp(b, 0.5), rad, {chain[i]: 1.0}))
                pts.append((b, rad * 0.95, {chain[i]: 0.5, chain[i + 1]: 0.5} if i < 2 else {chain[i]: 1.0}))
                x += seg[i]
            tip = start + Vector((S * (x + 0.006), 0, 0))
            pts.append((tip, 0.004, {chain[2]: 1.0}))
            m.tube([(p, rr, rr, wt) for p, rr, wt in pts], SKIN, 8)
        t1, t2, t3 = r('thumb1' + s), r('thumb2' + s), r('thumb3' + s)
        tip = t3 + (t3 - t2).normalized() * 0.026
        m.tube([(t1, 0.019, 0.019, {'thumb1' + s: 0.6, 'hand' + s: 0.4}), (t1.lerp(t2, 0.5), 0.016, 0.016, {'thumb1' + s: 1}), (t2, 0.014, 0.014, {'thumb1' + s: 0.5, 'thumb2' + s: 0.5}),
                (t2.lerp(t3, 0.5), 0.0125, 0.0125, {'thumb2' + s: 1}), (t3, 0.012, 0.012, {'thumb2' + s: 0.5, 'thumb3' + s: 0.5}), (tip, 0.007, 0.007, {'thumb3' + s: 1})], SKIN, 8)
        m.limb(r('thigh' + s), r('shin' + s), [0.090, 0.076, 0.055], 'thigh' + s, 'hips', SUIT, 16)
        m.limb(r('shin' + s), r('foot' + s), [0.058, 0.062, 0.050, 0.038], 'shin' + s, 'thigh' + s, SUIT, 14, mats=lambda t: ACCENT if t > 0.55 else SUIT)
        a, toe = r('foot' + s), r('toe' + s)
        heel = a + Vector((0, -0.055, -0.05))
        tipz = toe + Vector((0, -0.006, 0.075))
        foot = {'foot' + s: 1.0}
        m.tube([(heel + Vector((0, 0.002, -0.015)), 0.028, 0.025, foot), (heel + Vector((0, 0.008, 0.02)), 0.048, 0.04, foot), (Vector((a.x, 0.05, 0.035)), 0.052, 0.046, foot),
                (Vector((toe.x, 0.034, toe.z - 0.012)), 0.054, 0.032, {'foot' + s: 0.5, 'toe' + s: 0.5})], ACCENT, 14)
        m.tube([(Vector((toe.x, 0.032, toe.z - 0.02)), 0.05, 0.028, {'foot' + s: 0.4, 'toe' + s: 0.6}), (Vector((toe.x, 0.028, toe.z + 0.03)), 0.05, 0.024, {'toe' + s: 1}), (tipz, 0.028, 0.015, {'toe' + s: 1})], ACCENT, 14)
        m.ball(a, 0.042, 0.048, 0.048, 'foot' + s, ACCENT)
    return m
