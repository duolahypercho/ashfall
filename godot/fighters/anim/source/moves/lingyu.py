# LINGYU, qi master: taiji arcs, sinking before every push, breath in the chest, small hands that move big things.
# Her jade sword is prop1. It never sits in a hand: it floats, and flies on its own track (ticks, centre, yaw, pitch).
import math
from kit import *
from poses import PROPS, SPIN

MID = 0.325                      # grip (the file's origin) to the middle of the sword
HOME = ((-0.034, 1.16, -0.29), -32.0, 76.0)          # where the worn sword hangs in the idle pose


def sword(c, yaw, pitch):
    """c: middle of the blade in body space; yaw + left, pitch + down."""
    y, p = math.radians(yaw), math.radians(pitch)
    d = (math.sin(y) * math.cos(p), -math.sin(p), math.cos(y) * math.cos(p))
    return dict(p=[c[i] - d[i] * MID for i in range(3)], r=[yaw, pitch, 0], s=1)


def pol(deg, r, y):
    """A point around her: 0 = ahead, +90 = her left."""
    return (r * math.sin(math.radians(deg)), y, r * math.cos(math.radians(deg)))


G = pose(stance('lingyu'), prop1=sword(*HOME))
OPEN = dict(c=[0.06, 0.12], spread=0.4)
PALM = dict(c=[0.05, 0.28], spread=0.0)
TWO = dict(c=[0.62, 0.8], idx=-0.75, spread=0.0)          # the sword fingers
P = pose


def home(t, dx=0.0, dy=0.0, dz=0.0, dyaw=0.0, dp=0.0):
    c = HOME[0]
    return (t, (c[0] + dx, c[1] + dy, c[2] + dz), HOME[1] + dyaw, HOME[2] + dp)


def _flight(track, t):
    """Smooth flight through the track (Hermite with neighbour tangents)."""
    vals = [(k[0], list(k[1]) + [k[2], k[3]]) for k in track]
    if t <= vals[0][0]: return vals[0][1]
    if t >= vals[-1][0]: return vals[-1][1]
    i = max(j for j in range(len(vals) - 1) if vals[j][0] <= t)
    (t0, a), (t1, b) = vals[i], vals[i + 1]

    def slope(j, n):
        if j <= 0 or j >= len(vals) - 1: return 0.0
        return (vals[j + 1][1][n] - vals[j - 1][1][n]) / (vals[j + 1][0] - vals[j - 1][0])
    h = t1 - t0; u = (t - t0) / h
    out = []
    for n in range(5):
        m0, m1 = slope(i, n) * h, slope(i + 1, n) * h
        out.append((2 * u ** 3 - 3 * u ** 2 + 1) * a[n] + (u ** 3 - 2 * u ** 2 + u) * m0 + (-2 * u ** 3 + 3 * u ** 2) * b[n] + (u ** 3 - u ** 2) * m1)
    return out


def seq(keys, ticks, track=None, S=None, A=0, limb=None, expr='angry', turn=None, **o):
    """keys: (tick, pose, ease[, face]); track: the sword's flight. S: the strike tick."""
    track = track or [home(0), home(3, dz=-0.17), home(ticks * 0.55, dy=0.05, dz=-0.14, dp=-6), home(ticks)]
    lead = min(5.0, S * 0.42) if S else 0.0

    def seen(t):          # the bake lets the big parts (and props) arrive early before a strike
        if S is None or t > S + 1e-3: return t
        return t - lead * min(1.0, t / max(S * 0.5, 1e-3))

    body = [(k[0], k[1], k[2] if len(k) > 2 else 'io', k[3] if len(k) > 3 else None) for k in keys]
    extra = []
    def yaw(t):
        if t <= turn[0][0]: return turn[0][1]
        for (t0, a), (t1, b) in zip(turn, turn[1:]):
            if t <= t1: return a + (b - a) * (t - t0) / (t1 - t0)
        return turn[-1][1]
    for row in list(track) + list(turn or []):
        T = row[0]
        if all(abs(seen(k[0]) - T) > 1.6 for k in body + extra):
            if S is None or T > S: t = T
            elif T > S - lead: continue
            else: t = T + lead if T + lead >= S * 0.5 else T / (1 - lead / (S * 0.5))
            i = max(j for j in range(len(body)) if body[j][0] <= t)
            if i >= len(body) - 1: continue
            a, b = body[i], body[i + 1]
            u = sm((t - a[0]) / (b[0] - a[0]))
            extra.append((t, mix(a[1], b[1], u), 'io', None))
    out = []
    for t, p, e, face in sorted(body + extra, key=lambda k: k[0]):
        if turn: p = P(p, spin=[p[SPIN], yaw(seen(t)), p[SPIN + 2]])
        v = _flight(track, seen(t))
        out.append(K(t / 60, P(p, prop1=sword(v[:3], v[3], v[4])), e, face))
    c = clip(keys=out, dur=ticks / 60, limb=limb, expr=expr, fade=0.1, look=0.6, props={'prop1': 'jian'})
    if S is not None:
        c['phases'] = (S / 60, A / 60, (ticks - S - A) / 60)
    c.update(o)
    return c


def normals(c):
    # ---- J: she coils over the rear leg, then steps in and the palm arrives at the end of a long straight line. 7 / 3 / 11
    inhale = P(G, hips=[0, 0.85, -0.14], hr=[-58, -4, 0], sp=[-10, -8, 0], ch=[-14, -10, 0], hd=[0, 2, 3],
               R=dict(p=[-0.14, -0.4, 0.14], e=[-0.6, -0.5, -1], palm=[0.3, 0.5, 1], flex=-40, **OPEN),
               L=dict(p=[-0.32, 0.02, 0.66], e=[0.8, -1, 0], palm=[0, -1, 0], flex=-20), fr=dict(p=[-0.07, 0.03, 0.4], pitch=14))
    push = P(inhale, hips=[0, 0.79, 0.3], hr=[34, 12, 0], sp=[10, 8, 0], ch=[16, 8, 0], hd=[0, 8, 0],
             R=dict(p=[0.14, 0.06, 1.06], e=[-1, -0.9, 0], palm=[0, -0.05, 1], flex=-72, **PALM),
             L=dict(p=[0.44, -0.04, -0.68], e=[0.6, -1, -0.2], palm=[0, 0, -1], flex=-50),
             fr=dict(p=[-0.09, 0, 0.8], pitch=0), fl=dict(p=[0.14, 0, -0.2], pitch=42, yaw=28))
    c['jab'] = seq([(0, G), (3.5, inhale, 'io'), (7, push, 'acc', 'shout'), (11, P(push, hips=[0, 0.785, 0.32], ch=[16, 10, 0]), 'out'),
                    (16, P(G, hips=[0, 0.855, 0.12], R=dict(p=[0.1, -0.2, 0.75]), fr=dict(p=[-0.06, 0.02, 0.55])), 'io'), (21, G, 'io', 'neutral')], 21, S=7, A=3, limb='handR',
                   track=[home(0), home(2, dx=-0.34, dy=0.18, dz=-0.3), home(10, dx=-0.3, dy=0.18, dz=-0.3, dp=-8), home(21)])

    # ---- J J: the left one takes the same road further, the right arm thrown back as its counterweight. 8 / 4 / 13
    draw = P(G, hips=[0, 0.84, -0.02], hr=[10, 2, 0], ch=[16, -8, 0],
             L=dict(p=[0.3, -0.34, -0.14], e=[1, -0.4, -0.8], palm=[0, 0.7, 1], flex=-30, **OPEN),
             R=dict(p=[0.1, -0.06, 0.86], palm=[0, -0.6, 1], flex=-30), fr=dict(p=[-0.07, 0.04, 0.46], pitch=14))
    thru = P(draw, hips=[0, 0.78, 0.32], hr=[-72, 12, 0], sp=[-16, 8, 0], ch=[-20, 8, 4], hd=[0, 8, 0],
             L=dict(p=[-0.28, 0.06, 1.05], e=[1, -0.9, 0], palm=[0, -0.05, 1], flex=-72, **PALM),
             R=dict(p=[-0.3, -0.12, -0.72], e=[-0.6, -1, -0.2], palm=[0, 0, -1], flex=-50),
             fr=dict(p=[-0.07, 0, 0.78], pitch=0), fl=dict(p=[0.14, 0, -0.16], pitch=46, yaw=14))
    c['cross'] = seq([(0, G), (4, draw, 'io'), (8, thru, 'acc', 'shout'), (13, P(thru, hips=[0, 0.772, 0.34], hr=[-76, 13, 0]), 'out'),
                      (19, P(G, hips=[0, 0.85, 0.12], L=dict(p=[-0.46, -0.16, 0.55]), R=dict(p=[0.02, -0.32, 0.6]), fr=dict(p=[-0.06, 0.03, 0.55])), 'io'), (25, G, 'io', 'neutral')], 25, S=8, A=4, limb='handL',
                     track=[home(0), home(2.5, dx=-0.16, dz=-0.24), home(12, dx=-0.14, dy=0.06, dz=-0.22, dp=-6), home(25)])

    # ---- close J: she sinks into them and the heel of the palm rises under the chin. 7 / 3 / 11
    low = P(G, hips=[0, 0.77, -0.02], hr=[-40, 8, 0], sp=[-6, 10, 0], ch=[-8, 6, 0], hd=[0, 2, 2],
            R=dict(p=[-0.08, -0.6, 0.28], e=[-0.8, -0.4, -1], palm=[0, 1, 0.4], flex=-40, **OPEN), L=dict(p=[-0.4, -0.02, 0.45], palm=[0, -1, 0]))
    rise = P(low, hips=[0, 0.9, 0.27], hr=[6, -2, 0], sp=[6, -5, 0], ch=[10, -9, 0], hd=[0, -3, 0],
             R=dict(p=[0.15, 0.05, 0.98], e=[-0.6, -1, 0], palm=[0, 0.5, 1], flex=-76, **PALM),
             L=dict(p=[0.16, -0.42, 0.0], e=[1, -0.5, -0.5], palm=[0, -1, 0]), fr=dict(p=[-0.08, 0, 0.66], pitch=16), fl=dict(pitch=38, yaw=34))
    c['jabC'] = seq([(0, G), (3.5, low, 'io'), (7, rise, 'acc', 'shout'), (10, P(rise, hips=[0, 0.908, 0.28], R=dict(p=[0.15, 0.12, 0.96])), 'out'),
                     (15, P(G, hips=[0, 0.87, 0.05], R=dict(p=[0.08, -0.2, 0.62])), 'io'), (21, G, 'io', 'neutral')], 21, S=7, A=3, limb='handR')

    # ---- close J J: the left palm presses into the belly, the hips sitting down behind it. 8 / 4 / 13
    lift = P(G, hips=[0, 0.9, -0.05], hr=[-6, -2, 0], ch=[6, -10, 0], L=dict(p=[0.3, 0.06, 0.16], e=[1, -0.6, -0.6], palm=[0, -0.4, 1], flex=-30, **OPEN),
             R=dict(p=[-0.06, -0.2, 0.62], palm=[0, -1, 0.4], flex=-20))
    press = P(lift, hips=[0, 0.74, 0.14], hr=[-52, 12, 0], sp=[-12, 8, 0], ch=[-16, 8, 3], hd=[0, 8, 0],
              L=dict(p=[-0.26, -0.34, 0.74], e=[1, -0.3, -0.4], palm=[0, -0.4, 1], flex=-70, **PALM),
              R=dict(p=[-0.42, -0.36, -0.14], e=[-0.6, -0.3, -1], palm=[0, -1, 0]), fr=dict(p=[-0.08, 0, 0.5], pitch=0), fl=dict(p=[0.14, 0, -0.18], pitch=36, yaw=34))
    c['crossC'] = seq([(0, G), (4, lift, 'io'), (8, press, 'acc', 'shout'), (12, P(press, hips=[0, 0.725, 0.16], L=dict(p=[-0.26, -0.36, 0.8])), 'out'),
                       (18, P(G, hips=[0, 0.85, 0.05], L=dict(p=[-0.44, -0.26, 0.5])), 'io'), (25, G, 'io', 'neutral')], 25, S=8, A=4, limb='handL')

    # ---- K: the crescent in the skirt's opening: the knee crosses inward, then the leg opens outward in one arc. 11 / 5 / 17
    root_ = P(G, hips=[0.07, 0.855, -0.05], hr=[-22, 2, 0], ch=[-8, -4, 0], fl=dict(p=[0.08, 0, -0.14], yaw=68, pitch=4),
              R=dict(p=[-0.2, -0.2, 0.55], palm=[0, -1, 0]), L=dict(p=[-0.2, 0.02, 0.5], palm=[0, -1, 0]))
    fold = P(root_, hips=[0.1, 0.9, -0.02], hr=[12, -6, -4], sp=[0, -4, -4], ch=[0, -4, -2],
             fr=dict(k=[0.3, -0.42, 0.62], pitch=30, knee=[0.4, 0.6, 0.6]), fl=dict(p=[0.08, 0, -0.1], yaw=80, pitch=12),
             R=dict(p=[-0.6, -0.02, 0.1], e=[-0.6, -1, -0.3]), L=dict(p=[0.35, 0.02, 0.56], e=[1, -0.8, -0.2]))
    fan_ = P(fold, hips=[0.1, 0.91, 0.22], hr=[-6, -16, -8], sp=[0, -8, -4], ch=[4, -4, -4], hd=[0, 4, 0],
             fr=dict(k=[-0.08, 0.2, 0.99], pitch=36, yaw=-6, knee=[-0.2, 1, -0.2]), fl=dict(yaw=92, pitch=16),
             R=dict(p=[-0.78, 0.18, -0.38], e=[-0.2, -1, -0.3], palm=[0, -1, 0.2]), L=dict(p=[0.62, 0.14, 0.52], e=[0.8, -1, 0], palm=[0.4, -0.3, 1], flex=-60))
    open_ = P(fan_, hr=[-30, -10, -10], fr=dict(k=[-0.6, -0.08, 0.7], yaw=-30), R=dict(p=[-0.6, 0.3, -0.62]))
    down_ = P(open_, hips=[0.05, 0.86, 0.06], hr=[-32, 0, -2], sp=[-2, 0, 0], ch=[-4, -2, 0],
              fr=dict(k=[-0.25, -0.76, 0.42], pitch=20, knee=[0, 0, 1]), R=dict(p=[-0.3, -0.15, 0.4], e=[-0.8, -1, 0]), L=dict(p=[0.0, -0.08, 0.6]), fl=dict(yaw=68, pitch=6))
    c['roundhouse'] = seq([(0, G), (3.5, root_, 'io'), (7, fold, 'io'), (11, fan_, 'acc', 'shout'), (15, open_, 'out', 'shout'), (21, down_, 'io'),
                           (26, P(G, hips=[0, 0.855, 0.04], fr=dict(p=[-0.07, 0, 0.42], pitch=8)), 'in'), (33, G, 'io', 'neutral')], 33, S=11, A=5, limb='footR', look=0.7,
                          track=[home(0), home(6, dx=0.2, dy=0.1, dz=-0.12), home(12, dx=0.55, dy=0.42, dz=-0.38, dp=8), home(19, dx=0.5, dy=0.36, dz=-0.32, dp=8), home(26, dx=0.15, dz=-0.08), home(33)])

    # ---- S+K: the sword drops to the floor behind her and skims round to the front like a swallow. 12 / 5 / 23
    settle = P(G, hips=[0, 0.74, -0.06], hr=[-52, 8, 0], sp=[-8, 8, 0], ch=[-12, 4, 0], hd=[0, 12, 0],
               R=dict(p=[-0.5, -0.3, -0.1], e=[-1, -0.4, -0.6], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[-0.35, -0.12, 0.55], palm=[0, -1, 0]),
               fr=dict(p=[-0.22, 0, 0.4], yaw=-20, pitch=0), fl=dict(p=[0.26, 0, -0.22], yaw=55, pitch=0))
    skim = P(settle, hips=[0, 0.6, 0.02], hr=[-6, 16, 0], sp=[0, 14, 0], ch=[4, 8, 0], hd=[0, 18, 0],
             R=dict(p=[-0.1, -0.62, 0.72], e=[-1, -0.2, -0.3], palm=[0, -1, 0]), L=dict(p=[0.52, 0.08, -0.2], e=[0.6, -1, -0.3]))
    carry = P(skim, hr=[30, 14, 0], ch=[14, 6, 0], R=dict(p=[0.42, -0.5, 0.6]), L=dict(p=[0.6, 0.15, -0.3]))
    back_ = P(G, hips=[0, 0.8, 0], hr=[-20, 6, 0], R=dict(p=[0.0, 0.1, 0.6], palm=[0, 0, 1], **TWO), L=dict(p=[-0.3, -0.35, 0.3]))
    c['sweep'] = seq([(0, G), (7, settle, 'io', 'angry'), (12, skim, 'acc', 'shout'), (17, carry, 'out'), (27, back_, 'io'), (33, P(back_, R=dict(p=[0.06, -0.1, 0.68])), 'io'), (40, G, 'io', 'neutral')],
                     40, S=12, A=5, limb='weapon',
                     track=[home(0), (3.5, pol(-110, 1.1, 0.35), -100, 14), (7, pol(-46, 1.22, 0.14), -46, 4), (12.6, pol(3, 1.22, 0.12), 4, 3),
                            (17, pol(52, 1.18, 0.16), 56, 2), (22, pol(62, 1.3, 0.9), 20, -40), (28, (-0.3, 1.95, 0.8), -40, -30), (34, (-0.62, 1.55, -0.2), -36, 50), home(40)])

    # ---- L: two fingers to the chin, the sword turns to face them, and one quiet point sends it straight through. 17 / 5 / 23
    gather = P(G, hips=[0, 0.77, -0.1], hr=[-52, 4, 0], sp=[-8, 2, 0], ch=[-10, -6, 0], hd=[0, 6, 0],
               R=dict(p=[0.34, -0.06, 0.34], e=[-1, -0.6, -0.3], palm=[0, 0, -1], flex=0, **TWO), L=dict(p=[-0.3, -0.42, 0.4], e=[0.8, -0.8, -0.3], palm=[0, 1, 0], flex=0))
    send = P(gather, hips=[0, 0.8, 0.18], hr=[14, 9, 0], sp=[8, 6, 0], ch=[14, 4, 0], hd=[0, 8, 0],
             R=dict(p=[0.14, 0.04, 1.02], e=[-1, -0.7, 0], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.45, -0.2, -0.42], e=[0.8, -0.6, -0.6], palm=[0, -1, 0]),
             fr=dict(p=[-0.09, 0, 0.64], pitch=0), fl=dict(p=[0.18, 0, -0.3], pitch=30, yaw=46))
    wait_ = P(send, hips=[0, 0.81, 0.15], ch=[12, 0, 0], R=dict(p=[0.12, 0.06, 0.98]))
    beck = P(G, hips=[0, 0.86, -0.02], hr=[-28, 0, 0], R=dict(p=[0.0, 0.14, 0.5], palm=[0, 0, -1], flex=10, **TWO), L=dict(p=[-0.35, -0.25, 0.4]))
    c['heavy'] = seq([(0, G), (9, gather, 'io', 'angry'), (13, P(gather, hips=[0, 0.76, -0.12], ch=[-12, -9, 0]), 'io', 'angry'), (17, send, 'acc', 'shout'), (22, P(send, hips=[0, 0.795, 0.2]), 'out'),
                      (29, wait_, 'io', 'neutral'), (37, beck, 'io'), (45, G, 'io', 'neutral')], 45, S=17, A=5, limb='weapon',
                     track=[home(0), (5, (-0.55, 1.5, -0.45), -20, 20), (9, (-0.58, 1.34, -0.42), -4, 0), (12, (-0.52, 1.26, 0.1), 4, 0), (17.6, (-0.2, 1.24, 1.45), 4, 0),
                            (22, (-0.14, 1.24, 1.75), 0, 0), (27, (-0.5, 1.45, 1.75), -90, -10), (31, (-0.75, 1.65, 1.1), -178, -10), (36, (-0.72, 1.72, 0.2), -270, 30), home(45, dyaw=-360)])

    # ---- S+L: she sits, the palm turns up, and palm and sword rise as one. 11 / 5 / 23
    deep = P(G, hips=[0, 0.64, -0.03], hr=[-48, 12, 0], sp=[-8, 14, 0], ch=[-10, 10, 0], hd=[0, 12, 0],
             R=dict(p=[-0.06, -0.82, 0.34], e=[-1, -0.2, -0.6], palm=[0, 1, 0.3], flex=-20, **PALM), L=dict(p=[-0.25, -0.25, 0.55], e=[0.8, -1, 0], palm=[0, -1, 0], flex=-20),
             fr=dict(p=[-0.12, 0, 0.38], pitch=4), fl=dict(p=[0.18, 0, -0.2], pitch=6))
    soar = P(deep, hips=[0, 0.97, 0.12], hr=[4, -6, 0], sp=[6, -10, 0], ch=[8, -16, 0], hd=[0, -16, 0],
             R=dict(p=[0.06, 0.46, 0.76], e=[-1, -0.8, 0], palm=[0, 1, 0.2], flex=-30), L=dict(p=[0.3, -0.62, -0.25], e=[1, -0.5, -0.5], palm=[0, -1, 0]),
             fr=dict(p=[-0.07, 0, 0.42], pitch=50), fl=dict(p=[0.12, 0, -0.14], pitch=56))
    top = P(soar, hips=[0, 1.01, 0.1], ch=[10, -18, 0], R=dict(p=[0.02, 0.9, 0.32]), L=dict(p=[0.42, -0.66, -0.2]), hd=[0, -22, 0])
    mid_ = P(G, hips=[0, 0.77, -0.02], hr=[-42, 6, 0], R=dict(p=[-0.08, -0.45, 0.72], e=[-1, -0.6, -0.3]), L=dict(p=[-0.36, -0.2, 0.46]))
    c['uppercut'] = seq([(0, G), (3, mid_, 'io'), (6, deep, 'io', 'angry'), (11, soar, 'acc', 'shout'), (16, top, 'out', 'shout'), (23, P(top, hips=[0, 0.97, 0.08]), 'io'),
                         (31, P(G, hips=[0, 0.83, 0.02], R=dict(p=[0.08, -0.05, 0.66], palm=[0, -1, 0])), 'io'), (39, G, 'io', 'neutral')], 39, S=11, A=5, limb='weapon', look=0.5,
                        track=[home(0), (3, (-0.62, 0.7, 0.15), -20, 80), (6.4, (-0.2, 0.62, 0.92), 0, 30), (11.6, (-0.12, 1.45, 1.02), 0, -74), (16, (-0.08, 2.1, 0.9), 0, -88),
                               (22, (-0.2, 2.35, 0.6), -10, -96), (30, (-0.75, 1.9, 0.1), -32, -20), home(39)])

    # ---- forward+K: white crane: one palm high, one low, the leg floats up between them and the heel falls. 19 / 4 / 19
    ready = P(G, hips=[0.06, 0.855, -0.07], hr=[-20, 4, 0], ch=[-8, -6, 0], fl=dict(p=[0.08, 0, -0.14], yaw=66),
              R=dict(p=[-0.3, -0.5, 0.45], palm=[0, -1, 0]), L=dict(p=[-0.2, 0.1, 0.45], palm=[0, -1, 0]))
    float_ = P(ready, hips=[0.1, 0.92, -0.03], hr=[-8, -8, -4], sp=[-2, -6, -2], ch=[-2, -4, 0],
               fr=dict(k=[-0.28, -0.38, 0.7], pitch=14, knee=[-0.2, 1, 0.3]), fl=dict(yaw=76, pitch=8),
               L=dict(p=[0.35, 0.82, 0.12], e=[1, 0, -0.3], palm=[0, 1, 0], flex=-40), R=dict(p=[-0.6, -0.55, -0.1], e=[-0.5, -0.2, -1], palm=[0, -1, 0]))
    crest = P(float_, hips=[0.1, 0.94, -0.02], hr=[-4, -22, -4], sp=[0, -10, -2], ch=[0, -5, 0], hd=[0, 4, 0],
              fr=dict(k=[-0.2, 0.36, 0.86], pitch=-4, knee=[-0.1, 1, -0.6]), fl=dict(pitch=22))
    drop = P(crest, hips=[0.06, 0.88, 0.14], hr=[-4, -2, -2], sp=[0, 4, 0], ch=[0, 4, 0],
             fr=dict(k=[-0.1, 0.14, 0.93], pitch=20, knee=[0, 1, -0.2]), L=dict(p=[0.62, 0.34, -0.05]), R=dict(p=[-0.62, -0.42, 0.1]))
    land = P(drop, hips=[0.0, 0.71, 0.24], hr=[-18, 18, 0], sp=[-4, 14, 0], ch=[-4, 8, 0], hd=[0, 14, 0],
             fr=dict(p=[-0.1, 0, 0.76], pitch=0, w=0, knee=[0, 0, 0]), fl=dict(p=[0.12, 0, -0.18], pitch=40, yaw=46),
             L=dict(p=[0.55, 0.1, -0.3]), R=dict(p=[-0.35, -0.5, 0.55]))
    c['axekick'] = seq([(0, G), (6, ready, 'io'), (11, float_, 'io'), (16, crest, 'out'), (19, drop, 'acc', 'shout'), (24, land, 'lin', 'shout'), (28, P(land, hips=[0, 0.69, 0.25]), 'out'),
                        (34, P(G, hips=[0, 0.82, 0.1], fr=dict(p=[-0.08, 0.03, 0.5])), 'io'), (42, G, 'io', 'neutral')], 42, S=19, A=4, limb='footR', look=0.7,
                       track=[home(0), home(8, dy=0.2, dz=-0.14), home(14, dy=0.75, dz=-0.2, dp=-80), home(19, dy=0.62, dz=-0.2, dp=-40), home(24, dy=-0.02, dz=-0.12, dp=14), home(34, dz=-0.04), home(42)])


def air(c):
    hang = P(G, hips=[0, 0.95, 0], hr=[-28, 4, 0], sp=[-4, 2, 0], ch=[-4, -2, 0], hd=[0, 12, 2],
             fr=dict(k=[-0.1, -0.66, 0.26], pitch=40, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.78, -0.22], pitch=56, knee=[0, 0, 1]),
             R=dict(p=[-0.25, -0.1, 0.6], e=[-0.8, -1, 0], palm=[0, -0.4, 1], flex=-30, **OPEN), L=dict(p=[0.3, -0.05, 0.35], e=[1, -0.8, -0.2], palm=[0, -1, 0]))
    air_o = dict(plant=False)
    far = dict(dy=0.05, dz=-0.12)

    # air J: the whole body arches back under a raised arm, then folds behind it, the legs thrown out behind. 6 / 5 / 10
    raise_ = P(hang, hips=[0, 0.98, -0.04], hr=[-50, -16, 0], sp=[-6, -14, 0], ch=[-10, -16, 0], hd=[0, 4, 0],
               R=dict(p=[-0.3, 0.86, -0.12], e=[-1, -0.3, -0.4], palm=[0, 0, 1], flex=-50), L=dict(p=[-0.2, 0.05, 0.75], e=[0.8, -1, 0], palm=[0, -1, 0]),
               fr=dict(k=[-0.1, -0.5, 0.45]), fl=dict(k=[0.12, -0.6, 0.15]))
    lid = P(hang, hips=[0, 0.93, 0.1], hr=[30, 32, 0], sp=[10, 16, 0], ch=[14, 12, 0], hd=[0, 14, 0],
            R=dict(p=[0.16, -0.5, 0.92], e=[-1, -0.4, -0.2], palm=[0, -1, 0.5], flex=-70, **PALM), L=dict(p=[0.5, 0.42, -0.68], e=[0.5, -1, -0.3], palm=[0, 0, -1], flex=-50),
            fr=dict(k=[-0.1, -0.68, -0.48], pitch=65, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.46, -0.62], pitch=70, knee=[0, 0, 1]))
    c['airPunch'] = seq([(0, hang), (3, raise_, 'io'), (6, lid, 'acc', 'shout'), (11, P(lid, R=dict(p=[0.16, -0.6, 0.84])), 'out'),
                         (16, P(hang, R=dict(p=[0.0, -0.3, 0.66])), 'io'), (21, hang, 'io', 'neutral')], 21, S=6, A=5, limb='handR',
                        track=[home(0), home(3, dx=-0.14, dy=0.12, dz=-0.3, dp=-15), home(7, dx=-0.1, dy=0.3, dz=-0.3, dp=-30), home(21)], **air_o)

    # air K: the flying swallow: one leg long ahead, the other folded behind, palms spread to both ends. 8 / 6 / 12
    knees = P(hang, fr=dict(k=[-0.14, -0.36, 0.42], pitch=20), fl=dict(k=[0.14, -0.42, 0.06], pitch=40),
              R=dict(p=[0.0, -0.15, 0.55], palm=[0, -1, 0]), L=dict(p=[-0.15, 0.05, 0.45], palm=[0, -1, 0]))
    swallow = P(knees, hips=[0, 0.96, 0.24], hr=[-20, -14, 0], sp=[0, -4, 0], ch=[-4, 0, 0], hd=[0, 14, 0],
                fr=dict(k=[-0.05, -0.3, 0.92], pitch=50, knee=[0, 1, 0.2]), fl=dict(k=[0.18, -0.3, -0.42], pitch=70, knee=[0.2, -0.3, 1]),
                R=dict(p=[-0.3, 0.2, 0.82], e=[-1, -0.8, 0], palm=[0, 0, 1], flex=-60, **PALM), L=dict(p=[0.5, 0.25, -0.75], e=[0.5, -1, 0], palm=[0, 0, -1], flex=-60, **PALM))
    c['airKick'] = seq([(0, hang), (4, knees, 'io'), (8, swallow, 'acc', 'shout'), (14, P(swallow, hips=[0, 0.955, 0.25]), 'out'),
                        (20, P(knees, R=dict(p=[-0.5, 0.05, 0.35]), L=dict(p=[0.5, 0.05, 0.1])), 'io'), (26, hang, 'io', 'neutral')], 26, S=8, A=6, limb='footR',
                       track=[home(0), home(9, dy=0.3, dz=-0.3, dp=-40), home(16, dy=0.25, dz=-0.2, dp=-20), home(26)], **air_o)

    # air L: the sword leaves first, down the line she points; she follows it, stretched along the same line. 12 / 5 / 17
    aim = P(hang, hips=[0, 0.96, -0.04], hr=[-44, -6, 0], sp=[-8, -8, 0], ch=[-10, -10, 0], hd=[0, 10, 0],
            R=dict(p=[0.1, 0.35, 0.3], e=[-1, -0.6, -0.3], palm=[0, 0, -1], flex=0, **TWO), L=dict(p=[-0.3, -0.05, 0.5]),
            fr=dict(k=[-0.14, -0.4, 0.4]), fl=dict(k=[0.14, -0.48, 0.1]))
    dive = P(aim, hips=[0, 0.9, 0.06], hr=[10, 34, 0], sp=[6, 14, 0], ch=[10, 8, 0], hd=[0, 14, 0],
             R=dict(p=[0.14, -0.55, 0.83], e=[-1, -0.3, -0.2], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.35, 0.3, -0.7], e=[0.5, -0.8, -0.6], palm=[0, -1, 0]),
             fr=dict(k=[-0.08, -0.72, -0.44], pitch=60, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.42, -0.5], pitch=70, knee=[0, 0, 1]))
    c['airSpike'] = seq([(0, hang), (6, aim, 'io'), (12, dive, 'acc', 'shout'), (17, P(dive, R=dict(p=[0.14, -0.6, 0.78])), 'out'),
                         (25, P(aim, hr=[-20, 6, 0], R=dict(p=[0.0, -0.1, 0.55], palm=[0, -1, 0])), 'io'), (34, hang, 'io', 'neutral')], 34, S=12, A=5, limb='weapon',
                        track=[home(0), (4, (-0.62, 1.55, -0.2), -10, 20), (7, (-0.48, 1.1, 0.5), 4, 42), (12.6, (-0.16, 0.42, 1.18), 0, 42), (17, (-0.14, 0.22, 1.36), 0, 44),
                               (25, (-0.8, 1.1, 0.7), -20, 60), home(34)], **air_o)


def ultimate(c):
    u = dict(look=0.35, fade=0.04)

    # entry, 14: one gliding step, and the palm comes to rest on their breastbone
    glide = P(G, hips=[0, 0.78, 0.02], hr=[-46, 8, 0], sp=[-6, 8, 0], ch=[-10, -4, 0], hd=[0, 6, 0],
              R=dict(p=[0.0, -0.45, 0.3], e=[-0.8, -0.6, -0.8], palm=[0, 0.5, 1], flex=-40, **OPEN), L=dict(p=[-0.3, -0.1, 0.55], palm=[0, -1, 0]),
              fr=dict(p=[-0.08, 0.04, 0.62], pitch=0), fl=dict(p=[0.14, 0, -0.34], pitch=44, yaw=40))
    touch = P(glide, hips=[0, 0.82, 0.22], hr=[20, 9, 0], sp=[8, 6, 0], ch=[14, 6, 0], hd=[0, 8, 0],
              R=dict(p=[0.2, 0.0, 1.0], e=[-1, -0.8, 0], palm=[0, 0, 1], flex=-76, **PALM), L=dict(p=[0.3, -0.45, -0.3], e=[1, -0.6, -0.5], palm=[0, -1, 0]),
              fr=dict(p=[-0.08, 0, 0.66], pitch=0), fl=dict(p=[0.14, 0, -0.26], pitch=36))
    c['ultIn'] = seq([(0, G), (7, glide, 'io', 'angry'), (14, touch, 'acc', 'shout')], 14, S=14, A=0, limb='handR',
                     track=[home(0), home(5, dy=0.06, dz=-0.12), home(14, dy=0.2, dz=-0.2, dp=-20)], **u)
    after_in = (14, (HOME[0][0], HOME[0][1] + 0.2, HOME[0][2] - 0.2), HOME[1], HOME[2] - 20)

    # the circle, 64: she walks round them; five touches on five points (10 22 34 46 58), the sword circling far overhead
    def walk(base, k, **kw):          # one gliding step of the circle; k: which foot is in the air
        foot = dict(fr=dict(p=[-0.1, 0.07 if k == 0 else 0, 0.42 if k == 0 else 0.2], pitch=8), fl=dict(p=[0.14, 0.07 if k == 1 else 0, -0.2 if k == 0 else 0.1], pitch=8, yaw=40))
        return P(base, foot, **kw)
    ring = P(G, hips=[0, 0.8, 0], hr=[-20, 4, 0], sp=[0, 2, 0], ch=[0, -3, 0], hd=[0, 4, 0],
             R=dict(p=[-0.35, -0.12, 0.6], e=[-0.8, -1, 0], palm=[0, -0.2, 1], flex=-40, **OPEN), L=dict(p=[0.35, -0.12, 0.6], e=[0.8, -1, 0], palm=[0, -0.2, 1], flex=-40, **OPEN))
    t1 = P(ring, hips=[0, 0.8, 0.32], hr=[24, 10, 0], ch=[14, 4, 0],
           R=dict(p=[0.14, 0.1, 1.02], e=[-1, -0.7, 0], palm=[0, 0, 1], flex=-70, **PALM), L=dict(p=[0.45, -0.4, -0.3]), fr=dict(p=[-0.08, 0, 0.82], pitch=0), fl=dict(p=[0.14, 0, -0.14], pitch=40))
    whipA = P(ring, hips=[0, 0.76, 0], hr=[0, 4, 0], ch=[0, -8, 0], fr=dict(p=[-0.4, 0, 0.1], yaw=-40, pitch=0), fl=dict(p=[0.4, 0, 0.1], yaw=40, pitch=0),
              R=dict(p=[-0.98, 0.06, 0.12], e=[0, -1, -0.3], palm=[-1, 0, 0.2], flex=-60, **PALM), L=dict(p=[0.98, 0.06, 0.12], e=[0, -1, -0.3], palm=[1, 0, 0.2], flex=-60, **PALM))
    t3 = P(ring, hips=[0, 0.72, 0.3], hr=[-44, 16, 0], sp=[-8, 8, 0], ch=[-12, 6, 0],
           L=dict(p=[-0.22, -0.34, 0.92], e=[1, -0.5, 0], palm=[0, -0.3, 1], flex=-70, **PALM), R=dict(p=[-0.5, 0.2, -0.45], e=[-0.6, -1, 0], palm=[0, -1, 0]),
           fr=dict(p=[-0.1, 0, 0.78], pitch=0), fl=dict(p=[0.16, 0, -0.2], pitch=34))
    whipB = P(whipA, hips=[0, 0.7, 0], ch=[0, 4, 0], R=dict(p=[-0.95, -0.24, 0.14]), L=dict(p=[0.95, -0.24, 0.14]))
    t5 = P(ring, hips=[0, 0.8, 0.32], hr=[22, 8, 0], ch=[14, 0, 0],
           R=dict(p=[0.15, 0.17, 1.0], e=[-1, -0.7, 0], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.5, -0.1, -0.55], palm=[0, -1, 0]),
           fr=dict(p=[-0.08, 0, 0.8], pitch=0), fl=dict(p=[0.14, 0, -0.16], pitch=40))
    bow = P(ring, hips=[0, 0.84, 0], hr=[-34, 0, 0], ch=[-8, -8, 0], R=dict(p=[0.14, -0.3, 0.5], palm=[0, 1, 0], flex=0), L=dict(p=[-0.14, -0.44, 0.5], palm=[0, 1, 0], flex=0))

    def orbit(t, deg): return (t, pol(deg, 0.95, 1.98), deg + 180, 8)
    # the facing turns over at 23 and 46: both times she is turning through the camera, and the blade lies across it
    spin_ = [(0, 0), (15, 0), (21.5, -90), (24.5, -90), (30, 0), (38, 0), (44.5, -90), (47.5, -90), (54, 0), (64, 0)]
    c['ult1'] = seq([(0, touch), (5, walk(ring, 0), 'io'), (10, t1, 'acc', 'shout'), (14, walk(ring, 1), 'out'),
                     (19, whipA, 'io', 'shout'), (25, whipA, 'io'), (28, walk(ring, 0), 'io'),
                     (31, t3, 'io', 'shout'), (36, walk(ring, 1), 'io'),
                     (43, whipB, 'io', 'shout'), (49, whipB, 'io'), (52, walk(ring, 0), 'io'),
                     (55, t5, 'io', 'shout'), (60, t5, 'io'), (64, bow, 'io', 'closed')], 64, S=10, A=4, limb='handR', turn=spin_, plant=False, **u,
                    track=[(0, after_in[1], after_in[2], after_in[3]), (6, (-0.55, 1.75, -0.45), -60, 30), orbit(12, -150), orbit(21.5, -270), orbit(24.5, -270), orbit(34, -360), orbit(44.5, -450), orbit(47.5, -450), orbit(56, -540),
                           (64, HOME[0], HOME[1] - 720, HOME[2])])

    # the ring of swords, 60: she winds, sweeps both arms round and up, then cuts the air four times; the blade follows each by four ticks
    stepb = P(bow, hips=[0, 0.81, -0.04], fr=dict(p=[-0.1, 0.08, 0.1], pitch=20), fl=dict(p=[0.14, 0, -0.3], pitch=0))
    stand = P(G, hips=[0, 0.83, -0.02], hr=[-30, 0, 0], sp=[-4, -2, 0], ch=[-6, -4, 0], fr=dict(p=[-0.14, 0, 0.4], pitch=0), fl=dict(p=[0.18, 0, -0.28], pitch=0, yaw=54))
    wind = P(stand, hips=[0.06, 0.66, -0.08], hr=[28, 18, 0], sp=[14, 12, 0], ch=[18, 8, 0], hd=[0, 8, 0],
             R=dict(p=[0.34, -0.66, 0.46], e=[-1, -0.2, 0], palm=[0, 1, 0], flex=0, **TWO), L=dict(p=[0.5, -0.55, -0.45], e=[0.7, -0.4, -1], palm=[0, 0, -1], **OPEN))
    wide_ = P(stand, hips=[0, 0.78, 0.02], hr=[-24, 2, 0], sp=[0, -4, 0], ch=[0, -8, 0],
              R=dict(p=[-0.95, -0.02, 0.2], e=[0, -1, -0.3], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.95, 0.02, 0.05], e=[0, -1, -0.3], palm=[0, -1, 0], flex=-10, **OPEN))
    high = P(stand, hips=[0, 0.95, -0.02], hr=[-30, -8, 0], sp=[-4, -12, 0], ch=[-6, -18, 0], hd=[0, -22, 0], fr=dict(pitch=34), fl=dict(pitch=34),
             R=dict(p=[-0.34, 0.9, -0.06], e=[-1, -0.2, -0.2], palm=[0, 0, 1], flex=0, **TWO), L=dict(p=[0.34, 0.9, -0.02], e=[1, -0.2, -0.2], palm=[0, 0, 1], flex=-20, **OPEN))
    cockR = P(stand, hips=[-0.02, 0.88, -0.08], hr=[-66, -8, 0], sp=[-14, -10, 0], ch=[-18, -12, 0], hd=[0, -6, 0],
              R=dict(p=[-0.6, 0.66, -0.36], e=[-0.6, -1, -0.2], palm=[0, 0, 1], flex=0, **TWO), L=dict(p=[-0.2, 0.12, 0.8], e=[1, -0.8, 0], palm=[0, -1, 0], **OPEN))
    cutR = P(stand, hips=[0, 0.72, 0.16], hr=[24, 18, 0], sp=[10, 12, 0], ch=[14, 10, 0], hd=[0, 8, 0], fr=dict(p=[-0.14, 0, 0.6]),
             R=dict(p=[0.14, -0.34, 0.96], e=[-1, -0.6, 0], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.6, 0.3, -0.55], e=[0.6, -1, -0.2], palm=[0, 1, 0], **OPEN))
    cockL = P(stand, hips=[0.02, 0.88, -0.04], hr=[26, -8, 0], sp=[12, -10, 0], ch=[18, -12, 0], hd=[0, -6, 0],
              L=dict(p=[0.62, 0.62, -0.34], e=[0.6, -1, -0.2], palm=[0, 0, 1], flex=0, **TWO), R=dict(p=[-0.1, 0.02, 0.82], e=[-1, -0.8, 0], palm=[0, -1, 0], **OPEN))
    cutL = P(stand, hips=[0, 0.7, 0.16], hr=[-66, 20, 0], sp=[-12, 12, 0], ch=[-16, 10, 0], hd=[0, 8, 0], fr=dict(p=[-0.14, 0, 0.6]),
             L=dict(p=[-0.2, -0.36, 0.94], e=[1, -0.6, 0], palm=[0, -1, 0], flex=0, **TWO), R=dict(p=[-0.6, 0.3, -0.55], e=[-0.6, -1, -0.2], palm=[0, 1, 0], **OPEN))
    crown = P(high, hips=[0, 0.92, -0.04], fr=dict(pitch=20), fl=dict(pitch=20))
    press = P(stand, hips=[0, 0.56, 0.1], hr=[-20, 24, 0], sp=[0, 16, 0], ch=[0, 12, 0], hd=[0, 8, 0], fr=dict(p=[-0.3, 0, 0.54], yaw=-28), fl=dict(p=[0.32, 0, -0.3], yaw=56),
              R=dict(p=[-0.24, -0.56, 0.74], e=[-1, -0.2, -0.3], palm=[0, -1, 0], flex=-60, **PALM), L=dict(p=[0.24, -0.56, 0.74], e=[1, -0.2, -0.3], palm=[0, -1, 0], flex=-60, **PALM))
    immortal = P(stand, hips=[0, 0.84, 0.04], hr=[-52, 0, 0], sp=[-8, -4, 0], ch=[-8, -6, 0], hd=[0, 2, 0], fr=dict(p=[-0.08, 0, 0.5], pitch=0), fl=dict(p=[0.14, 0, -0.26], yaw=60),
                 R=dict(p=[0.28, 0.1, 0.98], e=[-1, -0.9, 0], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.3, 0.76, -0.34], e=[1, -0.3, -0.3], palm=[0, 1, 0], flex=-40, **OPEN))
    c['ult2'] = seq([(0, bow), (6, P(wind, fr=dict(p=[-0.12, 0.06, 0.2], pitch=16)), 'io'), (9, wind, 'io', 'neutral'), (14, wide_, 'lin'), (19, high, 'out', 'neutral'),
                     (23.5, cockR, 'io', 'neutral'), (27, cutR, 'acc', 'shout'), (29.5, cockL, 'io'), (33, cutL, 'acc', 'shout'), (35.5, cockR, 'io'), (39, cutR, 'acc', 'shout'),
                     (42, crown, 'io'), (45, press, 'acc', 'shout'), (49, P(press, hips=[0, 0.545, 0.11]), 'out', 'closed'), (54, immortal, 'io', 'neutral'), (60, P(immortal, ch=[-8, -9, 0]), 'io', 'smirk')],
                    60, S=30, A=4, limb='weapon', **u,
                    track=[home(0), (8, (-0.6, 0.95, -0.3), -50, 70), (13, (-0.72, 0.85, -0.55), -80, 40), (18, (-0.95, 1.55, 0.0), -60, -10), (23, (-0.6, 2.2, -0.05), -10, -88), (28, (-0.66, 2.15, -0.25), 0, -40),
                           (31, (-0.55, 1.7, 0.75), 0, 42), (34, (0.55, 2.15, -0.1), 0, -30), (37, (0.55, 1.65, 0.75), 0, 44), (40, (-0.55, 2.15, -0.1), 0, -30), (43, (-0.55, 1.65, 0.75), 0, 42),
                           (46, (-0.6, 2.2, 0.15), 0, 40), (49, (-0.75, 0.95, 0.75), 0, 50), (55, (-0.62, 1.55, -0.2), 0, -70), (60, (-0.58, 1.6, -0.3), 0, -82)])

    # one stroke, 44: the whole arm comes round from behind, over, and points; the blade leaves four ticks after it (22)
    s0 = c['ult2']['keys'][-1][1]
    deep = P(stand, hips=[0.04, 0.68, -0.14], hr=[-70, 10, 0], sp=[-16, 8, 0], ch=[-18, 4, 0], hd=[0, 6, 0],
             R=dict(p=[-0.5, -0.55, -0.55], e=[-0.5, -0.3, -1], palm=[0, 0, -1], flex=0, **TWO), L=dict(p=[-0.3, -0.02, 0.76], e=[1, -0.8, 0], palm=[0, -1, 0], flex=-40, **PALM))
    over = P(stand, hips=[0, 0.93, -0.02], hr=[-30, -6, 0], sp=[-6, -10, 0], ch=[-8, -14, 0], hd=[0, -8, 0],
             R=dict(p=[-0.55, 0.8, -0.06], e=[-1, -0.2, -0.3], palm=[0, 0, 1], flex=0, **TWO), L=dict(p=[0.6, -0.1, 0.45], e=[1, -0.8, 0], palm=[0, -1, 0], **OPEN))
    point = P(stand, hips=[0, 0.72, 0.3], hr=[30, 14, 0], sp=[10, 8, 0], ch=[14, 8, 0], hd=[0, 8, 0], fr=dict(p=[-0.1, 0, 0.82]), fl=dict(p=[0.16, 0, -0.3], pitch=30),
              R=dict(p=[0.14, 0.08, 1.06], e=[-1, -0.9, 0], palm=[0, -1, 0], flex=0, c=[0.8, 0.95], idx=-0.95), L=dict(p=[0.42, 0.56, -0.7], e=[0.7, -1, -0.2], palm=[0, 1, 0], flex=-50, **OPEN))
    c['ult3'] = seq([(0, s0), (8, deep, 'io', 'neutral'), (13.5, over, 'in', 'neutral'), (18.5, point, 'acc', 'shout'), (22, P(point, hips=[0, 0.71, 0.32]), 'out', 'smirk'),
                     (30, P(point, ch=[14, 5, 0]), 'io', 'smirk'), (44, P(point, hips=[0, 0.73, 0.29]), 'io', 'smirk')], 44, S=22, A=4, limb='weapon', look=0.6, fade=0.04,
                    track=[(0, (-0.58, 1.6, -0.3), 0, -82), (6, (-0.72, 1.6, -0.25), 0, -50), (12, (-0.78, 0.95, -0.45), 0, 14), (17, (-0.75, 2.05, -0.3), 0, -30), (22.6, (-0.3, 1.38, 1.6), 3, -1),
                           (28, (-0.18, 1.55, 2.7), 2, -8), (44, (-0.2, 2.1, 3.4), 0, -30)])

    # the sword comes home, 46: round the outside and down to her shoulder; the hand that called it sinks
    s1 = c['ult3']['keys'][-1][1]
    call = P(s1, hips=[0, 0.9, 0], hr=[-26, 0, 0], ch=[-4, -6, 0], R=dict(p=[-0.3, 0.12, 0.66], e=[-0.8, -1, 0], palm=[0, 1, 0], flex=-20, **OPEN), L=dict(p=[-0.3, -0.5, 0.25]))
    recv = P(call, hips=[0, 0.86, -0.05], hr=[-46, 0, 0], ch=[-8, -4, 0], hd=[0, 4, 6], R=dict(p=[0.12, -0.3, 0.62], palm=[0, 1, 0]))
    seal = P(G, hips=[0, 0.88, -0.03], hd=[0, 8, 6], R=dict(p=[0.3, -0.18, 0.55], e=[-0.8, -1, 0], palm=[1, 0, 0], flex=0, **TWO), L=dict(p=[-0.45, -0.4, 0.45], palm=[0, 1, 0], flex=0))
    c['ultEnd'] = seq([(0, s1), (9, call, 'io', 'neutral'), (20, recv, 'io', 'closed'), (30, seal, 'io', 'closed'), (38, P(seal, hips=[0, 0.89, -0.03], ch=[-6, -9, 0]), 'io', 'closed'), (46, G, 'io', 'smirk')], 46,
                      look=0.5, fade=0.04, expr='neutral',
                      track=[(0, (-0.2, 2.1, 3.4), 0, -30), (8, (-0.5, 2.25, 2.7), -120, -10), (16, (-0.95, 2.0, 1.2), -180, 0), (24, (-0.8, 1.6, 0.1), -270, 30), (32, home(0)[1], HOME[1] - 360, HOME[2]), (46, HOME[0], HOME[1] - 360, HOME[2])])


def from_shared(c):
    u = dict(look=0.4, fade=0.07)
    ground = dict(fr=dict(p=[-0.1, 0, 0.4], pitch=0), fl=dict(p=[0.16, 0, -0.24], pitch=0, yaw=54))
    stand = P(G, hips=[0, 0.86, 0], hr=[-30, 2, 0], sp=[-4, 0, 0], ch=[-6, -2, 0], **ground)
    sink = P(stand, hips=[0, 0.7, -0.04], hr=[-30, 10, 0], sp=[-4, 8, 0], ch=[-6, 4, 0], hd=[0, 8, 0],
             R=dict(p=[-0.1, -0.7, 0.45], e=[-1, -0.3, -0.5], palm=[0, -1, 0], flex=-30, **PALM), L=dict(p=[0.1, -0.7, 0.45], e=[1, -0.3, -0.5], palm=[0, -1, 0], flex=-30, **PALM))
    open_ = P(stand, hips=[0, 0.93, -0.02], ch=[-6, -14, 0], hd=[0, -16, 0], R=dict(p=[-0.9, 0.24, 0.12], e=[0, -1, -0.3], palm=[0, 1, 0], flex=-10, **OPEN),
              L=dict(p=[0.9, 0.24, 0.12], e=[0, -1, -0.3], palm=[0, 1, 0], flex=-10, **OPEN))
    hold_ = P(stand, hips=[0, 0.72, -0.08], hr=[-58, 8, 0], sp=[-10, 8, 0], ch=[-12, 4, 0], R=dict(p=[-0.04, -0.34, 0.44], e=[-1, -0.3, -0.6], palm=[0, -1, 0], flex=-10, **OPEN),
              L=dict(p=[-0.5, -0.66, 0.4], e=[0.4, -0.8, 0.5], palm=[0, 1, 0], flex=-10, **OPEN))
    shove = P(stand, hips=[0, 0.76, 0.24], hr=[0, 14, 0], sp=[0, 8, 0], ch=[0, 8, 0], hd=[0, 8, 0], fr=dict(p=[-0.1, 0, 0.72]), fl=dict(p=[0.18, 0, -0.34], pitch=26, yaw=48),
              R=dict(p=[0.26, -0.06, 0.98], e=[-1, -0.8, 0], palm=[0, 0, 1], flex=-72, **PALM), L=dict(p=[-0.26, -0.18, 0.96], e=[1, -0.8, 0], palm=[0, 0, 1], flex=-72, **PALM))
    hi = (-0.6, 1.95, -0.1)

    # recall: two fingers out, then drawn home to the heart, the sword swinging in behind them
    reach = P(stand, hips=[0, 0.82, 0.14], hr=[10, 6, 0], ch=[8, 2, 0], R=dict(p=[0.14, 0.08, 1.02], e=[-1, -0.8, 0], palm=[0, 1, 0], flex=-10, **TWO), L=dict(p=[0.5, -0.3, -0.45], e=[1, -0.5, -0.5]))
    draw = P(stand, hips=[0, 0.84, -0.1], hr=[-48, -4, 0], ch=[-8, -8, 0], R=dict(p=[0.4, -0.14, 0.4], e=[-1, -0.7, -0.2], palm=[0, 0, -1], flex=10, **TWO), L=dict(p=[-0.3, -0.45, 0.45], e=[1, -0.7, 0], palm=[0, 1, 0]))
    c['sig1'] = seq([(0, G), (5, reach, 'io', 'angry'), (10, draw, 'acc', 'shout'), (14, P(draw, hips=[0, 0.83, -0.11]), 'out'), (20, P(G, hips=[0, 0.86, -0.05], R=dict(p=[-0.14, -0.2, 0.9], e=[-1, -0.6, 0]), L=dict(p=[-0.46, -0.3, 0.46])), 'io'), (23, P(G, R=dict(p=[-0.3, -0.45, 0.68], e=[-1, -0.6, -0.1])), 'io'), (26, G, 'io', 'neutral')], 26, S=10, A=2, limb='handR', look=0.5,
                    track=[home(0), (5, (-0.7, 1.4, 0.35), 0, 10), (11, (-0.6, 1.3, -0.35), 0, 0), home(26)])

    # planting the sword: the hand rises, and drops; the blade goes into the ground ahead of her
    lift = P(stand, hips=[0, 0.93, -0.04], ch=[-6, -14, 0], hd=[0, -14, 0], R=dict(p=[-0.2, 0.9, 0.2], e=[-1, -0.1, -0.2], palm=[0, 0, 1], **TWO), L=dict(p=[0.55, -0.3, 0.2]))
    stab = P(sink, hips=[0, 0.62, 0.08], hr=[-6, 24, 0], sp=[0, 14, 0], R=dict(p=[0.06, -0.66, 0.72], e=[-1, -0.3, -0.3], palm=[0, -1, 0], **TWO), L=dict(p=[0.6, 0.3, -0.5], e=[0.6, -1, -0.2], **OPEN))
    c['sig2'] = seq([(0, G), (12, lift, 'io', 'angry'), (18, stab, 'acc', 'shout'), (23, P(stab, hips=[0, 0.605, 0.09]), 'out'), (30, stab, 'io'), (44, G, 'io', 'neutral')], 44, S=18, A=4, limb='handR',
                    track=[home(0), (11, (-0.55, 2.05, 0.3), 0, -20), (18.6, (-0.3, 0.45, 1.05), 0, 88), (30, (-0.3, 0.42, 1.05), 0, 90), (37, (-0.65, 1.3, 0.3), -30, 80), home(44)])

    # the orb: a ball of breath turned at the waist, then both palms send it, one over the other
    ball = P(stand, hips=[0.04, 0.74, -0.12], hr=[14, 8, 0], sp=[8, 6, 0], ch=[10, 2, 0], R=dict(p=[0.34, -0.22, 0.45], e=[-1, -0.6, 0], palm=[0, -1, 0], **OPEN),
             L=dict(p=[0.1, -0.66, 0.34], e=[1, -0.4, -0.4], palm=[0, 1, 0], **OPEN))
    send = P(shove, hr=[-10, 12, 0], R=dict(p=[0.22, 0.06, 1.0], palm=[0, -0.2, 1]), L=dict(p=[-0.22, -0.28, 0.94], palm=[0, 0.3, 1]))
    c['fireball'] = seq([(0, G), (8, ball, 'io', 'angry'), (14, send, 'acc', 'shout'), (19, P(send, hips=[0, 0.755, 0.26]), 'out'), (25, P(G, hips=[0, 0.84, 0.08], R=dict(p=[0.1, -0.2, 0.75])), 'io'), (34, G, 'io', 'neutral')],
                        34, S=14, A=2, limb='handR', look=0.5)

    # before the beam: the ball of breath at the hip, her sword circling over her
    base = hold_

    def orbit_(t, turns, r=0.75, y=2.0):
        w = TAU * t * turns
        return sword((r * math.sin(w - 1.9), y, r * math.cos(w - 1.9)), math.degrees(w - 1.9) + 90, 6)

    def gather(t):
        w = TAU * t
        return P(base, hips=[0, 0.72 + 0.014 * math.sin(w), -0.08], hr=[-58 + 5 * math.sin(w), 8, 0], ch=[-12, 4 - 4 * math.cos(w), 0],
                 R=dict(p=[-0.04 + 0.08 * math.cos(w), -0.34 + 0.07 * math.sin(w), 0.44]), L=dict(p=[-0.5 - 0.06 * math.cos(w), -0.66 - 0.05 * math.sin(w), 0.4]), prop1=orbit_(t, 1))
    c['beamCharge'] = clip(cyc=gather, dur=1.0, loop=True, fade=0.2, look=0.4, expr='angry', step=2, props={'prop1': 'jian'})

    # the beam: the sword turns on its own axis at the source, two fingers behind it
    aim = P(shove, hr=[26, 14, 0], R=dict(p=[0.14, 0.0, 0.98], e=[-1, -0.9, 0], palm=[0, -1, 0], flex=0, **TWO), L=dict(p=[0.42, 0.1, -0.7], e=[0.6, -1, -0.2], palm=[0, 0, -1], flex=-50, **OPEN))
    keys = [(0, hold_), (7, aim, 'acc', 'shout'), (11, P(aim, hips=[0, 0.77, 0.14], ch=[0, 2, 0]), 'out')]
    for k in range(5):
        keys += [(20 + k * 14, aim, 'io'), (27 + k * 14, P(aim, hips=[0, 0.765, 0.17], ch=[0, 4, 0], R=dict(p=[0.14, 0.02, 0.92])), 'io', 'shout')]
    keys += [(95, P(open_, hips=[0, 0.82, 0]), 'out'), (110, G, 'io', 'neutral')]
    c['beamFire'] = seq(keys, 110, S=7, A=78, limb='handR', look=0.2, fade=0.07, track=[home(0), (2, (-0.55, 1.35, -0.42), -20, 40), (7, (-0.12, 1.22, 1.15), 0, 0), (85, (-0.12, 1.22, 1.15), 0, 0), (96, (-0.8, 1.7, 0.4), -20, -50), (103, (-0.75, 1.45, -0.2), -30, 30), home(110)])
    for n, key in enumerate(c['beamFire']['keys']):          # the blade spins while it fires
        t = key[0] * 60
        if 7 <= t <= 85: key[1][PROPS + 5] = (t - 7) * 24

    c['ultCharge'] = seq([(0, G), (10, sink, 'io'), (20, open_, 'io', 'neutral'), (28, P(lift, R=dict(p=[-0.16, 0.92, 0.22])), 'out', 'neutral'), (36, P(lift, hips=[0, 0.945, -0.045]), 'io', 'neutral')], 36, look=0.3, fade=0.1,
                         track=[home(0), (12, (-0.7, 0.8, 0.0), -40, 80), (22, (-0.75, 1.8, 0.1), -20, -40), (30, hi, 0, -90), (36, (-0.6, 2.05, -0.1), 0, -90)])

    # riding it down: blade beneath, then one palm to the earth
    ride = P(G, hips=[0, 1.0, -0.04], hr=[-30, -6, 0], sp=[-4, -6, 0], ch=[-6, -10, 0], hd=[0, 14, 0], R=dict(p=[-0.4, 0.7, 0.0], e=[-1, -0.6, -0.3], palm=[0, 0, 1], **PALM),
             L=dict(p=[0.7, 0.2, 0.1], e=[0.4, -1, -0.3], palm=[0, -1, 0], **OPEN), fr=dict(k=[-0.1, -0.5, 0.35], pitch=40, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.8, -0.2], pitch=55, knee=[0, 0, 1]))
    land = P(sink, hips=[0, 0.54, 0.12], hr=[0, 30, 0], sp=[0, 18, 0], ch=[0, 8, 0], R=dict(p=[0.0, -0.74, 0.66], e=[-1, -0.2, -0.3], palm=[0.3, -1, 0], flex=-60, **PALM),
             L=dict(p=[0.62, 0.25, -0.6], e=[0.6, -1, -0.2], palm=[0, 0, -1], **OPEN), fr=dict(p=[-0.24, 0, 0.6]), fl=dict(p=[0.26, 0, -0.4], pitch=60, yaw=30))
    c['ultSlam'] = seq([(0, P(ride, hips=[0, 0.96, 0])), (13, ride, 'out'), (25, land, 'acc', 'shout'), (29, P(land, hips=[0, 0.51, 0.13]), 'out'), (43, land, 'io'), (60, P(stand, hips=[0, 0.8, 0.04]), 'io'), (79, G, 'io', 'neutral')],
                       79, S=25, A=18, limb='handR', plant=False, look=0.3, fade=0.09,
                       track=[(0, (-0.7, 1.4, -0.45), -30, 70), (13, (-0.6, 1.9, 0.3), 0, 70), (25, (-0.6, 0.55, 0.85), 0, 88), (45, (-0.62, 0.55, 0.85), 0, 88), (62, (-0.7, 1.4, 0.2), -30, 80), home(79)])

    # the last blow: a long turn of the waist away, then both palms, and the sword over them
    away = P(stand, hips=[0.04, 0.68, -0.18], hr=[30, 8, 0], sp=[12, 8, 0], ch=[14, 4, 0], R=dict(p=[0.36, -0.55, -0.1], e=[-1, -0.3, -0.8], palm=[0, 1, 0], **OPEN),
             L=dict(p=[0.5, -0.3, -0.4], e=[1, -0.4, -0.6], palm=[0, 0, 1], **OPEN))
    c['finisher'] = seq([(0, G), (13, away, 'io', 'angry'), (16, P(away, hips=[0.04, 0.66, -0.2]), 'io'), (20, P(shove, hips=[0, 0.72, 0.32]), 'acc', 'shout'), (27, P(shove, hips=[0, 0.71, 0.34], ch=[0, 10, 0]), 'out'),
                         (33, P(shove, hips=[0, 0.72, 0.32]), 'io'), (47, P(stand, hips=[0, 0.82, 0.1]), 'io'), (61, G, 'io', 'neutral')], 61, S=20, A=11, limb='handL',
                        track=[home(0), (13, (-0.62, 1.9, -0.3), 0, -30), (20.6, (-0.6, 1.7, 0.9), 0, 6), (33, (-0.6, 1.72, 1.0), 0, 8), (47, (-0.7, 1.6, 0.2), -20, 60), home(61)])

    # flurry: soft palms one after another from the waist, the other drawing back each time
    base2 = P(stand, hips=[0, 0.8, 0.14], fr=dict(p=[-0.14, 0, 0.6]), fl=dict(p=[0.18, 0, -0.26], pitch=30))
    back_r = dict(p=[-0.16, -0.42, 0.28], e=[-0.8, -0.5, -0.9], palm=[0, 0.6, 1], flex=-30, c=[0.05, 0.28])
    back_l = dict(p=[0.16, -0.42, 0.28], e=[0.8, -0.5, -0.9], palm=[0, 0.6, 1], flex=-30, c=[0.05, 0.28])

    def flurry(t):
        u = t / 0.26
        n = int(u + 1e-6) % 6
        f = u - int(u + 1e-6)
        k = sm(f / 0.3) if f < 0.3 else 1.0 if f < 0.45 else 1.0 - sm((f - 0.45) / 0.5)
        right = n % 2 == 0
        h = [0.1, -0.2, -0.05][n % 3]
        a = P(base2, R=back_r, L=back_l)
        out = dict(p=[0.12 if right else -0.12, h, 0.98], e=[-1 if right else 1, -0.8, 0], palm=[0, -0.05, 1], flex=-70)
        b = P(a, hr=[20 if right else -50, 10, 0], ch=[12 if right else -14, 6, 0], **({'R': out} if right else {'L': out}))
        return P(mix(a, b, k), prop1=orbit_(t, 1 / (0.26 * 6), 0.8, 1.95))
    c['flurry'] = clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.5, expr='shout', limb='handR', step=1, props={'prop1': 'jian'})

    # throw (grab on 5, they fly on 25): the wrist taken and turned over, the sword waiting at the throat, then both palms let go
    catch_ = P(shove, hips=[0, 0.79, 0.2], R=dict(p=[0.2, -0.14, 0.97], e=[-1, -0.5, 0], palm=[1, 0, 0], flex=0, c=[0.8, 0.85]), L=dict(p=[-0.22, -0.24, 0.94], e=[1, -0.5, 0], palm=[-1, 0, 0], flex=0, c=[0.6, 0.7]))
    lock = P(catch_, hips=[0, 0.7, 0.1], hr=[-34, 10, 0], sp=[-6, 8, 0], ch=[-8, 6, 0], hd=[0, 4, 0], R=dict(p=[0.16, -0.46, 0.82], e=[-1, -0.1, -0.2], palm=[0, 1, 0]),
             L=dict(p=[-0.34, -0.4, 0.82], e=[1, 0.1, 0], palm=[0, -1, 0]), fr=dict(p=[-0.1, 0, 0.6]))
    c['throw'] = seq([(0, G), (5, catch_, 'acc', 'angry'), (10, lock, 'io', 'neutral'), (17, P(lock, hips=[0, 0.68, 0.09], ch=[-10, 6, 0]), 'io', 'smirk'), (21, P(lock, hips=[0, 0.73, 0.02], hr=[-30, 4, 0], R=dict(p=[0.08, -0.34, 0.5], e=[-1, -0.3, -0.3]), L=dict(p=[-0.3, -0.5, 0.5], e=[1, -0.2, -0.3])), 'io'),
                      (25, shove, 'acc', 'shout'), (29, P(shove, hips=[0, 0.75, 0.26]), 'out'), (37, G, 'io', 'neutral')], 37, S=5, A=2, limb='handR', look=0.6, fade=0.05,
                     track=[home(0), (5, (-0.75, 1.55, 0.25), 40, 0), (11, (-0.45, 1.46, 0.5), 66, 2), (19, (-0.42, 1.45, 0.52), 68, 2), (25, (-0.85, 1.5, 0.35), 40, 0), (31, (-0.75, 1.4, -0.1), 0, 50), home(37)])

    # getting up: the sword rises over her and draws her up like a thread, the body straight, the arms trailing
    lying = P(list(shared('lingyu', 'getup')['keys'][0][1]), prop1=sword((-0.55, 0.12, -0.2), 0, 0))
    tilt = P(lying, hips=[0, 0.42, 0.0], hr=[0, -58, 0], sp=[0, -2, 0], ch=[0, -6, 0], hd=[0, -30, 0], R=dict(p=[-0.3, -0.8, -0.45], e=[-1, 0, -0.5]), L=dict(p=[0.3, -0.8, -0.45], e=[1, 0, -0.5]),
             fr=dict(k=[-0.08, -0.45, 0.86], pitch=40), fl=dict(k=[0.1, -0.5, 0.83], pitch=40))
    float_ = P(G, hips=[0, 0.86, 0.06], hr=[-20, -24, 0], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -10, 0], R=dict(p=[-0.35, -0.82, -0.3], e=[-1, 0, -0.6], **OPEN), L=dict(p=[0.35, -0.82, -0.3], e=[1, 0, -0.6], **OPEN),
               fr=dict(p=[-0.06, 0.03, 0.34], pitch=50), fl=dict(p=[0.1, 0.03, 0.14], pitch=55))
    light = P(stand, hips=[0, 0.95, 0], ch=[0, -8, 0], R=dict(p=[-0.5, -0.66, 0.1], e=[-1, -0.3, -0.5], **OPEN), L=dict(p=[0.5, -0.66, 0.1], e=[1, -0.3, -0.5], **OPEN), fr=dict(pitch=34), fl=dict(pitch=34))
    c['getup'] = seq([(0, lying, 'io', 'closed'), (5, tilt, 'io', 'closed'), (11, float_, 'io', 'neutral'), (16, light, 'out'), (24, P(stand, hips=[0, 0.84, 0]), 'io'), (38, P(G, hips=[0, 0.875, 0]), 'io'), (57, G, 'io', 'neutral')],
                     57, plant=False, look=0.2, fade=0.06, track=[(0, (-0.55, 0.12, -0.2), 0, 0), (5, (-0.6, 1.1, 0.1), 0, -50), (11, (-0.55, 1.85, 0.3), 0, -80), (18, (-0.6, 1.9, 0.0), -10, -90), (32, (-0.55, 1.6, -0.3), -30, 0), home(57)])

    c['powerup'] = seq([(0, G), (12, sink, 'io'), (19, open_, 'acc', 'shout'), (27, P(open_, hips=[0, 0.945, -0.02], ch=[-6, -17, 0]), 'out', 'shout'), (40, P(open_, hips=[0, 0.9, -0.01]), 'io'), (57, G, 'io', 'neutral')], 57, look=0.2, then='idle',
                       track=[home(0), (12, (-0.7, 0.75, 0.1), -40, 85), (21, (-0.6, 2.15, -0.1), 0, -90), (40, (-0.6, 2.1, -0.1), 0, -90), home(46, dx=-0.45, dy=0.3, dz=-0.3), home(57)])

    # ---- both at once ----
    c['dualCharge'] = seq([(0, G), (10, sink, 'io'), (26, hold_, 'io', 'angry'), (34, open_, 'acc', 'shout'), (40, P(open_, ch=[-6, -16, 0]), 'io', 'shout')], 40, look=0.8, fade=0.1,
                          track=[home(0), (20, (-0.7, 1.0, 0.0), -40, 80), (34, hi, 0, -88), (40, (-0.6, 2.05, -0.1), 0, -90)])
    push = P(aim, R=dict(p=[0.16, -0.02, 0.94]), L=dict(p=[-0.24, -0.26, 0.9], e=[1, -0.8, 0], palm=[0, 0.3, 1], flex=-70, **PALM))

    def lockp(t):
        w = TAU * t / (130 / 60)
        j = math.sin(w * 7) * 0.008
        return P(push, hips=[0, 0.75 + 0.02 * math.sin(2 * w - 0.6) + j, 0.22 + 0.05 * math.sin(w)], hr=[26 + 6 * math.sin(w), 14 + 4 * math.sin(w - 0.4), 0], ch=[5 * math.sin(2 * w), 6 + 4 * math.sin(w - 0.9), 0],
                 R=dict(p=[0.16, -0.02 + 0.02 * math.sin(w * 7 + 1), 0.93 + 0.04 * math.sin(w - 1.1)]), L=dict(p=[-0.24, -0.26, 0.9 + 0.04 * math.sin(w - 1.5)]),
                 prop1=sword((-0.14, 1.22 + j, 1.15), 0, 0))
    c['dualLock'] = clip(cyc=lockp, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.8, step=2, props={'prop1': 'jian'})
    c['dualBreak'] = seq([(0, push), (8, P(open_, hips=[0, 0.9, -0.1], sp=[-4, -16, 0], ch=[-6, -20, 0]), 'acc', 'shout'), (28, P(open_, hips=[0, 0.93, -0.12], R=dict(p=[-0.6, 0.72, 0.1]), L=dict(p=[0.6, 0.72, 0.1])), 'out', 'shout'),
                          (50, P(open_, hips=[0, 0.86, -0.05]), 'io', 'angry')], 50, look=0.3, fade=0.08,
                         track=[(0, (-0.14, 1.22, 1.15), 0, 0), (10, (-0.7, 2.0, 0.6), -20, -40), (28, (-0.65, 2.2, -0.2), 0, -90), (50, hi, 0, -90)])
    drift = P(open_, hips=[0, 0.95, 0], hr=[-20, -20, 4], sp=[0, -10, 0], hd=[0, 10, 0], fr=dict(k=[-0.1, -0.7, 0.3], pitch=40), fl=dict(k=[0.14, -0.86, -0.18], pitch=55))

    def fall(t):
        w = TAU * t / (70 / 60)
        return P(drift, spin=[12 * math.sin(w - 0.5), 20 * math.sin(w), 8 * math.sin(w)], R=dict(p=[-0.85, 0.3 + 0.14 * math.sin(w), 0.1]), L=dict(p=[0.85, 0.3 + 0.14 * math.sin(w - 1.9), 0.1]),
                 prop1=sword((-0.8, 1.6 + 0.1 * math.sin(w - 1), -0.2), 40 * math.sin(w - 0.7), 60 + 20 * math.sin(w)))
    c['dualFall'] = clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='hurt', look=0.3, step=2, props={'prop1': 'jian'})
    air_ = P(open_, hips=[0, 0.98, 0], fr=dict(p=[-0.12, 0.16, 0.34], pitch=30), fl=dict(p=[0.18, 0.1, -0.24], pitch=40))
    c['dualLand'] = seq([(0, air_), (8, P(sink, hips=[0, 0.58, 0]), 'in'), (13, P(sink, hips=[0, 0.555, 0]), 'out'), (24, P(sink, hips=[0, 0.7, 0]), 'io'), (40, G, 'io', 'neutral')], 40, look=0.5, fade=0.06,
                        track=[(0, hi, 0, -60), (9, (-0.75, 0.7, 0.3), -30, 70), (24, (-0.7, 1.0, -0.1), -30, 80), home(40)])


def moves():
    c = {}
    from_shared(c)
    normals(c)
    air(c)
    ultimate(c)
    return c
