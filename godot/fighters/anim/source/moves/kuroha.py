# KUROHA, crow warrior. A bird: the head snaps, the wings give the push and hide the next strike, the landings are
# crouched on one talon, the feather blades run back along the arms in reverse grip.
# Poses are written as "where each fist is and where its blade points" (body space); at() solves the arms for it and
# keeps arms and blades out of the body and out of each other.
from kit import *
import rig
from rig import IDX, SIDES, V

G = stance('kuroha')
_S = rig.Solver()
ARM = SIDES[0].l1 + SIDES[0].l2

# this model's trunk and head as capsules (as the game measures them), in the rig's metres
BODY = [('hips', (0, 0.085, 0.041), 0.124), ('spine', (0, 0.088, 0.067), 0.112), ('chest', (0.04, 0.227, 0.042), 0.093),
        ('chest', (-0.04, 0.227, 0.042), 0.093), ('head', (-0.002, 0.098, 0.122), 0.10)]


def _joints(p):
    q = list(p); q[SPIN:SPIN + 3] = [0.0, 0.0, 0.0]
    _S.joined = False
    _S.solve(q)
    return _S.p


def _reach(p, chan, bone, want):
    for i in range(6):
        e = V(*want) - _joints(p)[IDX[bone]]
        for k in range(3): p[chan + k] += e[k] / ARM * 0.85


def _closest(a, b, c, d):
    u, v, w = b - a, d - c, a - c
    A, B, C, D_, E = u.dot(u), u.dot(v), v.dot(v), u.dot(w), v.dot(w)
    den = A * C - B * B
    s = max(0.0, min(1.0, (B * E - C * D_) / den)) if den > 1e-9 else 0.0
    t = (B * s + E) / C if C > 1e-9 else 0.0
    if t < 0 or t > 1:
        t = max(0.0, min(1.0, t))
        s = max(0.0, min(1.0, (B * t - D_) / A)) if A > 1e-9 else 0.0
    return a + u * s, c + v * t


def _worst(p):
    """The deepest thing wrong with this pose: (metres, way out, which arm, in what)."""
    J = _joints(p)
    Q = _S.q
    solid = [(J[IDX[n]] + Q[IDX[n]] @ V(*o), J[IDX[n]] + Q[IDX[n]] @ V(*o), r, n) for n, o, r in BODY]
    thighs = [(J[IDX['thigh' + s]].lerp(J[IDX['shin' + s]], 0.2), J[IDX['shin' + s]], 0.1, 'thigh' + s) for s in 'LR']
    arm = {s: [(J[IDX['foreArm' + s]].lerp(J[IDX['hand' + s]], 0.3), J[IDX['hand' + s]], 0.05), (J[IDX['hand' + s]], J[IDX['weapon' + s]] + (J[IDX['weapon' + s]] - J[IDX['hand' + s]]) * 0.6, 0.058)] for s in 'RL'}
    segs = []
    for s, o in (('R', 'L'), ('L', 'R')):
        chan = WR if s == 'R' else WL
        if p[chan + 3] > 0.5:
            d = V(*p[chan:chan + 3]).normalized()
            g = J[IDX['weapon' + s]]
            segs.append((g + d * 0.15, g + d * 0.34, 0.035, s, solid + thighs))
        upper = (J[IDX['upperArm' + o]], J[IDX['foreArm' + o]], 0.06, 'upperArm' + o)
        other = [(a, b, r, 'arm' + o) for a, b, r in arm[o]]
        for a, b, r in arm[s]:
            segs.append((a, b, r, s, solid + [upper] + other))
    best = (0.0, None, '', '')
    for a, b, r, side, others in segs:
        for c, e, ro, name in others:
            x, y = _closest(a, b, c, e)
            gap = x - y
            depth = r + ro - gap.length
            if depth > best[0]:
                best = (depth, gap.normalized() if gap.length > 1e-4 else V(-1 if side == 'R' else 1, 0, 0), side, name)
    return best


def _clear(p, what):
    """Elbows first, then the fist, until neither arm nor blade is inside anything."""
    for turn in range(12):
        depth, n, side, name = _worst(p)
        if depth <= 0.006: return
        chan = HRH if side == 'R' else HL
        sign = -1 if side == 'R' else 1
        if turn % 4 == 0:
            o = chan + 3
            keep = list(p[o:o + 3])
            tries = [keep] + [[sign * x, y, z] for x, y, z in ((1, -0.6, -0.3), (1, 0, -0.5), (0.7, -1, 0.2), (1, 0.7, -0.2), (0.3, -1, -0.6), (0.6, 0.2, -1))]
            score = []
            for e in tries:
                p[o:o + 3] = e
                score.append(_worst(p)[0] + (0.0 if e is keep else 0.012))
            p[o:o + 3] = tries[score.index(min(score))]
            depth, n, side, name = _worst(p)
            if depth <= 0.006: return
            chan = HRH if side == 'R' else HL
            sign = -1 if side == 'R' else 1
        g = _joints(p)[IDX['weapon' + side]]
        if name in ('chest', 'spine', 'hips', 'head') and n.z < 0: n = V(n.x + sign * 0.6, n.y, 0.2).normalized()
        _reach(p, chan, 'weapon' + side, g + n * (depth + 0.004))
    depth, n, side, name = _worst(p)
    if depth > 0.03: print('  kuroha: %s: arm%s in %s %.0f cm' % (what, side, name, depth * 100))


def _high(q):
    """Heights are written for a figure standing upright; this stance carries the shoulders lower."""
    return (q[0], q[1] - 0.16 * min(1.0, max(0.0, (q[1] - 0.6) / 0.6)), q[2])


def at(base, r=None, l=None, d=None, dl=None, fix=True, what='', **kw):
    """pose(), with r / l = the place of the right / left fist in body space and d / dl = where its blade points."""
    p = pose(base, **kw)
    if d is not None: p[WR:WR + 3] = list(d); p[WR_ON] = 1
    if dl is not None: p[WL:WL + 3] = list(dl); p[WL_ON] = 1
    if r is not None: _reach(p, HRH, 'weaponR', _high(r))
    if l is not None: _reach(p, HL, 'weaponL', _high(l))
    if fix: _clear(p, what or 'r=%s l=%s' % (r, l))
    return p


def _between(keys, depth=2):
    """A bad half way between two good poses is found and replaced by a cleared one."""
    out = [keys[0]]
    for k in keys[1:]:
        a = out[-1]
        gap = k[0] - a[0]
        if gap >= 3 and max(abs(a[1][SPIN + i] - k[1][SPIN + i]) for i in range(3)) < 100:
            m = mix(a[1], k[1], 0.5)
            if _worst(m)[0] > 0.022:
                _clear(m, 'between tick %s and %s' % (a[0], k[0]))
                mk = (a[0] + gap / 2, m, 'lin') + tuple(a[3:4])
                if depth > 1:
                    out += _between([a, mk], depth - 1)[1:]
                    out += _between([mk, k], depth - 1)[1:]
                    continue
                out.append(mk)
        out.append(k)
    return out


def seq(keys, ticks, S=None, A=0, limb=None, expr='angry', **o):
    """keys: (tick, pose, ease[, face]). S: the strike tick."""
    keys = _between(keys)
    out = [K(k[0] / 60, k[1], k[2] if len(k) > 2 else 'io', k[3] if len(k) > 3 else None) for k in keys]
    c = clip(keys=out, dur=ticks / 60, limb=limb, expr=expr, fade=0.08, look=0.6)
    if S is not None: c['phases'] = (S / 60, A / 60, (ticks - S - A) / 60)
    c.update(o)
    return c


# the stance with its blades aimed, so that a blade never flips on the way in or out of a clip
def _aimed():
    p = list(G)
    J = _joints(p)
    for chan, s in ((WR, 'R'), (WL, 'L')):
        d = _S.q[IDX['weapon' + s]] @ V(0, 0, 1)
        p[chan:chan + 3] = [d.x, d.y, d.z]; p[chan + 3] = 1
    return p


H = _aimed()


def wings(y, x=0.62, z=-0.05, d=(0.25, -0.35, -0.9)):
    """Both arms as a pair: fists x out and y high, blades mirrored."""
    return dict(r=(-x, y, z), l=(x, y, z), d=(-d[0], d[1], d[2]), dl=(d[0], d[1], d[2]))


def normals(c):
    # ---- J: a long low lunge, the near blade at the far end of it; the far wing is thrown high and wide behind. 5/3/10
    load = at(H, r=(-0.6, 1.36, -0.02), d=[-0.35, 0.15, -0.92], l=(0.34, 1.16, 0.36), dl=[0.2, -0.3, -0.93],
              hips=[0, 0.8, -0.1], hr=[-34, 16, 0], sp=[-8, 10, 0], ch=[-12, 4, 0], hd=[0, 8, -10])
    slash = at(load, r=(-0.24, 1.3, 0.96), d=[0.3, 0.1, 0.95], R=dict(e=[-1, 0.0, -0.2]), l=(0.7, 1.72, -0.55), dl=[0.3, 0.45, -0.84], L=dict(e=[0.4, -1, -0.2]),
               hips=[0, 0.68, 0.34], hr=[18, 24, 0], sp=[4, 14, 0], ch=[8, 8, 0], hd=[0, 6, 6],
               fr=dict(p=[-0.12, 0, 0.86], pitch=0), fl=dict(p=[0.16, 0, -0.34], pitch=56, yaw=34))
    past = at(slash, r=(0.06, 1.2, 0.84), d=[0.9, -0.05, 0.42], l=(0.72, 1.62, -0.6), hr=[30, 24, 0], ch=[16, 8, 0])
    c['jab'] = seq([(0, H), (2.5, load, 'io'), (5, slash, 'acc', 'shout'), (8, past, 'out'),
                    (10.5, at(past, r=(-0.2, 1.14, 0.72), d=[0.2, -0.3, 0.93]), 'io'), (12.5, at(H, r=(-0.4, 1.15, 0.45), d=[0.1, -0.2, -0.97], hips=[0, 0.8, 0.1]), 'io'), (18, H, 'io', 'neutral')], 18, 5, 3, limb='weapon')

    # ---- J J: the near wing goes up like a curtain, the far blade drives out underneath it and the curtain sweeps back
    # high behind, its whole span to the camera. 7/3/12
    veil = at(H, r=(-0.3, 1.66, 0.46), d=[0.6, -0.55, 0.55], R=dict(e=[-1, 0.3, -0.1]), l=(0.54, 0.98, -0.18), dl=[0.1, -0.5, -0.86],
              hips=[0, 0.78, -0.02], hr=[24, 18, 0], sp=[8, 10, 0], ch=[14, 4, 0], hd=[0, 10, 12])
    rising = at(veil, r=(-0.8, 1.74, -0.46), d=[-0.35, 0.35, -0.87], R=dict(e=[-0.3, -1, 0.1], palm=[0, -0.2, 1]), l=(0.1, 1.34, 0.98), dl=[-0.2, 0.35, 0.91],
                hips=[0, 0.68, 0.34], hr=[-30, 22, 0], sp=[-8, 10, 0], ch=[-14, 2, 0], hd=[0, 2, -8], fr=dict(p=[-0.14, 0, 0.82], pitch=0),
                fl=dict(p=[0.18, 0, -0.36], pitch=56, yaw=34))
    high = at(rising, l=(0.02, 1.62, 0.84), dl=[-0.6, 0.7, 0.36], r=(-0.82, 1.6, -0.52), hr=[-40, 18, 0], ch=[-18, -2, 0])
    c['cross'] = seq([(0, H), (3.5, veil, 'io'), (7, rising, 'acc', 'shout'), (10, high, 'out'),
                      (15.5, at(H, l=(0.3, 1.3, 0.5), dl=[0.0, 0.3, -0.95], r=(-0.66, 1.3, -0.3), hips=[0, 0.8, 0.14]), 'io'), (22, H, 'io', 'neutral')], 22, 7, 3, limb='handL')

    # ---- K: talon kick. One wing beat lifts the knee, the talons rake down across their front. 10/4/17
    ready = at(H, **wings(1.5, 0.66, -0.12), hips=[0.05, 0.85, -0.05], hr=[-22, 6, 0], fr=dict(p=[-0.1, 0.04, 0.22], pitch=30), fl=dict(p=[0.14, 0, -0.16], yaw=56))
    knee = at(ready, **wings(1.74, 0.6, -0.14, (0.3, 0.2, -0.93)), hips=[0.08, 0.91, 0.0], hr=[-8, -10, -4], sp=[-4, -4, 0],
              fr=dict(k=[-0.34, -0.2, 0.6], pitch=-10, knee=[-0.3, 1, 0.2]), fl=dict(p=[0.12, 0, -0.14], yaw=68, pitch=14), hd=[0, 10, 0])
    claw = at(knee, **wings(1.02, 0.66, -0.34, (0.2, -0.6, -0.78)), hips=[0.08, 0.93, 0.12], hr=[14, -20, -6], sp=[2, -6, -2], ch=[-6, 4, 0], hd=[0, 16, 6],
              fr=dict(k=[-0.06, 0.04, 0.96], pitch=-22, yaw=8, knee=[0, 1, -0.2]), fl=dict(yaw=78, pitch=20))
    rake = pose(claw, hips=[0.06, 0.88, 0.16], hr=[22, -4, -4], fr=dict(k=[0.1, -0.55, 0.76], pitch=50, yaw=10))
    c['roundhouse'] = seq([(0, H), (3, ready, 'io'), (6.5, knee, 'io'), (10, claw, 'acc', 'shout'), (14, rake, 'lin', 'shout'),
                           (19, at(H, **wings(1.2, 0.66, -0.1), hips=[0.02, 0.8, 0.12], fr=dict(p=[-0.08, 0.02, 0.54], pitch=10)), 'io'), (31, H, 'io', 'neutral')],
                          31, 10, 4, limb='footR', look=0.7)

    # ---- S+K: wing sweep. She drops onto one talon and turns a full circle, the right wing and its blade along the ground. 10/4/22
    def low(spin, h=0.5, **kw):
        base = at(H, r=(-0.72, 0.62, 0.14), d=[-0.75, -0.2, 0.62], l=(0.56, 1.12, -0.2), dl=[0.5, 0.5, -0.7], hips=[0, h, -0.02],
                  hr=[-6, 26, 16], sp=[0, 14, 10], ch=[0, 4, 8], hd=[-16, 6, 4],
                  fl=dict(p=[0.1, 0, -0.04], yaw=30, pitch=34), fr=dict(p=[-0.34, 0.0, -0.24], yaw=-30, pitch=50, knee=[-0.4, 0, 0.3]))
        return pose(base, spin=[0, spin, 0], **kw)
    curl = at(H, r=(-0.2, 0.98, 0.42), d=[0.3, -0.2, -0.93], l=(0.6, 1.0, -0.1), hips=[0.02, 0.66, -0.06], hr=[-30, 22, 4], ch=[-14, 6, 2], spin=[0, -35, 0],
              fl=dict(p=[0.1, 0, -0.06], pitch=30, yaw=34))
    c['sweep'] = seq([(0, H), (4, curl, 'io'), (7, low(0), 'in'), (10, low(84), 'lin', 'shout'), (14, low(170), 'lin'), (19, low(262, 0.54), 'lin'),
                      (26, pose(H, spin=[0, 345, 0], hips=[0, 0.7, -0.02], hr=[-18, 20, 0]), 'out'), (36, pose(H, spin=[0, 360, 0]), 'io', 'neutral')],
                     36, 10, 4, limb='footR', look=0.2, plant=False)          # the rules hit with the leg: no walking legs under it

    # ---- L: the black whirl. Wings wrapped, then both thrown open while she turns right round; the second blade lands. 14/4/22
    def whirl(spin, h=0.72, y=1.38, lift=0.0, x=0.86, **kw):
        base = at(H, **wings(y, x, 0.04, (0.55, -0.05, 0.83)), hips=[0, h, 0.02], hr=[0, 8, 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[0, 4, 0],
                  fr=dict(p=[-0.1, lift, 0.18], pitch=26 + lift * 80, yaw=-10), fl=dict(p=[0.14, 0, -0.14], pitch=30, yaw=36))
        return pose(base, spin=[0, spin, 0], **kw)
    wrap = at(H, **wings(1.14, 0.34, 0.3, (0.15, -0.35, -0.92)), hips=[0, 0.72, -0.06], hr=[0, 26, 0], sp=[0, 12, 0], ch=[0, 8, 0], hd=[0, 20, 0], spin=[0, -40, 0])
    c['heavy'] = seq([(0, H), (5.5, wrap, 'io'), (8, whirl(20, 0.8), 'in', 'shout'), (11, whirl(130, lift=0.06), 'lin', 'shout'), (14, whirl(268, 0.66, 1.42, x=0.98, hr=[0, 16, 0], fr=dict(p=[-0.24, 0, 0.36], pitch=10), fl=dict(p=[0.3, 0, -0.34], pitch=40)), 'lin', 'shout'),
                      (19, whirl(326, 0.68, 1.32, x=0.9), 'out'), (27, whirl(355, 0.8, 1.15, x=0.6), 'io'), (40, pose(H, spin=[0, 360, 0]), 'io', 'neutral')],
                     40, 14, 4, limb='weapon', plant=False, look=0.2)

    # ---- S+L: wing lift. Wings high, one great beat down, and she goes up behind two rising blades. 9/5/22
    gather = at(H, **wings(1.72, 0.64, -0.2, (0.3, 0.5, -0.8)), hips=[0, 0.64, -0.04], hr=[0, 30, 0], sp=[0, 18, 0], ch=[0, 8, 0], hd=[0, 6, 0])
    beat = at(gather, **wings(0.94, 0.52, 0.12, (0.2, -0.75, -0.6)), hips=[0, 0.8, 0.04], hr=[0, 16, 0], sp=[0, 6, 0])
    # in the air the two wings open fore and aft, so the fight camera sees their whole span
    scoop = at(beat, r=(-0.34, 1.72, 0.68), d=[-0.1, 0.8, 0.6], l=(0.52, 1.72, -0.56), dl=[0.2, 0.8, -0.56], hips=[0, 1.14, 0.18], hr=[0, -10, 0], sp=[0, -12, 0], ch=[0, -14, 0], hd=[0, -14, 0],
               fr=dict(p=[-0.1, 0.16, 0.26], pitch=56), fl=dict(p=[0.14, 0.06, -0.12], pitch=60))
    soar = at(scoop, r=(-0.4, 2.04, 0.48), d=[-0.1, 0.95, 0.3], l=(0.62, 1.94, -0.56), dl=[0.3, 0.8, -0.5], hips=[0, 1.24, 0.18], ch=[0, -18, 0], fr=dict(p=[-0.1, 0.3, 0.3]), fl=dict(p=[0.14, 0.22, -0.08]))
    land = at(H, **wings(1.3, 0.72, -0.05), hips=[0, 0.66, 0.06], hr=[-10, 24, 0], sp=[0, 14, 0], fr=dict(p=[-0.1, 0, 0.4], pitch=14))
    c['uppercut'] = seq([(0, H), (3.5, gather, 'io'), (6.5, beat, 'in', 'shout'), (9, scoop, 'lin', 'shout'), (14, soar, 'out'),
                         (21, at(soar, **wings(1.6, 0.66, 0.1), hips=[0, 1.0, 0.1], sp=[0, -4, 0], ch=[0, -4, 0]), 'io'), (27, land, 'in'), (36, H, 'io', 'neutral')],
                        36, 9, 5, limb='weapon', plant=False, look=0.5)

    # ---- forward+K: talon drop. She hops, hangs on open wings with one leg high, and comes down through them. 17/4/18
    crouch_ = at(H, **wings(1.02, 0.6, -0.14), hips=[0.04, 0.72, -0.04], hr=[-16, 22, 0], sp=[0, 10, 0])
    hop = at(crouch_, **wings(1.72, 0.68, -0.08, (0.4, 0.3, -0.87)), hips=[0.07, 0.98, 0.0], hr=[-8, -8, 0], sp=[0, -6, 0],
             fr=dict(k=[-0.3, -0.25, 0.65], pitch=10, knee=[-0.2, 1, 0]), fl=dict(k=[0.12, -0.8, -0.2], pitch=50, knee=[0, 0, 1]))
    cocked = at(hop, **wings(1.86, 0.66, 0.0, (0.45, 0.6, -0.66)), hips=[0.06, 1.04, 0.0], hr=[0, -28, 0], sp=[0, -10, 0], ch=[0, -4, 0], hd=[0, 14, 0],
                fr=dict(k=[-0.14, 0.2, 0.92], pitch=-20, knee=[0, 1, -0.4]))
    drop = at(cocked, **wings(0.98, 0.64, -0.3, (0.25, -0.5, -0.83)), hips=[0.02, 0.8, 0.18], hr=[0, 14, 0], sp=[0, 12, 0], ch=[0, 6, 0], hd=[0, 16, 0],
              fr=dict(k=[-0.08, -0.55, 0.8], pitch=45, knee=[0, 1, 0]), fl=dict(k=[0.14, -0.6, -0.4], pitch=55))
    stamp = at(drop, hips=[0.0, 0.66, 0.26], hr=[-8, 30, 0], sp=[0, 16, 0], fr=dict(p=[-0.08, 0, 0.74], pitch=8, w=0, knee=[0, 0, 0]), fl=dict(p=[0.14, 0, -0.18], pitch=46, yaw=34, w=0))
    c['axekick'] = seq([(0, H), (5, crouch_, 'io'), (9, hop, 'io'), (13.5, cocked, 'out'), (17, drop, 'acc', 'shout'), (21, stamp, 'lin', 'shout'),
                        (26, at(stamp, hips=[0, 0.68, 0.25]), 'out'), (32, at(H, **wings(1.1, 0.62, -0.1), hips=[0, 0.8, 0.1], fr=dict(p=[-0.08, 0.03, 0.5])), 'io'),
                        (39, H, 'io', 'neutral')], 39, 17, 4, limb='footR', look=0.7, plant=False)


def air(c):
    hang = at(H, **wings(1.3, 0.68, -0.05), hips=[0, 0.95, 0], hr=[-12, 16, 0], sp=[-2, 8, 0], ch=[-4, 2, 0], hd=[0, 14, 0],
              fr=dict(k=[-0.14, -0.6, 0.3], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.72, -0.3], pitch=55, knee=[0, 0, 1]))
    o = dict(plant=False, look=0.6)

    # air J: one blade from high over the shoulder, straight down the front. 6/5/9
    cock = at(hang, r=(-0.44, 1.82, 0.08), d=[-0.2, 0.4, -0.9], R=dict(e=[-1, 0.0, -0.3]), l=(0.5, 1.3, 0.3), dl=[0.3, -0.3, -0.9],
              hr=[-32, 4, 0], ch=[-14, -8, 0], hd=[0, 8, -8])
    chop = at(cock, r=(-0.16, 1.04, 0.66), d=[0.25, -0.9, 0.35], R=dict(e=[-1, -0.3, -0.4]), l=(0.66, 1.36, -0.28), dl=[0.5, 0.2, -0.84],
              hr=[14, 30, 0], sp=[4, 16, 0], ch=[10, 10, 0], hd=[0, 16, 4])
    c['airPunch'] = seq([(0, hang), (3, cock, 'io'), (6, chop, 'acc', 'shout'), (11, at(chop, r=(-0.14, 0.96, 0.6)), 'out'), (20, hang, 'io', 'neutral')],
                        20, 6, 5, limb='weapon', **o)

    # air K: both talons thrown forward like a hawk taking something, the wings braking behind. 8/5/11
    tuck = at(hang, **wings(1.66, 0.62, -0.06, (0.3, 0.4, -0.87)), hr=[-6, 24, 0], fr=dict(k=[-0.18, -0.3, 0.35], pitch=10), fl=dict(k=[0.18, -0.34, 0.28], pitch=10))
    grab = at(tuck, **wings(1.56, 0.7, -0.34, (0.4, 0.2, -0.9)), hips=[0, 0.96, 0.02], hr=[0, -34, 0], sp=[0, -4, 0], ch=[0, 6, 0], hd=[0, 24, 0],
              fr=dict(k=[-0.14, -0.2, 0.94], pitch=26, knee=[-0.1, 1, 0]), fl=dict(k=[0.14, -0.36, 0.86], pitch=40, knee=[0.1, 1, 0]))
    c['airKick'] = seq([(0, hang), (4, tuck, 'io'), (8, grab, 'acc', 'shout'), (13, pose(grab, hips=[0, 0.955, 0.04]), 'out'), (17, tuck, 'io'),
                        (24, hang, 'io', 'neutral')], 24, 8, 5, limb='footR', **o)

    # air L: the wings fold back and she goes down head first behind both blades. 11/5/16
    open_ = at(hang, **wings(1.8, 0.66, -0.05, (0.45, 0.5, -0.74)), hips=[0, 1.0, -0.04], hr=[0, -6, 0], sp=[0, -8, 0], ch=[0, -8, 0])
    fold = at(open_, **wings(1.12, 0.42, -0.3, (0.15, -0.15, -0.98)), hips=[0, 0.95, 0.02], hr=[0, 46, 0], sp=[0, 12, 0], ch=[0, 4, 0], hd=[0, 10, 0],
              fr=dict(k=[-0.1, -0.7, -0.45], pitch=60), fl=dict(k=[0.12, -0.55, -0.68], pitch=70))
    stab = at(fold, **wings(0.9, 0.28, 0.62, (0.1, -0.88, 0.45)), hips=[0, 0.96, 0.08], hr=[0, 52, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 24, 0])
    c['airSpike'] = seq([(0, hang), (4, open_, 'io'), (8, fold, 'in'), (11, stab, 'acc', 'shout'), (16, pose(stab, hips=[0, 0.93, 0.1]), 'out'),
                         (24, at(hang, **wings(1.4, 0.66, 0.0), hr=[-8, 24, 0]), 'io'), (32, hang, 'io', 'neutral')], 32, 11, 5, limb='weapon', **o)


# ---- YAMIYO ----------------------------------------------------------------------------------------------------------
def ultimate(c):
    # entry, 12: the light goes. She folds into her own wings (tick 0-7), is elsewhere (8), and the first cut arrives (12)
    shroud = at(H, **wings(1.0, 0.36, 0.26, (0.1, -0.95, -0.3)), hips=[0, 0.62, -0.04], hr=[-10, 30, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 26, 0])
    dart = at(shroud, r=(-0.56, 1.04, -0.1), d=[-0.4, -0.2, -0.9], l=(0.5, 1.1, -0.24), dl=[0.3, -0.2, -0.93], hips=[0, 0.66, 0.1], hr=[-30, 34, 0], hd=[0, 4, 0],
              fr=dict(p=[-0.1, 0.04, 0.5], pitch=20), fl=dict(p=[0.14, 0.08, -0.4], pitch=60))
    first = at(dart, r=(-0.18, 1.56, 0.86), d=[0.35, 0.45, 0.82], l=(0.62, 1.06, -0.26), dl=[0.3, -0.2, -0.93], hips=[0, 0.84, 0.24], hr=[26, 10, 0], sp=[8, 8, 0],
               ch=[14, 0, 0], hd=[0, 6, 14], fr=dict(p=[-0.1, 0, 0.66], pitch=0))
    c['ultIn'] = seq([(0, H), (4, shroud, 'io', 'closed'), (8, dart, 'io', 'angry'), (12, first, 'acc', 'shout')], 12, 12, 0, limb='weapon', look=0.5, fade=0.04, plant=False)

    # six cuts from six sides, 66: she is somewhere else every ten ticks (4, 14, 24...) and each arrival is a different bird
    keys = [(0, first)]

    def strike_(t, coil, hit, past, face='shout'):
        keys.extend([(t - 4, coil, 'lin'), (t, hit, 'acc', face), (t + 3, past, 'out')])
    # 1 (8): the flat reverse slash, right
    a = at(H, r=(-0.6, 1.42, 0.0), d=[-0.4, 0.1, -0.9], l=(0.36, 1.2, 0.36), dl=[0.3, -0.3, -0.9], hips=[0, 0.78, 0.0], hr=[-34, 16, 0], ch=[-12, 4, 0], hd=[0, 10, -12])
    b = at(a, r=(-0.18, 1.46, 0.88), d=[0.4, 0.05, 0.91], l=(0.6, 1.1, -0.25), dl=[0.35, -0.1, -0.93], hips=[0, 0.8, 0.18], hr=[24, 14, 0], ch=[14, 6, 0], hd=[0, 8, 8])
    keys.append((6, at(a, r=(-0.5, 1.46, 0.6), d=[0.3, 0.1, 0.95], hips=[0, 0.8, 0.1], hr=[-6, 15, 0]), 'lin'))
    keys.sort(key=lambda k: k[0])
    strike_(8, a, b, at(b, r=(0.16, 1.36, 0.52), d=[0.65, -0.05, -0.76], hr=[34, 14, 0]))
    # 2 (18): from under them, one talon on the ground, the left blade straight up
    a = at(H, l=(0.34, 0.72, 0.36), dl=[0.2, -0.6, -0.77], r=(-0.62, 0.98, -0.18), d=[-0.3, -0.3, -0.9], hips=[0.06, 0.52, -0.02], hr=[26, 40, 0], sp=[8, 18, 0],
           ch=[10, 6, 0], hd=[0, -6, 10], fl=dict(p=[0.12, 0, 0.0], pitch=40, yaw=30), fr=dict(p=[-0.3, 0.02, -0.3], pitch=55, yaw=-30))
    b = at(a, l=(0.18, 1.84, 0.56), dl=[-0.3, 0.9, 0.3], r=(-0.66, 1.1, -0.1), hips=[0.04, 0.98, 0.12], hr=[-20, -6, 0], sp=[-6, -10, 0], ch=[-8, -12, 0], hd=[0, -12, -6],
           fl=dict(p=[0.1, 0, 0.1], pitch=60), fr=dict(k=[-0.2, -0.45, 0.45], pitch=30, knee=[0, 1, 0.3]))
    strike_(18, a, b, at(b, l=(0.3, 2.0, 0.24), dl=[0.0, 0.8, -0.6], hips=[0.04, 1.02, 0.12]))
    # 3 (28): the turning wing
    def turn_(spin, h=0.82, y=1.36):
        return pose(at(H, **wings(y, 0.74, 0.02, (0.55, -0.05, 0.83)), hips=[0, h, 0.04], hr=[0, 12, 0], hd=[0, 6, 0],
                       fr=dict(p=[-0.1, 0.08, 0.16], pitch=40), fl=dict(p=[0.14, 0, -0.12], pitch=36, yaw=30)), spin=[0, spin, 0])
    keys.extend([(24, turn_(-30, 0.76), 'lin'), (26, turn_(40), 'lin', 'shout'), (28, turn_(96), 'lin', 'shout'), (30, turn_(170), 'lin'), (32, turn_(230), 'out')])
    # 4 (38): from above, both blades together
    a = pose(at(H, **wings(2.0, 0.42, -0.06, (0.3, 0.55, -0.78)), hips=[0, 1.16, -0.02], hr=[0, -8, 0], sp=[0, -14, 0], ch=[0, -12, 0], hd=[0, 16, 0],
                fr=dict(k=[-0.18, -0.34, 0.25], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.18, -0.38, -0.12], pitch=50, knee=[0, 0, 1])), spin=[0, 360, 0])
    b = pose(at(a, **wings(1.04, 0.28, 0.62, (0.1, -0.85, 0.5)), hips=[0, 0.86, 0.14], hr=[0, 34, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 26, 0],
                fr=dict(k=[-0.16, -0.6, 0.45]), fl=dict(k=[0.18, -0.5, -0.45])))
    strike_(38, a, b, pose(b, hips=[0, 0.76, 0.16]))
    # 5 (48): the low one, across their shins
    a = pose(at(H, r=(-0.66, 0.8, -0.14), d=[-0.6, -0.25, -0.76], l=(0.56, 1.2, -0.1), dl=[0.4, 0.3, -0.86], hips=[0, 0.54, -0.04], hr=[-42, 30, 0], sp=[-8, 14, 0],
                ch=[-10, 6, 0], hd=[0, 6, -14], fr=dict(p=[-0.3, 0, 0.3], yaw=-20), fl=dict(p=[0.26, 0, -0.3], pitch=40, yaw=40)), spin=[0, 360, 0])
    b = pose(at(a, r=(-0.14, 0.62, 0.7), d=[0.9, -0.15, 0.4], l=(0.66, 1.28, -0.2), hips=[0, 0.5, 0.14], hr=[18, 36, 0], sp=[6, 16, 0], ch=[10, 8, 0], hd=[0, -4, 8],
                fr=dict(p=[-0.28, 0, 0.56], yaw=-20)))
    strike_(48, a, b, pose(at(b, r=(0.14, 0.68, 0.52), d=[0.7, -0.1, -0.7], hr=[34, 36, 0])))
    # 6 (58): both wings at once, from the outside in and down, stopping short of each other
    a = pose(at(H, **wings(1.78, 0.7, 0.02, (0.5, 0.5, -0.7)), hips=[0, 0.96, -0.04], hr=[0, -4, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, 4, 0]), spin=[0, 360, 0])
    b = pose(at(a, **wings(1.12, 0.24, 0.66, (-0.35, -0.5, 0.79)), hips=[0, 0.72, 0.22], hr=[0, 30, 0], sp=[0, 16, 0], ch=[0, 10, 0], hd=[0, 16, 0],
                fr=dict(p=[-0.14, 0, 0.62]), fl=dict(p=[0.18, 0, -0.34], pitch=40)))
    strike_(58, a, b, pose(at(b, **wings(0.9, 0.42, 0.5, (0.2, -0.8, 0.56)), hips=[0, 0.64, 0.24])))
    rest = pose(at(H, **wings(1.2, 0.76, -0.14), hips=[0.05, 0.62, 0.0], hr=[-10, 22, 0], sp=[0, 12, 0], hd=[0, 2, 16],
                   fl=dict(p=[0.08, 0, -0.04], pitch=30), fr=dict(p=[-0.14, 0.1, 0.24], pitch=50)), spin=[0, 360, 0])
    keys.append((66, rest, 'io', 'angry'))
    keys.sort(key=lambda k: k[0])
    c['ult1'] = seq(keys, 66, 8, 3, limb='weapon', plant=False, look=0.25, fade=0.04)

    # the talons, 46: she springs, closes both feet on their shoulders (10) and hauls them up with three wing beats
    def aloft(y, x, z, d, h=1.28, **kw):
        return at(H, **wings(y, x, z, d), hips=[0, h, -0.04], hr=[0, kw.pop('pitch', 8), 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[0, kw.pop('nod', 24), 0],
                  fr=dict(p=[-0.22, 0.46, 0.06], pitch=34, yaw=-14, knee=[-0.6, 0, 0.4]), fl=dict(p=[0.22, 0.46, 0.02], pitch=34, yaw=20, knee=[0.6, 0, 0.4]), **kw)
    spring = at(H, **wings(1.1, 0.56, -0.2), hips=[0, 0.58, 0], hr=[0, 30, 0], sp=[0, 16, 0], hd=[0, -8, 0])
    leap = at(H, **wings(2.08, 0.56, -0.12, (0.35, 0.6, -0.72)), hips=[0, 1.2, 0.0], hr=[0, -6, 0], hd=[0, 24, 0],
              fr=dict(k=[-0.3, -0.45, 0.4], pitch=10, knee=[-0.5, 0.3, 1]), fl=dict(k=[0.3, -0.45, 0.35], pitch=10, knee=[0.5, 0.3, 1]))
    bite = aloft(1.98, 0.68, -0.14, (0.4, 0.45, -0.8), 1.2, pitch=14, nod=30)
    down = lambda h: aloft(1.36, 0.7, 0.14, (0.35, -0.6, -0.7), h, pitch=4)
    up = lambda h: aloft(2.2, 0.56, -0.16, (0.3, 0.55, -0.78), h, pitch=12)
    c['ult2'] = seq([(0, rest), (4, spring, 'io', 'angry'), (7, leap, 'out'), (10, bite, 'acc', 'shout'), (15, down(1.32), 'in', 'shout'), (21, up(1.24), 'io'),
                     (26, down(1.32), 'in', 'shout'), (32, up(1.24), 'io'), (37, down(1.32), 'in', 'shout'), (42, up(1.26), 'io'), (46, aloft(1.8, 0.66, -0.05, (0.45, 0.2, -0.87)), 'io')],
                    46, 10, 4, limb='footR', plant=False, look=0.2, fade=0.04)

    # the drop, 34: over onto her head, wings wrapped, drilling down with both blades on them (30)
    start = c['ult2']['keys'][-1][1]
    drill = at(H, r=(-0.34, 2.0, 0.2), d=[-0.1, 0.98, 0.15], l=(0.34, 2.0, 0.2), dl=[0.1, 0.98, 0.15], R=dict(e=[-1, 0, -0.3]), L=dict(e=[1, 0, -0.3]),
               hips=[0, 0.95, 0], hr=[0, 0, 0], sp=[0, 0, 0], ch=[0, 4, 0], hd=[0, -26, 0],
               fr=dict(k=[-0.1, -0.7, -0.14], pitch=50, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.55, 0.2], pitch=30, knee=[0, 0, 1]))
    tip_ = at(H, **wings(1.2, 0.6, -0.2), hips=[0, 1.3, 0], hr=[0, 20, 0], hd=[0, 10, 0],
              fr=dict(k=[-0.14, -0.55, 0.3], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.6, 0.1], pitch=30, knee=[0, 0, 1]))

    def inv(pitch, yaw, h, base=drill):
        return pose(base, spin=[pitch, yaw, 0], hips=[0, h, 0])
    # the one below stands where she comes down (their head ends about 0.8 above her own floor): she stays on top of it
    c['ult3'] = seq([(0, start), (5, pose(tip_, spin=[60, 0, 0]), 'io', 'angry'), (10, inv(150, 40, 1.85), 'lin', 'shout'), (14, inv(180, 170, 1.95), 'lin'),
                     (18, inv(180, 330, 1.9), 'lin'), (22, inv(180, 480, 1.82), 'lin'), (26, inv(180, 620, 1.72), 'lin'),
                     (30, inv(180, 720, 1.52), 'acc', 'shout'), (34, inv(180, 720, 1.3), 'out')], 34, 30, 4, limb='weapon', plant=False, look=0.0, fade=0.04)

    # end, 44: she kicks back off them, turns over once, lands on one talon; the wings settle and the head snaps round
    flip = at(H, **wings(1.72, 0.72, -0.05, (0.45, 0.3, -0.84)), hips=[0, 1.1, 0], hr=[0, -10, 0], sp=[0, -8, 0], hd=[0, -6, 0],
              fr=dict(k=[-0.14, -0.4, 0.4], pitch=20, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.6, -0.1], pitch=40, knee=[0, 0, 1]))
    light = dict(fl=dict(p=[0.04, 0, 0.0], yaw=20, pitch=26, knee=[0.2, 0, 0.3]), fr=dict(p=[-0.14, 0.34, 0.16], yaw=-10, pitch=60, knee=[-0.3, 0, 0.6]))
    alight = at(H, **wings(1.62, 0.76, -0.1, (0.45, 0.1, -0.89)), hips=[0.04, 0.86, 0], hr=[-12, 6, 0], sp=[0, 4, 0], hd=[0, 6, 0], **light)
    sunk = at(alight, **wings(1.3, 0.76, -0.14), hips=[0.04, 0.68, -0.02], hr=[-14, 20, 0], sp=[0, 10, 0], hd=[0, 16, 0])
    settle = at(sunk, **wings(0.98, 0.56, -0.16, (0.2, -0.6, -0.77)), hips=[0.04, 0.82, 0], hr=[-22, 8, 0], hd=[0, 10, 0])
    snap = pose(settle, hd=[34, 4, 16])
    c['ultEnd'] = seq([(0, inv(180, 720, 1.3)), (7, pose(flip, spin=[110, 720, 0]), 'lin'), (13, pose(flip, spin=[40, 720, 0]), 'lin'),
                       (18, pose(alight, spin=[0, 720, 0]), 'out'), (23, pose(sunk, spin=[0, 720, 0]), 'out'), (31, pose(settle, spin=[0, 720, 0]), 'io', 'neutral'),
                       (33, pose(snap, spin=[0, 720, 0]), 'snap'), (44, pose(snap, spin=[0, 720, 0], hips=[0.04, 0.835, 0]), 'io', 'smirk')],
                      44, expr='neutral', plant=False, look=0.3, fade=0.04)


# ---- the rest of KUROHA's own clips ----------------------------------------------------------------------------------
def shared_clips(c):
    def loop(fn, dur, **o):
        k = clip(cyc=fn, dur=dur, loop=True, fade=0.15, look=0.4)
        k.update(o)
        return k

    # run: bent right over, the wings stretched out behind and beating once every two strides
    base = at(H, **wings(1.2, 0.56, -0.5, (0.3, -0.05, -0.95)), hips=[0, 0.8, 0.04], hr=[-4, 34, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, -8, 0],
              fr=dict(p=[-0.09, 0, 0], yaw=0), fl=dict(p=[0.09, 0, 0], yaw=0))

    def glide(u, out):
        a = sin(TAU * 2 * u)
        out[HRH + 1] += 0.09 * a; out[HL + 1] += 0.09 * a; out[HR] += 6 * sin(TAU * u); out[CH] -= 9 * sin(TAU * u)
    c['run'] = gait(base, center=[0.1, 0.1], heel=18, push=50, duty=0.27, amp=0.46, lift=0.27, kick=0.22, speed=7.4, bob=0.045, arms=glide, expr='angry')

    # sidestep: a feather hop. One beat, both talons leave the ground, the wings open and fold again. 24
    coil = at(H, **wings(1.02, 0.5, 0.0), hips=[0, 0.7, 0], hr=[-10, 26, 0], sp=[0, 14, 0], hd=[0, 2, 0])
    air_ = at(H, **wings(1.72, 0.76, -0.1, (0.5, 0.2, -0.84)), hips=[0, 1.08, 0], hr=[-14, 6, 0], hd=[0, 10, 0],
              fr=dict(k=[-0.16, -0.5, 0.2], pitch=40, knee=[0, 0, 1]), fl=dict(k=[0.16, -0.6, -0.1], pitch=50, knee=[0, 0, 1]))
    touch = at(H, **wings(1.14, 0.7, -0.2), hips=[0, 0.72, 0.02], hr=[-12, 22, 0], sp=[0, 10, 0])
    c['sidestep'] = seq([(0, H), (4, coil, 'io'), (10, air_, 'out'), (16, at(air_, **wings(1.2, 0.72, -0.2), hips=[0, 0.98, 0]), 'io'), (19, touch, 'in'), (24, H, 'io', 'neutral')],
                        24, expr='neutral', plant=False, look=0.6, then='idle')

    # backdash: the same hop thrown backward, the wings beating forward to pull her away. 29
    lean = at(H, **wings(1.86, 0.66, -0.3, (0.4, 0.4, -0.82)), hips=[0, 0.8, 0.1], hr=[-14, 20, 0], sp=[0, 8, 0])
    back_ = at(H, **wings(1.3, 0.52, 0.54, (0.55, -0.2, 0.8)), hips=[0, 1.02, -0.1], hr=[-14, 30, 0], sp=[0, 14, 0], hd=[0, 0, 0],
               fr=dict(k=[-0.14, -0.42, 0.55], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.55, 0.3], pitch=40, knee=[0, 0, 1]))
    c['backdash'] = seq([(0, H), (5, lean, 'io'), (11, back_, 'out', 'angry'), (18, at(back_, **wings(1.66, 0.7, 0.1, (0.5, 0.2, 0.8)), hips=[0, 0.92, -0.06]), 'io'),
                         (23, touch, 'in'), (29, H, 'io', 'neutral')], 29, expr='neutral', plant=False, look=0.6, then='idle')

    # fireball: the far wing is drawn across and snapped out, and a feather leaves it. 16/7/20
    draw = at(H, l=(0.48, 1.46, -0.1), dl=[0.2, 0.3, -0.93], r=(-0.62, 1.2, 0.2), d=[-0.3, -0.2, -0.93], hips=[0, 0.8, -0.06], hr=[30, 14, 0], ch=[14, 4, 0], hd=[0, 8, 8])
    flick = at(draw, l=(0.1, 1.46, 0.9), dl=[-0.2, 0.1, 0.97], r=(-0.74, 1.3, -0.4), d=[-0.3, 0.2, -0.93], hips=[0, 0.76, 0.18], hr=[-26, 14, 0], ch=[-12, 2, 0], hd=[0, 6, -8],
               fr=dict(p=[-0.12, 0, 0.6], pitch=0), fl=dict(p=[0.16, 0, -0.24], pitch=44))
    c['fireball'] = seq([(0, H), (9, draw, 'io'), (16, flick, 'acc', 'shout'), (23, at(flick, l=(-0.06, 1.56, 0.82), dl=[-0.5, 0.3, 0.8]), 'out'),
                         (32, at(H, l=(0.34, 1.3, 0.46), dl=[0.0, 0.1, -0.99], hips=[0, 0.84, 0.06]), 'io'), (43, H, 'io', 'neutral')], 43, 16, 7, limb='handL', look=0.6)

    # finisher: both wings up and back, then she falls forward through them and the two blades come down together. 20/11/30
    rear = at(H, **wings(1.96, 0.6, -0.34, (0.3, 0.6, -0.74)), hips=[0, 0.98, -0.08], hr=[0, -10, 0], sp=[0, -12, 0], ch=[0, -12, 0], hd=[0, 14, 0],
              fr=dict(p=[-0.1, 0.16, 0.36], pitch=40))
    hit = at(H, **wings(1.1, 0.3, 0.72, (0.12, -0.7, 0.7)), hips=[0, 0.66, 0.3], hr=[0, 34, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 12, 0],
             fr=dict(p=[-0.14, 0, 0.82], pitch=0), fl=dict(p=[0.18, 0, -0.34], pitch=52, yaw=34))
    c['finisher'] = seq([(0, H), (12, rear, 'io'), (16, at(rear, hips=[0, 1.01, -0.08]), 'io'), (20, hit, 'acc', 'shout'), (31, at(hit, **wings(0.92, 0.46, 0.6, (0.3, -0.75, 0.59)), hips=[0, 0.62, 0.32]), 'out'),
                         (45, at(H, **wings(1.2, 0.66, -0.1), hips=[0, 0.8, 0.1]), 'io'), (61, H, 'io', 'neutral')], 61, 20, 11, limb='handL', plant=False, look=0.5)

    # flurry: left, right, left, right, the wings never still. A loop of 94 (eight cuts).
    def cut(side, h):
        if side == 'R':
            return at(H, r=(-0.14, h, 0.86), d=[0.6, 0.1, 0.8], l=(0.66, h + 0.14, -0.4), dl=[0.3, 0.3, -0.9], hips=[0, 0.76, 0.18], hr=[20, 18, 0], ch=[12, 4, 0])
        return at(H, l=(0.14, h, 0.86), dl=[-0.6, 0.1, 0.8], r=(-0.66, h + 0.14, -0.4), d=[-0.3, 0.3, -0.9], hips=[0, 0.76, 0.18], hr=[-24, 18, 0], ch=[-12, 4, 0])
    keys = [(0, cut('L', 1.3))]
    for i, (side, h) in enumerate((('R', 1.5), ('L', 1.2), ('R', 1.1), ('L', 1.55), ('R', 1.3), ('L', 1.05), ('R', 1.56), ('L', 1.3))):
        keys.append((int(round((i + 1) * 94 / 8.0)), cut(side, h), 'acc', 'shout'))
    keys[-1] = (94, keys[0][1], 'acc', 'shout')
    c['flurry'] = seq(keys, 94, expr='angry', limb='weapon', loop=True, fade=0.12, look=0.3)

    # the charge: she sinks on one talon and closes her wings round herself; only the eyes move. 132
    shroud = at(H, **wings(1.04, 0.4, 0.26, (0.1, -0.95, -0.3)), hips=[0, 0.62, -0.04], hr=[-10, 30, 0], sp=[0, 18, 0], ch=[0, 8, 0], hd=[0, 20, 0],
                fr=dict(p=[-0.14, 0.14, 0.14], pitch=55))
    c['ultCharge'] = seq([(0, H), (18, shroud, 'io', 'closed'), (36, at(shroud, hips=[0, 0.6, -0.05], hd=[0, 4, 10]), 'io', 'angry'), (90, at(shroud, hd=[14, 8, -12]), 'snap'),
                          (132, shroud, 'io', 'angry')], 132, expr='closed', fade=0.08, look=0.3)

    # ultSlam: a wing beat up, hang, and down talons first. 25/18/36
    c_ = at(H, **wings(1.78, 0.64, -0.3, (0.35, 0.5, -0.8)), hips=[0, 0.66, 0], hr=[0, 26, 0], sp=[0, 14, 0])
    top = at(H, **wings(1.96, 0.74, -0.1, (0.5, 0.5, -0.7)), hips=[0, 1.3, 0.02], hr=[0, -12, 0], hd=[0, 16, 0],
             fr=dict(k=[-0.16, -0.24, 0.55], pitch=20, knee=[0, 1, 0]), fl=dict(k=[0.16, -0.4, 0.3], pitch=30, knee=[0, 1, 0]))
    down = at(H, **wings(1.0, 0.76, -0.34, (0.3, -0.5, -0.81)), hips=[0, 0.64, 0.22], hr=[0, 26, 0], sp=[0, 14, 0], hd=[0, 14, 0],
              fr=dict(p=[-0.14, 0, 0.72], pitch=6), fl=dict(p=[0.18, 0, -0.26], pitch=46, yaw=34))
    c['ultSlam'] = seq([(0, H), (9, c_, 'io'), (18, top, 'out', 'shout'), (25, down, 'acc', 'shout'), (43, at(down, hips=[0, 0.62, 0.23]), 'out'),
                        (60, at(H, **wings(1.2, 0.68, -0.1), hips=[0, 0.8, 0.1]), 'io'), (79, H, 'io', 'neutral')], 79, 25, 18, limb='handR', plant=False, look=0.5)

    # the super: wings drawn back and trembling (loop), then thrown forward and held while the feathers pour
    bw = at(H, **wings(1.62, 0.66, -0.44, (0.35, 0.35, -0.87)), hips=[0, 0.74, -0.08], hr=[0, 14, 0], sp=[0, 6, 0], ch=[0, -4, 0], hd=[0, 8, 0])
    bw2 = at(bw, **wings(1.72, 0.7, -0.48, (0.35, 0.45, -0.82)), hips=[0, 0.72, -0.1])
    c['beamCharge'] = loop(lambda t: mix(bw, bw2, 0.5 - 0.5 * cos(TAU * t * 2)), 1.0)
    fw = at(H, **wings(1.46, 0.46, 0.66, (0.3, 0.1, 0.95)), hips=[0, 0.7, 0.2], hr=[0, 22, 0], sp=[0, 10, 0], ch=[0, 4, 0], hd=[0, 2, 0],
            fr=dict(p=[-0.16, 0, 0.66], pitch=0), fl=dict(p=[0.2, 0, -0.34], pitch=46, yaw=40))
    c['beamFire'] = seq([(0, bw), (7, fw, 'acc', 'shout'), (30, at(fw, hips=[0, 0.68, 0.18]), 'io'), (55, fw, 'io'), (85, at(fw, hips=[0, 0.69, 0.19]), 'io', 'angry'),
                         (110, H, 'io', 'neutral')], 110, 7, 78, limb='handR', look=0.3)

    # throw: the near talon snaps up and closes on their chest, one beat lifts her weight off it and she drives them down.
    # Grab at 7, gone at 26.
    seize = at(H, **wings(1.66, 0.74, -0.2, (0.45, 0.3, -0.84)), hips=[0.06, 0.94, 0.1], hr=[-6, -12, 0], hd=[0, 20, 0],
               fr=dict(k=[-0.08, 0.04, 0.96], pitch=20, knee=[0, 1, -0.2]), fl=dict(p=[0.14, 0, -0.14], yaw=60, pitch=20))
    hoist = at(H, **wings(2.0, 0.66, -0.3, (0.4, 0.55, -0.73)), hips=[0.04, 1.08, 0.06], hr=[0, -16, 0], hd=[0, 24, 0],
               fr=dict(k=[-0.1, 0.16, 0.9], pitch=10, knee=[0, 1, -0.3]), fl=dict(k=[0.14, -0.72, -0.2], pitch=55, knee=[0, 0, 1]))
    hurl = at(H, **wings(0.96, 0.74, -0.42, (0.3, -0.45, -0.84)), hips=[0.0, 0.66, 0.24], hr=[0, 28, 0], sp=[0, 16, 0], hd=[0, 14, 0],
              fr=dict(p=[-0.1, 0, 0.76], pitch=10), fl=dict(p=[0.16, 0, -0.22], pitch=46, yaw=34))
    c['throw'] = seq([(0, H), (7, seize, 'acc', 'shout'), (13, at(seize, hips=[0.06, 0.9, 0.12]), 'io'), (20, hoist, 'io', 'shout'), (27, hurl, 'acc', 'shout'),
                      (34, at(hurl, hips=[0, 0.62, 0.25]), 'out'), (48, H, 'io', 'neutral')], 48, 7, 5, limb='footR', plant=False, look=0.5)

    # getting up: from her back, one beat of the wings throws her onto one talon. 57
    flat = at(H, **wings(0.9, 0.72, -0.2, (0.5, -0.2, -0.84)), hips=[0, 0.36, -0.14], hr=[0, -36, 0], sp=[0, -8, 0], ch=[0, 6, 0], hd=[0, 16, 0],
              fr=dict(p=[-0.2, 0, 0.42]), fl=dict(p=[0.22, 0, 0.28]))
    cock = at(flat, **wings(1.3, 0.76, -0.5, (0.4, 0.3, -0.87)), hips=[0, 0.42, -0.1], hr=[0, -6, 0], hd=[0, 20, 0])
    pop = at(H, **wings(1.2, 0.56, 0.4, (0.5, -0.3, 0.8)), hips=[0, 1.12, 0.02], hr=[0, 10, 0], hd=[0, 6, 0],
             fr=dict(k=[-0.14, -0.5, 0.3], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.7, -0.1], pitch=50, knee=[0, 0, 1]))
    perch = at(H, **wings(1.14, 0.74, -0.2), hips=[0.04, 0.68, 0], hr=[-12, 24, 0], sp=[0, 12, 0], hd=[0, 4, 14])
    c['getup'] = seq([(0, flat, 'io', 'hurt'), (16, cock, 'io', 'angry'), (26, pop, 'out', 'shout'), (38, perch, 'in'), (46, at(perch, hips=[0.04, 0.72, 0], hd=[14, 2, -10]), 'snap'),
                      (57, H, 'io', 'neutral')], 57, expr='angry', plant=False, look=0.3, then='idle', fade=0.1)

    # intro: perched and folded; the head snaps to them; the wings open to their whole span and settle. 144
    perch2 = at(H, **wings(1.04, 0.36, -0.06, (0.1, -0.95, -0.3)), hips=[0, 0.58, -0.02], hr=[-30, 26, 0], sp=[0, 14, 0], ch=[0, 6, 0], hd=[-40, 14, 0])
    span = at(H, **wings(1.66, 0.84, -0.04, (0.6, 0.2, -0.77)), hips=[0, 0.92, 0], hr=[-30, 0, 0], sp=[0, -6, 0], ch=[0, -10, 0], hd=[0, -8, 0])
    c['intro'] = seq([(0, perch2, 'io', 'closed'), (42, at(perch2, hips=[0, 0.6, -0.02]), 'io', 'closed'), (48, at(perch2, hd=[10, 4, 14]), 'snap', 'neutral'), (70, at(perch2, hd=[8, 2, 14]), 'io'),
                      (84, at(perch2, **wings(0.98, 0.42, -0.2), hips=[0, 0.52, -0.02]), 'io', 'angry'), (94, span, 'acc', 'shout'), (112, at(span, hips=[0, 0.94, 0]), 'io'), (144, H, 'io', 'neutral')],
                     144, expr='neutral', fade=0.14, look=0.4, then='idle')

    # the double ultimate
    c['dualCharge'] = seq([(0, H), (16, shroud, 'io', 'angry'), (40, at(shroud, hips=[0, 0.6, -0.05]), 'io', 'angry')], 40, expr='angry', look=0.5)
    push_a = at(H, **wings(1.46, 0.42, 0.54, (0.35, 0.4, 0.85)), hips=[0, 0.7, -0.02], hr=[0, 26, 0], sp=[0, 12, 0], ch=[0, 6, 0],
                fr=dict(p=[-0.16, 0, 0.42], pitch=0), fl=dict(p=[0.22, 0, -0.46], pitch=44, yaw=44))
    push_b = at(push_a, **wings(1.42, 0.44, 0.56, (0.4, 0.3, 0.87)), hips=[0, 0.67, 0.02], hr=[0, 30, 0])
    c['dualLock'] = loop(lambda t: mix(push_a, push_b, 0.5 - 0.5 * cos(TAU * t * 4 / (130 / 60))), 130 / 60)
    fa = at(H, **wings(1.86, 0.66, -0.05, (0.5, 0.45, -0.74)), hips=[0, 0.95, 0], hr=[-10, 18, 0],
            fr=dict(k=[-0.16, -0.55, 0.25], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.18, -0.68, -0.2], pitch=50, knee=[0, 0, 1]))
    fb = at(fa, **wings(1.3, 0.78, -0.05, (0.5, 0.0, -0.86)), hips=[0, 0.98, 0])
    c['dualFall'] = loop(lambda t: mix(fa, fb, 0.5 - 0.5 * cos(TAU * t / (70 / 60))), 70 / 60, plant=False)
    land = at(H, **wings(1.2, 0.8, -0.2), hips=[0.04, 0.52, 0.02], hr=[-10, 30, 0], sp=[0, 16, 0], ch=[0, 8, 0], hd=[0, 10, 0],
              fr=dict(p=[-0.3, 0, 0.2], yaw=-20), fl=dict(p=[0.14, 0, -0.1], pitch=30))
    c['dualLand'] = seq([(0, fa), (7, land, 'acc', 'angry'), (17, at(land, hips=[0.04, 0.5, 0.02]), 'out'), (40, H, 'io', 'neutral')], 40, expr='angry', look=0.5, plant=False)


# ---- contact: the step that brings the blow onto the body, from 1.6 ticks before the strike to the end of the active part
# (eased in by the clip's own keys and out in the recovery). hips / fr / fl: metres in body space (x her left, y up, z ahead).
def touching(clip_, hips=(0, 0, 0), fr=(0, 0, 0), fl=(0, 0, 0), hold=False):
    S_, A_, _ = clip_['phases']
    early = S_ - 1.6 / 60
    keys = [list(k) for k in clip_['keys']]
    i = max(n for n, k in enumerate(keys) if k[0] <= S_ + 0.001)
    keys = [k for k in keys if not (early - 0.004 < k[0] < S_ - 0.001)]
    i = max(n for n, k in enumerate(keys) if k[0] <= S_ + 0.001)
    keys.insert(i, [early, list(keys[i][1]), keys[i][2], keys[i][3]])
    keys[i + 1][2] = 'lin'
    for k in keys:
        if not (early - 0.001 <= k[0] <= S_ + A_ + 0.001): continue
        p = list(k[1])
        a = math.radians(p[SPIN + 1])                  # the figure may be turned round at the time
        def local(d): return (d[0] * math.cos(a) - d[2] * math.sin(a), d[1], d[0] * math.sin(a) + d[2] * math.cos(a))
        for j, v in enumerate(hips): p[HIPS + j] += v   # the turn is about the pelvis: the hips themselves are not turned
        for f, d in ((FR, fr), (FL, fl)):
            d = [local([d[j] - hips[j] for j in range(3)])[j] + hips[j] for j in range(3)]
            if p[f + 7] > 0.5:                         # placed from the hip, in leg lengths
                for j in range(3): p[f + 8 + j] += (d[j] - hips[j]) / 0.85
            else:
                for j in range(3): p[f + j] += d[j]
        k[1] = p
    if hold:          # the bake leads the keys before the strike: pin the blow's pose just after it too
        i = max(n for n, k in enumerate(keys) if k[0] <= S_ + 0.001)
        keys.insert(i + 1, [S_ + 1.6 / 60, list(keys[i][1]), 'lin', keys[i][3]])
    clip_['keys'] = [tuple(k) for k in keys]


def moves():
    c = {}
    normals(c)
    air(c)
    ultimate(c)
    shared_clips(c)
    touching(c['sweep'], hips=(0.0, 0.0, 0.2), fr=(0.03, 0.12, 0.45), fl=(0.0, 0.0, 0.08))
    touching(c['uppercut'], hips=(0.0, 0.0, 0.2), fr=(0.0, 0.0, 0.2), fl=(0.0, 0.0, 0.14))
    touching(c['cross'], hold=True)          # fully out when the picture freezes on the hit
    touching(c['roundhouse'], hold=True)
    return c
