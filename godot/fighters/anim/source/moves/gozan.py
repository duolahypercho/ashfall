# GOZAN, the stone giant, 2.45 m. A walking landslide: slow to start, nothing stops it, everything comes out of the hips
# and the ground. He is stone: a few large joints, a calm head, eyes that close between blows.
# The posing tools (hands in model metres, one solved key per frame) are at the top of enma.py.
from kit import *
from enma import fix, P, move, beats, T, resolved, clip, dense, solve_frames, mix, turn
from poses import HD, CH, SP, FL, FR


def moves():
    g = fix('gozan', pose(stance('gozan'), W=dict(two=0.011, lpos=0.0)), armed=False)
    Q = lambda base=None, **kw: P('gozan', g if base is None else base, **kw)
    M = lambda frames, steps, **o: move(g, frames, steps, fid='gozan', lead=2.0, **o)
    c = {}
    FIST = dict(c=[0.85, 0.9], spread=0)
    PALM = dict(c=[0.05, 0.15], spread=0.4)

    # J: a straight stone fist over the top of the shoulder mass: it leaves the hulk and hangs out in front of the face,
    # clear against the sky from the fight camera
    load = Q(hips=[-0.04, 0.80, -0.06], hr=[18, -2, 0], sp=[12, -4, 0], ch=[14, -6, 0], hd=[-26, -4, 0],
             R=dict(e=[-1, -0.2, -0.8], palm=[0, -1, 0.2], **FIST), R_=(-0.95, 2.05, -0.35), L_=(0.60, 1.60, 0.62),
             fr=dict(p=[-0.46, 0.14, 0.52], pitch=12, knee=[-0.6, 0, 0]), fl=dict(knee=[0.3, 0, 0]))
    shove = Q(hips=[0.02, 0.83, 0.58], hr=[16, -4, 0], sp=[6, -8, 0], ch=[8, -10, 0], hd=[-28, -6, 0],
              R=dict(e=[-1, -1, 0], palm=[0, -1, 0], **FIST), R_=(-0.66, 1.72, 1.73), L_=(0.80, 1.20, 0.30),
              fr=dict(p=[-0.50, 0, 0.86], pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.46, 0, 0.14], pitch=30, yaw=44, knee=[0.2, 0, 0]))
    c['jab'] = M((7, 3, 12), [(4, load, 'io', 'angry'), (7, shove, 'acc'), (10, Q(shove, hips=[0.02, 0.83, 0.61], R_=(-0.66, 1.70, 1.78)), 'out'),
                              (16, mix(shove, g, 0.5), 'io', 'neutral')], limb='handR', expr='angry')

    # J J: an overhand slab of a fist with the other arm, high and far out in front of the face, the chest open to the camera
    wind = Q(hips=[0.03, 0.82, -0.10], hr=[22, -4, -4], sp=[10, -6, -3], ch=[12, -8, -4], hd=[-24, -4, 0],
             L=dict(e=[1, 0.2, -0.6], palm=[0, -0.3, 1], **FIST), L_=(0.95, 2.48, -0.30), R_=(-0.60, 1.45, 0.55), fr=dict(p=[-0.46, 0.14, 0.52], pitch=12, knee=[-0.6, 0, 0]), fl=dict(knee=[0.3, 0, 0]))
    chop = Q(hips=[0.0, 0.81, 0.36], hr=[-22, 2, 0], sp=[-10, 0, 0], ch=[-14, -2, 0], hd=[-16, -4, 0],
             L=dict(e=[1, 0.5, 0], palm=[0, -1, 0.2], **FIST), L_=(0.02, 2.02, 1.33), R_=(-1.00, 1.20, -0.30),
             fr=dict(p=[-0.50, 0, 0.68], pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.44, 0, -0.14], pitch=38, yaw=36, knee=[0.2, 0, 0]))
    low = Q(chop, hips=[0.0, 0.78, 0.38], ch=[-16, 4, 0], L_=(-0.15, 1.55, 1.45))
    c['cross'] = M((9, 4, 15), [(5, wind, 'io', 'angry'), (9, chop, 'acc'), (13, low, 'out'), (20, mix(low, g, 0.5), 'io', 'neutral')], limb='handL', expr='angry')

    # the same two from close up (the rules play them under 1.25 m): a short step, the fist stops at the body
    stay = dict(fr=dict(p=[-0.50, 0, 0.56], pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.44, 0, -0.24], pitch=24, yaw=44, knee=[0.2, 0, 0]))
    shoveC = Q(shove, hips=[0.02, 0.80, 0.10], R_=(-0.50, 1.70, 1.15), **stay)
    c['jabC'] = M((7, 3, 12), [(4, load, 'io', 'angry'), (7, shoveC, 'acc'), (10, Q(shoveC, R_=(-0.50, 1.68, 1.18)), 'out'), (16, mix(shoveC, g, 0.5), 'io', 'neutral')],
                  limb='handR', expr='angry')
    chopC = Q(chop, hips=[0.0, 0.81, 0.08], L_=(-0.05, 1.75, 1.05), **stay)
    c['crossC'] = M((9, 4, 15), [(5, wind, 'io', 'angry'), (9, chopC, 'acc'), (13, Q(chopC, L_=(-0.20, 1.40, 1.05)), 'out'), (20, mix(chopC, g, 0.5), 'io', 'neutral')],
                   limb='handL', expr='angry')

    # K: a short stomp kick: the knee comes up like a rock being lifted, the flat sole pushes through
    KN = [0, 0.4, 1]
    up = Q(hips=[0.14, 0.78, -0.06], hr=[-6, -6, 6], ch=[-4, 4, -4], hd=[0, 6, 0], R_=(-1.05, 1.55, 0.15), L_=(1.05, 1.60, 0.20),
           fr=dict(k=[-0.06, -0.36, 0.34], pitch=-4, knee=KN), fl=dict(p=[0.30, 0, -0.20], yaw=44, pitch=0))
    stomp = Q(hips=[0.12, 0.76, -0.09], hr=[12, -18, 6], sp=[4, -6, 0], ch=[4, -2, -4], hd=[0, 14, 0], R_=(-1.0, 1.35, -0.45), L_=(1.10, 1.45, -0.20),
              fr=dict(k=[-0.02, -0.30, 0.90], pitch=-24, knee=KN), fl=dict(p=[0.32, 0, -0.12], yaw=54, pitch=0))
    down = Q(hips=[0.0, 0.66, 0.20], hr=[0, 12, 0], sp=[0, 8, 0], ch=[0, 6, 0], R_=(-0.90, 1.20, 0.20), L_=(0.90, 1.25, 0.25),
             fr=dict(p=[-0.38, 0, 0.74], pitch=0), fl=dict(p=[0.40, 0, -0.30], pitch=16))
    c['roundhouse'] = M((13, 5, 20), [(8, up, 'io', 'angry'), (13, stomp, 'acc'), (18, Q(stomp, hips=[0.12, 0.76, -0.06]), 'out'),
                                      (24, down, 'in'), (29, Q(down, hips=[0, 0.63, 0.20]), 'out', 'closed')], limb='footR')

    # S+K: a slap on the ground. The palm goes up, the mountain kneels into it
    high = Q(hips=[0.02, 0.82, -0.04], hr=[-20, -8, -4], sp=[-6, -10, 0], ch=[-8, -10, 0], hd=[0, 14, 0],
             R=dict(e=[-1, 0, -0.5], palm=[0, -0.3, 1], **PALM), R_=(-0.85, 2.55, 0.05), L_=(0.75, 1.45, 0.45))
    slap = Q(hips=[-0.04, 0.50, 0.24], hr=[4, 44, 14], sp=[2, 28, 8], ch=[2, 18, 6], hd=[0, 4, 0],
             R=dict(e=[-1, 0.4, -0.2], palm=[0, -1, 0.2], flex=-55, **PALM), R_=(-0.22, 0.20, 1.14), L=dict(e=[1, 0.3, -0.3]), L_=(0.82, 0.92, 0.28),
             fr=dict(p=[-0.42, 0, 0.60], pitch=0), fl=dict(p=[0.44, 0, -0.40], pitch=36))
    c['sweep'] = M((14, 5, 25), [(9, high, 'io', 'angry'), (14, slap, 'acc'), (19, Q(slap, hips=[-0.04, 0.485, 0.245]), 'out'),
                                 (28, slap, 'io', 'closed'), (36, mix(slap, g, 0.6), 'io', 'neutral')], limb='handR', look=0.4)

    # S+L: both palms scoop up from between the feet, as if lifting a rock into the sky
    squat = Q(hips=[0, 0.46, -0.06], hr=[0, 34, 0], sp=[0, 20, 0], ch=[0, 12, 0], hd=[0, -4, 0],
              R=dict(e=[-1, 0, -0.6], palm=[0, 0.3, 1], flex=-20, **PALM), L=dict(e=[1, 0, -0.6], palm=[0, 0.3, 1], flex=-20, **PALM),
              R_=(-0.66, 0.50, 0.28), L_=(0.66, 0.50, 0.28), fr=dict(p=[-0.50, 0, 0.68], knee=[-0.4, 0, 0]), fl=dict(p=[0.48, 0, -0.08], knee=[0.3, 0, 0]))
    scoop = Q(squat, hips=[0, 0.64, 0.06], hr=[0, 24, 0], sp=[0, 14, 0], R_=(-0.42, 0.62, 0.90), L_=(0.42, 0.62, 0.90))
    lift = Q(hips=[0, 0.82, 0.46], hr=[16, 4, 0], sp=[0, -10, 0], ch=[0, -12, 0], hd=[0, -6, 0],
             R=dict(e=[-1, -0.6, 0], palm=[0.5, 1, 0.2], flex=-8, **PALM), L=dict(e=[1, -0.6, 0], palm=[-0.5, 1, 0.2], flex=-8, **PALM),
             R_=(-0.02, 1.38, 1.20), L_=(0.30, 1.38, 1.20), fr=dict(p=[-0.50, 0, 0.68], pitch=12, knee=[-0.4, 0, 0]), fl=dict(p=[0.48, 0, -0.08], pitch=34, knee=[0.3, 0, 0]))
    heaven = Q(lift, hips=[0, 0.90, 0.16], sp=[0, -16, 0], ch=[0, -18, 0], hd=[0, -16, 0], R_=(-0.60, 2.65, 0.30), L_=(0.60, 2.65, 0.30))
    c['uppercut'] = M((12, 5, 26), [(6, squat, 'io', 'angry'), (9, scoop, 'in'), (12, lift, 'lin'), (17, heaven, 'out'), (24, Q(heaven, hips=[0, 0.88, 0.16]), 'io'),
                                    (33, Q(mix(heaven, g, 0.55), R_=(-0.95, 1.65, 0.40), L_=(0.95, 1.65, 0.40)), 'io', 'neutral')], limb='handR', look=0.3)

    # forward+K: the belly drop. Up on the toes, then the whole mountain falls forward, belly first
    sink = Q(hips=[0, 0.60, -0.10], hr=[0, 22, 0], sp=[0, 12, 0], ch=[0, 8, 0], R_=(-0.80, 0.85, -0.25), L_=(0.80, 0.85, -0.25))
    rear = Q(hips=[0, 0.98, 0.02], hr=[0, -8, 0], sp=[0, -12, 0], ch=[0, -14, 0], hd=[0, -4, 0], R_=(-1.05, 2.45, 0.05), L_=(1.05, 2.45, 0.05),
             fr=dict(p=[-0.34, 0.06, 0.46], pitch=36), fl=dict(p=[0.38, 0.04, -0.22], pitch=48))
    crash = Q(hips=[0, 0.56, 0.44], hr=[0, -16, 0], sp=[0, -18, 0], ch=[0, -14, 0], hd=[0, 6, 0], R_=(-1.20, 1.00, -0.20), L_=(1.20, 1.00, -0.20),
              fr=dict(p=[-0.44, 0, 0.84], pitch=0, yaw=-24), fl=dict(p=[0.46, 0, -0.14], pitch=40, yaw=50))
    c['axekick'] = M((21, 5, 21), [(10, sink, 'io', 'angry'), (17, rear, 'out', 'shout'), (21, crash, 'acc'), (25, Q(crash, hips=[0, 0.52, 0.46]), 'out'),
                                   (33, Q(crash, hips=[0, 0.56, 0.42], hd=[0, 2, 0]), 'io', 'closed'), (40, mix(crash, g, 0.65), 'io', 'neutral')], limb='body', look=0.4)

    # L: the maul grows out of the ground under his hand; he drags it free, swings it round and lets the earth take it back
    stoop = Q(hips=[-0.04, 0.50, 0.04], hr=[-10, 36, 6], sp=[-4, 20, 4], ch=[-4, 10, 0], hd=[0, 6, 0], grip=(-0.82, 0.92, 0.55), aim=(-0.95, -0.2, 0.75),
              R=dict(**FIST), L=dict(e=[1, 0.3, -0.4]), L_=(0.80, 0.90, 0.30), fr=dict(p=[-0.42, 0, 0.56]), fl=dict(p=[0.44, 0, -0.38], pitch=24))
    tear = Q(hips=[-0.04, 0.68, -0.04], hr=[-26, 12, 0], sp=[-8, 8, 0], ch=[-8, 4, 0], hd=[0, 8, 0], grip=(-0.90, 1.30, 0.30), aim=(-1.7, 1.0, 1.0),
             L_=(0.55, 1.25, 0.55))
    wound = Q(hips=[-0.08, 0.70, -0.14], hr=[-44, 2, -4], sp=[-14, -4, 0], ch=[-18, -6, 0], hd=[0, 8, 0], grip=(-0.72, 1.80, -0.02), aim=(-1.5, 2.7, -0.9), lg=True,
              L=dict(**FIST), fr=dict(p=[-0.38, 0, 0.44]), fl=dict(p=[0.42, 0, -0.36], pitch=20))
    deeper = Q(wound, hips=[-0.10, 0.67, -0.17], hr=[-50, 4, -5], grip=(-0.76, 1.80, -0.14), aim=(-1.35, 2.55, -1.2), lg=True)
    drive = Q(hips=[0.0, 0.66, 0.08], hr=[-24, 10, 0], sp=[-8, 8, 0], ch=[-8, 8, 0], hd=[0, 8, 0], grip=(-0.92, 1.80, 0.58), aim=(-1.9, 2.4, 1.3), L_=(0.55, 1.45, 0.70),
              fr=dict(p=[-0.38, 0, 0.68], pitch=0), fl=dict(p=[0.42, 0, -0.34], pitch=26, yaw=40))
    hit = Q(hips=[0.02, 0.58, 0.22], hr=[14, 24, 3], sp=[6, 18, 0], ch=[6, 12, 0], hd=[0, 6, 0], grip=(-0.42, 1.32, 0.78), aim=(-0.2, 0.85, 1.9), lg=True,
            fr=dict(p=[-0.40, 0, 0.74], pitch=0), fl=dict(p=[0.44, 0, -0.34], pitch=40, yaw=30))
    bite = Q(hit, hips=[0.03, 0.51, 0.24], hr=[24, 30, 3], grip=(-0.78, 1.24, 1.02), aim=(-0.6, 0.14, 2.2), L_=(0.62, 1.15, 0.70))
    drag_ = Q(bite, hips=[0.03, 0.50, 0.22], hr=[34, 28, 3], grip=(-0.66, 1.16, 1.06), aim=(0.4, 0.12, 2.2), L_=(0.66, 1.10, 0.55))
    haul = Q(hips=[0.0, 0.64, 0.06], hr=[8, 16, 0], sp=[0, 8, 0], ch=[0, 4, 0], grip=(-0.55, 1.15, 0.65), aim=(-0.3, 0.1, 1.7), L_=(0.62, 1.20, 0.55))
    c['heavy'] = M((21, 5, 23), [(7, stoop, 'io', 'angry'), (11, tear, 'io'), (15, wound, 'io'), (17, deeper, 'io'), (19, drive, 'in'), (21, hit, 'lin'),
                                 (25, bite, 'out'), (31, drag_, 'io', 'closed'), (39, haul, 'io', 'neutral')], limb='weapon', look=0.3,
                   hold=[[0.0, {'weaponR': ''}], [T(7), {'weaponR': 'stone_maul'}], [T(42), {'weaponR': ''}]])

    # ---- in the air: a boulder with arms ----
    air = Q(hips=[0, 0.90, 0.0], hr=[0, 8, 0], sp=[0, 6, 0], ch=[0, 6, 0], R_=(-0.95, 1.55, 0.30), L_=(0.95, 1.55, 0.30),
            fr=dict(k=[-0.14, -0.55, 0.28], pitch=20, knee=[0, 0, 1]), fl=dict(k=[0.18, -0.62, -0.16], pitch=44, knee=[0, 0, 1]))
    A = lambda frames, steps, **o: move(air, frames, steps, fid='gozan', lead=2.0, plant=False, **o)

    # air J: a hammer fist
    cock = Q(air, hr=[28, -6, 0], ch=[16, -10, 0], hd=[-24, 6, 0], R=dict(**FIST), R_=(-0.90, 2.60, -0.45), L_=(0.60, 1.70, 0.70))
    hammer = Q(air, hips=[0, 0.74, 0.30], hr=[-6, 30, 0], sp=[-4, 16, 0], ch=[-4, 12, 0], hd=[0, -6, 0], R=dict(e=[-1, 0.2, 0], **FIST),
               R_=(-0.22, 0.44, 1.22), L_=(1.05, 1.70, -0.25))
    c['airPunch'] = A((8, 5, 12), [(4, cock, 'io', 'angry'), (8, hammer, 'acc'), (13, Q(hammer, R_=(-0.22, 0.36, 1.14)), 'out'), (18, mix(hammer, air, 0.55), 'io')],
                      limb='handR', look=0.4)

    # air K: one whole sole, straight down and forward
    tuck = Q(air, hips=[0, 0.90, -0.04], hr=[-6, -8, 0], R_=(-1.10, 1.95, 0.10), L_=(1.10, 1.95, 0.10), fr=dict(k=[-0.10, -0.24, 0.34], knee=[0, 0.4, 1]),
             fl=dict(k=[0.18, -0.36, 0.08]))
    stamp = Q(air, hips=[0, 0.92, 0.08], hr=[10, -22, 0], sp=[4, -4, 0], ch=[4, 8, 0], hd=[0, 18, 0], R_=(-1.15, 1.60, -0.35), L_=(1.15, 1.75, -0.20),
              fr=dict(k=[-0.06, -0.54, 0.80], pitch=-14, knee=[0, 0.4, 1]), fl=dict(k=[0.20, -0.44, -0.34], pitch=50))
    c['airKick'] = A((10, 5, 14), [(6, tuck, 'io', 'angry'), (10, stamp, 'acc'), (15, Q(stamp, hips=[0, 0.92, 0.11]), 'out'), (21, mix(stamp, air, 0.6), 'io')],
                     limb='footR', look=0.4)

    # air L: he curls into a boulder and drops, both fists together in front of him
    rise = Q(air, hips=[0, 0.94, -0.08], hr=[0, -16, 0], sp=[0, -14, 0], ch=[0, -14, 0], hd=[0, 8, 0], R=dict(**FIST), L=dict(**FIST),
             R_=(-0.78, 2.60, 0.05), L_=(0.78, 2.60, 0.05), fr=dict(k=[-0.14, -0.34, 0.20], pitch=30), fl=dict(k=[0.18, -0.34, -0.10], pitch=40))
    rock = Q(air, hips=[0, 0.84, 0.10], hr=[0, 34, 0], sp=[0, 24, 0], ch=[0, 18, 0], hd=[0, 14, 0], R=dict(e=[-1, 0.3, 0], **FIST), L=dict(e=[1, 0.3, 0], **FIST),
             R_=(-0.22, 0.95, 0.94), L_=(0.22, 0.95, 0.94), fr=dict(k=[-0.18, -0.46, 0.20], pitch=30), fl=dict(k=[0.22, -0.46, -0.24], pitch=50))
    c['airSpike'] = A((15, 5, 20), [(9, rise, 'io', 'angry'), (11, Q(rise, hips=[0, 0.95, -0.09]), 'io'), (15, rock, 'acc'),
                                    (20, Q(rock, hips=[0, 0.82, 0.11], R_=(-0.22, 0.90, 0.80), L_=(0.22, 0.90, 0.80)), 'out'),
                                    (30, mix(rock, air, 0.5), 'io', 'closed')], limb='body', look=0.3)

    # the command throw: arms wide, both hands close on them (0.8 m away), squeeze, rear back, hurl them down and away
    open_ = Q(hips=[0, 0.74, 0.02], hr=[0, -4, 0], ch=[0, -8, 0], R=dict(**PALM), L=dict(**PALM), R_=(-1.30, 1.95, 0.45), L_=(1.30, 1.95, 0.45))
    near_ = dict(fr=dict(p=[-0.44, 0, 0.66], pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.46, 0, -0.20], pitch=24, knee=[0.3, 0, 0]))
    CL = dict(e=[1, 0.3, 0], palm=[-1, 0, 0.1], c=[0.5, 0.6])
    CR = dict(e=[-1, -0.6, 0], palm=[1, 0, 0.3], c=[0.5, 0.6])
    clamp_ = Q(**near_, hips=[0, 0.80, 0.14], hr=[-18, 2, 0], sp=[-6, 0, 0], ch=[-10, -2, 0], hd=[-10, -4, 0], L=CL, R=CR, L_=(0.12, 1.55, 1.15), R_=(-0.55, 1.05, 0.92))
    squeeze = Q(clamp_, hips=[0, 0.77, 0.14], L_=(0.08, 1.48, 1.12), R_=(-0.50, 1.02, 0.90))
    rear_ = Q(clamp_, hips=[0, 0.90, 0.02], hr=[-18, -8, 0], sp=[-6, -10, 0], ch=[-10, -12, 0], L_=(0.14, 1.62, 1.02), R_=(-0.56, 1.22, 0.86))
    hurl = Q(**near_, hips=[0, 0.70, 0.26], hr=[-16, 16, 0], sp=[-6, 10, 0], ch=[-8, 6, 0], hd=[-8, 0, 0], L=dict(e=[1, 0.4, 0], palm=[0, -0.6, 1], **PALM),
             R=dict(e=[-1, -0.4, 0], palm=[0, -0.2, 1], **PALM), L_=(0.20, 1.20, 1.35), R_=(-0.66, 0.95, 1.05))
    st = [(0, g, 'io'), (7, open_, 'io'), (12, clamp_, 'acc'), (18, squeeze, 'out'), (25, rear_, 'io'), (32, hurl, 'acc'), (37, Q(hurl, hips=[0, 0.68, 0.28]), 'out'),
          (45, hurl, 'io'), (53, g, 'io')]
    throw = clip(keys=dense(solve_frames('gozan', st, 53, hold_ends=False), [(0, 'angry'), (32, 'shout'), (53, 'neutral')]), dur=T(53),
                 phases=(T(12), T(3), T(38)), limb='handR', fade=0.07, look=0.4)
    c['sig1'] = throw
    c['throw'] = throw

    c.update(ultimate(g, Q))

    def heads_up(a):
        a[HD + 1] -= 6; a[CH + 1] -= 8; a[SP + 1] -= 4
    for name in ('idle', 'walkF', 'walkB', 'run'):
        c[name] = resolved('gozan', name, tweak=heads_up)
    for name in ('sidestep', 'sig2', 'flurry', 'finisher', 'ultCharge', 'getup', 'land', 'dualLock', 'dualCharge', 'hitHigh', 'hitLow', 'fireball', 'ultSlam',
                 'beamFire', 'teleport', 'powerup'):
        stand_up = None
        if name in ('dualLock', 'finisher'):
            def stand_up(a):
                a[1] += 0.14; a[FL] += 0.14; a[FR] -= 0.14
        c[name] = resolved('gozan', name, tweak=stand_up, **(dict(plant=False) if name == 'dualLock' else {}))
    c['turn'] = turn('gozan', pose(g), 38)
    return c


# ---- DAISANGO ---------------------------------------------------------------------------------------------------------
def ultimate(g, Q):
    c = {}
    FIST = dict(c=[0.85, 0.9], spread=0)
    PALM = dict(c=[0.05, 0.15], spread=0.5)
    GRIP = dict(c=[0.4, 0.55], spread=0.7)
    B = lambda keys, t, **o: beats(keys, t, fid='gozan', **o)

    # entry: the hand goes up slowly, comes down all at once; far away, stone closes on their feet
    high = Q(hips=[0.03, 0.84, -0.06], hr=[-22, -10, -4], sp=[-8, -10, 0], ch=[-10, -12, 0], hd=[0, 10, 0],
             R=dict(e=[-1, 0, -0.5], palm=[0, -0.3, 1], **PALM), R_=(-0.82, 2.62, -0.02), L_=(0.82, 1.55, 0.45))
    slam = Q(hips=[-0.05, 0.54, 0.16], hr=[14, 36, 10], sp=[6, 26, 6], ch=[8, 14, 4], hd=[0, -6, 0],
             R=dict(e=[-1, 0.4, -0.2], palm=[0, -1, 0.2], flex=-55, **PALM), R_=(-0.48, 0.34, 1.05), L=dict(e=[1, 0.3, -0.3], **PALM), L_=(0.82, 0.92, 0.28),
             fr=dict(p=[-0.52, 0, 0.66], yaw=-30, pitch=0, knee=[-0.3, 0, 0]), fl=dict(p=[0.52, 0, -0.44], pitch=36, knee=[0.3, 0, 0]))
    c['ultIn'] = B([(0, g), (9, high, 'io', 'angry'), (12, Q(high, hips=[0.04, 0.85, -0.07]), 'io'), (16, slam, 'acc', 'shout')], 16, hits=16, limb='handR')

    # two walls: the arms open as wide as they go, then the mountain closes them
    rise = Q(hips=[0, 0.70, 0.04], hr=[-16, 12, 0], sp=[-6, 6, 0], ch=[-6, 2, 0], hd=[0, 4, 0], R=dict(**PALM), L=dict(**PALM),
             R_=(-1.05, 1.45, 0.35), L_=(1.05, 1.45, 0.35), fr=dict(p=[-0.42, 0, 0.52]), fl=dict(p=[0.44, 0, -0.38], pitch=10))
    wide = Q(hips=[0, 0.80, -0.04], hr=[-24, -4, 0], sp=[-8, -6, 0], ch=[-10, -8, 0], hd=[14, -4, 0],
             R=dict(e=[0, -0.4, -1], palm=[1, 0, 0.2], flex=-30, **PALM), L=dict(e=[0, -0.4, -1], palm=[-1, 0, 0.2], flex=-30, **PALM),
             R_=(-1.45, 2.10, 0.05), L_=(1.45, 2.10, 0.05))
    wider = Q(wide, hips=[0, 0.82, -0.06], ch=[-10, -13, 0], R_=(-1.42, 2.22, -0.18), L_=(1.42, 2.22, -0.18))
    clap = Q(hips=[0, 0.64, 0.16], hr=[-28, 12, 0], sp=[-8, 8, 0], ch=[-8, 6, 0], hd=[12, 8, 0],
             R=dict(e=[-1, -0.2, 0], palm=[1, 0, 0], flex=0, **PALM), L=dict(e=[1, -0.2, 0], palm=[-1, 0, 0], flex=0, **PALM),
             R_=(-0.22, 1.54, 1.02), L_=(0.22, 1.54, 1.02), fr=dict(p=[-0.42, 0, 0.62]), fl=dict(p=[0.44, 0, -0.38], pitch=22))
    press = Q(clap, hips=[0, 0.61, 0.17], hd=[12, 14, 0], R_=(-0.19, 1.46, 1.0), L_=(0.19, 1.46, 1.0))
    c['ult1'] = B([(0, slam), (13, rise, 'io', 'neutral'), (26, wide, 'io', 'angry'), (33, wider, 'io'), (40, clap, 'acc', 'shout'), (44, press, 'out'),
                   (50, press, 'io', 'closed'), (56, slam, 'io', 'neutral')], 56, hits=40, limb='handR', look=0.4)

    # the pillar: arms round it, the legs do the lifting, one full turn with it, and the sky gets them
    hug = Q(hips=[0, 0.50, 0.02], hr=[0, 34, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, -4, 0],
            R=dict(e=[-1, 0, 0], palm=[1, 0, 0.2], **GRIP), L=dict(e=[1, 0, 0], palm=[-1, 0, 0.2], **GRIP),
            R_=(-0.34, 0.95, 0.80), L_=(0.34, 0.95, 0.80), fr=dict(p=[-0.44, 0, 0.44]), fl=dict(p=[0.46, 0, -0.34], pitch=6))
    strain = Q(hug, hips=[0, 0.52, -0.02], hr=[0, 28, 0], hd=[0, -10, 0], R_=(-0.34, 1.08, 0.76), L_=(0.34, 1.08, 0.76))
    free = Q(hips=[0, 0.74, 0.10], hr=[0, 8, 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[0, -6, 0],
             R=dict(e=[-1, -0.4, 0], palm=[1, 0, 0.2], **GRIP), L=dict(e=[1, -0.4, 0], palm=[-1, 0, 0.2], **GRIP),
             R_=(-0.34, 1.62, 0.96), L_=(0.34, 1.62, 0.96), fr=dict(p=[-0.42, 0, 0.50]), fl=dict(p=[0.44, 0, -0.30]))
    step_r = dict(p=[-0.42, 0.10, 0.34], pitch=14)
    step_l = dict(p=[0.44, 0.10, -0.30], pitch=20)
    turn = lambda tick, extra=None: pose(free, spin=[0, 360.0 * (tick - 30) / 16.0, 0], **(extra or {}))
    spun = pose(free, spin=[0, 360, 0])
    fling = Q(spun, hips=[0, 0.88, 0.04], hr=[0, -12, 0], sp=[0, -14, 0], ch=[0, -14, 0], hd=[0, -26, 0],
              R=dict(e=[-1, -0.3, -0.3], palm=[0.5, 0.5, 0.6], **PALM), L=dict(e=[1, -0.3, -0.3], palm=[-0.5, 0.5, 0.6], **PALM),
              R_=(-0.66, 2.62, 0.42), L_=(0.66, 2.62, 0.42))
    aloft = Q(fling, hips=[0, 0.85, 0.02], hd=[0, -30, 0], R_=(-0.95, 2.40, 0.30), L_=(0.95, 2.40, 0.30))
    aloft = pose(aloft, spin=[0, 360, 0])
    c['ult2'] = B([(0, slam), (8, hug, 'io', 'angry'), (18, strain, 'io', 'angry'), (30, free, 'io', 'shout'), (34, turn(34, dict(fr=step_r)), 'lin'),
                   (38, turn(38, dict(fl=step_l)), 'lin'), (42, turn(42, dict(fr=step_r)), 'lin'), (46, spun, 'lin', 'shout'),
                   (52, fling, 'out'), (60, aloft, 'io', 'angry')], 60, hits=44, limb='handR', plant=False, look=0.0)

    # the slab: both arms lift it out of the air over their heads and bring it down
    call = Q(hips=[0, 0.80, -0.06], hr=[0, -10, 0], sp=[0, -12, 0], ch=[0, -12, 0], hd=[0, -30, 0],
             R=dict(e=[-1, 0, -0.3], palm=[0, 1, 0.3], flex=-30, **PALM), L=dict(e=[1, 0, -0.3], palm=[0, 1, 0.3], flex=-30, **PALM),
             R_=(-0.82, 2.70, 0.22), L_=(0.82, 2.70, 0.22), fr=dict(p=[-0.40, 0, 0.46]), fl=dict(p=[0.42, 0, -0.36]))
    bear = Q(call, hips=[0, 0.70, -0.08], hd=[0, -34, 0], R_=(-0.90, 2.52, 0.20), L_=(0.90, 2.52, 0.20))
    reach_ = Q(call, hips=[0, 0.88, -0.02], ch=[0, -15, 0], R_=(-0.70, 2.78, 0.20), L_=(0.70, 2.78, 0.20),
               fr=dict(p=[-0.40, 0, 0.46], pitch=20), fl=dict(p=[0.42, 0, -0.34], pitch=30))
    drop = Q(hips=[0, 0.48, 0.16], hr=[0, 36, 0], sp=[0, 20, 0], ch=[0, 12, 0], hd=[0, -10, 0],
             R=dict(e=[-1, 0.5, 0], palm=[0, -1, 0.2], flex=-50, **PALM), L=dict(e=[1, 0.5, 0], palm=[0, -1, 0.2], flex=-50, **PALM),
             R_=(-0.55, 0.66, 0.95), L_=(0.55, 0.66, 0.95), fr=dict(p=[-0.44, 0, 0.66], pitch=0), fl=dict(p=[0.46, 0, -0.38], pitch=34))
    c['ult3'] = B([(0, aloft if False else pose(aloft, spin=[0, 0, 0])), (12, call, 'io', 'angry'), (24, bear, 'io', 'angry'), (33, reach_, 'io', 'shout'),
                   (40, drop, 'acc', 'shout'), (44, Q(drop, hips=[0, 0.45, 0.17]), 'out'), (54, drop, 'io', 'closed')], 54, hits=40, limb='handR', look=0.3)

    # two heavy steps, a slow turn, and he sits down on what is lying there
    stand = Q(hips=[0, 0.76, 0.0], hr=[-10, 6, 0], sp=[-4, 4, 0], R_=(-0.95, 1.25, 0.15), L_=(0.95, 1.25, 0.15))
    stepA = Q(stand, hips=[0.05, 0.74, 0.04], hr=[14, 6, -3], fr=dict(p=[-0.38, 0.14, 0.46], pitch=16), fl=dict(p=[0.40, 0, -0.34], pitch=0))
    stepB = Q(stand, hips=[-0.05, 0.74, 0.04], hr=[-22, 6, 3], fr=dict(p=[-0.38, 0, 0.44], pitch=0), fl=dict(p=[0.40, 0.14, -0.04], pitch=22))
    turning = Q(hips=[0, 0.68, 0.12], hr=[-6, 12, 0], sp=[0, 8, 0], ch=[0, 4, 0], R_=(-0.90, 1.15, 0.25), L_=(0.90, 1.15, 0.25),
                fr=dict(p=[-0.36, 0.08, 0.50], pitch=8), fl=dict(p=[0.36, 0, -0.14], yaw=20, pitch=0), spin=[0, -46, 0])
    hover = Q(hips=[0, 0.68, 0.58], hr=[0, 30, 0], sp=[0, 14, 0], ch=[0, 6, 0], R=dict(p=[-0.2, -0.82, 0.45], e=[-1, -0.3, -0.5]), L=dict(p=[0.2, -0.82, 0.45], e=[1, -0.3, -0.5]),
              fr=dict(p=[-0.44, 0, 1.14], yaw=-16, pitch=-6, knee=[-0.4, 0.6, 0]), fl=dict(p=[0.46, 0, 1.08], yaw=22, pitch=-4, knee=[0.4, 0.6, 0]), spin=[0, -180, 0])
    sit = Q(hover, hips=[0, 0.56, 0.62], hr=[0, 4, 0], sp=[0, 18, 0], ch=[0, 16, 0], hd=[0, -6, 0],
            R=dict(e=[-1, -0.3, -0.5], palm=[0, -1, 0], flex=-20, c=[0.4, 0.5], spread=0.3), L=dict(e=[1, -0.3, -0.5], palm=[0, -1, 0], flex=-20, c=[0.4, 0.5], spread=0.3),
            R_=(0.60, 0.96, 0.36), L_=(-0.60, 0.96, 0.36))
    sit = pose(sit, spin=[0, -180, 0], hd=[34, 4, 0])
    hover = pose(hover, hd=[20, 8, 0])
    sunk = Q(sit, hips=[0, 0.535, 0.62], sp=[0, 22, 0], ch=[0, 20, 0])
    sunk = pose(sunk, spin=[0, -180, 0], hd=[30, 16, 0])
    rest_ = Q(sit, sp=[0, 14, 0], ch=[0, 11, 0])
    rest_ = pose(rest_, spin=[0, -180, 0], hd=[52, -6, 0])
    turning = pose(turning, hd=[0, 4, 0])
    c['ultEnd'] = B([(0, drop, 'io', 'neutral'), (8, stand, 'io'), (13, stepA, 'io'), (18, stepB, 'io', 'closed'), (23, turning, 'lin', 'neutral'),
                     (29, hover, 'io'), (34, sunk, 'acc', 'closed'), (40, sit, 'out'), (46, rest_, 'io', 'neutral'), (50, Q(rest_) if False else rest_, 'io', 'closed')], 50,
                    plant=False, look=0.0)
    return c
