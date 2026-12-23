# The skeleton of DESIGN.md section 7 and the pose solver: pose channels -> one rotation per bone (body space).
# Body space: x = character's left, y = up, z = forward. Rest pose is a T-pose with identity rotations.
import math
from mathutils import Vector, Quaternion, Matrix
from poses import *

D = math.pi / 180
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def V(*a): return Vector(a)
def clamp(x, a, b): return a if x < a else b if x > b else x


# Proportions of the 1.80 m build, fitted to art/tripo/raiken.glb scaled to 1.80 m (its joints: shoulder .185/1.35,
# elbow .43, wrist .66, fingertip .86, hip .10/.90, knee .50, ankle .095).
HEAD_TOP = 1.74
FINGERS = [('index', 0.030, 0.000, (0.038, 0.026, 0.022)), ('middle', 0.008, 0.004, (0.042, 0.029, 0.023)),
           ('ring', -0.014, 0.000, (0.040, 0.027, 0.022)), ('pinky', -0.035, -0.008, (0.031, 0.022, 0.020))]


def _side(s):
    S = 1 if s == 'L' else -1
    m = lambda x, y, z: V(x * S, y, z)
    out = [('clavicle' + s, 'chest', m(0.03, 1.36, 0.0)), ('upperArm' + s, 'clavicle' + s, m(0.185, 1.35, -0.012)),
           ('foreArm' + s, 'upperArm' + s, m(0.43, 1.35, -0.012)), ('hand' + s, 'foreArm' + s, m(0.66, 1.35, -0.006)),
           ('fingersA' + s, 'hand' + s, m(0.745, 1.35, -0.006)), ('fingersB' + s, 'fingersA' + s, m(0.787, 1.35, -0.006)),
           ('thumb' + s, 'hand' + s, m(0.695, 1.343, 0.026))]
    for name, z, dx, seg in FINGERS:
        x = 0.745 + dx
        parent = 'hand' + s
        for i in range(3):
            out.append((name + str(i + 1) + s, parent, m(x, 1.35, z - 0.006)))
            parent = name + str(i + 1) + s
            x += seg[i]
    out += [('thumb1' + s, 'hand' + s, m(0.678, 1.343, 0.016)), ('thumb2' + s, 'thumb1' + s, m(0.705, 1.337, 0.040)), ('thumb3' + s, 'thumb2' + s, m(0.727, 1.333, 0.058))]
    # grip centre in the palm; a held shaft runs along this bone's local +Z (rest: forward, little finger -> thumb)
    out.append(('weapon' + s, 'hand' + s, m(0.732, 1.327, 0.0)))
    out += [('thigh' + s, 'hips', m(0.10, 0.90, 0.0)), ('shin' + s, 'thigh' + s, m(0.128, 0.50, 0.012)),
            ('foot' + s, 'shin' + s, m(0.150, 0.095, -0.012)), ('toe' + s, 'foot' + s, m(0.160, 0.030, 0.118))]
    return out


BONES = [('root', None, V(0, 0, 0)), ('hips', 'root', V(0, 0.93, 0)), ('spine', 'hips', V(0, 1.04, 0.004)), ('chest', 'spine', V(0, 1.19, 0.0)),
         ('neck', 'chest', V(0, 1.405, -0.012)), ('head', 'neck', V(0, 1.485, 0.004))] + _side('L') + _side('R') \
    + [('prop%d' % i, 'root', V(0, 0, 0)) for i in range(1, 5)]
NAMES = [b[0] for b in BONES]
IDX = {n: i for i, n in enumerate(NAMES)}
PARENT = [IDX[b[1]] if b[1] else -1 for b in BONES]
REST = [b[2] for b in BONES]
LOCAL = [REST[i] - REST[PARENT[i]] if PARENT[i] >= 0 else REST[i].copy() for i in range(len(BONES))]
HIPS_K = REST[IDX['hips']].y / 0.965
ARM_SOFT, LEG_SOFT = 0.952, 0.972


def euler_q(yaw, pitch, roll):
    return Quaternion(Y, yaw * D) @ Quaternion(X, pitch * D) @ Quaternion(Z, roll * D)


def basis(d, n):
    u = d.normalized()
    n = n - u * n.dot(u)
    if n.length_squared < 1e-8: n = V(0, 0, 1) - u * u.z
    n.normalize()
    p = u.cross(n)
    return Matrix((u, n, p)).transposed()


def rest_basis(d, n): return basis(d, n).transposed()
def align(d, n, inv): return (basis(d, n) @ inv).to_quaternion()


def ik(root, target, l1, l2, pole, soft):
    t = target - root
    d = t.length
    L = l1 + l2
    if d < 1e-5: t, d = V(0, -1, 0), 1e-5
    else: t = t / d
    ds = L * soft; rest = L * 0.992 - ds
    if d > ds: d = ds + rest * (1 - math.exp(-(d - ds) / rest))
    d = max(d, abs(l1 - l2), L * 0.28)          # no fully folded limbs through themselves
    w = pole - t * pole.dot(t)
    if w.length_squared < 1e-6: w = V(0, 0, 1) - t * t.z
    w.normalize()
    a = (l1 * l1 - l2 * l2 + d * d) / (2 * d); h = math.sqrt(max(0, l1 * l1 - a * a))
    return root + t * a + w * h, root + t * d, t.cross(w)


class Side:
    def __init__(s, c):
        s.c = c
        s.sign = 1 if c == 'L' else -1
        g = lambda n: IDX[n + c]
        for n in ('clavicle', 'upperArm', 'foreArm', 'hand', 'thigh', 'shin', 'foot', 'toe', 'weapon'):
            setattr(s, n, g(n))
        r = lambda n: REST[IDX[n + c]]
        ln = lambda a, b: (r(a) - r(b)).length
        dr = lambda a, b: (r(b) - r(a)).normalized()
        arm, fore, fing = dr('upperArm', 'foreArm'), dr('foreArm', 'hand'), dr('hand', 'fingersA')
        s.palm = V(fing.y * s.sign, -abs(fing.x), 0).normalized()
        back, front = V(0, 0, -1), V(0, 0, 1)
        thigh, shin = dr('thigh', 'shin'), dr('shin', 'foot')
        s.arm_inv = rest_basis(arm, arm.cross(back)); s.fore_inv = rest_basis(fore, fore.cross(back)); s.hand_inv = rest_basis(fing, s.palm)
        s.thigh_inv = rest_basis(thigh, thigh.cross(front)); s.shin_inv = rest_basis(shin, shin.cross(front))
        s.l1, s.l2 = ln('upperArm', 'foreArm'), ln('foreArm', 'hand')
        s.t1, s.t2 = ln('thigh', 'shin'), ln('shin', 'foot')
        s.toe_rel = r('toe') - r('foot')
        s.heel = V(0, -0.085, -0.055)
        s.grip = r('weapon') - r('hand')
        s.curl_axis = fing.cross(s.palm).normalized()
        s.thumb_dir = (r('thumb3') - r('thumb1')).normalized()
        s.thumb_axis = s.thumb_dir.cross(s.palm).normalized()
        t = [r('thumb1'), r('thumb2'), r('thumb3')]
        tip = t[2] + (t[2] - t[1]).normalized() * 0.026
        s.thumb_rest = [None, (t[1] - t[0]).normalized(), (t[2] - t[1]).normalized(), (tip - t[2]).normalized()]
        # joint positions of a closed fist: knuckle of the thumb out beside the index, its end lying over the curled
        # index and middle fingers
        m = lambda x, y, z: V(x * s.sign, y, z)
        fist = [t[0], m(0.704, 1.323, 0.043), m(0.734, 1.309, 0.031), m(0.750, 1.300, 0.008)]
        s.thumb_fist = [(fist[i + 1] - fist[i]).normalized() for i in range(3)]


SIDES = [Side('L'), Side('R')]
LEG_LEN = SIDES[0].t1 + SIDES[0].t2


class Solver:
    def __init__(self):
        self.n = len(BONES)
        self.p = [V(0, 0, 0) for _ in range(self.n)]
        self.q = [Quaternion() for _ in range(self.n)]

    def torso(self, ch, hips_y):
        p, q = self.p, self.q
        h, sp, c, nk, hd = IDX['hips'], IDX['spine'], IDX['chest'], IDX['neck'], IDX['head']
        p[h] = V(ch[HIPS], hips_y, ch[HIPS + 2])
        q[h] = euler_q(*ch[HR:HR + 3])
        p[sp] = q[h] @ LOCAL[sp] + p[h]
        q[sp] = q[h] @ euler_q(*ch[SP:SP + 3])
        p[c] = q[sp] @ LOCAL[c] + p[sp]
        q[c] = q[sp] @ euler_q(*ch[CH:CH + 3])
        p[nk] = q[c] @ LOCAL[nk] + p[c]
        q[hd] = euler_q(*ch[HD:HD + 3])
        a = q[c].rotation_difference(q[hd]).angle
        if a > math.pi: a = 2 * math.pi - a
        if a > 1.4: q[hd] = q[hd].slerp(q[c], (a - 1.4) / a)          # the neck cannot wring round
        q[nk] = q[c].slerp(q[hd], 0.45)
        p[hd] = q[nk] @ LOCAL[hd] + p[nk]
        for s in SIDES: p[s.thigh] = q[h] @ LOCAL[s.thigh] + p[h]

    def foot_target(self, s, ch, o, st):
        yaw, pitch, roll = ch[o + 3], ch[o + 4], ch[o + 5]
        st['q'] = euler_q(yaw, pitch, roll)
        lift = max(0, ch[o + 1])
        v = V(ch[o], 0.03 + lift, ch[o + 2])
        st['ball'] = v.copy()
        if pitch >= 0:          # heel up: pivot on the ball
            st['ankle'] = v - (st['q'] @ s.toe_rel)
        else:                   # toes up: pivot on the heel
            yq = euler_q(yaw, 0, 0)
            w = yq @ (-s.toe_rel + s.heel) + v
            st['ankle'] = w - (st['q'] @ s.heel)
        st['ankle'].y = max(st['ankle'].y, 0.065)
        st['w'] = clamp(ch[o + 7], 0, 1)
        st['grounded'] = st['w'] < 0.02 and ch[o + 1] < 0.015

    def solve(self, ch):
        p, q = self.p, self.q
        hips_y = ch[HIPS + 1] * HIPS_K
        self.torso(ch, hips_y)
        feet = [{}, {}]
        for i, s in enumerate(SIDES):
            o = FR if i else FL
            self.foot_target(s, ch, o, feet[i])
            st = feet[i]
            if st['w'] > 0:      # hip-relative (kicking, airborne) feet
                v = V(ch[o + 8], ch[o + 9], ch[o + 10]) * LEG_LEN + p[s.thigh]
                st['ankle'] = st['ankle'].lerp(v, st['w'])
                st['ankle'].y = max(st['ankle'].y, 0.075)
        spin = abs(ch[SPIN]) + abs(ch[SPIN + 1]) + abs(ch[SPIN + 2])
        # pelvis: sink as far as planted legs need to reach
        need = 0.0
        for i, s in enumerate(SIDES):
            st = feet[i]
            if not st['grounded']: continue
            a, t = st['ankle'], p[s.thigh]
            h = math.hypot(a.x - t.x, a.z - t.z); L2 = (s.t1 + s.t2) * 0.985
            need = max(need, (t.y - a.y) - math.sqrt(max(0.01, L2 * L2 - h * h)))
        need = min(need, 0.3)
        self.need = need
        if need > 1e-5: self.torso(ch, hips_y - need)

        finger_q = {}
        for i, s in enumerate(SIDES): self.leg(s, ch, FR if i else FL, feet[i])
        # the right arm first: a two-handed weapon tells the left hand where to go
        shaft = None
        right, left = SIDES[1], SIDES[0]
        self.arm(right, ch, HRH, finger_q, weapon=(ch[WR:WR + 3], ch[WR_ON]))
        two = clamp(ch[TWO], 0, 1)
        if two > 0.01 and ch[WR_ON] > 0.01:
            d = V(*ch[WR:WR + 3]).normalized()
            grip = p[right.hand] + q[right.hand] @ right.grip
            shaft = (grip + d * ch[LPOS], two)
            self.arm(left, ch, HL, finger_q, weapon=(ch[WR:WR + 3], ch[WR_ON] * two), shaft=shaft)
        else:
            self.arm(left, ch, HL, finger_q, weapon=(ch[WL:WL + 3], ch[WL_ON]))
        if two <= 0.01 and not self.joined: self.clear_arms(ch, finger_q)
        # weapon bones: aim the shaft exactly where the key says
        for s, dirv, on in ((right, ch[WR:WR + 3], ch[WR_ON]), (left, ch[WR:WR + 3] if shaft else ch[WL:WL + 3], ch[WR_ON] * two if shaft else ch[WL_ON])):
            qw = q[s.hand].copy()
            if on > 0.001 and V(*dirv).length_squared > 1e-6:
                cur = qw @ Z
                aim = cur.rotation_difference(V(*dirv).normalized()) @ qw
                qw = qw.slerp(aim, clamp(on, 0, 1))
            q[s.weapon] = qw
            p[s.weapon] = p[s.hand] + q[s.hand] @ s.grip
        for i, (parent, rot) in finger_q.items():
            q[i] = q[PARENT[i]] @ rot
            p[i] = p[PARENT[i]] + q[PARENT[i]] @ LOCAL[i]

        if spin > 1e-3:          # tumbling: rotate the finished figure about the pelvis
            sq = euler_q(ch[SPIN + 1], ch[SPIN], ch[SPIN + 2])
            c = p[IDX['hips']].copy()
            low = 1e9
            for i in range(1, self.n):
                p[i] = sq @ (p[i] - c) + c; q[i] = sq @ q[i]
                low = min(low, p[i].y)
            if low < 0.09:
                for i in range(1, self.n): p[i].y += 0.09 - low
        for k in range(4):          # props stand in body space: no part of the figure moves them
            i = IDX['prop%d' % (k + 1)]; o = PROPS + 7 * k
            p[i] = V(ch[o], ch[o + 1], ch[o + 2]); q[i] = euler_q(ch[o + 3], ch[o + 4], ch[o + 5])
        self.contacts = [feet[0]['grounded'] and spin < 1, feet[1]['grounded'] and spin < 1]
        q[0] = Quaternion(); p[0] = V(0, 0, 0)

    joined = False          # set by the bake for clips whose hands are meant to touch

    def clear_arms(self, ch, finger_q):
        p, q = self.p, self.q
        head = p[IDX['head']] + q[IDX['head']] @ V(0, 0.11, 0.02)
        for turn in range(2):
            moved = False
            for i, s in enumerate(SIDES):       # the left arm (far side) gives way to the right
                other = SIDES[1 - i]
                mid = (p[s.foreArm] + p[s.hand]) * 0.5
                push = V(0, 0, 0)
                for pt in (p[s.hand], mid):
                    u = pt - head
                    if u.length < 0.165: push = max(push, u.normalized() * (0.165 - u.length), key=lambda v: v.length)
                    if i == 0:
                        a, b = p[other.foreArm], p[other.hand] + (p[other.hand] - p[other.foreArm]) * 0.3
                        ab = b - a
                        t = clamp((pt - a).dot(ab) / max(ab.length_squared, 1e-6), 0, 1)
                        u = pt - (a + ab * t)
                        if u.length < 0.095:
                            d = u.normalized() if u.length > 1e-4 else V(s.sign, 0, 0)
                            push = max(push, d * (0.095 - u.length), key=lambda v: v.length)
                if push.length > 0.004:
                    o = HL if i == 0 else HRH
                    want = p[s.hand] + push
                    self._arm_once(s, ch, o, want, V(ch[o + 3], ch[o + 4], ch[o + 5]), None)
                    moved = True
            if not moved: break

    def leg(self, s, ch, o, st):
        p, q = self.p, self.q
        w = st['w']
        pole = (q[IDX['hips']] @ Z) * 0.35 + (Quaternion(Y, ch[o + 3] * D) @ Z) * (1 - w * 0.6)
        pole.x += s.sign * 0.12 + ch[o + 11] * 3; pole.y += ch[o + 12] * 3; pole.z += ch[o + 13] * 3
        p[s.shin], p[s.foot], nrm = ik(p[s.thigh], st['ankle'], s.t1, s.t2, pole, LEG_SOFT)
        q[s.thigh] = align(p[s.shin] - p[s.thigh], nrm, s.thigh_inv)
        q[s.shin] = align(p[s.foot] - p[s.shin], nrm, s.shin_inv)
        q[s.foot] = st['q'].copy()
        if w > 0:
            q[s.foot] = q[s.foot].slerp(q[s.shin] @ euler_q(0, ch[o + 4], ch[o + 5]), w)
        p[s.toe] = q[s.foot] @ LOCAL[s.toe] + p[s.foot]
        floor = 0.022
        if w > 0 and p[s.toe].y < floor:        # a low sweeping foot must not dig into the floor
            v = p[s.toe] - p[s.foot]
            ln = v.length; dy = clamp(floor - p[s.foot].y, -ln, ln); flat = math.hypot(v.x, v.z) or 1e-4; nf = math.sqrt(max(0, ln * ln - dy * dy))
            q[s.foot] = v.normalized().rotation_difference(V(v.x / flat * nf, dy, v.z / flat * nf).normalized()) @ q[s.foot]
            p[s.toe] = q[s.foot] @ LOCAL[s.toe] + p[s.foot]
        flat = -max(0, ch[o + 4]) if st['grounded'] else 0
        q[s.toe] = q[s.foot] @ Quaternion(X, (flat + ch[o + 6]) * D)

    def arm(self, s, ch, o, finger_q, weapon=None, shaft=None):
        p, q = self.p, self.q
        chest = IDX['chest']
        off = V(ch[o], ch[o + 1], ch[o + 2])
        p[s.clavicle] = q[chest] @ LOCAL[s.clavicle] + p[chest]
        # the clavicle shrugs with a raised arm and protracts into a reach
        up = clamp(off.y + 0.25, -0.15, 1.2) * 26 * D; fwd = clamp(off.z - 0.25, -0.5, 0.9) * 24 * D
        if shaft: up = 0.1; fwd = 0.2
        q[s.clavicle] = q[chest] @ Quaternion(Y, -s.sign * fwd) @ Quaternion(Z, s.sign * up)
        p[s.upperArm] = q[s.clavicle] @ LOCAL[s.upperArm] + p[s.clavicle]
        L = s.l1 + s.l2
        v = off * L + p[s.upperArm]
        pole = V(ch[o + 3], ch[o + 4], ch[o + 5])
        if shaft:
            point, two = shaft
            guess = (point - p[s.upperArm]).normalized()
            target = v.lerp(point - guess * 0.08, two)
        else:
            target = v
        for iteration in range(3 if shaft else 1):
            self._arm_once(s, ch, o, target, pole, weapon)
            if shaft:
                point, two = shaft
                target = v.lerp(point - q[s.hand] @ s.grip, two)
        a, b = clamp(ch[o + 10], 0, 1), clamp(ch[o + 11], 0, 1)
        idx_extra = ch[IDX_R if o == HRH else IDX_L]; spread = ch[SPREAD_R if o == HRH else SPREAD_L]
        C = s.c
        ax = s.curl_axis
        finger_q[IDX['fingersA' + C]] = (s.hand, Quaternion(ax, a * 85 * D))
        finger_q[IDX['fingersB' + C]] = (None, Quaternion(ax, b * 95 * D))
        finger_q[IDX['thumb' + C]] = (s.hand, Quaternion(s.thumb_axis, (a * 0.6 + b * 0.4) * 62 * D))
        relax = 0.04
        for k, (name, _z, _dx, _seg) in enumerate(FINGERS):
            fa, fb = a, b
            if name == 'index':
                fa, fb = clamp(a + idx_extra, 0, 1), clamp(b + idx_extra, 0, 1)
            lag = k * 0.035 * (1 - a)          # an open hand is never four parallel sticks
            sp = -s.sign * spread * (9, 1.5, -6, -14)[k] * D
            finger_q[IDX[name + '1' + C]] = (None, Quaternion(Y, sp) @ Quaternion(ax, (fa * 80 + (lag + relax) * 90) * D))
            finger_q[IDX[name + '2' + C]] = (None, Quaternion(ax, (fb * 96 + lag * 60) * D))
            finger_q[IDX[name + '3' + C]] = (None, Quaternion(ax, (fb * 68 + lag * 40) * D))
        # the thumb folds across the first two knuckle rows of index and middle: aimed, not curled
        w = clamp((a + b) * 0.5, 0, 1)
        w = w * w * (3 - 2 * w)
        out_ = Quaternion(Y, -s.sign * (1 - w) * spread * 14 * D)
        acc = Quaternion()
        rest = (s.thumb_rest[1], s.thumb_rest[2], s.thumb_rest[3])
        for k, (rd, fd) in enumerate(zip(rest, s.thumb_fist)):
            d = rd.lerp(fd, w).normalized()
            loc = rd.rotation_difference(acc.conjugated() @ d)
            if k == 0: loc = out_ @ loc
            finger_q[IDX['thumb%d' % (k + 1) + C]] = (None, loc)
            acc = acc @ loc

    def _arm_once(self, s, ch, o, v, pole, weapon):
        p, q = self.p, self.q
        sp, nk = IDX['spine'], IDX['neck']
        # hands do not pass through the torso
        w = p[sp].lerp(p[nk], clamp((v.y - p[sp].y) / max(0.1, p[nk].y - p[sp].y), 0, 1))
        u = v - w
        rad = 0.17
        if u.length < rad:
            if u.length < 1e-4: u = V(s.sign, 0, 1)
            v = w + u.normalized() * rad
        if v.y < 0.05: v = V(v.x, 0.05, v.z)
        p[s.foreArm], p[s.hand], nrm = ik(p[s.upperArm], v, s.l1, s.l2, pole, ARM_SOFT)
        q[s.upperArm] = align(p[s.foreArm] - p[s.upperArm], nrm, s.arm_inv)
        d2 = (p[s.hand] - p[s.foreArm]).normalized()
        q[s.foreArm] = align(d2, nrm, s.fore_inv)
        palm = V(ch[o + 6], ch[o + 7], ch[o + 8]).normalized()
        w = q[s.foreArm] @ s.palm
        w = (w - d2 * w.dot(d2)).normalized()
        palm = (palm - d2 * palm.dot(d2) + w * 0.12).normalized()
        fl = ch[o + 9] * D
        fing = d2 * math.cos(fl) + palm * math.sin(fl)
        pm = palm * math.cos(fl) - d2 * math.sin(fl)
        if weapon and weapon[1] > 0.01 and V(*weapon[0]).length_squared > 1e-6:
            # the shaft lies across the palm: fingers as close to the forearm as the shaft allows
            d = V(*weapon[0]).normalized()
            f = d2 - d * d2.dot(d)
            if f.length < 0.35: f = f + (V(0, -1, 0) - d * -d.y) * (0.35 - f.length)
            f.normalize()
            ang = f.angle(d2, 0)
            if ang > 0.95: f = f.slerp(d2, (ang - 0.95) / ang)
            pg = f.cross(d) * s.sign
            if pg.length_squared > 1e-4:
                pg.normalize()
                k = clamp(weapon[1], 0, 1)
                fing = fing.lerp(f, k).normalized(); pm = pm.lerp(pg, k)
                pm = (pm - fing * pm.dot(fing)).normalized()
        tw_to = pm - d2 * pm.dot(d2)
        if tw_to.length_squared > 1e-5:
            tw_to.normalize()
            tw = math.atan2(w.cross(tw_to).dot(d2), w.dot(tw_to))
            q[s.foreArm] = Quaternion(d2, clamp(tw, -2.4, 2.4) * 0.5) @ q[s.foreArm]
        q[s.hand] = align(fing, pm, s.hand_inv)

    def locals_(self):
        """Local rotations (identity rest): parent^-1 * self."""
        out = []
        for i in range(self.n):
            j = PARENT[i]
            out.append(self.q[i].copy() if j < 0 else self.q[j].conjugated() @ self.q[i])
        return out
