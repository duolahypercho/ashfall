# WUKONG, the monkey king: a playful acrobat. Low stance, the staff is a pole to strike with, vault on, climb and sit on;
# never two blows with the same rhythm (a feint, a double tap, a long coil, a spin).
from kit import *

# Open stance, left side leading: chest, face and gold band to the camera, the tail behind him. The right hand is at the
# rear hip, the left hand (ahead on the shaft, lpos > 0) guides; in a thrust the staff runs through it.
G = pose(stance('wukong'), hips=[0, 0.8, 0], hr=[-58, 8, 0], sp=[-12, 6, 0], ch=[-16, 4, 0], hd=[-22, 4, 0],
         fl=dict(p=[0.14, 0, 0.42], yaw=-20, pitch=6), fr=dict(p=[-0.24, 0, -0.26], yaw=-66, pitch=18),
         R=dict(p=[-0.42, -0.56, 0.26], e=[-1, -0.1, -0.6], palm=[1, 0, 0], c=[0.85, 0.9]), L=dict(p=[0.3, -0.5, 0.45], e=[1, -0.6, 0]),
         W=dict(d=[0.1, 0.42, 0.9], two=1, lpos=0.42))

# ---- my own timing: exact ticks for the ultimates, hips first, hands last -------------------------------------------
LAG = dict(hips=0.0, feet=0.0, spine=0.014, chest=0.028, head=0.045, elbow=0.036, arms=0.052)      # what bake.py adds
LEAD = dict(hips=0.028, feet=0.012, spine=0.018, chest=0.012, head=0.0, elbow=0.006, arms=0.0)     # what I want


def _group(o):
    if o < SP: return 'hips'
    if o < CH: return 'spine'
    if o < HD: return 'chest'
    if o < HL: return 'head'
    if o < FL: return 'elbow' if (o - HL) % 12 in (3, 4, 5) else 'arms'
    if o < SPIN: return 'feet'
    if o < IDX_R: return None                    # spin: exact
    if o >= PROPS: return None
    return 'arms'


GROUP = [_group(o) for o in range(N)]
EASE = dict(io=lambda u: u * u * (3 - 2 * u), lin=lambda u: u, **{'in': lambda u: u * u}, out=lambda u: 1 - (1 - u) ** 2,
            acc=lambda u: u ** 2.6, snap=lambda u: 1 - (1 - u) ** 4)


def _at(keys, t):
    if t <= keys[0][0]: return keys[0][1]
    for i in range(1, len(keys)):
        t1, p1, e = keys[i][:3]
        if t <= t1:
            t0, p0 = keys[i - 1][:2]
            return mix(p0, p1, EASE[e]((t - t0) / (t1 - t0)))
    return keys[-1][1]


def seq(ticks, keys, faces=(), **o):
    """keys: (tick, pose, ease). Contact poses land on their tick exactly. No strike phases: the game plays it 1:1."""
    dur = ticks / 60.0
    ks = [(k[0] / 60.0, k[1], k[2] if len(k) > 2 else 'io') for k in keys]

    def face(t):
        out = None
        for tick, name in faces:
            if t * 60 >= tick - 0.01: out = name
        return out

    out = [K(0, ks[0][1], 'lin', face(0))]
    f = 1
    while f / 60.0 < dur - 0.058:
        t = f / 60.0
        p = [0.0] * N
        cache = {}
        for i in range(N):
            g = GROUP[i]
            s = t if g is None else t + LAG[g] + LEAD[g]
            if s not in cache: cache[s] = _at(ks, min(s, dur))
            p[i] = cache[s][i]
        out.append(K(t, p, 'lin', face(t)))
        f += 1
    out.append(K(dur, ks[-1][1], 'lin', face(dur)))
    o.setdefault('fade', 0.06)
    return clip(keys=out, dur=dur, **o)


def S(s, a, r): return (s / 60.0, a / 60.0, r / 60.0)


def W(d, two=1, lpos=0.42): return dict(d=d, two=two, lpos=lpos)


def A(p, e=None, palm=None, c=None, **o):
    h = dict(p=p, **o)
    if e is not None: h['e'] = e
    if palm is not None: h['palm'] = palm
    if c is not None: h['c'] = c
    return h


def F(x, z, lift=0.0, **o): return dict(p=[x, lift, z], w=0, **o)


def Kf(x, y, z, **o):
    o.setdefault('knee', [0, 0.5, 0])
    return dict(k=[x, y, z], **o)


NONE = {'weaponR': ''}
# a free left hand: out for balance, the way an ape carries it
FREE = A([0.6, -0.35, 0.2], e=[1, -0.3, -0.7], palm=[0, -1, 0], c=[0.2, 0.4], spread=1)
BACK_L = A([0.55, -0.1, -0.45], e=[0.6, -0.4, -1], palm=[0, -1, 0], c=[0.2, 0.4], spread=1)


def normals(c):
    # ---- far J J: two thrusts. The front hand stays, the rear hand drives, and the staff runs through the front hand ------
    c['jab'] = attack(G, S(6, 3, 11), limb='weapon', expr='angry', over=0.05, settle=0.0,
        anti=dict(hips=[0, 0.77, -0.1], hr=[-70, 8, 0], R=A([-0.84, -0.46, 0.2]), W=W([0.1, 0.22, 0.97], 1, 0.62)),
        chamber=dict(R=A([-0.76, -0.48, 0.08]), W=W([0.1, 0.18, 0.98], 1, 0.66)),
        strike=dict(hips=[0, 0.75, 0.22], hr=[-36, 12, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[-16, 8, 0], R=A([-0.46, -0.3, 0.52], e=[-1, -0.5, -0.4]),
                    fl=F(0.14, 0.7, pitch=0, yaw=-12), fr=F(-0.24, -0.26, pitch=34, yaw=-56), W=W([0.06, 0.03, 1], 1, 0.2)),
        back=dict(hips=[0, 0.8, 0.02]), tail=[[0.0, 0, 0], [0.1, -30, 30], [0.2, 20, 10], [0.33, 0, 0]])
    deep = pose(G, hips=[0, 0.68, 0.3], hr=[-32, 18, 0], sp=[-4, 12, 0], ch=[-6, 8, 0], hd=[-16, 6, 0], R=A([-0.42, -0.04, 0.72], e=[-1, -0.6, -0.2]),
                fl=F(0.14, 0.84, pitch=0, yaw=-6), fr=F(-0.24, -0.24, pitch=48, yaw=-52), W=W([0.04, 0.03, 1], 1, 0.18))
    cock = pose(G, hips=[0, 0.86, -0.12], hr=[-76, 0, 0], sp=[-14, 0, 0], ch=[-18, -4, 0], hd=[-24, -2, -8], R=A([-0.8, -0.1, 0.04], e=[-1, -0.4, -0.3]), W=W([0.08, 0.06, 1], 1, 0.72))
    c['cross'] = timed([K(0, G), K(4 / 60, cock, 'out', 'smirk'), K(7 / 60, deep, 'acc', 'shout'), K(7 / 60 + 0.04, pose(deep, hips=[0, 0.67, 0.32]), 'out'),
                        K(11 / 60, deep, 'io'), K(16 / 60, pose(G, hips=[0, 0.76, 0.1], W=W([0.1, 0.3, 0.95], 1, 0.34)), 'io', 'neutral'), K(23 / 60, G, 'io', 'neutral')],
                       phases=S(7, 3, 13), limb='weapon', fade=0.06, look=0.3, tail=[[0.0, 0, 0], [0.07, 30, 20], [0.14, -40, 35], [0.38, 0, 0]])

    # ---- close J J: the staff end comes up under the chin, then he turns his back and lets the heel (the tail) slap -------
    c['jabC'] = attack(G, S(6, 3, 11), limb='weapon', expr='smirk', over=0.05, settle=0.0,
        anti=dict(hips=[0, 0.64, -0.06], hr=[-62, 20, 0], sp=[-12, 14, 0], R=A([-0.52, -0.68, 0.2]), W=W([0.26, -0.12, 0.96], 1, 0.46)),
        chamber=dict(hips=[0, 0.62, -0.08], W=W([0.26, -0.16, 0.95], 1, 0.46)),
        strike=dict(hips=[0, 0.9, 0.16], hr=[-40, -6, 0], sp=[-8, -6, 0], ch=[-10, -8, 0], hd=[-20, -8, 0], R=A([-0.52, -0.18, 0.48], e=[-1, -0.8, -0.2]),
                    fl=F(0.14, 0.52, pitch=20), W=W([0.02, 0.8, 0.6], 1, 0.4)),
        follow=dict(R=A([-0.55, 0.06, 0.42]), W=W([0.0, 0.96, 0.28], 0), L=A([0.55, -0.4, -0.2], spread=1)),
        back=dict(hips=[0, 0.82, 0.02]), tail=[[0.0, 0, 0], [0.1, 0, -20], [0.2, -20, 45], [0.33, 0, 0]])
    # the heel (and the tail over it): he never turns his back, the rear leg whips through under an open chest
    hold_ = dict(R=A([-0.66, -0.05, 0.25], e=[-1, -0.7, -0.2], c=0.9), L=A([0.62, 0.05, 0.3], spread=1), W=W([-0.3, 0.95, 0.0], 0))
    cock = pose(G, hips=[0, 0.84, 0.02], hr=[-76, 0, 0], fr=Kf(-0.2, -0.6, -0.4, pitch=40), fl=F(0.14, 0.3), **hold_)
    slap = pose(G, hips=[0, 0.86, 0.16], hr=[-44, -26, 0], sp=[-6, -8, 0], ch=[-10, -6, 0], hd=[-22, 4, 0], fr=Kf(-0.14, -0.4, 0.9, pitch=-20), fl=F(0.14, 0.3, pitch=20), **hold_)
    c['crossC'] = timed([K(0, G), K(3 / 60, cock, 'io', 'smirk'), K(7 / 60, slap, 'acc', 'shout'), K(10 / 60, slap, 'lin'), K(16 / 60, pose(cock, fr=Kf(-0.36, -0.8, 0.0)), 'io', 'smirk'), K(23 / 60, G, 'io', 'neutral')],
                        phases=S(7, 3, 13), limb='footR', plant=False, fade=0.06, look=0.2, tail=[[0.0, 0, 0], [0.07, 0, -20], [0.13, 30, 65], [0.38, 0, 0]])

    # ---- K: the staff is planted and he swings out on it, both feet first; the tail flies up behind to balance ------------
    plant_ = pose(G, hips=[0, 0.76, 0.0], hr=[-34, 16, 0], sp=[-6, 8, 0], ch=[-8, 4, 0], R=A([-0.3, -0.12, 0.72], e=[-1, -0.6, 0]), L=A([0.5, -0.1, 0.55], e=[1, -0.7, 0]),
                  fr=F(-0.2, 0.2), fl=F(0.2, -0.26, pitch=40), W=W([-0.1, -0.92, 0.36], 0))
    vault = pose(G, hips=[0.12, 1.22, 0.3], hr=[-20, -40, 8], sp=[-4, -4, 0], ch=[-6, 8, 0], hd=[-14, 6, 0], R=A([-0.46, -0.16, 0.62], e=[-1, -0.6, 0]), L=A([0.65, 0.3, 0.1], e=[1, -0.7, 0], spread=1),
                 fr=Kf(-0.06, -0.12, 0.98, pitch=-20), fl=Kf(0.16, -0.4, 0.78, pitch=-10), W=W([-0.16, -0.98, 0.1], 0))
    fall = pose(G, hips=[0, 0.92, 0.22], hr=[-40, -6, 0], fr=Kf(-0.1, -0.78, 0.3), fl=Kf(0.16, -0.7, 0.3, pitch=30), R=A([-0.3, -0.3, 0.6]), L=A([0.6, -0.2, 0.3], spread=1), W=W([-0.2, 0.6, 0.77], 0))
    c['roundhouse'] = timed([K(0, G), K(5 / 60, plant_, 'out', 'angry'), K(10 / 60, vault, 'acc', 'shout'), K(15 / 60, pose(vault, hips=[0.12, 1.24, 0.36], fr=Kf(-0.1, -0.16, 0.96)), 'out'),
                             K(21 / 60, fall, 'io', 'smirk'), K(26 / 60, pose(G, hips=[0, 0.7, 0.04], R=A([-0.36, -0.3, 0.45]), W=W([0.08, 0.7, 0.71], 0), L=A([0.55, -0.4, 0.3])), 'in'), K(32 / 60, G, 'io', 'neutral')],
                            phases=S(10, 5, 17), limb='footR', plant=False, fade=0.06, look=0.4, tail=[[0.0, 0, 0], [0.08, 0, -25], [0.17, 10, 60], [0.28, -15, 45], [0.45, 20, -10], [0.53, 0, 0]])

    # ---- S+K: down on one heel, the staff is whipped across the floor and he goes right round after it ----------------
    low = pose(G, hips=[0, 0.52, -0.06], hr=[-72, 14, 0], sp=[-16, 10, 0], ch=[-18, 8, 0], hd=[-10, 6, 0], R=A([-0.6, -0.62, 0.06], e=[-1, -0.3, -0.6]),
               fr=F(-0.32, -0.36, yaw=-66), fl=F(0.3, 0.42, yaw=-20), W=W([-0.7, -0.2, 0.68], 1, 0.4))
    sweep = pose(low, hips=[0, 0.47, 0.1], hr=[-38, 24, 0], sp=[-8, 14, 0], ch=[-8, 8, 0], R=A([-0.3, -0.74, 0.48], e=[-1, -0.3, -0.2]), fl=F(0.2, 0.62, pitch=0), W=W([0.06, -0.18, 0.98], 1, 0.4))
    past = pose(sweep, spin=[0, 80, 0], W=W([0.42, -0.16, 0.9], 1, 0.4))
    on = pose(G, spin=[0, 260, 0], hips=[0, 0.56, 0.0], R=A([-0.56, -0.55, 0.35]), W=W([0.2, 0.05, 0.98], 1, 0.4))
    c['sweep'] = timed([K(0, G), K(2 / 60, pose(G, R=A([-0.74, -0.56, 0.3])), 'lin'), K(6 / 60, low, 'out', 'angry'), K(11 / 60, sweep, 'acc', 'shout'), K(15 / 60, past, 'lin'), K(24 / 60, on, 'lin', 'smirk'),
                        K(31 / 60, pose(G, spin=[0, 360, 0], hips=[0, 0.7, 0.0]), 'out'), K(39 / 60, pose(G, spin=[0, 360, 0]), 'io', 'neutral')],
                       phases=S(11, 5, 23), limb='weapon', plant=False, fade=0.07, look=0.3, tail=[[0.0, 0, 0], [0.1, 55, 25], [0.19, -60, 30], [0.4, -50, 35], [0.55, 25, 0], [0.65, 0, 0]])

    # ---- L: the staff goes back over his head, a little hop, and all of him comes down with it -------------------------
    back1 = pose(G, hips=[0, 0.7, -0.08], hr=[-66, 14, 0], R=A([-0.58, -0.25, 0.1]), L=A([0.45, -0.15, 0.65], e=[1, -0.6, 0], spread=1), W=W([0.0, 0.8, 0.6], 0))
    over = pose(G, hips=[0, 1.04, -0.04], hr=[-48, -12, 0], sp=[-10, -10, 0], ch=[-10, -14, 0], hd=[-20, -10, 0], R=A([-0.66, 0.6, -0.05], e=[-1, -0.2, -0.2]), L=A([0.45, 0.05, 0.65], e=[1, -0.6, 0], spread=1),
                fr=Kf(-0.2, -0.66, -0.25, pitch=40), fl=Kf(0.18, -0.6, 0.35), W=W([0.04, 0.5, -0.86], 0))
    top = pose(over, hips=[0, 1.08, 0.04], R=A([-0.62, 0.66, 0.26]), W=W([0.02, 0.99, 0.12], 0))
    slam = pose(G, hips=[0, 0.52, 0.26], hr=[-38, 30, 0], sp=[-8, 22, 0], ch=[-8, 16, 0], hd=[-18, 6, 0], R=A([-0.24, -0.52, 0.5], e=[-1, -0.4, -0.2]),
                fl=F(0.18, 0.72, pitch=0, yaw=-10), fr=F(-0.3, -0.28, pitch=34), W=W([0.04, -0.3, 0.95], 1, 0.42))
    c['heavy'] = timed([K(0, G), K(5 / 60, back1, 'io', 'smirk'), K(11 / 60, over, 'out', 'shout'), K(14 / 60, top, 'lin'), K(16 / 60, slam, 'in', 'shout'),
                        K(19 / 60, pose(slam, hips=[0, 0.48, 0.29], W=W([0.04, -0.38, 0.92], 1, 0.42)), 'out'), K(24 / 60, slam, 'io'),
                        K(32 / 60, pose(G, hips=[0, 0.7, 0.1]), 'io', 'smirk'), K(42 / 60, G, 'io', 'neutral')],
                       phases=S(16, 5, 21), limb='weapon', plant=False, fade=0.07, look=0.3, tail=[[0.0, 0, 0], [0.18, 0, -30], [0.27, -10, 65], [0.45, 10, 50], [0.7, 0, 0]])

    # ---- S+L: the staff stabs upward and he runs up it into the air, one foot kicking the sky --------------------------
    coil = pose(G, hips=[0, 0.54, 0.0], hr=[-48, 24, 0], sp=[-10, 16, 0], ch=[-12, 10, 0], R=A([-0.4, -0.72, 0.3], e=[-1, -0.2, -0.6]), L=A([0.5, -0.55, 0.45], e=[1, -0.4, 0], spread=1),
                fr=F(-0.26, -0.26), fl=F(0.2, 0.42, pitch=10), W=W([0.04, -0.3, 0.95], 0))
    rise = pose(G, hips=[0, 1.12, 0.16], hr=[-30, -22, 0], sp=[-6, -12, 0], ch=[-8, -10, 0], hd=[-14, -18, 0], R=A([-0.36, 0.4, 0.72], e=[-1, -0.8, 0]), L=A([0.55, -0.1, -0.35], spread=1),
                fr=Kf(-0.14, -0.05, 0.86, pitch=-10), fl=Kf(0.14, -0.86, -0.25, pitch=55), W=W([0.14, 0.82, 0.55], 0))
    top_ = pose(rise, hips=[0, 1.45, 0.14], hr=[-20, -34, 0], R=A([-0.5, 0.78, 0.3]), fr=Kf(-0.12, 0.1, 0.8), fl=Kf(0.14, -0.6, -0.4, pitch=40), W=W([0.1, 0.99, -0.06], 0))
    c['uppercut'] = timed([K(0, G), K(5 / 60, coil, 'io', 'angry'), K(10 / 60, rise, 'acc', 'shout'), K(16 / 60, top_, 'out', 'shout'),
                           K(24 / 60, pose(G, hips=[0, 1.0, 0.06], fr=Kf(-0.12, -0.7, -0.2), fl=Kf(0.16, -0.66, 0.35), R=A([-0.45, 0.2, 0.55]), L=A([0.55, -0.2, 0.3], spread=1), W=W([0.0, 0.95, 0.3], 0)), 'in', 'smirk'),
                           K(30 / 60, pose(G, hips=[0, 0.66, 0.02], R=A([-0.38, -0.4, 0.4]), L=A([0.5, -0.4, 0.3]), W=W([0.1, 0.7, 0.7], 0)), 'in'), K(38 / 60, G, 'io', 'neutral')],
                          phases=S(10, 5, 23), limb='weapon', plant=False, fade=0.06, look=0.4, tail=[[0.0, 0, 0], [0.08, 0, 30], [0.17, 0, -55], [0.3, 15, -45], [0.5, 0, 25], [0.63, 0, 0]])

    # ---- forward+K: crouch, spring, hang there grinning, and stamp ------------------------------------------------------
    hold_ = dict(R=A([-0.7, 0.35, -0.05], e=[-1, -0.3, 0], c=0.9), W=W([-0.35, 0.6, -0.72], 0))
    squat = pose(G, hips=[0, 0.48, -0.06], hr=[-36, 34, 0], sp=[-6, 20, 0], L=A([0.4, -0.75, -0.2]), fr=F(-0.28, -0.2), fl=F(0.24, 0.34), **hold_)
    hang = pose(G, hips=[0, 1.55, 0.04], hr=[-40, -10, 8], sp=[-8, -8, 0], ch=[-8, -8, 0], hd=[-22, 8, -12], L=A([0.6, 0.45, 0.1], spread=1),
                fr=Kf(-0.16, -0.35, 0.4, pitch=20), fl=Kf(0.3, -0.3, 0.3, pitch=20), **hold_)
    stomp = pose(G, hips=[0, 0.86, 0.3], hr=[-24, 14, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[-14, 14, 0], L=A([0.6, 0.15, -0.25], spread=1),
                 fr=Kf(-0.06, -0.9, 0.38, pitch=-10), fl=Kf(0.22, -0.3, -0.2, pitch=40), **hold_)
    thud = pose(G, hips=[0, 0.46, 0.26], hr=[-30, 30, 0], sp=[0, 18, 0], L=A([0.6, -0.55, 0.3], spread=1), fr=F(-0.26, 0.6, pitch=0), fl=F(0.3, -0.04, pitch=50), **hold_)
    c['axekick'] = timed([K(0, G), K(5 / 60, squat, 'out', 'angry'), K(12 / 60, hang, 'out', 'smirk'), K(14 / 60, pose(hang, hips=[0, 1.57, 0.07]), 'lin'), K(18 / 60, stomp, 'acc', 'shout'),
                          K(22 / 60, thud, 'out'), K(29 / 60, pose(thud, hips=[0, 0.52, 0.22], hd=[-20, 6, 14]), 'io', 'smirk'),
                          K(35 / 60, pose(G, hips=[0, 0.66, 0.1], R=A([-0.45, -0.25, 0.35]), W=W([-0.1, 0.8, 0.59], 0)), 'io'), K(41 / 60, G, 'io', 'neutral')],
                         phases=S(18, 4, 19), limb='footR', plant=False, fade=0.06, look=0.4, tail=[[0.0, 0, 0], [0.09, 0, -30], [0.2, 10, 55], [0.3, 0, -35], [0.5, 25, 20], [0.68, 0, 0]])

    # ---- in the air -------------------------------------------------------------------------------------------------
    tuck = dict(fr=Kf(-0.18, -0.55, -0.15, pitch=40), fl=Kf(0.22, -0.45, 0.35, pitch=20))
    a0 = pose(G, hips=[0, 0.9, 0.0], R=A([-0.55, -0.35, 0.15], e=[-1, -0.4, -0.4]), L=A([0.55, -0.3, 0.3], spread=1), W=W([0.0, 0.88, 0.47], 0), **tuck)
    c['airPunch'] = attack(a0, S(6, 5, 10), limb='handR', expr='shout', plant=False, settle=0.0,
        anti=dict(hr=[-76, -4, 0], ch=[-22, -6, 0], R=A([-0.6, 0.0, -0.2]), L=A([0.2, 0.0, 0.8])),
        chamber=dict(R=A([-0.62, 0.05, -0.28])),
        strike=dict(hr=[-22, 20, 0], sp=[-4, 10, 0], ch=[-6, 12, 0], hd=[-18, 6, 0], R=A([-0.12, -0.22, 0.92], e=[-1, -0.5, -0.3]), L=A([0.6, -0.15, -0.35], spread=1), W=W([-0.2, 0.98, 0.0], 0)),
        follow=dict(R=A([0.0, -0.4, 0.8])), tail=[[0.0, 0, 0], [0.1, -35, 30], [0.2, 20, 0], [0.35, 0, 0]])
    c['airKick'] = attack(a0, S(8, 5, 12), limb='footR', expr='shout', plant=False,
        anti=dict(hips=[0, 0.92, -0.08], hr=[-50, 30, 0], fr=Kf(-0.18, -0.25, 0.25), fl=Kf(0.2, -0.3, 0.2)),
        chamber=dict(hr=[-30, 14, 0]),
        strike=dict(hips=[0, 0.9, 0.1], hr=[20, -36, 14], sp=[0, 0, 0], ch=[-6, 10, 0], hd=[-16, 10, 0], fr=Kf(-0.08, -0.34, 0.95, pitch=-30), fl=Kf(0.2, -0.3, 0.1, pitch=60),
                    L=A([0.65, 0.25, -0.3], spread=1), R=A([-0.72, 0.15, -0.2]), W=W([-0.3, 0.6, -0.74], 0)),
        follow=dict(fr=Kf(-0.12, -0.45, 0.88)), tail=[[0.0, 0, 0], [0.13, 0, 50], [0.3, 0, 30], [0.42, 0, 0]])
    high = pose(a0, hips=[0, 1.12, -0.06], hr=[-40, -8, 0], sp=[-6, -6, 0], ch=[-8, -6, 0], hd=[-18, 16, 0], R=A([-0.3, 0.05, 0.55], e=[-1, -0.3, 0]),
                fr=Kf(-0.34, -0.45, -0.1), fl=Kf(0.34, -0.45, 0.4), W=W([0.0, -0.93, 0.36], 0), L=A([0.65, 0.15, 0.2], e=[1, -0.4, -0.5], spread=1))
    stake = pose(high, hips=[0, 0.82, 0.02], hr=[-30, 14, 0], sp=[-4, 8, 0], ch=[-6, 4, 0], R=A([-0.24, -0.45, 0.6], e=[-1, -0.3, 0]),
                 fr=Kf(-0.4, -0.5, -0.3, pitch=40), fl=Kf(0.4, -0.5, 0.15, pitch=20), W=W([0.0, -0.92, 0.4], 1, 0.34))
    c['airSpike'] = timed([K(0, a0), K(6 / 60, high, 'out', 'smirk'), K(11 / 60, stake, 'acc', 'shout'), K(16 / 60, pose(stake, hips=[0, 0.8, 0.03]), 'out'),
                           K(24 / 60, pose(a0, hips=[0, 0.92, 0]), 'io', 'neutral'), K(33 / 60, a0, 'io', 'neutral')], phases=S(11, 5, 17), limb='weapon', plant=False, fade=0.06, look=0.4,
                          tail=[[0.0, 0, 0], [0.1, 0, -30], [0.2, 0, 65], [0.4, 0, 20], [0.55, 0, 0]])


def ultimate(c):
    # ---- ultIn 14, hit 14: a low skip, and the staff takes the ankles ---------------------------------------------------
    cock = pose(G, hips=[0, 0.7, -0.04], hr=[30, 14, 0], sp=[8, 12, 0], ch=[14, 8, 0], R=A([0.3, -0.45, 0.6], e=[-0.8, -0.6, 0]), L=FREE, W=W([0.92, 0.1, 0.38], 0))
    skip = pose(cock, hips=[0, 0.82, 0.04], fr=Kf(-0.14, -0.7, 0.4), fl=Kf(0.2, -0.6, -0.4, pitch=40))
    trip = pose(G, hips=[0, 0.46, 0.14], hr=[-18, 28, 0], sp=[-6, 18, 0], ch=[-10, 10, 0], R=A([-0.1, -0.78, 0.64], e=[-1, -0.3, 0]), L=BACK_L,
                fr=F(-0.34, 0.62, pitch=0), fl=F(0.34, -0.34, pitch=40), W=W([0.18, -0.2, 0.96], 0))
    c['ultIn'] = seq(14, [(0, G), (5, cock, 'out'), (10, skip, 'io'), (14, trip, 'acc')], faces=[(0, 'smirk'), (10, 'shout')], plant=False, look=0.5, fade=0.04)

    # ---- ult1 72, clones play ball (10 24 38 52 64): he blows the hair, then conducts from the side, never still ----------
    park = dict(R=A([-0.3, -0.45, 0.1], e=[-1, -0.4, -0.5], c=0.9), W=W([-0.3, 0.93, -0.2], 0))
    up = dict(fr=F(-0.2, 0.2, pitch=8), fl=F(0.22, -0.14, pitch=20))
    base = pose(G, hips=[0, 0.86, 0], hr=[-12, 0, 0], sp=[0, 0, 0], ch=[0, 0, 0], **park, **up)
    pluck = pose(base, hd=[-10, -4, 14], L=A([-0.55, 0.42, 0.2], e=[1, -0.8, 0], palm=[-1, 0, -0.3], c=[0.55, 0.75], idx=-0.3))
    blow = pose(base, hips=[0, 0.8, 0.08], hr=[-4, 8, 0], hd=[0, 10, 0], L=A([-0.22, 0.14, 0.86], e=[1, -0.8, 0], palm=[0, 1, 0.2], flex=-20, c=0.0, spread=1))
    point = pose(base, hips=[0, 0.7, 0.1], hr=[-30, 16, 0], ch=[-10, 8, 0], L=A([0.02, 0.14, 0.95], e=[1, -0.7, 0], palm=[0, -1, 0], c=[0.9, 1], idx=-1),
                 fr=F(-0.24, 0.46, pitch=0), fl=F(0.28, -0.28, pitch=30))
    spin_ = pose(base, spin=[0, 360, 0], hips=[0, 1.3, 0], L=A([0.62, 0.3, 0.2], spread=1), R=A([-0.55, 0.3, 0.2]), W=W([-0.9, 0.3, 0.2], 0),
                 fr=Kf(-0.2, -0.45, 0.35), fl=Kf(0.24, -0.45, -0.1, pitch=30))
    sq = pose(base, spin=[0, 360, 0], R=A([-0.52, -0.45, 0.14]), hips=[0, 0.5, -0.04], hr=[-10, 30, 0], sp=[0, 18, 0], L=A([0.5, -0.7, 0.3]), fr=F(-0.3, 0.3), fl=F(0.3, -0.22))
    bat_w = pose(base, spin=[0, 360, 0], hips=[0, 0.8, -0.06], hr=[-50, 4, 0], ch=[-20, 0, 0], R=A([-0.5, 0.0, -0.2], e=[-1, -0.5, -0.3]), L=A([0.3, -0.1, 0.7]), W=W([-0.6, 0.4, -0.7], 0))
    bat = pose(bat_w, hips=[0, 0.72, 0.12], hr=[40, 10, 0], ch=[22, 4, 0], R=A([0.2, 0.0, 0.9], e=[-1, -0.7, 0]), L=A([0.62, -0.2, -0.3]), W=W([0.25, 0.3, 0.92], 0))
    around = pose(bat, hr=[52, 8, 0], R=A([0.62, 0.02, 0.6]), W=W([0.93, 0.3, 0.1], 0))
    clap = pose(base, spin=[0, 360, 0], hips=[0, 0.92, 0], sp=[0, -6, 0], ch=[0, -8, 0], hd=[0, -14, 0], R=A([0.2, 0.2, 0.62], e=[-1, -0.6, 0], palm=[1, 0, 0], c=0.2),
                L=A([-0.2, 0.2, 0.62], e=[1, -0.6, 0], palm=[-1, 0, 0], c=0.2), W=W([0.0, 0.99, 0.12], 0), fr=Kf(-0.24, -0.72, 0.2), fl=Kf(0.24, -0.72, -0.1))
    order = pose(base, spin=[0, 360, 0], hips=[0, 0.6, 0.14], hr=[8, 28, 0], sp=[0, 16, 0], ch=[0, 8, 0], R=A([0.1, -0.5, 0.82], e=[-1, -0.5, 0]), L=BACK_L,
                 fr=F(-0.28, 0.54, pitch=0), fl=F(0.32, -0.3, pitch=40), W=W([0.0, -0.35, 0.94], 0))
    scratch = pose(base, spin=[0, 360, 0], hips=[-0.06, 0.84, 0], hr=[-12, 0, 6], hd=[-16, -4, 14], L=A([0.3, 0.55, 0.05], e=[1, -0.4, 0], palm=[-1, -0.3, 0], c=[0.3, 0.7]))
    c['ult1'] = seq(72, [(0, pose(G, W=dict(two=0), L=A([0.5, -0.4, 0.45]))), (3, pluck, 'out'), (6, blow, 'acc'), (10, point, 'snap'), (15, pose(point, hips=[0, 0.74, 0.08]), 'io'),
                         (19, pose(base, hips=[0, 0.6, 0]), 'in'), (24, spin_, 'out'), (30, sq, 'in'), (34, bat_w, 'io'), (38, bat, 'acc'), (42, around, 'out'), (44, pose(around, hr=[10, 4, 0], ch=[0, 0, 0], R=A([0.15, -0.05, 0.85]), W=W([0.4, 0.9, 0.18], 0)), 'io'),
                         (46, pose(base, spin=[0, 360, 0], hips=[0, 0.66, 0]), 'io'), (52, clap, 'out'), (57, pose(base, spin=[0, 360, 0], hips=[0, 0.7, 0], R=A([-0.3, 0.5, 0.2])), 'in'),
                         (64, order, 'acc'), (72, scratch, 'io')],
                    faces=[(0, 'smirk'), (6, 'shout'), (15, 'smirk'), (38, 'shout'), (44, 'smirk'), (64, 'shout'), (68, 'smirk')], plant=False, look=0.4)

    # ---- ult2 40, hit 12: the end of the staff (the effects draw it growing) goes under them and he heaves it to the sky ---
    grip_lo = pose(G, hips=[0, 0.52, -0.02], hr=[-6, 24, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 6, 0], R=A([0.22, -0.72, 0.5], e=[-1, -0.3, -0.5], c=1),
                   L=A([-0.2, -0.58, 0.66], e=[1, -0.3, -0.5], c=1), fr=F(-0.3, 0.46, pitch=0), fl=F(0.32, -0.34, pitch=30), W=W([-0.3, 0.15, 0.94], 1, 0.36))
    strain = pose(grip_lo, hips=[0, 0.62, -0.04], hr=[0, 16, 0], R=A([0.24, -0.6, 0.52]), L=A([-0.22, -0.42, 0.68]), W=W([-0.3, 0.5, 0.81], 1, 0.36))
    heave = pose(grip_lo, hips=[0, 0.92, -0.08], hr=[-4, -16, 0], sp=[0, -12, 0], ch=[0, -12, 0], hd=[0, -36, 0], R=A([0.22, -0.02, 0.6], e=[-1, -0.6, 0]),
                 L=A([-0.2, 0.2, 0.55], e=[1, -0.6, 0]), W=W([-0.3, 0.89, 0.34], 1, 0.36), fr=F(-0.3, 0.42, pitch=20), fl=F(0.32, -0.3, pitch=34))
    c['ult2'] = seq(40, [(0, pose(G, hips=[0, 0.72, 0])), (7, grip_lo, 'out'), (12, pose(grip_lo, hips=[0, 0.47, 0.02], W=W([-0.3, 0.06, 0.95], 1, 0.36)), 'acc'),
                         (18, strain, 'io'), (30, heave, 'io'), (34, pose(heave, hips=[0, 0.96, -0.08]), 'out'), (40, pose(heave, hips=[0, 0.9, -0.07], hd=[-10, -34, 8]), 'io')],
                    faces=[(0, 'angry'), (18, 'shout'), (34, 'smirk')], plant=False, look=0.2, hold=[[0.0, {'weaponR': 'staff'}], [12 / 60.0, NONE]])

    # ---- ult3 56, hit 40: the staff is a pillar in his arms; he leaps and puts all of himself into bringing it down -------
    def trunk(y, z, w): return dict(R=A([-0.1 + w, y - 0.12, z], e=[-1, -0.5, 0], palm=[1, 0, 0], c=0.5, spread=1), L=A([0.1 - w, y + 0.12, z - 0.04], e=[1, -0.5, 0], palm=[-1, 0, 0], c=0.5, spread=1))
    hug = pose(G, W=dict(two=0), hips=[0, 0.7, -0.04], hr=[0, -4, 0], sp=[0, -6, 0], ch=[0, -8, 0], hd=[0, -26, 0], fr=F(-0.32, 0.38, pitch=0), fl=F(0.34, -0.3, pitch=20), **trunk(-0.12, 0.62, -0.1))
    wobble = pose(hug, hips=[0, 0.68, -0.14], hr=[0, -14, 4], sp=[0, -10, 0], fr=F(-0.32, 0.4, 0.14), **trunk(0.02, 0.56, -0.1))
    brace = pose(hug, hips=[0, 0.56, -0.08], hr=[0, -6, -3], sp=[0, -8, 0], **trunk(-0.1, 0.6, -0.1))
    leap = pose(hug, hips=[0, 1.34, 0.0], hr=[0, -16, 0], sp=[0, -14, 0], ch=[0, -14, 0], fr=Kf(-0.2, -0.55, 0.1, pitch=30), fl=Kf(0.22, -0.5, -0.45, pitch=40), **trunk(0.3, 0.5, -0.1))
    crash = pose(hug, hips=[0, 0.66, 0.14], hr=[0, 26, 0], sp=[0, 16, 0], ch=[0, 8, 0], hd=[0, -2, 0], fr=F(-0.36, 0.7, pitch=0), fl=F(0.36, -0.28, pitch=44), **trunk(-0.12, 0.8, -0.1))
    c['ult3'] = seq(56, [(0, pose(G, hips=[0, 0.7, 0], W=dict(two=0))), (9, hug, 'out'), (18, wobble, 'io'), (24, brace, 'io'), (31, leap, 'out'), (35, pose(leap, hips=[0, 1.38, 0.04]), 'lin'),
                         (40, crash, 'acc'), (44, pose(crash, hips=[0, 0.6, 0.16]), 'out'), (50, pose(crash, hips=[0, 0.66, 0.12]), 'io'), (56, pose(crash, hips=[0, 0.7, 0.08], hd=[-24, -8, 14]), 'io')],
                    faces=[(0, 'angry'), (24, 'shout'), (46, 'smirk')], plant=False, look=0.3, hold=[[0.0, {'weaponR': 'staff'}], [9 / 60.0, NONE]])

    # ---- ultEnd 46: up onto the standing staff (the effects put it under his feet), squats there, shades his eyes --------
    PY, PZ = 2.56, -0.3                  # hips when perched: the feet are then about 1.7 m up, head in the picture
    nohand = dict(W=W([0, 1, 0], 0))
    feet = dict(fr=Kf(0.05, -0.46, 0.12, pitch=8, knee=[-0.7, 0.2, 1]), fl=Kf(-0.05, -0.46, 0.12, pitch=8, knee=[0.7, 0.2, 1]))
    jump0 = pose(G, hips=[0, 0.5, -0.05], hr=[-30, 34, 0], sp=[0, 20, 0], R=A([-0.6, -0.7, -0.1]), L=A([0.6, -0.7, -0.1]), fr=F(-0.24, -0.2), fl=F(0.22, 0.3), **nohand)
    fly = pose(G, hips=[0, PY + 0.35, PZ * 0.6], hr=[-30, 10, 0], R=A([-0.65, 0.55, 0.1], spread=1), L=A([0.65, 0.55, 0.1], spread=1), fr=Kf(-0.2, -0.5, 0.35), fl=Kf(0.2, -0.45, 0.15, pitch=30), **nohand)
    perch = pose(G, hips=[0, PY, PZ], hr=[-40, 16, 0], sp=[-8, 14, 0], ch=[-10, 8, 0], hd=[-24, -4, 0], R=A([-0.4, -0.72, 0.4], e=[-1, -0.2, -0.3], c=0.8),
                 L=A([0.6, -0.1, 0.35], e=[1, -0.3, -0.5], spread=1), **feet, **nohand)
    shade = pose(perch, hd=[-6, -2, 4], L=A([-0.16, 0.5, 0.5], e=[1, -0.2, 0], palm=[0, -1, 0.1], c=0.05, spread=0))
    look2 = pose(shade, hd=[-42, 4, -6], hips=[0.03, PY - 0.02, PZ], L=A([-0.04, 0.5, 0.5]))
    c['ultEnd'] = seq(46, [(0, pose(G, hips=[0, 0.7, 0], **nohand)), (5, jump0, 'out'), (11, fly, 'out'), (17, perch, 'in'), (20, pose(perch, hips=[0, PY - 0.14, PZ]), 'out'),
                           (24, perch, 'io'), (29, shade, 'out'), (36, look2, 'io'), (41, shade, 'io'), (46, pose(shade, hips=[0, PY + 0.02, PZ], hd=[-20, -4, 10]), 'io')],
                      faces=[(0, 'angry'), (11, 'smirk'), (36, 'neutral'), (42, 'smirk')], plant=False, look=0.15, hold=NONE, tail=[[0.0, 0, 0], [0.18, 0, 40], [0.33, 0, -45], [0.5, 30, -30], [0.66, -25, -20], [0.76, 15, -35]])


def specials(c):
    # lying as the shared knockdown leaves him (source/clips.py)
    LY = pose(G, hips=[0, 0.165, -0.1], hr=[0, -88, 0], sp=[0, 1, 0], ch=[0, -2, 0], hd=[12, -78, 0],
              R=A([-0.82, -0.12, -0.2], e=[0, 0.2, 1], palm=[0, 1, 0], c=0.8), L=A([0.72, -0.13, 0.35], e=[0.3, 0.2, -1], palm=[0, 1, 0], c=0.3),
              fr=Kf(-0.16, -0.06, 0.98, pitch=15, yaw=-28, knee=[0, 1, 0]), fl=Kf(0.3, -0.04, 0.82, pitch=10, yaw=30, knee=[0.2, 1, 0]), W=W([-0.1, 0.0, 1], 0))

    # ---- run: an ape's bound, the staff carried level on the outside, the tail streaming ------------------------------
    def pump(s_, k, o):
        u = (math.atan2(s_, k) / TAU + 0.08) % 1.0
        a = TAU * (u - 0.07)
        o[HIPS + 1] -= 0.075 * math.cos(a); o[HR + 1] += 8 * sin(a); o[HD + 1] -= 6 * sin(a)
        o[HL + 2] += 0.3 * cos(a); o[HL + 1] += 0.22 * max(0, sin(a))
    c['run'] = weapon_run(G, pump, split=0.14, duty=0.28, amp=0.42, lift=0.22, lean=14, turn=3, bob=0.0,
        hips=[0, 0.87, 0.02], hr=[-24, 14, 0], sp=[-6, 4, 0], ch=[-8, 2, 0], hd=[-10, 6, 0],
        R=A([-0.7, -0.26, 0.2], e=[-1, -0.2, -0.5], palm=[0.4, 0, 1], c=0.9), L=A([0.4, -0.5, 0.22], e=[1, -0.3, -0.6], c=0.3), W=W([-0.2, 0.22, -0.95], 0))

    # ---- signature: the staff shoots out to three metres ---------------------------------------------------------------
    wind = pose(G, hips=[0, 0.76, -0.14], hr=[-70, 8, 0], R=A([-0.82, -0.45, 0.14]), W=W([0.08, 0.1, 1], 1, 0.66))
    out_ = pose(G, hips=[0, 0.68, 0.26], hr=[-34, 16, 0], sp=[-4, 10, 0], ch=[-6, 8, 0], hd=[-16, 6, 0], R=A([-0.44, -0.08, 0.72], e=[-1, -0.6, -0.2]),
                fl=F(0.14, 0.82, pitch=0, yaw=-8), fr=F(-0.24, -0.24, pitch=44, yaw=-52), W=W([0.03, 0.0, 1], 1, 0.16))
    c['sig1'] = clip(keys=[K(0, G), K(0.11, wind, 'io', 'angry'), K(14 / 60, out_, 'acc', 'shout'), K(14 / 60 + 0.04, pose(out_, hips=[0, 0.67, 0.29]), 'out'), K(18 / 60, out_, 'io'),
                           K(0.48, pose(G, hips=[0, 0.76, 0.1], W=W([0.08, 0.3, 0.95], 1, 0.34)), 'io', 'angry'), K(0.7, G, 'io', 'neutral')],
                     dur=0.7, phases=S(14, 4, 24), limb='weaponTip', fade=0.07, look=0.4, tail=[[0.0, 0, 0], [0.12, 0, -20], [0.25, 20, 55], [0.45, -20, 20], [0.68, 0, 0]])

    # ---- signature: a hair off his neck, blown into a double ------------------------------------------------------------
    park = dict(R=A([-0.55, -0.4, 0.3], e=[-1, -0.4, -0.5], c=0.9), W=W([-0.25, 0.95, 0.15], 0))
    pluck = pose(G, hips=[0, 0.84, -0.02], hd=[-30, -6, 10], L=A([-0.3, 0.42, 0.25], e=[1, -0.8, 0], palm=[-1, 0, -0.3], c=[0.55, 0.75], idx=-0.3), **park)
    blow = pose(G, hips=[0, 0.8, 0.08], hr=[-32, 8, 0], sp=[-6, 6, 0], ch=[-8, 4, 0], hd=[-6, 10, 0], L=A([-0.1, 0.14, 0.86], e=[1, -0.8, 0], palm=[0, 1, 0.2], flex=-20, c=0.0, spread=1), **park)
    c['sig2'] = clip(keys=[K(0, G), K(0.08, pluck, 'io', 'smirk'), K(10 / 60, blow, 'acc', 'shout'), K(0.28, pose(blow, L=A([0.05, 0.16, 0.92])), 'out'), K(28 / 60, G, 'io', 'neutral')],
                     dur=28 / 60, phases=S(10, 2, 16), limb='handL', fade=0.06, look=0.5)

    # ---- finisher: a whole turn with the staff stretched out, ending in the longest thrust he has -----------------------
    wide = pose(G, hips=[0, 0.72, -0.04], R=A([-0.85, -0.15, 0.1], e=[-1, -0.6, 0], c=0.9), L=A([0.7, -0.35, 0.35], e=[1, -0.6, -0.6], spread=1), W=W([-0.55, 0.1, -0.83], 0))
    lunge = pose(out_, spin=[0, 360, 0], W=dict(lpos=0.4))
    c['finisher'] = timed([K(0, G), K(6 / 60, wide, 'out', 'smirk'), K(10 / 60, pose(wide, spin=[0, 100, 0], hips=[0, 0.9, 0]), 'lin'), K(15 / 60, pose(wide, spin=[0, 250, 0], hips=[0, 0.96, 0.05]), 'lin', 'shout'),
                           K(20 / 60, lunge, 'acc', 'shout'), K(24 / 60, pose(lunge, hips=[0, 0.64, 0.32]), 'out'), K(31 / 60, lunge, 'io'),
                           K(45 / 60, pose(G, spin=[0, 360, 0], hips=[0, 0.72, 0.1]), 'io', 'smirk'), K(61 / 60, pose(G, spin=[0, 360, 0]), 'io', 'neutral')],
                          phases=S(20, 11, 30), limb='weapon', plant=False, fade=0.09, look=0.3, tail=[[0.0, 0, 0], [0.2, -60, 30], [0.36, 30, 55], [0.6, -15, 10], [1.0, 0, 0]])

    # ---- ultSlam: leaps, hangs with the staff over him, comes down like a falling tree ----------------------------------
    hang = pose(G, hips=[0, 1.6, -0.1], hr=[-40, -16, 0], sp=[-8, -10, 0], ch=[-8, -14, 0], hd=[-18, 14, 0], R=A([-0.66, 0.55, -0.1], e=[-1, -0.2, -0.2]), L=A([0.35, -0.25, 0.8], spread=1),
                fr=Kf(-0.22, -0.5, -0.2, pitch=40), fl=Kf(0.2, -0.45, 0.3, pitch=20), W=W([-0.05, 0.7, -0.7], 0))
    impact = pose(G, hips=[0, 0.5, 0.3], hr=[-38, 32, 0], sp=[-8, 22, 0], ch=[-8, 16, 0], hd=[-18, 6, 0], R=A([-0.28, -0.52, 0.52], e=[-1, -0.4, -0.2]),
                  fl=F(0.18, 0.74, pitch=0, yaw=-10), fr=F(-0.3, -0.28, pitch=34), W=W([0.04, -0.32, 0.95], 1, 0.42))
    crouch = pose(G, hips=[0, 0.5, -0.04], hr=[-50, 26, 0], R=A([-0.55, -0.6, 0.1]), L=A([0.5, -0.6, 0.2], spread=1), W=W([0.0, 0.2, 0.98], 0))
    c['ultSlam'] = timed([K(0, G), K(5 / 60, crouch, 'io', 'angry'), K(14 / 60, hang, 'out', 'shout'), K(19 / 60, pose(hang, hips=[0, 1.66, 0.0]), 'lin'), K(25 / 60, pose(impact, W=dict(two=0), L=A([0.55, -0.55, 0.45], e=[1, -0.3, -0.6], spread=1)), 'acc', 'shout'),
                          K(29 / 60, pose(impact, hips=[0, 0.45, 0.33]), 'out'), K(43 / 60, impact, 'io'), K(60 / 60, pose(G, hips=[0, 0.68, 0.14]), 'io', 'smirk'), K(79 / 60, G, 'io', 'neutral')],
                         phases=S(25, 18, 36), limb='weapon', plant=False, fade=0.09, look=0.2, tail=[[0.0, 0, 0], [0.25, 0, -35], [0.45, 0, 65], [0.8, 10, 40], [1.3, 0, 0]])

    # ---- throw: the staff hooks the ankle, he flips over on the pull and lands yanking ----------------------------------
    hook = pose(G, hips=[0, 0.52, 0.2], hr=[-40, 26, 0], sp=[-8, 18, 0], ch=[-8, 10, 0], R=A([-0.45, -0.72, 0.5], e=[-1, -0.3, -0.2]), fl=F(0.2, 0.66, pitch=0), W=W([0.12, -0.25, 0.96], 1, 0.42))
    pull = pose(hook, hips=[0, 0.56, 0.02], hr=[-64, 14, 0], R=A([-0.66, -0.6, 0.1]), W=W([0.1, -0.1, 0.99], 1, 0.5))
    over = pose(G, hips=[0, 1.7, 0.45], spin=[190, 0, 0], R=A([-0.66, -0.1, 0.3]), L=A([0.65, 0.0, 0.3], spread=1), fr=Kf(-0.2, -0.6, 0.35), fl=Kf(0.2, -0.55, 0.15), W=W([-0.3, 0.3, 0.9], 0))
    fling = pose(G, spin=[360, 0, 0], hips=[0, 0.9, 0.05], hr=[-44, -18, 0], sp=[-8, -12, 0], ch=[-8, -14, 0], R=A([-0.45, 0.45, 0.25], e=[-1, -0.6, 0]), L=A([0.6, 0.2, -0.2], spread=1), W=W([0.0, 0.85, -0.52], 0))
    c['throw'] = timed([K(0, G), K(5 / 60, hook, 'out', 'angry'), K(10 / 60, pull, 'io', 'smirk'), K(14 / 60, pose(over, spin=[70, 0, 0], hips=[0, 1.45, 0.3]), 'in', 'shout'),
                        K(18 / 60, over, 'lin'), K(22 / 60, pose(G, spin=[325, 0, 0], hips=[0, 1.1, 0.2], fr=Kf(-0.2, -0.8, 0.2), fl=Kf(0.2, -0.75, 0.3), W=W([-0.3, 0.6, 0.74], 0)), 'out'),
                        K(26 / 60, fling, 'acc', 'shout'), K(31 / 60, pose(fling, hips=[0, 0.86, 0.0]), 'io', 'smirk'), K(38 / 60, pose(G, spin=[360, 0, 0]), 'io', 'neutral')],
                       phases=S(5, 2, 31), limb='handR', plant=False, fade=0.07, look=0.3, tail=[[0.0, 0, 0], [0.12, 0, 40], [0.3, 0, -30], [0.45, 0, 60], [0.63, 0, 0]])

    # ---- win: the staff twirls over his head, goes across his shoulders, and he rocks on one hip scratching -------------
    def tw(d): return pose(G, hips=[0, 0.84, 0], R=A([-0.6, 0.45, 0.35], e=[-1, -0.6, 0], c=0.9), L=A([0.65, -0.2, 0.3], spread=1), W=W(d, 0))
    perch = pose(G, hips=[-0.08, 0.88, 0], hr=[-50, -4, 8], sp=[-8, -4, -6], ch=[-10, -6, -4], hd=[-28, -6, 12], R=A([-0.75, 0.2, 0.15], e=[-1, -0.7, 0], c=0.8),
                 L=A([0.55, -0.45, 0.35], e=[1, -0.3, -0.5], flex=30, c=[0.5, 0.8]), W=W([-0.2, 0.98, 0.0], 0))
    c['win'] = timed([K(0, G), K(0.14, tw([0.9, 0.4, 0.1]), 'io', 'smirk'), K(0.24, tw([0.0, 0.35, 0.94]), 'lin'), K(0.34, tw([-0.92, 0.38, 0.0]), 'lin'), K(0.44, tw([0.0, 0.5, -0.86]), 'lin'),
                      K(0.54, tw([0.9, 0.4, 0.1]), 'lin'), K(0.8, perch, 'io', 'smirk'), K(1.05, pose(perch, L=A([0.5, -0.35, 0.45]), hips=[-0.07, 0.9, 0]), 'io', 'shout'), K(1.3, perch, 'io'),
                      K(1.6, pose(perch, L=A([0.5, -0.34, 0.45]), hd=[-12, -10, -10]), 'io', 'smirk'), K(2.3, pose(perch, hips=[-0.06, 0.89, 0], hd=[-30, 0, 8]), 'io', 'smirk')],
                     plant=False, fade=0.12, look=0.2, tail=[[0.0, 0, 0], [0.6, 30, 30], [1.2, -30, 45], [1.8, 30, 20], [2.3, 0, 30]])

    # ---- getup: knees to the chest, a snap, he is up on the staff -------------------------------------------------------
    curl = pose(LY, hips=[0, 0.34, -0.14], hr=[0, -112, 0], sp=[0, 16, 0], ch=[0, 18, 0], hd=[0, -60, 0], fr=Kf(-0.42, 0.6, -0.1, knee=[-0.6, 0.2, 1]), fl=Kf(0.42, 0.55, -0.05, knee=[0.6, 0.2, 1]),
                R=A([-0.75, -0.3, 0.2]), L=A([0.75, -0.3, 0.2]), W=W([-0.2, 0.15, 0.97], 0))
    snap_ = pose(G, hips=[0, 0.84, 0.0], hr=[-30, -34, 0], sp=[-6, -10, 0], ch=[-8, -10, 0], hd=[-14, 8, 0], fr=Kf(-0.2, -0.8, 0.5, pitch=20), fl=Kf(0.2, -0.75, 0.45, pitch=10),
                 R=A([-0.7, -0.2, 0.3]), L=A([0.7, 0.3, -0.2], spread=1), W=W([-0.25, 0.9, 0.35], 0))
    land = pose(G, hips=[0, 0.48, 0.0], hr=[-44, 24, 0], R=A([-0.55, -0.3, 0.5]), L=A([0.65, -0.5, 0.2], spread=1), W=W([-0.15, 0.98, 0.1], 0))
    c['getup'] = timed([K(0, LY, 'io', 'hurt'), K(14 / 60, curl, 'io', 'angry'), K(25 / 60, snap_, 'acc', 'shout'), K(33 / 60, land, 'in', 'angry'),
                        K(44 / 60, pose(G, hips=[0, 0.86, 0], R=A([-0.55, -0.25, 0.45]), W=W([0.0, 0.7, 0.71], 0)), 'io', 'smirk'), K(57 / 60, G, 'io', 'neutral')],
                       plant=False, fade=0.08, look=0.0, then='idle', tail=[[0.0, 0, 0], [0.25, 0, -30], [0.45, 0, 50], [0.93, 0, 0]])


def duals(c):
    """What was still shared: powerup, flurry and the double ultimate."""
    one = lambda d: W(d, 0)

    # ---- powerup: the staff to the sky, two thumps on the chest, a roar ------------------------------------------------
    high = pose(G, hips=[0, 0.56, 0], hr=[-50, 24, 0], sp=[-10, 16, 0], R=A([-0.66, -0.3, 0.4], e=[-1, -0.3, -0.4], c=0.95), L=A([0.5, -0.5, 0.35], c=0.9), W=one([-0.2, 0.9, 0.35]))
    lift = pose(G, hips=[0, 0.88, 0], hr=[-60, -4, 0], sp=[-12, -6, 0], ch=[-16, -8, 0], hd=[-24, -8, 0], R=A([-0.5, 0.8, 0.15], e=[-1, -0.2, 0], c=0.95), L=A([0.5, -0.2, 0.5], c=0.9), W=one([-0.1, 0.95, -0.3]))
    thump = pose(lift, hips=[0, 0.8, 0], L=A([-0.32, -0.2, 0.42], e=[1, -0.5, 0], palm=[0, 0, -1], c=0.9))
    roar = pose(lift, hips=[0, 0.92, -0.02], sp=[-12, -14, 0], ch=[-16, -18, 0], hd=[-24, -34, 0], L=A([0.72, 0.15, 0.2], e=[1, -0.6, 0], c=0.2, spread=1))
    c['powerup'] = timed([K(0, high), K(0.14, lift, 'out', 'angry'), K(0.2, thump, 'acc', 'angry'), K(0.27, pose(lift, L=A([0.3, -0.1, 0.6])), 'out'), K(0.34, thump, 'acc', 'shout'),
                          K(0.46, roar, 'out', 'shout'), K(0.62, pose(roar, hd=[-12, -34, 10]), 'io'), K(0.74, pose(roar, hd=[-36, -34, -10]), 'io'), K(0.95, G, 'io', 'angry')],
                         fade=0.07, look=0.2, then='idle', plant=False, tail=[[0.0, 0, 0], [0.2, 0, 30], [0.45, 30, 65], [0.62, -30, 60], [0.95, 0, 0]])

    # ---- flurry: a sewing machine of thrusts, the staff running through the front hand ---------------------------------
    def flurry(t):
        u = t / (0.26 * 6)
        ph = (u * 6) % 6
        i = int(ph); k = ph - i
        out = math.sin(math.pi * min(1.0, k * 1.1)) ** 0.8
        hy = [0.02, -0.34, -0.12, 0.06, -0.42, -0.2][i]
        sway = math.sin(TAU * u * 3)
        return pose(G, hips=[0, 0.72 + 0.02 * math.sin(TAU * u * 6), 0.08 + 0.1 * out], hr=[-62 + 26 * out, 14, 0], sp=[-10 + 4 * out, 10, 0], ch=[-12 + 4 * out, 6, 0],
                    hd=[-20 + 8 * sway, 6, 6 * sway], R=A([-0.7 + 0.26 * out, -0.46 + (hy + 0.34) * out, 0.04 + 0.62 * out], e=[-1, -0.5, -0.4]),
                    fl=F(0.14, 0.62, pitch=0, yaw=-14), fr=F(-0.26, -0.26, pitch=30, yaw=-58), W=W([0.08, 0.14 - 0.1 * out + 0.25 * hy * out, 1], 1, 0.62 - 0.42 * out))
    c['flurry'] = clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.4, expr='shout', limb='weapon', step=1)

    # ---- the double ultimate ------------------------------------------------------------------------------------------
    def tw(d): return pose(G, hips=[0, 0.86, 0], R=A([-0.55, 0.62, 0.25], e=[-1, -0.5, 0], c=0.9), L=A([0.62, -0.15, 0.3], spread=1), W=one(d))
    butt = pose(G, hips=[0, 0.56, 0.02], hr=[-52, 22, 0], sp=[-10, 14, 0], R=A([-0.5, -0.3, 0.55], e=[-1, -0.4, -0.3], c=0.95), L=A([0.55, -0.35, 0.3], c=0.9), W=one([-0.06, 0.99, 0.05]))
    flare = pose(butt, hips=[0, 0.9, 0], sp=[-10, -8, 0], ch=[-14, -10, 0], hd=[-24, -24, 0], R=A([-0.6, 0.05, 0.5]), L=A([0.72, 0.25, 0.1], e=[1, -0.6, 0], spread=1, c=0.2))
    c['dualCharge'] = timed([K(0, G), K(5 / 60, tw([0.9, 0.42, 0.1]), 'io', 'smirk'), K(9 / 60, tw([0.0, 0.35, 0.94]), 'lin'), K(13 / 60, tw([-0.9, 0.42, 0.0]), 'lin'), K(17 / 60, tw([0.0, 0.5, -0.86]), 'lin'),
                             K(21 / 60, tw([0.6, 0.8, 0.0]), 'lin'), K(27 / 60, butt, 'acc', 'angry'), K(33 / 60, flare, 'out', 'shout'), K(40 / 60, pose(flare, hd=[-10, -24, 8]), 'io', 'shout')],
                            fade=0.08, look=0.5, plant=False, tail=[[0.0, 0, 0], [0.15, 40, 30], [0.35, -40, 30], [0.5, 0, -20], [0.62, 0, 55]])

    # the staff held across as a bar, everything behind it; it is shoved back and he drives it forward again
    def lock(t):
        w = TAU * t / (130 / 60)
        j = sin(w * 13) * sin(w * 7)
        heave = sin(w * 2)
        return pose(G, hips=[0.03 * sin(w * 3), 0.66 + 0.04 * heave, 0.02 + 0.07 * heave], hr=[-34, 24 + 4 * heave, 0], sp=[-6, 16 + 3 * j, 0], ch=[-6, 10, 0],
                    hd=[-14 + 8 * sin(w * 5), -4 + 5 * sin(w * 9), 6 * j], R=A([-0.42, -0.2 + 0.05 * heave, 0.62 + 0.06 * heave + 0.02 * j], e=[-1, -0.6, -0.2]),
                    L=A([0.3, -0.2, 0.6], e=[1, -0.6, -0.2]),
                    fl=F(0.2, 0.46 - 0.07 * max(0.0, sin(w * 2)), 0.05 * max(0.0, sin(w * 4)), pitch=0, yaw=-14), fr=F(-0.28, -0.36 - 0.06 * max(0.0, sin(w * 2 + 2)), 0.05 * max(0.0, sin(w * 4 + 2)), pitch=28, yaw=-56),
                    W=W([1, 0.06 * j, 0.06], 1, 0.46))
    c['dualLock'] = clip(cyc=lock, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.6, step=1, tail=[[0.0, -30, 20], [0.55, 30, 45], [1.1, -30, 30], [1.65, 30, 50], [130 / 60, -30, 20]])

    # white: he drives the staff into the ground and hangs off it like a flag
    plant_ = pose(G, hips=[0, 0.6, 0.0], hr=[-44, 16, 0], R=A([-0.5, -0.1, 0.66], e=[-1, -0.5, -0.2], c=1), L=A([0.34, -0.3, 0.66], e=[1, -0.5, -0.2], c=1), W=one([-0.04, -0.98, 0.2]), hd=[8, 8, 0])
    flag = pose(plant_, hips=[0, 0.8, -0.24], hr=[-40, -20, 0], sp=[-8, -14, 0], ch=[-8, -12, 0], hd=[22, -14, -14], R=A([-0.4, 0.12, 0.86]), L=A([0.62, 0.2, -0.1], e=[1, -0.6, 0], spread=1, c=0.2),
                fr=Kf(-0.24, -0.72, -0.3, pitch=40), fl=Kf(0.2, -0.82, 0.05, pitch=30))
    c['dualBreak'] = timed([K(0, pose(G, hips=[0, 0.66, 0.04])), K(9 / 60, plant_, 'out', 'angry'), K(22 / 60, pose(plant_, hips=[0, 0.56, -0.06], hd=[24, 10, -6]), 'io', 'hurt'),
                            K(34 / 60, flag, 'acc', 'shout'), K(50 / 60, pose(flag, hips=[0, 0.9, -0.3], spin=[-18, 0, 0]), 'out', 'shout')], fade=0.06, look=0.2, plant=False,
                           tail=[[0.0, 0, 0], [0.3, 0, -20], [0.6, 20, 60], [0.83, -20, 55]])

    # falling: he dangles from the staff over his head as if it were a branch, lazily pedalling
    def fall(t):
        w = TAU * t / (70 / 60)
        return pose(G, hips=[0.04 * sin(w), 0.95 + 0.05 * sin(2 * w), 0], spin=[-8 + 10 * sin(w), 0, 8 * sin(w - 1)], hr=[-52 + 12 * sin(w), -6, 0], sp=[-10, -6, 0], ch=[-12, -6, 0],
                    hd=[-20 + 12 * sin(w - 2), 6, 8 * sin(w - 0.7)], R=A([-0.66, 0.62, 0.14], e=[-1, -0.3, 0], c=1), L=A([0.62, 0.55, 0.2], e=[1, -0.3, 0], c=1),
                    fr=Kf(-0.22, -0.6 + 0.14 * sin(2 * w), 0.2 + 0.25 * cos(2 * w), pitch=30), fl=Kf(0.22, -0.6 - 0.14 * sin(2 * w), 0.2 - 0.25 * cos(2 * w), pitch=30),
                    W=W([0.99, 0.12 * sin(w), 0.08], 0))
    c['dualFall'] = clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='smirk', look=0.3, step=2, tail=[[0.0, 20, 40], [0.29, -20, 60], [0.58, -30, 40], [0.87, 20, 55], [70 / 60, 20, 40]])

    # the staff strikes the ground first, then he does, on three points
    air = pose(G, hips=[0, 1.0, 0], hr=[-50, 4, 0], R=A([-0.55, -0.25, 0.55], c=1), L=A([0.62, 0.3, 0.2], spread=1), W=one([-0.05, -0.99, 0.12]), fr=Kf(-0.24, -0.55, -0.1), fl=Kf(0.22, -0.6, 0.3))
    hard = pose(G, hips=[0, 0.42, 0.02], hr=[-50, 30, 0], sp=[-10, 20, 0], R=A([-0.6, -0.45, 0.45], e=[-1, -0.3, -0.3], c=1), L=A([0.45, -0.85, 0.35], e=[1, -0.2, -0.5], palm=[0, -1, 0], c=0.1, spread=1),
                W=one([-0.08, 0.99, 0.0]), fr=F(-0.34, -0.3, pitch=34, yaw=-64), fl=F(0.24, 0.5, pitch=0, yaw=-16))
    c['dualLand'] = timed([K(0, air), K(8 / 60, hard, 'in', 'angry'), K(13 / 60, pose(hard, hips=[0, 0.38, 0.03]), 'out'), K(22 / 60, pose(hard, hips=[0, 0.5, 0.01], hd=[-26, -8, 6]), 'io', 'smirk'),
                           K(31 / 60, pose(G, hips=[0, 0.86, 0], R=A([-0.55, -0.2, 0.5]), W=one([0.0, 0.8, 0.6])), 'io', 'smirk'), K(40 / 60, G, 'io', 'neutral')],
                          fade=0.06, look=0.5, plant=False, tail=[[0.0, 0, 55], [0.13, 0, -30], [0.3, 25, 20], [0.66, 0, 0]])


# ---- contact: fully out a tick and a half early (the picture freezes on the pose it had when the blow landed), and on
# the other body: the measured offsets bring the striking thing in from the camera side, to its height and distance.
# TOUCH[move]: z = hips and front foot forward (m); y = hips up; R = right hand (arm lengths x, y, z); d = weapon direction;
# grip = left hand on the shaft (m ahead); foot = striking foot (leg lengths); at_hit = only on the contact itself
def touching(c):
    front = FL
    for name, t_ in TOUCH.items():
        clip_ = c[name]
        S_, A_, _ = clip_['phases']
        early = S_ - 1.6 / 60
        keys = [list(k) for k in clip_['keys']]
        i = next(i for i, k in enumerate(keys) if abs(k[0] - S_) < 0.001)
        keys = [k for k in keys if not (early - 0.004 < k[0] < S_ - 0.001)]
        i = next(i for i, k in enumerate(keys) if abs(k[0] - S_) < 0.001)
        keys.insert(i, [early, list(keys[i][1]), keys[i][2], keys[i][3]])
        keys[i + 1][2] = 'lin'
        for k in keys:
            if not (early - 0.001 <= k[0] <= S_ + A_ + 0.001): continue
            p = list(k[1])
            dz = t_.get('z', 0.0)
            p[HIPS + 1] += t_.get('y', 0.0)
            p[HIPS + 2] += dz
            for f, share in ((front, 1.0), (FR if front == FL else FL, 0.3)):
                p[f + 2] += dz * share * (1 - p[f + 7])
            if k[0] <= S_ + 0.001 or not t_.get('at_hit'):
                for j, v in enumerate(t_.get('R', (0, 0, 0))): p[HRH + j] += v
                if 'd' in t_: p[WR], p[WR + 1], p[WR + 2] = t_['d']
                for j, v in enumerate(t_.get('foot', (0, 0, 0))): p[FR + 8 + j] += v
            if 'grip' in t_ and p[TWO] > 0.5: p[LPOS] = t_['grip']
            k[1] = p
        if t_.get('hold'):
            i = max(n for n, k in enumerate(keys) if k[0] <= S_ + 0.001)
            keys.insert(i + 1, [S_ + 1.6 / 60, list(keys[i][1]), 'lin', keys[i][3]])
        clip_['keys'] = [tuple(k) for k in keys]


TOUCH = dict(
    jab=dict(z=0.24, y=0.24, R=(0.26, 0.16, 0.24), d=(0.04, 0.1, 1.0), grip=0.24),
    cross=dict(z=0.2, y=0.24, R=(0.38, 0.06, 0.18), d=(0.04, 0.1, 1.0), grip=0.3),
    jabC=dict(z=0.14, R=(0.24, 0.0, 0.34), d=(0.18, 0.55, 0.82), grip=0.32),
    crossC=dict(z=0.2, foot=(-0.02, 0.0, 0.0)),
    roundhouse=dict(z=0.4, foot=(0.14, 0.0, 0.0)),
    sweep=dict(z=0.38, R=(0.14, 0.0, 0.32), d=(0.1, -0.14, 0.98)),
    heavy=dict(z=0.3, y=0.24, R=(0.2, 0.42, 0.25), d=(0.02, 0.16, 1.0), at_hit=True),
    uppercut=dict(z=0.45, R=(0.16, -0.32, 0.34), d=(0.28, 0.62, 0.75)),
    axekick=dict(z=0.4, foot=(0.1, 0.28, 0.3), hold=True),          # hold: the bake leads the keys before the strike, so the
                                                                    # blow's pose is pinned just after it too
    airPunch=dict(z=0.35, R=(0.25, -0.8, 0.0)),
    airKick=dict(z=0.4, foot=(0.14, -0.14, 0.0)),
    airSpike=dict(z=0.3, R=(0.2, -0.12, 0.15), d=(0.02, -0.92, 0.38)),
)


def moves():
    c = {}
    old = shared('wukong', 'idle')['cyc']

    def idle(t):
        p = old(t)
        base = old(0.0)
        return [p[i] + G[i] - base[i] for i in range(N)]
    c['idle'] = clip(cyc=idle, dur=3.2, loop=True, fade=0.18, look=0.35)
    normals(c)
    ultimate(c)
    specials(c)
    duals(c)
    touching(c)
    # his guard thrown open (the shared reaction, rebased onto him): the lead arm goes out round the chest, not through it
    c['guardBreak'] = dict(shared('wukong', 'guardBreak'))
    keys = []
    for k in c['guardBreak']['keys']:
        p = list(k[1])
        if 0.03 < k[0] < 0.1:          # hand further out and ahead, the elbow with it
            p[HL] += 0.2; p[HL + 2] += 0.2; p[HL + 3] += 0.5
        p[WR_ON] = 0; p[TWO] = 0          # knocked open: the second hand lets go, it does not reach across the chest for the staff
        keys.append((k[0], p, k[2], k[3]))
    c['guardBreak']['keys'] = keys
    return c
