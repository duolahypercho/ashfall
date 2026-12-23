# ENMA, demon beast, 2.35 m. A hunched predator: explosive bursts, the head leads like an animal's, the iron club
# leads every follow-through. (The top of this file, P() and the model tables, is shared with gozan.py.)
from kit import *
import math
from poses import SPIN, FL, FR, HL, HRH, HIPS, HR, SP, CH, HD, WR, LPOS, TWO
import rig
from rig import IDX, PARENT, LOCAL, V

# ---- posing in the model's own metres ---------------------------------------------------------------------------------
# The clip stores joint directions; the real models are far wider than the 1.80 m build the numbers are written for. P()
# takes hand places in metres of the model (+x its left, +y up, +z to the opponent, feet on 0) and finds the pose.
K_BODY = 1.3118                                              # model metres per body unit (hips)
_ARMS = dict(upperArmR=(-0.40, 1.73, -0.03), foreArmR=(-0.66, 1.705, -0.055), handR=(-0.935, 1.705, -0.055), weaponR=(-1.012, 1.665, -0.055), clavicleR=(-0.08, 1.76, 0.0))
_GARMS = dict(upperArmR=(-0.55, 2.05, -0.10), foreArmR=(-0.86, 2.035, -0.14), handR=(-1.11, 2.03, -0.15), weaponR=(-1.22, 1.96, -0.15), clavicleR=(-0.16, 2.02, -0.04))


def _model(arms, **o):
    m = dict(o, **arms)
    for n, v in arms.items(): m[n[:-1] + 'L'] = (-v[0], v[1], v[2])
    return {n: V(*v) for n, v in m.items()}


MODELS = dict(
    enma=_model(_ARMS, hips=(0, 1.22, 0), spine=(0, 1.38, 0), chest=(0, 1.55, -0.01), neck=(0, 1.86, 0), head=(0, 1.97, 0.05),
                thighR=(-0.165, 1.17, 0), shinR=(-0.248, 0.71, 0.005), footR=(-0.295, 0.19, -0.055), toeR=(-0.315, 0.065, 0.13),
                thighL=(0.165, 1.17, 0), shinL=(0.248, 0.71, 0.005), footL=(0.295, 0.19, -0.055), toeL=(0.315, 0.065, 0.13)),
    gozan=_model(_GARMS, hips=(0, 1.22, 0), spine=(0, 1.43, 0), chest=(0, 1.66, 0), neck=(0, 2.19, 0.155), head=(0, 2.27, 0.205),
                 thighR=(-0.29, 1.12, 0.02), shinR=(-0.40, 0.66, 0.03), footR=(-0.43, 0.24, -0.03), toeR=(-0.43, 0.08, 0.18),
                 thighL=(0.29, 1.12, 0.02), shinL=(0.40, 0.66, 0.03), footL=(0.43, 0.24, -0.03), toeL=(0.43, 0.08, 0.18)))
_solver = rig.Solver()


def fk(fid, a):
    """Joint places of the model in this pose, and the solver that holds the rotations."""
    s = _solver
    s.solve(a)
    m = MODELS[fid]
    p = {}
    hips = IDX['hips']
    rest = rig.REST[hips]
    p['hips'] = m['hips'] + (s.p[hips] - rest) * K_BODY
    for i, name in enumerate(rig.NAMES):
        if name not in m or name == 'hips': continue
        j = PARENT[i]
        while rig.NAMES[j] not in m: j = PARENT[j]
        p[name] = p[rig.NAMES[j]] + s.q[PARENT[i]] @ (m[name] - m[rig.NAMES[j]])
    return p, s


def reach(fid, a, side, target, what='hand'):
    """Move the hand of `side` until the wrist (or what='weapon': the grip) is at `target`."""
    o = HRH if side == 'R' else HL
    m = MODELS[fid]
    L = (m['foreArmR'] - m['upperArmR']).length + (m['handR'] - m['foreArmR']).length
    t = V(*target)
    p, _ = fk(fid, a)
    back = rig.euler_q(a[SPIN + 1], a[SPIN], a[SPIN + 2]).inverted()          # hands are keyed in the body's frame, before a turn
    d = back @ ((t - p['upperArm' + side]) / L)
    a[o], a[o + 1], a[o + 2] = d
    for _ in range(14):
        p, _ = fk(fid, a)
        e = back @ ((t - p[what + side]) / L)
        if e.length < 0.01: break
        d = V(a[o], a[o + 1], a[o + 2]) + e * 0.6
        if d.length > 1.08: d = d * (1.08 / d.length)
        a[o], a[o + 1], a[o + 2] = d
    return a


# capsules measured by the game from the two meshes: part -> (bone, a, b, radius), offsets from the joint in the T-pose
def _caps(**o): return {k: (v[0], V(*v[1]), V(*v[2]), v[3]) for k, v in o.items()}


def _pair(a, r, hand_b, ra, rh, foot, rf, shin_b, rs, thigh_b, rt):
    """Both sides of the limbs from the left side's numbers: (dx of the far end, radius ...)."""
    out = {}
    for s, g in (('L', 1), ('R', -1)):
        out['upperArm' + s] = ('upperArm' + s, (0, 0, 0), (g * a, 0, 0), ra[0 if s == 'L' else 1])
        out['foreArm' + s] = ('foreArm' + s, (0, 0, 0), (g * r, 0, 0.007), rh[0 if s == 'L' else 1])
        out['hand' + s] = ('hand' + s, (0, 0, 0), (g * hand_b[0], hand_b[1], hand_b[2]), rh[2 if s == 'L' else 3])
        out['foot' + s] = ('foot' + s, (0, 0, 0), (g * foot[0], foot[1], foot[2]), rf)
        out['shin' + s] = ('shin' + s, (0, 0, 0), (g * shin_b[0], shin_b[1], shin_b[2]), rs)
        out['thigh' + s] = ('thigh' + s, (0, 0, 0), (g * thigh_b[0], thigh_b[1], thigh_b[2]), rt)
    return out


CAPS = dict(
    enma=_caps(chest=('chest', (-0.017, 0.224, -0.09), (0.017, 0.224, -0.09), 0.256), spine=('spine', (0, 0.072, -0.022), (0, 0.072, -0.022), 0.231),
               hips=('hips', (-0.025, 0.092, 0.052), (0.025, 0.092, 0.052), 0.216), head=('head', (0.005, 0.179, -0.059), (0.005, 0.179, -0.059), 0.212),
               **_pair(0.262, 0.275, (0.114, -0.078, 0.015), (0.163, 0.116), (0.092, 0.085, 0.092, 0.096), (0.027, -0.169, 0.25), 0.115, (0.028, -0.524, -0.031), 0.149, (0.033, -0.466, 0.014), 0.225)),
    gozan=_caps(chest=('chest', (0, 0.329, -0.009), (0, 0.329, -0.009), 0.314), spine=('spine', (-0.108, 0.064, 0.025), (0.108, 0.064, 0.025), 0.258),
                hips=('hips', (-0.077, 0.052, 0.031), (0.077, 0.052, 0.031), 0.339), head=('head', (0.017, -0.154, 0.206), (0.017, -0.154, 0.206), 0.135),
                **_pair(0.313, 0.25, (0.173, -0.115, 0.025), (0.188, 0.188), (0.055, 0.055, 0.143, 0.143), (0.0, -0.216, 0.284), 0.164, (0.023, -0.424, -0.025), 0.205, (0.033, -0.472, 0.014), 0.228)))


def _closest(p1, q1, p2, q2):
    d1, d2, r = q1 - p1, q2 - p2, p1 - p2
    a, e, f = d1.dot(d1), d2.dot(d2), d2.dot(r)
    if a < 1e-9: s, t = 0.0, clamp01(f / e) if e > 1e-9 else 0.0
    else:
        c = d1.dot(r)
        if e < 1e-9: t, s = 0.0, clamp01(-c / a)
        else:
            b = d1.dot(d2)
            den = a * e - b * b
            s = clamp01((b * f - c * e) / den) if den > 1e-9 else 0.0
            t = (b * s + f) / e
            if t < 0: t, s = 0.0, clamp01(-c / a)
            elif t > 1: t, s = 1.0, clamp01((b - c) / a)
    return (p1 + d1 * s - p2 - d2 * t).length


def clamp01(x): return 0.0 if x < 0 else 1.0 if x > 1 else x


ARMED = dict(enma=(-0.45, 1.31, 0.07), gozan=(-0.56, 1.20, 0.14))


def overlaps(fid, a, armed=True, twist=112):
    """What the test would say about this pose: [(depth in metres, part, other)], plus joint complaints."""
    p, s = fk(fid, a)
    seg = {}
    for part, (bone, u, v, r) in CAPS[fid].items():
        q = s.q[IDX[bone]]
        seg[part] = (p[bone] + q @ u, p[bone] + q @ v, r, part)

    def cut(part, k): return (seg[part][0].lerp(seg[part][1], k),) + seg[part][1:]

    def worst(xs, os_):
        best = (-0.05, '', '')
        for x in xs:
            for o in os_:
                d = x[2] + o[2] - _closest(x[0], x[1], o[0], o[1])
                if d > best[0]: best = (d, x[3], o[3])
        return best

    torso = [seg[n] for n in ('hips', 'spine', 'chest', 'head')]
    arm = {i: [cut('foreArm' + i, 0.3), seg['hand' + i]] for i in 'LR'}
    out = [worst(arm['L'], torso), worst(arm['R'], torso), worst(arm['L'], arm['R']), worst(arm['L'], [seg['upperArmR']]), worst(arm['R'], [seg['upperArmL']])]
    ll, lr = [seg['shinL'], seg['footL']], [seg['shinR'], seg['footR']]
    out += [worst(ll, lr + [cut('thighR', 0.35)]), worst(lr, [cut('thighL', 0.35)]), worst(ll + lr, torso)]
    d = V(a[WR], a[WR + 1], a[WR + 2])
    if armed and d.length > 1e-3:
        d = (s.q[IDX['weaponR']] @ V(0, 0, 1)).normalized()
        butt, tip, rad = ARMED[fid]
        grip = p['weaponR']
        solid = torso + [cut('thighL', 0.2), cut('thighR', 0.2)]
        ws = [(grip + d * 0.16, grip + d * tip, rad, 'weapon')] + ([(grip - d * 0.16, grip + d * butt, rad, 'butt')] if butt < -0.2 else [])
        out.append(worst(ws, solid))
    bad = 0.0
    for side in 'LR':
        up, mid, end = IDX['upperArm' + side], IDX['foreArm' + side], IDX['hand' + side]
        lower = s.q[up].conjugated() @ (p['hand' + side] - p['foreArm' + side]).normalized()
        upper = s.q[up].conjugated() @ (p['foreArm' + side] - p['upperArm' + side]).normalized()
        if -lower.z > 0.2 and upper.angle(lower, 0) > 0.35: bad += -lower.z
        rel = s.q[mid].conjugated() @ s.q[end]
        axis = V(1 if side == 'L' else -1, 0, 0)
        tw = abs(math.degrees(2.0 * math.atan2(V(rel.x, rel.y, rel.z).dot(axis), rel.w)))
        if tw > 180: tw = 360 - tw
        if tw > twist: bad += (tw - twist) / 60.0
    return out, bad, p, s


VARS = [HRH, HRH + 1, HRH + 2, HRH + 3, HRH + 4, HRH + 5, HL, HL + 1, HL + 2, HL + 3, HL + 4, HL + 5, HRH + 6, HRH + 7, HRH + 8, HL + 6, HL + 7, HL + 8, WR, WR + 1, WR + 2, FR + 11, FL + 11]
LEGVARS = [FR, FR + 2, FL, FL + 2, FR + 8, FR + 9, FR + 10, FL + 8, FL + 9, FL + 10, HIPS + 1]


SLIDE = dict(enma=(-0.40, 0.30), gozan=(-0.50, 0.55))


def slide(fid, p, d):
    """Where on the shaft the second hand is: its own place, kept on the grip and a hand's width off the first."""
    lo, hi = SLIDE[fid]
    s = max(lo, min(hi, (p['weaponL'] - p['weaponR']).dot(d)))
    near = 0.23 if fid == 'enma' else 0.30
    if abs(s) < near: s = -near if s <= 0.05 else near
    return s


def fix(fid, a, grip=False, free=True, armed=True, init=None, fine=False, margin=None):
    """Move elbows, hands and the weapon as little as possible until nothing is inside anything.
    grip: the left hand belongs on the second grip. free: the left hand must stay clear of the shaft."""
    start = a
    g2 = 0.22 if fid == 'enma' else 0.30
    margin = margin or (0.018 if fid == 'enma' else 0.04)
    armed = armed and abs(a[WR]) + abs(a[WR + 1]) + abs(a[WR + 2]) > 1e-3 and a[WR + 3] > 0.5

    def cost(b):
        out, bad, p, s = overlaps(fid, b, armed, 85 if grip else 112)
        c = sum(max(0.0, o[0] + margin - 0.004) for o in out) * 30 + bad * 8
        for i in LEGVARS: c += (2.0 if i == HIPS + 1 else 0.6) * (b[i] - start[i]) ** 2
        if fid == 'gozan':          # the eyes stay visible: no hand between the face and the fight camera (at -x)
            for side in 'LR':
                h, e = p['hand' + side], p['head']
                if h.x < e.x:
                    near = math.hypot(h.y - e.y - 0.05, h.z - e.z - 0.2)
                    if near < 0.26: c += (0.26 - near) * 2.5
        for i in VARS:
            w = 0.25 if i in (HRH, HRH + 1, HRH + 2) else 0.12 if i in (HL, HL + 1, HL + 2) else 2.5 if i >= WR else 0.015
            c += w * (b[i] - start[i]) ** 2
        if armed:
            d = (s.q[IDX['weaponR']] @ V(0, 0, 1)).normalized()
            t = max(-1.1, min(1.1, (p['weaponL'] - p['weaponR']).dot(d)))
            off = (p['weaponL'] - p['weaponR'] - d * t).length
            for reach_along in ARMED[fid][:2]:          # ends below the floor get laid flat by the game, through the body
                c += max(0.0, 0.06 - (p['weaponR'] + d * reach_along).y) * 3
            if grip:
                at = slide(fid, p, d)
                e = (p['weaponL'] - (p['weaponR'] + d * at)).length
                c += 0.08 * (at + g2) ** 2
                c += 1.2 * e * e
                if off < 0.28 and e > 0.2: c += min(e - 0.2, 0.28 - off) * 2
            elif free and off < 0.30: c += (0.30 - off) * 4
        return c

    a = list(init or a)
    best = cost(a)
    if best < 0.05: return a
    legs = any(o[0] + margin > 0.0 for o in overlaps(fid, a, armed)[0][5:8])
    for step in ((0.2, 0.09, 0.04) if fine else (0.7, 0.4, 0.2, 0.09, 0.04)):
        for turn in range(3):
            moved = False
            for i in VARS + (LEGVARS if legs else []):
                if WR <= i < WR + 3 and not armed: continue
                for sgn in (1, -1):
                    b = list(a)
                    b[i] += sgn * step
                    k = cost(b)
                    if k < best - 2e-4:
                        a, best, moved = b, k, True
                        break
            if not moved or best < 0.05: break
    return a


# ---- time: one key per frame, so what was solved is what is baked ------------------------------------------------------
class Solved(str):
    """Marks a clip keyed frame by frame: the bake must not shift its body parts against each other."""


def _quiet_bake():
    import bake
    if getattr(bake, '_solved_patch', False): return
    plain = bake.key_times

    def key_times(c, group, short):
        if isinstance(c['keys'][0][3], Solved): return [k[0] * FPS for k in c['keys']]
        return plain(c, group, short)
    bake.key_times = key_times
    bake._solved_patch = True


def _sample(steps, i_of, t):
    """steps [(tick, pose, ease)]: the pose at tick t. 'io' keys are passed through smoothly, never overshooting."""
    n = len(steps)
    if t <= steps[0][0]: return list(steps[0][1])
    if t >= steps[-1][0]: return list(steps[-1][1])
    k = 1
    while steps[k][0] < t: k += 1
    t0, p0 = steps[k - 1][0], steps[k - 1][1]
    t1, p1 = steps[k][0], steps[k][1]
    ease = steps[k][2] if len(steps[k]) > 2 else 'io'
    u = (t - t0) / (t1 - t0)
    if ease in ('acc', 'in'): u = u * u
    elif ease == 'out': u = 1 - (1 - u) ** 2
    elif ease == 'snap': u = 1 - (1 - u) ** 4
    elif ease != 'lin':
        out = [0.0] * len(p0)
        h = t1 - t0
        def slope(j, i):
            if j <= 0 or j >= n - 1: return 0.0
            a = (steps[j][1][i] - steps[j - 1][1][i]) / (steps[j][0] - steps[j - 1][0])
            b = (steps[j + 1][1][i] - steps[j][1][i]) / (steps[j + 1][0] - steps[j][0])
            if a * b <= 0: return 0.0
            m = (steps[j + 1][1][i] - steps[j - 1][1][i]) / (steps[j + 1][0] - steps[j - 1][0])
            lim = 3 * min(abs(a), abs(b))
            return max(-lim, min(lim, m))
        u2, u3 = u * u, u * u * u
        for i in range(len(p0)):
            out[i] = (2 * u3 - 3 * u2 + 1) * p0[i] + (u3 - 2 * u2 + u) * h * slope(k - 1, i) + (-2 * u3 + 3 * u2) * p1[i] + (u3 - u2) * h * slope(k, i)
        return out
    return [p0[i] + (p1[i] - p0[i]) * u for i in range(len(p0))]


BODY = list(range(HIPS, HD))            # hips, pelvis, spine, chest
_solved = {}


def solve_frames(fid, steps, total, lead=0.0, hold_ends=False, plant=True):
    """Every frame of the move: the body a little ahead of the hands (lead, in ticks), then anything inside anything moved out."""
    g2 = 0.22 if fid == 'enma' else 0.30
    full = -g2 / K_BODY
    raw = []
    for f in range(total + 1):
        a = _sample(steps, None, f)
        if lead:
            fade = min(1.0, f / 3.0, (total - f) / 6.0)
            b = _sample(steps, None, f + lead * fade)
            for i in BODY: a[i] = b[i]
        for h in (HL, HRH):
            a[h + 10] = min(1.0, max(0.0, a[h + 10])); a[h + 11] = min(1.0, max(0.0, a[h + 11]))
        raw.append(a)
    grips = [r[LPOS] / full > 0.5 for r in raw]
    return solve_list(fid, raw, grips, (0, total) if hold_ends else (), plant=plant)


def sink(raw, loop):
    """The pelvis drop the bake would add for planted legs that cannot reach, added here first: the solve sees the true pose."""
    total = len(raw) - 1
    need = []
    for a in raw:
        _solver.solve(a)
        need.append(_solver.need)
    at = lambda v, i: v[i % total] if loop else v[min(total, max(0, i))]
    top = [max(at(need, f + j) for j in range(-5, 6)) for f in range(total + 1)]
    for f, a in enumerate(raw):
        a[HIPS + 1] -= sum(at(top, f + j) * (6 - abs(j)) for j in range(-5, 6)) / 36.0 / rig.HIPS_K


def solve_list(fid, raw, grips, ends=(), loop=False, free=True, plant=True):
    total = len(raw) - 1
    raw = [list(a) for a in raw]
    before = [a[HIPS + 1] for a in raw]
    if plant:
        sink(raw, loop)
        if ends:          # the first and last pose are the stance itself: no drop borrowed from the frames beside them
            total_ = len(raw) - 1
            for f, a in enumerate(raw):
                w = min(1.0, min(f, total_ - f) / 4.0)
                a[HIPS + 1] = before[f] + (a[HIPS + 1] - before[f]) * w
    if fid == 'gozan':          # stone head up and a little toward the fight camera, so the eyes are never buried
        for a in {id(a): a for a in raw}.values():
            a[HD] -= 14; a[HD + 1] -= 9
    delta = []
    prev = [0.0] * len(raw[0])
    for f, a in enumerate(raw):
        if f in ends: delta.append([0.0] * len(a)); prev = delta[-1]; continue
        warm = [a[i] + prev[i] * 0.7 for i in range(len(a))]
        out = fix(fid, a, grip=grips[f], free=free, init=warm, margin=0.06 if grips[f] and fid == 'enma' else None)
        prev = [out[i] - a[i] for i in range(len(a))]
        delta.append(prev)
    frames = []
    for f, a in enumerate(raw):
        if f in ends: frames.append(a); continue
        acc = [0.0] * len(a); tot = 0.0
        for j in range(-2, 3):
            k = (f + j) % total if loop else f + j
            if 0 <= k <= total:
                w = 3 - abs(j); tot += w
                for i in VARS + LEGVARS: acc[i] += delta[k][i] * w
        soft = [a[i] + acc[i] / tot for i in range(len(a))]
        frames.append(fix(fid, a, grip=grips[f], free=free, init=soft, fine=True, margin=0.06 if grips[f] and fid == 'enma' else None))
    if loop: frames[-1] = frames[0]
    return frames


# ---- a shared clip made clean for one model: the same choreography, frame by frame, with nothing inside anything ------
def source_clip(fid, name):
    import kit
    stance(fid)
    for k in ([fid, 'enma', ''] if fid == 'gozan' else [fid, '']):
        if name in kit._sets.get(k, {}): return kit._sets[k][name]
    raise KeyError(name)


def played(c, name):
    """The frames of a clip exactly as the bake would have timed them."""
    import bake
    rest = bake.REST_HIPS
    off = (rest[0], rest[1] / rig.HIPS_K, rest[2])
    sub = lambda p, sg=-1: [v + sg * (off[0] if i == HIPS else off[1] if i == HIPS + 1 else off[2] if i == HIPS + 2 else 0.0) for i, v in enumerate(p)]
    total = max(1, int(round(c['dur'] * FPS)))
    if c['keys']: d = dict(c, keys=[(k[0], sub(k[1]), k[2], k[3]) for k in c['keys']])
    else: d = dict(c, cyc=lambda u, f=c['cyc']: sub(f(u)))
    act, slot, cb = bake.control_action('src_' + name, d, total, name)
    by = {(fc.data_path, fc.array_index): fc for fc in cb.fcurves}
    curves = []
    for o in range(N):
        bone, prop_, index, k = bake.CHAN[o]
        path = 'pose.bones["%s"]%s' % (bone, prop_ if prop_.startswith('[') else '.' + prop_)
        curves.append((o, by[(path, index)]))
    return [sub(bake.sample_pose(curves, f), 1) for f in range(total + 1)]


CARRY = (0.12, 0.5, -0.86)


def resolved(fid, name, tweak=None, edit=None, from_=None, **over):
    """The clip `name` as the fighter has it today, solved for the model. tweak(pose) changes every frame first."""
    c = from_ or source_clip(fid, name)
    raw = played(c, fid + '_' + name)
    g2 = 0.22 if fid == 'enma' else 0.30
    grips = []
    for f, a in enumerate(raw):
        two = a[TWO] > 0.5 and fid == 'enma'
        if fid == 'enma':
            if a[WR + 3] < 0.5 or abs(a[WR]) + abs(a[WR + 1]) + abs(a[WR + 2]) < 1e-3: a[WR], a[WR + 1], a[WR + 2] = CARRY
            a[WR + 3] = 1
        else: a[WR + 3] = 0
        a[TWO] = 0.011
        a[LPOS] = -g2 / K_BODY if two else 0.0
        if tweak: tweak(a)
        if two:
            for _ in range(2):
                p, s = fk(fid, a)
                d = (s.q[IDX['weaponR']] @ V(0, 0, 1)).normalized()
                reach(fid, a, 'L', p['weaponR'] - d * g2, 'weapon')
        grips.append(two)
    frames = solve_list(fid, raw, grips, loop=c['loop'], plant=c['plant'])
    faces = [(int(round(k[0] * FPS)), k[3]) for k in (c['keys'] or []) if k[3]]
    out = dict(c)
    n = len(frames) - 1
    if c['loop']:                # a loop stays a function of time: locomotion.py samples gaits anywhere in their cycle
        speed = c['speed']

        def cyc(u):
            at = (u % 1.0) * n if speed else (u * FPS) % n
            i = int(at)
            return mix(frames[i], frames[min(n, i + 1)], at - i) if at - i > 1e-4 else list(frames[i])
        out.update(keys=None, cyc=cyc, dur=n / FPS, step=1)
    else:
        out.update(keys=dense(frames, faces), cyc=None, dur=n / FPS)
    out.update(over)
    return out


def dense(frames, faces):
    """Frame-by-frame keys for clip(); faces: [(tick, expression)]."""
    _quiet_bake()
    keys = []
    for f, p in enumerate(frames):
        face = None
        for t, e in faces:
            if f == t: face = e
        keys.append(K(f / FPS, p, 'lin', Solved(face or '')))
    return keys


def P(fid, base, R_=None, L_=None, grip=None, aim=None, lg=None, **kw):
    """pose(base, **kw), then: R_ / L_ = wrist places; grip = where the weapon is held (right hand); aim = a point the
    weapon's shaft (+) runs toward from the grip, lg = True: the left hand takes the second grip."""
    a = pose(base, **kw)
    if aim is not None and grip is not None:
        d = (V(*aim) - V(*grip)).normalized()
        a = pose(a, W=dict(d=[d.x, d.y, d.z]))
    for _ in range(2):
        if grip is not None: reach(fid, a, 'R', grip, 'weapon')
        if R_ is not None: reach(fid, a, 'R', R_)
    g2 = 0.22 if fid == 'enma' else 0.30
    if lg:
        best = None
        for off in ([lg] if lg is not True else [-g2, -(g2 + 0.14), 0.24]):          # butt grip first, else slid along the shaft
            b = list(a)
            for _ in range(3):
                p, s = fk(fid, b)
                d = (s.q[IDX['weaponR']] @ V(0, 0, 1)).normalized()
                reach(fid, b, 'L', p['weaponR'] + d * off, 'weapon')
            p, s = fk(fid, b)
            miss = (p['weaponL'] - p['weaponR'] - d * off).length + sum(max(0.0, o[0]) for o in overlaps(fid, b)[0]) + 0.1 * abs(off + g2)
            if best is None or miss < best[0]: best = (miss, b)
        a = best[1]
    if L_ is not None: reach(fid, a, 'L', L_)
    # two = 0.011: too little to drag the left hand to the small build's grip, enough to keep the bake from pushing the
    # arms about on the narrow mannequin (the places here are the model's)
    a = pose(a, W=dict(two=0.011, lpos=-g2 / K_BODY if lg else 0.0))
    return fix(fid, a, grip=bool(lg), free=L_ is None or not lg)


def where(fid, a):
    """For reading a pose while writing: places of head, hands and weapon ends."""
    p, s = fk(fid, a)
    d = V(a[WR], a[WR + 1], a[WR + 2]).normalized()
    f = lambda v: '(%.2f %.2f %.2f)' % (v.x, v.y, v.z)
    far, butt = (1.31, -0.45) if fid == 'enma' else (1.48, -0.56)
    return ' '.join('%s%s' % (n, f(p[n])) for n in ('hips', 'head', 'upperArmR', 'weaponR', 'upperArmL', 'handL', 'footR', 'footL')) + \
        ' far%s butt%s' % (f(p['weaponR'] + d * far), f(p['weaponR'] + d * butt))


def T(tick): return tick / 60.0


def beats(keys, t, hits=None, fid='enma', **o):
    """A part of an ultimate: keys in ticks (tick, pose[, ease, face]), exactly t ticks long, strikes on `hits`."""
    steps = [(k[0], k[1], k[2] if len(k) > 2 else 'io') for k in keys]
    if steps[-1][0] < t: steps.append((t, steps[-1][1], 'io'))
    if hits:
        a = min(4, t - hits)
        o['phases'] = (T(hits), T(a), T(max(0, t - hits - a)))
    o.setdefault('fade', 0.05); o.setdefault('look', 0.5)
    faces = [(k[0], k[3]) for k in keys if len(k) > 3]
    return clip(keys=dense(solve_frames(fid, steps, t, plant=o.get('plant', True)), faces), dur=T(t), **o)


def move(g, frames, steps, fid='enma', lead=2.0, **o):
    """A normal attack keyed by hand: frames = (startup, active, recovery) in ticks, steps = (tick, pose[, ease, face])."""
    S, A, R = frames
    st = [(0, g, 'io')] + [(k[0], k[1], k[2] if len(k) > 2 else 'io') for k in steps] + [(S + A + R, g, 'io')]
    faces = [(k[0], k[3]) for k in steps if len(k) > 3] + [(S + A + R, 'neutral')]
    o.setdefault('fade', 0.08); o.setdefault('look', 0.6); o.setdefault('expr', 'shout')
    return clip(keys=dense(solve_frames(fid, st, S + A + R, lead=lead, hold_ends=True, plant=o.get('plant', True)), faces), dur=T(S + A + R), phases=(T(S), T(A), T(R)), **o)


# ---- turning round ----------------------------------------------------------------------------------------------------
def turn(fid, g, total):
    """The rules flip the facing at once; the body comes round after it. The whole stance starts turned and is walked back
    by steps along arcs, so one leg never has to pass through the other."""
    def smooth(x):
        x = min(1.0, max(0.0, x))
        return x * x * (3 - 2 * x)
    steps = []
    for f in range(0, total + 1, 2):
        x = f / total
        p = list(g)
        k = 1.0 - smooth(x / 0.7)
        k_up = 1.0 - smooth((x - 0.1) / 0.8)
        p[HR] += 55 * k; p[SP] += 8 * k_up; p[CH] += 12 * k_up; p[HD] -= 20 * k          # hips first, eyes first
        p[HIPS + 1] -= 0.06 * math.sin(math.pi * x)
        for n, o in enumerate((FL, FR)):
            start = 0.0 if n else 0.22
            left = 1.0 - smooth((x - start) / 0.6)
            angle = math.radians(55 * left)
            fx, fz = g[o], g[o + 2]
            p[o] = fx * math.cos(angle) + fz * math.sin(angle)
            p[o + 2] = fz * math.cos(angle) - fx * math.sin(angle)
            p[o + 3] += 55 * left
            u = min(1.0, max(0.0, (x - start) / 0.6))
            p[o + 1] += 0.07 * math.sin(math.pi * u)
        steps.append((f, p, 'lin'))
    if steps[-1][0] < total: steps.append((total, list(g), 'lin'))
    return clip(keys=dense(solve_frames(fid, steps, total), [(0, 'neutral')]), dur=T(total), then='idle', fade=0.1, look=0.8)


# ---- ENMA -------------------------------------------------------------------------------------------------------------
def moves():
    g = fix('enma', pose(stance('enma'), W=dict(two=0.011, lpos=0.0)))
    Q = lambda base=None, **kw: P('enma', g if base is None else base, **kw)
    c = {}
    CLAW = dict(c=[0.2, 0.7], spread=1)
    FIST = dict(c=[0.85, 0.9], spread=0)

    # J: a one-handed thrust. The whole club runs out past the front foot, the free claw thrown back
    load = Q(hips=[-0.03, 0.71, -0.14], hr=[-30, 8, 0], sp=[-10, 6, 0], ch=[-12, 4, 0], hd=[0, 8, 0], grip=(-0.74, 1.42, -0.22), aim=(-0.66, 1.6, 1.1),
             L=dict(CLAW), L_=(0.30, 1.55, 0.66))
    poke = Q(hips=[0.0, 0.66, 0.30], hr=[20, 18, 0], sp=[6, 12, 0], ch=[10, 8, 0], hd=[0, 8, 0], grip=(-0.30, 1.34, 1.14), aim=(-0.16, 1.32, 2.6),
             L=dict(CLAW), L_=(0.80, 1.20, -0.40), fr=dict(p=[-0.28, 0, 0.90], pitch=0), fl=dict(p=[0.33, 0, -0.40], pitch=38, yaw=40))
    c['jab'] = move(g, (7, 3, 11), [(3, load, 'io', 'angry'), (7, poke, 'acc'), (10, Q(poke, hips=[0.0, 0.66, 0.325], grip=(-0.30, 1.33, 1.18), aim=(-0.16, 1.30, 2.6)), 'out'),
                                    (15, mix(poke, g, 0.55), 'io', 'angry')], limb='weapon')

    # J J: a claw swipe with the whole back behind it, the mane whipping after the hand
    wind = Q(hips=[0.02, 0.76, -0.10], hr=[30, 0, -4], sp=[12, -8, -4], ch=[16, -10, -4], hd=[-12, 0, -8], grip=(-0.62, 1.15, 0.35), aim=(-1.1, 0.5, 1.6),
             L=dict(e=[1, 0.2, -0.2], palm=[0, -0.2, 1], c=0.1, spread=1), L_=(0.80, 2.35, -0.30))
    over_ = Q(hips=[0.0, 0.80, 0.10], hr=[-10, 2, 0], sp=[-6, 0, 0], ch=[-8, 0, 0], hd=[0, 4, 0], grip=(-0.74, 1.10, -0.10), aim=(-1.1, 0.4, -1.3),
              L=dict(e=[1, 0.4, -0.3], palm=[0, -1, 0.3], c=0.15, spread=1), L_=(0.45, 2.35, 0.55))
    slap = Q(hips=[0.04, 0.77, 0.17], hr=[-30, 20, 4], sp=[-14, 16, 0], ch=[-18, 12, 4], hd=[4, 16, 8], grip=(-0.78, 1.15, -0.42), aim=(-1.2, 0.6, -1.5),
             L=dict(e=[1, 0.2, 0], palm=[-0.3, -1, 0.2], c=0.15, spread=1), L_=(0.06, 1.55, 1.85), fr=dict(p=[-0.36, 0, 0.76], pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.33, 0, -0.38], pitch=36, yaw=34))
    past = Q(slap, hips=[0.02, 0.72, 0.24], hr=[-40, 28, 6], ch=[-26, 18, 8], hd=[8, 26, 14], L_=(-0.70, 0.90, 1.55))
    for a_ in (slap, past):          # arm dead straight at the hit on any body, the narrow mannequin too
        d_ = V(a_[HL], a_[HL + 1], a_[HL + 2])
        a_[HL], a_[HL + 1], a_[HL + 2] = d_ * (1.12 / d_.length)
    c['cross'] = move(g, (9, 4, 15), [(4, wind, 'io', 'angry'), (7, over_, 'in'), (9, slap, 'lin'), (13, past, 'out'), (20, mix(past, g, 0.55), 'io', 'angry')], limb='handL')

    # close J: a low poke of the club under their guard, from a deep crouch
    coil = Q(hips=[-0.02, 0.52, -0.12], hr=[-28, 24, 0], sp=[-8, 18, 0], ch=[-10, 10, 0], hd=[0, 10, 0], grip=(-0.76, 0.80, -0.20), aim=(-0.66, 0.66, 1.2),
             L_=(0.42, 0.95, 0.66), fr=dict(p=[-0.32, 0, 0.56]), fl=dict(p=[0.35, 0, -0.38], pitch=16))
    dig = Q(hips=[0.0, 0.47, 0.02], hr=[20, 30, 0], sp=[6, 16, 0], ch=[10, 8, 0], hd=[0, 2, 0], grip=(-0.52, 0.80, 1.02), aim=(-0.36, 0.52, 2.45),
            L_=(0.85, 0.80, -0.20), fr=dict(p=[-0.34, 0, 0.86], pitch=0), fl=dict(p=[0.36, 0, -0.42], pitch=44, yaw=40))
    c['jabC'] = move(g, (7, 3, 11), [(3, coil, 'io', 'angry'), (7, dig, 'acc'), (10, Q(dig, hips=[0.0, 0.47, 0.045], grip=(-0.52, 0.80, 1.06), aim=(-0.36, 0.52, 2.45)), 'out'),
                                     (15, mix(dig, g, 0.55), 'io', 'angry')], limb='body', expr='angry')

    # close J J: horns and knee rising together out of the crouch
    dive = Q(hips=[0.02, 0.60, -0.08], hr=[0, 34, 0], sp=[0, 24, 0], ch=[0, 16, 0], hd=[0, 34, 0], grip=(-0.76, 0.90, -0.30), aim=(-1.1, 0.7, -1.6),
             L_=(0.70, 0.90, -0.20), fr=dict(p=[-0.30, 0, 0.36]), fl=dict(p=[0.34, 0, -0.34], pitch=20))
    gore = Q(hips=[0.06, 0.86, 0.11], hr=[0, 10, 0], sp=[0, 6, 0], ch=[0, 2, 0], hd=[0, -30, 0], grip=(-0.86, 1.05, -0.50), aim=(-1.3, 0.5, -1.6),
             L_=(0.86, 1.15, -0.45), fr=dict(k=[-0.04, -0.34, 0.70], pitch=55, knee=[0, 0.4, 1]), fl=dict(p=[0.28, 0, -0.04], pitch=26, yaw=34))
    c['crossC'] = move(g, (9, 4, 15), [(5, dive, 'io', 'angry'), (9, gore, 'acc'), (13, Q(gore, hips=[0.06, 0.89, 0.14], hd=[0, -42, 0]), 'out'),
                                       (20, Q(mix(gore, g, 0.6), fr=dict(p=[-0.28, 0.04, 0.55], pitch=6, w=0)), 'io', 'angry')], limb='footR')

    # K: the hip turns right over and the whole leg comes round, far out of the rags
    cock = Q(hips=[0.08, 0.82, -0.04], hr=[14, -4, -8], sp=[4, 0, -4], ch=[0, 4, -4], grip=(-0.84, 1.45, -0.15), aim=(-1.4, 2.2, -0.9), L_=(0.60, 1.75, 0.40),
             fr=dict(k=[-0.34, -0.30, 0.16], pitch=40, knee=[-0.6, 0.6, 0.7]), fl=dict(p=[0.26, 0, -0.14], yaw=56, pitch=10))
    whip = Q(hips=[0.12, 0.85, -0.14], hr=[58, -8, -24], sp=[2, -6, -10], ch=[-16, -4, -8], hd=[0, 12, 4], grip=(-0.86, 1.55, -0.50), aim=(-1.4, 1.2, -1.7),
             L_=(0.95, 1.85, 0.30), fr=dict(k=[0.02, -0.24, 1.02], pitch=55, yaw=50, knee=[-0.2, 1, 0.1]), fl=dict(p=[0.26, 0, -0.02], yaw=96, pitch=12))
    swung = Q(whip, hips=[0.13, 0.84, -0.12], hr=[72, -6, -22], fr=dict(k=[0.30, -0.16, 0.90], pitch=55, yaw=70, knee=[-0.2, 1, 0.1]))
    down_ = Q(hips=[0, 0.68, 0.22], hr=[20, 14, 0], sp=[4, 10, 0], ch=[0, 8, 0], grip=(-0.75, 1.15, -0.10), aim=(-1.0, 1.5, -1.2), L_=(0.45, 1.2, 0.55),
              fr=dict(p=[-0.28, 0, 0.84], pitch=0), fl=dict(p=[0.30, 0, -0.26], pitch=20, yaw=60))
    c['roundhouse'] = move(g, (13, 5, 19), [(8, cock, 'io', 'angry'), (13, whip, 'acc'), (18, swung, 'out'), (26, down_, 'io', 'angry')], limb='footR')

    # forward+K: the leg goes up straight and comes down like an axe, heel first
    lift_leg = Q(hips=[0.10, 0.84, 0.0], hr=[-4, -18, 4], sp=[0, -8, 0], ch=[0, -6, -4], hd=[0, 14, 0], grip=(-0.90, 1.45, -0.45), aim=(-1.5, 0.9, -1.5),
                 L_=(0.92, 1.70, -0.20), fr=dict(k=[-0.08, 0.24, 0.93], pitch=-10, knee=[-0.1, 1, -0.3]), fl=dict(p=[0.26, 0, -0.08], yaw=50, pitch=0))
    chop_leg = Q(hips=[0.02, 0.68, 0.30], hr=[6, 8, 0], sp=[2, 14, 0], ch=[2, 12, 0], hd=[0, 14, 0], grip=(-0.90, 1.15, -0.35), aim=(-1.4, 0.7, -1.4),
                 L_=(0.88, 1.20, -0.30), fr=dict(k=[-0.02, -0.56, 0.82], pitch=-16, knee=[0, 1, 0.4]), fl=dict(p=[0.33, 0, -0.30], pitch=36, yaw=44))
    planted_ = Q(chop_leg, hips=[0.0, 0.60, 0.28], sp=[2, 20, 0], fr=dict(p=[-0.30, 0, 0.98], pitch=0, w=0))
    c['axekick'] = move(g, (21, 5, 19), [(8, Q(hips=[0.10, 0.76, -0.06], grip=(-0.86, 1.50, -0.20), aim=(-1.4, 2.2, -0.8), L_=(0.75, 1.75, 0.3), fr=dict(k=[-0.10, -0.40, 0.42], knee=[-0.1, 0.6, 1])), 'io', 'angry'),
                                         (15, lift_leg, 'io', 'shout'), (17, Q(lift_leg, hips=[0.10, 0.85, 0.04]), 'io'), (21, chop_leg, 'acc'),
                                         (25, planted_, 'out'), (33, mix(planted_, g, 0.45), 'io', 'angry')], limb='footR')

    # L: the two-handed swing from the floor, up through the opponent and over the left shoulder
    drag = Q(hips=[-0.06, 0.62, -0.10], hr=[-44, 16, -6], sp=[-12, 14, -4], ch=[-14, 8, -4], hd=[0, 14, 0], grip=(-0.62, 0.92, -0.05),
             aim=(-1.05, 0.22, -1.1), lg=True, L=dict(c=[0.85, 0.9]), fr=dict(p=[-0.30, 0, 0.50]), fl=dict(p=[0.34, 0, -0.38], pitch=8))
    deep = Q(drag, hips=[-0.08, 0.59, -0.12], hr=[-48, 17, -6], ch=[-14, 8, -4], grip=(-0.66, 0.95, -0.12), aim=(-0.95, 0.20, -1.3), lg=True)
    drive = Q(hips=[0.0, 0.62, 0.08], hr=[-12, 18, 0], sp=[-4, 12, 0], ch=[-6, 8, 0], hd=[0, 14, 0], grip=(-0.50, 0.98, 0.42), aim=(-1.1, 0.25, 1.0), lg=True,
              fr=dict(p=[-0.30, 0, 0.72], pitch=0), fl=dict(p=[0.34, 0, -0.38], pitch=22))
    hit = Q(hips=[0.02, 0.76, 0.22], hr=[20, 0, 2], sp=[8, -4, 0], ch=[10, -6, 0], hd=[0, 8, 0], grip=(-0.34, 1.34, 0.82), aim=(-0.2, 1.75, 2.2), lg=True,
            fr=dict(p=[-0.30, 0, 0.74], pitch=0), fl=dict(p=[0.34, 0, -0.36], pitch=38, yaw=30))
    over = Q(hips=[0.06, 0.82, 0.20], hr=[30, -10, 5], sp=[11, -10, 3], ch=[15, -12, 4], hd=[-4, 4, -4], grip=(-0.04, 1.98, 0.66), aim=(0.9, 2.45, -0.15), lg=True,
             fr=dict(p=[-0.30, 0, 0.74], pitch=8), fl=dict(p=[0.34, 0, -0.34], pitch=48, yaw=20))
    hang = Q(over, hips=[0.07, 0.78, 0.20], hr=[32, -2, 5], grip=(0.05, 1.84, 0.62), aim=(1.2, 2.05, -0.2), lg=True)
    down = Q(hips=[0.02, 0.73, 0.08], hr=[6, 10, 0], sp=[0, 9, 0], ch=[0, 9, 0], grip=(-0.25, 1.40, 0.45), aim=(-0.5, 2.6, 0.0), lg=True)
    rise_ = Q(hit, hips=[0.04, 0.80, 0.21], hr=[28, -5, 4], sp=[11, -7, 2], ch=[15, -9, 3], grip=(-0.12, 1.82, 0.80), aim=(0.25, 2.75, 1.45), lg=True)
    c['heavy'] = move(g, (18, 5, 22), [(8, drag, 'io', 'angry'), (12, deep, 'io'), (15, drive, 'in'), (18, hit, 'lin'), (20, rise_, 'lin'), (23, over, 'out'),
                                       (29, hang, 'io', 'angry'), (37, down, 'io', 'angry')], limb='weapon', look=0.4)

    # S+L: the golf swing. Side on, the head of the club laid behind, scraped through the dirt and ripped to the sky
    address = Q(hips=[0.0, 0.66, -0.02], hr=[-52, 20, 0], sp=[-8, 16, 0], ch=[-6, 10, 0], hd=[-6, 24, 0], grip=(-0.45, 1.05, 0.30), aim=(-0.5, 0.1, 1.2), lg=True,
                L=dict(c=[0.85, 0.9]), fr=dict(p=[-0.30, 0, 0.56]), fl=dict(p=[0.34, 0, -0.34]))
    cock = Q(hips=[-0.05, 0.64, -0.08], hr=[-56, 18, -5], sp=[-14, 10, -3], ch=[-16, 4, -3], hd=[4, 18, 0], grip=(-0.72, 1.45, -0.28), aim=(-0.9, 2.2, -1.4), lg=True)
    scrape = Q(hips=[0.0, 0.58, 0.08], hr=[-24, 24, 0], sp=[-8, 18, 0], ch=[-8, 10, 0], hd=[0, 20, 0], grip=(-0.42, 0.92, 0.36), aim=(-0.62, 0.10, 1.35), lg=True,
               fr=dict(p=[-0.30, 0, 0.66], pitch=0), fl=dict(p=[0.34, 0, -0.36], pitch=18))
    rip = Q(hips=[0.04, 0.82, 0.20], hr=[22, -10, 2], sp=[8, -10, 0], ch=[10, -14, 0], hd=[0, -8, 0], grip=(-0.18, 1.90, 0.70), aim=(-0.15, 3.0, 1.23), lg=True,
            fr=dict(p=[-0.30, 0, 0.68], pitch=14), fl=dict(p=[0.34, 0, -0.32], pitch=50, yaw=26))
    sky = Q(hips=[0.06, 0.90, 0.20], hr=[40, -14, 6], sp=[14, -14, 4], ch=[18, -16, 4], hd=[-8, -12, 0], grip=(0.0, 2.20, 0.48), aim=(0.75, 2.9, -0.6), lg=True,
            fr=dict(p=[-0.30, 0, 0.68], pitch=26), fl=dict(p=[0.34, 0, -0.30], pitch=56, yaw=16))
    sink = Q(hips=[0.03, 0.70, 0.10], hr=[20, 8, 0], sp=[4, 6, 0], ch=[6, 6, 0], grip=(-0.20, 1.50, 0.55), aim=(-0.2, 2.7, 0.1), lg=True)
    lift_ = Q(rip, hips=[0.02, 0.68, 0.14], hr=[0, 8, 0], sp=[0, 4, 0], ch=[0, -2, 0], grip=(-0.46, 1.30, 0.76), aim=(-0.55, 1.15, 2.1), lg=True)
    c['uppercut'] = move(g, (12, 5, 26), [(4, cock, 'io', 'angry'), (8, scrape, 'in'), (10, lift_, 'lin'), (12, rip, 'lin'), (17, sky, 'out'), (24, pose(sky, hips=[0.06, 0.875, 0.2]), 'io', 'angry'),
                                          (33, sink, 'io', 'angry')], limb='weapon', look=0.3)

    # S+K: the low club drag. One hand, the iron head ploughing a half circle at the shins
    back = Q(hips=[-0.02, 0.54, -0.10], hr=[-40, 20, 0], sp=[-12, 18, 0], ch=[-16, 10, 0], hd=[0, 8, 0], grip=(-0.72, 0.72, -0.20), aim=(-1.9, 0.20, -0.7),
             L_=(0.45, 0.95, 0.60), fr=dict(p=[-0.34, 0, 0.55]), fl=dict(p=[0.36, 0, -0.38], pitch=20))
    plough = Q(hips=[0.0, 0.46, 0.10], hr=[12, 30, 0], sp=[-6, 20, 0], ch=[-8, 10, 0], hd=[0, 8, 0], grip=(-0.36, 0.62, 0.98), aim=(-0.2, 0.12, 2.4),
               L_=(0.82, 0.85, -0.05), fr=dict(p=[-0.40, 0, 0.66], yaw=-22, pitch=0), fl=dict(p=[0.36, 0, -0.40], pitch=34))
    swept = Q(plough, hr=[40, 28, 0], ch=[14, 10, 0], grip=(-0.05, 0.72, 0.98), aim=(1.1, 0.16, 1.9), L_=(0.90, 0.9, -0.30))
    carry = Q(hips=[0.02, 0.56, 0.04], hr=[34, 20, 0], sp=[4, 14, 0], ch=[10, 8, 0], grip=(0.14, 0.92, 0.62), aim=(1.5, 0.45, 0.45), L_=(0.82, 0.95, 0.0))
    c['sweep'] = move(g, (14, 4, 24), [(8, back, 'io', 'angry'), (12, pose(back, hips=[-0.04, 0.52, -0.11]), 'io'), (14, plough, 'acc'), (16, Q(plough, hr=[26, 30, 0], grip=(-0.36, 0.74, 1.20), aim=(0.3, 0.14, 2.55)), 'lin'), (18, swept, 'out'),
                                       (25, carry, 'io', 'angry'), (33, Q(mix(carry, g, 0.55), grip=(-0.45, 1.05, 0.50), aim=(-0.3, 1.6, -0.3)), 'io')], limb='weapon', look=0.5)

    # ---- in the air ----
    air = Q(hips=[0, 0.90, 0.0], hr=[-14, 10, 0], sp=[-4, 6, 0], ch=[-6, 6, 0], grip=(-0.66, 1.55, 0.15), W=dict(d=[-0.2, 0.7, -0.7]), L_=(0.50, 1.65, 0.45),
            fr=dict(k=[-0.10, -0.55, 0.30], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.66, -0.22], pitch=50, knee=[0, 0, 1]))

    def air_move(frames, steps, **o):
        o.setdefault('plant', False)
        S, A, R = frames
        out = move(air, frames, steps, **o)
        return out

    # air J: a short one-handed swat, down and across
    lift = Q(air, hr=[-28, 2, 0], ch=[-12, -6, 0], grip=(-0.62, 2.20, 0.0), aim=(-0.8, 3.0, -0.8), L_=(0.45, 1.55, 0.65))
    swat = Q(air, hips=[0, 0.80, 0.04], hr=[12, 30, 0], sp=[6, 16, 0], ch=[8, 14, 0], grip=(-0.12, 0.42, 0.66), aim=(-0.02, 0.05, 1.45), L_=(0.70, 1.55, 0.0))
    c['airPunch'] = air_move((7, 5, 12), [(3, lift, 'io', 'angry'), (7, swat, 'acc'), (12, Q(swat, grip=(-0.04, 0.40, 0.60), aim=(0.3, 0.02, 1.35)), 'out'),
                                          (17, mix(swat, air, 0.55), 'io', 'angry')], limb='handR', look=0.4)

    # air K: the talons, a stamping heel forward and down
    fold = Q(air, hips=[0, 0.90, -0.04], hr=[-6, -6, 0], grip=(-0.75, 1.70, -0.1), L_=(0.70, 1.80, 0.2), fr=dict(k=[-0.08, -0.26, 0.34], knee=[0, 0.4, 1]),
             fl=dict(k=[0.14, -0.44, 0.04]))
    talon = Q(air, hips=[0, 0.92, 0.08], hr=[14, -26, 0], sp=[4, -4, 0], ch=[6, 6, 0], hd=[0, 16, 0], grip=(-0.85, 1.55, -0.45), aim=(-1.6, 1.9, -1.3), L_=(0.82, 1.75, -0.1),
              fr=dict(k=[-0.02, -0.46, 0.86], pitch=-12, knee=[0, 0.4, 1]), fl=dict(k=[0.16, -0.50, -0.38], pitch=60))
    c['airKick'] = air_move((10, 5, 14), [(6, fold, 'io', 'angry'), (10, talon, 'acc'), (15, pose(talon, hips=[0, 0.92, 0.11]), 'out'),
                                          (21, mix(talon, air, 0.6), 'io', 'angry')], limb='footR', look=0.4)

    # air L: the club dropped with the whole weight, both hands, the body folding after it
    hoist = Q(air, hips=[0, 0.92, -0.10], hr=[-18, -14, 0], sp=[-4, -14, 0], ch=[-6, -14, 0], hd=[0, 6, 0], grip=(-0.30, 2.42, -0.05), aim=(-0.35, 2.9, -1.2), lg=True,
              L=dict(c=[0.85, 0.9]), fr=dict(k=[-0.10, -0.38, 0.14], pitch=50), fl=dict(k=[0.14, -0.40, -0.24], pitch=60))
    dive = Q(air, hips=[0, 0.81, 0.14], hr=[8, 28, 0], sp=[4, 20, 0], ch=[4, 16, 0], hd=[0, 12, 0], grip=(0.04, 0.90, 0.80), aim=(0.02, 0.25, 1.95), lg=True,
             fr=dict(k=[-0.12, -0.62, 0.20], pitch=30), fl=dict(k=[0.16, -0.56, -0.46], pitch=60))
    c['airSpike'] = air_move((14, 5, 20), [(8, hoist, 'io', 'angry'), (10, pose(hoist, hips=[0, 0.94, -0.11]), 'io'), (12, Q(dive, hips=[0, 0.90, 0.02], hr=[-4, 10, 0], sp=[0, 6, 0], ch=[0, 2, 0], grip=(-0.42, 2.10, 0.62), aim=(-0.45, 2.5, 2.0), lg=True), 'in'), (14, dive, 'lin'),
                                           (19, Q(dive, hips=[0, 0.84, 0.15], grip=(-0.10, 0.94, 0.78), aim=(-0.08, 0.10, 1.8), lg=True), 'out'),
                                           (27, Q(mix(dive, air, 0.5), grip=(-0.35, 1.40, 0.55), aim=(-0.4, 2.4, 0.2), lg=True), 'io', 'angry')], limb='weapon', look=0.3)

    # the throw: the game holds them 1.25 m ahead (chest, leaning back). He lunges in, claw in the collar, horns, club butt
    near_ = dict(fr=dict(p=[-0.30, 0, 0.62], pitch=0, knee=[-0.2, 0, 0]), fl=dict(p=[0.34, 0, -0.14], pitch=30, yaw=36))
    reach_ = Q(**near_, hips=[0, 0.86, 0.24], hr=[-38, 6, 0], sp=[-10, 6, 0], ch=[-18, 2, 0], hd=[0, 2, 0], grip=(-0.82, 1.15, 0.05), aim=(-1.25, 0.6, -1.2),
               L=dict(c=[0.05, 0.2], spread=1, palm=[-0.5, -0.2, 0.7], e=[1, -0.3, 0]), L_=(0.14, 1.46, 1.08))
    grab = Q(reach_, L=dict(c=[0.8, 0.9], spread=0.2), L_=(0.14, 1.42, 1.03))
    yank = Q(grab, hips=[0, 0.89, 0.12], hr=[-20, -4, 0], sp=[-6, -10, 0], ch=[-10, -12, 0], hd=[0, -28, 0], L_=(0.14, 1.46, 0.96))
    horns = Q(grab, hips=[0, 0.86, 0.34], hr=[-22, 14, 0], sp=[-4, 14, 0], ch=[-10, 8, 0], hd=[0, 24, 0], L_=(0.36, 1.42, 0.98))
    cock = Q(hips=[-0.02, 0.70, -0.02], hr=[-36, 16, 0], sp=[-12, 10, 0], ch=[-12, 6, 0], hd=[0, -6, 0], grip=(-0.78, 1.00, 0.0), aim=(-0.9, 0.5, 1.4),
             L=dict(c=[0.8, 0.9]), L_=(0.30, 1.35, 1.00), **near_)
    launch_ = Q(hips=[0.02, 0.88, 0.22], hr=[26, -6, 0], sp=[8, -8, 0], ch=[12, -10, 0], hd=[0, -10, 0], grip=(-0.50, 1.35, 0.85), aim=(-0.5, 2.3, 1.8),
                L=dict(c=[0.2, 0.6], spread=1), L_=(0.88, 1.40, 0.0), fr=dict(p=[-0.28, 0, 0.66], pitch=8), fl=dict(p=[0.34, 0, -0.18], pitch=40, yaw=24))
    steps = [(0, g), (6, reach_, 'acc'), (8, grab, 'out'), (13, yank, 'io'), (17, horns, 'acc'), (21, cock, 'io'), (26, launch_, 'acc'),
             (31, Q(launch_, hips=[0.02, 0.90, 0.22], grip=(-0.50, 1.80, 0.60), aim=(-0.4, 3.0, 0.9)), 'out'), (37, mix(launch_, g, 0.6), 'io'), (42, g, 'io')]
    st = [(k[0], k[1], k[2] if len(k) > 2 else 'io') for k in steps]
    c['throw'] = clip(keys=dense(solve_frames('enma', st, 42, hold_ends=True), [(0, 'angry'), (13, 'shout'), (31, 'smirk'), (42, 'neutral')]), dur=T(42),
                      phases=(T(6), T(2), T(34)), limb='handR', fade=0.06, look=0.4)

    c.update(ultimate(g, Q))
    for name in ('sidestep', 'sig1', 'sig2', 'flurry', 'finisher', 'ultCharge', 'getup', 'land', 'dualLock', 'dualCharge', 'run', 'hitHigh', 'hitLow',
                 'fireball', 'ultSlam', 'beamFire', 'teleport', 'intro', 'powerup'):
        aside = None
        if name in ('finisher', 'ultSlam'):          # the buried club runs out to the side of the trunk, not back into it
            def aside(a):
                if a[WR + 2] < 0: a[WR] -= 0.7
        c[name] = resolved('enma', name, tweak=aside)
    c['turn'] = turn('enma', g, 32)
    return c


# ---- JIGOKU -----------------------------------------------------------------------------------------------------------
def ultimate(g, Q):
    c = {}
    CLAW = dict(c=[0.15, 0.5], spread=1)
    GRAB = dict(c=[0.6, 0.75], spread=0.6, palm=[-0.6, -0.2, 0.6], e=[1, -0.3, 0], flex=0)
    # entry: a low bounding charge, the club trailing, the claw opening, then shut on the throat
    low = Q(hips=[0, 0.62, -0.02], hr=[-10, 30, 0], sp=[-4, 14, 0], ch=[-6, 8, 0], hd=[0, 8, 0], grip=(-0.75, 0.95, -0.35), aim=(-1.1, 0.5, -1.6),
            L=CLAW, L_=(0.55, 1.15, 0.45), fr=dict(p=[-0.28, 0, 0.62], pitch=0), fl=dict(p=[0.30, 0.10, -0.55], pitch=55))
    pounce = Q(hips=[0, 0.66, 0.16], hr=[-26, 24, 0], sp=[-10, 12, 0], ch=[-12, 8, 0], hd=[0, 12, 0], grip=(-0.80, 1.00, -0.45), aim=(-1.2, 0.55, -1.7),
               L=CLAW, L_=(0.70, 1.55, 0.25), fr=dict(p=[-0.28, 0.08, 0.42], pitch=25), fl=dict(p=[0.32, 0, -0.42], pitch=48, yaw=30))
    grab = Q(hips=[0, 0.70, 0.18], hr=[-24, 14, 0], sp=[-8, 8, 0], ch=[-16, 2, 0], hd=[0, 8, 0], grip=(-0.82, 1.10, -0.35), aim=(-1.25, 0.6, -1.6),
             L=GRAB, L_=(0.08, 1.46, 0.76), fr=dict(p=[-0.30, 0, 0.74], pitch=0), fl=dict(p=[0.33, 0, -0.38], pitch=34, yaw=40))
    c['ultIn'] = beats([(0, g), (5, low, 'io', 'angry'), (10, pounce, 'io', 'shout'), (14, grab, 'acc', 'shout')], 14, hits=14, limb='handL', plant=True)

    # the lift and the two headbutts, then the laugh
    lunge = dict(fr=dict(p=[-0.30, 0, 0.82], pitch=0, knee=[-0.2, 0, 0]), fl=dict(p=[0.34, 0, 0.10], pitch=30, yaw=36))
    hoist = Q(grab, **lunge, hips=[0, 0.90, 0.40], hr=[-26, 2, 0], sp=[-10, 0, 0], ch=[-16, -2, 0], hd=[0, -6, 0], L_=(0.08, 1.80, 1.14), grip=(-0.82, 1.15, 0.0))
    back1 = Q(hoist, hips=[0, 0.90, 0.30], hr=[-22, -6, 0], sp=[-8, -10, 0], ch=[-12, -10, 0], hd=[0, -26, 0], L_=(0.10, 1.78, 1.08))
    butt1 = Q(hoist, hips=[0, 0.90, 0.60], hr=[-12, 12, 0], sp=[-4, 12, 0], ch=[-8, 8, 0], hd=[0, 2, 0], L=dict(e=[1, -0.3, 0]), L_=(0.34, 1.68, 0.98), grip=(-0.90, 1.10, 0.0))
    off1 = Q(hoist, hips=[0, 0.90, 0.42], hr=[-18, 2, 0], sp=[-6, 0, 0], ch=[-10, -2, 0], hd=[14, -2, 10], L_=(0.10, 1.80, 1.12))
    back2 = Q(back1, hips=[0, 0.91, 0.24], sp=[-8, -16, 0], ch=[-10, -14, 0], hd=[-8, -34, 0])
    butt2 = Q(butt1, hips=[0, 0.89, 0.66], hr=[-10, 16, 0], sp=[-4, 15, 0], hd=[0, 6, 0])
    off2 = Q(off1, hd=[-18, 6, -12], ch=[-8, -8, 0])
    ha = Q(hoist, hips=[0, 0.75, -0.02], sp=[0, -12, 0], ch=[0, -16, 0], hd=[0, -30, 0])
    hb = Q(ha, hips=[0, 0.73, -0.02], ch=[0, -8, 0], hd=[0, -20, 4])
    c['ult1'] = beats([(0, grab), (10, hoist, 'io', 'angry'), (17, back1, 'io'), (22, butt1, 'acc', 'shout'), (25, pose(butt1, hips=[0, 0.73, 0.24]), 'out'),
                       (30, off1, 'io', 'angry'), (35, back2, 'io'), (40, butt2, 'acc', 'shout'), (43, pose(butt2, hips=[0, 0.69, 0.275]), 'out'), (47, off2, 'io', 'smirk'),
                       (50, ha, 'io', 'shout'), (53, hb, 'io', 'shout'), (56, ha, 'io', 'shout'), (60, hoist, 'io', 'smirk')], 60, hits=22, limb='body', plant=True, look=0.3)

    # up it goes; the feet are planted, both hands find the grip, the head follows the body into the sky
    heave = Q(hips=[0, 0.64, -0.02], hr=[-20, 18, 0], sp=[-6, 14, 0], ch=[-6, 10, 0], hd=[0, 4, 0], grip=(-0.80, 1.0, -0.25), aim=(-1.2, 0.5, -1.5), L=CLAW, L_=(0.30, 1.30, 0.65))
    fling = Q(hips=[0, 0.86, 0.06], hr=[14, -10, 0], sp=[4, -12, 0], ch=[10, -16, 0], hd=[0, -36, 0], grip=(-0.80, 1.05, -0.35), aim=(-1.2, 0.5, -1.5),
              L=dict(c=[0.05, 0.2], spread=1), L_=(0.30, 2.55, 0.45))
    watch = Q(fling, hips=[0, 0.80, 0.02], hd=[0, -40, 0], L_=(0.42, 2.40, 0.35))
    plant = Q(hips=[-0.04, 0.60, -0.06], hr=[-40, 16, -4], sp=[-10, 8, -3], ch=[-12, -2, -3], hd=[0, -30, 0], grip=(-0.62, 0.95, -0.02), aim=(-1.1, 0.22, -1.1), lg=True,
              L=dict(c=[0.85, 0.9]), fr=dict(p=[-0.34, 0, 0.56], pitch=0), fl=dict(p=[0.38, 0, -0.40], pitch=4))
    c['ult2'] = beats([(0, grab), (5, heave, 'io', 'angry'), (11, fling, 'acc', 'shout'), (18, watch, 'out'), (30, plant, 'io', 'smirk'),
                       (38, Q(plant, hips=[-0.04, 0.585, -0.07], hd=[0, -38, 0]), 'io', 'angry'), (44, grab, 'io', 'angry')], 44, plant=True, look=0.6)

    # the swing that meets the falling body: hauled back low, up and through, over the shoulder
    load = Q(plant, hips=[-0.08, 0.58, -0.12], hr=[-54, 14, -7], sp=[-16, 6, -4], ch=[-20, -4, -4], hd=[0, -30, 0], grip=(-0.66, 1.0, -0.20), aim=(-0.95, 0.25, -1.35), lg=True)
    swing = Q(hips=[0.0, 0.66, 0.06], hr=[-14, 10, 0], sp=[-4, 6, 0], ch=[-6, 0, 0], hd=[0, -26, 0], grip=(-0.48, 1.10, 0.45), aim=(-1.3, 0.55, 1.1), lg=True,
              L=dict(c=[0.85, 0.9]), fr=dict(p=[-0.34, 0, 0.66], pitch=0), fl=dict(p=[0.38, 0, -0.40], pitch=22))
    meet = Q(hips=[0.03, 0.80, 0.20], hr=[22, -10, 2], sp=[8, -12, 0], ch=[10, -16, 0], hd=[0, -28, 0], grip=(-0.14, 1.78, 0.64), aim=(-0.12, 2.6, 1.7), lg=True,
             fr=dict(p=[-0.32, 0, 0.72], pitch=0), fl=dict(p=[0.36, 0, -0.38], pitch=40, yaw=30))
    round_ = Q(hips=[0.07, 0.86, 0.20], hr=[40, -16, 6], sp=[14, -14, 4], ch=[20, -18, 6], hd=[-4, -34, -4], grip=(-0.04, 2.05, 0.58), aim=(0.85, 2.55, -0.2), lg=True,
               fr=dict(p=[-0.32, 0, 0.72], pitch=10), fl=dict(p=[0.36, 0, -0.36], pitch=52, yaw=16))
    hang = Q(round_, hips=[0.07, 0.80, 0.18], hr=[42, -8, 6], grip=(0.14, 1.96, 0.48), aim=(1.2, 2.05, -0.45), lg=True, hd=[-8, -34, -4])
    shove = Q(grab, hips=[0, 0.68, -0.02], hr=[-20, 10, 0], sp=[-6, 4, 0], ch=[-6, -4, 0], hd=[0, -20, 0], grip=(-0.70, 1.0, -0.20), aim=(-1.1, 0.4, -1.4), L_=(0.30, 1.75, 0.66))
    c['ult3'] = beats([(0, grab), (7, shove, 'io', 'angry'), (17, load, 'io', 'angry'), (24, pose(load, hips=[-0.09, 0.56, -0.13]), 'io'), (27, swing, 'in'),
                       (30, meet, 'lin', 'shout'), (35, round_, 'out', 'shout'), (42, hang, 'io', 'angry'), (48, hang, 'io', 'angry')], 48, hits=30, limb='weapon', plant=True, look=0.3)

    # the leap: the game lifts him to 4.4 m at tick 22 and has him down at 38. Legs tuck, the club climbs over the head
    crouch = Q(hips=[0.02, 0.54, 0.02], hr=[14, 30, 0], sp=[4, 20, 0], ch=[6, 10, 0], hd=[0, -30, 0], grip=(-0.28, 0.95, 0.45), aim=(-0.9, 0.5, -0.8), lg=True,
               fr=dict(p=[-0.32, 0, 0.50], pitch=10), fl=dict(p=[0.36, 0, -0.34], pitch=34))
    rise = Q(hips=[0, 0.94, 0.04], hr=[-6, -8, 0], sp=[-2, -10, 0], ch=[-2, -10, 0], hd=[0, -16, 0], grip=(-0.30, 2.25, 0.28), aim=(-0.6, 3.3, 0.0), lg=True,
             fr=dict(k=[-0.08, -0.80, 0.06], pitch=50, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.62, -0.30], pitch=60, knee=[0, 0, 1]))
    apex = Q(rise, hips=[0, 0.92, -0.08], hr=[-12, -18, 0], sp=[-4, -18, 0], ch=[-6, -18, 0], hd=[0, 24, 0], grip=(-0.46, 2.38, 0.02), aim=(-0.6, 2.75, -1.2), lg=True,
             fr=dict(k=[-0.14, -0.38, 0.18], pitch=45), fl=dict(k=[0.18, -0.34, -0.22], pitch=60))
    fall = Q(rise, hips=[0, 0.90, 0.08], hr=[0, 8, 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[0, 28, 0], grip=(-0.22, 2.20, 0.45), aim=(-0.25, 3.2, 0.3), lg=True,
             fr=dict(k=[-0.14, -0.68, 0.30], pitch=10), fl=dict(k=[0.18, -0.55, -0.34], pitch=40))
    smash = Q(hips=[0, 0.50, 0.14], hr=[8, 36, 0], sp=[4, 24, 0], ch=[4, 16, 0], hd=[0, 16, 0], grip=(-0.14, 0.82, 0.90), aim=(-0.05, 0.10, 2.0), lg=True,
              fr=dict(p=[-0.36, 0, 0.74], pitch=0), fl=dict(p=[0.40, 0, -0.40], pitch=36, yaw=40))
    bury = Q(smash, hips=[0, 0.46, 0.15], hd=[0, 24, 0], grip=(-0.14, 0.80, 0.98), aim=(-0.05, 0.06, 2.3), lg=True)
    drop = Q(fall, hips=[0, 0.72, 0.12], hr=[4, 22, 0], sp=[2, 14, 0], ch=[2, 8, 0], grip=(-0.30, 1.65, 0.98), aim=(-0.25, 2.0, 2.3), lg=True,
             fr=dict(p=[-0.34, 0, 0.70], pitch=0), fl=dict(p=[0.38, 0, -0.38], pitch=30))
    c['ult4'] = beats([(0, hang), (6, crouch, 'io', 'angry'), (14, rise, 'out', 'shout'), (25, apex, 'io', 'angry'), (33, fall, 'io', 'angry'), (36, drop, 'in', 'shout'), (38, smash, 'lin', 'shout'),
                       (41, bury, 'out', 'shout'), (50, bury, 'io', 'angry')], 50, hits=38, limb='weapon', plant=False, look=0.3)

    # he pulls the club out of the ground, walks two heavy steps back and lays it on his shoulder in the fire
    pull = Q(hips=[0, 0.62, -0.02], hr=[-6, 20, 0], sp=[-2, 14, 0], ch=[-4, 8, 0], hd=[0, 10, 0], grip=(-0.45, 1.05, 0.55), aim=(-0.3, 0.3, 1.8),
             L_=(0.40, 1.05, 0.50))
    step1 = Q(hips=[0.04, 0.72, -0.06], hr=[-14, 8, 0], sp=[-4, 8, 0], ch=[-6, 6, 0], grip=(-0.62, 1.30, 0.30), aim=(-1.2, 2.3, 0.2), L_=(0.50, 1.20, 0.40),
              fr=dict(p=[-0.30, 0.14, 0.14], pitch=20), fl=dict(p=[0.33, 0, -0.38], pitch=0))
    step2 = Q(step1, hips=[-0.04, 0.72, -0.04], fr=dict(p=[-0.28, 0, 0.14], pitch=0), fl=dict(p=[0.33, 0.14, -0.50], pitch=25))
    roar = Q(hips=[0, 0.80, -0.03], hr=[-10, -2, 0], sp=[-2, -8, 0], ch=[-4, -12, 0], hd=[-8, -24, 6], L_=(0.62, 1.55, 0.35), L=CLAW)
    c['ultEnd'] = beats([(0, bury, 'io', 'angry'), (8, pull, 'io', 'angry'), (16, step1, 'io'), (24, step2, 'io', 'smirk'), (32, Q(g, hips=[0, 0.70, -0.03]), 'io', 'smirk'),
                         (38, roar, 'io', 'shout'), (44, g, 'io', 'neutral')], 44, plant=True, look=0.3, fade=0.05)
    return c
