# RAIKEN: a loose, springy boxer. Small quick steps, snap out and recoil, the other hand always busy.
# The vajra hangs at the left hip: the right hand crosses to it, draws, strikes, hangs it back.
from kit import *
import rig
from poses import HIPS, HR, HD, HL, HRH, FL, FR, WR, WL

G = stance('raiken')
F = 1.0 / 60.0
V = rig.V
_solver = rig.Solver(); _solver.joined = True

NONE = {'weaponR': '', 'weaponL': ''}
VAJ = {'weaponR': 'vajra', 'weaponL': ''}


def holds(*e):
    """(tick, what) pairs."""
    return [[t * F, dict(h)] for t, h in e]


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


def grip_at(p, bone, off, side='R'):
    """The hand's grip put exactly at a point fixed to the trunk (bone, offset in that bone's axes, metres)."""
    a = pose(p)
    o = HRH if side == 'R' else HL
    s = rig.SIDES[1] if side == 'R' else rig.SIDES[0]
    for _ in range(12):
        _solver.solve(list(a))
        i = rig.IDX[bone]
        want = _solver.p[i] + _solver.q[i] @ V(*off)
        miss = want - _solver.p[s.weapon]
        if miss.length < 0.006: break
        for k in range(3): a[o + k] += miss[k] / (s.l1 + s.l2) * 0.8
    return a


def belt(p, **kw):
    """Right hand on the vajra at the left hip, where it hangs."""
    hang = dict(R=dict(e=[-0.6, -0.2, 0.8], palm=[0, 0, -1], c=[0.7, 0.8]), W=dict(d=[0.05, -1, 0.1]))
    return grip_at(pose(p, hang, **kw), 'hips', [0.17, 0.04, 0.15])


def hit(n, strike, active=4):
    return (strike * F, active * F, (n - strike - active) * F)


def part(n, strike, keys, **o):
    """One part of the ultimate: exactly n ticks, first strike on its tick."""
    o.setdefault('look', 0.6); o.setdefault('fade', 0.05)
    if strike: o['phases'] = hit(n, strike)
    return clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=n * F, **o)


def moves():
    c = {}
    fist = [1, 1]

    def fr(x=-0.11, z=0.36, lift=0.0, **o): return dict(p=[x, lift, z], **o)
    def fl(x=0.16, z=-0.24, lift=0.0, **o): return dict(p=[x, lift, z], **o)
    chin = dict(p=[-0.26, 0.14, 0.40], e=[0.35, -1, 0.0], palm=[-1, 0, 0.1], c=fist)      # rear fist home by the chin

    # ---- jab: a dip onto the back leg, a short step, snap and recoil -------------------------------------------------
    c['jab'] = attack(G, (5 * F, 3 * F, 9 * F), limb='handR', over=0.05, expr='angry',
        anti=dict(hips=[0.01, 0.845, -0.045], hr=[-20, 7, 0], ch=[-11, 5, 0], hd=[0, 10, 0], R=dict(p=[0.02, -0.12, 0.42], c=fist), L=chin),
        chamber=dict(hips=[0.0, 0.838, -0.02], fr=fr(z=0.40, lift=0.035)),
        strike=dict(hips=[-0.01, 0.815, 0.17], hr=[30, 12, 0], sp=[9, 6, 0], ch=[15, 4, -4], hd=[3, 11, 4],
            R=dict(p=[0.17, 0.09, 1.05], e=[-1, -0.25, 0], palm=[0, -1, 0], c=fist), L=dict(p=[-0.28, 0.17, 0.36]),
            fr=fr(z=0.54, pitch=4), fl=fl(z=-0.17, pitch=40, yaw=36)),
        back=dict(hips=[0.0, 0.89, 0.03], hr=[-12, 5, 0], sp=[-4, 4, 0], ch=[-7, 4, 0], R=dict(p=[0.1, -0.06, 0.6]), fr=fr(z=0.42, lift=0.03, pitch=14), fl=fl(z=-0.21, pitch=28)))

    # ---- cross: the body hook. Knees sink, the rear hip drives, the elbow stays bent -----------------------------------
    c['cross'] = attack(G, (6 * F, 3 * F, 12 * F), limb='handL', over=0.05,
        anti=dict(hips=[0.04, 0.80, -0.02], hr=[26, 14, 4], sp=[8, 8, 3], ch=[12, 8, 2], hd=[0, 14, 0],
            L=dict(p=[0.34, -0.30, 0.10], e=[1, -0.3, -0.8], palm=[0, 1, 0.3], c=fist), R=dict(p=[0.22, 0.14, 0.42], e=[-0.3, -1, 0.1], palm=[1, 0, 0], c=fist)),
        chamber=dict(hips=[0.05, 0.765, 0.02], L=dict(p=[0.52, -0.36, 0.22], e=[1, 0.0, -0.4])),
        strike=dict(hips=[-0.04, 0.75, 0.19], hr=[-42, 18, -4], sp=[-14, 12, -6], ch=[-20, 8, -8], hd=[-2, 16, -6],
            L=dict(p=[-0.30, -0.36, 0.94], e=[1, 0.1, -0.3], palm=[0, 1, 0.2], c=fist), R=dict(p=[-0.08, 0.10, 0.46], e=[-1, -1, -0.3]),
            fr=fr(x=-0.14, z=0.52, pitch=0, yaw=-12), fl=fl(x=0.15, z=-0.12, pitch=48, yaw=12)),
        follow=dict(L=dict(p=[-0.62, -0.26, 0.72]), hr=[-50, 18, -5]),
        back=dict(hips=[0.0, 0.87, 0.05], hr=[-16, 7, 0], sp=[-4, 4, 0], ch=[-7, 4, 0], L=dict(p=[-0.2, 0.0, 0.48], e=[0.6, -1, -0.1]), fr=fr(z=0.40, pitch=12), fl=fl(z=-0.21, pitch=28)))

    # ---- close lights: a tight lead hook, then a rear uppercut -----------------------------------------------------------
    c['jabC'] = attack(G, (5 * F, 3 * F, 9 * F), limb='handR', over=0.04, expr='angry',
        anti=dict(hips=[-0.04, 0.83, -0.01], hr=[-28, 9, -5], ch=[-14, 6, -4], R=dict(p=[-0.22, -0.08, 0.40], e=[-1, -0.5, -0.3], c=fist), L=chin),
        chamber=dict(hips=[-0.045, 0.825, 0.0], R=dict(p=[-0.36, 0.02, 0.40], e=[-1, 0.1, -0.2], palm=[0, -1, 0])),
        strike=dict(hips=[0.05, 0.83, 0.08], hr=[30, 9, 6], sp=[14, 6, 5], ch=[22, 4, 7], hd=[4, 12, 6],
            R=dict(p=[0.46, 0.08, 0.52], e=[-0.9, 0.25, 0.5], palm=[0, -1, 0], c=fist), L=dict(p=[-0.3, 0.16, 0.34]),
            fr=fr(z=0.40, yaw=18, pitch=16), fl=fl(pitch=30, yaw=40)),
        follow=dict(R=dict(p=[0.62, 0.02, 0.34])),
        back=dict(hips=[0.0, 0.88, 0.02], hr=[-8, 5, 0], ch=[-7, 4, 0], R=dict(p=[0.14, -0.08, 0.56], e=[-0.6, -1, 0])))

    c['crossC'] = attack(G, (6 * F, 3 * F, 12 * F), limb='handL', over=0.05,
        anti=dict(hips=[0.05, 0.765, -0.01], hr=[22, 18, 6], sp=[6, 14, 4], ch=[8, 10, 3], hd=[0, 16, 0],
            L=dict(p=[0.10, -0.62, 0.24], e=[1, -0.2, -0.8], palm=[0, 0.3, -1], c=fist), R=dict(p=[0.24, 0.15, 0.40], c=fist)),
        chamber=dict(hips=[0.055, 0.735, 0.02], L=dict(p=[0.08, -0.72, 0.34])),
        strike=dict(hips=[-0.03, 0.91, 0.14], hr=[-30, -2, -4], sp=[-10, -6, -4], ch=[-16, -10, -6], hd=[0, 2, -4],
            L=dict(p=[-0.24, 0.20, 0.62], e=[0.35, -1, 0.1], palm=[0, 0, -1], c=fist), R=dict(p=[0.30, 0.16, 0.34]),
            fr=fr(z=0.44, pitch=18), fl=fl(z=-0.15, pitch=56, yaw=18)),
        through=True, follow=dict(L=dict(p=[-0.22, 0.40, 0.54]), ch=[-18, -13, -6]),
        back=dict(hips=[0.0, 0.875, 0.04], hr=[-14, 5, 0], sp=[-4, 4, 0], ch=[-7, 4, 0], L=dict(p=[-0.3, 0.06, 0.5])))

    # ---- roundhouse: the lead shin, a skip onto the rear foot, the hip turns over -------------------------------------
    back_arm = dict(p=[-0.34, -0.55, -0.35], e=[-1, -0.3, -0.4], palm=[1, 0, 0], c=fist)
    lead_guard = dict(p=[-0.08, 0.18, 0.46], e=[0.4, -1, 0], c=fist)
    c['roundhouse'] = attack(G, (9 * F, 4 * F, 16 * F), limb='footR', over=0.04,
        anti=dict(hips=[0.07, 0.86, -0.06], hr=[-6, 0, -4], hd=[0, 8, 0], fl=fl(x=0.14, z=-0.12, yaw=72, pitch=18), fr=fr(z=0.22, lift=0.14, pitch=40),
            R=dict(p=[0.1, -0.02, 0.55]), L=lead_guard),
        chamber=dict(hips=[0.08, 0.90, -0.02], hr=[46, -4, -14], sp=[-6, -2, -4], fl=fl(x=0.13, z=-0.08, yaw=98, pitch=28),
            fr=dict(k=[-0.34, -0.22, 0.34], pitch=50, knee=[-0.1, 0.4, 1]), R=back_arm),
        strike=dict(hips=[0.06, 0.92, 0.09], hr=[80, -6, -30], sp=[-14, -4, -8], ch=[-18, -2, -6], hd=[6, 8, -8],
            fr=dict(k=[0.08, 0.06, 0.98], pitch=55, knee=[-0.6, 1, 0]), fl=fl(x=0.11, z=-0.04, yaw=118, pitch=26),
            R=dict(p=[-0.5, -0.45, -0.4]), L=dict(p=[-0.3, 0.16, 0.36])),
        follow=dict(hr=[90, -4, -28], fr=dict(k=[0.34, -0.02, 0.86])),
        back=dict(hips=[0.05, 0.90, 0.0], hr=[34, 2, -10], sp=[-4, 2, -2], ch=[-4, 2, 0], hd=[0, 8, 0],
            fr=dict(k=[-0.2, -0.5, 0.36], pitch=35, knee=[0, 0.4, 1]), fl=fl(x=0.14, z=-0.14, yaw=82, pitch=24), R=dict(p=[0.0, -0.2, 0.5], e=[-0.6, -1, 0])))

    # ---- sweep: drop onto the rear leg and turn a whole circle, the lead leg skimming the floor -------------------------
    low = pose(G, hips=[0.09, 0.47, -0.10], hr=[0, 30, 8], sp=[0, 14, 4], ch=[0, 8, 0], hd=[0, 12, 0],
        fl=dict(p=[0.13, 0, -0.06], yaw=14, pitch=46, knee=[0.3, 0, 1]), fr=dict(k=[-0.16, -0.46, 0.86], pitch=8, yaw=-10, knee=[0, 1, 0.3]),
        L=dict(p=[0.16, -0.86, 0.30], e=[1, 0.1, -0.5], palm=[0, -1, 0], flex=-55, c=0.05, spread=0.6),
        R=dict(p=[-0.72, -0.26, -0.10], e=[-1, -0.4, -0.3], palm=[0, -1, 0], c=fist))
    drop = pose(G, hips=[0.06, 0.68, -0.06], hr=[-30, 20, 4], sp=[-6, 14, 0], hd=[0, 12, 0], R=dict(p=[-0.78, -0.20, 0.34], e=[-1, -0.5, 0]), L=dict(p=[0.0, -0.55, 0.45], e=[1, -0.3, -0.5]), fl=fl(x=0.13, z=-0.12, pitch=40))
    rise = pose(G, hips=[0.04, 0.70, -0.04], hr=[-6, 18, 0], sp=[0, 12, 0], hd=[0, 10, 0], fr=fr(z=0.24, lift=0.06), R=dict(p=[-0.25, -0.2, 0.58], e=[-1, -0.6, 0]), L=dict(p=[-0.1, -0.2, 0.45]))
    # the head stays on the opponent as long as a neck allows, then whips round ahead of the body
    def spun(y, p=low, hd=0.0): return pose(turn(p, y), hd=[hd, 12, 0])
    keys = [K(0, G), K(3 * F, turn(drop, -50), 'io', 'angry'), K(6 * F, spun(-125, hd=-55), 'io', 'angry'), K(8 * F, spun(-70, hd=-40), 'lin', 'angry'),
            K(10 * F, spun(0), 'lin', 'shout'), K(13 * F, spun(62, hd=20), 'lin', 'shout'), K(16 * F, spun(125, hd=60), 'lin', 'angry'),
            K(20 * F, spun(190, mix(low, rise, 0.5), hd=150), 'lin', 'angry'), K(25 * F, spun(265, rise, hd=330), 'lin', 'angry'),
            K(29 * F, spun(318, rise, hd=360), 'io', 'angry'), K(36 * F, turn(G, 360), 'io', 'neutral')]
    c['sweep'] = clip(keys=keys, dur=36 * F, limb='footR', fade=0.07, look=0.2, phases=hit(36, 10), plant=False)

    # ---- axe kick: the leg swings up outside, hips open, then the heel drops with the body behind it ---------------------
    kick_arms = dict(R=dict(p=[-0.46, -0.42, -0.16], e=[-1, -0.3, -0.4], c=fist), L=dict(p=[-0.16, 0.06, 0.48], e=[0.6, -1, 0], c=fist))
    c['axekick'] = attack(G, (18 * F, 4 * F, 18 * F), limb='footR', over=0.02,
        anti=dict(hips=[0.07, 0.88, -0.08], hr=[-16, -2, 0], fl=fl(x=0.14, z=-0.16, yaw=62, pitch=16), fr=dict(k=[-0.3, -0.56, 0.42], pitch=30, knee=[0, 0.4, 1]), **kick_arms),
        chamber=dict(hips=[0.07, 0.93, -0.02], hr=[24, -16, -6], sp=[0, -5, 0], ch=[0, -3, 0], hd=[0, 8, 0], fl=fl(x=0.13, z=-0.12, yaw=66, pitch=34),
            fr=dict(k=[-0.16, 0.48, 0.74], pitch=16, knee=[0, 1, -0.3])),
        strike=dict(hips=[0.04, 0.89, 0.13], hr=[34, -10, -4], sp=[0, 6, 0], ch=[0, 10, 0], hd=[0, 14, 0],
            fr=dict(k=[-0.06, 0.07, 0.98], pitch=-12, knee=[0, 1, 0]), fl=fl(x=0.14, z=-0.1, yaw=58, pitch=22)),
        follow=dict(hips=[0.0, 0.76, 0.22], hr=[30, 14, 0], sp=[0, 16, 0], fr=dict(k=[-0.06, -0.66, 0.68], pitch=0),
            R=dict(p=[-0.2, -0.6, 0.2]), L=dict(p=[-0.2, -0.1, 0.45])),
        back=dict(hips=[0.0, 0.83, 0.1], hr=[-6, 8, 0], sp=[-4, 6, 0], ch=[-7, 4, 0], fr=fr(z=0.46), fl=fl(z=-0.2, pitch=30), R=dict(p=[0.1, -0.15, 0.55]), L=dict(p=[-0.2, 0.05, 0.45])))

    # ---- heavy: the vajra drawn from the belt, cocked at the ribs, then the whole hip drives it in ----------------------
    draw = belt(G, hips=[0.0, 0.84, -0.03], hr=[-34, 8, 0], sp=[-8, 6, 0], ch=[-10, 5, 0], hd=[0, 10, 0], L=dict(p=[-0.12, 0.02, 0.50]))
    cock = pose(G, hips=[0.0, 0.80, -0.10], hr=[-42, 8, -4], sp=[-10, 6, 0], ch=[-14, 4, 0], hd=[0, 12, 0],
        R=dict(p=[-0.20, -0.34, 0.14], e=[-0.7, -0.2, -1], palm=[1, 0, 0], c=fist), W=dict(d=[0.05, 0.02, 1]),
        L=dict(p=[0.06, 0.0, 0.66], e=[1, -0.6, 0], palm=[0, -1, 0.3], c=0.3), fr=fr(z=0.36, lift=0.04), fl=fl(z=-0.28, pitch=16))
    drive = pose(G, hips=[-0.02, 0.77, 0.30], hr=[34, 16, 4], sp=[12, 10, 4], ch=[18, 8, 6], hd=[0, 16, 0],
        R=dict(p=[0.16, -0.06, 1.05], e=[-1, -0.5, 0], palm=[0.7, -0.7, 0], c=fist), W=dict(d=[0.0, 0.0, 1]),
        L=dict(p=[0.66, -0.28, -0.24], e=[0.8, -0.2, -1], palm=[-1, 0, 0], c=fist), fr=fr(z=0.74, pitch=0), fl=fl(z=-0.22, pitch=42, yaw=40))
    pull = pose(mix(drive, G, 0.5), R=dict(p=[0.04, -0.34, 0.55], e=[-1, -0.5, -0.4]), W=dict(d=[0.1, 0.1, 1]), fr=fr(z=0.50, lift=0.03))
    hang = belt(G, hips=[0.0, 0.855, 0.0], hr=[-28, 7, 0], ch=[-9, 4, 0], hd=[0, 8, 0])
    c['heavy'] = clip(keys=[K(0, G), K(4 * F, draw, 'io', 'angry'), K(9 * F, cock, 'io', 'angry'), K(13 * F, drive, 'acc', 'shout'),
                            K(15 * F, pose(drive, hips=[-0.02, 0.76, 0.32], R=dict(p=[0.17, -0.07, 1.08])), 'out', 'shout'), K(18 * F, drive, 'lin', 'shout'),
                            K(23 * F, pull, 'io', 'angry'), K(29 * F, hang, 'io', 'neutral'), K(32 * F, pose(hang, hips=[0.0, 0.85, 0.0]), 'io'), K(37 * F, G, 'io')],
        dur=37 * F, phases=hit(37, 13), limb='weapon', fade=0.07, look=0.6, hold=holds((0, NONE), (4, VAJ), (30, NONE)))

    # ---- uppercut: the vajra ripped up off the belt through the chin -----------------------------------------------------
    grab = belt(G, hips=[0.02, 0.78, -0.02], hr=[-30, 16, 2], sp=[-6, 12, 0], ch=[-10, 8, 0], hd=[0, 8, 0], L=dict(p=[0.04, 0.02, 0.52]))
    load = pose(G, hips=[0.02, 0.66, 0.02], hr=[-20, 22, 6], sp=[-6, 14, 4], ch=[-10, 10, 4], hd=[0, 6, 0],
        R=dict(p=[-0.36, -0.78, 0.30], e=[-1, 0.0, -0.8], palm=[0, 1, 0.3], c=fist), W=dict(d=[-0.1, -0.2, 1]), L=dict(p=[0.44, -0.08, 0.46], e=[1, -0.7, 0]))
    rip = pose(G, hips=[-0.02, 0.95, 0.18], hr=[42, -8, -4], sp=[10, -10, -4], ch=[14, -12, -6], hd=[2, -10, 0],
        R=dict(p=[0.16, 0.44, 0.88], e=[-0.6, -1, 0.3], palm=[0, 0, -1], c=fist), W=dict(d=[0.0, 0.62, 0.78]),
        L=dict(p=[0.70, -0.36, 0.36], e=[1, 0.2, -0.7], palm=[-1, 0, 0], c=fist), fr=fr(z=0.48, pitch=46), fl=fl(z=-0.14, pitch=56, yaw=30))
    peak = pose(rip, hips=[-0.02, 0.99, 0.17], R=dict(p=[0.02, 0.96, 0.30], e=[-1, -0.3, 0.2]), W=dict(d=[-0.05, 0.98, -0.18]), ch=[16, -16, -6], hd=[0, -18, 0], fr=fr(z=0.46, lift=0.05, pitch=56))
    fall_ = pose(mix(peak, G, 0.55), hips=[0.0, 0.84, 0.06], R=dict(p=[0.04, -0.06, 0.55], e=[-1, -0.6, 0]), W=dict(d=[0.1, 0.8, 0.5]))
    c['uppercut'] = clip(keys=[K(0, G), K(3 * F, grab, 'io', 'angry'), K(6 * F, load, 'io', 'angry'), K(9 * F, rip, 'acc', 'shout'), K(13 * F, peak, 'out', 'shout'),
                               K(19 * F, pose(peak, hips=[-0.02, 0.93, 0.15]), 'io', 'shout'), K(24 * F, fall_, 'io', 'angry'), K(30 * F, hang, 'io', 'neutral'), K(36 * F, G, 'io')],
        dur=36 * F, phases=hit(36, 9, 5), limb='weapon', fade=0.07, look=0.6, hold=holds((0, NONE), (3, VAJ), (31, NONE)))

    # ---- in the air --------------------------------------------------------------------------------------------------
    air = pose(G, hips=[0, 0.95, 0], hr=[-6, 8, 0], sp=[0, 8, 0],
        fr=dict(k=[-0.08, -0.40, 0.46], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.56, -0.24], pitch=55, knee=[0, 0, 1]),
        R=dict(p=[-0.12, -0.22, 0.60]), L=dict(p=[-0.18, 0.04, 0.42]))
    c['airPunch'] = attack(air, (5 * F, 5 * F, 9 * F), limb='handR', over=0.05, plant=False, expr='angry',
        anti=dict(hr=[-22, 2, 0], ch=[-12, 2, 0], R=dict(p=[-0.30, 0.10, 0.18], e=[-1, -0.3, -0.5], c=fist), L=dict(p=[0.04, 0.02, 0.56])),
        chamber=dict(R=dict(p=[-0.34, 0.20, 0.20])),
        strike=dict(hr=[36, 22, 0], sp=[10, 10, 0], ch=[16, 8, 0], hd=[0, 20, 0],
            R=dict(p=[0.18, -0.40, 0.98], e=[-1, 0.2, 0], palm=[0, -1, 0], c=fist), L=dict(p=[-0.04, 0.10, 0.46], e=[0.7, -1, 0]),
            fr=dict(k=[-0.08, -0.70, -0.06]), fl=dict(k=[0.12, -0.34, -0.50])))
    c['airKick'] = attack(air, (7 * F, 5 * F, 11 * F), limb='footR', over=0.04, plant=False,
        anti=dict(hr=[20, -2, 0], fr=dict(k=[-0.12, -0.26, 0.34]), fl=dict(k=[0.14, -0.40, -0.30])),
        chamber=dict(hr=[56, -14, -12], fr=dict(k=[-0.24, -0.10, 0.34], knee=[-0.2, 0.6, 1])),
        strike=dict(hr=[76, -18, -28], sp=[-10, -4, -6], ch=[-14, -2, -4], hd=[4, 16, -4],
            fr=dict(k=[0.04, -0.30, 0.96], pitch=30, knee=[-0.5, 1, 0]), fl=dict(k=[0.22, -0.30, -0.20], pitch=50),
            R=dict(p=[-0.58, -0.24, -0.55], e=[-1, -0.2, 0]), L=dict(p=[-0.24, 0.12, 0.42])))
    a_draw = belt(air, hr=[-32, 4, 0], sp=[-4, 2, 0], hd=[0, 14, 0], L=dict(p=[0.08, 0.06, 0.52]), fr=dict(k=[-0.40, -0.70, -0.16]), fl=dict(k=[0.20, -0.62, -0.20]))
    a_up = pose(air, hips=[0, 0.98, -0.04], hr=[-20, -8, 0], sp=[-6, -12, 0], ch=[-8, -14, 0], hd=[0, 16, 0],
        R=dict(p=[-0.30, 0.80, 0.28], e=[-1, -0.1, 0.2], palm=[1, 0, 0], c=fist), W=dict(d=[0.0, 0.25, 0.97]),
        L=dict(p=[0.10, 0.10, 0.70], e=[1, -0.5, 0], c=0.2), fr=dict(k=[-0.10, -0.34, 0.30]), fl=dict(k=[0.12, -0.36, -0.36]))
    a_down = pose(air, hips=[0, 0.90, 0.08], hr=[20, 28, 0], sp=[6, 20, 0], ch=[10, 14, 0], hd=[0, 22, 0],
        R=dict(p=[0.24, -0.66, 0.66], e=[-1, 0.3, 0], palm=[1, 0, 0], c=fist), W=dict(d=[0.0, -0.96, 0.28]),
        L=dict(p=[0.46, 0.10, -0.50], e=[1, 0, -0.6], c=fist), fr=dict(k=[-0.10, -0.50, 0.55], pitch=20), fl=dict(k=[0.14, -0.62, -0.45], pitch=55))
    c['airSpike'] = clip(keys=[K(0, air), K(4 * F, a_draw, 'io', 'angry'), K(8 * F, a_up, 'io', 'angry'), K(11 * F, a_down, 'acc', 'shout'),
                               K(16 * F, pose(a_down, R=dict(p=[0.24, -0.70, 0.62])), 'out', 'shout'), K(24 * F, pose(mix(a_down, air, 0.55), R=dict(p=[0.02, -0.4, 0.5], e=[-1, -0.3, -0.5])), 'io', 'angry'),
                               K(32 * F, a_draw, 'io')],
        dur=32 * F, phases=hit(32, 11, 5), limb='weapon', fade=0.08, look=0.4, plant=False, hold=holds((0, NONE), (4, VAJ), (31, NONE)))

    ult(c, air); own(c, air)
    return c


def ult(c, air):
    """TENRAI."""
    fist = [1, 1]
    def fr(x=-0.11, z=0.36, lift=0.0, **o): return dict(p=[x, lift, z], **o)
    def fl(x=0.16, z=-0.24, lift=0.0, **o): return dict(p=[x, lift, z], **o)

    # ---- the entry: coiled like a sprinter, then the right shoulder goes into the chest ----------------------------
    coil = pose(G, hips=[0.0, 0.66, -0.12], hr=[14, 34, 0], sp=[4, 16, 0], ch=[4, 10, 0], hd=[0, 4, 0],
        R=dict(p=[0.34, -0.30, 0.24], e=[-1, -0.7, 0], c=fist), L=dict(p=[0.24, -0.30, -0.60], e=[0.6, 0.2, -1], c=fist),
        fr=fr(z=0.34, pitch=26), fl=fl(z=-0.46, pitch=56, yaw=20))
    fly = pose(coil, hips=[0.0, 0.72, 0.04], hr=[34, 30, 0], fr=fr(z=0.20, lift=0.30, pitch=40), fl=fl(z=-0.50, pitch=64, yaw=20))
    ram = pose(G, hips=[0.0, 0.74, 0.22], hr=[56, 20, 6], sp=[12, 12, 6], ch=[14, 6, 6], hd=[6, 14, -6],
        R=dict(p=[0.44, -0.36, 0.16], e=[-0.8, -0.3, 0.6], palm=[0, 0, -1], c=fist), L=dict(p=[0.30, -0.36, -0.50], e=[0.7, 0.2, -1], c=fist),
        fr=fr(x=-0.10, z=0.64, pitch=0, yaw=20), fl=fl(x=0.14, z=-0.42, pitch=52, yaw=36))
    c['ultIn'] = part(12, 12, [(0, coil, 'io', 'angry'), (7, fly, 'io', 'angry'), (12, ram, 'acc', 'shout')])

    # ---- seven crossing dashes: a different blow at each, only a blur of running between -------------------------------
    def dash(z=0.0, y=0.70, yaw=0.0, lead=1):
        lo = dict(p=[0.30, -0.45, -0.55], e=[0.7, 0.3, -1], c=fist)
        hi = dict(p=[-0.06, -0.22, 0.52], e=[-0.8, -1, 0], c=fist)
        return pose(G, hips=[0.0, y, z], hr=[yaw, 36, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 2, 0],
            R=hi if lead > 0 else dict(p=[-0.30, -0.45, -0.55], e=[-0.7, 0.3, -1], c=fist),
            L=lo if lead > 0 else dict(p=[0.06, -0.22, 0.52], e=[0.8, -1, 0], c=fist),
            fr=fr(z=0.46 if lead > 0 else -0.30, pitch=10 if lead > 0 else 56), fl=fl(z=-0.34 if lead > 0 else 0.40, pitch=56 if lead > 0 else 10, yaw=12))
    straight = pose(G, hips=[-0.01, 0.78, 0.20], hr=[36, 16, 0], sp=[10, 8, 0], ch=[16, 6, -4], hd=[2, 12, 0],
        R=dict(p=[0.17, 0.02, 1.05], e=[-1, -0.3, 0], palm=[0, -1, 0], c=fist), L=dict(p=[0.30, -0.40, -0.35], e=[0.8, 0, -1], c=fist), fr=fr(z=0.62, pitch=0), fl=fl(z=-0.34, pitch=50, yaw=30))
    bodyblow = pose(G, hips=[-0.04, 0.72, 0.18], hr=[-42, 20, -4], sp=[-14, 12, -6], ch=[-20, 8, -8], hd=[-2, 16, -6],
        L=dict(p=[-0.40, -0.22, 0.64], e=[1, 0.25, 0.3], palm=[0, 1, 0.2], c=fist), R=dict(p=[-0.38, -0.10, 0.46], e=[-1, -0.8, 0]), fr=fr(x=-0.14, z=0.54, pitch=0), fl=fl(z=-0.22, pitch=48, yaw=12))
    knee = pose(G, hips=[0.04, 0.96, 0.12], hr=[14, -14, 0], sp=[0, -6, 0], ch=[0, 6, 0], hd=[0, 16, 0],
        R=dict(p=[0.14, -0.30, 0.62], e=[-1, -0.5, 0], c=0.5), L=dict(p=[-0.14, -0.30, 0.62], e=[1, -0.5, 0], c=0.5),
        fr=dict(k=[0.0, -0.10, 0.52], pitch=55, knee=[0, 0.4, 1]), fl=fl(z=-0.06, pitch=58, yaw=34))
    hook = pose(G, hips=[0.05, 0.80, 0.12], hr=[36, 10, 6], sp=[16, 6, 5], ch=[24, 4, 7], hd=[4, 12, 6],
        R=dict(p=[0.34, 0.10, 0.58], e=[-1, 0.25, 0.2], palm=[0, -1, 0], c=fist), L=dict(p=[-0.28, 0.14, 0.34], c=fist), fr=fr(z=0.50, yaw=14, pitch=12), fl=fl(z=-0.3, pitch=34, yaw=40))
    side = pose(G, hips=[0.06, 0.91, 0.10], hr=[78, -6, -30], sp=[-14, -4, -8], ch=[-18, -2, -6], hd=[6, 8, -8],
        fr=dict(k=[0.08, 0.05, 0.98], pitch=55, knee=[-0.6, 1, 0]), fl=fl(x=0.11, z=-0.04, yaw=118, pitch=26),
        R=dict(p=[-0.5, -0.45, -0.4], e=[-1, -0.3, -0.4], c=fist), L=dict(p=[-0.3, 0.16, 0.36], e=[0.4, -1, 0], c=fist))
    elbow = pose(G, hips=[0.0, 0.79, 0.20], hr=[44, 14, 6], sp=[14, 8, 4], ch=[20, 6, 6], hd=[4, 14, 0],
        R=dict(p=[0.24, 0.06, 0.24], e=[0.0, 0.15, 1], palm=[0, -1, 0], c=fist), L=dict(p=[0.56, -0.04, 0.34], e=[0.8, -1, -0.3], c=fist), fr=fr(z=0.60, pitch=0), fl=fl(z=-0.32, pitch=50, yaw=30))
    rise = pose(G, hips=[-0.03, 0.93, 0.14], hr=[-30, -4, -4], sp=[-10, -8, -4], ch=[-16, -12, -6], hd=[0, -6, -4],
        L=dict(p=[-0.24, 0.30, 0.62], e=[0.35, -1, 0.1], palm=[0, 0, -1], c=fist), R=dict(p=[0.30, 0.16, 0.34], c=fist), fr=fr(z=0.50, pitch=30), fl=fl(z=-0.18, pitch=56, yaw=18))
    # (strike tick, pose, the part that strikes: arms answer 4 ticks late, so they are keyed early)
    blows = [(8, straight, 'arm'), (17, bodyblow, 'arm'), (26, knee, 'leg'), (35, hook, 'arm'), (44, side, 'leg'), (53, elbow, 'arm'), (62, rise, 'arm')]
    keys = [(0, ram, 'io', 'shout'), (3, dash(lead=-1), 'io', 'angry')]
    for i, (t, p, what) in enumerate(blows):
        k = t - 4 if (what == 'arm' and i) else t
        if i: keys.append((k - 3, dash(lead=[0, 1, -1, -1, 1, 1, 1][i]), 'lin', 'angry'))
        keys.append((k, p, 'acc', 'shout'))
        keys.append((k + 2, p, 'lin', 'shout'))
    keys.append((66, pose(mix(rise, G, 0.7), hips=[0.0, 0.82, 0.04]), 'io', 'angry'))
    keys.append((72, G, 'io', 'angry'))
    c['ult1'] = part(72, 8, keys, look=0.5, limb='handR', plant=False)

    # ---- the vajra uppercut: he sends them up -------------------------------------------------------------------------
    grab = belt(G, hips=[0.02, 0.76, -0.02], hr=[-32, 18, 2], sp=[-6, 12, 0], ch=[-10, 8, 0], hd=[0, 8, 0], L=dict(p=[0.04, 0.02, 0.52]))
    load = pose(G, hips=[0.02, 0.62, 0.04], hr=[-22, 24, 6], sp=[-6, 16, 4], ch=[-10, 10, 4], hd=[0, 4, 0],
        R=dict(p=[-0.38, -0.78, 0.32], e=[-1, 0.0, -0.8], palm=[0, 1, 0.3], c=fist), W=dict(d=[-0.1, -0.2, 1]), L=dict(p=[0.44, -0.08, 0.46], e=[1, -0.7, 0]))
    rip = pose(G, hips=[-0.02, 0.97, 0.18], hr=[44, -10, -4], sp=[10, -12, -4], ch=[14, -14, -6], hd=[2, -14, 0],
        R=dict(p=[0.14, 0.48, 0.86], e=[-0.6, -1, 0.3], palm=[0, 0, -1], c=fist), W=dict(d=[0.0, 0.66, 0.75]),
        L=dict(p=[0.70, -0.36, 0.36], e=[1, 0.2, -0.7], palm=[-1, 0, 0], c=fist), fr=fr(z=0.48, pitch=50), fl=fl(z=-0.14, pitch=58, yaw=30))
    high = pose(rip, hips=[-0.02, 1.0, 0.14], R=dict(p=[-0.06, 0.98, 0.20], e=[-1, -0.3, 0.2]), W=dict(d=[-0.05, 0.99, -0.12]), ch=[16, -18, -6], hd=[0, -28, 0], fr=fr(z=0.46, lift=0.06, pitch=58))
    watch = pose(G, hips=[0.0, 0.83, 0.02], hr=[-14, 6, 0], sp=[-4, -4, 0], ch=[-6, -6, 0], hd=[0, -30, 0],
        R=dict(p=[-0.14, -0.72, 0.22], e=[-1, -0.2, -0.6], palm=[1, 0, 0], c=fist), W=dict(d=[0.1, -0.35, 0.93]), L=dict(p=[0.0, -0.45, 0.45], e=[1, -0.6, 0], c=0.4), fr=fr(z=0.40), fl=fl(z=-0.28))
    c['ult2'] = part(40, 10, [(0, G, 'io', 'angry'), (3, grab, 'io', 'angry'), (6, load, 'io', 'angry'), (10, rip, 'acc', 'shout'), (14, high, 'out', 'shout'),
                              (22, pose(high, hips=[-0.02, 0.95, 0.12]), 'io', 'shout'), (28, watch, 'io', 'angry'), (31, pose(watch, hips=[0.018, 0.80, 0.015], ch=[-6, -1, 2], hd=[4, -32, 0]), 'io', 'angry'), (35, pose(watch, hips=[-0.008, 0.845, 0.02], ch=[-6, -11, 0], hd=[-3, -28, 0], L=dict(p=[0.0, -0.36, 0.46])), 'io', 'angry'), (40, pose(watch, hips=[0.0, 0.815, 0.02]), 'io', 'angry')],
                     limb='weapon', look=0.3, hold=holds((0, NONE), (3, VAJ)))

    # ---- under them: the vajra to the sky, the sky answers ----------------------------------------------------------------
    gather = pose(G, hips=[0.0, 0.76, -0.04], hr=[-24, 14, 0], sp=[-6, 12, 0], ch=[-8, 8, 0], hd=[0, -6, 0],
        R=dict(p=[0.12, -0.36, 0.52], e=[-1, -0.5, 0], palm=[1, 0, 0], c=fist), W=dict(d=[0.0, 1, 0.15]), L=dict(p=[-0.30, -0.42, 0.50], e=[1, -0.5, 0], c=0.3), fr=fr(x=-0.20, z=0.36), fl=fl(x=0.22, z=-0.28))
    raised = pose(G, hips=[0.0, 0.90, -0.02], hr=[-12, -4, 0], sp=[-4, -8, 0], ch=[-6, -10, 0], hd=[0, -28, 0],
        R=dict(p=[0.02, 0.97, 0.22], e=[-1, -0.2, 0.1], palm=[1, 0, 0], c=fist), W=dict(d=[0.02, 1, 0.05]),
        L=dict(p=[0.40, -0.72, 0.10], e=[1, -0.1, -0.5], palm=[-1, 0, 0], c=fist), fr=fr(x=-0.20, z=0.32, pitch=2), fl=fl(x=0.22, z=-0.28, pitch=10))
    strain = pose(raised, hips=[0.0, 0.875, -0.02], R=dict(p=[0.04, 0.95, 0.24]), ch=[-6, -13, 0], hd=[0, -30, 0])
    jolt = pose(raised, hips=[0.0, 0.70, -0.02], hr=[-12, 10, 0], sp=[-4, 6, 0], ch=[-6, 4, 0], hd=[0, -14, 0],
        R=dict(p=[-0.10, 0.74, 0.62], e=[-1, -0.3, 0.1]), W=dict(d=[0.0, 0.86, 0.5]), L=dict(p=[0.52, -0.55, 0.05]))
    hold_ = pose(jolt, hips=[0.0, 0.74, -0.02], R=dict(p=[-0.10, 0.70, 0.66]))
    c['ult3'] = part(56, 38, [(0, pose(watch, hips=[0.0, 0.82, 0.02]), 'io', 'angry'), (12, gather, 'io', 'angry'), (22, raised, 'io', 'shout'), (30, strain, 'io', 'angry'),
                              (35, pose(raised, hips=[0.0, 0.915, -0.02]), 'io', 'shout'), (38, jolt, 'acc', 'shout'), (44, hold_, 'out', 'shout'), (50, pose(hold_, hips=[0.0, 0.76, -0.02]), 'io', 'angry'), (56, hold_, 'io', 'angry')],
                     limb='weapon', look=0.0, hold=holds((0, VAJ)), expr='shout')

    # ---- turns his back on it and hangs the vajra back ------------------------------------------------------------------
    start = turn(pose(hold_, R=dict(p=[-0.12, 0.14, 0.82], e=[-1, -0.6, 0]), W=dict(d=[0.0, 0.6, 0.8]), hd=[0, 4, 0]), 180)
    half = turn(pose(G, hips=[0.0, 0.84, 0.0], hr=[-10, 6, 0], R=dict(p=[-0.40, -0.62, 0.30], e=[-1, -0.3, -0.5], c=fist), W=dict(d=[0.1, -0.5, 0.86]),
                     L=dict(p=[0.12, -0.80, 0.08], e=[0.8, 0, -1], c=0.4), fr=fr(z=0.20, lift=0.03), fl=fl(z=-0.16)), 90)
    cool = pose(G, hips=[0.0, 0.89, 0.0], hr=[-14, 2, 0], sp=[-4, 0, 0], ch=[-6, 0, 0], hd=[0, 8, 0],
        L=dict(p=[0.12, -0.92, 0.04], e=[0.8, 0, -1], palm=[-1, 0, 0], c=0.4), R=dict(p=[-0.34, -0.74, 0.32], e=[-1, -0.3, -0.5], c=fist), W=dict(d=[0.05, -0.6, 0.8]),
        fr=fr(z=0.24, pitch=2), fl=fl(z=-0.16, pitch=6))
    away = belt(cool, hr=[-28, 4, 0], hd=[-24, 10, 0])
    c['ultEnd'] = part(40, 0, [(0, start, 'io', 'angry'), (8, half, 'io', 'neutral'), (16, cool, 'io', 'neutral'), (26, away, 'io', 'neutral'),
                               (31, pose(away, hips=[0.0, 0.885, 0.0]), 'io', 'smirk'), (40, pose(G, hd=[-20, 10, 0]), 'io', 'smirk')],
                       look=0.0, hold=holds((0, VAJ), (27, NONE)), expr='neutral')


# ---- his own round poses, throw, get-up and signatures ----------------------------------------------------------------
def own(c, air):
    fist = [1, 1]
    def fr(x=-0.11, z=0.36, lift=0.0, **o): return dict(p=[x, lift, z], **o)
    def fl(x=0.16, z=-0.24, lift=0.0, **o): return dict(p=[x, lift, z], **o)
    guard_r = dict(p=[0.14, -0.10, 0.66], e=[-0.45, -1, -0.1], c=fist)

    def seq(n, keys, **o):
        o.setdefault('fade', 0.1); o.setdefault('look', 0.6)
        return clip(keys=[K(t * F, p, e, x) for t, p, e, x in keys], dur=n * F, **o)

    # throw: he takes the collar with both hands (they are held 0.8 m in front), two knees into the body,
    # then both palms in the chest and the charge lets go: the rules launch them on tick 25
    reach = pose(G, hips=[0.0, 0.83, 0.14], hr=[-4, 14, 0], sp=[0, 8, 0], ch=[0, 6, 0], hd=[0, 8, 0], R=dict(p=[0.22, 0.02, 0.90], e=[-1, -0.6, 0], palm=[1, 0, 0], c=0.15),
                 L=dict(p=[-0.22, -0.02, 0.90], e=[1, -0.6, 0], palm=[-1, 0, 0], c=0.15), fr=fr(z=0.54, pitch=0), fl=fl(z=-0.20, pitch=34, yaw=34))
    seize = pose(reach, R=dict(p=[0.20, 0.04, 0.80], c=0.9), L=dict(p=[-0.20, 0.0, 0.80], c=0.9))
    haul = pose(seize, hips=[0.0, 0.88, 0.02], hr=[-20, 4, 0], R=dict(p=[0.14, -0.04, 0.66]), L=dict(p=[-0.14, -0.08, 0.66]), fr=fr(z=0.40, lift=0.04))
    knee = pose(seize, hips=[0.05, 0.93, 0.14], hr=[14, -12, 0], sp=[0, -4, 0], ch=[0, 10, 0], hd=[0, 16, 0], R=dict(p=[0.20, -0.16, 0.72]), L=dict(p=[-0.20, -0.18, 0.72]),
                fr=dict(k=[0.02, -0.34, 0.50], pitch=55, knee=[0, 0.4, 1]), fl=fl(z=-0.04, pitch=50, yaw=30))
    wind = pose(G, hips=[0.0, 0.74, -0.04], hr=[-6, 18, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 2, 0], R=dict(p=[0.10, -0.40, 0.28], e=[-1, -0.2, -0.7], palm=[0, 0, 1], c=0.1, flex=-40),
                L=dict(p=[-0.10, -0.42, 0.30], e=[1, -0.2, -0.7], palm=[0, 0, 1], c=0.1, flex=-40), fr=fr(z=0.40), fl=fl(z=-0.30))
    blast = pose(G, hips=[-0.01, 0.80, 0.22], hr=[6, 14, 0], sp=[0, 10, 0], ch=[0, 6, 0], hd=[0, 10, 0], R=dict(p=[0.20, -0.08, 1.02], e=[-1, -0.7, 0], palm=[0, 0, 1], c=0.08, flex=-60, spread=1),
                 L=dict(p=[-0.22, -0.14, 1.0], e=[1, -0.7, 0], palm=[0, 0, 1], c=0.08, flex=-60, spread=1), fr=fr(z=0.66, pitch=0), fl=fl(z=-0.26, pitch=40, yaw=36))
    c['throw'] = clip(keys=[K(t * F, p, e, x) for t, p, e, x in (
        (0, G, 'io', 'neutral'), (3, mix(G, reach, 0.6), 'io', 'angry'), (5, reach, 'acc', 'angry'), (7, seize, 'out', 'angry'), (9, haul, 'io', 'angry'), (12, knee, 'acc', 'shout'), (14, knee, 'lin', 'shout'),
        (17, haul, 'io', 'angry'), (20, wind, 'io', 'angry'), (25, blast, 'acc', 'shout'), (29, pose(blast, hips=[-0.01, 0.79, 0.24]), 'out', 'shout'), (37, G, 'io', 'neutral'))],
        dur=37 * F, phases=hit(37, 5, 2), limb='handR', fade=0.07, look=0.4)

    # get-up: a kip-up. Knees to the chest, the hands beside the head, the legs whip out and he lands on his feet
    lying = pose(air, hips=[0, 0.17, -0.10], hr=[0, -88, 0], sp=[0, 1, 0], ch=[0, -2, 0], hd=[12, -78, 0], R=dict(p=[-0.80, -0.12, -0.20], e=[0, 0.2, 1], palm=[0, 1, 0], c=0.3),
                 L=dict(p=[0.72, -0.13, 0.30], e=[0.3, 0.2, -1], palm=[0, 1, 0], c=0.4), fr=dict(k=[-0.16, -0.06, 0.98], pitch=15, yaw=-28, knee=[0, 1, 0]), fl=dict(k=[0.30, -0.04, 0.82], pitch=10, yaw=30, knee=[0.2, 1, 0]))
    tuck = pose(lying, hips=[0, 0.24, -0.12], hr=[0, -98, 0], sp=[0, 14, 0], ch=[0, 14, 0], hd=[0, -48, 0], R=dict(p=[-0.62, 0.02, -0.30], e=[-0.4, 1, -0.2], c=0.2), L=dict(p=[0.62, 0.02, -0.30], e=[0.4, 1, -0.2], c=0.2),
                fr=dict(k=[-0.30, 0.34, 0.46], pitch=20, yaw=-14, knee=[-0.35, 0.2, 1]), fl=dict(k=[0.34, 0.32, 0.44], pitch=20, yaw=14, knee=[0.35, 0.2, 1]))
    whip = pose(lying, hips=[0, 0.66, 0.02], hr=[0, -46, 0], sp=[0, -10, 0], ch=[0, -8, 0], hd=[0, -12, 0], R=dict(p=[-0.56, 0.10, -0.55], e=[-1, -0.3, 0], c=0.3), L=dict(p=[0.56, 0.10, -0.55], e=[1, -0.3, 0], c=0.3),
                fr=dict(k=[-0.14, -0.42, 0.84], pitch=30, knee=[0, 1, 0.2]), fl=dict(k=[0.18, -0.55, 0.74], pitch=30, knee=[0, 1, 0.2]))
    plant = pose(G, hips=[0, 0.52, -0.08], hr=[-12, 8, 0], sp=[0, 20, 0], ch=[0, 14, 0], hd=[0, 6, 0], R=dict(p=[0.02, -0.34, 0.66], e=[-1, -0.5, -0.2], c=fist), L=dict(p=[0.02, -0.34, 0.60], e=[1, -0.5, -0.2], c=fist),
                 fr=fr(x=-0.20, z=0.26, pitch=20), fl=fl(x=0.24, z=-0.16, pitch=36))
    c['getup'] = seq(57, [(0, lying, 'io', 'hurt'), (13, tuck, 'io', 'angry'), (17, pose(tuck, hips=[0, 0.25, -0.13]), 'io', 'angry'), (23, whip, 'out', 'shout'), (29, plant, 'in', 'shout'),
                          (34, pose(plant, hips=[0, 0.47, -0.08]), 'out', 'angry'), (44, pose(G, hips=[0, 0.90, 0.0]), 'io', 'angry'), (57, G, 'io', 'neutral')], fade=0.08, then='idle', plant=False, expr='angry')

    # taunt: two snaps at the air, then the lead hand asks for more
    jab_ = pose(G, hips=[0, 0.84, 0.10], hr=[26, 8, 0], ch=[12, 4, 0], R=dict(p=[0.17, 0.08, 1.0], e=[-1, -0.3, 0], palm=[0, -1, 0], c=fist), fr=fr(z=0.46, lift=0.02))
    two = pose(G, hips=[-0.02, 0.83, 0.12], hr=[-34, 9, 0], ch=[-18, 5, 0], L=dict(p=[-0.30, 0.06, 0.96], e=[1, 0, 0], palm=[0, -1, 0], c=fist), R=dict(p=[0.14, 0.0, 0.40], c=fist), fl=fl(pitch=46, yaw=14))
    ask = pose(G, hips=[0.02, 0.90, -0.04], hr=[14, -4, 0], sp=[0, -4, 0], hd=[0, -2, 10], R=dict(p=[0.10, -0.14, 0.92], e=[-0.4, -1, 0], palm=[0, 1, 0], flex=-8, c=[0.05, 0.1]),
               L=dict(p=[0.14, -0.82, 0.02], e=[1, 0, -0.6], c=0.9), fr=fr(z=0.30, pitch=4), fl=fl(z=-0.22, pitch=10))
    curl = pose(ask, R=dict(c=[0.9, 1], flex=24))
    c['taunt'] = seq(81, [(0, G, 'io', 'neutral'), (6, jab_, 'acc', 'shout'), (11, G, 'io', 'angry'), (16, two, 'acc', 'shout'), (22, G, 'io', 'smirk'), (32, ask, 'snap', 'smirk'), (40, curl, 'io', 'smirk'),
                          (46, ask, 'io', 'smirk'), (54, curl, 'io', 'smirk'), (60, pose(ask, hips=[0.02, 0.885, -0.04]), 'io', 'smirk'), (81, G, 'io', 'neutral')], then='idle')

    # win: rolls the neck, pulls the wrap tight with the other hand, then one fist to the sky and it stays there
    loose = pose(G, hips=[0, 0.92, -0.02], hr=[10, 0, 0], sp=[0, 0, 0], ch=[0, 0, 0], hd=[0, 6, 0], R=dict(p=[-0.14, -0.94, 0.10], e=[-0.5, 0, -1], palm=[1, 0, 0], c=0.5),
                 L=dict(p=[0.14, -0.94, 0.04], e=[0.5, 0, -1], palm=[-1, 0, 0], c=0.5), fr=fr(x=-0.15, z=0.18, pitch=0), fl=fl(x=0.17, z=-0.08, pitch=0, yaw=36))
    wrap = pose(loose, hd=[4, 20, 0], ch=[0, 6, 0], R=dict(p=[0.34, -0.40, 0.50], e=[-1, -0.6, 0], palm=[0, -1, 0], c=1), L=dict(p=[-0.30, -0.42, 0.56], e=[1, -0.6, 0], palm=[0, 1, 0], c=[0.5, 0.6]))
    pull = pose(wrap, R=dict(p=[0.10, -0.22, 0.46]), hd=[0, 16, -6])
    up = pose(loose, hips=[0.02, 0.935, -0.02], hr=[22, -4, -3], sp=[4, -4, 0], ch=[4, -8, 3], hd=[14, -6, -6], R=dict(p=[-0.22, 0.95, 0.22], e=[-1, -0.1, 0.4], palm=[0, 0, -1], c=1),
              L=dict(p=[0.20, -0.72, -0.08], e=[1, 0, -0.4], palm=[-1, 0, 0], flex=20, c=0.8))
    c['win'] = seq(150, [(0, G, 'io', 'neutral'), (20, loose, 'io', 'neutral'), (32, pose(loose, hd=[-12, -4, 14]), 'io', 'closed'), (46, pose(loose, hd=[12, 8, -14]), 'io', 'closed'), (60, wrap, 'io', 'neutral'),
                         (72, pull, 'snap', 'angry'), (84, wrap, 'io', 'neutral'), (92, pose(loose, hips=[0, 0.84, -0.02], R=dict(p=[0.10, -0.50, 0.34])), 'io', 'angry'), (100, up, 'out', 'shout'),
                         (118, pose(up, ch=[4, -11, 3]), 'io', 'smirk'), (150, pose(up, hips=[0.0, 0.93, -0.02], hd=[20, -4, -4]), 'io', 'smirk')], fade=0.15, look=0.2)

    # sig1: a slip and a trap, the lead hand catching the arm
    slip = pose(G, hips=[0.08, 0.78, -0.08], hr=[-28, 8, 8], sp=[-6, 8, 6], ch=[-8, 6, 6], hd=[0, 10, 4], R=dict(p=[0.24, -0.06, 0.72], e=[-0.8, -1, 0], palm=[1, 0, 0], c=0.3),
                L=dict(p=[-0.20, 0.10, 0.42], c=fist), fr=fr(z=0.40), fl=fl(z=-0.28))
    c['sig1'] = seq(52, [(0, G, 'io', 'angry'), (4, pose(slip, hips=[0.09, 0.77, -0.09]), 'snap', 'angry'), (9, slip, 'io', 'angry'), (22, pose(slip, hips=[0.07, 0.79, -0.075], ch=[-8, 3, 6]), 'io', 'angry'),
                         (36, pose(slip, hips=[0.085, 0.775, -0.085]), 'io', 'angry'), (52, G, 'io', 'neutral')], fade=0.05)
    # sig2: up on his toes and the fist driven down into the ground
    high = pose(G, hips=[0, 0.93, -0.02], hr=[-20, -6, 0], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -4, 0], R=dict(p=[-0.30, 0.80, 0.24], e=[-1, 0, 0], c=fist), L=dict(p=[0.30, 0.10, 0.55], c=fist),
                fr=fr(z=0.34, lift=0.10, pitch=24), fl=fl(pitch=50))
    down = pose(G, hips=[0, 0.46, 0.06], hr=[10, 30, 0], sp=[0, 20, 0], ch=[0, 12, 0], hd=[0, 8, 0], R=dict(p=[0.30, -0.86, 0.44], e=[-1, 0.3, 0], palm=[1, 0, 0], c=fist),
                L=dict(p=[0.45, -0.20, -0.50], e=[1, 0, -0.4], c=fist), fr=fr(x=-0.24, z=0.46), fl=fl(x=0.24, z=-0.30, pitch=56))
    c['sig2'] = clip(keys=[K(t * F, p, e, x) for t, p, e, x in ((0, G, 'io', 'angry'), (6, pose(G, hips=[0, 0.70, -0.02], sp=[0, 14, 0]), 'io', 'angry'), (13, high, 'out', 'shout'), (18, down, 'acc', 'shout'),
                                                                (21, pose(down, hips=[0, 0.44, 0.07]), 'out', 'shout'), (28, down, 'io', 'angry'), (44, G, 'io', 'neutral'))],
                     dur=44 * F, phases=hit(44, 18, 4), limb='handR', fade=0.08, look=0.4)
    # finisher (the rules' stand-in): the thunder lance, the whole body behind one straight fist
    coil = pose(G, hips=[0.04, 0.72, -0.16], hr=[44, 12, 0], sp=[8, 10, 0], ch=[12, 8, 0], hd=[0, 8, 0], L=dict(p=[0.62, -0.32, -0.30], e=[1, -0.2, -0.6], palm=[0, 1, 0], c=fist),
                R=dict(p=[0.10, 0.02, 0.85], c=0.2, palm=[0, -1, 0]), fr=fr(z=0.36), fl=fl(z=-0.30, pitch=30))
    lance = pose(G, hips=[-0.02, 0.76, 0.30], hr=[-36, 22, 0], sp=[-12, 10, 0], ch=[-18, 8, 0], hd=[-2, 14, 0], L=dict(p=[-0.30, 0.02, 1.04], e=[1, 0.2, 0], palm=[0, -1, 0], c=fist),
                 R=dict(p=[-0.40, -0.40, -0.55], e=[-1, 0.2, -0.3], c=fist), fr=fr(z=0.74, pitch=0), fl=fl(z=-0.24, yaw=24, pitch=52))
    c['finisher'] = clip(keys=[K(t * F, p, e, x) for t, p, e, x in ((0, G, 'io', 'angry'), (11, coil, 'io', 'angry'), (17, pose(coil, hips=[0.04, 0.70, -0.14]), 'io', 'angry'), (20, lance, 'acc', 'shout'),
                                                                    (23, pose(lance, hips=[-0.02, 0.755, 0.33]), 'out', 'shout'), (31, lance, 'io', 'shout'), (47, pose(mix(lance, G, 0.6), fr=fr(z=0.52, lift=0.03)), 'io', 'angry'), (61, G, 'io', 'neutral'))],
                         dur=61 * F, phases=hit(61, 20, 11), limb='handL', fade=0.09, look=0.4)
