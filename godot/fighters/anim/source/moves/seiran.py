# SEIRAN, wind dancer with two war fans. Speed, spirals, full circles; one fan always answers the other.
# fan=[[seconds, openR, openL], ...]: folded fans are daggers, they snap open on the blow.
from kit import *
from poses import SPIN

G = stance('seiran')


def F(r=None, l=None):
    d = {}
    if r: d['W'] = dict(d=r)
    if l: d['WL'] = dict(d=l)
    return d


def P(base, *extra, **kw):
    """pose(), with the two fans as r= / l= directions."""
    r = kw.pop('r', None); l = kw.pop('l', None)
    return pose(base, *extra, F(r, l), **kw)


def ft(*rows):
    """fan track, in ticks."""
    return [[t / 60, r, l] for t, r, l in rows]


def seq(keys, ticks, S=None, A=0, limb=None, expr='angry', turn=None, **o):
    """keys: (tick, pose, ease[, face]). S: the strike tick. turn: [(tick, yaw)] the whole figure's turn, in real time
    (before a strike the bake lets the body arrive early; the track is written back through that)."""
    lead = min(5.0, S * 0.42) if S else 0.0

    def seen(t):
        if S is None or t > S + 1e-3: return t
        return t - lead * min(1.0, t / max(S * 0.5, 1e-3))

    def yaw(t):
        if t <= turn[0][0]: return turn[0][1]
        for (t0, a), (t1, b) in zip(turn, turn[1:]):
            if t <= t1: return a + (b - a) * (t - t0) / (t1 - t0)
        return turn[-1][1]
    body = [(k[0], k[1], k[2] if len(k) > 2 else 'io', k[3] if len(k) > 3 else None) for k in keys]
    if turn:
        extra = []
        for T, _v in turn:
            if any(abs(seen(k[0]) - T) <= 1.2 for k in body + extra): continue
            if S is None or T > S: t = T
            elif T > S - lead: continue
            else: t = T + lead if T + lead >= S * 0.5 else T / (1 - lead / (S * 0.5))
            n = max(j for j in range(len(body)) if body[j][0] <= t)
            if n >= len(body) - 1: continue
            a, b = body[n], body[n + 1]
            extra.append((t, mix(a[1], b[1], sm((t - a[0]) / (b[0] - a[0]))), 'lin', None))
        body = sorted(body + extra, key=lambda k: k[0])
        body = [(t, P(q, spin=[q[SPIN], yaw(seen(t)), q[SPIN + 2]]), e, face) for t, q, e, face in body]
    out = [K(t / 60, q, e, face) for t, q, e, face in body]
    c = clip(keys=out, dur=ticks / 60, limb=limb, expr=expr, fade=0.09, look=0.6)
    if S is not None:
        c['phases'] = (S / 60, A / 60, (ticks - S - A) / 60)
    c.update(o)
    return c


def normals(c):
    # ---- J: the folded fan taps like a dagger. Short, from the hip, the other fan sweeps back to pay for it. 6 / 3 / 10
    load = P(G, hips=[0, 0.855, -0.05], hr=[-32, 4, 2], sp=[-8, 2, 2], ch=[-12, 0, 2], hd=[0, 6, -3],
             R=dict(p=[-0.12, -0.42, 0.36], e=[-0.8, -0.6, -0.8], palm=[1, 0, 0], c=[0.85, 0.9]),
             L=dict(p=[0.34, 0.0, 0.2], e=[0.7, -1, -0.2]), r=[0.05, 0.2, 1], l=[0.4, 0.8, 0.3])
    tap = P(load, hips=[0, 0.84, 0.17], hr=[24, 9, 0], sp=[8, 6, 0], ch=[14, 4, 0], hd=[0, 8, 0],
            R=dict(p=[0.14, 0.02, 1.02], e=[-1, -0.5, 0], palm=[0, -1, 0]),
            L=dict(p=[0.62, -0.16, -0.42], e=[0.6, -0.5, -1], palm=[0, -1, 0]),
            fr=dict(p=[-0.08, 0, 0.56], pitch=4), fl=dict(pitch=30, yaw=34), r=[0.02, 0.02, 1], l=[0.7, 0.3, -0.6])
    c['jab'] = seq([(0, G), (3, load, 'io'), (6, tap, 'acc', 'shout'), (9, P(tap, hips=[0, 0.838, 0.18]), 'out'),
                    (13, P(G, hips=[0, 0.85, 0.07], R=dict(p=[0.02, -0.2, 0.7]), r=[0.1, 0.6, 0.8]), 'io'),
                    (19, G, 'io', 'neutral')], 19, 6, 3, limb='weapon', fan=ft((0, 0.08, 1), (15, 1, 1)))

    # ---- J J: the other fan snaps open as a level cut, outside to in, the whole trunk turning behind it. 7 / 3 / 12
    coil = P(G, hips=[0, 0.85, 0.02], hr=[34, 4, 0], sp=[10, 2, 0], ch=[20, 0, 0], hd=[0, 8, 0],
             L=dict(p=[0.74, 0.04, -0.16], e=[0.4, -1, -0.4], palm=[0, -1, 0], c=[0.8, 0.85]),
             R=dict(p=[-0.05, -0.3, 0.55], e=[-1, -0.7, -0.4]), r=[0.1, 0.5, 0.85], l=[0.6, 0.2, -0.75])
    swing = P(coil, hips=[0, 0.835, 0.14], hr=[-6, 6, 0], ch=[0, 2, 0], L=dict(p=[0.5, 0.08, 0.82], e=[1, -0.6, -0.2]), l=[0.75, 0.1, 0.65],
              R=dict(p=[-0.34, -0.42, 0.34]), fr=dict(p=[-0.07, 0.04, 0.45]))
    cut = P(swing, hips=[0, 0.82, 0.31], hr=[-42, 8, 0], sp=[-14, 5, 0], ch=[-20, 3, 4],
            L=dict(p=[-0.14, 0.07, 1.0], e=[1, -0.5, 0], palm=[0, -1, 0]),
            R=dict(p=[-0.5, -0.45, -0.18], e=[-0.6, -0.3, -1], palm=[0.4, -1, 0]),
            fr=dict(p=[-0.06, 0, 0.66], pitch=0), fl=dict(p=[0.14, 0, -0.06], pitch=48, yaw=12), l=[0.0, 0.05, 1], r=[-0.6, 0.1, -0.8])
    past = P(cut, hr=[-52, 8, 0], ch=[-24, 2, 5], L=dict(p=[-0.5, 0.02, 0.74], e=[0.4, -1, 0.2]), l=[-0.75, 0.08, 0.66])
    c['cross'] = seq([(0, G), (3, coil, 'io'), (5, swing, 'in', 'shout'), (7, cut, 'lin', 'shout'), (10, past, 'out'),
                      (14, P(G, hips=[0, 0.845, 0.1], hr=[-30, 4, 0], L=dict(p=[0.05, -0.18, 0.62], e=[1, -0.8, -0.2]), l=[0.0, 0.6, 0.8]), 'io'),
                      (18, P(G, L=dict(p=[0.48, 0.05, 0.05])), 'io'), (22, G, 'io', 'neutral')], 22, 7, 3, limb='handL',
                     fan=ft((0, 1, 0.08), (5, 1, 1)))

    # ---- close J: a rising tap under the chin, elbow down, inside their guard. 6 / 3 / 10
    dip = P(G, hips=[0, 0.8, -0.03], hr=[-28, 12, 0], sp=[-6, 10, 0], ch=[-10, 6, 0], hd=[0, 4, 0],
            R=dict(p=[-0.14, -0.62, 0.2], e=[-0.7, -0.6, -1], palm=[1, 0, 0], c=[0.85, 0.9]), L=dict(p=[0.45, -0.1, 0.2], e=[1, -0.7, -0.2]), r=[0, -0.1, 1], l=[0.6, 0.7, 0.2])
    chin = P(dip, hips=[0, 0.9, 0.27], hr=[14, -2, 0], sp=[6, -4, 0], ch=[10, -8, 0], hd=[0, -2, 0],
             R=dict(p=[0.14, 0.02, 0.98], e=[-0.6, -1, 0], palm=[1, 0.3, -0.2]), L=dict(p=[0.6, -0.32, -0.3], e=[0.7, -0.4, -1]),
             fr=dict(p=[-0.07, 0, 0.66], pitch=20), fl=dict(pitch=40, yaw=32), r=[0.0, 0.75, 0.66], l=[0.8, 0.2, -0.5])
    c['jabC'] = seq([(0, G), (3, dip, 'io'), (6, chin, 'acc', 'shout'), (9, P(chin, hips=[0, 0.908, 0.28], R=dict(p=[0.14, 0.1, 0.96])), 'out'),
                     (13, P(G, hips=[0, 0.86, 0.05], R=dict(p=[0.02, -0.25, 0.62])), 'io'), (19, G, 'io', 'neutral')], 19, 6, 3, limb='weapon',
                    fan=ft((0, 0.08, 1), (15, 1, 1)))

    # ---- close J J: a tight turning hook with the other fan, elbow out, the hips doing the work. 7 / 3 / 12
    wind = P(G, hips=[0, 0.83, -0.02], hr=[30, 6, 0], sp=[10, 4, 0], ch=[18, 2, 0],
             L=dict(p=[0.62, 0.02, 0.1], e=[1, -0.2, -0.6], palm=[0, -1, 0], c=[0.8, 0.85]), R=dict(p=[-0.12, -0.3, 0.5], e=[-1, -0.6, -0.4]), r=[0.2, 0.7, 0.7], l=[0.9, 0.1, -0.2])
    hook = P(wind, hips=[0, 0.82, 0.09], hr=[-46, 8, -4], sp=[-14, 5, 0], ch=[-20, 3, 3],
             L=dict(p=[-0.12, 0.1, 0.66], e=[1, 0.1, 0.1]), R=dict(p=[-0.48, -0.4, -0.2], e=[-0.6, -0.3, -1]),
             fl=dict(pitch=46, yaw=8), fr=dict(yaw=-18, pitch=12), l=[-0.55, 0.1, 0.83], r=[-0.7, 0.2, -0.7])
    c['crossC'] = seq([(0, G), (3.5, wind, 'io'), (7, hook, 'acc', 'shout'), (10, P(hook, hr=[-56, 8, -4], L=dict(p=[-0.34, 0.06, 0.58]), l=[-0.92, 0.1, 0.35]), 'out'),
                       (15, P(G, hr=[-28, 4, 0], L=dict(p=[0.1, -0.1, 0.55], e=[1, -0.5, -0.2]), l=[0.1, 0.7, 0.7]), 'io'), (22, G, 'io', 'neutral')], 22, 7, 3, limb='handL',
                      fan=ft((0, 1, 0.08), (5, 1, 1)))

    # ---- K: crescent kick. The knee opens out to the side, the straight leg swings across at chin height, lands, settles. 10 / 5 / 16
    sink = P(G, hips=[0.06, 0.835, -0.05], hr=[-26, 6, 0], sp=[-8, 6, 0], ch=[-10, 4, 0], hd=[0, 8, 0],
             R=dict(p=[0.02, -0.18, 0.66]), L=dict(p=[0.55, 0.05, -0.2]), fl=dict(p=[0.08, 0, -0.12], yaw=62, pitch=12), r=[0.3, 0.7, 0.6])
    lift = P(sink, hips=[0.1, 0.9, 0.0], hr=[-14, -6, -6], sp=[-4, -4, -4], ch=[-4, -4, -3],
             fr=dict(k=[-0.62, -0.3, 0.52], pitch=20, knee=[-0.6, 0.5, 0.6]), fl=dict(p=[0.08, 0, -0.1], yaw=84, pitch=20),
             R=dict(p=[-0.6, -0.12, 0.2], e=[-0.6, -1, -0.3], palm=[0, -1, 0]), L=dict(p=[0.52, -0.08, 0.34], e=[1, -0.8, -0.2]), r=[-0.7, 0.4, 0.55], l=[0.7, 0.6, 0.3])
    arc = P(lift, hips=[0.09, 0.92, 0.2], hr=[14, -18, -8], sp=[2, -8, -4], ch=[-6, -6, -4], hd=[0, 4, 0],
            fr=dict(k=[-0.07, 0.34, 0.95], pitch=48, yaw=10, knee=[-0.3, 1, -0.3]),
            R=dict(p=[-0.82, -0.22, -0.34], e=[-0.3, -0.3, -1]), L=dict(p=[0.62, 0.06, 0.42]), r=[-0.9, 0.0, -0.45], l=[0.8, 0.5, 0.3], fl=dict(yaw=96, pitch=22))
    across = P(arc, hr=[36, -12, -6], ch=[-12, -2, -2], fr=dict(k=[0.38, 0.12, 0.91], pitch=40, yaw=40), R=dict(p=[-0.78, -0.4, -0.3]))
    drop = P(across, hips=[0.04, 0.855, 0.12], hr=[4, 2, -2], sp=[0, 2, 0], ch=[-6, 2, 0],
             fr=dict(k=[0.02, -0.72, 0.56], pitch=20, yaw=0, knee=[0, 0, 1]), R=dict(p=[-0.3, -0.4, 0.45], e=[-0.8, -1, 0]), L=dict(p=[0.55, 0.15, 0.05]), r=[0.0, 0.5, 0.85], fl=dict(yaw=70, pitch=10))
    touch = P(G, hips=[0, 0.82, 0.07], fr=dict(p=[-0.06, 0, 0.44], pitch=8))
    c['roundhouse'] = seq([(0, G), (3, sink, 'io'), (6.5, lift, 'io'), (10, arc, 'acc', 'shout'), (13, across, 'out', 'shout'), (15, P(across, fr=dict(k=[0.38, -0.02, 0.78])), 'io'),
                           (20, drop, 'io'), (25, touch, 'in'), (31, G, 'io', 'neutral')], 31, 10, 5, limb='footR', look=0.7)

    # ---- S+K: low fan turn. A look, one whole turn under the guard, and the long leg arrives as her face does. 11 / 4 / 22
    wind = P(G, hips=[0.02, 0.62, -0.06], hr=[-30, 16, 4], sp=[-6, 12, 2], ch=[-8, 6, 2], hd=[0, 8, 0],
             R=dict(p=[-0.55, -0.12, 0.4], e=[-1, -0.6, -0.2], palm=[0, -1, 0]), L=dict(p=[0.5, 0.05, 0.4], e=[1, -0.6, -0.2]),
             fr=dict(p=[-0.14, 0, 0.36], pitch=20), fl=dict(p=[0.08, 0, -0.08], pitch=40), r=[-0.55, 0.55, 0.62], l=[0.55, 0.65, 0.52])
    low = P(G, hips=[0, 0.44, 0.3], hr=[0, 16, 0], sp=[0, 14, 0], ch=[0, 6, 0], hd=[0, 2, 0],
            fl=dict(p=[0.08, 0, -0.06], yaw=20, pitch=50, knee=[0.6, 0, 0]), fr=dict(k=[-0.1, -0.4, 0.94], pitch=50, yaw=20, knee=[0, 1, 0.2]),
            R=dict(p=[-0.72, -0.2, -0.3], e=[-1, -0.6, 0], palm=[0, -1, 0]), L=dict(p=[0.6, -0.3, 0.42], e=[1, -0.2, -0.5], palm=[0, -1, 0]), r=[-0.75, 0.35, -0.55], l=[0.55, 0.3, 0.78])
    open_ = P(low, hips=[0, 0.56, 0.08], R=dict(p=[-0.8, 0.05, 0.15]), L=dict(p=[0.7, 0.1, 0.25]), r=[-0.8, 0.55, 0.2], l=[0.7, 0.6, 0.35], fr=dict(k=[-0.16, -0.6, 0.7]))
    c['sweep'] = seq([(0, G), (3, wind, 'io'), (6.5, low, 'in'), (11, low, 'lin', 'shout'), (12, low, 'lin', 'shout'), (16, P(low, fr=dict(k=[-0.3, -0.42, 0.86])), 'out'),
                      (22, open_, 'io'), (29, P(G, hips=[0, 0.72, -0.02], R=dict(p=[-0.1, -0.35, 0.6])), 'io'), (37, G, 'io', 'neutral')], 37, 11, 4, limb='footR', look=0.2, plant=False,
                     turn=[(0, 0), (3, -25), (6.4, 190), (11.6, 362), (16, 378), (22, 366), (37, 360)])

    # ---- L: figure of eight. The right fan carves the upper loop down through them, the left follows it through the lower. 14 / 5 / 20
    w1 = P(G, hips=[0.02, 0.83, -0.07], hr=[-50, 2, -4], sp=[-14, -4, -2], ch=[-18, -6, -2], hd=[0, 6, 0],
           R=dict(p=[-0.62, 0.36, -0.1], e=[-0.7, -1, -0.2], palm=[0, 0, 1]), L=dict(p=[0.02, -0.42, 0.55], e=[1, -0.7, -0.4], palm=[0, 1, 0]),
           fr=dict(p=[-0.06, 0.07, 0.34], pitch=30), r=[-0.6, 0.7, -0.4], l=[-0.3, 0.1, 0.95])
    w2 = P(w1, hr=[-58, -2, -6], R=dict(p=[-0.6, 0.55, 0.12]), fr=dict(p=[-0.07, 0.12, 0.48]), r=[-0.45, 0.85, 0.25],
           L=dict(p=[0.45, -0.5, 0.2]), l=[0.7, 0.0, 0.7])
    c1 = P(w2, hips=[0, 0.8, 0.2], hr=[26, 10, 4], sp=[10, 6, 2], ch=[14, 4, 2],
           R=dict(p=[0.08, 0.05, 1.0], e=[-1, -0.3, 0], palm=[0, -1, 0]), L=dict(p=[0.7, -0.18, -0.3], e=[0.5, -0.6, -1], palm=[0, -1, 0]),
           fr=dict(p=[-0.1, 0, 0.68], pitch=0), fl=dict(p=[0.16, 0, -0.16], pitch=38, yaw=24), r=[0.1, 0.0, 1], l=[0.6, 0.1, -0.8])
    low_r = P(c1, hips=[0, 0.74, 0.22], hr=[48, 14, 4], ch=[20, 8, 2], R=dict(p=[0.62, -0.46, 0.52], e=[-0.6, -1, 0.2]), r=[0.8, -0.3, 0.5],
              L=dict(p=[0.78, 0.25, -0.05], e=[0.3, -1, -0.3]), l=[0.6, 0.75, -0.3])
    up_l = P(low_r, hips=[0, 0.8, 0.22], hr=[8, 6, 0], ch=[4, 0, 0], L=dict(p=[0.45, 0.42, 0.55], e=[1, -0.4, -0.2]), l=[0.25, 0.85, 0.45],
             R=dict(p=[0.1, -0.7, 0.4], e=[-1, -0.3, -0.4]), r=[0.2, -0.3, 0.93])
    c2 = P(up_l, hips=[0, 0.8, 0.22], hr=[-36, 8, -2], sp=[-12, 8, 0], ch=[-18, 6, 0],
           L=dict(p=[-0.22, -0.08, 0.95], e=[1, -0.4, 0], palm=[0, -1, 0]), R=dict(p=[-0.62, -0.4, -0.15], e=[-0.5, -0.4, -1]), l=[-0.25, -0.15, 0.96], r=[-0.85, -0.1, -0.5])
    c3 = P(c2, hr=[-52, 8, -2], L=dict(p=[-0.55, -0.34, 0.6], e=[0.5, -1, 0.1]), l=[-0.85, -0.3, 0.4])
    c['heavy'] = seq([(0, G), (6, w1, 'io'), (10, w2, 'io'), (14, c1, 'acc', 'shout'), (17, low_r, 'lin', 'shout'), (20, up_l, 'lin'), (23, c2, 'lin', 'shout'), (27, c3, 'out'),
                      (33, P(G, hips=[0, 0.83, 0.08], hr=[-36, 4, 0], L=dict(p=[0.0, -0.3, 0.6], e=[1, -0.8, -0.2]), l=[0.0, 0.3, 0.95]), 'io'), (39, G, 'io', 'neutral')],
                     39, 14, 5, limb='weapon')

    # ---- S+L: rising spiral. A deep coil, then she corkscrews up on the ball of one foot, both fans open. 10 / 5 / 22
    deep = P(G, hips=[0, 0.64, -0.02], hr=[-30, 16, 0], sp=[-8, 16, 0], ch=[-10, 10, 0], hd=[0, 10, 0], spin=[0, -30, 0],
             R=dict(p=[-0.28, -0.72, 0.25], e=[-1, -0.2, -0.6], palm=[1, 0, 0]), L=dict(p=[0.5, -0.55, -0.15], e=[1, -0.2, -0.6]),
             fr=dict(p=[-0.08, 0, 0.3], pitch=12), fl=dict(p=[0.12, 0, -0.16], pitch=30), r=[-0.2, -0.3, 0.93], l=[0.7, -0.2, -0.7])

    def spiral(spin, h, rp, rd, lp, ld, **kw):
        base = P(G, hips=[0, h, 0.04], hr=[0, -4, 0], sp=[0, -6, 0], ch=[0, -10, 0], hd=[0, -10, 0], spin=[0, spin, 0],
                 R=dict(p=rp, e=[-1, -0.6, 0], palm=[0.6, 0.4, 0.4]), L=dict(p=lp, e=[1, -0.6, 0], palm=[-0.6, 0.4, 0.4]),
                 fr=dict(p=[-0.03, 0, 0.14], pitch=56, yaw=-6), fl=dict(p=[0.1, 0.16, -0.08], pitch=50, yaw=30), r=rd, l=ld)
        return P(base, **kw)
    ready = P(deep, R=dict(p=[-0.6, -0.5, 0.3]), L=dict(p=[0.6, -0.4, 0.2]), r=[-0.5, 0.45, 0.74], l=[0.6, 0.45, 0.66], spin=[0, 0, 0])
    s1 = spiral(0, 0.8, [-0.5, -0.3, 0.5], [-0.8, 0.1, 0.5], [0.66, -0.3, -0.2], [0.8, 0.0, -0.6])
    s2 = P(spiral(0, 0.98, [0.12, 0.22, 1.0], [0.0, 0.5, 0.87], [0.72, -0.05, -0.15], [0.9, 0.35, -0.2]), hips=[0, 0.98, 0.26], fr=dict(p=[-0.06, 0, 0.5]))
    s3 = spiral(0, 1.02, [-0.16, 0.95, 0.24], [-0.2, 0.98, -0.1], [0.74, 0.14, -0.1], [0.95, 0.3, 0.0], fr=dict(pitch=62))
    down_ = spiral(0, 0.9, [-0.68, 0.22, 0.3], [-0.6, 0.75, 0.3], [0.7, 0.1, 0.2], [0.6, 0.7, 0.4], fr=dict(pitch=30), fl=dict(p=[0.1, 0.04, -0.14]))
    c['uppercut'] = seq([(0, G), (3, ready, 'io'), (6, s1, 'in', 'shout'), (10, s2, 'lin', 'shout'), (11, s2, 'lin', 'shout'), (15, s3, 'out'),
                         (23, down_, 'io'), (30, P(G, hips=[0, 0.8, 0], R=dict(p=[-0.2, -0.3, 0.6]), L=dict(p=[0.56, -0.1, -0.2])), 'io'),
                         (37, G, 'io', 'neutral')], 37, 10, 5, limb='weapon', look=0.2, plant=False, fan=ft((0, 1, 1)),
                        turn=[(0, 0), (3, -28), (5.8, 160), (9.6, 355), (15, 372), (23, 362), (37, 360)])

    # ---- forward+K: heel drop. The leg floats up past the chest like a drawn bow and falls through them. 18 / 4 / 18
    set_ = P(G, hips=[0.05, 0.84, -0.06], hr=[-24, 6, 0], ch=[-10, 4, 0], R=dict(p=[-0.3, -0.35, 0.45]), L=dict(p=[0.55, -0.1, 0.1]), fl=dict(p=[0.08, 0, -0.1], yaw=60), l=[0.8, 0.5, 0.2])
    rise = P(set_, hips=[0.1, 0.92, -0.02], hr=[-10, -10, -4], sp=[-4, -6, -2], ch=[-6, -4, 0],
             fr=dict(k=[-0.3, -0.34, 0.74], pitch=10, knee=[-0.2, 1, 0.2]), fl=dict(yaw=70, pitch=10),
             R=dict(p=[-0.7, 0.08, 0.15], e=[-0.5, -1, -0.2], palm=[0, -1, 0]), L=dict(p=[0.7, 0.1, 0.2], e=[0.5, -1, -0.2], palm=[0, -1, 0]), r=[-0.9, 0.4, 0.2], l=[0.9, 0.4, 0.2])
    peak = P(rise, hips=[0.1, 0.94, -0.02], hr=[-4, -22, -4], sp=[0, -10, -2], ch=[0, -6, 0], hd=[0, 4, 0],
             fr=dict(k=[-0.16, 0.42, 0.85], pitch=-6, knee=[0, 1, -0.6]), R=dict(p=[-0.66, 0.32, -0.1]), L=dict(p=[0.66, 0.32, 0.05]), r=[-0.8, 0.6, -0.1], l=[0.8, 0.6, 0.0], fl=dict(pitch=24))
    hang_ = P(peak, hips=[0.1, 0.945, 0.0], hr=[-4, -25, -4], fr=dict(k=[-0.14, 0.46, 0.84]))
    fall_ = P(peak, hips=[0.07, 0.89, 0.32], hr=[0, -8, -2], sp=[0, 2, 0], ch=[0, 4, 0],
              fr=dict(k=[-0.08, 0.3, 0.9], pitch=-28, knee=[0, 1, -0.3]), R=dict(p=[-0.66, -0.1, -0.2], e=[-0.4, -0.5, -1]), L=dict(p=[0.66, -0.05, -0.15], e=[0.4, -0.5, -1]), r=[-0.8, 0.25, -0.55], l=[0.8, 0.25, -0.55], fl=dict(pitch=6, yaw=55))
    land = P(fall_, hips=[0.0, 0.65, 0.4], hr=[-6, 22, 0], sp=[-4, 18, 0], ch=[-4, 12, 0], hd=[0, 16, 0],
             fr=dict(p=[-0.08, 0, 0.8], pitch=-20, w=0, knee=[0, 0, 0]), fl=dict(p=[0.1, 0, -0.16], pitch=50, yaw=40),
             R=dict(p=[-0.55, -0.62, -0.35]), L=dict(p=[0.55, -0.58, -0.3]), r=[-0.55, -0.2, -0.8], l=[0.55, -0.2, -0.8])
    flat = P(land, hips=[0.0, 0.68, 0.36], fr=dict(pitch=0))
    c['axekick'] = seq([(0, G), (5, set_, 'io'), (9.5, rise, 'io'), (13.5, peak, 'out'), (17, hang_, 'io'), (18, fall_, 'in', 'shout'), (20.5, land, 'in', 'shout'), (23, P(land, hips=[0, 0.62, 0.415], sp=[-4, 22, 0]), 'out'),
                        (26, flat, 'io'), (33, P(G, hips=[0, 0.82, 0.1], fr=dict(p=[-0.06, 0.03, 0.5])), 'io'), (40, G, 'io', 'neutral')], 40, 18, 4, limb='footR', look=0.7)


def air(c):
    hang = P(G, hips=[0, 0.95, 0], hr=[-16, 8, 0], sp=[-4, 6, 0], ch=[-4, 2, 0], hd=[0, 14, 0],
             fr=dict(k=[-0.12, -0.6, 0.3], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.12, -0.7, -0.28], pitch=50, knee=[0, 0, 1]),
             R=dict(p=[-0.3, -0.15, 0.6], e=[-1, -0.7, -0.2], palm=[0.5, 0, 0.5]), L=dict(p=[0.62, 0.2, 0.0], e=[0.5, -1, -0.2]), r=[0, 0.7, 0.7], l=[0.8, 0.5, 0.1])
    air_o = dict(plant=False, look=0.6)

    # air J: the fan chops down and forward from beside the ear. 5 / 6 / 9
    cock = P(hang, hr=[-34, 0, 0], ch=[-12, -6, 0], R=dict(p=[-0.42, 0.34, 0.2], e=[-1, -0.6, -0.4]), r=[-0.2, 0.85, -0.45])
    chop = P(hang, hr=[24, 18, 0], sp=[6, 12, 0], ch=[10, 8, 0],
             R=dict(p=[0.14, -0.4, 0.92], e=[-1, -0.2, -0.2], palm=[1, 0, 0]), L=dict(p=[0.6, 0.1, -0.45], e=[0.5, -0.6, -1]), r=[0.0, -0.35, 0.93], l=[0.6, 0.4, -0.7],
             fr=dict(k=[-0.1, -0.5, 0.4]), fl=dict(k=[0.14, -0.62, -0.4]))
    c['airPunch'] = seq([(0, hang), (2.5, cock, 'io'), (5, chop, 'acc', 'shout'), (11, P(chop, R=dict(p=[0.16, -0.5, 0.86]), r=[0.05, -0.55, 0.83]), 'out'),
                         (15, P(hang, R=dict(p=[0.0, -0.3, 0.66])), 'io'), (20, hang, 'io', 'neutral')], 20, 5, 6, limb='weapon', **air_o)

    # air K: both knees gather, then one leg spears down and forward while the fans open like wings. 7 / 6 / 10
    tuck = P(hang, hr=[-22, 2, 0], fr=dict(k=[-0.14, -0.34, 0.4], pitch=20), fl=dict(k=[0.14, -0.4, 0.1], pitch=40),
             R=dict(p=[-0.3, 0.0, 0.5]), L=dict(p=[0.3, 0.0, 0.5]), r=[-0.2, 0.8, 0.5], l=[0.2, 0.8, 0.5])
    spear = P(tuck, hips=[0, 0.96, 0.22], hr=[6, -20, -4], sp=[0, -4, 0], ch=[-6, 0, 0], hd=[0, 16, 0],
              fr=dict(k=[-0.06, -0.44, 0.86], pitch=30, knee=[0, 1, 0.3]), fl=dict(k=[0.14, -0.4, -0.2], pitch=60, knee=[0, 0, 1]),
              R=dict(p=[-0.82, 0.14, -0.3], e=[-0.3, -1, -0.2], palm=[0, -1, 0]), L=dict(p=[0.78, 0.2, 0.2], e=[0.3, -1, -0.2], palm=[0, -1, 0]), r=[-0.85, 0.45, -0.25], l=[0.85, 0.45, 0.25])
    c['airKick'] = seq([(0, hang), (3.5, tuck, 'io'), (7, spear, 'acc', 'shout'), (13, P(spear, hips=[0, 0.955, 0.23]), 'out'),
                        (18, P(tuck, R=dict(p=[-0.6, 0.0, 0.3]), L=dict(p=[0.6, 0.05, 0.3])), 'io'), (23, hang, 'io', 'neutral')], 23, 7, 6, limb='footR',
                       fan=ft((0, 1, 1), (3, 0.1, 0.1), (6, 1, 1)), **air_o)

    # air L: rides an open fan down like a board, then stabs through with the other, folded. 11 / 6 / 15
    ride = P(hang, hips=[0, 0.86, -0.02], hr=[-42, 14, 0], sp=[-10, 8, 0], ch=[-12, 0, 0], hd=[0, 8, 0],
             fr=dict(k=[-0.3, -0.42, 0.34], pitch=10), fl=dict(k=[0.28, -0.5, -0.05], pitch=20),
             L=dict(p=[0.62, -0.62, 0.3], e=[0.7, -0.1, -0.7], palm=[0, -1, 0]), R=dict(p=[-0.38, 0.42, -0.2], e=[-1, -0.5, -0.3], palm=[1, 0, 0]),
             l=[0.3, -0.05, 0.95], r=[0.3, 0.35, 0.9])
    stab = P(ride, hips=[0, 0.9, 0.05], hr=[20, 34, 0], sp=[8, 18, 0], ch=[12, 10, 0], hd=[0, 16, 0],
             R=dict(p=[0.12, -0.62, 0.78], e=[-1, -0.2, -0.2], palm=[1, 0, 0]), L=dict(p=[0.56, 0.2, -0.6], e=[0.5, -0.8, -0.6], palm=[0, -1, 0]),
             fr=dict(k=[-0.14, -0.55, -0.14], pitch=50, knee=[0, 0, 1]), fl=dict(k=[0.18, -0.34, -0.3], pitch=60, knee=[0, 0, 1]),
             r=[0.0, -0.68, 0.73], l=[0.4, 0.5, -0.75])
    c['airSpike'] = seq([(0, hang), (5, ride, 'io'), (8, P(ride, R=dict(p=[-0.34, 0.55, -0.15]), hips=[0, 0.84, -0.04]), 'io'), (11, stab, 'acc', 'shout'),
                         (17, P(stab, R=dict(p=[0.12, -0.68, 0.72])), 'out'), (25, P(ride, R=dict(p=[-0.2, -0.2, 0.5]), L=dict(p=[0.62, -0.2, 0.0]), r=[0, 0.5, 0.85]), 'io'),
                         (32, hang, 'io', 'neutral')], 32, 11, 6, limb='weapon', fan=ft((0, 0.1, 1), (24, 1, 1)), **air_o)


def ultimate(c):
    # entry, 14: a gust carries her in low, both fans folded and trailing, then one snaps open across their face
    run = P(G, hips=[0, 0.7, 0.06], hr=[-24, 34, 0], sp=[-6, 14, 0], ch=[-8, 6, 0], hd=[0, 6, 0],
            R=dict(p=[-0.35, -0.5, -0.66], e=[-0.4, 0.4, -1], palm=[0.6, 0, 0.8]), L=dict(p=[0.35, -0.45, -0.7], e=[0.4, 0.4, -1], palm=[-0.6, 0, 0.8]),
            fr=dict(p=[-0.08, 0.02, 0.6], pitch=0), fl=dict(p=[0.1, 0.2, -0.5], pitch=60, yaw=20), r=[-0.25, -0.1, -1], l=[0.25, -0.1, -1])
    fly = P(run, hips=[0, 0.74, 0.1], fr=dict(p=[-0.08, 0.16, 0.2], pitch=40), fl=dict(p=[0.1, 0.06, 0.2], pitch=10),
            R=dict(p=[-0.66, -0.05, -0.3], e=[-0.5, -1, -0.3]), r=[-0.8, 0.2, -0.55])
    snap = P(run, hips=[0, 0.8, 0.16], hr=[28, 10, 0], sp=[10, 8, 0], ch=[16, 4, 0], hd=[0, 8, 0],
             R=dict(p=[0.14, 0.14, 0.98], e=[-1, -0.3, 0], palm=[0, -1, 0]), L=dict(p=[0.7, -0.2, -0.5], e=[0.6, -0.5, -0.7]),
             fr=dict(p=[-0.08, 0, 0.64], pitch=0), fl=dict(p=[0.14, 0, -0.34], pitch=48, yaw=24), r=[0.1, 0.4, 0.9], l=[0.7, 0.1, -0.7])
    c['ultIn'] = seq([(0, G), (4, run, 'io'), (9, fly, 'io'), (14, snap, 'acc', 'shout')], 14, 14, 0, limb='weapon',
                     fan=ft((0, 0.08, 0.08), (12, 1, 0.08)), look=0.3, fade=0.04)

    # the dance, 70: four turns, four cuts, each one higher than the last as the wind takes them up (14 28 42 56)
    def turn(spin, h, rp, rd, lp, ld, lift=0.0, **kw):
        base = P(G, hips=[0, h, 0.02], hr=[0, 2, 0], sp=[0, 0, 0], ch=[0, -2, 0], hd=[0, 0, 0], spin=[0, spin, 0],
                 R=dict(p=rp, e=[-1, -0.5, -0.2], palm=[0, -1, 0]), L=dict(p=lp, e=[1, -0.5, -0.2], palm=[0, -1, 0]),
                 fr=dict(p=[-0.08, lift, 0.2], pitch=34, yaw=-6), fl=dict(p=[0.1, lift * 1.6 + 0.04, -0.14], pitch=44, yaw=40), r=rd, l=ld)
        return P(base, **kw)
    spin_ = [(0, 0), (4, 0), (12, 352), (18, 372), (25.5, 712), (31, 734), (39.5, 1072), (45, 1094), (53.5, 1432), (60, 1452), (70, 1470)]
    keys = [(0, snap),
            # 1: a level cut from the right hand, all the way round
            (6, turn(120, 0.82, [-0.72, 0.05, 0.1], [-0.95, 0.1, 0.2], [0.45, -0.3, 0.4], [0.5, 0.5, 0.7]), 'io'),
            (14, turn(305, 0.8, [0.1, 0.05, 0.98], [0.1, 0.05, 1], [0.66, -0.25, -0.35], [0.8, 0.0, -0.6], hr=[20, 8, 0], fr=dict(p=[-0.08, 0, 0.5], pitch=0)), 'lin', 'shout'),
            (18, turn(440, 0.8, [0.55, -0.05, 0.6], [0.95, 0.1, 0.3], [0.7, -0.2, -0.2], [0.9, 0.2, -0.4]), 'lin'),
            # 2: the left fan rises diagonally
            (21, turn(560, 0.72, [-0.62, -0.1, 0.0], [-0.9, 0.2, 0.0], [0.45, -0.66, 0.4], [0.3, -0.4, 0.87], sp=[0, 12, 0]), 'lin'),
            (25, turn(680, 0.88, [-0.7, -0.35, -0.2], [-0.8, -0.1, -0.6], [-0.05, 0.42, 0.85], [-0.1, 0.75, 0.65], ch=[0, -10, 0]), 'lin', 'shout'),
            (30, turn(740, 0.95, [-0.55, -0.1, 0.4], [-0.8, 0.3, 0.5], [0.2, 0.8, 0.42], [0.2, 0.98, 0.0], lift=0.05), 'lin'),
            # 3: she leaves the ground, right fan high
            (35, turn(900, 0.74, [-0.3, -0.55, 0.3], [-0.3, -0.4, 0.87], [0.55, -0.3, 0.1], [0.7, 0.4, 0.6], sp=[0, 14, 0]), 'lin'),
            (39, turn(1040, 1.45, [0.02, 0.6, 0.72], [0.0, 0.85, 0.5], [0.7, -0.1, -0.2], [0.9, 0.3, -0.3], lift=0.6, ch=[0, -12, 0], hd=[0, -18, 0]), 'out', 'shout'),
            (45, turn(1130, 1.55, [-0.6, 0.5, 0.2], [-0.7, 0.7, 0.0], [0.6, 0.1, 0.2], [0.9, 0.3, 0.3], lift=0.7), 'lin'),
            # 4: both fans up through them
            (49, turn(1290, 1.2, [-0.38, -0.66, 0.15], [-0.4, -0.3, 0.87], [0.38, -0.66, 0.15], [0.4, -0.3, 0.87], lift=0.34, sp=[0, 16, 0], hd=[0, 8, 0]), 'io'),
            (53, turn(1420, 1.78, [-0.18, 0.82, 0.55], [-0.15, 0.9, 0.4], [0.18, 0.82, 0.55], [0.15, 0.9, 0.4], lift=0.9, ch=[0, -14, 0], hd=[0, -28, 0], fr=dict(pitch=62)), 'out', 'shout'),
            (59, turn(1450, 1.6, [-0.45, 0.82, 0.25], [-0.4, 0.9, 0.0], [0.45, 0.82, 0.25], [0.4, 0.9, 0.0], lift=0.72, ch=[0, -12, 0], hd=[0, -24, 0]), 'io', 'shout'),
            (70, turn(1470, 0.84, [-0.72, -0.15, 0.1], [-0.9, 0.2, 0.3], [0.72, -0.15, 0.1], [0.9, 0.2, 0.3], sp=[0, 6, 0], hd=[0, -10, 0]), 'io')]
    c['ult1'] = seq(keys, 70, 14, 4, turn=spin_, limb='weapon', plant=False, look=0.2, fade=0.04)

    # up the wind, 52: three running steps on nothing, then both fans from above, and again on the way back (16, 34)
    def air_(h=0.95, **kw):
        base = P(G, hips=[0, h, 0], hr=[0, 10, 0], sp=[0, 8, 0], ch=[0, 4, 0], hd=[0, 16, 0],
                 fr=dict(k=[-0.08, -0.6, 0.4], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.72, -0.34], pitch=55, knee=[0, 0, 1]),
                 R=dict(p=[-0.5, -0.3, -0.4], e=[-0.6, -0.3, -1], palm=[0, -1, 0]), L=dict(p=[0.5, -0.3, -0.4], e=[0.6, -0.3, -1], palm=[0, -1, 0]), r=[-0.5, 0.0, -0.87], l=[0.5, 0.0, -0.87])
        return P(base, **kw)
    stepA = air_(fr=dict(k=[-0.08, -0.42, 0.55]), fl=dict(k=[0.1, -0.86, -0.28]), R=dict(p=[-0.5, -0.45, -0.3]), L=dict(p=[0.45, -0.1, 0.35]), l=[0.5, 0.4, 0.75])
    stepB = air_(fl=dict(k=[0.08, -0.42, 0.55], pitch=20), fr=dict(k=[-0.1, -0.86, -0.28], pitch=55), L=dict(p=[0.5, -0.45, -0.3]), R=dict(p=[-0.45, -0.1, 0.35]), r=[-0.5, 0.4, 0.75])
    over = air_(1.0, hr=[0, -10, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, 8, 0],
                R=dict(p=[-0.35, 0.82, -0.05], e=[-1, 0, -0.2], palm=[0, 0, 1]), L=dict(p=[0.35, 0.82, -0.05], e=[1, 0, -0.2], palm=[0, 0, 1]), r=[-0.25, 0.7, -0.67], l=[0.25, 0.7, -0.67],
                fr=dict(k=[-0.1, -0.5, -0.1]), fl=dict(k=[0.12, -0.44, -0.3]))
    chop2 = air_(0.98, hr=[0, 34, 0], sp=[0, 20, 0], ch=[0, 14, 0], hd=[0, 30, 0],
                 R=dict(p=[-0.1, -0.5, 0.85], e=[-1, 0, 0], palm=[1, 0, 0]), L=dict(p=[0.1, -0.5, 0.85], e=[1, 0, 0], palm=[-1, 0, 0]), r=[-0.12, -0.6, 0.8], l=[0.12, -0.6, 0.8],
                 fr=dict(k=[-0.1, -0.56, -0.4], pitch=55), fl=dict(k=[0.14, -0.4, -0.52], pitch=65))
    trail = air_(0.98, hr=[0, 20, 0], R=dict(p=[-0.6, -0.55, -0.2], e=[-0.5, -0.2, -1]), L=dict(p=[0.6, -0.55, -0.2], e=[0.5, -0.2, -1]), r=[-0.5, -0.5, -0.7], l=[0.5, -0.5, -0.7])
    vee = air_(1.0, hr=[0, -6, 0], sp=[0, -4, 0], ch=[0, -8, 0],
               R=dict(p=[0.0, 0.34, 0.6], e=[-1, -0.2, 0], palm=[0, 0, 1]), L=dict(p=[0.3, 0.72, 0.25], e=[1, -0.2, 0], palm=[0, 0, 1]), r=[0.3, 0.9, 0.2], l=[0.3, 0.9, 0.2],
               fr=dict(k=[-0.1, -0.45, 0.2]), fl=dict(k=[0.12, -0.5, -0.3]))
    part = air_(0.96, hr=[0, 30, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 30, 0],
                R=dict(p=[-0.66, -0.55, 0.45], e=[-0.6, 0.2, -0.8], palm=[0, -1, 0]), L=dict(p=[0.66, -0.55, 0.45], e=[0.6, 0.2, -0.8], palm=[0, -1, 0]), r=[-0.75, -0.5, 0.45], l=[0.75, -0.5, 0.45],
                fr=dict(k=[-0.1, -0.5, -0.4], pitch=55), fl=dict(k=[0.14, -0.55, -0.34], pitch=60))
    fallp = air_(0.95, hr=[0, 2, 0], sp=[0, 0, 0], ch=[0, -4, 0], hd=[0, 16, 0],
                 R=dict(p=[-0.82, 0.12, 0.05], e=[-0.2, -1, -0.2]), L=dict(p=[0.82, 0.12, 0.05], e=[0.2, -1, -0.2]), r=[-0.85, 0.5, 0.15], l=[0.85, 0.5, 0.15],
                 fr=dict(k=[-0.08, -0.7, 0.22]), fl=dict(k=[0.1, -0.64, -0.22]))
    c['ult2'] = seq([(0, stepA), (4, stepB, 'io'), (8, stepA, 'io'), (11.5, over, 'io', 'shout'), (16, chop2, 'acc', 'shout'), (20, P(chop2, R=dict(p=[-0.1, -0.65, 0.74]), L=dict(p=[0.1, -0.65, 0.74])), 'out'),
                     (24, trail, 'io'), (27, vee, 'io'), (31, part, 'acc', 'shout'), (36, P(part, R=dict(p=[-0.74, -0.5, 0.3]), L=dict(p=[0.74, -0.5, 0.3])), 'out'),
                     (44, fallp, 'io'), (52, P(fallp, hips=[0, 0.93, 0]), 'io')], 52, 16, 4, limb='weapon', plant=False, look=0.2, fade=0.04)

    # the clap, 42: she lands, opens to the whole sky, and shuts both fans in front of her (26)
    drift = P(G, hips=[0, 0.86, 0], hr=[0, 6, 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[0, -8, 0],
              R=dict(p=[-0.8, 0.0, 0.1], e=[-0.3, -1, -0.3], palm=[0, -1, 0]), L=dict(p=[0.8, 0.0, 0.1], e=[0.3, -1, -0.3], palm=[0, -1, 0]), r=[-0.85, 0.45, 0.2], l=[0.85, 0.45, 0.2],
              fr=dict(p=[-0.16, 0, 0.26], yaw=-14, pitch=10), fl=dict(p=[0.18, 0, -0.16], yaw=40, pitch=10))
    crouch_ = P(drift, hips=[0, 0.64, 0], hr=[0, 16, 0], sp=[0, 12, 0], hd=[0, -6, 0], R=dict(p=[-0.72, -0.45, 0.0]), L=dict(p=[0.72, -0.45, 0.0]), r=[-0.8, 0.1, -0.4], l=[0.8, 0.1, -0.4])
    wide = P(drift, hips=[0, 0.93, -0.04], hr=[0, -6, 0], sp=[0, -10, 0], ch=[0, -14, 0], hd=[0, -14, 0],
             R=dict(p=[-0.94, 0.24, -0.14], e=[0, -1, -0.3], palm=[0, 0, 1]), L=dict(p=[0.94, 0.24, -0.14], e=[0, -1, -0.3], palm=[0, 0, 1]), r=[-0.7, 0.7, -0.15], l=[0.7, 0.7, -0.15],
             fr=dict(pitch=30), fl=dict(pitch=30))
    clap = P(drift, hips=[0, 0.74, 0.08], hr=[0, 14, 0], sp=[0, 12, 0], ch=[0, 12, 0], hd=[0, 16, 0],
             R=dict(p=[0.3, -0.12, 0.86], e=[-1, -0.6, -0.1], palm=[1, 0, 0], c=[0.85, 0.9]), L=dict(p=[-0.3, -0.12, 0.86], e=[1, -0.6, -0.1], palm=[-1, 0, 0], c=[0.85, 0.9]),
             r=[0.02, 0.75, 0.66], l=[-0.02, 0.75, 0.66], fr=dict(pitch=0), fl=dict(pitch=36))
    c['ult3'] = seq([(0, fallp), (8, drift, 'io'), (13, crouch_, 'io'), (21, wide, 'io', 'shout'), (23, P(wide, R=dict(p=[-0.92, 0.3, -0.2]), L=dict(p=[0.92, 0.3, -0.2])), 'io'),
                     (26, clap, 'acc', 'shout'), (31, P(clap, hips=[0, 0.72, 0.085], hd=[0, 22, 0]), 'out', 'closed'), (42, P(clap, hips=[0, 0.76, 0.07], hd=[0, 18, 0]), 'io', 'closed')],
                    42, 26, 4, limb='weapon', join=True, look=0.2, fade=0.04, fan=ft((0, 1, 1), (26, 0.05, 0.05)))

    # end, 46: she turns aside, and one fan opens before the face; only the eyes stay on them
    start = c['ult3']['keys'][-1][1]
    turn_ = P(start, hips=[0.0, 0.84, 0], hr=[-20, 2, 0], sp=[-6, 0, 0], ch=[-8, -2, 0], hd=[0, 4, 0],
              R=dict(p=[-0.3, -0.35, 0.55], e=[-1, -0.7, -0.2], palm=[0.3, 0, -1]), L=dict(p=[0.5, -0.45, -0.1], e=[0.8, -0.5, -0.6], palm=[0, -1, 0]), r=[0.3, 0.6, 0.75], l=[0.6, -0.4, -0.7])
    veil = P(turn_, hips=[-0.05, 0.9, -0.03], hr=[-44, -4, 8], sp=[-10, -6, -6], ch=[-10, -6, -4], hd=[-6, 4, -10],
             R=dict(p=[0.34, 0.1, 0.62], e=[-1, -0.85, 0], palm=[0.2, 0, -1], c=[0.7, 0.8]), L=dict(p=[0.62, -0.56, -0.18], e=[1, -0.2, -0.6]),
             fr=dict(p=[-0.02, 0, 0.3], pitch=6), fl=dict(p=[0.1, 0.05, -0.06], pitch=40, yaw=50), r=[0.75, 0.62, 0.2], l=[0.6, -0.55, -0.55])
    c['ultEnd'] = seq([(0, start), (10, turn_, 'io'), (20, veil, 'out', 'smirk'), (32, P(veil, hips=[-0.045, 0.895, -0.028], hd=[0, 8, -12]), 'io', 'smirk'),
                       (46, P(veil, hips=[-0.055, 0.905, -0.032], hd=[-10, 2, -8]), 'io', 'smirk')], 46, look=0.6, fade=0.06, expr='closed',
                      fan=ft((0, 0.05, 0.05), (19, 1, 0.05)))


def from_shared(c):
    """Own versions of what was shared: every one of them a dancer's move."""
    def arms(r, l, rd, ld):
        return dict(R=dict(p=r), L=dict(p=l), W=dict(d=rd), WL=dict(d=ld))
    out_ = dict(palm=[0, -1, 0])
    spread = P(G, hr=[0, 0, 0], sp=[0, -4, 0], ch=[0, -8, 0], hd=[0, -8, 0], R=dict(p=[-0.86, 0.14, 0.1], e=[0, -1, -0.3], palm=[0, 0, 1]),
               L=dict(p=[0.86, 0.14, 0.1], e=[0, -1, -0.3], palm=[0, 0, 1]), r=[-0.7, 0.7, 0.1], l=[0.7, 0.7, 0.1], fr=dict(p=[-0.14, 0, 0.3], yaw=-12, pitch=20), fl=dict(p=[0.16, 0, -0.16], yaw=42, pitch=20))
    vee = P(spread, hips=[0, 0.95, 0], ch=[0, -14, 0], hd=[0, -20, 0], R=dict(p=[-0.6, 0.72, 0.15]), L=dict(p=[0.6, 0.72, 0.15]), r=[-0.45, 0.9, 0.05], l=[0.45, 0.9, 0.05], fr=dict(pitch=45), fl=dict(pitch=45))
    sink = P(G, hips=[0, 0.64, -0.02], hr=[-20, 14, 0], sp=[0, 14, 0], ch=[0, 10, 0], hd=[0, 10, 0], R=dict(p=[-0.5, -0.66, 0.3], e=[-1, -0.2, -0.6]), L=dict(p=[0.5, -0.66, 0.25], e=[1, -0.2, -0.6]),
             r=[-0.6, -0.2, 0.77], l=[0.6, -0.2, 0.77], fr=dict(p=[-0.16, 0, 0.34], pitch=10), fl=dict(p=[0.18, 0, -0.18], pitch=16))
    fr_ = P(G, hips=[0, 0.8, 0.16], hr=[10, 10, 0], sp=[4, 8, 0], ch=[6, 4, 0], hd=[0, 8, 0], fr=dict(p=[-0.08, 0, 0.64], pitch=0), fl=dict(p=[0.14, 0, -0.3], pitch=44, yaw=36))

    # Fan Return: both fans beat across in front like a gate, the upper one leading, the lower one answering
    coil = P(G, hips=[0, 0.82, -0.05], hr=[34, 6, 0], ch=[16, 2, 0], R=dict(p=[0.3, -0.05, 0.6], e=[-1, -0.9, 0]), L=dict(p=[0.62, -0.3, 0.15], e=[1, -0.4, -0.6]), r=[0.7, 0.7, 0.15], l=[0.8, 0.0, 0.6])
    beat = P(G, hips=[0, 0.8, 0.1], hr=[-30, 8, 0], sp=[-8, 4, 0], ch=[-12, 2, 0], hd=[0, 8, 0], R=dict(p=[-0.3, 0.08, 0.9], e=[-1, -0.6, 0], **out_), L=dict(p=[-0.05, -0.3, 0.82], e=[1, -0.7, 0], **out_),
             r=[-0.35, 0.9, 0.3], l=[0.25, -0.5, 0.83], fr=dict(p=[-0.08, 0, 0.5], pitch=6))
    c['sig1'] = seq([(0, G), (4, coil, 'io'), (8, beat, 'acc', 'shout'), (12, P(beat, R=dict(p=[-0.6, 0.1, 0.62]), r=[-0.75, 0.6, 0.3], L=dict(p=[-0.1, -0.32, 0.8])), 'out'),
                     (24, P(beat, hips=[0, 0.81, 0.08], R=dict(p=[-0.55, 0.06, 0.6]), L=dict(p=[0.05, -0.3, 0.72])), 'io'), (45, G, 'io', 'neutral')], 45, look=0.6, fade=0.05)

    # drive: up on the toes with both fans high, then down, the fans cutting a wide ring at the knees
    up = P(vee, hips=[0, 0.97, -0.02], fr=dict(p=[-0.1, 0.1, 0.34], pitch=30))
    ring = P(sink, hips=[0, 0.55, 0.05], hr=[0, 26, 0], R=dict(p=[-0.78, -0.55, 0.3], **out_), L=dict(p=[0.78, -0.55, 0.3], **out_), r=[-0.9, -0.15, 0.4], l=[0.9, -0.15, 0.4], fr=dict(p=[-0.26, 0, 0.44], pitch=0), fl=dict(p=[0.28, 0, -0.24], pitch=20))
    c['sig2'] = seq([(0, G), (6, sink, 'io'), (13, up, 'io'), (18, ring, 'acc', 'shout'), (21, P(ring, hips=[0, 0.53, 0.055]), 'out'), (29, ring, 'io'), (44, G, 'io', 'neutral')], 44, 18, 4, limb='handR')

    # the tornado: both fans wound at the far hip, then thrown forward, one above the other like the mouth of the wind
    wound = P(G, hips=[0, 0.72, -0.1], hr=[38, 14, 0], sp=[12, 8, 0], ch=[14, 4, 0], hd=[0, 12, 0], R=dict(p=[0.42, -0.6, 0.34], e=[-0.6, -1, 0], palm=[0, 1, 0]), L=dict(p=[0.42, -0.5, -0.3], e=[1, -0.3, -0.6]),
              r=[0.85, -0.1, -0.5], l=[0.4, -0.3, -0.87])
    mouth = P(fr_, hr=[-24, 8, 0], sp=[-8, 2, 0], ch=[-10, -4, 0], R=dict(p=[0.06, 0.16, 0.94], e=[-1, -0.5, 0], palm=[0, 0.4, 1]), L=dict(p=[-0.22, -0.34, 0.86], e=[1, -0.5, 0], palm=[0, -0.4, 1]),
              r=[-0.25, 0.95, 0.2], l=[0.25, -0.85, 0.45])
    c['fireball'] = seq([(0, G), (9, wound, 'io'), (13, P(wound, hips=[0, 0.69, -0.12]), 'io'), (18, mouth, 'acc', 'shout'), (24, P(mouth, R=dict(p=[-0.12, 0.36, 0.82]), L=dict(p=[-0.3, -0.2, 0.86]), r=[-0.55, 0.83, 0]), 'out'),
                         (33, P(fr_, R=dict(p=[-0.3, -0.1, 0.72]), L=dict(p=[0.1, -0.35, 0.6])), 'io'), (46, G, 'io', 'neutral')], 46, 18, 6, limb='handR')

    # beam: two slow circles at the hip, then a wheel of wind held out with both arms
    base = P(G, hips=[0, 0.74, -0.08], hr=[30, 8, 0], sp=[8, 6, 0], ch=[10, 4, 0], hd=[0, 10, 0], fr=dict(p=[-0.1, 0, 0.44], yaw=-8, pitch=0), fl=dict(p=[0.22, 0, -0.28], yaw=44, pitch=8))

    def gather(t):
        w = TAU * t
        return P(base, hips=[0, 0.74 + 0.012 * sin(w), -0.08], ch=[10 + 3 * sin(w), 4 - 3 * cos(w), 0],
                 R=dict(p=[0.14 + 0.1 * cos(w), -0.45 + 0.08 * sin(w), 0.5], e=[-1, -0.4, -0.6], palm=[0, -1, 0]),
                 L=dict(p=[-0.3 - 0.08 * cos(w), -0.7 - 0.06 * sin(w), 0.4], e=[1, -0.5, 0.4], palm=[0, 1, 0]),
                 r=[0.6 * cos(w) - 0.2, 0.3, 0.6 * sin(w) + 0.5], l=[-0.6 * cos(w) - 0.2, -0.3, -0.6 * sin(w) + 0.5])
    c['beamCharge'] = clip(cyc=gather, dur=1.0, loop=True, fade=0.2, look=0.4, expr='angry', step=2)
    wheel = P(fr_, hips=[0, 0.77, 0.16], hr=[0, 14, 0], sp=[0, 10, 0], ch=[0, 6, 0], hd=[0, 8, 0], R=dict(p=[0.14, 0.04, 0.95], e=[-1, -0.3, 0], palm=[0, 0, 1]), L=dict(p=[-0.14, -0.4, 0.92], e=[1, -0.6, 0], palm=[0, 0, 1]),
              r=[-0.2, 0.96, 0.18], l=[0.2, -0.96, 0.18])
    kick = P(wheel, hips=[0, 0.77, 0.08], ch=[0, -2, 0], R=dict(p=[0.14, 0.08, 0.86]), L=dict(p=[-0.14, -0.38, 0.84]))
    c['beamFire'] = seq([(0, P(base)), (4, mix(base, wheel, -0.06), 'io'), (7, wheel, 'acc', 'shout'), (11, kick, 'out'), (20, wheel, 'io'), (30, P(kick, r=[-0.5, 0.84, 0.18], l=[0.5, -0.84, 0.18]), 'io'),
                         (44, wheel, 'io'), (56, P(kick, r=[0.1, 0.98, 0.18], l=[-0.1, -0.98, 0.18]), 'io'), (70, wheel, 'io'), (85, kick, 'lin', 'shout'),
                         (95, P(spread, hips=[0, 0.78, 0], R=dict(p=[-0.7, -0.45, 0.35]), L=dict(p=[0.7, -0.45, 0.35])), 'out'), (110, G, 'io', 'neutral')], 110, 7, 78, limb='handR', fade=0.07, look=0.2)

    # before the ultimate (36): a breath down, the fans drawing a ring, and up with one fan to the sky
    crown = P(G, hips=[0, 0.93, -0.02], hr=[-30, -4, 4], sp=[-8, -6, 0], ch=[-10, -10, 0], hd=[-4, -8, -6], R=dict(p=[-0.28, 0.82, 0.3], e=[-1, -0.3, 0], palm=[0.4, 0, 1]), L=dict(p=[0.72, -0.2, -0.2], e=[1, -0.8, -0.3], palm=[0, -1, 0]),
              r=[0.45, 0.88, 0.15], l=[0.75, -0.25, -0.6], fr=dict(p=[-0.04, 0, 0.3], pitch=36), fl=dict(p=[0.1, 0.06, -0.06], pitch=50))
    c['ultCharge'] = seq([(0, G), (9, sink, 'io'), (17, P(spread, hips=[0, 0.8, 0]), 'io', 'shout'), (25, crown, 'out', 'shout'), (36, P(crown, hips=[0, 0.945, -0.022], ch=[-10, -12, 0]), 'io', 'smirk')], 36, look=0.3, fade=0.1)

    # the fall on them: hang open, fold, drive both fans down into a low landing
    hang = P(G, hips=[0, 1.02, -0.06], hr=[0, -20, 0], sp=[0, -14, 0], ch=[0, -16, 0], hd=[0, 16, 0], R=dict(p=[-0.6, 0.66, -0.3], e=[-0.6, -1, -0.2], palm=[0, 0, 1]), L=dict(p=[0.6, 0.66, -0.3], e=[0.6, -1, -0.2], palm=[0, 0, 1]),
             r=[-0.5, 0.75, -0.43], l=[0.5, 0.75, -0.43], fr=dict(k=[-0.12, -0.45, 0.4], pitch=30), fl=dict(k=[0.14, -0.42, -0.55], pitch=55))
    pin = P(sink, hips=[0, 0.5, 0.14], hr=[0, 34, 0], sp=[0, 20, 0], ch=[0, 10, 0], hd=[0, 4, 0], R=dict(p=[-0.12, -0.72, 0.66], e=[-1, -0.3, -0.4], palm=[0.7, 0.3, -0.3]), L=dict(p=[0.62, -0.12, -0.66], e=[1, -0.4, -0.4], palm=[0, -1, 0]),
            r=[-0.12, -0.45, 0.88], l=[0.6, 0.35, -0.72], fr=dict(p=[-0.22, 0, 0.56], pitch=0), fl=dict(p=[0.24, 0, -0.4], pitch=62, yaw=30))
    c['ultSlam'] = seq([(0, P(hang, hips=[0, 0.95, 0])), (13, hang, 'out'), (21, P(hang, ch=[0, -20, 0]), 'io', 'shout'), (25, pin, 'acc', 'shout'), (29, P(pin, hips=[0, 0.47, 0.15]), 'out'), (43, pin, 'io'),
                        (64, P(G, hips=[0, 0.84, 0.03]), 'io'), (79, G, 'io', 'neutral')], 79, 25, 18, limb='handR', plant=False, look=0.3, fan=ft((0, 1, 1), (22, 0.1, 1), (58, 1, 1)))

    # finisher: a wind-up away, one step, the far fan cuts level and the near one follows it over
    away = P(G, hips=[0.02, 0.72, -0.12], hr=[50, 10, 0], sp=[14, 4, 0], ch=[20, 0, 0], L=dict(p=[0.7, 0.05, -0.4], e=[0.4, -1, -0.3], **out_), R=dict(p=[0.1, -0.2, 0.62], e=[-1, -0.7, -0.2]), r=[0.5, 0.75, 0.45], l=[0.55, 0.3, -0.78])
    cut_ = P(fr_, hips=[0, 0.76, 0.3], hr=[-48, 12, 0], sp=[-16, 8, 0], ch=[-20, 4, 0], L=dict(p=[-0.22, 0.04, 1.0], e=[1, -0.4, 0], **out_), R=dict(p=[-0.7, -0.3, -0.45], e=[-0.5, -0.4, -1], **out_),
             r=[-0.65, 0.2, -0.73], l=[-0.1, 0.05, 1], fr=dict(p=[-0.08, 0, 0.82]))
    c['finisher'] = seq([(0, G), (12, away, 'io'), (16, P(away, hips=[0.02, 0.7, -0.14]), 'io'), (20, cut_, 'acc', 'shout'), (25, P(cut_, hr=[-58, 12, 0], L=dict(p=[-0.52, 0.0, 0.7]), l=[-0.8, 0.05, 0.6]), 'out'),
                         (31, P(cut_, hr=[-60, 10, 0], L=dict(p=[-0.56, -0.08, 0.62]), R=dict(p=[-0.55, 0.3, 0.2]), r=[-0.5, 0.85, 0.15], l=[-0.85, 0.0, 0.5]), 'io'),
                         (46, P(G, hips=[0, 0.82, 0.1], R=dict(p=[0.0, -0.2, 0.7]), L=dict(p=[0.3, -0.2, 0.5])), 'io'), (61, G, 'io', 'neutral')], 61, 20, 11, limb='handL')

    # flurry: the fans answer each other, high, level, low, each arm on its own side of the body
    stand = P(G, hips=[0, 0.8, 0.14], hr=[0, 12, 0], sp=[0, 8, 0], ch=[0, 6, 0], hd=[0, 8, 0], fr=dict(p=[-0.14, 0, 0.54], pitch=0), fl=dict(p=[0.18, 0, -0.24], pitch=34, yaw=36))
    rest_r = dict(R=dict(p=[-0.55, 0.15, 0.35], e=[-1, -0.6, -0.3], palm=[0, -1, 0]), W=dict(d=[-0.6, 0.75, 0.3]))
    rest_l = dict(L=dict(p=[0.55, -0.25, 0.35], e=[1, -0.6, -0.3], palm=[0, -1, 0]), WL=dict(d=[0.6, 0.55, 0.55]))

    def cutR(h): return dict(R=dict(p=[-0.02, h, 0.97], e=[-1, -0.4, 0]), W=dict(d=[0.3, 0.1 + h, 0.95]))
    def cutL(h): return dict(L=dict(p=[0.02, h - 0.16, 0.95], e=[1, -0.4, 0]), WL=dict(d=[-0.3, 0.1 + h, 0.95]))

    hs = [0.22, -0.12, 0.02]

    def flurry(t):
        u = t / 0.26
        n = int(u + 1e-6) % 6
        f = u - int(u + 1e-6)
        k = sm(f / 0.22) if f < 0.22 else 1.0 if f < 0.4 else 1.0 - sm((f - 0.4) / 0.55)
        right = n % 2 == 0
        a = pose(stand, rest_r, rest_l)
        b = pose(a, cutR(hs[n % 3]) if right else cutL(hs[n % 3]), hr=[22 if right else -26, 12, 0], ch=[10 if right else -12, 6, 0])
        return mix(a, b, k)
    c['flurry'] = clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.5, expr='shout', limb='handR', step=1)

    # throw (grab on 5, they fly on 25): she takes their weight, turns under it once, and sends it on with both fans
    grab = P(fr_, hips=[0, 0.78, 0.2], R=dict(p=[0.2, -0.1, 0.98], e=[-1, -0.6, 0], palm=[1, 0, 0]), L=dict(p=[-0.2, -0.22, 0.95], e=[1, -0.6, 0], palm=[-1, 0, 0]), r=[0.5, 0.6, 0.62], l=[-0.5, -0.2, 0.84], fr=dict(p=[-0.08, 0, 0.7]))
    take = P(G, hips=[0, 0.74, 0.04], hr=[0, 12, 0], sp=[0, 8, 0], R=dict(p=[0.14, -0.4, 0.55], e=[-1, -0.6, -0.3], palm=[0, 1, 0]), L=dict(p=[-0.14, -0.55, 0.55], e=[1, -0.6, -0.3], palm=[0, 1, 0]),
             r=[0.55, 0.3, 0.78], l=[-0.55, -0.1, 0.83], fr=dict(p=[-0.06, 0, 0.26], pitch=44), fl=dict(p=[0.1, 0.06, -0.08], pitch=50))
    fling = P(fr_, hips=[0, 0.86, 0.22], hr=[0, 6, 0], ch=[0, -6, 0], R=dict(p=[-0.3, 0.16, 0.92], e=[-1, -0.5, 0], palm=[0, 0, 1]), L=dict(p=[0.3, 0.02, 0.92], e=[1, -0.5, 0], palm=[0, 0, 1]), r=[-0.45, 0.8, 0.4], l=[0.45, 0.8, 0.4])
    c['throw'] = seq([(0, G), (5, grab, 'acc', 'angry'), (8, take, 'io'), (15, P(take, hips=[0, 0.8, 0.02]), 'lin'), (22, P(take, hips=[0, 0.7, 0.0], sp=[0, 14, 0]), 'io'),
                      (25, fling, 'acc', 'shout'), (28, P(fling, R=dict(p=[-0.55, 0.3, 0.75]), L=dict(p=[0.55, 0.18, 0.75])), 'out'), (37, G, 'io', 'neutral')], 37, 5, 2, limb='handR',
                     plant=False, look=0.2, fade=0.05, fan=ft((0, 0.08, 0.08), (24, 1, 1)), turn=[(0, 0), (7, -20), (22, 360), (37, 360)])

    # getting up: the legs wheel, she spins off her back onto her feet and stands up inside the turn
    lying = pose(list(shared('seiran', 'getup')['keys'][0][1]))
    lying = P(lying, **arms([-0.82, -0.12, -0.2], [0.72, -0.13, 0.35], [-0.9, 0.3, -0.3], [0.9, 0.3, 0.3]))
    wheel_ = P(lying, hips=[0, 0.22, -0.1], hr=[0, -68, 0], sp=[0, 12, 0], ch=[0, 10, 0], hd=[0, -34, 0], fr=dict(k=[-0.56, 0.5, 0.45], knee=[-0.3, 0.4, 1]), fl=dict(k=[0.56, 0.34, 0.5], knee=[0.3, 0.4, 1]))
    perch = P(G, hips=[0, 0.5, -0.04], hr=[0, 22, 0], sp=[0, 14, 0], ch=[0, 4, 0], hd=[0, -6, 0], R=dict(p=[-0.86, -0.05, 0.1], e=[0, -1, -0.3], **out_), L=dict(p=[0.86, -0.05, 0.1], e=[0, -1, -0.3], **out_),
              r=[-0.85, 0.5, 0.15], l=[0.85, 0.5, 0.15], fr=dict(p=[-0.22, 0, 0.14], pitch=40), fl=dict(p=[0.22, 0, -0.14], pitch=40))
    c['getup'] = seq([(0, lying, 'io', 'hurt'), (5, wheel_, 'io', 'hurt'), (10, perch, 'io'), (15, P(spread, hips=[0, 0.93, 0]), 'out', 'shout'), (22, P(spread, hips=[0, 0.9, 0]), 'io'),
                      (34, P(G, hips=[0, 0.86, 0]), 'io'), (57, G, 'io', 'neutral')], 57, plant=False, look=0.2, fade=0.06, turn=[(0, 0), (5, 110), (10, 250), (16, 360), (57, 360)])

    c['powerup'] = seq([(0, G), (10, sink, 'io'), (18, vee, 'acc', 'shout'), (24, P(vee, hips=[0, 0.96, 0]), 'out', 'shout'), (38, spread, 'io', 'shout'), (57, G, 'io', 'angry')], 57, look=0.2, fade=0.07, then='idle')

    # entrance: fans shut and crossed low; a turn; one opens, then the other; the last look from behind a fan
    shut = P(G, hips=[0, 0.91, -0.02], hr=[-30, 4, 0], sp=[0, 6, 0], ch=[0, 8, 0], hd=[0, 24, 0], R=dict(p=[0.1, -0.72, 0.42], e=[-1, -0.3, -0.4], palm=[1, 0, 0]), L=dict(p=[-0.1, -0.84, 0.34], e=[1, -0.3, -0.4], palm=[-1, 0, 0]),
             r=[0.55, -0.6, 0.58], l=[-0.55, -0.6, 0.58], fr=dict(p=[-0.02, 0, 0.24], pitch=0), fl=dict(p=[0.12, 0, -0.04], pitch=0))
    one = P(G, hips=[0, 0.9, 0], hr=[-18, 0, 4], R=dict(p=[-0.7, 0.3, 0.35], **out_), L=dict(p=[0.4, -0.6, 0.0]), r=[-0.55, 0.82, 0.15], l=[0.5, -0.6, -0.6])
    veil = P(G, hips=[-0.05, 0.9, -0.03], hr=[-44, -4, 8], sp=[-10, -6, -6], ch=[-10, -6, -4], hd=[-6, 4, -10], R=dict(p=[0.34, 0.1, 0.62], e=[-1, -0.85, 0], palm=[0.2, 0, -1]), L=dict(p=[0.62, -0.5, -0.18], e=[1, -0.2, -0.6]),
             r=[0.75, 0.62, 0.2], l=[0.7, -0.2, -0.68], fr=dict(p=[-0.02, 0, 0.3], pitch=6), fl=dict(p=[0.1, 0.05, -0.06], pitch=40, yaw=50))
    c['intro'] = seq([(0, shut, 'io', 'closed'), (26, P(shut, hd=[0, 4, 0]), 'io', 'neutral'), (40, sink, 'io'), (62, spread, 'io', 'smirk'), (76, one, 'io', 'smirk'), (92, veil, 'out', 'smirk'),
                      (108, P(veil, hd=[0, 8, -12]), 'io', 'smirk'), (126, G, 'io', 'neutral')], 126, look=0.3, fade=0.14, then='idle', plant=False,
                     turn=[(0, 0), (40, 0), (62, 360), (126, 360)], fan=ft((0, 0.05, 0.05), (58, 0.05, 1), (74, 1, 1)))

    # ---- both at once ----
    c['dualCharge'] = seq([(0, G), (8, P(G, hips=[0, 0.83, 0])), (20, sink, 'io'), (28, P(sink, hips=[0, 0.6, -0.04]), 'io'), (34, spread, 'acc', 'shout'), (40, P(spread, ch=[0, -12, 0]), 'io', 'shout')], 40, look=0.8, fade=0.1)
    push = P(wheel, hips=[0, 0.74, 0.14], hr=[0, 18, 0], sp=[0, 14, 0], fr=dict(p=[-0.14, 0, 0.6]), fl=dict(p=[0.2, 0, -0.42], pitch=34))

    def lock(t):
        w = TAU * t / (130 / 60)
        j = sin(w * 7) * 0.008
        return P(push, hips=[0, 0.74 + 0.02 * sin(2 * w - 0.6) + j, 0.14 + 0.05 * sin(w) + j], hr=[6 * sin(w), 18 + 4 * sin(w - 0.4), 0], ch=[7 * sin(2 * w), 6 + 5 * sin(w - 0.9), 0],
                 R=dict(p=[0.14, 0.04 + 0.03 * sin(w * 7 + 1), 0.93 + 0.04 * sin(w - 1.1)]), L=dict(p=[-0.14, -0.4, 0.9 + 0.04 * sin(w - 1.5)]),
                 r=[-0.2 + 0.4 * sin(w), 0.95, 0.18], l=[0.2 - 0.4 * sin(w), -0.95, 0.18])
    c['dualLock'] = clip(cyc=lock, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.8, step=2)
    c['dualBreak'] = seq([(0, push), (7, P(spread, hips=[0, 0.9, -0.1], sp=[0, -16, 0], ch=[0, -18, 0]), 'acc', 'shout'), (26, P(vee, hips=[0, 0.93, -0.12], sp=[0, -12, 0]), 'out', 'shout'),
                          (50, P(spread, hips=[0, 0.86, -0.06]), 'io', 'angry')], 50, look=0.3, fade=0.08)
    drift = P(spread, hips=[0, 0.95, 0], hr=[8, -16, 4], sp=[0, -10, 0], hd=[0, 14, 0], fr=dict(k=[-0.14, -0.62, 0.34], pitch=20), fl=dict(k=[0.18, -0.82, -0.2], pitch=40))

    def fall(t):
        w = TAU * t / (70 / 60)
        return P(drift, spin=[14 * sin(w - 0.5), 24 * sin(w), 9 * sin(w)], R=dict(p=[-0.82, 0.14 + 0.14 * sin(w), 0.1]), L=dict(p=[0.82, 0.14 + 0.14 * sin(w - 1.9), 0.1]),
                 fr=dict(k=[-0.14, -0.62, 0.34 + 0.08 * sin(w - 1.2)]), fl=dict(k=[0.18, -0.82, -0.2 + 0.08 * sin(w - 3)]), hd=[8 * sin(w - 2), 14, 0])
    c['dualFall'] = clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='hurt', look=0.3, step=2)
    air_ = P(spread, hips=[0, 0.97, 0], fr=dict(p=[-0.14, 0.16, 0.34], pitch=30), fl=dict(p=[0.18, 0.12, -0.24], pitch=40))
    deep = P(sink, hips=[0, 0.5, 0], R=dict(p=[-0.86, -0.3, 0.15]), L=dict(p=[0.86, -0.3, 0.15]), r=[-0.9, 0.2, 0.3], l=[0.9, 0.2, 0.3])
    c['dualLand'] = seq([(0, air_), (8, deep, 'in'), (13, P(deep, hips=[0, 0.47, 0]), 'out'), (24, P(sink, hips=[0, 0.66, 0]), 'io'), (40, G, 'io', 'neutral')], 40, look=0.5, fade=0.06)


# ---- contact: the step that brings the blow onto the body, from 1.6 ticks before the strike to the end of the active part
# (eased in by the clip's own keys and out in the recovery). hips / fr / fl: metres in body space (x her left, y up, z ahead).
def touching(clip_, hips=(0, 0, 0), fr=(0, 0, 0), fl=(0, 0, 0)):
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
    clip_['keys'] = [tuple(k) for k in keys]


def moves():
    c = {}
    from_shared(c)
    normals(c)
    air(c)
    ultimate(c)
    touching(c['sweep'], hips=(0.12, 0.0, 0.13), fr=(0.09, 0.0, 0.05))
    return c
