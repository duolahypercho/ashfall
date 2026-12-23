# Per fighter clips, exported as <id>/<clip>. Everything not listed here falls back to the shared set
# (or to the heavy set for enma, which is the whole heavy set).
import math
from poses import *
from clips import build, gait, sm, frac, TAU, sin, cos, RAIKEN, GOZAN

GOZAN_SET = ['idle', 'walkF', 'walkB', 'run', 'sweep', 'airSpike', 'jab', 'cross', 'heavy', 'uppercut', 'crouch', 'block', 'blockHit', 'charge', 'intro', 'taunt', 'win', 'fireball', 'finisher']


def stance_gait(g, speed, amp=0.28, lift=0.06, bob=0.022, heel=None, push=16, sway=0.03, lean=3, swing=None, **o):
    """Walk built on a stance: feet keep their sideways offsets and travel around their stance positions."""
    def arms(u, out):
        out[HIPS] += sway * sin(TAU * u + 0.4)
        out[HR] += sway * 210 * sin(TAU * u); out[SP] -= sway * 100 * sin(TAU * u - 0.3); out[CH] -= sway * 240 * sin(TAU * u - 0.55); out[HD] += sway * 30 * sin(TAU * u - 0.9)
        out[HRH + 2] += sway * 0.8 * sin(TAU * u); out[HL + 2] -= sway * 0.8 * sin(TAU * u)
        out[HRH + 1] += sway * 0.5 * cos(TAU * 2 * u); out[HL + 1] += sway * 0.5 * cos(TAU * 2 * u - 0.4)
        if swing: swing(u, out)
    g = pose(g, hips=[g[HIPS], g[HIPS + 1] - 0.035, g[HIPS + 2]])          # room for the stride without a dip
    g = list(g)                                                             # the shins must pass each other: a narrow stance widens to walk
    g[FR] = min(g[FR], -0.13); g[FL] = max(g[FL], 0.13)
    mid = (g[FR + 2] + g[FL + 2]) / 2
    half = (g[FR + 2] - g[FL + 2]) / 2
    return gait(g, center=[mid - half * 0.35, mid + half * 0.35] if False else [mid - abs(half) * 0.5, mid + abs(half) * 0.5],
                heel=g[FR + 4] if heel is None else heel, push=push, duty=0.56, amp=amp, lift=lift, speed=speed, bob=bob, arms=arms, lean=lean, **o)


def breathe(g, T, depth=0.012, chest=2.5, hands=0.025, sway=0.014, extra=None):
    def cyc(t):
        out = list(g)
        w = TAU * t / T
        out[HIPS + 1] += sin(w) * depth - depth * 0.5; out[HIPS] += sin(w / 1) * sway; out[HIPS + 2] += sin(w - 1.3) * sway
        out[CH + 1] -= sin(w - 0.9) * chest; out[SP + 1] -= sin(w - 0.9) * chest * 0.4; out[HD + 1] += sin(w - 1.2) * chest * 0.5
        out[HD] += sin(w - 2.0) * 2
        out[HRH + 1] += sin(w - 1.3) * hands; out[HL + 1] += sin(w - 1.8) * hands; out[HRH + 2] += sin(w - 0.4) * hands * 0.6
        if extra: extra(t, w, out)
        return out
    return clip(cyc=cyc, dur=T, loop=True, fade=0.18)


def weapon_run(g, pump, speed=7.2, lean=29, turn=13, bob=0.04, split=0.5, duty=0.27, amp=0.46, lift=0.27, **hold):
    """A run for someone who is carrying something: the weapon arm stays put, the shoulders turn, only the free arm pumps.
    `hold` sets hands and weapons; pump(s, c, out) moves them a little, s following the legs."""
    base = pose(pose(g, hips=[0, 0.84, 0.03], hr=[-6, lean, 0], sp=[0, 11, 0], ch=[0, 8, 0], hd=[0, 2, 0],
                     fr=dict(p=[-0.11, 0, 0], yaw=0), fl=dict(p=[0.11, 0, 0], yaw=0)), hold)

    def arms(u, out):
        s = sin(TAU * (u - 0.08)); c = cos(TAU * (u - 0.08))
        out[HR] += s * 8; out[CH] -= s * turn; out[HD] += s * 1.5
        pump(s, c, out)
    return gait(base, center=[0.1, 0.1], heel=18, push=50, duty=duty, amp=amp, lift=lift, kick=0.16 if split == 0.5 else 0.1, speed=speed, bob=bob, split=split, arms=arms, expr='angry')


def alive(g, T, weapon=0.07, depth=0.026, chest=4.0, shift=0.035, hands=0.026):
    """A stance that visibly breathes twice and shifts its weight once per loop, the weapon answering late."""
    def more(t, w, out):
        b = sin(2 * w - 0.4); late = sin(2 * w - 1.5)
        out[HIPS] += shift * sin(w); out[HIPS + 1] += depth * 0.5 * b - 0.012 * sm(abs(sin(w)) * 2 - 1)
        out[HR + 2] += 3.5 * sin(w - 0.3); out[CH + 2] -= 2.5 * sin(w - 0.6); out[CH + 1] -= chest * 0.6 * late
        out[HD] += 5 * sin(w - 1.8)
        out[HRH + 1] += hands * late; out[HL + 1] += hands * sin(2 * w - 1.9)
        out[WR + 1] += weapon * late; out[WR] += weapon * 0.6 * sin(w - 1.0)
    return breathe(g, T, depth=depth * 0.5, chest=chest * 0.4, hands=0.008, sway=0.008, extra=more)


# ---- naginata (hisame) ------------------------------------------------------------------------------------------------
def naginata():
    def W(d, lpos=-0.5, two=1): return dict(d=d, lpos=lpos, two=two)
    g = pose(RAIKEN, hips=[0, 0.855, -0.02], hr=[-22, 4, 0], sp=[-6, 3, 0], ch=[-8, 3, 0], hd=[0, 6, 0],
        R=dict(p=[0.3, -0.5, 0.62], e=[-1, -0.6, -0.2], palm=[1, 0, 0], c=[0.8, 0.85]),
        L=dict(p=[-0.3, -0.7, 0.05], e=[1, -0.3, -0.6], palm=[-1, 0, 0], c=[0.8, 0.85]),
        fr=dict(p=[-0.12, 0, 0.44], yaw=-6, pitch=4), fl=dict(p=[0.18, 0, -0.3], yaw=56, pitch=12), W=W([0.06, 0.34, 1], -0.55))
    c = {}
    c['idle'] = alive(g, 5.0)
    # low along the hip, blade trailing behind; the front arm pumps lightly
    c['run'] = weapon_run(g, lambda s, k, o: (o.__setitem__(HL + 2, o[HL + 2] + s * 0.3), o.__setitem__(HL + 1, o[HL + 1] + max(0, s) * 0.2), o.__setitem__(HRH + 1, o[HRH + 1] + k * 0.015)),
        R=dict(p=[-0.28, -0.82, 0.08], e=[-1, 0, -0.7], palm=[1, 0, 0], c=[0.85, 0.9]),
        L=dict(p=[0.56, -0.4, 0.3], e=[1, 0, -0.4], palm=[-1, 0, 0], c=0.45), W=W([-0.04, 0.1, -1], -0.3, 0))
    c['walkF'] = stance_gait(g, 3.0, amp=0.27, lift=0.05, bob=0.016, sway=0.015, lean=3)
    c['walkB'] = stance_gait(g, 2.5, amp=0.24, lift=0.045, bob=0.014, sway=0.012, lean=0, push=10)
    S = lambda **k: pose(None) if False else k
    c['jab'] = attack(g, (0.13, 0.07, 0.22), limb='weapon', over=0.05, expr='angry',       # long straight thrust
        anti=dict(hips=[0, 0.85, -0.08], hr=[8, 4, 0], R=dict(p=[0.3, -0.42, 0.34]), W=W([0, 0.06, 1], -0.4)),
        chamber=dict(hips=[0, 0.84, -0.1], R=dict(p=[0.34, -0.4, 0.26])),
        strike=dict(hips=[0, 0.79, 0.22], hr=[34, 12, 0], sp=[8, 8, 0], ch=[10, 6, 0], hd=[0, 8, 0], R=dict(p=[0.14, -0.04, 1.02], e=[-1, -0.6, 0]),
            fr=dict(p=[-0.12, 0, 0.66], pitch=0), fl=dict(p=[0.18, 0, -0.3], pitch=40, yaw=40), W=W([0, 0.0, 1], -0.55)))
    c['heavy'] = attack(g, (0.28, 0.1, 0.42), limb='weapon', over=0.05,                     # over the head and down
        anti=dict(hips=[0, 0.86, -0.08], hr=[-30, -4, -4], sp=[-8, -8, 0], ch=[-10, -10, 0], R=dict(p=[0.14, 0.3, 0.42], e=[-1, -0.3, 0]), W=W([-0.1, 0.9, 0.1], -0.4)),
        chamber=dict(hips=[0, 0.88, 0.0], ch=[-12, -16, 0], R=dict(p=[0.1, 0.72, 0.15]), W=W([-0.05, 0.55, -0.83], -0.35), fr=dict(p=[-0.12, 0.1, 0.56])),
        strike=dict(hips=[0, 0.72, 0.2], hr=[22, 20, 4], sp=[8, 18, 0], ch=[8, 16, 0], hd=[0, 14, 0], R=dict(p=[0.24, -0.28, 0.95], e=[-1, -0.4, 0]),
            fr=dict(p=[-0.14, 0, 0.72], pitch=0), fl=dict(p=[0.2, 0, -0.28], pitch=28, yaw=56), W=W([0, -0.22, 1], -0.5)),
        follow=dict(hips=[0, 0.68, 0.22], R=dict(p=[0.3, -0.58, 0.75]), W=W([0.05, -0.55, 0.83], -0.5), ch=[8, 22, 0]),
        back=dict(hips=[0, 0.8, 0.08], W=W([0.05, -0.05, 1], -0.55)))
    c['sweep'] = attack(g, (0.22, 0.1, 0.38), limb='weapon', over=0.04,                    # low reaping arc from the back side to the front
        anti=dict(hips=[0, 0.66, -0.08], hr=[-32, 12, 0], sp=[10, 12, 0], ch=[14, 6, 0], R=dict(p=[-0.62, -0.5, 0.25], e=[-1, -0.4, -0.6]), W=W([-0.82, -0.2, -0.3], -0.45)),
        chamber=dict(hips=[0, 0.58, -0.1], R=dict(p=[0.68, -0.55, 0.15]), W=W([-0.94, -0.3, 0.1], -0.45)),
        strike=dict(hips=[0, 0.54, 0.08], hr=[20, 24, 0], sp=[-10, 16, 0], ch=[-14, 8, 0], hd=[0, 8, 0], R=dict(p=[0.05, -0.78, 0.7], e=[-1, -0.2, 0]),
            fr=dict(p=[-0.3, 0, 0.56], yaw=-20, pitch=0), fl=dict(p=[0.3, 0, -0.34], pitch=30), W=W([-0.1, -0.3, 0.95], -0.5)),
        follow=dict(hr=[44, 22, 0], R=dict(p=[0.12, -0.72, 0.68]), W=W([0.9, -0.24, 0.36], -0.5)),
        back=dict(hips=[0, 0.72, 0.0], W=W([-0.3, 0.1, 0.95], -0.55)))
    c['uppercut'] = attack(g, (0.2, 0.11, 0.42), limb='weapon', over=0.06,                 # rising cut from the floor to the sky
        anti=dict(hips=[0, 0.68, -0.04], hr=[-34, 20, 4], sp=[-8, 16, 0], ch=[-10, 10, 0], R=dict(p=[0.1, -0.7, 0.35], e=[-1, 0, -0.6]), W=W([-0.2, -0.45, -0.87], -0.35)),
        chamber=dict(hips=[0, 0.64, 0.04], R=dict(p=[0.14, -0.86, 0.4]), W=W([-0.1, -0.85, 0.1], -0.4)),
        strike=dict(hips=[0, 0.94, 0.18], hr=[20, -8, 0], sp=[6, -10, 0], ch=[8, -14, 0], hd=[0, -10, 0], R=dict(p=[0.14, 0.34, 0.9], e=[-1, -0.8, 0]),
            fr=dict(p=[-0.12, 0, 0.6], pitch=34), fl=dict(p=[0.18, 0, -0.24], pitch=50), W=W([0.0, 0.55, 0.84], -0.45)),
        through=True, follow=dict(R=dict(p=[0.1, 0.8, 0.45]), ch=[10, -18, 0], W=W([0.0, 0.98, -0.2], -0.45)),
        back=dict(hips=[0, 0.86, 0.04], R=dict(p=[0.25, -0.1, 0.75]), W=W([0.05, 0.75, 0.66], -0.5)))
    # sig1: the counter stance, blade raised between the two, held; then a cut if something lands
    guard = pose(g, hips=[0, 0.8, -0.08], hr=[-32, 2, 0], sp=[-6, 0, 0], ch=[-8, -4, 0], hd=[0, 8, 0], R=dict(p=[0.26, -0.06, 0.66], e=[-1, -0.6, 0]), W=W([0.12, 0.96, 0.2], -0.42), fr=dict(p=[-0.14, 0, 0.5]), fl=dict(p=[0.22, 0, -0.34], pitch=6))
    c['sig1'] = timed([K(0, g), K(0.07, mix(g, guard, 1.08), 'snap', 'angry'), K(0.16, guard, 'io'), K(0.5, pose(guard, hips=[0, 0.785, -0.085], W=W([0.18, 0.96, 0.18], -0.42)), 'io'), K(0.75, guard, 'io'), K(0.87, g, 'io', 'neutral')], fade=0.05, look=0.6)
    # sig2: raise the naginata upright and drive its butt into the ground: the ice field spreads
    raised = pose(g, hips=[0, 0.9, -0.02], hr=[-6, -4, 0], sp=[0, -8, 0], ch=[0, -10, 0], R=dict(p=[0.14, 0.4, 0.7], e=[-1, -0.6, 0]), W=W([0.0, 1, 0.08], -0.36))
    slam = pose(g, hips=[0, 0.66, 0.04], hr=[0, 18, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 10, 0], R=dict(p=[0.16, -0.36, 0.82]), W=W([0.0, 1, 0.14], -0.3), fr=dict(p=[-0.2, 0, 0.5]), fl=dict(p=[0.24, 0, -0.34]))
    c['sig2'] = clip(keys=[K(0, g), K(0.09, pose(g, R=dict(p=[0.1, -0.02, 0.88]), W=W([0.0, 0.75, 0.66], -0.34)), 'io'), K(0.2, raised, 'io', 'angry'), K(0.27, pose(raised, hips=[0, 0.92, -0.02]), 'out'), K(0.333, slam, 'acc', 'shout'), K(0.38, pose(slam, hips=[0, 0.63, 0.05]), 'out'), K(0.55, slam, 'io'), K(0.62, pose(g, R=dict(p=[0.12, -0.22, 0.86]), W=W([0.03, 0.75, 0.66], -0.34)), 'io'), K(0.7, g, 'io', 'neutral')],
                     dur=0.7, phases=(20 / 60, 2 / 60, 20 / 60), limb='weapon', fade=0.08, look=0.4)
    return c


# ---- staff (wukong) ---------------------------------------------------------------------------------------------------
def staff():
    def W(d, lpos=-0.45, two=1): return dict(d=d, lpos=lpos, two=two)
    g = pose(RAIKEN, hips=[0, 0.8, 0.0], hr=[-26, 8, 0], sp=[-6, 6, 0], ch=[-8, 4, 0], hd=[0, 4, 0],
        R=dict(p=[0.34, -0.55, 0.6], e=[-1, -0.5, -0.3], palm=[1, 0, 0], c=[0.8, 0.85]), L=dict(p=[-0.2, -0.3, 0.3], e=[1, -0.6, -0.4], palm=[-1, 0, 0], c=[0.8, 0.85]),
        fr=dict(p=[-0.2, 0, 0.42], yaw=-20, pitch=8), fl=dict(p=[0.24, 0, -0.26], yaw=54, pitch=22), W=W([-0.45, 0.45, 0.77], -0.42))
    c = {}

    def twitch(t, w, out):
        out[HIPS + 1] += 0.006 * sin(2 * w); out[HD + 2] += 3 * sin(w - 0.5); out[HD] += 3 * sin(w - 1)
    c['idle'] = breathe(g, 3.2, depth=0.01, chest=2.2, hands=0.018, sway=0.018, extra=twitch)
    # an ape bounds: both legs together, back fairly upright, the staff slung behind his back
    def pump(s_, k, o):
        u = (math.atan2(s_, k) / TAU + 0.08) % 1.0
        a = TAU * (u - 0.07)
        o[HIPS + 1] -= 0.075 * math.cos(a); o[HR + 1] += 8 * sin(a); o[HD + 1] -= 6 * sin(a)
        o[HL + 2] += 0.3 * cos(a); o[HL + 1] += 0.22 * max(0, sin(a))
    c['run'] = weapon_run(g, pump, split=0.14, duty=0.28, amp=0.42, lift=0.22, lean=12, turn=3, bob=0.0,
        hips=[0, 0.87, 0.02], sp=[0, 4, 0], ch=[0, 2, 0], hd=[0, 6, 0],
        R=dict(p=[-0.42, -0.34, -0.44], e=[-1, -0.2, -0.4], palm=[0.4, 0, 1], c=[0.85, 0.9]),
        L=dict(p=[0.76, -0.26, 0.34], e=[1, 0.2, -0.2], palm=[-1, 0, 0], c=0.3), W=W([0.92, 0.38, -0.08], -0.3, 0))
    c['jab'] = attack(g, (0.1, 0.07, 0.2), limb='weapon', over=0.05, expr='angry',
        anti=dict(hr=[6, 8, 0], R=dict(p=[0.3, -0.38, 0.3]), W=W([0, 0.12, 1], -0.35)),
        chamber=dict(hips=[0, 0.8, -0.08], R=dict(p=[0.32, -0.36, 0.24])),
        strike=dict(hips=[0, 0.77, 0.2], hr=[36, 12, 0], sp=[8, 8, 0], ch=[10, 6, 0], R=dict(p=[0.14, -0.04, 1.02], e=[-1, -0.6, 0]), fr=dict(p=[-0.14, 0, 0.62], pitch=0), fl=dict(p=[0.24, 0, -0.26], pitch=42, yaw=36), W=W([0, 0, 1], -0.5)))
    c['heavy'] = attack(g, (0.25, 0.1, 0.4), limb='weapon', over=0.06,
        anti=dict(hips=[0, 0.82, -0.08], hr=[-36, -4, -6], ch=[-12, -10, 0], R=dict(p=[0.1, 0.35, 0.35], e=[-1, -0.3, 0]), W=W([0.3, 0.85, -0.2], -0.35), fr=dict(p=[-0.18, 0.06, 0.45])),
        chamber=dict(hips=[0, 0.9, 0.0], ch=[-14, -18, 0], R=dict(p=[0.05, 0.75, 0.1]), W=W([0.0, 0.35, -0.94], -0.3), fr=dict(p=[-0.18, 0.16, 0.6])),
        strike=dict(hips=[0, 0.64, 0.24], hr=[18, 24, 4], sp=[8, 20, 0], ch=[8, 18, 0], hd=[0, 14, 0], R=dict(p=[0.24, -0.45, 0.88], e=[-1, -0.4, 0]), fr=dict(p=[-0.24, 0, 0.74], pitch=0), fl=dict(p=[0.26, 0, -0.3], pitch=30), W=W([0.0, -0.36, 0.93], -0.45)),
        follow=dict(hips=[0, 0.6, 0.26], W=W([0.0, -0.5, 0.87], -0.45)),
        back=dict(hips=[0, 0.74, 0.08], R=dict(p=[0.3, -0.5, 0.68]), W=W([-0.2, 0.0, 1], -0.45)))
    c['sweep'] = attack(g, (0.2, 0.1, 0.34), limb='weapon', over=0.04,
        anti=dict(hips=[0, 0.62, -0.08], hr=[-32, 12, 0], sp=[12, 12, 0], R=dict(p=[-0.62, -0.5, 0.25], e=[-1, -0.4, -0.6]), W=W([-0.82, -0.2, -0.3], -0.4)),
        chamber=dict(hips=[0, 0.54, -0.1], W=W([-0.94, -0.3, 0.1], -0.4)),
        strike=dict(hips=[0, 0.48, 0.08], hr=[20, 26, 0], sp=[-12, 16, 0], ch=[-14, 8, 0], R=dict(p=[0.0, -0.8, 0.68], e=[-1, -0.2, 0]), fr=dict(p=[-0.36, 0, 0.52], yaw=-24, pitch=0), fl=dict(p=[0.32, 0, -0.34], pitch=40), W=W([-0.12, -0.27, 0.95], -0.45)),
        follow=dict(hr=[44, 24, 0], R=dict(p=[0.12, -0.72, 0.68]), W=W([0.9, -0.24, 0.36], -0.45)),
        back=dict(hips=[0, 0.68, 0.0], W=W([-0.5, 0.3, 0.8], -0.45)))
    c['uppercut'] = attack(g, (0.18, 0.11, 0.4), limb='weapon', over=0.07,
        anti=dict(hips=[0, 0.64, -0.02], hr=[-30, 22, 4], ch=[-10, 12, 0], R=dict(p=[0.1, -0.7, 0.3], e=[-1, 0, -0.6]), W=W([-0.3, -0.5, -0.8], -0.3)),
        chamber=dict(hips=[0, 0.6, 0.06], R=dict(p=[0.14, -0.84, 0.38]), W=W([-0.15, -0.83, 0.1], -0.3)),
        strike=dict(hips=[0, 0.95, 0.18], hr=[26, -10, 0], sp=[6, -10, 0], ch=[10, -16, 0], hd=[0, -10, 0], R=dict(p=[0.12, 0.4, 0.9], e=[-1, -0.8, 0]), fr=dict(p=[-0.16, 0, 0.6], pitch=40), fl=dict(p=[0.22, 0, -0.2], pitch=54), W=W([0.0, 0.6, 0.8], -0.4)),
        through=True, follow=dict(R=dict(p=[0.08, 0.86, 0.38]), W=W([0.0, 0.95, -0.3], -0.4)),
        back=dict(hips=[0, 0.84, 0.02], R=dict(p=[0.3, -0.2, 0.7]), W=W([-0.3, 0.75, 0.6], -0.42)))
    # sig1: the staff shoots out to three metres: one straight, held thrust
    wind = pose(g, hips=[0, 0.78, -0.12], hr=[26, 8, 0], ch=[12, 4, 0], R=dict(p=[0.2, -0.26, 0.48]), W=W([0.0, 0.05, 1], -0.35), fr=dict(p=[-0.18, 0.05, 0.4]))
    out_ = pose(g, hips=[0, 0.72, 0.18], hr=[30, 14, 0], sp=[8, 10, 0], ch=[10, 8, 0], R=dict(p=[0.14, -0.08, 1.02], e=[-1, -0.6, 0]), W=W([0.0, -0.02, 1], -0.4, 0), L=dict(p=[0.4, -0.3, 0.3], e=[1, -0.4, -0.5]), fr=dict(p=[-0.2, 0, 0.7], pitch=0), fl=dict(p=[0.26, 0, -0.32], pitch=36, yaw=40))
    c['sig1'] = attack(g, (14 / 60, 4 / 60, 24 / 60), limb='weaponTip', over=0.03,
        anti={}, chamber={}, strike={}) if False else clip(keys=[K(0, g), K(0.11, wind, 'io', 'angry'), K(14 / 60, out_, 'acc', 'shout'), K(14 / 60 + 0.04, pose(out_, hips=[0, 0.71, 0.21]), 'out'), K(18 / 60, out_, 'io'), K(0.47, pose(mix(g, out_, 0.6), W=W([-0.55, 0.25, 0.8], -0.4, 0)), 'io', 'angry'), K(0.7, g, 'io', 'neutral')],
        dur=0.7, phases=(14 / 60, 4 / 60, 24 / 60), limb='weaponTip', fade=0.07, look=0.5)
    c['sig1']['keys'][0] = K(0, pose(g, R=dict(p=[0.14, -0.42, 0.72]), W=W([-0.3, 0.62, 0.72], -0.42)))
    c['sig1']['keys'][-1] = K(0.7, pose(g, R=dict(p=[0.14, -0.42, 0.72])), 'io', 'neutral')
    # sig2: pluck a hair and blow it into a clone
    pluck = pose(g, hips=[0, 0.84, -0.02], hd=[-8, -6, 10], L=dict(p=[-0.62, 0.3, 0.25], e=[1, -0.8, 0], palm=[-1, 0, -0.3], c=[0.55, 0.75], idx=-0.3), W=W([-0.3, 0.9, 0.3], -0.45, 0))
    blow = pose(g, hips=[0, 0.8, 0.06], hr=[-4, 8, 0], hd=[0, 12, 0], L=dict(p=[-0.2, 0.12, 0.88], e=[1, -0.8, 0], palm=[0, 1, 0.2], flex=-20, c=0.0, spread=1), W=W([-0.6, 0.6, 0.5], -0.45, 0))
    c['sig2'] = clip(keys=[K(0, g), K(0.08, pluck, 'io', 'smirk'), K(10 / 60, blow, 'acc', 'shout'), K(0.28, pose(blow, L=dict(p=[-0.3, 0.14, 0.93])), 'out'), K(0.38, pose(g, R=dict(p=[0.12, -0.4, 0.76]), L=dict(p=[0.3, -0.36, 0.42])), 'io'), K(28 / 60, pose(g, R=dict(p=[0.2, -0.46, 0.72])), 'io', 'neutral')],
                     dur=28 / 60, phases=(10 / 60, 2 / 60, 16 / 60), limb='handL', fade=0.06, look=0.5)
    return c


# ---- two fans (seiran) ------------------------------------------------------------------------------------------------
def fans():
    def F(r, l=None): return dict(W=dict(d=r), WL=dict(d=l if l else [-r[0], r[1], r[2]]))
    g = pose(RAIKEN, hips=[0, 0.885, 0.0], hr=[-18, 2, 2], sp=[-6, -2, 3], ch=[-8, -4, 2], hd=[6, 2, -6],
        R=dict(p=[0.1, -0.28, 0.72], e=[-0.8, -1, 0], palm=[0.6, 0.5, -0.4], flex=-10, c=[0.6, 0.7], spread=0),
        L=dict(p=[0.42, 0.28, -0.3], e=[0.6, -1, -0.3], palm=[-0.3, -0.6, 0.6], flex=20, c=[0.6, 0.7]),
        fr=dict(p=[-0.06, 0, 0.34], yaw=-4, pitch=26), fl=dict(p=[0.1, 0, -0.16], yaw=50, pitch=6), **F([0.15, 0.75, 0.65], [0.5, 0.8, -0.2]))
    c = {}

    def drift(t, w, out):
        out[HRH] += sin(w - 0.6) * 0.04; out[HL] += sin(w - 1.7) * 0.05; out[HRH + 1] += sin(2 * w) * 0.015
        out[WR + 0] += sin(w) * 0.25; out[WL + 2] += sin(w - 1) * 0.3; out[HR] += sin(w) * 4; out[FR + 4] += sin(w) * 5
    c['idle'] = breathe(g, 2.8, depth=0.02, chest=2.6, hands=0.03, sway=0.022, extra=drift)
    # fans folded and held back low, like two short blades
    c['run'] = weapon_run(g, lambda s, k, o: (o.__setitem__(HRH + 2, o[HRH + 2] + s * 0.14), o.__setitem__(HL + 2, o[HL + 2] - s * 0.14)), lean=32,
        R=dict(p=[-0.24, -0.74, -0.42], e=[-0.4, 0.5, -1], palm=[0.6, 0, 0.8], c=[0.85, 0.9], flex=0, spread=0),
        L=dict(p=[0.24, -0.74, -0.42], e=[0.4, 0.5, -1], palm=[-0.6, 0, 0.8], c=[0.85, 0.9], flex=0, spread=0), **F([-0.2, -0.1, -1], [0.2, -0.1, -1]))
    c['walkF'] = stance_gait(g, 3.3, amp=0.3, lift=0.08, bob=0.026, sway=0.026, lean=5, heel=14)
    c['walkB'] = stance_gait(g, 2.7, amp=0.26, lift=0.065, bob=0.022, sway=0.022, lean=0, heel=14, push=10)
    c['jab'] = attack(g, (0.1, 0.07, 0.22), limb='handR', over=0.06, expr='angry',
        anti=dict(hr=[-30, 4, 0], R=dict(p=[0.3, -0.25, 0.3]), **F([0.3, 1, 0.2], [0.5, 0.8, -0.2])),
        chamber=dict(R=dict(p=[0.45, -0.18, 0.2])),
        strike=dict(hips=[0, 0.83, 0.18], hr=[30, 8, 0], sp=[8, 6, 0], ch=[14, 4, 0], R=dict(p=[0.12, 0.04, 1.02], e=[-1, -0.3, 0], palm=[0, -1, 0]), fr=dict(p=[-0.08, 0, 0.56], pitch=4), **F([-0.1, 0.1, 1], [0.6, 0.5, -0.6])))
    c['cross'] = attack(g, (0.13, 0.08, 0.27), limb='handL', over=0.07,
        anti=dict(hr=[30, 4, 0], ch=[12, 0, 0], L=dict(p=[0.6, 0.2, -0.4]), **F([0.2, 0.8, 0.5], [0.8, 0.5, -0.4])),
        chamber=dict(L=dict(p=[0.75, 0.3, -0.35])),
        strike=dict(hips=[0, 0.83, 0.2], hr=[-44, 8, 0], sp=[-14, 6, 0], ch=[-20, 4, 4], L=dict(p=[-0.3, 0.05, 0.98], e=[1, 0.1, 0], palm=[0, -1, 0]), R=dict(p=[0.3, -0.2, 0.3]),
            fr=dict(p=[-0.06, 0, 0.52], pitch=0), fl=dict(p=[0.14, 0, -0.1], pitch=48, yaw=10), **F([0.4, 0.7, 0.4], [0.35, 0.05, 0.94])))
    c['heavy'] = attack(g, (0.24, 0.1, 0.4), limb='handR', over=0.08,                    # a full dancer's cut: both fans swept through
        anti=dict(hips=[0, 0.85, -0.06], hr=[-62, -4, -6], ch=[-18, -6, 0], R=dict(p=[-0.55, 0.2, -0.35], e=[-1, -0.5, -0.5]), L=dict(p=[-0.45, 0.1, 0.4]), **F([-0.9, 0.3, -0.3], [0.2, 0.9, 0.4]), fr=dict(p=[-0.06, 0.14, 0.3], pitch=30)),
        chamber=dict(hr=[-74, -4, -8], R=dict(p=[-0.7, 0.3, -0.2]), fr=dict(p=[-0.06, 0.2, 0.5])),
        strike=dict(hips=[0, 0.78, 0.24], hr=[34, 10, 6], sp=[14, 6, 4], ch=[20, 4, 4], R=dict(p=[0.3, 0.0, 0.95], e=[-1, 0, 0]), L=dict(p=[0.7, 0.1, -0.35]),
            fr=dict(p=[-0.1, 0, 0.66], pitch=0), fl=dict(p=[0.16, 0, -0.18], pitch=40, yaw=20), **F([0.15, 0.1, 1], [0.95, 0.3, -0.1])),
        follow=dict(hr=[62, 8, 6], R=dict(p=[0.75, -0.05, 0.55]), W=dict(d=[1, 0.1, 0.1])))
    c['uppercut'] = attack(g, (0.18, 0.11, 0.42), limb='handR', over=0.08,
        anti=dict(hips=[0, 0.68, -0.02], hr=[-30, 14, 0], sp=[-6, 16, 0], R=dict(p=[-0.3, -0.75, 0.1], e=[-1, 0, -0.6]), L=dict(p=[0.3, -0.7, 0.1], e=[1, 0, -0.6]), **F([-0.4, -0.6, 0.7])),
        chamber=dict(hips=[0, 0.62, 0.04], R=dict(p=[-0.25, -0.88, 0.2])),
        strike=dict(hips=[0, 0.98, 0.14], hr=[24, -8, 0], ch=[10, -14, 0], sp=[6, -10, 0], hd=[0, -10, 0], R=dict(p=[0.05, 0.55, 0.82], e=[-1, -0.6, 0]), L=dict(p=[0.25, 0.4, -0.1]),
            fr=dict(p=[-0.06, 0, 0.42], pitch=52), fl=dict(p=[0.1, 0, -0.14], pitch=58), **F([0.0, 0.75, 0.66], [0.3, 0.9, -0.3])),
        through=True, follow=dict(hips=[0, 1.03, 0.12], R=dict(p=[0.02, 0.98, 0.3]), L=dict(p=[0.3, 0.8, -0.1]), W=dict(d=[-0.1, 0.9, -0.4])))
    c['sweep'] = attack(g, (0.2, 0.1, 0.36), limb='footR', over=0.04,
        anti=dict(hips=[0.02, 0.6, -0.12], hr=[0, 14, 0], sp=[0, 14, 0], R=dict(p=[-0.3, -0.3, 0.55]), L=dict(p=[0.45, -0.7, 0.3]), fr=dict(p=[-0.06, 0, 0.24]), fl=dict(pitch=45)),
        chamber=dict(hips=[0.05, 0.44, -0.18], hr=[-10, 18, 12], fr=dict(k=[-0.7, -0.38, -0.05], pitch=20, knee=[-0.3, 1, 0.3]), L=dict(p=[0.4, -0.95, 0.25], e=[1, 0, -0.6], palm=[0, -1, 0])),
        strike=dict(hips=[0.03, 0.44, -0.12], hr=[66, 6, -16], sp=[0, 12, -10], ch=[-8, 8, -8], fr=dict(k=[-0.04, -0.38, 0.95], pitch=55, yaw=40, knee=[0, 1, 0]), fl=dict(yaw=80, pitch=55),
            R=dict(p=[-0.75, -0.2, -0.45]), L=dict(p=[0.35, -0.95, -0.1]), **F([-0.9, 0.3, -0.3], [0.6, -0.2, 0.7])),
        follow=dict(hr=[92, 6, -14], fr=dict(k=[0.5, -0.4, 0.75])),
        back=dict(hips=[0, 0.6, -0.05], hr=[46, 10, 0], fr=dict(k=[-0.3, -0.5, 0.4], pitch=20)))
    # fireball: gather both fans low, then swirl them up and forward: the tornado
    c['fireball'] = attack(g, (0.3, 0.1, 0.36), limb='handR', over=0.05,
        anti=dict(hips=[0, 0.72, -0.08], hr=[34, 14, 0], sp=[10, 10, 0], R=dict(p=[0.1, -0.56, 0.56], e=[-1, -0.6, 0]), L=dict(p=[0.1, -0.7, -0.3]), **F([0.9, -0.2, -0.4], [0.3, -0.4, -0.87])),
        chamber=dict(hips=[0, 0.68, -0.08], hr=[46, 16, 0]),
        strike=dict(hips=[0, 0.9, 0.14], hr=[-30, 0, 0], sp=[-10, -6, 0], ch=[-12, -10, 0], R=dict(p=[0.1, 0.22, 0.95], e=[-1, -0.6, 0], palm=[0, 0.5, 1]), L=dict(p=[-0.35, -0.1, 0.9], e=[1, -0.6, 0]),
            fr=dict(p=[-0.08, 0, 0.56], pitch=6), **F([-0.2, 0.95, 0.3], [0.2, 0.9, 0.4])),
        follow=dict(R=dict(p=[-0.3, 0.7, 0.55]), W=dict(d=[-0.6, 0.8, -0.1])))
    # sig1: crossed fans, a guard that sends shots back
    cross_ = pose(g, hips=[0, 0.8, -0.06], hr=[6, 6, 0], sp=[0, 6, 0], ch=[0, 4, 0], hd=[0, 10, 0], R=dict(p=[0.34, -0.1, 0.56], e=[-0.8, -1, 0], palm=[0.5, 0, 1]), L=dict(p=[-0.34, -0.02, 0.6], e=[0.8, -1, 0], palm=[-0.5, 0, 1]), **F([0.6, 0.8, 0], [-0.6, 0.8, 0]))
    c['sig1'] = timed([K(0, g), K(0.06, mix(g, cross_, 1.1), 'snap', 'angry'), K(0.14, cross_, 'io'), K(0.45, cross_, 'io'), K(0.75, g, 'io', 'neutral')], fade=0.05, look=0.6, join=True)
    c['sig2'] = attack(g, (0.28, 0.08, 0.36), limb='handR', over=0.06,
        anti=dict(hips=[0, 0.75, -0.05], R=dict(p=[0.02, -0.28, 0.6]), L=dict(p=[-0.02, -0.56, 0.5]), **F([0.8, 0.5, -0.3], [-0.8, 0.5, -0.3])),
        chamber=dict(hips=[0, 0.92, -0.05], sp=[0, -8, 0], R=dict(p=[-0.3, 0.8, 0.34]), L=dict(p=[0.3, 0.8, 0.34]), **F([0.1, 1, -0.2], [-0.1, 1, -0.2])),
        strike=dict(hips=[0, 0.72, 0.18], sp=[0, 18, 0], ch=[0, 12, 0], R=dict(p=[-0.35, -0.3, 0.88]), L=dict(p=[0.35, -0.3, 0.88]), **F([-0.8, 0.1, 0.6], [0.8, 0.1, 0.6])))
    return c


# ---- crouched gremlin (jackpot) ---------------------------------------------------------------------------------------
def gremlin():
    g = pose(RAIKEN, hips=[0, 0.6, -0.08], hr=[-8, 24, 0], sp=[-2, 20, 0], ch=[-4, 16, 0], hd=[0, -8, 6],
        R=dict(p=[-0.12, -0.6, 0.66], e=[-1, -0.1, -0.5], palm=[0.6, -0.6, -0.3], flex=20, c=[0.35, 0.65], spread=1),
        L=dict(p=[0.12, -0.56, 0.66], e=[1, -0.1, -0.5], palm=[-0.6, -0.6, -0.3], flex=20, c=[0.35, 0.65], spread=1),
        fr=dict(p=[-0.24, 0, 0.26], yaw=-24, pitch=6), fl=dict(p=[0.26, 0, -0.2], yaw=44, pitch=14))
    c = {}

    def scheme(t, w, out):      # rubbing the fingers together, head bobbing, weight shifting fast
        out[HIPS + 1] += 0.022 * sin(3 * w); out[HD + 2] += 8 * sin(w - 0.7); out[HD] += 10 * sin(w)
        out[HRH + 11] += 0.3 * sin(9 * w); out[HL + 11] += 0.3 * sin(9 * w + 2); out[HRH] += 0.06 * sin(3 * w + 1); out[HL] += 0.06 * sin(3 * w - 1)
    c['idle'] = breathe(g, 2.4, depth=0.016, chest=3, hands=0.03, sway=0.035, extra=scheme)

    def flap(u, out):
        out[HRH + 1] += 0.14 * sin(TAU * u); out[HL + 1] -= 0.14 * sin(TAU * u); out[HD + 2] += 7 * sin(TAU * u)
    c['walkF'] = stance_gait(g, 3.0, amp=0.22, lift=0.15, bob=0.055, sway=0.03, lean=5, swing=flap, heel=12)
    c['walkB'] = stance_gait(g, 2.5, amp=0.2, lift=0.12, bob=0.045, sway=0.025, lean=-2, swing=flap, heel=12, push=8)
    up = pose(g, hips=[0, 0.82, -0.02], hr=[-6, -6, 0], sp=[0, -14, 0], ch=[0, -16, 0], hd=[0, -10, 0], R=dict(p=[-0.42, 0.8, 0.3], e=[-1, 0, 0], palm=[0.8, 0, 0.6], c=[0.9, 0.95], spread=0), L=dict(p=[0.42, 0.8, 0.3], e=[1, 0, 0], palm=[-0.8, 0, 0.6], c=[0.9, 0.95], spread=0), fr=dict(p=[-0.24, 0.14, 0.34], pitch=30), fl=dict(pitch=50))
    down = pose(g, hips=[0, 0.44, 0.14], hr=[-2, 40, 0], sp=[0, 26, 0], ch=[0, 20, 0], hd=[0, -22, 0], R=dict(p=[0.3, -0.62, 0.78], e=[-1, 0.3, 0], palm=[0, -1, 0], flex=-30, c=0.1, spread=1), L=dict(p=[-0.3, -0.62, 0.78], e=[1, 0.3, 0], palm=[0, -1, 0], flex=-30, c=0.1, spread=1), fr=dict(p=[-0.3, 0, 0.46], pitch=0), fl=dict(p=[0.3, 0, -0.26], pitch=40))
    anti = pose(g, hips=[0, 0.48, -0.1], sp=[-2, 30, 0], R=dict(p=[-0.35, -0.7, -0.1]), L=dict(p=[0.35, -0.7, -0.1]))
    slam = clip(keys=[K(0, g), K(0.09, anti, 'io', 'angry'), K(0.175, up, 'out', 'shout'), K(14 / 60, down, 'acc', 'shout'), K(14 / 60 + 0.035, pose(down, hips=[0, 0.4, 0.16]), 'out'), K(14 / 60 + 0.1, down, 'io'), K(0.45, mix(down, g, 0.1), 'lin', 'angry'), K(0.58, mix(down, g, 0.85), 'io'), K(39 / 60, g, 'io', 'neutral')],
                dur=39 / 60, phases=(14 / 60, 4 / 60, 21 / 60), limb='handR', fade=0.06, look=0.4)
    c['heavy'] = slam
    c['sig2'] = slam
    # sig1: the reels. Jump up, grab the lever, haul it down, then hunch over and watch them spin
    grab = pose(g, hips=[0, 0.84, 0.02], sp=[0, -10, 0], ch=[0, -8, 0], hd=[0, -22, 0], R=dict(p=[0.08, 0.95, 0.3], e=[-1, -0.3, 0], c=[0.15, 0.2]), L=dict(p=[0.5, -0.2, 0.3]), fr=dict(pitch=40), fl=dict(pitch=50))
    pull = pose(g, hips=[0, 0.46, -0.06], sp=[0, 30, 0], ch=[0, 20, 0], hd=[0, -18, 0], R=dict(p=[0.14, -0.72, 0.55], c=[0.95, 1], spread=0), L=dict(p=[0.45, -0.7, 0.2]))
    watch = pose(g, hips=[0, 0.56, 0.04], hd=[0, -34, 14], R=dict(p=[0.45, -0.38, 0.55], palm=[0.3, 0.4, 1], c=[0.3, 0.5]), L=dict(p=[-0.45, -0.38, 0.55], palm=[-0.3, 0.4, 1], c=[0.3, 0.5]))
    c['sig1'] = clip(keys=[K(0, g), K(0.1, anti, 'io'), K(0.3, grab, 'out', 'shout'), K(0.42, pose(grab, hips=[0, 0.86, 0.02]), 'io'), K(0.55, pull, 'acc', 'angry'), K(0.64, pose(pull, hips=[0, 0.43, -0.07]), 'out'), K(0.92, watch, 'io', 'smirk'), K(0.98, pose(watch, hips=[0, 0.6, 0.04]), 'io'), K(64 / 60, g, 'io', 'neutral')],
                     dur=64 / 60, phases=(55 / 60, 1 / 60, 8 / 60), limb='handR', fade=0.08, look=0.2)
    return c


# ---- winged arms (kuroha) ---------------------------------------------------------------------------------------------
def wings():
    def arm(x, y, z, e=(0, -1, -0.4), c=0.25, flex=0, palm=(0, -1, 0.15)):
        return dict(p=[-x, y, z], e=[-e[0], e[1], e[2]], palm=[-palm[0], palm[1], palm[2]], c=c, flex=flex, spread=1), dict(p=[x, y, z], e=list(e), palm=list(palm), c=c, flex=flex, spread=1)

    def both(x, y, z, **o):
        r, l = arm(x, y, z, **o)
        return dict(R=r, L=l)

    g = pose(RAIKEN, hips=[0, 0.89, -0.03], hr=[-14, 10, 0], sp=[-4, 8, 0], ch=[-6, 4, 0], hd=[0, 4, 0],
        fr=dict(p=[-0.1, 0, 0.32], yaw=-6, pitch=14), fl=dict(p=[0.14, 0, -0.2], yaw=44, pitch=20), **both(0.74, -0.52, -0.1, c=0.3))
    c = {}

    def rustle(t, w, out):
        out[HRH + 1] += 0.055 * sin(w - 0.3); out[HL + 1] += 0.055 * sin(w - 0.8); out[HRH + 2] -= 0.04 * sin(w - 1.4); out[HL + 2] -= 0.04 * sin(w - 1.9)
        out[HD + 2] += 5 * sm(sin(2 * w) * 1.5 - 0.6) - 2 * sm(-sin(w) * 1.5 - 0.6)   # the tilts of a bird
    c['idle'] = breathe(g, 3.0, depth=0.012, chest=2.4, hands=0.012, sway=0.018, extra=rustle)
    c['walkF'] = stance_gait(g, 3.4, amp=0.3, lift=0.11, bob=0.026, sway=0.018, lean=8, heel=16)
    c['walkB'] = stance_gait(g, 2.7, amp=0.27, lift=0.09, bob=0.022, sway=0.016, lean=-2, heel=16, push=10)
    run_base = pose(g, hips=[0, 0.82, 0.04], hr=[-4, 36, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, -10, 0], fr=dict(p=[-0.09, 0, 0], yaw=0), fl=dict(p=[0.09, 0, 0], yaw=0), **both(0.55, -0.15, -0.78, e=(0, 1, 0)))

    def glide(u, out):
        a = sin(TAU * 2 * u)
        out[HRH + 1] += 0.08 * a; out[HL + 1] += 0.08 * a; out[HR] += 7 * sin(TAU * u); out[CH] -= 10 * sin(TAU * u)
    c['run'] = gait(run_base, center=[0.1, 0.1], heel=18, push=50, duty=0.27, amp=0.46, lift=0.27, kick=0.22, speed=7.4, bob=0.04, arms=glide, expr='angry')
    air = pose(g, hips=[0, 0.95, 0], fr=dict(k=[-0.08, -0.55, 0.28], pitch=35, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.7, -0.3], pitch=55, knee=[0, 0, 1]))
    c['jump'] = timed([
        K(0, pose(g, hips=[0, 0.66, -0.02], sp=[0, 18, 0], **both(0.6, -0.72, -0.2))),
        K(0.13, pose(air, hips=[0, 0.99, 0.02], sp=[0, -8, 0], ch=[0, -8, 0], **both(0.55, 0.72, -0.15, e=(0, -0.3, -1))), 'snap'),
        K(0.3, pose(air, **both(0.95, 0.18, 0.0)), 'io'), K(0.46, pose(air, ch=[0, 6, 0], **both(0.8, -0.5, 0.15)), 'io'), K(0.7, pose(air, **both(0.9, 0.05, -0.15)), 'io')], fade=0.05, plant=False)
    falling = pose(air, hd=[0, 16, 0], **both(0.85, 0.42, -0.2))

    def fall(t):
        out = list(falling); f = sin(TAU * t / 0.6)
        out[HRH + 1] += f * 0.09; out[HL + 1] += f * 0.09; out[CH + 1] -= f * 2; out[FR + 10] += sin(TAU * t / 0.6 - 1) * 0.03
        return out
    c['fall'] = clip(cyc=fall, dur=0.6, loop=True, plant=False, fade=0.18)
    swept = pose(air, hips=[0, 0.95, 0.05], hr=[6, 52, 0], sp=[0, 8, 0], hd=[0, -14, 0], fr=dict(k=[-0.05, -0.52, -0.3], pitch=55), fl=dict(k=[0.1, -0.5, -0.72], pitch=65), **both(0.5, -0.12, -0.84, e=(0, 1, 0)))

    def airdash(t):
        out = list(swept); f = sin(TAU * t * 8)
        out[HRH + 1] += f * 0.02; out[HL + 1] += f * 0.02
        return out
    c['airdash'] = clip(cyc=airdash, dur=0.5, loop=True, plant=False, fade=0.06, step=2)
    folded = pose(g, hips=[0, 0.91, -0.02], hr=[18, 0, 0], sp=[0, 4, 0], ch=[0, 0, 0], hd=[10, 20, 0], fr=dict(p=[-0.1, 0, 0.18], pitch=4), fl=dict(p=[0.14, 0, -0.06], pitch=4), R=dict(p=[0.55, -0.6, 0.28], e=[-1, -0.7, 0], c=0.3), L=dict(p=[-0.55, -0.68, 0.24], e=[1, -0.7, 0], c=0.3))
    spread = pose(g, hips=[0, 0.93, 0], hr=[4, -6, 0], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -12, 0], **both(0.92, 0.36, 0.05))
    c['intro'] = timed([K(0, folded, 'io', 'closed'), K(0.7, pose(folded, hd=[0, 6, 10]), 'io'), K(1.05, pose(folded, hips=[0, 0.7, 0], sp=[0, 24, 0]), 'io', 'angry'), K(1.2, mix(folded, spread, 1.1), 'acc', 'shout'), K(1.35, spread, 'io'), K(1.85, pose(spread, ch=[0, -6, 0]), 'io'), K(2.4, g, 'io', 'neutral')], fade=0.14, then='idle')
    c['win'] = timed([K(0, g), K(0.3, pose(folded, hips=[0, 0.76, 0]), 'io'), K(0.55, mix(g, spread, 1.08), 'acc', 'shout'), K(0.75, spread, 'io'), K(1.5, folded, 'io', 'smirk'), K(2.1, pose(folded, hd=[24, 10, 12]), 'io', 'smirk')], fade=0.15, look=0.2)
    return c


# ---- flowing palms (lingyu) -------------------------------------------------------------------------------------------
def palms():
    OPEN = dict(c=[0.06, 0.12], spread=0.4)
    g = pose(RAIKEN, hips=[0, 0.89, -0.03], hr=[-34, 0, 0], sp=[-6, -3, 0], ch=[-6, -5, 0], hd=[0, 3, 4],
        R=dict(p=[0.12, -0.2, 0.74], e=[-0.6, -1, 0], palm=[0.55, 0.2, 0.8], flex=-28, **OPEN),
        L=dict(p=[-0.5, -0.12, 0.34], e=[0.8, -1, -0.2], palm=[-0.8, -0.3, 0.35], flex=-22, **OPEN),
        fr=dict(p=[-0.06, 0, 0.36], yaw=-8, pitch=22), fl=dict(p=[0.14, 0, -0.18], yaw=58, pitch=0))
    c = {}

    def flow(t, w, out):        # the hands trace slow circles half a turn apart
        out[HRH] += 0.07 * sin(w); out[HRH + 1] += 0.08 * cos(w); out[HL] += 0.06 * sin(w + math.pi); out[HL + 1] += 0.07 * cos(w + math.pi)
        out[HRH + 9] += 12 * sin(w - 1); out[HL + 9] += 12 * sin(w + 2); out[HR] += 5 * sin(w - 0.4)
    c['idle'] = breathe(g, 3.2, depth=0.016, chest=2.0, hands=0.008, sway=0.022, extra=flow)
    c['walkF'] = stance_gait(g, 3.1, amp=0.26, lift=0.045, bob=0.012, sway=0.014, lean=2, heel=10)
    c['walkB'] = stance_gait(g, 2.7, amp=0.24, lift=0.04, bob=0.01, sway=0.012, lean=0, heel=10, push=8)
    strike = dict(c=[0.05, 0.3], spread=0)
    c['jab'] = attack(g, (0.11, 0.07, 0.24), limb='handR', over=0.05, expr='angry',
        anti=dict(hr=[-44, 0, 0], R=dict(p=[0.3, -0.3, 0.35], palm=[0, 1, 0], flex=0)),
        chamber=dict(R=dict(p=[0.3, -0.35, 0.18])),
        strike=dict(hips=[0, 0.84, 0.16], hr=[24, 8, 0], sp=[8, 4, 0], ch=[14, 4, 0], R=dict(p=[0.14, 0.02, 1.02], e=[-1, -0.8, 0], palm=[0, -0.1, 1], flex=-70, **strike), L=dict(p=[-0.3, -0.1, 0.2]), fr=dict(p=[-0.08, 0, 0.54], pitch=4)))
    c['cross'] = attack(g, (0.14, 0.08, 0.3), limb='handL', over=0.06,
        anti=dict(hr=[-6, 4, 0], ch=[10, 0, 0], L=dict(p=[0.45, -0.3, -0.25], palm=[0, 1, 0]), R=dict(p=[0.15, -0.05, 0.75])),
        chamber=dict(L=dict(p=[0.5, -0.35, -0.3])),
        strike=dict(hips=[0, 0.83, 0.2], hr=[-62, 8, 0], sp=[-14, 4, 0], ch=[-18, 4, 4], L=dict(p=[-0.3, 0.03, 0.98], e=[1, -0.8, 0], palm=[0, -0.1, 1], flex=-70, **strike), R=dict(p=[0.35, -0.3, 0.2], palm=[0, -1, 0]),
            fr=dict(p=[-0.06, 0, 0.5], pitch=0), fl=dict(p=[0.14, 0, -0.14], pitch=44, yaw=16)))
    c['heavy'] = attack(g, (0.28, 0.1, 0.42), limb='handR', over=0.06,                    # gather to the hip, push with both palms
        anti=dict(hips=[0, 0.74, -0.14], hr=[30, 6, 0], sp=[8, 6, 0], ch=[10, 4, 0], R=dict(p=[0.3, -0.62, -0.1], e=[-1, -0.3, -0.8], palm=[0.2, 1, 0], flex=0), L=dict(p=[-0.6, -0.55, -0.05], e=[0.6, -1, 0], palm=[0, -1, 0], flex=0)),
        chamber=dict(hips=[0, 0.7, -0.16], hr=[40, 6, 0]),
        strike=dict(hips=[0, 0.76, 0.26], hr=[0, 14, 0], sp=[0, 8, 0], ch=[0, 8, 0], R=dict(p=[0.3, -0.12, 0.96], e=[-1, -0.8, 0], palm=[0, 0, 1], flex=-72, **strike), L=dict(p=[-0.3, -0.02, 0.96], e=[1, -0.8, 0], palm=[0, 0, 1], flex=-72, **strike),
            fr=dict(p=[-0.1, 0, 0.66], pitch=0), fl=dict(p=[0.18, 0, -0.36], pitch=26, yaw=48)),
        back=dict(hips=[0, 0.84, 0.04], R=dict(p=[0.15, -0.3, 0.75]), L=dict(p=[-0.4, -0.3, 0.55])))
    c['uppercut'] = attack(g, (0.2, 0.11, 0.44), limb='handR', over=0.07,
        anti=dict(hips=[0, 0.7, -0.02], hr=[-50, 12, 0], sp=[-6, 14, 0], R=dict(p=[-0.25, -0.8, 0.2], e=[-1, 0, -0.5], palm=[0, 1, 0]), L=dict(p=[-0.3, 0.05, 0.4], palm=[0, -1, 0])),
        chamber=dict(hips=[0, 0.66, 0.02], R=dict(p=[-0.2, -0.9, 0.3])),
        strike=dict(hips=[0, 0.98, 0.14], hr=[12, -6, 0], sp=[6, -10, 0], ch=[8, -14, 0], hd=[0, -10, 0], R=dict(p=[0.08, 0.55, 0.82], e=[-1, -0.8, 0], palm=[0, 1, 0.3], flex=-30, **strike), L=dict(p=[0.5, -0.45, -0.2], palm=[0, -1, 0]),
            fr=dict(p=[-0.06, 0, 0.44], pitch=48), fl=dict(p=[0.12, 0, -0.14], pitch=54)),
        through=True, follow=dict(R=dict(p=[0.0, 0.98, 0.3])))
    S = 14 / 60
    gather = pose(g, hips=[0, 0.8, -0.08], hr=[8, 2, 0], R=dict(p=[0.16, -0.08, 0.56], palm=[0, -1, 0], flex=0, **OPEN), L=dict(p=[-0.16, -0.58, 0.5], palm=[0, 1, 0], flex=0, **OPEN))
    cast = pose(g, hips=[0, 0.84, 0.16], hr=[-16, 8, 0], sp=[-4, 6, 0], ch=[-4, 4, 0], R=dict(p=[0.3, -0.02, 0.96], palm=[0, 0, 1], flex=-66, **strike), L=dict(p=[-0.34, -0.2, 0.88], palm=[-0.5, 0.6, 0.7], flex=-30, **strike), fr=dict(p=[-0.08, 0, 0.56], pitch=4))
    c['fireball'] = clip(keys=[K(0, g), K(S * 0.62, gather, 'io', 'angry'), K(S, cast, 'acc', 'shout'), K(S + 0.05, pose(cast, hips=[0, 0.83, 0.19]), 'out'), K(S + 0.14, cast, 'io'), K(S + 0.3, mix(cast, g, 0.55), 'io', 'angry'), K(34 / 60, g, 'io', 'neutral')],
                         dur=34 / 60, phases=(S, 2 / 60, 18 / 60), limb='handR', fade=0.07, look=0.5)
    # sig1: reach out to the hanging orbs and draw them back to the chest
    reach = pose(g, hips=[0, 0.86, 0.1], hr=[-6, 8, 0], R=dict(p=[0.12, 0.06, 1.0], palm=[0, 1, 0], flex=-10, c=[0.0, 0.0], spread=1), L=dict(p=[-0.35, -0.05, 0.9], palm=[0, 1, 0], flex=-10, c=[0.0, 0.0], spread=1))
    draw = pose(g, hips=[0, 0.86, -0.1], hr=[-28, -4, 0], sp=[-4, -6, 0], R=dict(p=[0.14, -0.14, 0.46], e=[-1, -0.8, 0], palm=[0, 0, -1], flex=10, c=[0.6, 0.7]), L=dict(p=[-0.14, -0.44, 0.46], e=[1, -0.8, 0], palm=[0, 0, -1], flex=10, c=[0.6, 0.7]))
    c['sig1'] = clip(keys=[K(0, g), K(0.09, reach, 'io', 'angry'), K(10 / 60, draw, 'acc', 'shout'), K(0.22, pose(draw, hips=[0, 0.85, -0.11]), 'out'), K(26 / 60, g, 'io', 'neutral')],
                     dur=26 / 60, phases=(10 / 60, 2 / 60, 14 / 60), limb='handR', fade=0.06, look=0.5)
    return c


# ---- the mountain (gozan) ---------------------------------------------------------------------------------------------
def gozan():
    full = build('gozan')
    g = full['_stance']
    c = {n: full[n] for n in GOZAN_SET}
    # sig1: the command throw: a slow, huge double grab, hoist and piledrive
    open_ = dict(c=0.05, flex=0, spread=1)
    coil = pose(g, hips=[0, 0.68, -0.14], sp=[0, 4, 0], ch=[0, -4, 0], R=dict(p=[-0.7, -0.1, -0.1], e=[-1, -0.5, -0.5], palm=[0.6, 0, 1], **open_), L=dict(p=[0.7, -0.1, -0.1], e=[1, -0.5, -0.5], palm=[-0.6, 0, 1], **open_))
    grab = pose(g, hips=[0, 0.62, 0.3], hr=[0, 26, 0], sp=[0, 16, 0], ch=[0, 10, 0], hd=[0, -8, 0], R=dict(p=[0.3, -0.18, 0.95], e=[-1, -0.3, 0], palm=[1, 0, 0], **open_), L=dict(p=[-0.3, -0.18, 0.95], e=[1, -0.3, 0], palm=[-1, 0, 0], **open_), fr=dict(p=[-0.36, 0, 0.72]))
    hoist = pose(g, hips=[0, 0.9, 0.0], hr=[0, -14, 0], sp=[0, -16, 0], ch=[0, -16, 0], hd=[0, -10, 0], R=dict(p=[0.25, 0.85, 0.3], e=[-1, -0.3, 0], palm=[1, 0, 0], c=0.8), L=dict(p=[-0.25, 0.85, 0.3], e=[1, -0.3, 0], palm=[-1, 0, 0], c=0.8), fr=dict(p=[-0.36, 0.0, 0.5]))
    drive = pose(g, hips=[0, 0.48, 0.14], hr=[0, 44, 0], sp=[0, 24, 0], ch=[0, 14, 0], hd=[0, -16, 0], R=dict(p=[0.28, -0.82, 0.56], e=[-1, 0.3, 0], c=0.85), L=dict(p=[-0.28, -0.82, 0.56], e=[1, 0.3, 0], c=0.85))
    S = 12 / 60
    c['sig1'] = clip(keys=[K(0, g), K(S * 0.6, coil, 'io', 'angry'), K(S, grab, 'acc', 'shout'), K(S + 0.12, pose(grab, R=dict(c=0.9, p=[0.45, -0.18, 0.82]), L=dict(c=0.9, p=[-0.45, -0.18, 0.82])), 'out'),
                           K(0.55, hoist, 'io'), K(0.66, pose(hoist, hips=[0, 0.93, -0.02]), 'out'), K(0.76, drive, 'acc', 'shout'), K(0.83, pose(drive, hips=[0, 0.45, 0.15]), 'out'), K(1.02, drive, 'io'), K(53 / 60, g, 'io') if False else K(1.3, g, 'io', 'neutral')],
                     dur=1.3, phases=(S, 3 / 60, 38 / 60), limb='handR', fade=0.07, look=0.4)
    # sig2: drive both fists into the earth and haul a wall of stone out of it
    up = pose(g, hips=[0, 0.86, -0.04], sp=[0, -12, 0], ch=[0, -14, 0], R=dict(p=[0.1, 0.85, 0.15], e=[-1, 0, 0], c=1), L=dict(p=[-0.1, 0.85, 0.15], e=[1, 0, 0], c=1), fr=dict(p=[-0.36, 0.14, 0.45], pitch=20))
    plunge = pose(g, hips=[0, 0.48, 0.08], hr=[0, 40, 0], sp=[0, 24, 0], ch=[0, 14, 0], hd=[0, -10, 0], R=dict(p=[0.22, -0.92, 0.45], e=[-1, 0.4, 0], c=1), L=dict(p=[-0.22, -0.92, 0.45], e=[1, 0.4, 0], c=1))
    heave = pose(g, hips=[0, 0.8, -0.1], hr=[0, -6, 0], sp=[0, -8, 0], ch=[0, -10, 0], R=dict(p=[0.15, 0.1, 0.9], e=[-1, -0.8, 0], palm=[0, 1, 0], c=0.7), L=dict(p=[-0.15, 0.1, 0.9], e=[1, -0.8, 0], palm=[0, 1, 0], c=0.7))
    c['sig2'] = clip(keys=[K(0, g), K(0.16, up, 'io', 'angry'), K(18 / 60, plunge, 'acc', 'shout'), K(0.37, pose(plunge, hips=[0, 0.45, 0.09]), 'out'), K(0.52, heave, 'io', 'shout'), K(42 / 60, g, 'io', 'neutral')],
                     dur=42 / 60, phases=(18 / 60, 2 / 60, 22 / 60), limb='handR', fade=0.08, look=0.4)
    return c


# ---- the club (enma) ----------------------------------------------------------------------------------------------
def club():
    def W(d, two=1, lpos=-0.22): return dict(d=d, two=two, lpos=lpos)
    full = build('enma')
    base = full.pop('_stance')
    # holding: the club rides on the right shoulder, the free claw hangs forward
    g = pose(base, R=dict(p=[0.04, -0.38, 0.34], e=[-1, -0.6, -0.4], palm=[1, 0, 0], flex=0, c=[0.85, 0.9], spread=0),
             L=dict(p=[-0.05, -0.3, 0.6], e=[1, -0.4, -0.3], palm=[-0.3, -0.8, 0.4], c=[0.25, 0.7]), W=W([0.1, 0.62, -0.78], 0))
    c = {}
    c['idle'] = breathe(g, 3.0, depth=0.02, chest=3.5, hands=0.02, sway=0.022)
    c['walkF'] = stance_gait(g, 2.3, amp=0.3, lift=0.13, bob=0.036, sway=0.028, lean=6, heel=4)
    c['walkB'] = stance_gait(g, 2.1, amp=0.26, lift=0.1, bob=0.03, sway=0.022, lean=1, heel=4, push=10)
    # the club stays on the shoulder; the free claw swings
    c['run'] = weapon_run(g, lambda s, k, o: (o.__setitem__(HL + 2, o[HL + 2] + s * 0.36), o.__setitem__(HL + 1, o[HL + 1] + max(0, s) * 0.2), o.__setitem__(HRH + 1, o[HRH + 1] + k * 0.02)),
        speed=6.8, lean=30, bob=0.05, turn=11,
        R=dict(p=[-0.14, -0.4, 0.34], e=[-1, -0.6, -0.4], palm=[1, 0, 0], flex=0, c=[0.85, 0.9], spread=0),
        L=dict(p=[0.3, -0.5, 0.18], e=[0.7, -0.3, -1], palm=[-0.6, -0.5, 0.3], c=[0.35, 0.7]), W=W([-0.5, 0.55, -0.67], 0))
    c['heavy'] = attack(g, (0.3, 0.12, 0.46), limb='weapon', over=0.07,                    # hauled back over the head, then the whole weight down
        anti=dict(hips=[0, 0.77, -0.12], hr=[-24, -4, -6], sp=[-10, -10, -4], ch=[-14, -12, -4], R=dict(p=[-0.28, 0.45, -0.1], e=[-1, -0.2, -0.4]), W=W([0.05, 0.4, -0.92])),
        chamber=dict(hips=[0, 0.82, -0.04], ch=[-12, -20, 0], R=dict(p=[0.0, 0.85, -0.05]), W=W([0.0, -0.2, -0.98]), fr=dict(p=[-0.28, 0.14, 0.62])),
        strike=dict(hips=[0, 0.6, 0.26], hr=[22, 24, 4], sp=[10, 22, 0], ch=[10, 18, 0], hd=[0, 16, 0], R=dict(p=[0.26, -0.34, 0.94], e=[-1, -0.3, 0]),
                    fr=dict(p=[-0.3, 0, 0.8], pitch=0), fl=dict(p=[0.34, 0, -0.36], pitch=28, yaw=44), W=W([0, -0.32, 0.95])),
        follow=dict(hips=[0, 0.55, 0.28], R=dict(p=[0.34, -0.66, 0.66]), W=W([0.05, -0.55, 0.83]), ch=[10, 24, 0]),
        back=dict(hips=[0, 0.68, 0.08], W=W([0.1, 0.1, 0.99])))
    c['uppercut'] = attack(g, (0.24, 0.12, 0.48), limb='weapon', over=0.07,                # dragged along the ground and ripped upward
        anti=dict(hips=[0, 0.58, -0.04], hr=[-30, 24, 4], sp=[-8, 18, 0], ch=[-10, 12, 0], R=dict(p=[-0.1, -0.78, 0.2], e=[-1, 0, -0.6]), W=W([-0.25, -0.35, -0.9])),
        chamber=dict(hips=[0, 0.54, 0.04], R=dict(p=[0.0, -0.9, 0.3]), W=W([-0.15, -0.7, -0.2])),
        strike=dict(hips=[0, 0.86, 0.2], hr=[24, -8, 0], sp=[8, -10, 0], ch=[10, -16, 0], hd=[0, -10, 0], R=dict(p=[0.16, 0.36, 0.9], e=[-1, -0.8, 0]),
                    fr=dict(p=[-0.28, 0, 0.66], pitch=30), fl=dict(p=[0.32, 0, -0.3], pitch=46), W=W([0.0, 0.6, 0.8])),
        through=True, follow=dict(R=dict(p=[0.1, 0.86, 0.36]), ch=[12, -20, 0], W=W([0.0, 0.92, -0.38])),
        back=dict(hips=[0, 0.76, 0.04], R=dict(p=[0.1, -0.1, 0.6]), W=W([0.1, 0.8, -0.5])))
    c['sweep'] = attack(g, (0.26, 0.11, 0.44), limb='weapon', over=0.05,                   # a low scythe of a swing
        anti=dict(hips=[0, 0.62, -0.1], hr=[-32, 12, 0], sp=[12, 12, 0], ch=[16, 6, 0], R=dict(p=[-0.62, -0.5, 0.25], e=[-1, -0.4, -0.6]), W=W([-0.82, -0.2, -0.3])),
        chamber=dict(hips=[0, 0.54, -0.12], W=W([-0.94, -0.3, 0.1])),
        strike=dict(hips=[0, 0.5, 0.1], hr=[20, 26, 0], sp=[-12, 18, 0], ch=[-16, 8, 0], hd=[0, 8, 0], R=dict(p=[0.0, -0.8, 0.66], e=[-1, -0.2, 0]),
                    fr=dict(p=[-0.4, 0, 0.6], yaw=-22, pitch=0), fl=dict(p=[0.36, 0, -0.38], pitch=34), W=W([-0.1, -0.27, 0.96])),
        follow=dict(hr=[44, 24, 0], R=dict(p=[0.12, -0.72, 0.68]), W=W([0.9, -0.24, 0.36])),
        back=dict(hips=[0, 0.68, 0.0], W=W([-0.3, 0.3, 0.9])))
    c['jab'] = attack(g, (0.12, 0.08, 0.26), limb='weapon', over=0.05, expr='angry',       # a short ram with the head of the club
        anti=dict(hr=[10, 8, 0], R=dict(p=[0.2, -0.3, 0.2]), W=W([0, 0.14, 1], 1, -0.2)),
        chamber=dict(hips=[0, 0.73, -0.08], R=dict(p=[0.22, -0.28, 0.14])),
        strike=dict(hips=[0, 0.7, 0.2], hr=[34, 14, 0], sp=[8, 10, 0], ch=[12, 6, 0], R=dict(p=[0.16, -0.04, 1.02], e=[-1, -0.6, 0]), fr=dict(p=[-0.28, 0, 0.72], pitch=0), W=W([0, 0, 1], 1, -0.2)))
    guard = pose(g, hips=[0, 0.7, -0.07], hr=[14, 8, 0], sp=[0, 12, 0], ch=[0, 10, 0], hd=[0, 14, 0], R=dict(p=[0.34, -0.2, 0.55], e=[-0.8, -1, 0]), W=W([0.35, 0.94, 0.05], 1, -0.22))
    c['block'] = timed([K(0, guard), K(0.06, pose(guard, hips=[0, 0.68, -0.09]), 'snap'), K(0.2, guard)], fade=0.08, look=0.4, expr='angry')
    out = {n: v for n, v in full.items()}
    out.update(c)
    return out


# ---- winning, each in their own way ----------------------------------------------------------------------------------
def wins(sets):
    def make(name, keys, **o):
        o.setdefault('fade', 0.16); o.setdefault('look', 0.3)
        sets[name]['win'] = timed(keys, **o)

    # hisame: lowers the blade, stands the naginata beside, a shallow nod
    g = sets['hisame']['idle']['cyc'](0.0)
    upright = pose(g, hips=[0, 0.93, 0], hr=[-4, 0, 0], sp=[0, -2, 0], ch=[0, -3, 0], hd=[-8, 0, 0], R=dict(p=[-0.32, -0.55, 0.3], e=[-1, -0.3, -0.4], palm=[1, 0, 0]),
                   L=dict(p=[0.36, -0.9, 0.14], e=[1, 0, -0.6], palm=[-1, 0, 0], c=0.35), fr=dict(p=[-0.12, 0, 0.12], yaw=-10, pitch=0), fl=dict(p=[0.14, 0, -0.04], yaw=24, pitch=0),
                   W=dict(d=[-0.08, 1, 0.04], two=0, lpos=-0.5))
    make('hisame', [K(0, g), K(0.3, pose(g, hips=[0, 0.84, 0], W=dict(d=[0, -0.05, 1], two=0), L=dict(p=[0.34, -0.66, 0.4], e=[1, 0.1, -0.2])), 'io', 'angry'), K(0.75, upright, 'io', 'neutral'),
                    K(1.3, pose(upright, hd=[-10, 16, 0], ch=[0, 4, 0]), 'io', 'closed'), K(1.75, pose(upright, hips=[0.02, 0.925, 0]), 'io', 'smirk'), K(2.6, pose(upright, hd=[-20, -3, 3]), 'io', 'smirk')])

    # wukong: a twirl of the staff, then it goes across the shoulders and he rocks on one hip, scratching
    g = sets['wukong']['idle']['cyc'](0.0)
    def W(d): return dict(d=d, two=0)
    twirl = [K(0.12, pose(g, R=dict(p=[0.1, 0.1, 0.8]), W=W([0, 1, 0.1])), 'io', 'smirk'), K(0.22, pose(g, R=dict(p=[0.1, 0.12, 0.8]), W=W([-1, 0.1, 0.1])), 'lin'),
             K(0.32, pose(g, R=dict(p=[0.1, 0.1, 0.8]), W=W([0, -1, 0.1])), 'lin'), K(0.42, pose(g, R=dict(p=[0.1, 0.08, 0.8]), W=W([1, 0, 0.15])), 'lin')]
    perch = pose(g, hips=[-0.08, 0.86, 0], hr=[-12, -4, 8], sp=[0, -4, -6], ch=[0, -6, -4], hd=[-14, -6, 12], R=dict(p=[-0.55, 0.12, -0.05], e=[-1, -0.7, 0], palm=[0, 0, 1], c=0.8),
                 L=dict(p=[0.34, -0.55, 0.3], e=[1, -0.3, -0.5], palm=[-0.4, 0.2, -1], flex=30, c=[0.5, 0.8]), fr=dict(pitch=0), fl=dict(p=[g[39], 0.1, g[41]], pitch=40), W=W([1, 0.18, 0.05]))
    make('wukong', [K(0, g)] + twirl + [K(0.75, perch, 'io', 'smirk'), K(1.0, pose(perch, L=dict(p=[0.3, -0.48, 0.34]), hips=[-0.07, 0.87, 0]), 'io', 'shout'), K(1.2, perch, 'io'),
                                        K(1.45, pose(perch, L=dict(p=[0.3, -0.47, 0.34]), hd=[-6, -10, -10]), 'io', 'smirk'), K(2.3, pose(perch, hips=[-0.06, 0.875, 0], hd=[-18, 0, 8]), 'io', 'smirk')])

    # lingyu: the palms circle once and meet in a salute, a small bow
    g = sets['lingyu']['idle']['cyc'](0.0)
    tall = pose(g, hips=[0, 0.925, 0], hr=[-14, -2, 0], sp=[0, -2, 0], ch=[0, -3, 0], fr=dict(pitch=0), fl=dict(pitch=0))
    spread = pose(tall, R=dict(p=[-0.62, 0.45, 0.3], palm=[0, 1, 0], flex=0, spread=0.5), L=dict(p=[0.62, 0.45, 0.3], palm=[0, 1, 0], flex=0, spread=0.5))
    meet = pose(tall, R=dict(p=[0.36, -0.22, 0.56], e=[-1, -0.8, 0], palm=[1, 0, 0], flex=-20, c=0.9), L=dict(p=[-0.36, -0.22, 0.56], e=[1, -0.8, 0], palm=[-1, 0, 0], flex=-20, c=0.05))
    make('lingyu', [K(0, g), K(0.45, spread, 'io', 'neutral'), K(0.95, meet, 'io', 'neutral'), K(1.45, pose(meet, sp=[0, 12, 0], ch=[0, 14, 0], hd=[-6, 20, 0]), 'io', 'closed'),
                    K(2.0, pose(meet, hd=[-18, -2, 8]), 'io', 'smirk'), K(2.7, pose(meet, hips=[0.02, 0.92, 0], hd=[-22, -4, 10]), 'io', 'smirk')])

    # jackpot: hops with both fists shaking, then hugs the winnings
    g = sets['jackpot']['idle']['cyc'](0.0)
    def up(x, lift): return pose(g, hips=[x, 0.8 + lift, -0.04], hr=[0, -4, x * 90], sp=[0, -8, x * 60], ch=[0, -10, 0], hd=[-10, -16, -x * 150],
                                 R=dict(p=[-0.35 + x, 0.75, 0.3], e=[-1, -0.4, 0], c=1), L=dict(p=[0.35 + x, 0.55 + lift, 0.35], e=[1, -0.4, 0], c=1),
                                 fr=dict(p=[g[53], lift if x > 0 else 0, g[55]], pitch=20), fl=dict(p=[g[39], lift if x < 0 else 0, g[41]], pitch=26))
    hug = pose(g, hips=[0, 0.58, 0], sp=[0, 26, 0], ch=[0, 18, 0], hd=[-12, -10, 14], R=dict(p=[0.55, -0.35, 0.42], e=[-1, -0.6, 0], c=0.5), L=dict(p=[-0.55, -0.45, 0.42], e=[1, -0.6, 0], c=0.5))
    make('jackpot', [K(0, g), K(0.16, pose(g, hips=[0, 0.46, -0.06]), 'io'), K(0.34, up(0.06, 0.14), 'out', 'shout'), K(0.5, pose(g, hips=[0.04, 0.55, -0.05]), 'in'), K(0.68, up(-0.07, 0.16), 'out', 'shout'),
                     K(0.84, pose(g, hips=[-0.04, 0.55, -0.05]), 'in'), K(1.02, up(0.04, 0.1), 'out', 'shout'), K(1.35, hug, 'io', 'smirk'), K(1.65, pose(hug, hips=[0.03, 0.59, 0], hd=[-4, -6, -12]), 'io', 'smirk'),
                     K(2.3, pose(hug, hips=[-0.03, 0.58, 0], hd=[-16, -12, 16]), 'io', 'smirk')])

    # seiran: a turn of both fans, one snaps open over the shoulder
    g = sets['seiran']['idle']['cyc'](0.0)
    def F(r, l): return dict(W=dict(d=r), WL=dict(d=l))
    sweep = pose(g, hips=[0.04, 0.88, 0], hr=[30, 0, 6], R=dict(p=[0.4, 0.0, 0.62]), L=dict(p=[0.14, 0.34, 0.62]), **F([1, 0.3, 0], [-0.3, 1, 0.3]))
    pose_ = pose(g, hips=[-0.07, 0.9, 0], hr=[-22, -4, 9], sp=[0, -6, -8], ch=[0, -8, -4], hd=[-16, -6, -10], R=dict(p=[-0.12, 0.3, 0.45], e=[-1, -1, 0]),
                 L=dict(p=[0.5, -0.62, -0.1], e=[1, -0.2, -0.6]), fr=dict(p=[-0.02, 0, 0.3], pitch=4), fl=dict(p=[0.1, 0.06, -0.05], pitch=38), **F([0.5, 0.82, 0.25], [0.6, -0.5, -0.4]))
    make('seiran', [K(0, g), K(0.3, sweep, 'io', 'smirk'), K(0.55, pose(g, hr=[-50, 0, -4], R=dict(p=[-0.6, 0.2, 0.3]), L=dict(p=[0.7, 0.2, 0.2]), **F([-1, 0.4, 0], [1, 0.4, 0])), 'io'),
                    K(0.95, pose_, 'io', 'smirk'), K(1.5, pose(pose_, hips=[-0.055, 0.895, 0], hd=[-8, -10, -4]), 'io', 'smirk'), K(2.5, pose(pose_, hd=[-22, -4, -14]), 'io', 'smirk')])


    # enma, gozan: both fists low and wide, chest open, a slow roar
    for fid, name in (('enma', 'enma'), ('gozan', 'gozan')):
        g = sets[fid]['idle']['cyc'](0.0)
        wide = pose(g, hips=[0, 0.9, -0.02], hr=[-4, -4, 0], sp=[0, -6, 0], ch=[0, -8, 0], hd=[-8, -10, 0],
                    R=dict(p=[-0.72, -0.55, 0.16], e=[-1, 0.2, -0.4]), L=dict(p=[0.72, -0.55, 0.16], e=[1, 0.2, -0.4]))
        if fid == 'enma': wide = pose(wide, R=dict(p=[-0.5, -0.1, 0.3], e=[-1, -0.6, -0.2]), W=dict(d=[-0.35, 0.8, -0.45], two=0))
        sets[name]['win'] = timed([K(0, g), K(0.3, pose(g, hips=[0, 0.7, -0.04], sp=[0, 16, 0], hd=[0, 14, 0]), 'io', 'angry'), K(0.6, mix(g, wide, 1.06), 'acc', 'shout'),
                                   K(0.85, wide, 'io', 'shout'), K(1.5, pose(wide, ch=[0, -12, 0], hd=[-8, -16, 4]), 'io', 'shout'), K(2.4, pose(wide, hd=[-14, -4, -3]), 'io', 'smirk')], fade=0.18, look=0.2)
    # kuroha: the wings fling open and stay open, the blades well clear of the body
    g = sets['kuroha']['idle']['cyc'](0.0)
    def wing(side, y, z): return dict(p=[side * 0.8, y, z], e=[side * 0.4, -1, -0.3], palm=[0, -1, 0.2], c=0.3)
    spread = pose(g, hips=[0, 0.92, -0.02], ch=[0, -8, 0], hd=[0, -12, 0], R=wing(-1, 0.15, -0.1), L=wing(1, 0.15, -0.1))
    low = pose(g, hips=[0, 0.9, -0.02], hd=[18, 6, 10], R=wing(-1, -0.5, -0.12), L=wing(1, -0.5, -0.12))
    sets['kuroha']['win'] = timed([K(0, g), K(0.3, pose(g, hips=[0, 0.76, 0]), 'io', 'angry'), K(0.55, mix(g, spread, 1.06), 'acc', 'shout'), K(0.8, spread, 'io', 'shout'),
                                   K(1.5, low, 'io', 'smirk'), K(2.3, pose(low, hd=[24, 10, 12]), 'io', 'smirk')], fade=0.15, look=0.2)

# ---- wukong stands mirrored and open: left foot and left hand lead on the staff (the stance of moves/wukong.py) --------
def monkey_stance():
    return pose(RAIKEN, hips=[0, 0.8, 0], hr=[-58, 8, 0], sp=[-12, 6, 0], ch=[-16, 4, 0], hd=[-22, 4, 0],
                fl=dict(p=[0.14, 0, 0.42], yaw=-20, pitch=6), fr=dict(p=[-0.24, 0, -0.26], yaw=-66, pitch=18),
                R=dict(p=[-0.42, -0.56, 0.26], e=[-1, -0.1, -0.6], palm=[1, 0, 0], c=[0.85, 0.9]), L=dict(p=[0.3, -0.5, 0.45], e=[1, -0.6, 0]),
                W=dict(d=[0.1, 0.42, 0.9], two=1, lpos=0.42))


def rebase(c, ref, new):
    """The same movement from another stance: every frame keeps its difference to `ref` and applies it to `new`."""
    delta = [new[i] - ref[i] for i in range(N)]

    def move(p):
        out = [p[i] + delta[i] for i in range(N)]
        for h in (HL, HRH):
            for i in (10, 11): out[h + i] = min(1.0, max(0.0, out[h + i]))
        for f in (FL, FR): out[f + 1] = max(0.0, out[f + 1]); out[f + 7] = p[f + 7]
        for i in (WR_ON, TWO, WL_ON): out[i] = min(1.0, max(0.0, out[i]))
        return out
    if c['keys']: return dict(c, keys=[(k[0], move(k[1])) + tuple(k[2:]) for k in c['keys']])
    return dict(c, cyc=lambda t, f=c['cyc']: move(f(t)))


# upright clips only: thrown and lying poses have no stance to keep
MONKEY = ['crouch', 'block', 'blockHit', 'crouchBlock', 'guardBreak', 'hitHigh', 'hitLow', 'hitHeavy', 'jump', 'fall', 'land', 'airdash', 'backdash', 'sidestep']


def all_sets():
    """prefix -> { clip name: clip }. '' is the shared set."""
    shared = build('raiken'); shared.pop('_stance')
    enma = club()
    sets = {'': shared, 'enma': enma, 'gozan': gozan(), 'hisame': naginata(), 'wukong': staff(), 'seiran': fans(), 'jackpot': gremlin(), 'kuroha': wings(), 'lingyu': palms()}
    wins(sets)
    wk = monkey_stance()
    for name in MONKEY:
        sets['wukong'][name] = rebase(shared[name], RAIKEN, wk)
        if name in ('backdash', 'guardBreak', 'hitHigh', 'blockHit', 'fall'):          # these draw the rear hand in: keep it outside the chest
            out_ = list(wk); out_[HRH] -= 0.3
            if name in ('guardBreak', 'hitHigh'): out_[HL] += 0.52; out_[HL + 2] += 0.26
            sets['wukong'][name] = rebase(shared[name], RAIKEN, out_)
        if name == 'fall':          # the airborne feet are hip-relative: keep each on its own side
            inner = sets['wukong'][name]['cyc']
            sets['wukong'][name]['cyc'] = lambda t, f=inner: [v + (-0.14 if i == FR + 8 else 0.14 if i == FL + 8 else 0.0) for i, v in enumerate(f(t))]
    for name, speed, amp, lift, bob, sway, lean, push in (('walkF', 3.2, 0.29, 0.1, 0.03, 0.03, 5, 16), ('walkB', 2.6, 0.25, 0.08, 0.026, 0.02, 0, 10)):
        sets['wukong'][name] = stance_gait(pose(wk, fr=dict(p=[-0.4, 0, -0.24]), fl=dict(p=[0.28, 0, 0.4]), R=dict(p=[-0.62, -0.54, 0.3])), speed, amp=amp, lift=lift, bob=bob, sway=sway, lean=lean, push=push)
    return sets
