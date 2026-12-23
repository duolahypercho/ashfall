# HITMAN: economical and trained. Elbows in, eyes on the target, no wasted travel. Every change of weapon is a real
# reach: the rifle is let go onto its sling at the right hip, the knife comes out of the chest sheath, the pistol is
# cross-drawn from the left hip, the bazooka comes off the back.
from kit import *
import rig
from poses import HIPS, HR, HD, HL, HRH, FL, FR, WR, WL

F = 1.0 / 60.0
# The stance everything starts from and comes home to: bladed, rifle at the low ready, right hand on the grip with the
# finger along the frame, left hand under the handguard, elbows in, muzzle at the ground in front of the opponent.
G = pose(RAIKEN, hips=[0, 0.89, 0.0], hr=[-38, 5, 0], sp=[-6, 5, 0], ch=[-6, 4, 0], hd=[0, 7, 0],
         R=dict(p=[0.04, -0.41, 0.34], e=[-0.8, -0.6, -0.6], palm=[1, 0, 0], c=[0.8, 0.85], idx=-0.8),
         L=dict(p=[-0.40, -0.55, 0.50], e=[0.5, -1, 0.0], palm=[-0.2, 1, 0], c=[0.7, 0.75]),
         fr=dict(p=[-0.14, 0, 0.32], yaw=-6, pitch=0), fl=dict(p=[0.18, 0, -0.24], yaw=42, pitch=4),
         W=dict(d=[0.22, -0.42, 0.88], two=1, lpos=0.32))
V = rig.V
_solver = rig.Solver(); _solver.joined = True
RIFLE, KNIFE, PISTOL, ZOOKA, EMPTY = 'rifle', 'knife', 'pistol', 'bazooka', ''


def holds(*e):
    """(tick, what is in the right hand) pairs."""
    return [[t * F, {'weaponR': h, 'weaponL': ''}] for t, h in e]


def turn(p, yaw):
    """The whole pose turned about the vertical axis (yaw + = to his left)."""
    a = list(p)
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))

    def rot(o):
        x, z = a[o], a[o + 2]
        a[o] = x * c + z * s; a[o + 2] = -x * s + z * c
    rot(HIPS); a[HR] += yaw; a[HD] += yaw
    for h in (HL, HRH):
        rot(h); rot(h + 3); rot(h + 6)
    for f in (FL, FR):
        rot(f); a[f + 3] += yaw; rot(f + 8); rot(f + 11)
    rot(WR); rot(WL)
    return a


def grip_at(p, bone, off):
    """The right hand's grip put exactly at a point fixed to the trunk (bone, offset in that bone's axes, metres)."""
    a = pose(p)
    s = rig.SIDES[1]
    for _ in range(14):
        _solver.solve(list(a))
        i = rig.IDX[bone]
        want = _solver.p[i] + _solver.q[i] @ V(*off)
        miss = want - _solver.p[s.weapon]
        if miss.length < 0.008: break
        for k in range(3): a[HRH + k] += miss[k] / (s.l1 + s.l2) * 0.7
    return a


def trunk_dir(p, bone, d):
    """A direction fixed to the trunk, in body space."""
    _solver.solve(list(p))
    return list(_solver.q[rig.IDX[bone]] @ V(*d))


def at_sling(p, **kw):
    """The rifle where it hangs, the hand on its grip: the moment to let go or to take it up."""
    a = pose(p, dict(R=dict(e=[-0.5, -0.1, -1], palm=[1, 0, 0], c=[0.75, 0.85]), W=dict(two=0)), **kw)
    a = pose(a, W=dict(d=trunk_dir(a, 'hips', [-0.22, -0.92, 0.32])))
    return grip_at(a, 'hips', [-0.27, 0.30, 0.02])


def at_sheath(p, **kw):
    """The knife's grip in the chest sheath."""
    a = pose(p, dict(R=dict(e=[-1, -0.7, 0.1], palm=[0, 0, -1], c=[0.85, 0.9]), W=dict(two=0)), **kw)
    a = pose(a, W=dict(d=trunk_dir(a, 'chest', [0.0, -1, 0.05])))
    return grip_at(a, 'chest', [0.07, 0.17, 0.165])


def at_holster(p, **kw):
    """The pistol's grip at the left hip: a cross draw."""
    a = pose(p, dict(R=dict(e=[-0.6, -0.1, 0.8], palm=[0, 0, -1], c=[0.85, 0.9]), W=dict(two=0)), **kw)
    a = pose(a, W=dict(d=trunk_dir(a, 'hips', [0.1, -0.8, 0.6])))
    return grip_at(a, 'hips', [0.19, 0.07, 0.09])


def at_back(p, **kw):
    """The bazooka's grip behind the back."""
    a = pose(p, dict(R=dict(e=[-1, 0.2, -0.5], palm=[0, 0, 1], c=[0.8, 0.9]), W=dict(two=0)), **kw)
    a = pose(a, W=dict(d=trunk_dir(a, 'chest', [0.55, 0.83, -0.05])))
    return grip_at(a, 'chest', [-0.14, -0.14, -0.22])


def hit(n, strike, active=4):
    return (strike * F, active * F, (n - strike - active) * F)


def move(n, strike, keys, active=4, **o):
    """A move or a part of the ultimate: exactly n ticks, the (first) strike on its tick."""
    o.setdefault('look', 0.6); o.setdefault('fade', 0.07)
    if strike: o['phases'] = hit(n, strike, active)
    return clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=n * F, **o)


def _closest(a, b, c, d):
    """Nearest points of the segments ab and cd, and how far along ab."""
    u, v, w = b - a, d - c, a - c
    A, B, C, D, E = u.dot(u), u.dot(v), v.dot(v), u.dot(w), v.dot(w)
    den = A * C - B * B
    s = max(0.0, min(1.0, (B * E - C * D) / den)) if den > 1e-9 else 0.0
    t = max(0.0, min(1.0, (B * s + E) / C)) if C > 1e-9 else 0.0
    s = max(0.0, min(1.0, (B * t - D) / A))
    return a + u * s, c + v * t, s


def stood(p):
    """The solved figure as the bake will place it: with the hips moved over the support, as bake.balance does."""
    import bake
    _solver.solve(list(p))
    pts = [V(*x) for x in _solver.p]
    q = _solver.q[rig.IDX['hips']].copy()
    feet = [(pts[rig.IDX['foot' + a]] + pts[rig.IDX['toe' + a]]) * 0.5 for k, a in enumerate('LR') if _solver.contacts[k]]
    if feet:
        com = V(0, 0, 0)
        for a, b, m in bake.MASS: com += (pts[rig.IDX[a]] + pts[rig.IDX[b]]) * (0.5 * m)
        com /= sum(m for _, _, m in bake.MASS)
        if len(feet) == 1: want, k = feet[0], 0.55
        else:
            ab = feet[1] - feet[0]; ab.y = 0
            t = (com - feet[0]).dot(ab) / max(ab.length_squared, 1e-6)
            want, k = feet[0] + ab * min(0.82, max(0.18, t)), 0.4
        dx, dz = (want.x - com.x) * k, (want.z - com.z) * k
        n = math.hypot(dx, dz)
        if n > 0.13: dx, dz = dx * 0.13 / n, dz * 0.13 / n
        for v_ in pts: v_.x += dx; v_.z += dz
    return pts, q


def clear_of_legs(pos, d, pts, q):
    """The hanging rifle pushed off the hips and legs, always outward on its own (right) side."""
    right = q @ V(-1, 0, 0)
    P = lambda n: pts[rig.IDX[n]]
    caps = [(P('hips') - right * 0.05, P('hips') + right * 0.05, 0.14), (P('spine'), P('chest'), 0.14)]
    for a in 'LR': caps += [(P('thigh' + a), P('shin' + a), 0.095), (P('shin' + a), P('foot' + a), 0.07)]
    pos, d = pos.copy(), d.copy()
    for _ in range(30):
        worst = None
        for a, b, r in caps:
            x, y, t = _closest(pos - d * 0.30, pos + d * 0.62, a, b)
            depth = r + 0.04 - (x - y).length
            if depth > 0 and (worst is None or depth > worst[0]): worst = (depth, x - y, t)
        if not worst: break
        depth, away, t = worst
        n = away.normalized() if away.length > 1e-4 else right
        n = (n * 0.5 + right * (0.8 if n.dot(right) > -0.3 else 1.6)).normalized()
        pos += n * depth * 0.55
        d = (d + n * depth * (t - 0.33) * 2.0).normalized()
    return pos, d


def slung(c, off, on=None):
    """The rifle let go at `off` seconds swings down on its sling to the right hip, and swings up into the hand again
    by `on`. It is a free object of the clip while the hand does not have it."""
    keys = c['keys']

    def hand(p):
        _solver.solve(list(p))
        return V(*_solver.p[rig.SIDES[1].weapon]), V(p[WR], p[WR + 1], p[WR + 2]).normalized()

    def hang(p):
        pts, q = stood(p)
        # muzzle down, back and out: the thigh swings forward past it
        d = (q @ V(-0.46, -0.86, 0.22)).normalized()
        return pts[rig.IDX['hips']] + q @ V(-0.29, 0.16, -0.02) - d * 0.16, d

    before = [k for k in keys if k[0] < off - 1e-4]
    start = hand(before[-1][1]) if before else None
    end = hand([k for k in keys if k[0] >= on - 1e-4][0][1]) if on is not None else None
    out = []
    for t, p, ease, expr in keys:
        h = hang(p)
        live = off - 1e-4 <= t and (on is None or t < on - 1e-4)
        s = max(0.0, t - off)
        a = start if start else h
        u = sm(s / 0.16)
        pos = a[0].lerp(h[0], u); d = a[1].lerp(h[1], u).normalized()
        swing = 0.45 * sin(s * 17.0) * math.exp(-s * 4.0) if start else 0.0
        if end:
            v = sm((t - (on - 0.12)) / 0.10)
            pos = pos.lerp(end[0], v); d = d.lerp(end[1], v).normalized()
            swing *= 1.0 - v
        if live and (s > 0.05 or not start): pos, d = clear_of_legs(pos, d, *stood(p))
        elif live: pos, d = clear_of_legs(pos, d, *stood(p)) if s > 0.001 else (pos, d)
        yaw = math.degrees(math.atan2(d.x, d.z)) if math.hypot(d.x, d.z) > 0.02 else 0.0
        pitch = math.degrees(math.asin(max(-1.0, min(1.0, -d.y)))) + math.degrees(swing)
        out.append((t, pose(p, prop1=dict(p=list(pos), r=[yaw, pitch, 0], s=1.0 if live else 0.0)), ease, expr))
    c['keys'] = out
    c['props'] = {'prop1': 'rifle'}
    return c


def fr(x=-0.14, z=0.34, lift=0.0, **o): return dict(p=[x, lift, z], **o)
def fl(x=0.18, z=-0.24, lift=0.0, **o): return dict(p=[x, lift, z], **o)
def rifle(d, two=1, lpos=0.34): return dict(d=d, two=two, lpos=lpos)
def blade(d): return dict(d=d, two=0)


GUARD = dict(p=[-0.10, 0.02, 0.50], e=[0.7, -1, 0.0], palm=[-0.4, -0.1, 0.9], c=[0.25, 0.4])        # the free hand, open, up
LOW = dict(p=[-0.02, -0.22, 0.56], e=[0.8, -0.8, 0.0], palm=[-0.3, -0.9, 0.2], c=[0.35, 0.5])


def ready():
    """Empty hands, the rifle hanging: what stands between two weapons."""
    return pose(G, R=dict(p=[0.02, -0.66, 0.40], e=[-1, -0.3, -0.5], palm=[1, 0, 0], c=[0.5, 0.6], idx=0), L=dict(LOW), W=dict(on=0, two=0))


def moves():
    c = {}
    locomotion(c); lights(c); blows(c); air(c); ult(c); everything(c)
    return c


def locomotion(c):
    c['idle'] = alive(G, 5.4, weapon=0.035, depth=0.018, chest=2.6, shift=0.024, hands=0.012)
    c['walkF'] = stance_gait(G, 2.9, amp=0.27, lift=0.06, bob=0.016, sway=0.008, lean=3, heel=2)
    c['walkB'] = stance_gait(G, 2.8, amp=0.25, lift=0.055, bob=0.014, sway=0.006, lean=-1, heel=2, push=8)
    # the rifle held in close across the body, muzzle down: the shoulders turn, the arms do not pump
    c['run'] = weapon_run(G, lambda s, k, o: (o.__setitem__(HRH + 1, o[HRH + 1] + k * 0.018), o.__setitem__(WR + 1, o[WR + 1] + k * 0.03)),
                          speed=6.6, turn=6, lean=20,
                          R=dict(p=[0.10, -0.42, 0.28], e=[-0.8, -0.5, -0.7], palm=[1, 0, 0], c=[0.8, 0.85], idx=-0.8), W=rifle([0.48, -0.40, 0.78], 1, 0.30))


def lights(c):
    # ---- far jab: a short thrust with the muzzle, both hands on the rifle, the whole weight behind it ------------------
    thrust = pose(G, hips=[0.0, 0.825, 0.20], hr=[-22, 12, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[0, 10, 0],
        R=dict(p=[0.26, -0.20, 0.70], e=[-1, -0.7, -0.2]), W=rifle([0.0, 0.03, 1]), fr=fr(z=0.60), fl=fl(pitch=36, yaw=34))
    c['jab'] = attack(G, (6 * F, 3 * F, 11 * F), limb='weapon', over=0.04, expr='angry', settle=0.0, hold=holds((0, RIFLE)),
        anti=dict(hips=[0.0, 0.875, -0.05], hr=[-42, 4, 0], R=dict(p=[-0.02, -0.44, 0.34]), W=rifle([0.24, -0.34, 0.91])),
        chamber=dict(hips=[0.0, 0.865, -0.07], R=dict(p=[-0.06, -0.40, 0.34], e=[-1, -0.5, -0.6]), W=rifle([0.22, -0.20, 0.95])),
        back=dict(hips=[0.0, 0.875, 0.04]),
        strike=dict(hips=[0.0, 0.825, 0.20], hr=[-22, 12, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[0, 10, 0],
            R=dict(p=[-0.02, -0.22, 0.76], e=[-1, -0.7, -0.2]), W=rifle([0.16, 0.02, 0.99]), fr=fr(z=0.60, pitch=0), fl=fl(pitch=36, yaw=34)))

    # ---- far cross: the butt comes round. The muzzle goes back past his left shoulder, the stock leads -----------------
    wind = pose(G, hips=[-0.02, 0.85, -0.05], hr=[-48, 6, -3], sp=[-10, 4, 0], ch=[-12, 3, 0], hd=[0, 8, 0],
        R=dict(p=[-0.28, -0.28, 0.40], e=[-1, -0.5, -0.4]), W=rifle([0.35, 0.10, 0.93]), fr=fr(z=0.36, lift=0.03))
    turn_ = pose(G, hips=[0.0, 0.83, 0.08], hr=[-8, 9, 0], sp=[0, 6, 0], ch=[4, 4, 0], hd=[0, 10, 0],
        R=dict(p=[0.06, -0.10, 0.60], e=[-1, -0.6, 0]), W=rifle([0.96, 0.22, 0.14]), fr=fr(z=0.50, lift=0.04), fl=fl(pitch=30, yaw=30))
    butt = pose(G, hips=[0.02, 0.805, 0.20], hr=[22, 13, 3], sp=[10, 8, 2], ch=[14, 6, 2], hd=[0, 12, 0],
        R=dict(p=[0.30, -0.06, 0.78], e=[-1, -0.2, 0]), W=rifle([0.62, 0.20, -0.76]), fr=fr(z=0.62), fl=fl(z=-0.18, pitch=46, yaw=18))
    c['cross'] = move(24, 8, [(0, G, 'io', 'neutral'), (4, wind, 'io', 'angry'), (6, turn_, 'in', 'angry'), (8, butt, 'out', 'shout'), (11, pose(butt, hips=[0.02, 0.80, 0.22], W=rifle([0.70, 0.16, -0.69])), 'out', 'shout'),
                              (16, turn_, 'io', 'angry'), (20, pose(mix(turn_, G, 0.7), W=rifle([0.5, -0.1, 0.86])), 'io', 'neutral'), (24, G, 'io', 'neutral')],
        limb='weapon', active=3, hold=holds((0, RIFLE)))

    # ---- close jab: let the rifle go, knife out of the sheath, one flat slash across ----------------------------------
    grab = at_sheath(G, hips=[0.0, 0.855, 0.02], hr=[10, 6, 0], ch=[8, 4, 0], hd=[0, 8, 0], L=GUARD)
    cock = pose(grab, hips=[0.0, 0.85, 0.05], hr=[-30, 7, 0], sp=[-6, 4, 0], ch=[-14, 3, 0],
        R=dict(p=[-0.30, 0.42, 0.22], e=[-1, -0.3, -0.2], palm=[0, -1, 0], c=[0.9, 0.95]), W=blade([0.0, 0.96, -0.28]), L=GUARD, fr=fr(z=0.42, lift=0.03))
    # a high diagonal cut in the plane the camera sees: up over the shoulder, through the face, down across the ribs
    slash = pose(cock, hips=[0.0, 0.815, 0.18], hr=[6, 12, 0], sp=[6, 6, 0], ch=[10, 5, 0], hd=[0, 12, 0],
        R=dict(p=[0.20, 0.06, 0.96], e=[-1, -0.7, 0]), W=blade([0.02, 0.72, 0.70]), L=dict(p=[0.16, -0.04, 0.34], e=[1, -0.7, -0.2]),
        fr=fr(z=0.60), fl=fl(pitch=38, yaw=30))
    across = pose(slash, hips=[0.0, 0.795, 0.20], hr=[24, 16, 0], ch=[16, 8, 0], R=dict(p=[0.40, -0.52, 0.64], e=[-0.9, -0.8, 0.0]), W=blade([0.10, -0.55, 0.83]))
    back = pose(grab, hips=[0.0, 0.855, 0.03], hr=[-6, 6, 0], R=dict(p=[0.08, -0.34, 0.52], e=[-1, -0.6, -0.3]), W=blade([0.1, 0.2, 0.97]), L=GUARD)
    put = at_sheath(G, hips=[0.0, 0.865, 0.0], hr=[2, 4, 0], ch=[4, 3, 0], L=LOW)
    up = pose(mix(put, G, 0.75), W=dict(two=0))
    c['jabC'] = slung(move(20, 6, [(0, G, 'io', 'neutral'), (2, grab, 'io', 'angry'), (4, cock, 'io', 'angry'), (6, slash, 'acc', 'shout'),
                             (9, across, 'out', 'shout'), (11, put, 'io', 'neutral'), (15, up, 'io', 'neutral'), (20, G, 'io', 'neutral')],
        limb='weapon', active=3, hold=holds((0, RIFLE), (1, EMPTY), (3, KNIFE), (16, EMPTY), (19, RIFLE))), 2 * F, 19 * F)

    # ---- close cross: the knife turned over in the fist, elbow high, driven down and in --------------------------------
    high = pose(back, hips=[0.0, 0.875, -0.03], hr=[-38, 0, 0], sp=[-8, -4, 0], ch=[-12, -5, 0], hd=[0, 10, 0],
        R=dict(p=[-0.14, 0.44, 0.38], e=[-1, -0.1, 0.0], palm=[0, -0.5, 1], c=[0.9, 0.95]), W=blade([0.0, -0.45, 0.89]), L=GUARD, fr=fr(z=0.40, lift=0.03))
    stab = pose(back, hips=[0.0, 0.79, 0.22], hr=[24, 17, 0], sp=[10, 10, 0], ch=[14, 8, 0], hd=[0, 14, 0],
        R=dict(p=[0.20, -0.14, 0.90], e=[-1, 0.3, -0.1], palm=[0.3, -1, 0]), W=blade([0.0, -0.72, 0.69]), L=dict(p=[0.14, -0.14, 0.40], e=[1, -0.6, -0.2]),
        fr=fr(z=0.64), fl=fl(pitch=42, yaw=26))
    c['crossC'] = slung(move(24, 8, [(0, across, 'io', 'angry'), (5, high, 'io', 'angry'), (8, stab, 'acc', 'shout'), (10, pose(stab, hips=[0.0, 0.775, 0.24]), 'out', 'shout'),
                               (13, put, 'io', 'neutral'), (18, up, 'io', 'neutral'), (24, G, 'io', 'neutral')],
        limb='weapon', active=3, hold=holds((0, KNIFE), (18, EMPTY), (23, RIFLE))), 0.0, 23 * F)


def blows(c):
    hugged = dict(R=dict(p=[0.22, -0.38, 0.50], e=[-1, -0.6, -0.2]), W=rifle([0.55, 0.42, 0.72]))

    # ---- low kick: the heel stamped into the knee, the rifle never moves off the target -----------------------------------
    c['roundhouse'] = attack(G, (11 * F, 4 * F, 17 * F), limb='footR', over=0.05, expr='angry', hold=holds((0, RIFLE)),
        anti=dict(hips=[0.07, 0.875, -0.04], hr=[-10, 3, -3], fl=fl(x=0.15, z=-0.12, yaw=56, pitch=8), fr=fr(z=0.22, lift=0.10, pitch=22), **hugged),
        chamber=dict(hips=[0.08, 0.885, -0.02], hr=[28, -3, -8], fr=dict(k=[-0.20, -0.52, 0.30], pitch=-6, yaw=-34, knee=[-0.2, 0.3, 1]), fl=fl(x=0.13, z=-0.08, yaw=66, pitch=10)),
        strike=dict(hips=[0.05, 0.85, 0.12], hr=[44, -8, -12], sp=[-8, 2, -2], ch=[-20, 4, -2], hd=[0, 12, -4],
            fr=dict(k=[0.0, -0.66, 0.74], pitch=-14, yaw=-52, knee=[-0.2, 0.3, 1]), fl=fl(x=0.11, z=-0.05, yaw=80, pitch=6)),
        back=dict(hips=[0.03, 0.87, 0.02], hr=[-4, 2, -3], sp=[-6, 4, 0], ch=[-8, 3, 0], hd=[0, 6, 0], fr=fr(z=0.40, lift=0.05, pitch=8), fl=fl(yaw=48, pitch=6)))

    # ---- leg sweep: drop, the rifle drawn in and up out of the way, the lead leg reaps a short arc -------------------------
    low = pose(G, hips=[0.08, 0.49, -0.12], hr=[-10, 20, 8], sp=[0, 14, 4], ch=[0, 8, 0], hd=[0, 12, 0],
        fl=dict(p=[0.16, 0, -0.14], yaw=36, pitch=50, knee=[0.4, 0, 1]), R=dict(p=[0.14, -0.28, 0.54], e=[-1, -0.6, -0.2]), W=rifle([0.62, 0.52, 0.58]))
    out_ = pose(low, hr=[-42, 16, 8], fr=dict(k=[-0.60, -0.45, 0.52], pitch=12, yaw=-50, knee=[-0.4, 1, 0.2]))
    reap = pose(low, hr=[18, 18, 6], fr=dict(k=[-0.10, -0.47, 0.87], pitch=8, yaw=10, knee=[0, 1, 0.2]), sp=[-8, 12, 2], ch=[-12, 6, 0])
    past = pose(low, hr=[52, 18, 6], fr=dict(k=[0.34, -0.46, 0.76], pitch=10, yaw=40, knee=[0, 1, 0.2]), sp=[-14, 12, 2], ch=[-20, 6, 0])
    drop = pose(G, hips=[0.05, 0.66, -0.08], hr=[-36, 16, 4], hd=[0, 10, 0], R=dict(p=[-0.32, -0.40, 0.44], e=[-1, -0.5, -0.4]), W=rifle([0.45, -0.1, 0.89]), fl=fl(pitch=40))
    c['sweep'] = move(38, 11, [(0, G, 'io', 'neutral'), (5, drop, 'io', 'angry'), (8, out_, 'io', 'angry'), (11, reap, 'acc', 'shout'), (15, past, 'out', 'shout'),
                               (21, pose(low, hr=[36, 16, 4], fr=dict(k=[0.0, -0.62, 0.48], pitch=20, yaw=10, knee=[0, 1, 0.5])), 'io', 'angry'),
                               (29, pose(drop, hips=[0.02, 0.76, -0.02], hr=[-20, 10, 0]), 'io', 'angry'), (38, G, 'io', 'neutral')],
        limb='footR', hold=holds((0, RIFLE)), plant=False)

    # ---- elbow drop: the rifle onto the sling, a hop, the right elbow comes down with the whole body ---------------------
    sling = pose(G, hips=[0.0, 0.83, -0.04], hr=[-24, 12, 0], L=GUARD, R=dict(p=[-0.30, -0.44, 0.20], e=[-1, -0.2, -0.8], c=[0.9, 0.95], idx=0), W=dict(on=0, two=0))
    rise = pose(sling, hips=[0.0, 0.99, 0.04], hr=[-42, -10, 0], sp=[-8, -10, 0], ch=[-10, -12, 0], hd=[0, 14, 0], W=dict(on=0),
        R=dict(p=[0.04, 0.30, -0.06], e=[-0.35, 1, 0.6], palm=[0.6, 0, 0.6], c=[0.9, 0.95]), L=dict(p=[-0.02, 0.16, 0.70], e=[0.8, -0.8, 0], palm=[0, -1, 0], c=0.2),
        fr=dict(p=[-0.12, 0.22, 0.46], pitch=20), fl=fl(z=-0.14, pitch=58))
    drop = pose(rise, hips=[0.0, 0.68, 0.22], hr=[30, 20, 4], sp=[14, 10, 0], ch=[16, 6, 0], hd=[0, 10, 0],
        R=dict(p=[-0.24, 0.14, 0.14], e=[-0.05, -0.3, 1], palm=[0, -1, -0.3], c=[0.9, 0.95]), L=dict(p=[0.34, -0.42, 0.22], e=[1, -0.5, -0.4], c=0.6),
        fr=fr(z=0.66), fl=fl(z=-0.20, pitch=56, yaw=30))
    up = pose(G, hips=[0.0, 0.86, 0.02], W=dict(two=0), R=dict(p=[0.0, -0.46, 0.36]), L=LOW)
    c['axekick'] = slung(move(42, 19, [(0, G, 'io', 'neutral'), (5, sling, 'io', 'angry'), (9, pose(sling, hips=[0.0, 0.76, -0.04], R=dict(p=[-0.36, -0.36, 0.08])), 'io', 'angry'),
                                 (15, rise, 'out', 'angry'), (19, drop, 'acc', 'shout'), (23, pose(drop, hips=[0.0, 0.62, 0.26]), 'out', 'shout'),
                                 (27, pose(mix(drop, G, 0.6), R=dict(p=[-0.14, -0.52, 0.42], e=[-1, -0.5, -0.4])), 'io', 'angry'), (31, up, 'io', 'neutral'), (34, G, 'io', 'neutral'), (42, G, 'io', 'neutral')],
        limb='handR', hold=holds((0, RIFLE), (4, EMPTY), (38, RIFLE)), plant=False), 5 * F, 38 * F)

    # ---- heavy: the stock smashed into them, then the pistol, once, into the same spot ---------------------------------
    cock = pose(G, hips=[-0.02, 0.87, -0.10], hr=[-34, 0, -4], sp=[-8, -4, 0], ch=[-10, -6, 0], hd=[0, 10, 0],
        R=dict(p=[-0.48, -0.14, 0.26], e=[-1, -0.3, -0.4]), W=rifle([0.30, 0.55, 0.78]), fr=fr(z=0.40, lift=0.05), fl=fl(z=-0.32))
    swing = pose(G, hips=[0.0, 0.85, 0.10], hr=[-10, 10, 0], ch=[4, 4, 0], hd=[0, 10, 0],
        R=dict(p=[0.02, 0.06, 0.58], e=[-1, -0.4, 0]), W=rifle([0.93, 0.34, 0.14]), fr=fr(z=0.58, lift=0.05), fl=fl(pitch=30, yaw=30))
    smash = pose(G, hips=[0.02, 0.76, 0.28], hr=[28, 22, 4], sp=[12, 12, 2], ch=[16, 10, 2], hd=[0, 16, 0],
        R=dict(p=[0.34, -0.12, 0.76], e=[-1, -0.1, 0]), W=rifle([0.60, 0.34, -0.72]), fr=fr(z=0.76), fl=fl(z=-0.14, pitch=52, yaw=18))
    draw = at_holster(G, hips=[0.0, 0.83, 0.14], hr=[-30, 10, 0], ch=[-10, 6, 0], L=GUARD)
    aim = pose(G, hips=[0.0, 0.83, 0.16], hr=[-20, 8, 0], sp=[-4, 6, 0], ch=[-6, 4, 0], hd=[0, 10, -4],
        R=dict(p=[0.30, -0.06, 0.84], e=[-1, -0.8, 0], palm=[1, 0, 0], c=[0.85, 0.9], idx=-0.4), W=rifle([0.0, -0.02, 1], 1, -0.02), L=dict(e=[0.8, -1, 0]))
    bang = pose(aim, hips=[0.0, 0.84, 0.12], ch=[-6, -5, 0], hd=[0, 4, -4], R=dict(p=[0.30, 0.04, 0.72], idx=-0.1), W=rifle([0.0, 0.42, 0.91], 1, -0.02))
    hol = at_holster(G, hips=[0.0, 0.85, 0.08], hr=[-28, 8, 0], L=GUARD)
    up = pose(G, hips=[0.0, 0.875, 0.02], W=dict(two=0), R=dict(p=[0.10, -0.44, 0.40]), L=LOW)
    c['heavy'] = slung(move(42, 16, [(0, G, 'io', 'neutral'), (4, pose(mix(G, cock, 0.5), R=dict(p=[-0.30, -0.28, 0.46])), 'io', 'angry'), (8, cock, 'io', 'angry'), (13, swing, 'in', 'angry'), (16, smash, 'out', 'shout'), (19, pose(smash, hips=[0.02, 0.75, 0.30]), 'out', 'shout'),
                               (21, pose(smash, R=dict(p=[0.06, -0.22, 0.74])), 'io', 'angry'), (23.5, draw, 'io', 'angry'), (25, aim, 'io', 'angry'), (26, bang, 'snap', 'shout'), (28, aim, 'io', 'angry'),
                               (31, pose(aim, R=dict(p=[0.22, -0.40, 0.48]), W=rifle([0.3, -0.5, 0.81], 0, -0.02), L=GUARD), 'io', 'neutral'), (36, pose(mix(G, aim, 0.15), W=dict(two=0)), 'io', 'neutral'), (42, G, 'io', 'neutral')],
        limb='weapon', hold=holds((0, RIFLE), (22, EMPTY), (26, PISTOL), (36, EMPTY), (40, RIFLE))), 23 * F, 40 * F)

    # ---- uppercut: knife from the hip, up through the chin -------------------------------------------------------------
    grab = at_sheath(G, hips=[0.02, 0.76, 0.02], hr=[0, 14, 0], sp=[0, 10, 0], hd=[0, 8, 0], L=GUARD)
    hip = pose(grab, hips=[0.02, 0.68, 0.02], hr=[-44, 16, 4], sp=[-8, 14, 0], ch=[-10, 10, 0], hd=[0, 6, 0],
        R=dict(p=[-0.22, -0.82, 0.14], e=[-1, -0.1, -0.8], palm=[0, 0, 1], c=[0.9, 0.95]), W=blade([0.0, -0.15, 1]), L=GUARD, fr=fr(z=0.44), fl=fl(pitch=24))
    rip = pose(grab, hips=[0.0, 0.92, 0.18], hr=[18, -4, 0], sp=[4, -8, 0], ch=[8, -10, 0], hd=[0, -6, 0],
        R=dict(p=[0.26, 0.28, 0.74], e=[-0.5, -1, 0.2], palm=[0, 0, -1]), W=blade([0.0, 0.96, 0.26]), L=dict(p=[0.40, -0.48, 0.16], e=[1, -0.4, -0.6], c=0.8),
        fr=fr(z=0.56, pitch=26), fl=fl(z=-0.14, pitch=50, yaw=28))
    peak = pose(rip, hips=[0.0, 0.95, 0.17], R=dict(p=[0.16, 0.68, 0.52]), W=blade([-0.05, 0.98, -0.1]), ch=[10, -13, 0], hd=[0, -14, 0])
    down = pose(grab, hips=[0.0, 0.84, 0.08], hr=[-12, 8, 0], R=dict(p=[0.12, -0.10, 0.54], e=[-1, -0.8, -0.2]), W=blade([0.2, 0.5, 0.85]), L=GUARD)
    put = at_sheath(G, hips=[0.0, 0.865, 0.02], hr=[2, 4, 0], ch=[4, 3, 0], L=GUARD)
    up = pose(mix(put, G, 0.7), W=dict(two=0))
    c['uppercut'] = slung(move(38, 10, [(0, G, 'io', 'neutral'), (3, grab, 'io', 'angry'), (7, hip, 'io', 'angry'), (10, rip, 'acc', 'shout'),
                                  (14, peak, 'out', 'shout'), (18, pose(peak, hips=[0.0, 0.93, 0.15]), 'io', 'angry'), (22, down, 'io', 'angry'), (26, put, 'io', 'neutral'),
                                  (29, up, 'io', 'neutral'), (31, G, 'io', 'neutral'), (38, G, 'io', 'neutral')],
        limb='weapon', active=5, hold=holds((0, RIFLE), (2, EMPTY), (4, KNIFE), (30, EMPTY), (35, RIFLE))), 3 * F, 35 * F)


def air(c):
    fly = pose(G, hips=[0, 0.95, 0], hr=[-22, 8, 0], sp=[-4, 8, 0],
        fr=dict(k=[-0.08, -0.46, 0.42], pitch=26, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.62, -0.24], pitch=50, knee=[0, 0, 1]))

    # ---- air light: the knife, one straight stab ------------------------------------------------------------------------
    grab = at_sheath(fly, hr=[6, 8, 0], L=GUARD)
    cock = pose(grab, hr=[-34, 6, 0], ch=[-14, 4, 0], R=dict(p=[-0.14, -0.14, 0.24], e=[-1, -0.4, -0.7], palm=[0, -1, 0]), W=blade([0.1, -0.2, 0.97]), L=GUARD)
    stab = pose(grab, hr=[30, 24, 0], sp=[8, 10, 0], ch=[14, 8, 0], hd=[0, 20, 0], R=dict(p=[0.20, -0.40, 0.92], e=[-1, -0.1, -0.2], palm=[0, -1, 0]), W=blade([0.0, 0.10, 0.99]),
        L=dict(p=[0.46, -0.14, 0.26], e=[1, -0.6, -0.3]), fr=dict(k=[-0.08, -0.72, -0.04]), fl=dict(k=[0.14, -0.36, -0.50]))
    put = at_sheath(fly, hr=[0, 8, 0], L=GUARD)
    # the rifle is swung out to the side first, so it never falls through the raised leg
    fling = dict(R=dict(p=[-0.46, -0.36, 0.30], e=[-1, -0.3, -0.6]), W=rifle([-0.55, -0.35, 0.76], 0))
    c['airPunch'] = slung(move(21, 6, [(0, fly, 'io', 'neutral'), (1, pose(fly, **fling), 'out', 'angry'), (3, grab, 'io', 'angry'), (4, cock, 'io', 'angry'), (6, stab, 'acc', 'shout'),
                                 (11, pose(stab, R=dict(p=[0.20, -0.43, 0.90])), 'out', 'shout'), (12, put, 'io', 'angry'), (15, fly, 'io', 'neutral'), (21, fly, 'io', 'neutral')],
        limb='weapon', active=5, plant=False, hold=holds((0, RIFLE), (2, EMPTY), (3, KNIFE), (16, EMPTY), (19, RIFLE))), 2 * F, 19 * F)

    # ---- air medium: a boot driven straight out, the rifle tight to the chest ---------------------------------------------
    high = dict(R=dict(p=[-0.14, -0.36, 0.52], e=[-1, -0.6, -0.2]), W=rifle([0.55, 0.45, 0.70]))
    c['airKick'] = attack(fly, (8 * F, 5 * F, 12 * F), limb='footR', over=0.04, plant=False, hold=holds((0, RIFLE)),
        anti=dict(hr=[-10, -2, 0], fr=dict(k=[-0.10, -0.24, 0.40], pitch=4), **high),
        chamber=dict(hr=[10, -10, -4], fr=dict(k=[-0.14, -0.14, 0.40], knee=[-0.2, 0.5, 1])),
        strike=dict(hr=[28, -18, -10], sp=[-8, 2, 0], ch=[-16, 6, 0], hd=[0, 18, 0],
            fr=dict(k=[0.0, -0.30, 0.95], pitch=-18, yaw=-20, knee=[-0.2, 0.6, 1]), fl=dict(k=[0.18, -0.34, -0.30], pitch=50)))

    # ---- air heavy: the knife reversed overhead, knee first, all of him lands on the point ----------------------------------
    up = pose(grab, hips=[0, 0.99, -0.06], hr=[-30, -12, 0], sp=[-6, -12, 0], ch=[-8, -14, 0], hd=[0, 16, 0],
        R=dict(p=[-0.14, 0.62, 0.34], e=[-1, -0.1, 0.1], palm=[0, -0.4, 1], c=[0.9, 0.95]), W=blade([0.1, -0.55, 0.83]), L=dict(p=[-0.02, -0.02, 0.66], e=[0.8, -0.7, 0], c=0.2),
        fr=dict(k=[-0.10, -0.22, 0.42], pitch=40, knee=[0, 0.3, 1]), fl=dict(k=[0.14, -0.52, -0.40], pitch=55))
    down = pose(grab, hips=[0, 0.86, 0.10], hr=[14, 30, 0], sp=[6, 18, 0], ch=[8, 12, 0], hd=[0, 20, 0],
        R=dict(p=[0.14, -0.60, 0.72], e=[-1, 0.2, -0.2], palm=[0.2, -1, 0]), W=blade([0.0, -0.95, 0.3]), L=dict(p=[0.40, -0.02, -0.36], e=[1, 0, -0.6], c=0.5),
        fr=dict(k=[-0.08, -0.46, 0.55], pitch=50, knee=[0, 0.3, 1]), fl=dict(k=[0.16, -0.70, -0.50], pitch=60))
    c['airSpike'] = slung(move(34, 12, [(0, fly, 'io', 'neutral'), (2, pose(fly, **fling), 'out', 'angry'), (5, grab, 'io', 'angry'), (9, up, 'io', 'angry'), (12, down, 'acc', 'shout'),
                                  (17, pose(down, R=dict(p=[0.14, -0.63, 0.68])), 'out', 'shout'), (21, put, 'io', 'angry'), (27, fly, 'io', 'neutral'), (34, fly, 'io', 'neutral')],
        limb='weapon', active=5, plant=False, hold=holds((0, RIFLE), (3, EMPTY), (5, KNIFE), (25, EMPTY), (31, RIFLE))), 3 * F, 31 * F)


def ult(c):
    """SHUEN. ARMS: keys after the first strike arrive 4 ticks after they are written, legs on time."""
    E = ready()

    # ---- the entry: the knife comes out as he drops into a slide under their guard --------------------------------------
    grab = at_sheath(G, hips=[0.0, 0.68, 0.0], hr=[-6, 14, 0], L=GUARD, fr=fr(z=0.56, pitch=-10), fl=fl(z=-0.34, pitch=50))
    slide = pose(grab, hips=[0.02, 0.50, 0.02], hr=[-44, -14, 8], sp=[-6, 6, 0], ch=[-8, 12, 0], hd=[0, 14, 0],
        R=dict(p=[-0.20, -0.52, 0.22], e=[-1, -0.2, -0.8], palm=[0, 1, 0.2], c=[0.9, 0.95]), W=blade([0.0, 0.05, 1]), L=dict(p=[0.34, -0.55, -0.20], e=[1, 0, -0.5], palm=[0, -1, 0], c=0.1),
        fr=dict(p=[-0.10, 0.03, 0.82], pitch=-32, yaw=-8), fl=dict(p=[0.24, 0, -0.18], pitch=68, yaw=46, knee=[0.7, 0, 1]))
    stick = pose(slide, hips=[0.0, 0.54, 0.16], hr=[14, 6, 0], sp=[8, 10, 0], ch=[14, 12, 0], R=dict(p=[0.20, -0.10, 0.94], e=[-1, -0.7, 0], palm=[0, 1, 0]), W=blade([0.0, 0.14, 0.99]),
        L=dict(p=[0.34, -0.36, -0.34]), fr=dict(p=[-0.10, 0, 0.88], pitch=0))
    c['ultIn'] = slung(move(12, 12, [(0, G, 'io', 'angry'), (2, pose(G, hips=[0.0, 0.80, 0.0], R=dict(p=[-0.46, -0.36, 0.30], e=[-1, -0.3, -0.6]), W=rifle([-0.55, -0.35, 0.76], 0)), 'out', 'angry'), (5, grab, 'io', 'angry'), (8, slide, 'io', 'angry'), (12, stick, 'acc', 'shout')],
        limb='weapon', hold=holds((0, RIFLE), (3, EMPTY), (5, KNIFE)), plant=False), 3 * F)

    # ---- three cuts, each from where the last one ended, then the blade goes home ----------------------------------------
    st = dict(fr=fr(z=0.56), fl=fl(z=-0.26, pitch=34, yaw=34))
    c1a = pose(G, hips=[0.0, 0.74, 0.06], hr=[-40, 14, 0], ch=[-16, 6, 0], hd=[0, 8, 0], R=dict(p=[-0.3, 0.4, 0.24], e=[-1, -0.6, -0.2], palm=[0, -1, 0], c=[0.9, 0.95]), W=blade([0.0, 0.95, -0.3]), L=dict(p=[0.22, 0.0, 0.48], e=[1, -0.8, 0], palm=[-0.4, -0.1, 0.9], c=0.3), **st)
    c1b = pose(c1a, hips=[0.0, 0.80, 0.18], hr=[20, 10, 0], sp=[8, 5, 0], ch=[14, 4, 0], hd=[0, 10, 0], R=dict(p=[0.18, 0.06, 0.94], e=[-0.9, -1, 0.2]), W=blade([0.02, 0.72, 0.7]), L=dict(p=[0.20, -0.20, 0.30], e=[1, -0.7, -0.2]))
    c2a = pose(c1b, hips=[0.0, 0.79, 0.12], hr=[38, 12, 0], ch=[18, 6, 0], R=dict(p=[0.36, -0.52, 0.52], palm=[0, 1, 0]), W=blade([0.1, -0.6, 0.8]), L=dict(p=[0.30, -0.40, 0.10]))
    c2b = pose(c1a, hips=[0.0, 0.85, 0.18], hr=[-24, 6, 0], sp=[-6, 2, 0], ch=[-12, 0, 0], hd=[0, 8, 0], R=dict(p=[0.14, 0.08, 0.92], e=[-1, -0.8, 0], palm=[0, -1, 0]), W=blade([0.0, 0.7, 0.71]), L=dict(p=[0.12, -0.20, 0.34], e=[1, -0.6, -0.3]))
    c3a = pose(c2b, hips=[0.0, 0.89, 0.04], hr=[-36, -2, 0], sp=[-8, -5, 0], ch=[-12, -6, 0], hd=[0, 12, 0], R=dict(p=[-0.18, 0.62, 0.04], e=[-1, 0.3, 0], palm=[0, -0.5, 1]), W=blade([0.0, -0.45, 0.89]), L=GUARD, fr=fr(z=0.42, lift=0.05))
    c3b = pose(c2b, hips=[0.0, 0.73, 0.26], hr=[24, 24, 0], sp=[10, 14, 0], ch=[14, 10, 0], hd=[0, 16, 0], R=dict(p=[0.22, -0.2, 0.9], e=[-1, 0.3, -0.1], palm=[0.3, -1, 0]), W=blade([0.0, -0.75, 0.66]),
        L=dict(p=[0.20, -0.22, 0.34], e=[1, -0.6, -0.2]), fr=fr(z=0.68), fl=fl(z=-0.22, pitch=48, yaw=24))
    rec = pose(c2b, hips=[0.0, 0.83, 0.08], hr=[-10, 8, 0], R=dict(p=[0.14, -0.20, 0.50], e=[-1, -0.8, -0.2]), W=blade([0.2, 0.4, 0.9]), L=GUARD, **st)
    put = at_sheath(G, hips=[0.0, 0.86, 0.02], hr=[0, 4, 0], ch=[4, 3, 0], L=LOW, fr=fr(z=0.38), fl=fl())
    stick_up = pose(mix(stick, c1a, 0.5), W=blade([0.0, 0.1, 1]))
    c['ult1'] = move(48, 10, [(0, stick, 'io', 'angry'), (4, stick_up, 'io', 'angry'), (7, c1a, 'io', 'angry'), (10, c1b, 'acc', 'shout'), (12, c2a, 'out', 'angry'),
                              (18, c2b, 'acc', 'shout'), (21, c2b, 'lin', 'angry'), (27, c3a, 'io', 'angry'), (32, c3b, 'acc', 'shout'), (35, c3b, 'lin', 'shout'),
                              (38, rec, 'io', 'angry'), (41, put, 'io', 'neutral'), (44, E, 'io', 'neutral'), (48, E, 'io', 'neutral')],
        limb='weapon', hold=holds((0, KNIFE), (45, EMPTY)))

    # ---- the kick that sends them up, then three pistol shots after them as they fall ----------------------------------
    chamber = pose(E, hips=[0.05, 0.88, -0.02], hr=[-4, -6, 0], hd=[0, 6, 0], R=dict(p=[-0.24, -0.50, 0.26]), L=LOW, fl=fl(x=0.14, z=-0.16, yaw=52, pitch=6),
        fr=dict(k=[-0.10, -0.34, 0.40], pitch=20, knee=[0, 0.3, 1]))
    boot = pose(chamber, hips=[0.04, 0.89, 0.12], hr=[10, -24, 0], sp=[0, -6, 0], ch=[-6, 4, 0], hd=[0, -6, 0], R=dict(p=[-0.44, -0.42, -0.22], e=[-1, -0.2, -0.5]), L=dict(p=[0.0, -0.14, 0.52]),
        fr=dict(k=[0.0, 0.14, 0.98], pitch=-22, knee=[0, 1, -0.2]), fl=fl(x=0.12, z=-0.08, yaw=58, pitch=24))
    land = pose(E, hips=[0.0, 0.85, 0.06], hr=[-30, 8, 0], R=dict(p=[0.1, -0.5, 0.35]), L=LOW, fr=fr(z=0.46), fl=fl(z=-0.28))
    draw = at_holster(G, hips=[0.0, 0.85, 0.02], hr=[-30, 8, 0], ch=[-10, 6, 0], L=LOW, fr=fr(z=0.46), fl=fl(z=-0.28))

    def aim(deg, **kw):
        a = math.radians(deg); d = [0.0, math.sin(a), math.cos(a)]
        return pose(G, hips=[0.0, 0.86, 0.02], hr=[-24, -4, 0], sp=[-4, -deg * 0.15, 0], ch=[-6, -deg * 0.2, 0], hd=[0, -deg * 0.6, -4],
            R=dict(p=[0.30, math.sin(a) * 0.82, math.cos(a) * 0.84], e=[-1, -0.8, 0], palm=[1, 0, 0], c=[0.85, 0.9], idx=-0.4), W=rifle(d, 1, -0.02), L=dict(e=[0.8, -1, 0]),
            fr=fr(z=0.46), fl=fl(z=-0.28), **kw)

    def bang(deg):
        a = math.radians(deg + 24)
        return pose(aim(deg), hips=[0.0, 0.855, -0.01], ch=[-6, -deg * 0.2 - 6, 0], R=dict(p=[0.30, math.sin(math.radians(deg)) * 0.82 + 0.10, math.cos(math.radians(deg)) * 0.72], idx=-0.1), W=rifle([0.0, math.sin(a), math.cos(a)], 1, -0.02))
    lowgun = pose(aim(-38), hips=[0.0, 0.875, 0.02], hd=[0, 4, 0], R=dict(p=[0.20, -0.56, 0.52]), W=rifle([0.05, -0.7, 0.72], 0, -0.02), L=LOW)
    c['ult2'] = move(44, 10, [(0, E, 'io', 'angry'), (5, chamber, 'io', 'angry'), (10, boot, 'acc', 'shout'), (11, pose(boot, R=dict(p=[-0.3, -0.5, -0.1])), 'out', 'angry'),
                              (13, draw, 'io', 'angry'), (15, pose(land, R=dict(p=[0.3, -0.3, 0.5]), W=blade([0, 0.2, 1])), 'io', 'angry'),
                              (18, aim(40), 'acc', 'angry'), (19.6, bang(40), 'snap', 'shout'), (22.5, aim(46), 'io', 'angry'), (25, aim(46), 'lin', 'angry'), (26.6, bang(46), 'snap', 'shout'),
                              (29.5, aim(32), 'io', 'angry'), (32, aim(30), 'lin', 'angry'), (33.6, bang(30), 'snap', 'shout'), (37, aim(10), 'io', 'angry'), (39, lowgun, 'io', 'neutral'), (41.5, pose(lowgun, hips=[0.012, 0.855, 0.02], ch=[-6, 9, 0], hd=[5, 10, -3]), 'io', 'neutral'), (44, pose(lowgun, ch=[-6, 3, 0]), 'io', 'neutral')],
        limb='footR', hold=holds((0, EMPTY), (16, PISTOL)), plant=False, look=0.3)

    # ---- rifle up off the sling, a whole magazine, and he lets it drop ----------------------------------------------------
    hol = at_holster(G, hips=[0.0, 0.875, 0.0], hr=[-28, 4, 0], L=LOW)
    take = at_sling(G, hips=[0.0, 0.86, 0.0], hr=[-26, 6, 0], L=LOW)
    shoulder = pose(G, hips=[0.0, 0.83, 0.06], hr=[-36, 10, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[0, 8, -8],
        R=dict(p=[-0.24, -0.05, 0.50], e=[-1, -0.6, 0.0]), W=rifle([0.10, 0.0, 1], 1, 0.32), fr=fr(z=0.54), fl=fl(z=-0.34, pitch=16, yaw=44))
    kick = pose(shoulder, hips=[0.0, 0.85, -0.02], sp=[-10, 2, 0], ch=[-18, -9, -3], hd=[-4, -10, -2], R=dict(p=[-0.30, 0.03, 0.32]), W=rifle([0.08, 0.34, 0.94], 1, 0.34))
    pulled = pose(shoulder, ch=[-6, 9, 0], hd=[0, 11, -8], W=rifle([0.04, -0.05, 1], 1, 0.34))          # he drags the muzzle back down
    keys = [(0, lowgun, 'io', 'angry'), (3, hol, 'io', 'angry'), (7, take, 'io', 'angry'), (10, pose(shoulder, R=dict(p=[-0.02, -0.3, 0.46]), W=rifle([0.14, -0.25, 0.95])), 'io', 'angry'),
            (13, shoulder, 'io', 'angry'), (14, shoulder, 'lin', 'shout'), (15.5, kick, 'snap', 'shout')]
    for i, t in enumerate((22, 30, 38, 46)):
        lean = 0.004 * (i + 1)
        keys += [(t - 4, pose(pulled, hips=[0.0, 0.83 - lean, 0.06 - lean * 2], R=dict(p=[-0.24, -0.05 + lean, 0.50])), 'io', 'angry'),
                 (t - 2.5, pose(kick, hips=[0.0, 0.838 - lean, 0.02 - lean * 2]), 'snap', 'shout')]
    keys += [(47, shoulder, 'io', 'angry'), (50, pose(shoulder, hd=[0, 8, 0], R=dict(p=[-0.18, -0.40, 0.40]), W=rifle([0.2, -0.45, 0.87], 1, 0.32)), 'io', 'neutral'), (54, pose(E, hips=[0.016, 0.862, 0.0], ch=[-6, 10, 0], hd=[6, 14, 0], W=rifle([0.1, -0.5, 0.86], 0)), 'io', 'neutral'), (58, pose(E, ch=[-6, 1, 0], hd=[-3, 4, 0], W=dict(on=1, d=[0.1, -0.5, 0.86], two=0)), 'io', 'neutral')]
    c['ult3'] = slung(move(58, 14, keys, limb='weapon', hold=holds((0, PISTOL), (5, EMPTY), (10, RIFLE), (52, EMPTY)), look=0.3), 52 * F)

    # ---- the bazooka off his back, one round, and he has turned away before it lands -----------------------------------
    E2 = pose(E, fr=fr(z=0.42), fl=fl(z=-0.28))
    reach = at_back(E2, hips=[0.0, 0.84, 0.0], hr=[-16, 10, 0], ch=[-10, 8, 0], hd=[0, 8, 0], L=LOW)
    swing = pose(E2, hips=[0.0, 0.84, 0.0], hr=[-30, 6, 0], hd=[6, 8, -6], R=dict(p=[-0.56, -0.12, 0.20], e=[-1, -0.7, -0.3], palm=[0, 1, 0], c=[0.8, 0.9]), W=rifle([-0.25, 0.75, 0.6], 0, 0.34),
        L=dict(p=[-0.3, -0.1, 0.55], e=[1, -0.8, 0], c=0.5))
    mount = pose(G, hips=[0.0, 0.79, -0.02], hr=[-24, 8, 0], sp=[-4, 8, 0], ch=[-6, 4, 0], hd=[12, 8, 10],
        R=dict(p=[-0.16, -0.10, 0.36], e=[-1, -0.8, 0], c=[0.75, 0.85]), W=rifle([0, 0.03, 1], 1, 0.34), fr=fr(x=-0.22, z=0.50), fl=fl(x=0.24, z=-0.42, pitch=8, yaw=50))
    boom = pose(mount, hips=[0.0, 0.81, -0.20], hr=[-22, -6, 0], sp=[-4, -10, 0], ch=[-6, -16, 0], hd=[12, 0, 10], R=dict(p=[-0.18, -0.04, 0.26]), W=rifle([0, 0.28, 0.96], 1, 0.34), fr=fr(x=-0.2, z=0.34, lift=0.05, pitch=-10))
    carry = pose(E2, hips=[0.0, 0.875, 0.0], hr=[-12, 3, 0], hd=[0, 6, 0], R=dict(p=[-0.50, -0.56, 0.30], e=[-1, -0.2, -0.5], c=[0.8, 0.9]), W=rifle([0.1, -0.45, 0.89], 0, 0.34),
        L=dict(p=[0.12, -0.92, 0.04], e=[0.8, 0, -1], palm=[-1, 0, 0], c=0.4))
    stow = at_back(E2, hr=[-8, 3, 0], L=dict(p=[0.12, -0.92, 0.04]))
    keys = [(0, turn(E2, 180), 'io', 'angry'), (6, turn(reach, 180), 'io', 'angry'), (10, turn(swing, 180), 'io', 'angry'), (15, turn(mount, 180), 'io', 'angry'),
            (20, turn(pose(mount, hips=[0.0, 0.775, -0.01]), 180), 'io', 'angry'), (22, turn(boom, 180), 'snap', 'shout'), (26, turn(pose(boom, hips=[0.0, 0.78, -0.22]), 180), 'out', 'angry'),
            (29, turn(pose(carry, hips=[0.0, 0.86, -0.02]), 135), 'io', 'neutral'), (32, turn(pose(carry, fr=fr(z=0.30, lift=0.06)), 75), 'lin', 'neutral'), (35, turn(carry, 20), 'io', 'neutral'),
            (39, carry, 'io', 'neutral'), (43, stow, 'io', 'neutral'), (48, E, 'io', 'neutral'), (52, E, 'io', 'neutral')]
    c['ult4'] = move(52, 34, keys, limb='weaponTip', hold=holds((0, EMPTY), (7, ZOOKA), (46, EMPTY)), look=0.0, plant=False)

    # ---- the tie, the fire behind him --------------------------------------------------------------------------------------
    calm = pose(G, hips=[0, 0.92, 0], hr=[-14, 0, 0], sp=[0, -2, 0], ch=[0, -3, 0], hd=[0, 6, 0], fr=fr(z=0.16, pitch=0, yaw=-10), fl=fl(x=0.14, z=-0.06, pitch=0, yaw=28), W=dict(on=0, two=0))
    hang = dict(p=[0.10, -0.93, 0.05], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.35)
    reachR = dict(p=[0.34, -0.18, 0.42], e=[-1, -0.8, -0.1], palm=[0.3, 0, -1], flex=18, c=[0.7, 0.8])
    reachL = dict(p=[-0.34, -0.26, 0.42], e=[1, -0.8, -0.1], palm=[-0.3, 0, -1], flex=18, c=[0.7, 0.8])
    knot = pose(calm, hd=[0, 16, 0], R=reachR, L=reachL)
    snug = pose(knot, hips=[0, 0.925, 0], hd=[4, -6, 0], R=dict(p=[0.34, -0.08, 0.38]), L=dict(p=[-0.34, -0.42, 0.40]))
    still = pose(calm, R=dict(p=[-0.10, -0.92, 0.10], e=[-1, 0, -0.6], c=0.35), L=hang, hd=[-16, 2, 0])
    take = pose(G, hips=[0, 0.90, 0], hr=[-30, 3, 0], hd=[-16, 4, 0], W=dict(two=0), R=dict(p=[0.0, -0.5, 0.32]), L=dict(p=[-0.1, -0.7, 0.3]))
    c['ultEnd'] = slung(move(44, 0, [(0, pose(E, hips=[0, 0.9, 0]), 'io', 'neutral'), (7, knot, 'io', 'neutral'), (13, snug, 'io', 'neutral'), (17, pose(snug, R=dict(p=[0.34, -0.11, 0.39])), 'io', 'smirk'),
                               (24, still, 'io', 'smirk'), (30, pose(still, hips=[0.015, 0.915, 0], hd=[-22, 4, 3]), 'io', 'smirk'), (34, take, 'io', 'neutral'), (39, pose(G, hd=[-10, 8, 0]), 'io', 'neutral'), (44, G, 'io', 'neutral')],
        hold=holds((0, EMPTY), (41, RIFLE)), look=0.0), 0.0, 41 * F)


# ======================================================================================================================
# Everything that is not a blow: his own movement, guard, reactions, rounds and specials, all with a real grip.
def H(dx=0.0, dy=0.0, dz=0.0): return [G[HIPS] + dx, G[HIPS + 1] + dy, G[HIPS + 2] + dz]


def one(d): return dict(d=d, two=0)          # the rifle in the right hand only


def seq(n, keys, **o):
    """A clip of exactly n ticks without a strike."""
    o.setdefault('fade', 0.1); o.setdefault('look', 0.6)
    return clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=n * F, **o)


def react(n, keys, **o):
    o.setdefault('fade', 0.05); o.setdefault('look', 0.0); o.setdefault('expr', 'hurt'); o.setdefault('then', 'idle')
    return seq(n, keys, hold=holds((0, RIFLE)), **o)


FLAIL = dict(p=[0.46, -0.22, 0.30], e=[1, -0.7, -0.3], palm=[0, -0.3, 1], c=0.2)          # the support hand knocked loose
BRACE = dict(p=[0.34, -0.78, 0.30], e=[1, -0.2, -0.6], palm=[0, -1, 0], flex=-55, c=0.1)  # the free hand on the floor


def guard(c):
    # the rifle across the chest, both hands on it, muzzle to his left, elbows down
    up = pose(G, hips=H(0, -0.05, -0.03), hr=[-14, 8, 0], sp=[0, 8, 0], ch=[0, 8, 0], hd=[0, 12, 0],
              R=dict(p=[0.10, -0.20, 0.52], e=[-0.8, -1, 0.0]), W=rifle([1.0, 0.22, 0.10], 1, 0.32), fr=fr(z=0.36), fl=fl(z=-0.30))
    c['block'] = seq(12, [(0, mix(G, up, 0.7), 'io', 'angry'), (3, pose(up, hips=H(0, -0.07, -0.05), ch=[0, 11, 0]), 'snap', 'angry'), (12, up, 'io', 'angry')],
                     fade=0.06, look=0.4, expr='angry', hold=holds((0, RIFLE)))
    jolt = pose(up, hips=H(0, -0.09, -0.16), hr=[-14, -2, 0], sp=[0, -2, 0], ch=[0, -4, 0], hd=[0, 20, 4], R=dict(p=[0.08, -0.12, 0.36]), W=rifle([0.98, 0.36, 0.04], 1, 0.32),
                fr=fr(z=0.28, lift=0.02), fl=fl(z=-0.38))
    c['blockHit'] = seq(22, [(0, up, 'io', 'angry'), (3, jolt, 'snap', 'hurt'), (8, pose(jolt, hips=H(0, -0.08, -0.12)), 'io', 'hurt'), (15, pose(up, hips=H(0, -0.06, -0.05)), 'io', 'angry'), (22, up, 'io', 'angry')],
                        fade=0.035, look=0.4, hold=holds((0, RIFLE)))
    low = pose(up, hips=H(0, -0.34, -0.06), hr=[-18, 20, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 8, 0], R=dict(p=[0.10, -0.16, 0.54]), fr=fr(z=0.40), fl=fl(z=-0.34, pitch=44))
    c['crouchBlock'] = seq(12, [(0, mix(G, low, 0.75), 'io', 'angry'), (4, pose(low, hips=H(0, -0.36, -0.08)), 'snap', 'angry'), (12, low, 'io', 'angry')],
                           fade=0.07, look=0.4, expr='angry', hold=holds((0, RIFLE)))
    squat = pose(G, hips=H(0, -0.33, -0.04), hr=[-32, 18, 0], sp=[-4, 12, 0], ch=[-4, 6, 0], hd=[0, 8, 0], fr=fr(z=0.40), fl=fl(z=-0.30, pitch=50))

    def crouch(t):
        w = TAU * t / 1.4
        return pose(squat, hips=[squat[HIPS] + 0.008 * sin(w - 1), squat[HIPS + 1] + 0.009 * sin(w), squat[HIPS + 2]], ch=[-4, 6 - 2.0 * sin(w - 0.7), 0], hd=[2 * sin(w - 1.8), 8 + 1.5 * sin(w - 1.2), 0])
    c['crouch'] = clip(cyc=crouch, dur=1.4, loop=True, fade=0.12, hold=holds((0, RIFLE)))


def moving(c):
    air = pose(G, hips=[0, 0.95, 0], hr=[-34, 8, 0], sp=[-6, 6, 0], ch=[-6, 4, 0], hd=[0, 8, 0],
               fr=dict(k=[-0.08, -0.55, 0.36], pitch=28, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.70, -0.24], pitch=48, knee=[0, 0, 1]))
    squat = pose(G, hips=H(0, -0.22, 0.0), hr=[-30, 18, 0], sp=[-4, 14, 0], fr=fr(z=0.36), fl=fl(z=-0.26, pitch=30))
    tuck = pose(air, fr=dict(k=[-0.10, -0.38, 0.44], pitch=20), fl=dict(k=[0.12, -0.52, -0.22], pitch=50), sp=[-6, 10, 0])
    c['jump'] = seq(42, [(0, squat, 'io', 'angry'), (7, pose(air, hips=[0, 0.99, 0.02], fr=dict(k=[-0.04, -0.96, 0.08], pitch=50), fl=dict(k=[0.06, -0.94, -0.18], pitch=60)), 'snap', 'angry'),
                         (21, tuck, 'io', 'neutral'), (42, pose(tuck, fr=dict(k=[-0.08, -0.52, 0.38]), sp=[-6, 6, 0]), 'io', 'neutral')], fade=0.05, plant=False, hold=holds((0, RIFLE)))
    drop = pose(air, hr=[-34, 6, 0], hd=[0, 20, 0], fr=dict(k=[-0.08, -0.82, 0.26], pitch=18), fl=dict(k=[0.12, -0.76, -0.30], pitch=36))

    def fall(t):
        w = TAU * t / 0.6
        return pose(drop, fr=dict(k=[-0.08, -0.82 + 0.03 * sin(w), 0.26]), fl=dict(k=[0.12, -0.76 - 0.03 * sin(w), -0.30]), ch=[-6, 4 + 1.5 * sin(w - 1), 0], hips=[0, 0.95 + 0.006 * sin(w), 0])
    c['fall'] = clip(cyc=fall, dur=0.6, loop=True, plant=False, fade=0.18, hold=holds((0, RIFLE)))
    hard = pose(squat, hips=H(0, -0.30, 0.02), hr=[-30, 24, 0], sp=[-4, 18, 0], hd=[0, 14, 0])
    c['land'] = seq(23, [(0, mix(G, hard, 0.7), 'io', 'neutral'), (4, hard, 'snap', 'neutral'), (8, mix(hard, G, 0.12), 'io', 'neutral'), (16, mix(G, hard, -0.06), 'io', 'neutral'), (23, G, 'io', 'neutral')],
                    fade=0.09, then='idle', hold=holds((0, RIFLE)))
    lean = pose(air, hips=[0, 0.95, 0.05], hr=[-22, 42, 0], sp=[-4, 10, 0], ch=[-4, 4, 0], hd=[0, 6, 0],
                R=dict(p=[0.14, -0.34, 0.46], e=[-0.8, -0.5, -0.6]), W=rifle([0.34, -0.20, 0.92], 1, 0.30),
                fr=dict(k=[-0.06, -0.60, -0.16], pitch=50), fl=dict(k=[0.12, -0.52, -0.66], pitch=65))

    def airdash(t):
        f = sin(TAU * t * 6)
        return pose(lean, fr=dict(k=[-0.06, -0.60 + 0.03 * f, -0.16]), fl=dict(k=[0.12, -0.52 - 0.03 * f, -0.66]), ch=[-4, 4 + 1.2 * f, 0])
    c['airdash'] = clip(cyc=airdash, dur=0.5, loop=True, plant=False, fade=0.06, expr='angry', step=2, hold=holds((0, RIFLE)))
    # backdash: a hop back, the muzzle never leaves the target
    ready_ = pose(G, hips=H(0, -0.10, 0.04), sp=[-6, 12, 0])
    hop = pose(G, hips=H(0, -0.02, -0.14), hr=[-38, -4, 0], sp=[-6, 0, 0], ch=[-6, -2, 0], R=dict(p=[-0.18, -0.18, 0.48], e=[-1, -0.7, -0.3]), W=rifle([0.14, -0.04, 0.99], 1, 0.32),
               fr=dict(p=[-0.14, 0.12, 0.26], pitch=10), fl=dict(p=[0.18, 0.06, -0.34], pitch=30))
    c['backdash'] = seq(29, [(0, ready_, 'io', 'angry'), (4, hop, 'snap', 'angry'), (13, pose(hop, hips=H(0, -0.06, -0.08), fr=fr(z=0.30), fl=fl(z=-0.32)), 'io', 'angry'), (20, ready_, 'io', 'angry'), (29, G, 'io', 'neutral')],
                        fade=0.06, then='idle', hold=holds((0, RIFLE)))
    off = pose(G, hips=H(-0.10, -0.10, -0.02), hr=[-22, 8, -8], sp=[0, 8, -10], ch=[0, 4, -8], hd=[0, 8, 0], R=dict(p=[-0.14, -0.26, 0.46]), W=rifle([0.24, -0.06, 0.97], 1, 0.32),
               fr=dict(p=[-0.28, 0, 0.18], yaw=-14), fl=fl(z=-0.26, lift=0.05))
    c['sidestep'] = seq(24, [(0, G, 'io', 'neutral'), (4, pose(G, hips=H(-0.05, -0.12, 0), sp=[-6, 12, -8], fr=fr(z=0.30, lift=0.06), R=dict(p=[-0.12, -0.38, 0.46])), 'out', 'angry'), (11, off, 'io', 'angry'),
                             (18, pose(G, hips=H(-0.02, -0.09, 0), sp=[-6, 10, 3]), 'io', 'angry'), (24, G, 'io', 'neutral')], fade=0.05, then='idle', look=1.0, hold=holds((0, RIFLE)))
    # teleport: down under the smoke and up somewhere else, the gun already on target
    coil = pose(G, hips=H(0, -0.42, -0.02), hr=[-10, 30, 0], sp=[0, 20, 0], ch=[0, 12, 0], hd=[0, 20, 0], R=dict(p=[-0.14, -0.34, 0.46]), W=rifle([0.75, -0.15, 0.64], 1, 0.30),
                fr=fr(z=0.34), fl=fl(z=-0.26, pitch=55))
    rise = pose(G, hips=H(0, -0.14, 0.02), R=dict(p=[-0.18, -0.16, 0.48], e=[-1, -0.7, -0.3]), W=rifle([0.14, -0.02, 0.99], 1, 0.32))
    c['teleport'] = seq(22, [(0, G, 'io', 'neutral'), (4, coil, 'snap', 'angry'), (12, rise, 'out', 'angry'), (22, G, 'io', 'neutral')], fade=0.04, then='idle', hold=holds((0, RIFLE)))


def reactions(c):
    high = pose(G, hips=H(0, -0.01, -0.13), hr=[-46, -10, 0], sp=[-8, -14, -4], ch=[-14, -20, -6], hd=[-20, -36, -12],
                R=dict(p=[-0.30, -0.56, 0.10], e=[-1, -0.1, -0.7]), W=one([0.25, -0.60, 0.76]), L=FLAIL, fr=fr(z=0.28, lift=0.05, pitch=-6))
    c['hitHigh'] = react(29, [(0, mix(G, high, 0.35), 'io', 'hurt'), (4, high, 'snap', 'hurt'), (8, mix(high, G, 0.2), 'io', 'hurt'), (17, mix(high, G, 0.72), 'io', 'hurt'), (23, mix(G, high, -0.08), 'io', 'angry'), (29, G, 'io', 'neutral')])
    gut = pose(G, hips=H(0, -0.10, -0.19), hr=[-32, 26, 0], sp=[0, 24, 4], ch=[-4, 18, 4], hd=[-6, 18, 8], R=dict(p=[0.14, -0.66, 0.36], e=[-1, 0, -0.6]), W=one([0.30, -0.85, 0.42]),
               L=dict(p=[-0.42, -0.60, 0.38], e=[1, 0, -0.5], palm=[0, 0, -1], c=0.4), fr=fr(z=0.30))
    c['hitLow'] = react(31, [(0, mix(G, gut, 0.4), 'io', 'hurt'), (4, gut, 'snap', 'hurt'), (10, mix(gut, G, 0.15), 'io', 'hurt'), (19, mix(gut, G, 0.68), 'io', 'hurt'), (25, mix(G, gut, -0.07), 'io', 'angry'), (31, G, 'io', 'neutral')])
    big = pose(G, hips=H(0.02, -0.04, -0.30), hr=[-56, -18, -6], sp=[-8, -20, -8], ch=[-14, -26, -10], hd=[-24, -44, -16], R=dict(p=[-0.55, -0.58, -0.28], e=[-1, 0.1, -0.3]), W=one([-0.20, -0.55, 0.81]),
               L=dict(p=[0.30, 0.20, 0.55], e=[1, -0.9, 0], palm=[0, -0.2, 1], c=0.3), fr=fr(z=0.24, lift=0.20, pitch=-18), fl=fl(z=-0.38))
    stag = pose(G, hips=H(0, -0.18, -0.22), sp=[-6, 20, 0], ch=[-6, 12, 0], hd=[0, 22, 6], R=dict(p=[-0.10, -0.62, 0.34]), W=one([0.20, -0.75, 0.63]), L=dict(p=[0.20, -0.66, 0.24], e=[1, 0, -0.6], c=0.3),
                fr=fr(z=0.20), fl=fl(z=-0.36))
    c['hitHeavy'] = react(48, [(0, mix(G, big, 0.35), 'io', 'hurt'), (5, big, 'snap', 'hurt'), (12, pose(big, hips=H(0.02, -0.11, -0.36), ch=[-10, -14, -6], fr=fr(z=0.04, lift=0.02)), 'out', 'hurt'),
                               (27, stag, 'io', 'hurt'), (38, mix(stag, G, 0.7), 'io', 'angry'), (48, G, 'io', 'angry')])
    wide = pose(G, hips=H(0, -0.06, -0.24), hr=[-30, -14, 4], sp=[-4, -14, 4], ch=[-6, -18, 0], hd=[0, -24, 10], R=dict(p=[-0.55, 0.20, 0.20], e=[-1, -0.6, -0.3]), W=one([-0.30, 0.80, 0.52]),
                L=dict(p=[0.55, 0.14, 0.24], e=[1, -0.7, -0.3], palm=[0, 0, 1], c=0.2), fr=fr(z=0.20, lift=0.10, pitch=-8))
    back = pose(G, hips=H(0, -0.14, -0.28), hr=[-30, -6, 4], sp=[-4, -4, 4], hd=[6, -8, 10], R=dict(p=[-0.42, -0.45, 0.0]), W=one([0.0, -0.55, 0.84]), L=FLAIL, fr=fr(z=0.08), fl=fl(z=-0.40))
    c['guardBreak'] = react(57, [(0, G, 'io', 'hurt'), (4, wide, 'snap', 'hurt'), (18, back, 'io', 'hurt'), (37, pose(stag, hips=H(0, -0.16, -0.16)), 'io', 'hurt'), (47, mix(stag, G, 0.6), 'io', 'angry'), (57, G, 'io', 'neutral')],
                            fade=0.035, look=0.2)

    # thrown through the air: arched, the rifle still in the right hand, out to the side
    arch = pose(G, hips=[0, 0.95, -0.05], hr=[-20, -22, -6], sp=[-4, -18, -4], ch=[-8, -22, -4], hd=[-8, -38, -10],
                R=dict(p=[-0.56, 0.02, 0.56], e=[-1, -0.6, 0]), W=one([-0.35, 0.25, 0.90]), L=dict(p=[0.45, 0.42, 0.66], e=[1, -0.5, 0], c=0.3),
                fr=dict(k=[-0.14, -0.70, 0.55], pitch=35, knee=[0, 0.3, 1]), fl=dict(k=[0.20, -0.86, 0.20], pitch=50))
    c['launch'] = react(81, [(0, mix(G, arch, 0.7), 'io', 'hurt'), (4, pose(arch, ch=[-10, -30, -6], spin=[-8, 0, 0]), 'snap', 'hurt'),
                             (20, pose(arch, spin=[-36, 0, 4], fr=dict(k=[-0.14, -0.52, 0.68])), 'lin', 'hurt'),
                             (45, pose(arch, spin=[-70, 0, 8], R=dict(p=[-0.70, 0.30, 0.34]), L=dict(p=[0.66, 0.52, 0.30]), fl=dict(k=[0.20, -0.70, 0.45])), 'lin', 'hurt'),
                             (81, pose(arch, spin=[-96, 0, 10], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -25, 0], R=dict(p=[-0.72, 0.42, 0.28]), L=dict(p=[0.70, 0.55, 0.20])), 'lin', 'hurt')], plant=False, then=None)
    splat = pose(arch, hips=[0, 0.95, -0.1], hr=[-12, -6, 0], sp=[6, -10, 0], ch=[12, -12, 0], hd=[0, -26, 0],
                 R=dict(p=[-0.70, 0.30, -0.40], e=[0, -1, -0.5]), W=one([-0.55, -0.60, 0.58]), L=dict(p=[0.55, -0.30, -0.55], e=[0, -1, -0.5], palm=[0, 0, 1], c=0.2),
                 fr=dict(k=[-0.20, -0.68, 0.62], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.25, -0.80, -0.52], pitch=45, knee=[0, 0, 1]))
    c['wallSplat'] = react(33, [(0, pose(splat, hips=[0, 0.95, -0.2], ch=[12, -26, 0], hd=[0, -45, 0]), 'io', 'hurt'), (3, pose(splat, hips=[0, 0.95, -0.16], sp=[6, -2, 0], ch=[12, -2, 0]), 'snap', 'hurt'),
                               (12, splat, 'out', 'hurt'), (33, pose(splat, hips=[0, 0.9, -0.08], hd=[8, 20, 12], R=dict(p=[-0.60, -0.45, -0.30]), L=dict(p=[0.5, -0.65, -0.40])), 'io', 'hurt')], plant=False, then=None)

    lying = pose(G, hips=[0, 0.165, -0.1], hr=[0, -88, 0], sp=[0, 1, 0], ch=[0, -2, 0], hd=[12, -78, 0],
                 R=dict(p=[-0.80, -0.14, -0.14], e=[0, 0.3, 1], palm=[0, 1, 0], c=0.8), W=one([-0.25, 0.02, 0.97]), L=dict(p=[0.72, -0.13, 0.30], e=[0.3, 0.2, -1], palm=[0, 1, 0], flex=0, c=0.4),
                 fr=dict(k=[-0.16, -0.06, 0.98], pitch=15, yaw=-28, knee=[0, 1, 0]), fl=dict(k=[0.30, -0.04, 0.82], pitch=10, yaw=30, knee=[0.2, 1, 0]))
    slam_down = pose(lying, hips=[0, 0.13, -0.02], sp=[0, 10, 0], ch=[0, 8, 0], hd=[8, -58, 0], R=dict(p=[-0.75, 0.25, -0.05]), W=one([-0.35, 0.25, 0.90]), L=dict(p=[0.6, 0.35, 0.3]),
                     fr=dict(k=[-0.14, 0.42, 0.86]), fl=dict(k=[0.24, 0.28, 0.80]))
    fall_ = pose(lying, hips=[0, 0.5, 0.02], hr=[8, -58, 0], ch=[0, -14, 0], hd=[0, -40, 0], R=dict(p=[-0.66, 0.20, 0.40]), W=one([-0.30, 0.30, 0.90]), L=dict(p=[0.6, 0.3, 0.5]),
                 fr=dict(k=[-0.14, -0.30, 0.85]), fl=dict(k=[0.2, -0.50, 0.65]))

    def bounce(h):
        return [(0, fall_, 'io', 'hurt'), (5, slam_down, 'in', 'hurt'),
                (13, pose(lying, hips=[0, 0.165 + h, -0.14], sp=[0, -6, 0], ch=[0, -10, 0], hd=[12, -88, 0], R=dict(p=[-0.80, 0.10, -0.14]), L=dict(p=[0.68, 0.14, 0.3]), fr=dict(k=[-0.14, 0.30, 0.9]), fl=dict(k=[0.25, 0.12, 0.85])), 'out', 'hurt'),
                (23, pose(lying, hips=[0, 0.15, -0.12], fr=dict(k=[-0.16, -0.10, 0.95])), 'in', 'hurt'), (28, pose(lying, hips=[0, 0.2, -0.11], fr=dict(k=[-0.16, 0.04, 0.96])), 'out', 'hurt'), (37, lying, 'io', 'closed')]
    c['knockdown'] = react(37, bounce(0.17), plant=False, then=None)
    c['groundbounce'] = react(37, bounce(0.62), plant=False, then=None, fade=0.04)
    # getting up: roll to the side, one knee, the rifle up first
    sit = pose(lying, hips=[0, 0.20, -0.12], hr=[0, -62, 0], sp=[0, 18, 0], ch=[0, 16, 0], hd=[0, -16, 0], R=dict(p=[-0.45, -0.40, 0.30], e=[-1, -0.2, -0.6]), W=one([0.08, 0.35, 0.93]),
               L=dict(p=[0.5, -0.55, -0.3]), fr=dict(k=[-0.30, 0.45, 0.55], knee=[-0.2, 0.3, 1]), fl=dict(k=[0.34, 0.20, 0.75], knee=[0.2, 0.3, 1]))
    knee = pose(G, hips=[0.03, 0.46, -0.14], hr=[-30, 20, -8], sp=[0, 14, -4], ch=[0, 8, -2], hd=[0, -4, 0], R=dict(p=[0.10, -0.40, 0.45]), W=one([0.20, -0.10, 0.97]), L=BRACE,
                fr=dict(p=[-0.36, 0, 0.34], pitch=4, yaw=-20), fl=dict(k=[0.30, -0.46, -0.55], pitch=68))
    half = pose(G, hips=[0.01, 0.62, -0.10], hr=[-36, 16, -2], sp=[-4, 16, 0], R=dict(p=[-0.14, -0.24, 0.50], e=[-1, -0.7, -0.3]), W=rifle([0.14, -0.06, 0.99], 1, 0.32),
                fr=fr(z=0.40), fl=fl(z=-0.36, pitch=60))
    c['getup'] = react(57, [(0, lying, 'io', 'hurt'), (14, sit, 'io', 'hurt'), (24, knee, 'io', 'hurt'), (35, half, 'io', 'angry'), (44, pose(mix(half, G, 0.6), R=dict(p=[-0.14, -0.34, 0.48])), 'io', 'angry'), (57, G, 'io', 'neutral')], fade=0.08, expr='angry')

    kneel = pose(G, hips=[0.02, 0.50, -0.08], hr=[-38, 14, -4], sp=[-4, 16, 0], ch=[-4, 14, 0], hd=[0, 34, 6], R=dict(p=[-0.14, -0.72, 0.36], e=[-1, -0.2, -0.6]), W=one([0.12, -0.88, 0.46]),
                 L=dict(p=[-0.30, -0.66, 0.40], e=[1, 0, -0.5], palm=[0, 0, -1], c=0.5), fr=fr(z=0.30), fl=dict(p=[0.20, 0, -0.44], pitch=68, yaw=20))
    c['lose'] = seq(108, [(0, G, 'io', 'hurt'), (21, pose(gut, hips=H(0, -0.16, -0.12)), 'out', 'hurt'), (54, kneel, 'in', 'hurt'), (63, pose(kneel, hips=[0.02, 0.47, -0.08], hd=[0, 42, 8]), 'out', 'hurt'),
                          (108, pose(kneel, sp=[-4, 20, 0], hd=[0, 46, 8]), 'io', 'closed')], fade=0.1, look=0.0, hold=holds((0, RIFLE)))


def moments(c):
    calm = pose(G, hips=[0, 0.92, 0], hr=[-14, 0, 0], sp=[0, -2, 0], ch=[0, -3, 0], hd=[0, 6, 0], fr=fr(z=0.16, pitch=0, yaw=-10), fl=fl(x=0.14, z=-0.06, pitch=0, yaw=28))
    # the rifle hanging from the right hand along the thigh, muzzle down
    down = pose(calm, R=dict(p=[-0.24, -0.80, 0.24], e=[-1, -0.1, -0.7]), W=one([0.12, -0.55, 0.83]), L=dict(p=[0.10, -0.93, 0.05], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.35))
    tie = pose(down, L=dict(p=[-0.40, -0.20, 0.42], e=[1, -0.8, -0.1], palm=[-0.3, 0, -1], flex=18, c=[0.7, 0.8]), hd=[0, 16, 0])
    snug = pose(tie, L=dict(p=[-0.40, -0.10, 0.38]), hd=[4, -6, 0], hips=[0, 0.925, 0])
    # the magazine: the rifle turned up in front of him, the left hand takes the magazine, weighs it, seats it
    look = pose(calm, hd=[-6, 22, 4], ch=[0, 4, 0], R=dict(p=[-0.18, -0.46, 0.46], e=[-1, -0.6, -0.3]), W=one([0.62, 0.40, 0.68]), L=dict(p=[-0.20, -0.62, 0.42], e=[1, -0.5, -0.3], palm=[0, 1, 0], c=[0.5, 0.6]))
    pull = pose(look, L=dict(p=[-0.14, -0.82, 0.40]), hd=[-6, 28, 4])
    weigh = pose(look, L=dict(p=[-0.06, -0.52, 0.46], palm=[0, 1, 0]), hd=[-10, 24, 4])
    seat = pose(look, L=dict(p=[-0.22, -0.58, 0.42], c=0.0))

    c['intro'] = seq(126, [(0, down, 'io', 'closed'), (24, pose(down, hd=[0, 4, 0]), 'io', 'neutral'), (45, look, 'io', 'neutral'), (60, pose(look, hd=[-8, 24, 6]), 'io', 'neutral'),
                           (72, seat, 'acc', 'neutral'), (86, pose(look, L=dict(p=[0.08, -0.40, 0.30]), hd=[-6, 14, 0]), 'snap', 'angry'), (95, pose(mix(look, G, 0.5), R=dict(p=[-0.18, -0.42, 0.50])), 'io', 'angry'), (104, pose(G, hips=H(0, -0.03, 0)), 'io', 'angry'), (126, G, 'io', 'neutral')],
                     fade=0.14, then='idle', hold=holds((0, RIFLE)))
    watch = pose(down, L=dict(p=[-0.36, -0.30, 0.46], e=[1, -0.5, 0.0], palm=[0, -1, 0], c=0.4), hd=[8, 26, 0], ch=[0, 2, 0])
    c['taunt'] = seq(81, [(0, G, 'io', 'neutral'), (7, pose(G, W=one([0.18, -0.50, 0.85]), R=dict(p=[-0.22, -0.55, 0.46]), L=GUARD), 'io', 'neutral'), (16, watch, 'io', 'neutral'), (32, pose(watch, hd=[8, 30, 0]), 'io', 'smirk'), (46, pose(watch, hd=[0, -4, -6], L=dict(p=[-0.36, -0.34, 0.46])), 'io', 'smirk'),
                          (60, pose(down, hd=[0, -6, -8], hips=[0.015, 0.915, 0]), 'io', 'smirk'), (81, G, 'io', 'neutral')], fade=0.12, then='idle', hold=holds((0, RIFLE)))
    c['win'] = seq(162, [(0, G, 'io', 'neutral'), (10, pose(mix(G, look, 0.5), R=dict(p=[-0.18, -0.42, 0.50])), 'io', 'neutral'), (20, look, 'io', 'neutral'), (32, pull, 'io', 'neutral'), (46, weigh, 'io', 'neutral'), (58, pose(weigh, hd=[-10, 26, 4]), 'io', 'neutral'), (70, seat, 'acc', 'neutral'),
                         (88, down, 'io', 'neutral'), (104, tie, 'io', 'neutral'), (118, snug, 'io', 'smirk'), (134, pose(down, hd=[-30, 2, 0]), 'io', 'smirk'),
                         (162, pose(down, hips=[0.025, 0.915, 0], hd=[-42, 4, 2]), 'io', 'smirk')], fade=0.16, look=0.2, hold=holds((0, RIFLE)))

    # powerup (the escape): a hard shove with the whole rifle that clears him
    coil = pose(G, hips=H(0, -0.20, -0.04), hr=[-24, 18, 0], sp=[0, 16, 0], ch=[0, 10, 0], hd=[0, 14, 0], R=dict(p=[0.16, -0.36, 0.30]), W=rifle([1.0, 0.20, 0.20], 1, 0.32), fr=fr(z=0.36))
    shove = pose(G, hips=H(0, -0.10, 0.18), hr=[-12, 10, 0], sp=[0, 4, 0], ch=[0, -2, 0], hd=[0, 8, 0], R=dict(p=[0.08, -0.08, 0.72], e=[-1, -0.6, -0.2]), W=rifle([1.0, 0.14, 0.06], 1, 0.32), fr=fr(z=0.62))
    c['powerup'] = seq(57, [(0, coil, 'io', 'angry'), (9, pose(coil, hips=H(0, -0.23, -0.05)), 'out', 'angry'), (14, shove, 'acc', 'shout'), (24, pose(shove, hips=H(0, -0.10, 0.16), R=dict(p=[0.08, -0.12, 0.62])), 'out', 'shout'),
                            (40, mix(shove, G, 0.7), 'io', 'angry'), (57, G, 'io', 'neutral')], fade=0.07, look=0.2, then='idle', hold=holds((0, RIFLE)))
    # charging the meter: a slow, controlled breath, the rifle lower, shoulders loose
    rest = pose(G, hips=H(0, -0.08, -0.02), hr=[-32, 10, 0], sp=[-4, 10, 0], ch=[-4, 8, 0], hd=[0, 16, 0], R=dict(p=[0.06, -0.52, 0.34]), W=rifle([0.34, -0.60, 0.72], 1, 0.32), fr=fr(x=-0.18, z=0.36), fl=fl(x=0.22, z=-0.28))

    def charge(t):
        w = TAU * t / 1.2; b = 0.5 - 0.5 * cos(w)
        return pose(rest, hips=[rest[HIPS] + 0.008 * sin(w - 1.2), rest[HIPS + 1] + 0.016 * b - 0.008, rest[HIPS + 2]], sp=[-4, 10 - 3 * b, 0], ch=[-4, 8 - 7 * b, 0], hd=[3 * sin(w - 2), 16 - 8 * b, 0])
    c['charge'] = clip(cyc=charge, dur=1.2, loop=True, fade=0.14, look=0.3, hold=holds((0, RIFLE)))
    # the 36 ticks before the ultimate: chamber checked, then the stock comes into the shoulder
    check = pose(G, hips=H(0, -0.06, -0.02), hd=[0, 24, 6], R=dict(p=[-0.20, -0.44, 0.50]), W=rifle([0.55, 0.20, 0.81], 1, 0.30))
    aim = aim_pose()
    c['ultCharge'] = seq(36, [(0, G, 'io', 'neutral'), (5, pose(mix(G, check, 0.5), R=dict(p=[-0.14, -0.43, 0.50])), 'io', 'neutral'), (9, check, 'io', 'neutral'), (15, pose(check, hips=H(0, -0.08, -0.02), hd=[0, 26, 6]), 'io', 'neutral'), (24, pose(aim, hips=H(0, -0.12, 0.04)), 'io', 'angry'),
                              (36, aim, 'io', 'angry')], fade=0.1, look=0.4, hold=holds((0, RIFLE)))


def aim_pose():
    """The stock in the shoulder, cheek down, sights on the opponent."""
    return pose(G, hips=H(0, -0.06, 0.04), hr=[-36, 10, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[0, 8, -8],
                R=dict(p=[-0.24, -0.05, 0.50], e=[-1, -0.6, 0.0]), W=rifle([0.10, 0.0, 1], 1, 0.32), fr=fr(z=0.54), fl=fl(z=-0.34, pitch=16, yaw=44))


def kick_of(a, k=1.0):
    """What one round does to him: muzzle up, the shoulder and chest driven back, the head jolted off the sights."""
    return pose(a, hips=[a[HIPS], a[HIPS + 1] + 0.008 * k, a[HIPS + 2] - 0.05 * k], ch=[-8 - 7 * k, 6 - 11 * k, -2 * k], sp=[-6 - 3 * k, 8 - 5 * k, 0],
                hd=[-3 * k, 8 - 14 * k, -8 + 5 * k], R=dict(p=[-0.24, -0.05 + 0.06 * k, 0.50 - 0.16 * k]), W=rifle([0.10, 0.30 * k, 1], 1, 0.32))


def shoot(c):
    aim = aim_pose()
    bang = kick_of(aim)
    # a snap shot: up, one round, the shoulder takes it, down
    c['fireball'] = move(29, 10, [(0, G, 'io', 'neutral'), (6, aim, 'io', 'angry'), (10, pose(aim, R=dict(c=[0.82, 0.9], idx=-0.2)), 'io', 'angry'), (12, bang, 'snap', 'shout'), (17, aim, 'io', 'angry'),
                                  (21, pose(mix(aim, G, 0.55), R=dict(p=[-0.22, -0.30, 0.52])), 'io', 'neutral'), (29, G, 'io', 'neutral')], active=2, limb='weaponTip', hold=holds((0, RIFLE)), look=0.5)
    # beamCharge / beamFire: the volley. Ten rounds, one every 4 ticks
    def settle(t):
        w = TAU * t
        return pose(aim, hips=[aim[HIPS], aim[HIPS + 1] - 0.012 * (0.5 - 0.5 * cos(w)), aim[HIPS + 2]], ch=[-8, 6 + 2.2 * sin(w), 0], hd=[sin(w - 1), 8 + 1.5 * sin(w - 0.6), -8])
    c['beamCharge'] = clip(cyc=settle, dur=1.0, loop=True, fade=0.2, look=0.4, expr='angry', hold=holds((0, RIFLE)))
    keys = [(0, aim, 'io', 'angry')]
    for i in range(10):
        t = 1 + 4 * i; k = 0.75 + 0.03 * i
        lean = pose(aim, hips=[aim[HIPS], aim[HIPS + 1], aim[HIPS + 2] - 0.004 * i])
        keys += [(t, kick_of(lean, k), 'snap', 'shout'), (t + 2.6, pose(lean, W=rifle([0.10, 0.07, 1], 1, 0.32)), 'io', 'angry')]
    keys += [(48, aim, 'io', 'angry'), (70, pose(aim, ch=[-8, 9, 0]), 'io', 'angry'), (90, pose(mix(aim, G, 0.6), R=dict(p=[-0.22, -0.30, 0.52])), 'io', 'neutral'), (110, G, 'io', 'neutral')]
    c['beamFire'] = clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=110 * F, phases=(7 * F, 78 * F, 25 * F), limb='handR', fade=0.07, look=0.2, hold=holds((0, RIFLE)))
    # sig1: the aimed burst. Down on one knee, long on the sights (the laser is on the target), three rounds
    kneel = pose(aim, hips=H(0, -0.30, -0.06), hr=[-40, 8, 0], hd=[0, 6, -8], fr=fr(z=0.48), fl=dict(p=[0.20, 0, -0.42], pitch=62, yaw=30))
    keys = [(0, G, 'io', 'neutral'), (14, kneel, 'io', 'angry'), (30, pose(kneel, hips=H(0, -0.315, -0.06), sp=[-6, 10, 0]), 'io', 'angry'), (40, kneel, 'io', 'angry')]
    for i, t in enumerate((42, 47, 52)):
        keys += [(t, kneel if i == 0 else pose(kneel, W=rifle([0.10, 0.05, 1], 1, 0.32)), 'lin', 'angry'), (t + 1.6, kick_of(kneel, 0.85 + 0.1 * i), 'snap', 'shout')]
    keys += [(58, kneel, 'io', 'angry'), (68, pose(mix(kneel, G, 0.45), R=dict(p=[-0.22, -0.28, 0.52])), 'io', 'neutral'), (80, G, 'io', 'neutral')]
    c['sig1'] = clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=80 * F, phases=(42 * F, 14 * F, 24 * F), limb='weaponTip', fade=0.08, look=0.6, hold=holds((0, RIFLE)))

    # sig2: the bazooka off his back, one rocket, and back it goes
    base = pose(ready(), fr=fr(z=0.42), fl=fl(z=-0.28))
    reach = at_back(base, hips=[0, 0.84, 0.0], hr=[-34, 10, 0], ch=[-12, 8, 0], hd=[0, 8, 0], L=LOW)
    swing, mount, boom, carry = bazooka_poses(base)
    c['sig2'] = slung(move(58, 26, [(0, G, 'io', 'neutral'), (4, pose(base, R=dict(p=[-0.34, -0.52, 0.28], e=[-1, -0.2, -0.6])), 'io', 'angry'), (8, reach, 'io', 'angry'), (14, swing, 'io', 'angry'), (21, mount, 'io', 'angry'), (26, pose(mount, hips=[0, 0.775, -0.01]), 'io', 'angry'),
                                    (28, boom, 'snap', 'shout'), (34, pose(boom, hips=[0, 0.78, -0.22]), 'out', 'angry'), (40, carry, 'io', 'neutral'), (46, at_back(base, hr=[-12, 6, 0], L=LOW), 'io', 'neutral'),
                                    (52, pose(mix(base, G, 0.6), W=dict(two=0)), 'io', 'neutral'), (58, G, 'io', 'neutral')],
                           active=2, limb='weaponTip', look=0.5, hold=holds((0, RIFLE), (3, EMPTY), (8, ZOOKA), (50, EMPTY), (56, RIFLE))), 4 * F, 56 * F)

    # the reload: rifle canted up, the magazine out, a fresh one from the left hip, slapped home, the bolt racked
    low = pose(G, hips=H(0, -0.05, -0.02), sp=[-6, 12, 0], ch=[-6, 8, 0], hd=[0, 24, 6], R=dict(p=[-0.18, -0.46, 0.46]), W=dict(d=[0.45, 0.40, 0.80], two=0), L=dict(p=[-0.30, -0.62, 0.46], e=[1, -0.6, -0.2], palm=[0, 1, 0], c=[0.6, 0.7]))
    strip = pose(low, L=dict(p=[-0.22, -0.82, 0.42]))
    pouch = pose(low, L=dict(p=[0.14, -0.84, 0.06], e=[1, 0, -0.8]), hd=[8, 26, 4])
    bring = pose(low, L=dict(p=[-0.28, -0.80, 0.42]))
    seat = pose(low, L=dict(p=[-0.32, -0.64, 0.45], c=0.0), R=dict(p=[-0.18, -0.44, 0.46]))
    rack = pose(low, L=dict(p=[-0.36, -0.28, 0.40], e=[1, -0.8, 0], c=[0.9, 0.9]), R=dict(p=[-0.18, -0.42, 0.48]))
    c['sig2Reload'] = seq(100, [(0, G, 'io', 'neutral'), (7, pose(mix(G, low, 0.5), R=dict(p=[-0.14, -0.43, 0.50])), 'io', 'neutral'), (13, low, 'io', 'angry'), (23, strip, 'io', 'angry'), (31, pouch, 'io', 'angry'), (50, bring, 'io', 'angry'), (57, pose(bring, L=dict(p=[-0.30, -0.74, 0.43])), 'out', 'angry'),
                                (63, seat, 'acc', 'angry'), (73, rack, 'io', 'angry'), (79, pose(rack, L=dict(p=[-0.12, -0.24, 0.30])), 'snap', 'angry'), (100, G, 'io', 'neutral')], look=0.3, hold=holds((0, RIFLE)))


def bazooka_poses(base):
    swing = pose(base, hips=[0, 0.84, 0.0], hr=[-30, 6, 0], hd=[6, 8, -6], R=dict(p=[-0.56, -0.12, 0.20], e=[-1, -0.7, -0.3], palm=[0, 1, 0], c=[0.8, 0.9]), W=rifle([-0.25, 0.75, 0.6], 0, 0.34),
                 L=dict(p=[-0.3, -0.1, 0.55], e=[1, -0.8, 0], c=0.5))
    mount = pose(G, hips=[0, 0.79, -0.02], hr=[-24, 8, 0], sp=[-4, 8, 0], ch=[-6, 4, 0], hd=[12, 8, 10],
                 R=dict(p=[-0.16, -0.10, 0.36], e=[-1, -0.8, 0], c=[0.75, 0.85]), W=rifle([0, 0.03, 1], 1, 0.34), fr=fr(x=-0.22, z=0.50), fl=fl(x=0.24, z=-0.42, pitch=8, yaw=50))
    boom = pose(mount, hips=[0, 0.81, -0.20], hr=[-22, -6, 0], sp=[-4, -10, 0], ch=[-6, -16, 0], hd=[12, 0, 10], R=dict(p=[-0.18, -0.04, 0.26]), W=rifle([0, 0.28, 0.96], 1, 0.34), fr=fr(x=-0.2, z=0.34, lift=0.05, pitch=-10))
    carry = pose(base, hips=[0, 0.875, 0.0], hr=[-12, 3, 0], hd=[0, 6, 0], R=dict(p=[-0.50, -0.56, 0.30], e=[-1, -0.2, -0.5], c=[0.8, 0.9]), W=rifle([0.1, -0.45, 0.89], 0, 0.34),
                 L=dict(p=[0.12, -0.92, 0.04], e=[0.8, 0, -1], palm=[-1, 0, 0], c=0.4))
    return swing, mount, boom, carry


def melee(c):
    # the throw: seize the gun arm, strip it, get the hip under them, over they go. The rifle hangs meanwhile
    reach = pose(G, hips=H(0, -0.06, 0.20), hr=[-6, 14, 0], sp=[0, 10, 0], ch=[0, 8, 0], hd=[0, 10, 0], W=dict(on=0, two=0),
                 R=dict(p=[0.24, -0.06, 0.88], e=[-1, -0.6, -0.1], palm=[1, 0, 0], c=0.15), L=dict(p=[-0.30, -0.12, 0.86], e=[1, -0.6, -0.1], palm=[-1, 0, 0], c=0.15), fr=fr(z=0.60))
    seize = pose(reach, R=dict(p=[0.26, -0.08, 0.76], c=0.95), L=dict(p=[-0.32, -0.16, 0.74], c=0.95))
    strip = pose(seize, hips=H(0, -0.12, 0.10), hr=[-34, 12, 0], R=dict(p=[-0.06, -0.46, 0.52], palm=[0, -1, 0]), L=dict(p=[-0.50, -0.34, 0.56], palm=[0, 1, 0]))
    under = pose(seize, hips=H(0.02, -0.28, 0.20), hr=[48, 20, 0], sp=[10, 14, 0], ch=[12, 8, 0], hd=[20, 8, 0], R=dict(p=[0.48, 0.02, 0.46], e=[-0.6, -1, 0.3]), L=dict(p=[-0.08, 0.02, 0.62], e=[1, -0.6, 0]),
                 fr=dict(p=[-0.06, 0, 0.50], yaw=50), fl=dict(p=[0.24, 0, 0.04], yaw=80, pitch=20))
    over = pose(under, hips=H(0, -0.32, 0.16), hr=[18, 46, 8], sp=[-4, 24, 4], ch=[-8, 16, 0], hd=[0, 24, 0], R=dict(p=[0.20, -0.62, 0.66], e=[-1, -0.2, 0]), L=dict(p=[-0.54, -0.52, 0.34], e=[1, 0, -0.4]),
                fr=fr(z=0.58), fl=fl(z=-0.20, pitch=40, yaw=40))
    watch = pose(G, hips=H(0, -0.10, 0.06), hr=[-22, 14, 0], hd=[0, 18, 0], W=dict(two=0), R=dict(p=[0.0, -0.50, 0.40]), L=GUARD)
    c['throw'] = slung(move(37, 5, [(0, G, 'io', 'neutral'), (3, mix(G, reach, 0.6), 'io', 'angry'), (5, reach, 'acc', 'angry'), (7, seize, 'out', 'angry'), (11, strip, 'io', 'angry'), (17, under, 'io', 'shout'),
                                    (21, over, 'acc', 'shout'), (25, pose(over, hips=H(0, -0.34, 0.17)), 'out', 'shout'), (30, watch, 'io', 'angry'), (37, G, 'io', 'neutral')],
                            active=2, limb='handR', look=0.4, hold=holds((0, RIFLE), (1, EMPTY), (35, RIFLE))), 2 * F, 35 * F)

    # stand-ins the rules name but the ultimate does not use: all of them with the rifle
    lean = pose(G, hips=H(0, -0.10, 0.10), hr=[-20, 34, 0], sp=[0, 10, 0], R=dict(p=[0.14, -0.34, 0.46]), W=rifle([0.34, -0.20, 0.92], 1, 0.30),
                fr=dict(k=[-0.08, -0.66, 0.56], pitch=0, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.52, -0.74], pitch=62, knee=[0, 0, 1]))

    def rush(t):
        return pose(lean, hips=[lean[HIPS], lean[HIPS + 1] + 0.008 * sin(TAU * t / 0.4 * 3), lean[HIPS + 2]])
    c['rushDash'] = clip(cyc=rush, dur=0.4, loop=True, plant=False, fade=0.05, expr='shout', step=1, hold=holds((0, RIFLE)))
    cock = pose(G, hips=H(0, -0.02, -0.10), hr=[-34, 0, -4], sp=[-8, -4, 0], ch=[-10, -6, 0], R=dict(p=[-0.48, -0.14, 0.26], e=[-1, -0.3, -0.4]), W=rifle([0.30, 0.55, 0.78]), fr=fr(z=0.40, lift=0.05))
    swing = pose(G, hips=H(0, -0.04, 0.10), hr=[-10, 10, 0], ch=[4, 4, 0], R=dict(p=[0.02, 0.06, 0.58], e=[-1, -0.4, 0]), W=rifle([0.93, 0.34, 0.14]))
    smash = pose(G, hips=H(0.02, -0.13, 0.28), hr=[28, 22, 4], sp=[12, 12, 2], ch=[16, 10, 2], hd=[0, 16, 0], R=dict(p=[0.34, -0.12, 0.76], e=[-1, -0.1, 0]), W=rifle([0.60, 0.34, -0.72]), fr=fr(z=0.76), fl=fl(z=-0.14, pitch=52, yaw=18))
    c['finisher'] = move(61, 20, [(0, G, 'io', 'neutral'), (6, pose(mix(G, cock, 0.5), R=dict(p=[-0.30, -0.28, 0.46])), 'io', 'angry'), (11, cock, 'io', 'angry'), (16, swing, 'in', 'angry'), (20, smash, 'out', 'shout'), (31, pose(smash, hips=H(0.02, -0.14, 0.30)), 'io', 'shout'),
                                  (46, swing, 'io', 'angry'), (54, pose(mix(G, swing, 0.4), R=dict(p=[-0.16, -0.30, 0.50])), 'io', 'neutral'), (61, G, 'io', 'neutral')], active=11, limb='handL', hold=holds((0, RIFLE)))
    poke = pose(G, hips=H(0, -0.08, 0.20), hr=[-22, 12, 0], R=dict(p=[-0.02, -0.22, 0.74], e=[-1, -0.7, -0.2]), W=rifle([0.16, 0.02, 0.99]), fr=fr(z=0.60))
    pull = pose(G, hips=H(0, -0.05, -0.02), R=dict(p=[-0.04, -0.40, 0.34]), W=rifle([0.22, -0.14, 0.97]))

    def flurry(t):
        u = 0.5 - 0.5 * cos(TAU * t / 0.26); return mix(pull, poke, u)
    c['flurry'] = clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.5, expr='shout', limb='handR', step=1, hold=holds((0, RIFLE)))
    high = pose(G, hips=[0, 1.0, -0.06], hr=[-30, -10, 0], sp=[-6, -12, 0], ch=[-8, -12, 0], hd=[0, 18, 0], R=dict(p=[-0.30, 0.30, 0.34], e=[-1, -0.2, -0.2]), W=rifle([0.25, 0.80, 0.55]),
                fr=dict(k=[-0.12, -0.45, 0.40], pitch=30), fl=dict(k=[0.14, -0.40, -0.60], pitch=55))
    crash = pose(G, hips=H(0, -0.38, 0.12), hr=[-20, 36, 0], sp=[0, 20, 0], ch=[4, 12, 0], hd=[0, 8, 0], R=dict(p=[0.14, -0.52, 0.56], e=[-1, 0.0, -0.3]), W=rifle([0.30, -0.45, 0.84]),
                 fr=fr(x=-0.3, z=0.50), fl=dict(p=[0.28, 0, -0.50], yaw=30, pitch=62))
    c['ultSlam'] = move(79, 25, [(0, high, 'io', 'angry'), (13, pose(high, hips=[0, 1.02, -0.06]), 'out', 'angry'), (25, crash, 'acc', 'shout'), (43, pose(crash, hips=H(0, -0.40, 0.12)), 'io', 'angry'),
                                 (64, mix(crash, G, 0.55), 'io', 'angry'), (79, G, 'io', 'neutral')], active=18, limb='handR', look=0.2, plant=False, hold=holds((0, RIFLE)))


def both(c):
    aim = aim_pose()
    ready_ = pose(G, hips=H(0, -0.14, -0.05), sp=[-6, 12, 0], hd=[0, 14, 0], W=rifle([0.55, 0.20, 0.81], 1, 0.30), R=dict(p=[-0.14, -0.42, 0.46]))
    c['dualCharge'] = seq(40, [(0, G, 'io', 'neutral'), (10, ready_, 'io', 'angry'), (22, pose(ready_, hips=H(0, -0.18, -0.06)), 'io', 'angry'), (31, pose(aim, hips=H(0, -0.14, 0.04)), 'acc', 'shout'), (40, aim, 'io', 'angry')],
                          look=0.8, hold=holds((0, RIFLE)))

    # leaning into it and firing: a round every 13 ticks, driven back a foot at a time
    def lock(t):
        w = TAU * t / (130 / 60)
        u = (t * 60.0) % 13.0
        k = max(0.0, 1.0 - u / 7.0) * min(1.0, u / 1.5)
        a = pose(aim, hips=[aim[HIPS], aim[HIPS + 1] - 0.06 + 0.012 * sin(2 * w - 0.6), aim[HIPS + 2] + 0.05 * sin(w)], hr=[-36, 16 + 4 * sin(w - 0.4), 0],
                 fr=fr(z=0.58 - 0.035 * sm(sin(w - 1.2) * 2)), fl=fl(z=-0.40 - 0.05 * sm(sin(w) * 2), pitch=30, yaw=44))
        return mix(a, kick_of(a, 0.85), k)
    c['dualLock'] = clip(cyc=lock, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.8, step=1, hold=holds((0, RIFLE)))
    drift = pose(G, hips=[0, 0.95, 0], hr=[-30, -16, 4], sp=[0, -10, 0], ch=[0, -10, 0], hd=[0, 16, 0], R=dict(p=[-0.62, 0.02, 0.30], e=[-0.4, -1, -0.3]), W=one([-0.20, 0.30, 0.93]),
                 L=dict(p=[0.66, 0.10, 0.30], e=[0.4, -1, -0.3], palm=[0, -1, 0], c=0.25), fr=dict(k=[-0.14, -0.62, 0.34], pitch=20), fl=dict(k=[0.18, -0.82, -0.2], pitch=40))

    def fall(t):
        w = TAU * t / (70 / 60)
        return pose(drift, spin=[14 * sin(w - 0.5), 0, 9 * sin(w)], R=dict(p=[-0.62 + 0.05 * sin(w - 0.8), 0.02 + 0.08 * sin(w), 0.30]), L=dict(p=[0.66 + 0.05 * sin(w - 2.6), 0.10 + 0.1 * sin(w - 1.9), 0.30]),
                    fr=dict(k=[-0.14, -0.62, 0.34 + 0.08 * sin(w - 1.2)]), fl=dict(k=[0.18, -0.82, -0.2 + 0.08 * sin(w - 3)]), hd=[8 * sin(w - 2), 16, 0])
    c['dualFall'] = clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='hurt', look=0.3, hold=holds((0, RIFLE)))
    hard = pose(G, hips=H(0, -0.38, 0), hr=[-30, 22, 0], sp=[-4, 18, 0], ch=[-4, 10, 0], hd=[0, 14, 0], W=dict(two=0), R=dict(p=[0.02, -0.50, 0.44]), L=BRACE, fr=fr(z=0.42), fl=fl(z=-0.38, pitch=34))
    c['dualLand'] = seq(40, [(0, pose(G, hips=H(0, 0.04, 0), fr=fr(z=0.36, lift=0.14, pitch=30), fl=fl(z=-0.32, lift=0.10, pitch=40)), 'io', 'angry'), (8, hard, 'in', 'angry'), (13, pose(hard, hips=H(0, -0.41, 0)), 'out', 'angry'),
                             (24, pose(G, hips=H(0, -0.24, 0), hd=[0, -2, 0]), 'io', 'angry'), (40, G, 'io', 'neutral')], fade=0.06, look=0.5, hold=holds((0, RIFLE)))


def round_the_chest(c):
    """Between the hip and the shoulder the gun hand goes forward and out, round the chest, never through it."""
    keys = c['keys']
    out = []
    for i, k in enumerate(keys):
        out.append(k)
        if i + 1 == len(keys): break
        t0, a = k[0], k[1]; t1, b = keys[i + 1][0], keys[i + 1][1]
        if t1 - t0 > 2.5 * F and abs(a[HRH + 1] - b[HRH + 1]) > 0.13 and abs(a[HR] - b[HR]) < 60:
            m = mix(a, b, 0.5)
            m[HRH] -= 0.23; m[HRH + 2] += 0.12
            out.append(((t0 + t1) / 2, m, keys[i + 1][2], keys[i + 1][3]))
    c['keys'] = out


def everything(c):
    for name in ('ult1', 'ult2', 'ult4'): slung(c[name], 0.0)
    mine = {}
    for part_ in (guard, moving, reactions, moments, shoot, melee, both):
        part_(mine)
    for name, cl in mine.items():
        if cl['keys'] and name not in ('knockdown', 'groundbounce', 'launch', 'wallSplat', 'lose', 'getup', 'throw'): round_the_chest(cl)
    c.update(mine)
