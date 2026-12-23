# JACKPOT, the goblin streamer: jittery, over-committed, comic timing, long holds after big mistakes.
# Heavy things (chair, keyboard) drag his whole small body along. His head is huge: arms always go round it.
from kit import *

G = stance('jackpot')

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
    if o >= PROPS: return None                   # props: exact
    return 'arms'


GROUP = [_group(o) for o in range(N)]
EASE = dict(io=lambda u: u * u * (3 - 2 * u), lin=lambda u: u, **{'in': lambda u: u * u}, out=lambda u: 1 - (1 - u) ** 2,
            acc=lambda u: u ** 2.6, snap=lambda u: 1 - (1 - u) ** 4, cut=lambda u: 0.0 if u < 1 else 1.0)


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


def W(d, two=0, lpos=0.36): return dict(d=d, two=two, lpos=lpos)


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
def chair(x, y, z, yaw=0, pitch=0, roll=0, s=1.0): return dict(p=[x, y, z], r=[yaw, pitch, roll], s=s)


KB = {'weaponR': 'keyboard'}
CHAIR_H = {'weaponR': 'chair'}
NONE = {'weaponR': ''}

# hands round the big head: well out to the sides
ON_HEAD_R = A([-0.34, 0.66, 0.2], e=[-1, -0.1, 0.3], palm=[1, 0, -0.1], c=[0.25, 0.4], spread=1, flex=10)
ON_HEAD_L = A([0.34, 0.66, 0.2], e=[1, -0.1, 0.3], palm=[-1, 0, -0.1], c=[0.25, 0.4], spread=1, flex=10)


LEAN = pose(G, hips=[0.02, 0.62, 0.02], hr=[-8, 30, 0], sp=[-2, 24, 0], ch=[-4, 18, 0], hd=[0, -12, 0],
            R=A([-0.04, -0.5, 0.78], palm=[0, -1, 0], c=[0.3, 0.5], spread=1), L=A([0.04, -0.5, 0.74], palm=[0, -1, 0], c=[0.3, 0.5], spread=1))


def normals(c):
    # ---- far J J: two keyboard swings. Forehand, then he lets it carry him round and rips it back ----------------------
    c['jab'] = attack(G, S(5, 3, 10), limb='weapon', expr='angry', over=0.08, hold=KB,
        anti=dict(hips=[-0.03, 0.62, -0.14], hr=[-24, 18, 0], sp=[-12, 16, 0], ch=[-20, 8, 0], hd=[6, -6, 0],
                  R=A([-0.66, -0.18, 0.04], e=[-1, -0.5, -0.4], palm=[0.4, 0, 1], c=1), L=A([0.5, -0.45, 0.55], c=0.2),
                  W=W([-0.75, 0.45, -0.5])),
        chamber=dict(R=A([-0.74, -0.08, 0.0])),
        strike=dict(hips=[0.03, 0.74, 0.26], hr=[26, 10, 0], sp=[10, 6, 0], ch=[24, 2, 0], hd=[-4, -10, 0],
                    R=A([-0.12, 0.0, 1.1], e=[-1, -0.6, -0.1], palm=[-1, 0.2, 0]), L=A([0.72, 0.2, -0.62], e=[0.3, -0.4, -1], c=0.05, spread=1),
                    fr=F(-0.22, 0.72, yaw=-10, pitch=0), fl=F(0.28, -0.34, pitch=52), W=W([-0.05, 0.08, 1])),
        follow=dict(ch=[34, 10, 0], hd=[18, -18, 22], R=A([0.22, -0.2, 0.92]), W=W([0.75, 0.0, 0.66])),
        back=dict(hips=[0.0, 0.6, 0.0], R=A([-0.2, -0.5, 0.6]), W=W([-0.1, 0.4, 0.9])))
    c['cross'] = attack(G, S(6, 3, 12), limb='weapon', expr='shout', over=0.07, hold=KB,
        anti=dict(hips=[0.05, 0.58, -0.06], hr=[34, 22, 0], sp=[14, 18, 0], ch=[26, 12, 0], hd=[-14, -6, 0],
                  R=A([0.36, -0.46, 0.66], e=[-0.8, -0.7, 0.3], palm=[0, 0, -1], c=1), L=A([0.82, -0.42, -0.05], e=[0.4, 0, -1]),
                  W=W([0.95, 0.1, -0.15])),
        chamber=dict(hips=[0.06, 0.56, -0.08], R=A([0.38, -0.44, 0.64])),
        strike=dict(hips=[-0.02, 0.68, 0.22], hr=[-26, 10, 0], sp=[-10, 6, 0], ch=[-20, 2, 0], hd=[8, -10, 0],
                    R=A([-0.26, 0.02, 1.1], e=[-1, -0.6, 0], palm=[-1, 0.2, 0]), L=A([0.86, -0.35, 0.3], e=[0.4, -0.6, -1], c=0.05, spread=1),
                    fr=F(-0.28, 0.62, yaw=-30, pitch=0), fl=F(0.3, -0.34, pitch=56), W=W([-0.12, 0.1, 1])),
        follow=dict(hr=[-42, 12, 0], ch=[-30, 0, 0], hd=[-22, -18, -22], R=A([-0.7, -0.12, 0.45]), W=W([-0.98, 0.1, 0.0]), fl=F(0.3, -0.02, 0.06, pitch=50)),
        back=dict(hips=[-0.06, 0.6, 0.06], R=A([-0.45, -0.45, 0.5]), W=W([-0.5, 0.5, 0.7])))

    # ---- close J J: a slap fit, then a bite that he worries like a dog -----------------------------------------------
    wind = pose(G, hips=[0, 0.62, -0.1], ch=[14, 6, 0], R=A([-0.6, 0.15, 0.2], palm=[0.6, 0, 0.8], c=0.1, spread=1),
                L=A([-0.15, -0.15, 0.85], palm=[-1, 0, 0.2], c=0.1, spread=1))
    hit = pose(G, hips=[0, 0.58, 0.12], hr=[18, 24, 0], ch=[18, 18, 0], hd=[-4, -10, -8],
               R=A([0.1, 0.02, 0.95], e=[-1, -0.5, 0], palm=[0.8, 0, 0.6], c=[0.2, 0.3], spread=1),
               L=A([0.55, -0.3, 0.25], palm=[-1, 0, 0]), fr=F(-0.22, 0.46, pitch=0))
    after = pose(G, hips=[0, 0.57, 0.14], hr=[-14, 24, 0], ch=[-16, 18, 0], hd=[6, -6, 10],
                 R=A([0.45, -0.45, 0.45], palm=[0, -1, 0], c=0.2), L=A([-0.12, 0.02, 0.94], e=[1, -0.5, 0], palm=[-0.8, 0, 0.6], c=[0.2, 0.3], spread=1),
                 fr=F(-0.22, 0.46, pitch=0))
    c['jabC'] = timed([K(0, G), K(2 / 60, wind, 'out', 'angry'), K(5 / 60, hit, 'acc', 'shout'), K(8 / 60, pose(hit, R=A([0.3, -0.15, 0.85])), 'out'),
                       K(12 / 60, after, 'acc', 'shout'), K(15 / 60, pose(G, hips=[0, 0.6, 0.0]), 'io'), K(18 / 60, G, 'io', 'neutral')],
                      phases=S(5, 3, 10), limb='handR', fade=0.05, look=0.6)
    back_ = pose(G, hips=[0, 0.52, -0.2], hr=[-6, 12, 0], sp=[0, 6, 0], ch=[0, 2, 0], hd=[0, -30, 0],
                 R=A([-0.55, -0.45, -0.25], palm=[0, -1, 0], c=0.2, spread=1), L=A([0.55, -0.45, -0.25], palm=[0, -1, 0], c=0.2, spread=1))
    chomp = pose(G, hips=[0, 0.64, 0.32], hr=[-6, 36, 0], sp=[0, 26, 0], ch=[0, 20, 0], hd=[0, 16, 0],
                 R=A([-0.45, -0.45, -0.4]), L=A([0.45, -0.45, -0.4]), fr=F(-0.24, 0.5, pitch=14), fl=dict(pitch=58))
    c['crossC'] = timed([K(0, G), K(3 / 60, back_, 'out', 'shout'), K(6 / 60, chomp, 'acc', 'angry'), K(8 / 60, pose(chomp, hd=[-20, 18, -16], ch=[-10, 22, 0]), 'io'),
                         K(10 / 60, pose(chomp, hd=[20, 18, 16], ch=[10, 22, 0]), 'io'), K(12 / 60, pose(chomp, hd=[-14, 14, -10]), 'io'),
                         K(16 / 60, pose(G, hips=[0, 0.6, 0.02], hd=[0, -18, 0]), 'io', 'smirk'), K(21 / 60, G, 'io', 'neutral')],
                        phases=S(6, 3, 12), limb='body', fade=0.05, look=0.5)

    # ---- K: a wild spinning kick; the spin keeps going, he hops and windmills to keep from falling over ----------------
    wu = pose(G, hips=[0.04, 0.62, -0.08], hr=[-40, 14, 0], ch=[-24, 6, 0], R=A([0.3, -0.2, 0.6]), L=A([0.75, -0.1, -0.2], c=0.2))
    kick = pose(G, hips=[0.03, 0.88, 0.04], hr=[44, -30, 16], sp=[10, -16, 0], ch=[14, -12, 0], hd=[-4, -10, -14],
                fr=Kf(-0.08, 0.06, 1.0, pitch=30), fl=F(0.14, -0.1, pitch=44, yaw=80),
                R=A([-0.82, 0.3, -0.62], e=[-1, -0.4, 0], palm=[0, -1, 0], c=0.05, spread=1), L=A([0.9, 0.5, 0.1], e=[0.4, -1, 0], palm=[0, -1, 0], c=0.05, spread=1))
    fly = pose(kick, hips=[0.1, 0.72, 0.02], spin=[0, 210, 0], fr=Kf(-0.3, -0.35, 0.85), R=A([-0.75, 0.2, -0.1]), L=A([0.7, -0.35, 0.2]))
    hop = pose(G, spin=[0, 360, 0], hips=[-0.14, 0.66, -0.08], hr=[0, 6, -18], sp=[0, 4, -10], ch=[0, -4, -8], hd=[0, -10, 16],
               fr=Kf(-0.35, -0.55, 0.35), fl=F(0.02, -0.14, pitch=30, yaw=20), R=A([-0.7, 0.35, 0.1], c=0.1, spread=1), L=A([0.35, 0.55, -0.35], c=0.1, spread=1))
    catch = pose(G, spin=[0, 360, 0], hips=[0.07, 0.52, -0.02], hr=[0, 30, 8], hd=[0, -14, -10], fr=F(-0.3, 0.2), R=A([-0.55, -0.4, 0.4], spread=1), L=A([0.55, -0.15, 0.45], spread=1))
    c['roundhouse'] = timed([K(0, G), K(4 / 60, wu, 'io', 'angry'), K(10 / 60, kick, 'acc', 'shout'), K(13 / 60, pose(kick, spin=[0, 40, 0]), 'lin'),
                             K(18 / 60, fly, 'lin'), K(22 / 60, hop, 'out', 'hurt'), K(26 / 60, catch, 'io', 'hurt'),
                             K(31 / 60, pose(G, spin=[0, 360, 0])), ], phases=S(10, 4, 17), limb='footR', plant=False, look=0.2, fade=0.06)

    # ---- S+K: drops on his backside and slides in feet first ------------------------------------------------------
    drop = pose(G, hips=[0, 0.74, -0.04], hr=[-10, 0, 0], sp=[0, -4, 0], ch=[0, -8, 0], hd=[0, -6, 0],
                R=A([-0.55, 0.45, 0.2], c=0.1, spread=1), L=A([0.55, 0.45, 0.2], c=0.1, spread=1), fr=F(-0.22, 0.3, 0.1), fl=F(0.24, -0.1))
    slide = pose(G, hips=[0, 0.24, -0.02], hr=[-12, -30, 0], sp=[0, -6, 0], ch=[0, 4, 0], hd=[0, 10, 0],
                 R=A([-0.45, -0.78, -0.42], e=[-1, 0, -0.6], palm=[0, -1, 0], c=0.0, spread=1), L=A([0.6, -0.05, 0.1], c=0.2, spread=1),
                 fr=Kf(-0.12, -0.14, 0.97, pitch=-10), fl=Kf(0.22, 0.02, 0.78, pitch=-20))
    c['sweep'] = timed([K(0, G), K(5 / 60, drop, 'io', 'shout'), K(10 / 60, slide, 'acc', 'shout'), K(14 / 60, pose(slide, hr=[-4, -36, 0], fr=Kf(-0.2, -0.16, 0.95)), 'out'),
                        K(21 / 60, pose(slide, hips=[0, 0.25, 0.04], hd=[-20, -4, 10], L=A([0.5, 0.3, 0.3])), 'io', 'smirk'),
                        K(28 / 60, pose(G, hips=[0, 0.38, -0.14], hr=[0, 40, 0], R=A([-0.3, -0.9, 0.35], palm=[0, -1, 0]), L=A([0.3, -0.9, 0.35], palm=[0, -1, 0]), fr=F(-0.28, 0.24), fl=F(0.3, -0.2)), 'io', 'angry'),
                        K(36 / 60, G, 'io', 'neutral')], phases=S(10, 4, 22), limb='footR', plant=False, look=0.4, fade=0.06)

    # ---- forward+K: hops onto the chair, leaps off the seat and stomps down -----------------------------------------
    c1 = chair(0, 0, -0.5)
    step = pose(G, hips=[0, 0.98, -0.34], hr=[0, 26, 0], fr=F(-0.18, -0.34, 0.66), fl=F(0.2, -0.55, 0.2, pitch=30),
                R=A([-0.5, -0.5, -0.3], spread=1), L=A([0.5, -0.5, -0.3], spread=1), prop1=c1)
    on = pose(G, hips=[0, 1.12, -0.42], hr=[0, 36, 0], sp=[0, 20, 0], fr=F(-0.18, -0.34, 0.66), fl=F(0.18, -0.54, 0.66),
              R=A([-0.55, -0.55, -0.35]), L=A([0.55, -0.55, -0.35]), prop1=c1)
    leap = pose(G, hips=[0, 1.78, 0.02], hr=[0, -8, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, -4, 0], fr=Kf(-0.1, -0.2, 0.62, pitch=-20), fl=Kf(0.18, -0.5, -0.3, pitch=50),
                R=A([-0.55, 0.6, -0.15], c=0.1, spread=1), L=A([0.55, 0.6, -0.15], c=0.1, spread=1), prop1=chair(0, 0, -0.75, 0, -18))
    stomp = pose(G, hips=[0, 0.92, 0.16], hr=[14, 6, 0], sp=[0, 14, 0], ch=[0, 14, 0], hd=[0, 0, 0], fr=Kf(-0.08, -0.7, 0.66, pitch=-16), fl=Kf(0.2, -0.45, -0.5, pitch=50),
                 R=A([-0.7, -0.25, -0.35], c=0.1, spread=1), L=A([0.7, -0.05, -0.2], c=0.1, spread=1), prop1=chair(0, 0.05, -1.05, 30, -40))
    land = pose(G, hips=[0, 0.44, 0.26], hr=[0, 34, 0], fr=F(-0.24, 0.66, pitch=0), fl=F(0.28, -0.02, pitch=40),
                R=A([-0.6, -0.65, 0.2], spread=1), L=A([0.6, -0.65, 0.2], spread=1), prop1=chair(0, 0.4, -1.5, 160, -70, 0, 0.6))
    gone = pose(G, prop1=chair(0, 0.3, -1.8, 300, -90, 0, 0.0))
    c['axekick'] = timed([K(0, pose(G, prop1=chair(0, 0, -0.5, 0, 0, 0, 0.3))), K(5 / 60, step, 'out', 'angry'), K(8 / 60, on, 'io'), K(13 / 60, leap, 'out', 'shout'),
                          K(17 / 60, stomp, 'acc', 'shout'), K(21 / 60, land, 'out'), K(27 / 60, pose(land, hips=[0, 0.48, 0.2]), 'io'), K(39 / 60, gone, 'io', 'neutral')],
                         phases=S(17, 4, 18), limb='footR', plant=False, look=0.3, fade=0.05, props={'prop1': 'chair'})

    # ---- L: he grabs the gaming chair by its back and swings the whole thing; it very nearly swings him ----------------
    stand = chair(-0.62, 0, -0.55, 0)
    gone = chair(-0.62, 0, -0.55, 0, 0, 0, 0.0)
    reach = pose(G, hips=[-0.08, 0.66, -0.2], hr=[-30, 10, 0], sp=[-14, 6, 0], ch=[-20, 0, 0], hd=[10, -10, 0],
                 R=A([-0.55, -0.15, -0.66], e=[-1, -0.2, 0], c=0.7), L=A([0.6, -0.4, 0.4]), W=W([0.0, -1, -0.1], 0, 0.1), prop1=stand)
    drag = pose(G, hips=[-0.12, 0.52, -0.2], hr=[-40, 24, -6], sp=[-18, 14, 0], ch=[-26, 6, 0], hd=[14, -12, 0],
                R=A([-0.72, -0.55, -0.3], e=[-1, -0.3, -0.3], c=1), L=A([-0.3, -0.45, 0.65], e=[1, -0.6, 0], palm=[0, 0, 1], c=0.8), W=W([-0.45, -0.45, -0.77], 0, 0.09),
                fr=F(-0.3, 0.14, yaw=-40), fl=dict(pitch=10), prop1=gone)
    heave = pose(drag, hips=[-0.1, 0.56, -0.14], hr=[-24, 16, -12], ch=[-18, 0, -8], R=A([-0.66, -0.08, 0.3], e=[-0.7, -1, 0]),
                 L=A([0.1, -0.35, 0.8], e=[1, -0.5, 0], palm=[-1, 0, 0], c=0.6), W=W([-0.9, 0.22, -0.35], 0, 0.09))
    bam = pose(G, hips=[0.04, 0.6, 0.2], hr=[4, 14, 6], sp=[-2, 10, 0], ch=[-10, 6, 0], hd=[0, 0, 0],
               R=A([0.12, -0.2, 0.86], e=[-1, -0.7, 0], palm=[1, 0, 0], c=1), L=A([-0.5, -0.14, 0.8], e=[1, -0.7, 0], c=0.9),
               W=W([-0.05, 0.02, 1], 1, -0.14), fr=F(-0.3, 0.6, yaw=-6, pitch=0), fl=F(0.28, -0.22, pitch=50), prop1=gone)
    over = pose(G, hips=[0.2, 0.55, 0.12], hr=[56, 22, 22], sp=[16, 14, 10], ch=[20, 10, 10], hd=[-40, 0, -14],
                R=A([0.55, -0.42, 0.5], e=[-0.5, -0.8, 0.3], c=1), L=A([0.75, -0.45, 0.3], c=0.8), W=W([0.9, -0.35, 0.15], 0, -0.14),
                fr=F(-0.1, 0.48, 0.14, pitch=30), fl=F(0.34, -0.12, yaw=60, pitch=20), prop1=gone)
    teeter = pose(over, hips=[0.26, 0.6, 0.1], hr=[66, 8, 30], fr=Kf(-0.1, -0.7, 0.2), R=A([0.5, -0.55, 0.45]), W=W([0.75, -0.66, 0.05], 0, -0.14))
    put = pose(G, hips=[0.02, 0.56, 0.0], R=A([-0.4, -0.5, 0.55], c=1), L=A([0.45, -0.55, 0.45], palm=[-1, 0, 0], e=[1, -0.3, -0.5]), W=W([-0.2, -0.95, 0.25], 0), prop1=gone)
    c['heavy'] = timed([K(0, pose(G, prop1=chair(-0.62, 0, -0.55, 0, 0, 0, 0.5))), K(3 / 60, reach, 'out', 'angry'), K(7 / 60, drag, 'io', 'angry'),
                        K(11 / 60, heave, 'io', 'shout'), K(15 / 60, bam, 'acc', 'shout'), K(19 / 60, pose(bam, ch=[28, 8, 2], R=A([0.06, -0.2, 0.92]), W=W([0.3, -0.04, 0.95], 0), L=A([0.62, -0.45, 0.35], e=[1, -0.4, -0.5], c=0.3, spread=1)), 'out'),
                        K(25 / 60, over, 'io', 'hurt'), K(30 / 60, teeter, 'io', 'hurt'), K(35 / 60, put, 'io', 'neutral'), K(41 / 60, pose(G, W=dict(on=0), prop1=gone), 'io', 'neutral')],
                       phases=S(15, 4, 22), limb='weapon', plant=False, look=0.3, fade=0.06, props={'prop1': 'chair'},
                       hold=[[0.0, NONE], [3 / 60.0, CHAIR_H], [36 / 60.0, NONE]])

    # ---- S+L: all the way down on his haunches, then the whole goblin goes up, head first, arms thrown -----------------
    coil = pose(G, hips=[0, 0.3, -0.06], hr=[0, 30, 0], sp=[0, 30, 0], ch=[0, 22, 0], hd=[0, 14, 0],
                R=A([-0.32, -0.9, 0.2], e=[-1, 0.3, 0], palm=[0, -1, 0], c=0.1), L=A([0.32, -0.9, 0.2], e=[1, 0.3, 0], palm=[0, -1, 0], c=0.1),
                fr=F(-0.26, 0.26), fl=F(0.28, -0.18))
    bonk = pose(G, hips=[0, 0.92, 0.26], hr=[0, -6, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, -16, 0],
                R=A([-0.68, 0.3, -0.5], e=[-1, 0, 0], palm=[0, -1, 0], c=0.0, spread=1), L=A([0.68, 0.3, -0.5], e=[1, 0, 0], palm=[0, -1, 0], c=0.0, spread=1),
                fr=F(-0.14, 0.34, 0.06, pitch=54), fl=F(0.18, -0.06, pitch=62))
    high = pose(bonk, hips=[0, 1.14, 0.2], sp=[0, -18, 0], ch=[0, -20, 0], hd=[0, -40, 0], fr=Kf(-0.12, -0.75, 0.25, pitch=40), fl=Kf(0.16, -0.85, -0.3, pitch=50),
                R=A([-0.7, 0.55, -0.25]), L=A([0.7, 0.55, -0.25]))
    down = pose(G, hips=[0, 0.42, 0.06], hr=[0, 30, 0], hd=[14, -6, 24], R=A([-0.62, -0.45, 0.3], spread=1), L=A([0.62, -0.45, 0.3], spread=1), fr=F(-0.3, 0.3), fl=F(0.3, -0.24))
    c['uppercut'] = timed([K(0, G), K(5 / 60, coil, 'io', 'angry'), K(9 / 60, bonk, 'acc', 'shout'), K(15 / 60, high, 'out', 'shout'), K(23 / 60, down, 'in', 'hurt'),
                           K(29 / 60, pose(down, hd=[-14, -10, -22], hips=[0.03, 0.46, 0.04]), 'io', 'hurt'), K(36 / 60, G, 'io', 'neutral')],
                          phases=S(9, 5, 22), limb='body', plant=False, look=0.3, fade=0.06)

    # ---- in the air -------------------------------------------------------------------------------------------------
    tuck = dict(fr=Kf(-0.2, -0.6, 0.3, pitch=30), fl=Kf(0.24, -0.55, -0.2, pitch=40))
    a0 = pose(G, hips=[0, 0.8, -0.04], hr=[0, 12, 0], sp=[0, 10, 0], ch=[0, 6, 0], **tuck)
    c['airPunch'] = attack(a0, S(5, 5, 9), limb='handR', expr='shout', plant=False,
        anti=dict(ch=[-26, -6, 0], R=A([-0.55, 0.55, 0.0], palm=[0.6, 0, 0.8], c=0.1, spread=1), L=A([0.1, -0.2, 0.8])),
        chamber=dict(R=A([-0.6, 0.6, -0.1])),
        strike=dict(ch=[26, 24, 0], hr=[18, 24, 0], R=A([0.05, -0.34, 0.92], e=[-1, -0.3, 0], palm=[0.3, -1, 0]), L=A([0.62, -0.1, -0.2])),
        follow=dict(R=A([0.32, -0.68, 0.55])))
    c['airKick'] = attack(a0, S(7, 5, 11), limb='footR', expr='shout', plant=False,
        anti=dict(hips=[0, 0.82, -0.1], hr=[0, 34, 0], fr=Kf(-0.2, -0.3, 0.3), fl=Kf(0.22, -0.3, 0.2), R=A([-0.5, -0.4, 0.5]), L=A([0.5, -0.4, 0.5])),
        chamber=dict(hr=[0, 10, 0]),
        strike=dict(hips=[0, 0.86, 0.14], hr=[10, -52, 0], sp=[0, -8, 0], ch=[0, -6, 0], hd=[0, 6, 0], fr=Kf(-0.08, -0.14, 1.04, pitch=-20), fl=Kf(0.2, -0.86, -0.1, pitch=60),
                    R=A([-0.6, 0.66, -0.55], e=[-1, -0.3, 0], c=0.05, spread=1), L=A([0.6, 0.66, -0.55], e=[1, -0.3, 0], c=0.05, spread=1)),
        follow=dict(fr=Kf(-0.12, -0.34, 0.92), hd=[0, -22, 16]))
    flop_w = pose(a0, hips=[0, 0.95, -0.04], hr=[0, -20, 0], sp=[0, -14, 0], ch=[0, -14, 0], hd=[0, -10, 0], fr=Kf(-0.24, -0.6, -0.5, pitch=40), fl=Kf(0.24, -0.6, -0.5, pitch=40),
                  R=A([-0.45, 0.78, 0.05], c=0.1, spread=1), L=A([0.45, 0.78, 0.05], c=0.1, spread=1))
    flop = pose(a0, hips=[0, 0.7, 0.06], spin=[62, 0, 0], hr=[0, 2, 0], sp=[0, -4, 0], ch=[0, -6, 0], hd=[0, 10, 0],
                fr=Kf(-0.45, -0.8, -0.25, pitch=40), fl=Kf(0.45, -0.8, -0.25, pitch=40),
                R=A([-0.75, 0.5, 0.35], e=[-0.4, -1, 0], palm=[0, -1, 0.3], c=0.0, spread=1), L=A([0.75, 0.5, 0.35], e=[0.4, -1, 0], palm=[0, -1, 0.3], c=0.0, spread=1))
    c['airSpike'] = timed([K(0, a0), K(5 / 60, flop_w, 'out', 'shout'), K(11 / 60, flop, 'acc', 'shout'), K(16 / 60, pose(flop, spin=[76, 0, 0]), 'out'),
                           K(23 / 60, pose(a0, spin=[30, 0, 0]), 'io', 'hurt'), K(32 / 60, a0, 'io', 'neutral')], phases=S(11, 5, 16), limb='body', plant=False, look=0.3, fade=0.06)


def extras(c):
    lean = LEAN
    click = pose(lean, R=A([-0.04, -0.54, 0.79], c=[0.6, 0.8]), hd=[-5, -10, 4])
    jerk = pose(G, hips=[-0.02, 0.63, -0.12], hr=[-8, 16, 0], sp=[-2, 12, 0], ch=[-4, 8, 0], hd=[-44, -12, -10], R=A([-0.3, -0.45, 0.55]), L=A([0.3, -0.45, 0.55]))
    scratch = pose(G, hips=[0.05, 0.6, -0.08], ch=[-4, 10, -6], sp=[-2, 16, 0], hd=[-20, -4, 16], R=ON_HEAD_R, L=A([0.1, -0.62, 0.55]))
    mutter = pose(G, hips=[-0.03, 0.6, -0.04], hd=[-30, -2, 0], R=A([-0.22, -0.3, 0.68], palm=[0, 1, 0], c=0.2, spread=1), L=A([0.22, -0.4, 0.64], palm=[0, 1, 0], c=0.2, spread=1))
    keys = [K(0, G), K(0.45, lean, 'io', 'neutral'), K(0.62, click, 'io'), K(0.72, lean, 'io'), K(0.84, click, 'io'), K(0.96, pose(lean, hd=[4, -16, -3]), 'io'),
            K(1.35, pose(lean, hips=[0.02, 0.6, 0.06], hd=[0, -18, 0]), 'io', 'smirk'), K(1.52, jerk, 'snap', 'shout'), K(1.8, pose(jerk, hd=[-48, -8, -16]), 'io')]
    for i in range(5):                                 # scratching his big head, fast
        t = 2.15 + i * 0.13
        keys.append(K(t, pose(scratch, R=A([-0.34, 0.66 + 0.07 * (i % 2), 0.2 - 0.06 * (i % 2)]), hd=[-20 + 3 * (i % 2), -4 + 4 * (i % 2), 16]), 'io', 'closed'))
    for i in range(5):                                 # muttering at the chat without a pause
        t = 3.05 + i * 0.16
        keys.append(K(t, pose(mutter, hd=[-30 + 6 * (i % 2), -2 - 12 * (i % 2), 5 - 10 * (i % 2)], R=A([-0.22 - 0.08 * (i % 2), -0.3 + 0.1 * (i % 2), 0.68]),
                              hips=[-0.03, 0.6 + 0.02 * (i % 2), -0.04]), 'io', 'shout' if i % 2 else 'neutral'))
    keys.append(K(4.2, G, 'io', 'neutral'))
    c['idle'] = timed(keys, loop=True, fade=0.18, look=0.5)

    # taunt: the desk (nobody else can see it) gets slammed, he spins on his heel and points at the chat
    up = pose(G, hips=[0, 0.7, -0.06], sp=[0, -6, 0], ch=[0, -8, 0], R=A([-0.62, 0.45, 0.25], c=1), L=A([0.62, 0.45, 0.25], c=1), fr=F(-0.28, 0.3), fl=F(0.3, -0.2))
    slam = pose(G, hips=[0, 0.46, 0.08], hr=[0, 36, 0], sp=[0, 26, 0], ch=[0, 18, 0], hd=[0, -18, 0], R=A([-0.06, -0.55, 0.82], e=[-1, 0.2, 0], palm=[0, -1, 0], c=0.1, spread=1),
                L=A([0.06, -0.55, 0.82], e=[1, 0.2, 0], palm=[0, -1, 0], c=0.1, spread=1), fr=F(-0.3, 0.32, pitch=0), fl=F(0.3, -0.22, pitch=40))
    tuckin = pose(G, hips=[0, 0.62, -0.04], R=A([-0.3, -0.35, 0.55], c=0.8), L=A([0.3, -0.35, 0.55], c=0.8), fr=F(-0.16, 0.14), fl=F(0.18, -0.1))
    point = pose(G, hips=[-0.08, 0.64, -0.04], hr=[-22, 14, 6], sp=[-12, 8, 0], ch=[-20, 6, 0], hd=[-66, -6, -8],
                 R=A([-0.82, 0.06, 0.52], e=[-0.2, -1, 0], palm=[0, -1, 0], c=[0.9, 1], idx=-1), L=A([0.35, -0.65, 0.1], c=0.6))
    c['taunt'] = timed([K(0, G), K(0.22, up, 'io', 'angry'), K(0.33, slam, 'acc', 'shout'), K(0.4, pose(slam, hips=[0, 0.43, 0.1], hd=[0, -10, 0]), 'out'),
                        K(0.62, slam, 'io'), K(0.78, pose(tuckin, spin=[0, 0, 0]), 'io', 'smirk'), K(1.22, pose(tuckin, spin=[0, 360, 0], hips=[0, 0.7, -0.04]), 'io', 'smirk'),
                        K(1.36, pose(point, spin=[0, 360, 0]), 'snap', 'shout'), K(1.52, pose(point, spin=[0, 360, 0], R=A([-0.7, 0.14, 0.68]), hd=[-54, -14, -4]), 'io'),
                        K(1.64, pose(point, spin=[0, 360, 0]), 'snap', 'shout'), K(1.82, pose(point, spin=[0, 360, 0], R=A([-0.88, 0.1, 0.4]), hd=[-74, 0, -12]), 'io'),
                        K(1.94, pose(point, spin=[0, 360, 0]), 'snap', 'shout'), K(2.4, pose(G, spin=[0, 360, 0]), 'io', 'smirk')], fade=0.12, look=0.2, plant=False)

    # win: a lap with both arms up, stops dead, checks the numbers, and loses it again
    def run_pose(t, T, R, z0):
        u = t / T
        a = TAU * u
        x = R * (1 - cos(a)); z = R * sin(a) + z0
        yaw = math.degrees(math.atan2(sin(a), cos(a))) if False else 360 * u
        ph = t / 0.26
        bob = abs(sin(math.pi * ph))
        def foot(off, side):
            q = frac_(ph / 2 + off)
            fz = 0.42 * cos(TAU * q); lift = max(0.0, sin(TAU * q)) * -1
            lift = max(0.0, -sin(TAU * q)) * 0.34
            return Kf(side * 0.14, -0.86 + lift, fz)
        return pose(G, hips=[x, 0.72 + 0.09 * bob, z], hr=[0, 6, 0], sp=[0, 0, 5 * sin(math.pi * ph)], ch=[0, -8, 0], hd=[0, -16, 8 * sin(math.pi * ph + 0.6)],
                    R=A([-0.62, 0.55 + 0.16 * sin(math.pi * ph), 0.2], e=[-1, -0.3, 0], palm=[0.6, 0, 0.8], c=0.1, spread=1),
                    L=A([0.62, 0.55 - 0.16 * sin(math.pi * ph), 0.2], e=[1, -0.3, 0], palm=[-0.6, 0, 0.8], c=0.1, spread=1),
                    fr=foot(0.0, -1), fl=foot(0.5, 1), spin=[0, yaw, 0])

    def frac_(x): return x - math.floor(x)
    LAP = 1.6
    keys = [K(0, G)]
    n = 20
    for i in range(1, n + 1):
        t = LAP * i / n
        keys.append(K(t, run_pose(t, LAP, 0.28, 0.0), 'lin', 'shout'))
    end = dict(spin=[0, 360, 0])
    peer = pose(lean, hips=[0.0, 0.6, 0.12], hr=[-8, 40, 0], sp=[-2, 26, 0], hd=[0, 2, 0], R=A([-0.5, -0.6, 0.25], spread=1), L=A([0.5, -0.6, 0.25], spread=1),
                fr=F(-0.24, 0.3), fl=F(0.26, -0.18), **end)
    huh = pose(peer, hd=[-6, 4, 20], hips=[0.0, 0.58, 0.14])
    jump = pose(G, hips=[0, 1.02, 0], hr=[0, -6, 0], sp=[0, -12, 0], ch=[0, -14, 0], hd=[0, -22, 0], R=A([-0.55, 0.7, 0.1], c=1), L=A([0.55, 0.7, 0.1], c=1),
                fr=Kf(-0.3, -0.62, -0.25, pitch=40), fl=Kf(0.3, -0.55, 0.35, pitch=20), **end)
    crouch = pose(G, hips=[0, 0.5, 0], R=A([-0.3, -0.45, 0.55], c=1), L=A([0.3, -0.45, 0.55], c=1), **end)
    cheer = pose(G, hips=[0, 0.66, 0], sp=[0, -4, 0], ch=[0, -8, 0], hd=[-16, -14, 10], R=A([-0.6, 0.5, 0.25], c=1), L=A([0.45, -0.3, 0.5], c=1), **end)
    keys += [K(1.82, pose(crouch, hd=[0, -10, 0]), 'out', 'neutral'), K(2.15, peer, 'io', 'neutral'), K(2.55, huh, 'io', 'neutral'), K(2.72, peer, 'snap', 'shout'),
             K(2.86, crouch, 'io', 'angry'), K(3.06, jump, 'out', 'shout'), K(3.3, crouch, 'in', 'shout'), K(3.55, cheer, 'io', 'smirk'),
             K(4.2, pose(cheer, hips=[0.03, 0.68, 0], R=A([-0.62, 0.55, 0.2]), hd=[-20, -18, -8]), 'io', 'smirk')]
    c['win'] = timed(keys, plant=False, look=0.1, fade=0.15)

    # lose: both hands go to the head in disbelief, and he slowly sinks to the floor
    what = pose(G, hips=[0, 0.7, -0.06], hr=[-8, 4, 0], sp=[0, -4, 0], ch=[0, -6, 0], hd=[-8, -6, 0], R=ON_HEAD_R, L=ON_HEAD_L, fr=F(-0.26, 0.24), fl=F(0.28, -0.18))
    sink = pose(what, hips=[0, 0.46, -0.04], hr=[-6, 10, 0], hd=[14, -2, 10])
    kneel = pose(what, hips=[0, 0.3, -0.08], hr=[-4, 14, 0], sp=[0, 6, 0], ch=[0, 4, 0], hd=[0, 14, -8], fr=F(-0.34, -0.16, 0.0, pitch=70), fl=F(0.34, -0.2, 0.0, pitch=70))
    c['lose'] = timed([K(0, G), K(0.28, what, 'out', 'shout'), K(0.62, pose(what, hd=[-26, -4, -12]), 'io', 'shout'), K(0.86, pose(what, hd=[22, -4, 12]), 'io', 'shout'),
                       K(1.1, pose(what, hd=[-8, -10, 0]), 'io', 'hurt'), K(1.9, sink, 'io', 'hurt'), K(2.5, kneel, 'io', 'closed'), K(3.4, pose(kneel, hips=[0, 0.27, -0.08], hd=[0, 30, -10]), 'io', 'closed')],
                      plant=False, look=0.2, fade=0.15)


def ultimate(c):
    SEAT = 0.9                     # hips height on the chair seat, body units
    sit = pose(G, hips=[0, SEAT, -0.34], hr=[0, -16, 0], sp=[0, 6, 0], ch=[0, 4, 0], hd=[0, 6, 0],
               fr=Kf(-0.22, -0.22, 0.78, pitch=0), fl=Kf(0.26, -0.4, 0.66, pitch=10),
               R=A([-0.55, -0.55, 0.05], e=[-1, 0, -0.5], palm=[0, -1, 0], c=0.7), L=A([0.55, -0.55, 0.05], e=[1, 0, -0.5], palm=[0, -1, 0], c=0.7),
               prop1=chair(0, 0, -0.28))

    # ---- ultIn 14, hit 14: rolls in leaning back, then throws both feet out into the shins -----------------------------
    roll = pose(sit, hr=[0, -30, 0], sp=[0, -6, 0], hd=[0, 16, 0], fr=Kf(-0.3, -0.12, 0.82, pitch=-20), fl=Kf(0.34, -0.16, 0.8, pitch=-20),
                R=A([-0.6, 0.55, -0.1], c=0.1, spread=1), L=A([0.45, -0.5, 0.1]), prop1=chair(0, 0, -0.28, 0, -5))
    shin = pose(sit, hips=[0, SEAT - 0.04, -0.18], hr=[0, -36, 0], sp=[0, 10, 0], ch=[0, 10, 0], hd=[0, 10, 0], fr=Kf(-0.1, -0.5, 0.86, pitch=-24), fl=Kf(0.14, -0.56, 0.8, pitch=-24),
                R=A([-0.6, -0.4, -0.2], c=0.6), L=A([0.6, -0.4, -0.2], c=0.6), prop1=chair(0, 0, -0.22, 0, 5))
    c['ultIn'] = seq(14, [(0, roll, 'io'), (7, pose(roll, hips=[0, SEAT + 0.02, -0.4], fr=Kf(-0.2, 0.14, 0.45), fl=Kf(0.24, 0.08, 0.42)), 'io'), (14, shin, 'acc')],
                     faces=[(0, 'shout')], plant=False, look=0.3, fade=0.0, props={'prop1': 'chair'})

    # ---- ult1 64, hits 10 20 30 40 50: round and round in the chair, feet out, then it throws him off --------------------
    def spun(t, extra_yaw=0.0):
        a = 36.0 * t
        return pose(sit, hr=[0, -22, 0], sp=[0, 2, 0], ch=[0, -4, 0], hd=[0, -2, 10 * sin(math.radians(a / 2))], spin=[0, a, 0],
                    fr=Kf(-0.12, -0.1, 0.96, pitch=-10), fl=Kf(0.34, -0.3, 0.74, pitch=0),
                    R=A([-0.66, 0.4, -0.05], e=[-1, -0.4, 0], c=0.1, spread=1), L=A([0.66, 0.2, -0.05], e=[1, -0.4, 0], c=0.1, spread=1),
                    prop1=chair(0, 0, -0.28, a))
    keys = [(0, pose(sit, prop1=chair(0, 0, -0.28)), 'io'), (4, spun(3), 'in')]
    keys += [(t, spun(t), 'lin') for t in range(5, 53)]
    fly = pose(G, hips=[0.1, 0.98, 0.1], spin=[0, 1980, 0], hr=[0, -10, 26], hd=[0, -6, -20], fr=Kf(-0.4, -0.55, 0.45), fl=Kf(0.4, -0.7, -0.3),
               R=A([-0.7, 0.5, 0.1], c=0.1, spread=1), L=A([0.55, 0.6, 0.2], c=0.1, spread=1), prop1=chair(-0.3, 0, -0.9, 2000, -8, 8))
    plop = pose(G, hips=[0.04, 0.24, 0.02], spin=[0, 2160, 0], hr=[0, -18, -8], sp=[0, 10, 0], ch=[0, 8, 0], hd=[24, 8, 24], fr=Kf(-0.34, -0.14, 0.9, pitch=-30), fl=Kf(0.45, -0.18, 0.82, pitch=-30),
                R=A([-0.6, -0.72, -0.2], e=[-1, 0, -0.5], palm=[0, -1, 0], c=0.1), L=A([0.6, -0.72, -0.2], e=[1, 0, -0.5], palm=[0, -1, 0], c=0.1),
                prop1=chair(-0.55, 0, -1.25, 2400, 0, 0))
    keys += [(56, fly, 'out'), (60, plop, 'in'), (64, pose(plop, hips=[-0.04, 0.25, 0.02], hd=[-26, 12, -22], sp=[0, 12, 6], prop1=chair(-0.55, 0, -1.25, 2480)), 'io')]
    c['ult1'] = seq(64, keys, faces=[(0, 'shout'), (56, 'hurt')], plant=False, look=0.0, fade=0.03, props={'prop1': 'chair'})

    # ---- ult2 50, hits 20 36: the keyboard comes down on the head, twice; the second time the keys go -------------------
    raise_ = pose(G, hips=[0, 0.72, -0.1], hr=[-6, -2, 0], sp=[0, -8, 0], ch=[0, -12, 0], hd=[0, -10, 0],
                  R=A([-0.55, 0.68, -0.12], e=[-1, -0.2, 0.1], c=1), L=A([0.3, 0.75, -0.1], e=[1, -0.2, 0.1], c=1),
                  W=W([0.55, 0.3, -0.78], two=0), fr=F(-0.24, 0.3, 0.04), fl=F(0.26, -0.2))
    hopU = pose(raise_, hips=[0, 0.98, 0.0], fr=Kf(-0.2, -0.62, 0.4), fl=Kf(0.22, -0.7, -0.25))
    smack = pose(G, hips=[0, 0.66, 0.2], hr=[0, 30, 0], sp=[0, 20, 0], ch=[0, 14, 0], hd=[0, -10, 0],
                 R=A([-0.14, -0.12, 0.94], e=[-1, -0.6, 0], c=1), L=A([-0.4, -0.25, 0.8], e=[1, -0.6, 0], c=1),
                 W=W([0.2, 0.0, 1], two=1), fr=F(-0.24, 0.52, pitch=0), fl=F(0.28, -0.16, pitch=40))
    bounce = pose(smack, hips=[0, 0.72, 0.1], hr=[0, 16, 0], R=A([-0.2, 0.18, 0.82]), L=A([-0.36, 0.12, 0.74]), W=W([0.2, 0.55, 0.8], two=1))
    huge = pose(raise_, hips=[0, 0.64, -0.18], hr=[-16, -12, 0], sp=[0, -18, 0], ch=[0, -20, 0], hd=[0, -24, 0],
                R=A([-0.62, 0.55, -0.45]), L=A([0.45, 0.7, -0.35]), W=W([0.5, -0.25, -0.83], two=0), fr=F(-0.3, 0.2, 0.18), fl=F(0.3, -0.3, pitch=30))
    air = pose(hopU, hips=[0, 1.3, 0.04], hr=[0, -16, 0], sp=[0, -18, 0], ch=[0, -18, 0], R=A([-0.6, 0.62, -0.3]), L=A([0.42, 0.72, -0.25]),
               fr=Kf(-0.24, -0.5, 0.2, pitch=40), fl=Kf(0.26, -0.5, -0.4, pitch=40))
    crack = pose(smack, hips=[0, 0.46, 0.26], hr=[0, 44, 0], sp=[0, 28, 0], ch=[0, 20, 0], hd=[0, -30, 0],
                 R=A([-0.12, -0.42, 0.86]), L=A([-0.4, -0.52, 0.72]), W=W([0.2, -0.28, 0.94], two=1), fr=F(-0.34, 0.6, pitch=0), fl=F(0.34, -0.22, pitch=50))
    look_ = pose(G, hips=[0.02, 0.6, 0.0], hd=[-22, 8, 16], R=A([-0.3, -0.2, 0.68], c=1), L=A([0.25, -0.55, 0.5], c=0.2), W=W([0.55, 0.8, 0.2]))
    c['ult2'] = seq(50, [(0, pose(G, W=W([-0.3, 0.4, 0.85])), 'io'), (9, raise_, 'io'), (15, hopU, 'out'), (20, smack, 'acc'), (23, pose(smack, hips=[0, 0.6, 0.22]), 'out'),
                         (26, bounce, 'io'), (30, huge, 'io'), (33, air, 'out'), (36, crack, 'acc'), (40, pose(crack, hips=[0, 0.42, 0.27], hd=[0, -22, 0]), 'out'), (50, look_, 'io')],
                     faces=[(0, 'angry'), (20, 'shout'), (40, 'neutral')], plant=False, look=0.3, hold=KB)

    # ---- ult3 56, hits 12 24 36: the desk. Again. And again. Then the hands go to the head ---------------------------
    def desk(y=0.0, pitch=0.0, s=0.66): return dict(p=[0, y, 0.84], r=[0, pitch, 0], s=s)
    wind_ = pose(G, hips=[0, 0.8, -0.14], hr=[-4, -2, 0], sp=[0, -6, 0], ch=[0, -10, 0], hd=[0, -10, 0],
                 R=A([-0.66, 0.5, 0.05], e=[-1, -0.2, 0], c=1), L=A([0.66, 0.5, 0.05], e=[1, -0.2, 0], c=1), fr=F(-0.34, 0.08), fl=F(0.34, -0.3), prop2=desk())
    bang = pose(G, hips=[0, 0.86, -0.02], hr=[0, 16, 0], sp=[0, 14, 0], ch=[0, 10, 0], hd=[0, -12, 0],
                R=A([-0.24, -0.4, 0.86], e=[-1, 0.3, 0], palm=[0, -1, 0], flex=-20, c=0.9), L=A([0.24, -0.4, 0.86], e=[1, 0.3, 0], palm=[0, -1, 0], flex=-20, c=0.9),
                fr=F(-0.34, 0.14, pitch=0), fl=F(0.34, -0.26, pitch=30), prop2=desk(-0.04, 1.5))
    one = pose(bang, R=A([-0.2, -0.4, 0.88]), L=A([0.72, 0.4, 0.1]), ch=[-18, 16, 0], hd=[14, -14, 10], prop2=desk(0.0, -1.0))
    two = pose(bang, R=A([-0.72, 0.4, 0.1]), L=A([0.2, -0.4, 0.88]), ch=[18, 10, 0], hd=[-14, -14, -10], prop2=desk(0.0, 1.0))
    head = pose(G, hips=[0, 0.68, -0.16], hr=[-4, -6, 0], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -18, 0], R=ON_HEAD_R, L=ON_HEAD_L,
                fr=F(-0.34, 0.08), fl=F(0.34, -0.32), prop2=desk())
    c['ult3'] = seq(56, [(0, pose(G, prop2=desk(0, 0, 0.3)), 'io'), (7, wind_, 'out'), (12, bang, 'acc'), (15, pose(bang, hips=[0, 0.82, 0.0], prop2=desk(-0.02, -2.0)), 'out'),
                         (20, two, 'io'), (24, one, 'acc'), (27, pose(one, prop2=desk(-0.03, 2.0)), 'out'), (31, wind_, 'io'),
                         (36, pose(bang, hips=[0, 0.8, 0.04], hd=[0, 0, 0], prop2=desk(-0.06, 4.0)), 'acc'), (39, pose(bang, hips=[0, 0.78, 0.04], prop2=desk(0.1, -7.0)), 'out'),
                         (46, head, 'out'), (51, pose(head, hd=[-24, -16, -10], prop2=desk()), 'io'), (56, pose(head, hips=[0, 0.56, -0.18], hd=[20, -10, 12]), 'io')],
                     faces=[(0, 'angry'), (12, 'shout'), (46, 'hurt')], plant=False, look=0.3, props={'prop2': 'desk'})

    # ---- ult4 60, hit 42: backs off, hauls the lever, cannot watch, three sevens, loses his mind ------------------------
    pull_hi = pose(G, hips=[0, 0.76, -0.04], sp=[0, -8, 0], ch=[-10, -10, 0], hd=[0, -22, 0], R=A([-0.45, 0.72, 0.42], c=1), L=A([0.5, -0.3, 0.3]), fr=F(-0.24, 0.3), fl=F(0.26, -0.2))
    pull_lo = pose(G, hips=[0, 0.46, -0.1], hr=[0, 34, 0], sp=[0, 24, 0], hd=[0, -14, 0], R=A([-0.3, -0.7, 0.45], c=1), L=A([0.5, -0.55, 0.3]), fr=F(-0.3, 0.3), fl=F(0.3, -0.24))
    pray = pose(G, hips=[0, 0.56, -0.02], hr=[0, 16, 0], sp=[0, 8, 0], ch=[0, 4, 0], hd=[0, -28, 0],
                R=A([0.18, -0.2, 0.68], e=[-1, -0.7, 0], palm=[1, 0, 0], c=[0.8, 0.9]), L=A([-0.18, -0.26, 0.66], e=[1, -0.7, 0], palm=[-1, 0, 0], c=[0.8, 0.9]), fr=F(-0.2, 0.24), fl=F(0.22, -0.16))
    frozen = pose(G, hips=[0, 0.68, -0.14], hr=[0, -6, 0], sp=[0, -10, 0], ch=[0, -10, 0], hd=[0, -30, 0], R=A([-0.62, -0.1, 0.4], c=0.0, spread=1), L=A([0.62, -0.1, 0.4], c=0.0, spread=1),
                  fr=F(-0.34, 0.2), fl=F(0.34, -0.26))
    boom = pose(G, hips=[0, 1.14, -0.04], hr=[0, -8, 0], sp=[0, -14, 0], ch=[0, -16, 0], hd=[0, -30, 0], R=A([-0.6, 0.72, 0.0], c=1), L=A([0.6, 0.72, 0.0], c=1),
                fr=Kf(-0.4, -0.66, 0.2, pitch=30), fl=Kf(0.4, -0.66, -0.2, pitch=30))
    landed = pose(G, hips=[0, 0.46, 0.0], hr=[0, 14, 0], sp=[0, -4, 0], hd=[0, -18, 0], R=A([-0.5, -0.2, 0.55], c=1), L=A([0.5, -0.2, 0.55], c=1), fr=F(-0.36, 0.26), fl=F(0.36, -0.24))
    pump = pose(landed, hips=[-0.06, 0.66, 0], R=A([-0.55, 0.6, 0.2], c=1), L=A([0.4, -0.45, 0.4], c=1), hd=[-20, -20, 12], ch=[-14, -8, 0])
    keys = [(0, G, 'io'), (8, pull_hi, 'out'), (13, pull_lo, 'acc'), (18, pray, 'io')]
    for i, t in enumerate(range(21, 34, 3)):          # cannot keep still while the reels run
        keys.append((t, pose(pray, hips=[0.03 * (1 if i % 2 else -1), 0.56 + 0.04 * (i % 2), -0.02], hd=[6 * (1 if i % 2 else -1), -28, 6 * (1 if i % 2 else -1)]), 'io'))
    keys += [(37, frozen, 'snap'), (40, pose(landed, R=A([-0.4, -0.5, 0.4]), L=A([0.4, -0.5, 0.4])), 'io'), (45, boom, 'out'), (50, landed, 'in'), (55, pump, 'out'),
             (60, pose(landed, hips=[0.04, 0.52, 0], L=A([0.55, 0.6, 0.2]), R=A([-0.4, -0.45, 0.4]), hd=[20, -16, -10]), 'io')]
    c['ult4'] = seq(60, keys, faces=[(0, 'angry'), (13, 'neutral'), (37, 'shout')], plant=False, look=0.3)

    # ---- ultEnd 50: a lap with both arms up, then straight back to check the numbers -----------------------------------
    def lap(t):
        u = min(1.0, t / 34.0)
        yaw = 360.0 * (u * u * (3 - 2 * u) * 0.35 + u * 0.65)
        ph = t / 7.0
        def foot(off, side):
            q = ph / 2 + off
            q -= math.floor(q)
            return Kf(side * 0.14, -0.86 + max(0.0, -sin(TAU * q)) * 0.36, 0.44 * cos(TAU * q))
        bob = abs(sin(math.pi * ph))
        return pose(G, hips=[0, 0.72 + 0.1 * bob, 0], hr=[0, 4, 0], sp=[0, -2, 6 * sin(math.pi * ph)], ch=[0, -10, 0], hd=[0, -18, 10 * sin(math.pi * ph + 0.5)],
                    R=A([-0.64, 0.56 + 0.16 * sin(math.pi * ph), 0.14], e=[-1, -0.3, 0], palm=[0.6, 0, 0.8], c=0.1, spread=1),
                    L=A([0.64, 0.56 - 0.16 * sin(math.pi * ph), 0.14], e=[1, -0.3, 0], palm=[-0.6, 0, 0.8], c=0.1, spread=1),
                    fr=foot(0.0, -1), fl=foot(0.5, 1), spin=[0, yaw, 0])
    check_ = pose(LEAN, hips=[0.0, 0.6, 0.14], hr=[-8, 40, 0], sp=[-2, 26, 0], hd=[0, 4, 0], R=A([-0.45, -0.62, 0.3], spread=1), L=A([0.45, -0.62, 0.3], spread=1),
                  fr=F(-0.28, 0.32), fl=F(0.28, -0.2), spin=[0, 360, 0])
    keys = [(0, pose(G, hips=[0, 0.6, 0]), 'io')] + [(t, lap(t), 'lin') for t in range(3, 35)]
    keys += [(39, pose(check_, hips=[0, 0.48, 0.04], hd=[0, -16, 0]), 'out'), (44, check_, 'io'), (50, pose(check_, hd=[-10, 8, 18], hips=[0, 0.57, 0.17]), 'io')]
    c['ultEnd'] = seq(50, keys, faces=[(0, 'shout'), (38, 'neutral')], plant=False, look=0.0, fade=0.08)


def specials(c):
    LY = pose(G, hips=[0, 0.165, -0.1], hr=[0, -88, 0], sp=[0, 1, 0], ch=[0, -2, 0], hd=[12, -70, 0],
              R=A([-0.82, -0.12, -0.2], e=[0, 0.2, 1], palm=[0, 1, 0], c=0.3), L=A([0.72, -0.13, 0.35], e=[0.3, 0.2, -1], palm=[0, 1, 0], c=0.4),
              fr=Kf(-0.16, -0.06, 0.98, pitch=15, yaw=-28, knee=[0, 1, 0]), fl=Kf(0.3, -0.04, 0.82, pitch=10, yaw=30, knee=[0.2, 1, 0]))

    # ---- getup: rolls over twice the wrong way, sits up, beats the floor about it, scrambles to his feet ----------------
    roll = dict(R=A([-0.55, 0.6, 0.1], c=0.2), L=A([0.55, 0.6, 0.1], c=0.2))
    sit = pose(G, hips=[0, 0.26, -0.1], hr=[0, -14, 0], sp=[0, 6, 0], ch=[0, 8, 0], hd=[0, -6, 0], fr=Kf(-0.34, -0.14, 0.9, pitch=-20), fl=Kf(0.36, -0.16, 0.88, pitch=-20))
    up = pose(sit, sp=[0, -4, 0], hd=[-10, -20, 12], R=A([-0.75, 0.3, 0.2], c=0.2, spread=1), L=A([0.75, 0.3, 0.2], c=0.2, spread=1))
    slap = pose(sit, hips=[0, 0.24, -0.1], sp=[0, 14, 0], hd=[0, 14, 0], R=A([-0.72, -0.66, 0.2], e=[-1, 0, -0.4], palm=[0, -1, 0], c=0.0, spread=1),
                L=A([0.72, -0.66, 0.2], e=[1, 0, -0.4], palm=[0, -1, 0], c=0.0, spread=1), fr=Kf(-0.3, 0.3, 0.8), fl=Kf(0.36, -0.2, 0.86))
    slap2 = pose(slap, hd=[20, 8, -18], fr=Kf(-0.34, -0.18, 0.86), fl=Kf(0.3, 0.32, 0.8))
    hop = pose(G, hips=[0, 0.92, -0.06], hr=[0, -6, 0], fr=Kf(-0.3, -0.62, 0.2), fl=Kf(0.3, -0.55, -0.2), R=A([-0.7, 0.3, 0.1], spread=1), L=A([0.7, 0.3, 0.1], spread=1))
    c['getup'] = timed([K(0, LY, 'io', 'hurt'), K(5 / 60, pose(LY, spin=[0, 0, 90], **roll), 'in'), K(10 / 60, pose(LY, spin=[0, 0, 220], **roll), 'lin'), K(16 / 60, pose(LY, spin=[0, 0, 360], **roll), 'out'),
                        K(23 / 60, pose(up, spin=[0, 0, 360]), 'io', 'angry'), K(27 / 60, pose(slap, spin=[0, 0, 360]), 'acc', 'shout'), K(31 / 60, pose(up, spin=[0, 0, 360]), 'out'),
                        K(35 / 60, pose(slap2, spin=[0, 0, 360]), 'acc', 'shout'), K(39 / 60, pose(up, spin=[0, 0, 360]), 'out', 'angry'), K(46 / 60, pose(hop, spin=[0, 0, 360]), 'out'),
                        K(51 / 60, pose(G, spin=[0, 0, 360], hips=[0, 0.46, -0.06]), 'in'), K(57 / 60, pose(G, spin=[0, 0, 360]), 'io', 'neutral')],
                       plant=False, fade=0.08, look=0.0, then='idle')

    # ---- throw: up the front of them, both fists in ears and hair, wrench, kick off, flip home --------------------------
    leap = pose(G, hips=[0, 1.12, 0.62], hr=[0, 6, 0], sp=[0, 0, 0], ch=[0, -4, 0], hd=[0, -14, 0], fr=Kf(-0.3, -0.35, 0.7), fl=Kf(0.3, -0.5, 0.35, pitch=30),
                R=A([-0.3, 0.5, 0.85], c=0.1, spread=1), L=A([0.3, 0.5, 0.85], c=0.1, spread=1))
    perch = pose(G, hips=[0, 1.5, 0.92], hr=[0, -4, 0], sp=[0, 2, 0], ch=[0, 0, 0], hd=[0, -6, 0], fr=Kf(-0.42, -0.1, 0.72, knee=[-0.8, 0.5, 0]), fl=Kf(0.42, -0.14, 0.72, knee=[0.8, 0.5, 0]),
                 R=A([-0.34, 0.3, 0.9], e=[-1, -0.3, 0], c=1), L=A([0.34, 0.3, 0.9], e=[1, -0.3, 0], c=1))
    yankR = pose(perch, hips=[-0.12, 1.55, 0.82], hr=[-20, -18, -12], ch=[-18, -10, -8], hd=[24, -10, 18], R=A([-0.7, 0.25, 0.35]), L=A([0.15, 0.4, 0.95]))
    yankL = pose(perch, hips=[0.12, 1.55, 0.82], hr=[20, -18, 12], ch=[18, -10, 8], hd=[-24, -10, -18], R=A([-0.15, 0.4, 0.95]), L=A([0.7, 0.25, 0.35]))
    both = pose(perch, hips=[0, 1.5, 0.7], hr=[0, -34, 0], ch=[0, -18, 0], hd=[0, -30, 0], R=A([-0.55, 0.35, 0.5]), L=A([0.55, 0.35, 0.5]))
    boot = pose(G, hips=[0, 1.55, 0.35], hr=[0, -62, 0], sp=[0, -8, 0], hd=[0, 0, 0], fr=Kf(-0.14, -0.1, 0.99, pitch=-30), fl=Kf(0.14, -0.14, 0.97, pitch=-30),
                R=A([-0.6, 0.7, -0.1], spread=1), L=A([0.6, 0.7, -0.1], spread=1))
    flip = pose(G, spin=[-200, 0, 0], hips=[0, 1.45, 0.1], fr=Kf(-0.3, -0.45, 0.45), fl=Kf(0.3, -0.45, 0.35), R=A([-0.75, 0.2, 0.3]), L=A([0.75, 0.2, 0.3]))
    land = pose(G, spin=[-360, 0, 0], hips=[0, 0.44, 0.0], fr=F(-0.36, 0.3), fl=F(0.36, -0.22), R=A([-0.7, -0.4, 0.3], spread=1), L=A([0.7, -0.4, 0.3], spread=1))
    c['throw'] = timed([K(0, G), K(5 / 60, leap, 'out', 'angry'), K(8 / 60, perch, 'io', 'shout'), K(11 / 60, yankR, 'snap'), K(14 / 60, yankL, 'snap'), K(17 / 60, yankR, 'snap'),
                        K(21 / 60, both, 'io', 'angry'), K(25 / 60, boot, 'acc', 'shout'), K(29 / 60, flip, 'lin', 'shout'), K(33 / 60, land, 'in', 'smirk'), K(38 / 60, pose(G, spin=[-360, 0, 0]), 'io', 'neutral')],
                       phases=S(5, 2, 31), limb='handR', plant=False, fade=0.07, look=0.2)

    # ---- flurry: a tantrum of claws, both sides, never the same twice ---------------------------------------------------
    def flurry(t):
        u = t / (0.26 * 6)
        ph = u * 6 % 6
        i = int(ph); k = ph - i
        right = i % 2 == 0
        hi = [0.14, -0.3, 0.28, -0.1, 0.0, -0.42][i]
        out = math.sin(math.pi * min(1.0, k * 1.15))
        def arm(x, on):
            reach = 0.45 + 0.6 * out if on else 0.42
            return A([x * (0.5 - 0.36 * out if on else 0.66), hi if on else -0.15, reach], e=[1 if x > 0 else -1, -0.5, 0], palm=[-x, 0, 0.6], c=0.15, spread=1)
        side = 1 if right else -1
        return pose(G, hips=[-0.04 * side * out, 0.64 + 0.04 * out, 0.06 + 0.08 * out], hr=[22 * side * out, 22, 0], sp=[8 * side * out, 14, 0], ch=[20 * side * out, 8, 0],
                    hd=[-10 * side * out, -8, 14 * side * math.sin(TAU * k)], R=arm(-1, right), L=arm(1, not right), fr=F(-0.28, 0.42), fl=F(0.3, -0.24, pitch=30))
    c['flurry'] = clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.5, expr='shout', limb='handR', step=1)

    # ---- finisher: winds his arm round like a windmill and delivers one enormous open hand ------------------------------
    w0 = pose(G, hips=[-0.06, 0.62, -0.18], hr=[-40, 12, 0], ch=[-22, 4, 0], hd=[10, -10, 0], R=A([-0.7, -0.45, -0.45], e=[-1, -0.3, -0.3], c=0.1, spread=1), L=A([0.3, -0.1, 0.9], spread=1))
    w1 = pose(w0, hips=[-0.04, 0.82, -0.16], ch=[-20, -10, 0], R=A([-0.75, 0.55, -0.35]), L=A([0.6, -0.2, 0.6]))
    bam = pose(G, hips=[0.02, 0.72, 0.28], hr=[30, 14, 0], sp=[12, 8, 0], ch=[24, 4, 0], hd=[-6, -8, 0], R=A([-0.14, 0.02, 1.08], e=[-1, -0.6, 0], palm=[0, 0, 1], flex=-50, c=0.0, spread=1),
               L=A([0.82, 0.1, -0.45], e=[0.3, -0.4, -1], spread=1), fr=F(-0.24, 0.72, pitch=0), fl=F(0.3, -0.34, pitch=52))
    c['finisher'] = timed([K(0, G), K(8 / 60, w0, 'io', 'angry'), K(15 / 60, w1, 'io', 'shout'), K(20 / 60, bam, 'acc', 'shout'), K(24 / 60, pose(bam, hips=[0.02, 0.7, 0.32], hd=[18, -18, 22]), 'out'),
                           K(31 / 60, bam, 'io'), K(44 / 60, pose(G, hips=[0.04, 0.6, 0.06], ch=[14, 14, 0], hd=[0, -16, -12]), 'io', 'smirk'), K(61 / 60, G, 'io', 'neutral')],
                          phases=S(20, 11, 30), limb='handR', fade=0.09, look=0.4)


def duals(c):
    """What was still shared: powerup, the two specials and the double ultimate."""
    def frac_(x): return x - math.floor(x)

    # ---- powerup: a full tantrum: stomp, stomp, then he screams at the sky --------------------------------------------
    fists = dict(R=A([-0.6, -0.5, 0.2], e=[-1, -0.3, -0.4], c=1), L=A([0.6, -0.5, 0.2], e=[1, -0.3, -0.4], c=1))
    coil = pose(G, hips=[0, 0.46, -0.04], hr=[0, 30, 0], sp=[0, 22, 0], hd=[0, 16, 0], **fists)
    stompL = pose(G, hips=[-0.08, 0.72, 0], hr=[0, 10, 8], fl=F(0.3, -0.1, 0.32), fr=F(-0.28, 0.24), R=A([-0.7, 0.2, 0.25], c=1), L=A([0.5, -0.55, 0.4], c=1), hd=[-10, -8, 10])
    stompR = pose(G, hips=[0.08, 0.72, 0], hr=[0, 10, -8], fr=F(-0.3, 0.24, 0.32), fl=F(0.28, -0.18), L=A([0.7, 0.2, 0.25], c=1), R=A([-0.5, -0.55, 0.4], c=1), hd=[10, -8, -10])
    down = pose(G, hips=[0, 0.5, 0], hr=[0, 26, 0], fr=F(-0.32, 0.26, pitch=0), fl=F(0.32, -0.2, pitch=10), **fists)
    scream = pose(G, hips=[0, 0.8, -0.04], hr=[0, -8, 0], sp=[0, -14, 0], ch=[0, -16, 0], hd=[0, -36, 0], fr=F(-0.34, 0.28, pitch=0), fl=F(0.34, -0.22, pitch=24),
                  R=A([-0.75, 0.35, 0.1], e=[-1, -0.5, 0], c=1), L=A([0.75, 0.35, 0.1], e=[1, -0.5, 0], c=1))
    c['powerup'] = timed([K(0, coil), K(0.09, stompL, 'out', 'angry'), K(0.15, down, 'acc'), K(0.23, stompR, 'out', 'angry'), K(0.3, down, 'acc'),
                          K(0.4, scream, 'out', 'shout'), K(0.48, pose(scream, hd=[14, -34, 12], R=A([-0.7, 0.45, 0.12])), 'io'), K(0.56, pose(scream, hd=[-14, -34, -12], L=A([0.7, 0.45, 0.12])), 'io'),
                          K(0.64, pose(scream, hd=[10, -34, 10]), 'io'), K(0.95, G, 'io', 'angry')], fade=0.07, look=0.2, then='idle', plant=False)

    # ---- the reels: hops up, hauls a lever nobody else sees, cannot bear to look, cannot not look ---------------------
    crouch = pose(G, hips=[0, 0.48, -0.08], hr=[0, 28, 0], R=A([-0.5, -0.7, -0.1]), L=A([0.5, -0.7, -0.1]))
    grab = pose(G, hips=[0, 1.06, 0.02], hr=[0, -4, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, -24, 0], R=A([-0.3, 0.9, 0.35], c=1), L=A([0.55, 0.2, 0.3], spread=1),
                fr=Kf(-0.2, -0.7, 0.2, pitch=40), fl=Kf(0.22, -0.6, -0.3, pitch=40))
    pull = pose(G, hips=[0, 0.4, -0.14], hr=[0, 18, 0], sp=[0, 18, 0], hd=[0, -16, 0], R=A([-0.34, -0.66, 0.55], c=1), L=A([0.4, -0.62, 0.55], c=1), fr=F(-0.32, 0.42, pitch=0), fl=F(0.34, -0.2, pitch=30))
    peek = pose(G, hips=[0, 0.58, 0.0], hr=[0, 18, 0], sp=[0, 10, 0], hd=[0, -26, 0], R=A([0.06, -0.26, 0.72], e=[-1, -0.7, 0], palm=[1, 0, 0], c=0.9), L=A([-0.06, -0.3, 0.7], e=[1, -0.7, 0], palm=[-1, 0, 0], c=0.9))
    keys = [K(0, G), K(6 / 60, crouch, 'io', 'angry'), K(18 / 60, grab, 'out', 'shout'), K(23 / 60, pose(grab, hips=[0, 1.1, 0.02]), 'io'), K(33 / 60, pull, 'acc', 'angry'),
            K(37 / 60, pose(pull, hips=[0, 0.36, -0.15]), 'out')]
    for i, t in enumerate(range(42, 53, 3)):
        s = 1 if i % 2 else -1
        keys.append(K(t / 60, pose(peek, hips=[0.04 * s, 0.58 + 0.04 * (i % 2), 0.0], hd=[14 * s, -26, 10 * s]), 'io', 'neutral'))
    keys += [K(55 / 60, pose(peek, hips=[0, 0.74, 0.02], hd=[0, -30, 0], R=A([-0.6, 0.1, 0.45], spread=1, c=0.1), L=A([0.6, 0.1, 0.45], spread=1, c=0.1)), 'snap', 'shout'), K(64 / 60, G, 'io', 'neutral')]
    c['sig1'] = timed(keys, phases=S(55, 1, 8), limb='handR', fade=0.08, look=0.2, plant=False)

    # ---- table flip: grabs the edge of nothing and heaves it over ----------------------------------------------------
    under = pose(G, hips=[0, 0.44, -0.02], hr=[0, 34, 0], sp=[0, 22, 0], hd=[0, -30, 0], R=A([-0.3, -0.72, 0.66], palm=[0, 1, 0], c=0.7), L=A([0.3, -0.72, 0.66], palm=[0, 1, 0], c=0.7), fr=F(-0.32, 0.3), fl=F(0.32, -0.2))
    heave = pose(G, hips=[0, 0.86, 0.08], hr=[0, -10, 0], sp=[0, -14, 0], ch=[0, -14, 0], hd=[0, -20, 0], R=A([-0.55, 0.62, 0.45], palm=[0, 1, -0.4], c=0.1, spread=1), L=A([0.55, 0.62, 0.45], palm=[0, 1, -0.4], c=0.1, spread=1),
                 fr=F(-0.3, 0.32, pitch=30), fl=F(0.3, -0.18, pitch=50))
    c['sig2'] = timed([K(0, G), K(8 / 60, under, 'io', 'angry'), K(14 / 60, heave, 'acc', 'shout'), K(18 / 60, pose(heave, hips=[0, 0.9, 0.06], R=A([-0.6, 0.66, 0.2]), L=A([0.6, 0.66, 0.2])), 'out'),
                       K(28 / 60, pose(G, hd=[-24, -4, 12], R=A([-0.7, -0.2, 0.35], c=0.1, spread=1), L=A([0.7, -0.2, 0.35], c=0.1, spread=1)), 'io', 'smirk'), K(39 / 60, G, 'io', 'neutral')],
                      phases=S(14, 4, 21), limb='handR', fade=0.06, look=0.4)

    # ---- the double ultimate ------------------------------------------------------------------------------------------
    rub = pose(G, hips=[0, 0.58, -0.04], hr=[0, 26, 0], hd=[0, -22, 0], R=A([0.16, -0.36, 0.66], e=[-1, -0.5, 0], palm=[1, 0, 0], c=0.1), L=A([-0.16, -0.36, 0.66], e=[1, -0.5, 0], palm=[-1, 0, 0], c=0.1))
    keys = [K(0, G), K(5 / 60, rub, 'out', 'smirk')]
    for i, t in enumerate(range(8, 21, 3)):
        s = 1 if i % 2 else -1
        keys.append(K(t / 60, pose(rub, R=A([0.16, -0.36 + 0.07 * s, 0.66 + 0.05 * s]), L=A([-0.16, -0.36 - 0.07 * s, 0.66 - 0.05 * s]), hd=[8 * s, -22, 6 * s]), 'lin', 'smirk'))
    keys += [K(26 / 60, coil, 'io', 'angry'), K(31 / 60, scream, 'acc', 'shout'), K(40 / 60, pose(scream, hd=[8, -32, 8]), 'io', 'shout')]
    c['dualCharge'] = timed(keys, fade=0.08, look=0.6, plant=False)

    # mashing for his life: hands hammering at chest height, head pushed in, feet giving ground one at a time
    def lock(t):
        w = TAU * t / (130 / 60)
        m = w * 17                       # the fingers: fast
        j = sin(w * 13) * sin(w * 7)
        def arm(x, ph):
            up = max(0.0, sin(m + ph))
            return A([x * 0.34 + 0.03 * sin(w * 9 + ph), -0.3 + 0.16 * up, 0.78 - 0.04 * up], e=[1 if x > 0 else -1, -0.6, -0.1], palm=[0, -1, 0], c=[0.25, 0.45], spread=1)
        return pose(G, hips=[0.04 * sin(w * 3), 0.62 + 0.03 * sin(w * 8), 0.0 + 0.05 * sin(w * 2)], hr=[8 * sin(w * 4), 26, 0], sp=[0, 20 + 5 * sin(w * 6), 0], ch=[10 * sin(w * 4 - 0.6), 12, 0],
                    hd=[14 * sin(w * 5), -22 + 7 * sin(w * 11), 12 * j], R=arm(-1, 0.0), L=arm(1, math.pi),
                    fr=F(-0.3, 0.22 - 0.05 * max(0.0, sin(w * 2)), 0.06 * max(0.0, sin(w * 4)), pitch=4), fl=F(0.32, -0.34 - 0.05 * max(0.0, sin(w * 2 + 2)), 0.05 * max(0.0, sin(w * 4 + 2)), pitch=30))
    c['dualLock'] = clip(cyc=lock, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.8, step=1)

    # the world goes white: he shields his big head and is blown back onto his heels
    shield = pose(G, hips=[0, 0.6, -0.16], hr=[0, -10, 0], sp=[0, -8, 0], ch=[0, -8, 0], hd=[34, 4, -10], R=A([-0.3, 0.32, 0.86], e=[-1, -0.2, 0], palm=[0, 0, 1], c=0.05, spread=1),
                  L=A([0.34, 0.12, 0.86], e=[1, -0.4, 0], palm=[0, 0, 1], c=0.05, spread=1), fr=F(-0.3, 0.2, pitch=-20), fl=F(0.32, -0.34))
    blown = pose(shield, hips=[0, 0.7, -0.28], hr=[0, -28, 0], hd=[46, -10, -18], R=A([-0.72, 0.5, 0.45], spread=1), L=A([0.72, 0.1, 0.45], spread=1), fr=F(-0.3, 0.32, 0.26), fl=F(0.32, -0.3, 0.05))
    c['dualBreak'] = timed([K(0, pose(G, hips=[0, 0.6, 0.04])), K(8 / 60, shield, 'out', 'hurt'), K(20 / 60, pose(shield, hips=[0.04, 0.58, -0.18], hd=[26, 6, -4]), 'io'),
                            K(32 / 60, blown, 'acc', 'shout'), K(50 / 60, pose(blown, hips=[0, 0.86, -0.3], spin=[-22, 0, 0]), 'out', 'shout')], fade=0.06, look=0.2, plant=False)

    # swimming in nothing, grabbing at his hair
    def fall(t):
        w = TAU * t / (70 / 60)
        return pose(G, hips=[0.05 * sin(w), 0.95 + 0.05 * sin(2 * w), 0], spin=[-18 + 14 * sin(w), 12 * sin(w - 1), 10 * sin(w - 2)], hr=[10 * sin(w), -8, 0], sp=[0, -8, 0], ch=[0, -6, 0],
                    hd=[16 * sin(2 * w), -16, 14 * sin(w - 0.7)], R=A([-0.66 + 0.1 * sin(2 * w), 0.3 + 0.4 * sin(2 * w), 0.3 + 0.3 * cos(2 * w)], c=0.1, spread=1),
                    L=A([0.66 - 0.1 * sin(2 * w + 2), 0.3 + 0.4 * sin(2 * w + 2.4), 0.3 + 0.3 * cos(2 * w + 2.4)], c=0.1, spread=1),
                    fr=Kf(-0.26, -0.62 + 0.16 * sin(2 * w), 0.3 + 0.3 * cos(2 * w), pitch=30), fl=Kf(0.26, -0.62 - 0.16 * sin(2 * w), 0.3 - 0.3 * cos(2 * w), pitch=30))
    c['dualFall'] = clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='hurt', look=0.3, step=2)

    # lands on all fours, nose first, then shakes it off
    air = pose(G, hips=[0, 0.86, 0], hr=[0, 14, 0], fr=Kf(-0.3, -0.6, 0.3), fl=Kf(0.3, -0.55, -0.1), R=A([-0.7, 0.35, 0.3], spread=1), L=A([0.7, 0.35, 0.3], spread=1))
    splat = pose(G, hips=[0, 0.32, 0.02], hr=[0, 44, 0], sp=[0, 24, 0], ch=[0, 14, 0], hd=[0, 6, 0], fr=F(-0.42, 0.22, pitch=0), fl=F(0.42, -0.26, pitch=30),
                 R=A([-0.62, -0.62, 0.6], e=[-1, 0.3, 0], palm=[0, -1, 0], c=0.1, spread=1), L=A([0.62, -0.62, 0.6], e=[1, 0.3, 0], palm=[0, -1, 0], c=0.1, spread=1))
    c['dualLand'] = timed([K(0, air), K(8 / 60, splat, 'in', 'hurt'), K(14 / 60, pose(splat, hips=[0, 0.27, 0.06], hd=[0, 16, 0]), 'out'), K(20 / 60, pose(splat, hd=[28, -6, 20]), 'io', 'closed'),
                           K(25 / 60, pose(splat, hd=[-28, -6, -20]), 'io', 'closed'), K(30 / 60, pose(splat, hips=[0, 0.42, 0], hd=[14, -16, 10]), 'io', 'angry'), K(40 / 60, G, 'io', 'neutral')],
                          fade=0.06, look=0.3, plant=False)


# ---- contact: fully out a tick and a half early (the picture freezes on the pose it had when the blow landed), and on
# the other body: the measured offsets bring the striking thing in from the camera side, to its height and distance.
# TOUCH[move]: z = hips and front foot forward (m); y = hips up; R = right hand (arm lengths x, y, z); d = weapon direction;
# grip = left hand on the shaft (m ahead); foot = striking foot (leg lengths); at_hit = only on the contact itself
def touching(c):
    front = FR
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
            for f, share in ((front, t_.get('step', 1.0)), (FR if front == FL else FL, 0.3)):
                p[f + 2] += dz * share * (1 - p[f + 7])
            if k[0] <= S_ + 0.001 or not t_.get('at_hit'):
                for j, v in enumerate(t_.get('R', (0, 0, 0))): p[HRH + j] += v
                if 'd' in t_: p[WR], p[WR + 1], p[WR + 2] = t_['d']
                for j, v in enumerate(t_.get('foot', (0, 0, 0))): p[FR + 8 + j] += v
            if 'grip' in t_ and p[TWO] > 0.5: p[LPOS] = t_['grip']
            k[1] = p
        clip_['keys'] = [tuple(k) for k in keys]
        if 'plant' in t_: clip_['plant'] = t_['plant']


TOUCH = dict(
    jab=dict(z=0.46, step=1.2, plant=False, y=0.16, R=(0.04, 0.26, 0.04), d=(0.0, 0.14, 1.0)),
    cross=dict(z=0.4, step=1.2, plant=False, y=0.12, R=(0.04, 0.24, 0.02), d=(-0.04, 0.16, 1.0)),
    jabC=dict(z=0.36, y=0.08, R=(0.02, 0.4, 0.04)),
    crossC=dict(z=0.34, y=0.36, step=1.2, plant=False),
    roundhouse=dict(z=0.6, foot=(0.02, 0.22, 0.06)),
    sweep=dict(z=0.7),
    axekick=dict(z=0.75, foot=(0.0, 0.4, 0.2)),
    heavy=dict(z=0.55, y=0.12, R=(0.02, 0.34, 0.02), d=(0.0, 0.16, 1.0), at_hit=True),
    uppercut=dict(z=0.75, y=0.12),
    airPunch=dict(z=0.45, R=(0.0, -0.4, 0.06)),
    airKick=dict(z=0.55, foot=(0.0, -0.22, 0.04)),
    airSpike=dict(z=0.6, y=-0.5),
)


def moves():
    c = {}
    normals(c)
    extras(c)
    ultimate(c)
    specials(c)
    duals(c)
    touching(c)
    # the big blow: the shared reaction, but the peak is taken over four ticks, not two: on a body this small the hands
    # crossed 60 cm in one frame as the freeze let go
    c['hitHeavy'] = dict(shared('jackpot', 'hitHeavy'))
    keys = list(c['hitHeavy']['keys'])
    keys[1] = (0.13, keys[1][1], 'out', keys[1][3])
    c['hitHeavy']['keys'] = keys
    return c
