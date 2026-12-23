# The shared set and the heavy (enma, gozan) sets. Ported from ../src/fighters/anim/clips.js, with sharper recoveries,
# settles, a sidestep and signature clips. build(style) -> { name: clip }.
import math
from poses import *

TAU = math.pi * 2
sin, cos = math.sin, math.cos


def sm(x): return 0.0 if x <= 0 else 1.0 if x >= 1 else x * x * (3 - 2 * x)
def frac(x): return x - math.floor(x)


# ---- stances ---------------------------------------------------------------------------------------------------------
# RAIKEN: light, narrow and side-on, up on the balls of the feet. Right hand and foot lead (nearest the camera).
RAIKEN = pose(None,
    hips=[0, 0.875, 0], hr=[-10, 5, 0], sp=[-4, 4, 0], ch=[-7, 4, 0], hd=[0, 8, 0],
    R=dict(p=[0.14, -0.1, 0.66], e=[-0.45, -1, -0.1], palm=[1, -0.25, 0], c=[0.85, 0.9]),
    L=dict(p=[-0.2, 0.06, 0.45], e=[0.55, -1, -0.1], palm=[-1, 0, 0.1], c=[1, 1]),
    fr=dict(p=[-0.11, 0, 0.36], yaw=-4, pitch=10),
    fl=dict(p=[0.16, 0, -0.24], yaw=48, pitch=24))

# ENMA: wide, low, heavy. Claws open, one low in front, one hanging high behind, chin down.
ENMA = pose(None,
    hips=[0, 0.745, -0.02], hr=[-14, 8, 0], sp=[-4, 8, 0], ch=[-8, 9, 0], hd=[0, 6, 0],
    R=dict(p=[-0.18, -0.56, 0.66], e=[-1, -0.3, -0.5], palm=[0.3, -1, 0.25], flex=-14, c=[0.2, 0.7], spread=1),
    L=dict(p=[0.04, 0.46, 0.4], e=[1, 0, -0.3], palm=[-0.2, -0.6, 1], flex=-20, c=[0.25, 0.75], spread=1),
    fr=dict(p=[-0.28, 0, 0.5], yaw=-16, pitch=0),
    fl=dict(p=[0.33, 0, -0.38], yaw=56, pitch=6))

# GOZAN: the mountain. Very wide, upright back, both fists hanging heavy and forward like boulders.
GOZAN = pose(ENMA,
    hips=[0, 0.77, -0.02], hr=[-17, 3, 0], sp=[-5, 4, 0], ch=[-8, 4, 0], hd=[-15, 0, 0],          # upright, near shoulder back, face to the camera
    R=dict(p=[-0.62, -0.7, 0.2], e=[-1, 0.15, -0.1], palm=[0.6, -0.3, -0.7], flex=0, c=[0.85, 0.9], spread=0),
    L=dict(p=[0.64, -0.6, 0.34], e=[1, 0.1, -0.05], palm=[-0.6, -0.5, -0.4], flex=0, c=[0.85, 0.9], spread=0),
    fr=dict(p=[-0.36, 0, 0.42], yaw=-20),
    fl=dict(p=[0.4, 0, -0.34], yaw=52))


def gait(base, center, heel, push, duty, amp, lift, speed, bob, kick=0.0, arms=None, lean=0.0, dur=None, split=0.5, **o):
    """Each foot is on the ground `duty` of the cycle and travels 2*amp backwards, so it can match ground speed exactly."""
    cycle = 2 * amp / duty

    def cyc(u):
        out = list(base)
        for i in range(2):
            f = FR if i else FL
            p = frac(u + (0 if i else split))          # split: 0.5 alternates, near 0 bounds
            c = center[i]
            if p < duty:
                s = p / duty
                out[f + 2] = c + amp - 2 * amp * s
                out[f + 1] = 0
                out[f + 4] = heel + sm((s - 0.6) / 0.4) * push          # roll off the ball
            else:
                s = (p - duty) / (1 - duty)
                out[f + 2] = c - amp + 2 * amp * sm(s)
                out[f + 1] = lift * sin(math.pi * s) ** 0.8 + 0.001 + kick * max(0, sin(math.pi * min(1, s * 1.5)))
                out[f + 4] = heel + (1 - s) * (push + kick * 140) - sm((s - 0.7) / 0.3) * push * 0.3
        a = TAU * 2 * (u - duty * 0.5)
        out[HIPS + 1] += bob * (-cos(a) if duty < 0.4 else sin(a))
        out[HR + 1] += lean
        if arms: arms(u, out)
        return out

    c = clip(cyc=cyc, dur=cycle / speed, loop=True, fade=0.14, look=0.8, speed=speed, cycle=cycle)
    c.update(o)
    return c


def build(style):
    en = style in ('enma', 'gozan')
    g = GOZAN if style == 'gozan' else ENMA if style == 'enma' else RAIKEN
    gz = style == 'gozan'

    def H(dx=0.0, dy=0.0, dz=0.0): return [g[HIPS] + dx, g[HIPS + 1] + dy, g[HIPS + 2] + dz]
    R0 = (g[FR], g[FR + 2]); L0 = (g[FL], g[FL + 2])
    def fr(dz=0.0, lift=0.0, **o): return dict(p=[R0[0], lift, R0[1] + dz], **o)
    def fl(dz=0.0, lift=0.0, **o): return dict(p=[L0[0], lift, L0[1] + dz], **o)
    hr0 = g[HR]
    clips = {}

    def add(name, c):
        if c.get('expr') == 'neutral' and en and name in ('idle', 'walkF', 'walkB', 'run'):
            c['expr'] = 'angry'
        clips[name] = c

    # ---- idle ----
    if en:
        T = 3.4 if gz else 2.8

        def idle(t):
            out = list(g)
            w = TAU * t / T
            b, b2, sway = sin(w), sin(w - 0.9), sin(w)
            out[HIPS + 1] += b * 0.018 - 0.006; out[HIPS] += sway * 0.02; out[HIPS + 2] += sin(w - 1.2) * 0.016
            out[CH + 1] -= b2 * 4; out[SP + 1] -= b2 * 1.5; out[HD + 1] += b2 * 2; out[HD] += sin(w - 1.6) * 4
            out[HRH + 1] += sin(w - 1.3) * 0.04; out[HL + 1] += sin(w - 1.6) * 0.045; out[HRH + 2] += sway * 0.03
            flex = 0.5 + 0.5 * sin(2 * w)
            if not gz:
                out[HRH + 11] += flex * 0.18; out[HL + 11] -= flex * 0.15
            return out
        add('idle', clip(cyc=idle, dur=T, loop=True, fade=0.2, expr='angry'))
    else:
        T = 2.2

        def idle(t):
            out = list(g)
            u = frac(t / 0.55)          # bouncing: quick rise off the balls of the feet, soft catch
            b = sin(math.pi * u) ** 1.4 - 0.55
            lag = sin(math.pi * frac(u - 0.16)) - 0.6
            sway = sin(TAU * t / T)
            out[HIPS + 1] += b * 0.028; out[HIPS + 2] += sway * 0.03; out[HIPS] += sin(TAU * t / T - 1.1) * 0.012
            out[FR + 4] += 6 + b * 12; out[FL + 4] += b * 12
            out[HRH + 1] += lag * 0.05; out[HL + 1] += lag * 0.032; out[HRH + 2] += sway * 0.04; out[HL + 2] -= sway * 0.02
            out[HR] += sway * 3; out[SP + 1] -= b * 2; out[HD + 1] += lag * 2
            return out
        add('idle', clip(cyc=idle, dur=T, loop=True, fade=0.18))

    # ---- movement ----
    def guard_arms(amp):
        def f(u, out):
            out[HRH + 2] += amp * sin(TAU * u); out[HL + 2] -= amp * sin(TAU * u)
            out[HRH + 1] += amp * 0.5 * cos(TAU * 2 * u); out[HL + 1] += amp * 0.5 * cos(TAU * 2 * u)
            out[HR] += amp * 100 * sin(TAU * u); out[SP] -= amp * 55 * sin(TAU * u - 0.3); out[CH] -= amp * 120 * sin(TAU * u - 0.55); out[HD] += amp * 14 * sin(TAU * u - 0.9)
            out[HIPS] += amp * 0.25 * sin(TAU * u + 0.4)
        return f

    walk_base = pose(g, hips=H(0, -0.02 if en else -0.04, 0))
    common = dict(center=[-0.24, 0.36] if en else [L0[1] + 0.02, R0[1]], heel=g[FR + 4], duty=0.55, speed=(2.0 if gz else 2.3) if en else 3.0, bob=(0.038 if gz else 0.03) if en else 0.022)
    add('walkF', gait(walk_base, amp=0.29, lift=(0.16 if gz else 0.13) if en else 0.06, push=14 if en else 20, arms=guard_arms(0.09 if en else 0.04), lean=7 if en else 4, **common))
    add('walkB', gait(pose(walk_base, sp=[3, -1, 0], R=dict(p=[-0.18, -0.3, 0.6] if en else [0.14, 0.02, 0.6])), amp=0.26, lift=0.1 if en else 0.05, push=12, arms=guard_arms(0.03), lean=4, **common))

    if en:
        run_base = pose(g, hips=[0, 0.79, 0.04], hr=[-4, 34, 0], sp=[0, 13, 0], ch=[0, 8, 0], hd=[0, 2, 0],
            R=dict(p=[-0.35, -0.55, -0.72], e=[-0.4, 1, 0], palm=[0, -0.4, 1], flex=-30), L=dict(p=[0.4, -0.2, -0.85], e=[0.4, 1, 0], palm=[0, -0.4, 1], flex=-30),
            fr=dict(p=[-0.17, 0, 0], yaw=-4), fl=dict(p=[0.17, 0, 0], yaw=4))
    else:
        run_base = pose(g, hips=[0, 0.85, 0.03], hr=[-6, 29, 0], sp=[0, 11, 0], ch=[0, 8, 0], hd=[0, 4, 0],
            R=dict(p=[-0.12, -0.55, 0.2], e=[-0.6, -0.3, -1], palm=[1, 0, 0]), L=dict(p=[0.12, -0.55, 0.2], e=[0.6, -0.3, -1], palm=[-1, 0, 0]),
            fr=dict(p=[-0.09, 0, 0], yaw=0), fl=dict(p=[0.09, 0, 0], yaw=0))

    def run_arms(u, out):
        s = sin(TAU * (u - 0.08)); c = cos(TAU * (u - 0.08))
        out[HR] += s * (14 if en else 10); out[CH] -= s * (16 if en else 14); out[HD] += s * 2
        if en:          # claws trailing low, barely swinging: all the power is in the shoulders
            out[HRH + 1] += c * 0.1; out[HL + 1] -= c * 0.1; out[HRH + 2] += s * 0.16; out[HL + 2] -= s * 0.16
        else:           # sprinter's pump
            out[HRH + 2] -= s * 0.56; out[HL + 2] += s * 0.56
            out[HRH + 1] += max(0, -s) * 0.45; out[HL + 1] += max(0, s) * 0.45

    add('run', gait(run_base, center=[0.1, 0.1], heel=18, push=50, duty=0.27, amp=0.46, lift=0.13 if gz else 0.27, kick=0.02 if gz else 0.14 if en else 0.2,
        speed=(6.3 if gz else 6.8) if en else 7.2, bob=0.05 if en else 0.045, arms=run_arms, expr='angry'))

    add('backdash', timed([
        K(0, pose(g, hips=H(0, -0.1, 0.05), sp=[0, 14, 0], L=dict(p=[-0.1, -0.2, 0.62]))),
        K(0.07, pose(g, hips=H(0, 0.02, -0.16), hr=[hr0, -14, 0], sp=[0, -8, 0], fr=fr(-0.05, 0.2, pitch=-10), fl=fl(-0.1, 0.1, pitch=30), R=dict(p=[-0.06, -0.05, 0.85]), L=dict(p=[0.38, -0.18, 0.55])), 'snap'),
        K(0.22, pose(g, hips=H(0, -0.02, -0.1), hr=[hr0, -6, 0], fr=fr(0, 0.06), fl=fl(-0.08, 0.02)), 'io'),
        K(0.34, pose(g, hips=H(0, -0.1, 0), sp=[0, 12, 0], **({} if en else dict(L=dict(p=[-0.12, -0.1, 0.64])))), 'io'),
        K(0.48, g)], fade=0.06, then='idle'))

    # sidestep: dip, throw the hips to the side away from the line, plant, roll back into stance
    add('sidestep', timed([
        K(0, g),
        K(0.07, pose(g, hips=H(-0.06, -0.13, 0.0), sp=[0, 12, -10], ch=[0, 4, -8], hd=[0, 10, 0], fr=fr(-0.02, 0.07), fl=fl(0.02), **({} if en else dict(L=dict(p=[-0.16, 0.0, 0.62])))), 'out'),
        K(0.18, pose(g, hips=H(-0.12, -0.08, -0.02), hr=[hr0 + 18, 4, -8], sp=[6, 8, -12], ch=[10, 4, -8], fr=dict(p=[R0[0] - 0.14, 0.0, R0[1] - 0.12], yaw=-14), fl=fl(0.0, 0.05)), 'io'),
        K(0.30, pose(g, hips=H(-0.03, -0.11, 0.0), sp=[0, 10, 3]), 'io'),
        K(0.40, g, 'io')], fade=0.05, then='idle', look=1.0))

    low = pose(g, hips=[0, 0.55 if en else 0.56, -0.04], hr=[hr0, 16, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 4, 0], R=dict(p=[0.1, -0.02, 0.62]), fl=fl(-0.04, 0, pitch=40))
    TC = 2.6 if en else 1.4

    def crouch(t):
        out = list(low); b = sin(TAU * t / TC)
        out[HIPS + 1] += b * 0.008; out[CH + 1] -= b * 1.5; out[HRH + 1] += b * 0.015; out[HL + 1] += sin(TAU * t / TC - 0.7) * 0.012
        return out
    add('crouch', clip(cyc=crouch, dur=TC, loop=True))

    # ---- air ----
    air = pose(g, hips=[0, 0.95, 0], fr=dict(k=[-0.06, -0.6, 0.3], pitch=25, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.68, -0.3], pitch=45, knee=[0, 0, 1]))
    tuck = pose(air, hr=[hr0 * 0.6, 8, 0], sp=[0, 8, 0],
        fr=dict(k=[-0.08, -0.36, 0.42], pitch=30), fl=dict(k=[0.12, -0.52, -0.22], pitch=55),
        R=dict(p=[-0.6, -0.1, 0.45] if en else [-0.15, -0.25, 0.65]), L=dict(p=[0.65, 0.3, -0.1] if en else [0.3, 0.05, 0.4]))
    add('jump', timed([
        K(0, pose(g, hips=H(0, -0.2), sp=[0, 18, 0], R=dict(p=[-0.3, -0.7, -0.2]), L=dict(p=[0.3, -0.7, -0.2]))),
        K(0.13, pose(air, hips=[0, 0.99, 0.02], sp=[0, -5, 0], fr=dict(k=[-0.04, -0.97, 0.05], pitch=50), fl=dict(k=[0.06, -0.95, -0.18], pitch=60), R=dict(p=[-0.3, 0.35, 0.55]), L=dict(p=[0.3, 0.45, 0.3])), 'snap'),
        K(0.36, tuck, 'io'),
        K(0.7, pose(tuck, fr=dict(k=[-0.08, -0.45, 0.38]), sp=[0, 4, 0]), 'io')], fade=0.05, plant=False))
    falling = pose(air, hr=[hr0 * 0.6, 4, 0], sp=[0, 4, 0], hd=[0, 18, 0],
        R=dict(p=[-0.76, 0.02, -0.34], e=[-1, -0.5, -0.3], c=0.3), L=dict(p=[0.4, 0.55, 0.45], e=[1, -0.4, -0.3], c=0.3),
        fr=dict(k=[-0.06, -0.84, 0.28], pitch=20), fl=dict(k=[0.1, -0.78, -0.3], pitch=35))

    def fall(t):
        out = list(falling); f = sin(TAU * t / 0.6)
        out[HRH + 1] += f * 0.05; out[HL + 1] -= f * 0.05; out[FR + 10] += f * 0.03; out[FL + 10] -= f * 0.03; out[CH + 1] += sin(TAU * t / 0.6 - 1) * 1.5
        return out
    add('fall', clip(cyc=fall, dur=0.6, loop=True, plant=False, fade=0.18))
    squash = pose(g, hips=H(0, -0.27, 0.02), hr=[hr0, 20, 0], sp=[0, 16, 0], hd=[0, 14, 0], R=dict(p=[-0.3, -0.66, 0.4]), L=dict(p=[0.45, -0.55, 0.15]), fr=fr(0.03), fl=fl(-0.04))
    add('land', timed([K(0, mix(g, squash, 0.75)), K(0.06, squash, 'snap'), K(0.13, mix(squash, g, 0.12), 'io'), K(0.27, mix(g, squash, -0.06), 'io'), K(0.38, g, 'io')], fade=0.09, then='idle'))

    dash_air = pose(air, hips=[0, 0.95, 0.05], hr=[8, 46, 0], sp=[0, 8, 0], ch=[0, 2, 0], hd=[0, 8, 0],
        R=dict(p=[-0.2, 0, 0.85] if en else [-0.3, -0.55, -0.7], e=[-1, 0.2, 0]), L=dict(p=[0.55, -0.3, -0.6] if en else [0.3, -0.55, -0.7], e=[1, 0.2, 0]),
        fr=dict(k=[-0.05, -0.55, -0.2], pitch=50), fl=dict(k=[0.1, -0.5, -0.7], pitch=65))

    def airdash(t):
        out = list(dash_air); f = sin(TAU * t * 8)
        out[FL + 9] += f * 0.02; out[HRH + 1] += f * 0.015
        return out
    add('airdash', clip(cyc=airdash, dur=0.5, loop=True, plant=False, fade=0.06, expr='angry', step=2))

    # ---- guard ----
    if en:
        guard = pose(g, hips=H(0, -0.04, -0.05), hr=[18, 6, 0], sp=[0, 12, 0], ch=[0, 10, 0], hd=[0, 14, 0],
            R=dict(p=[0.28, 0.04, 0.54], e=[-0.7, -1, 0.2], palm=[0, 0, -1], flex=0, c=[0.8, 0.9], spread=0), L=dict(p=[-0.22, -0.14, 0.58], e=[0.7, -1, 0.2], palm=[0, 0, -1], flex=0, c=[0.8, 0.9], spread=0))
    else:
        guard = pose(g, hips=H(0, -0.04, -0.04), hr=[22, 4, 0], sp=[0, 8, 0], ch=[0, 8, 0], hd=[0, 16, 0],
            R=dict(p=[0.22, 0.14, 0.52], e=[-0.15, -1, 0.15], palm=[0, 0, -1]), L=dict(p=[-0.22, 0.04, 0.55], e=[0.15, -1, 0.15], palm=[0, 0, -1]),
            fr=fr(0, 0, pitch=4))
    add('block', timed([K(0, guard), K(0.06, pose(guard, hips=H(0, -0.06, -0.06), ch=[0, 11, 0]), 'snap'), K(0.2, guard)], fade=0.06, look=0.4, expr='angry'))
    low_guard = pose(low, sp=[0, 16, 0], hd=[0, 14, 0], R=dict(p=[0.2, 0.1, 0.55], e=[-0.2, -1, 0.2], palm=[0, 0, -1], flex=0), L=dict(p=[-0.2, 0.0, 0.57], e=[0.2, -1, 0.2], palm=[0, 0, -1], flex=0))
    add('crouchBlock', timed([K(0, low_guard), K(0.2, low_guard)], fade=0.07, look=0.4, expr='angry'))
    add('blockHit', timed([
        K(0, guard),
        K(0.045, pose(guard, hips=H(0, -0.08, -0.17), hr=[hr0, -6, 0], sp=[0, -2, 0], ch=[4, 0, 0], hd=[0, 24, 0], R=dict(p=[0.16, 0.14, 0.46]), L=dict(p=[-0.16, 0.06, 0.48])), 'snap', 'hurt'),
        K(0.14, pose(guard, hips=H(0, -0.07, -0.13)), 'io'),
        K(0.36, guard, 'io', 'angry')], fade=0.035, look=0.4))
    add('guardBreak', timed([
        K(0, guard),
        K(0.07, pose(g, hips=H(0, -0.02, -0.18), hr=[hr0 + 8, -12, 0], sp=[0, -14, 0], ch=[6, -16, 0], hd=[12, -24, 8], R=dict(p=[-0.5, 0.45, -0.55], e=[-0.5, -1, -0.5], c=0.2), L=dict(p=[0.45, 0.8, 0.3], e=[0.5, -1, -0.5], c=0.2), fr=fr(-0.08, 0.1, pitch=-8)), 'snap', 'hurt'),
        K(0.3, pose(g, hips=H(0, -0.1, -0.3), hr=[hr0, -8, 4], sp=[0, -6, 4], ch=[0, -8, 0], hd=[6, -10, 10], R=dict(p=[-0.7, -0.36, -0.28], c=0.3), L=dict(p=[0.45, 0.2, 0.55], c=0.3), fr=fr(-0.22)), 'io'),
        K(0.62, pose(g, hips=H(0, -0.14, -0.18), sp=[0, 18, 0], hd=[0, 20, 0], R=dict(p=[-0.2, -0.8, 0.3]), L=dict(p=[0.25, -0.8, 0.2])), 'io', 'hurt'),
        K(0.95, g)], fade=0.035, look=0.2, then='idle'))

    # ---- normals ----
    fist = [1, 1]
    add('jab', attack(g, (0.09, 0.08, 0.2), limb='handR', over=0.06, expr='angry',
        anti=dict(hips=H(0, -0.015, -0.03), hr=[hr0 - 8, 6, 0], ch=[-12, 4, 0], R=dict(p=[-0.45, -0.2, 0.05] if en else [-0.04, -0.16, 0.3], c=fist)),
        chamber=dict(hips=H(0, -0.025, -0.01), R=dict(e=[-0.9, -0.6, -0.3])),
        strike=dict(hips=H(0.01, -0.06, 0.19), hr=[hr0 + 40, 14 if en else 12, 0], sp=[9, 7, 0], ch=[14, 5, -3], hd=[2, 9, 0],
            R=dict(p=[0.16, 0.08 if en else 0.06, 1.04], e=[-1, -0.35, 0], palm=[0, -1, 0], flex=-35 if en else 0, c=fist),
            L=dict(p=[-0.18, 0.02, 0.36]), fr=fr(0.14), fl=fl(0, 0, pitch=g[FL + 4] + 12, yaw=g[FL + 3] - 12))))

    add('cross', attack(g, (0.13, 0.09, 0.27), limb='handL', over=0.07,
        anti=dict(hips=H(0, -0.04, -0.04), hr=[hr0 + 24, 8, 0], sp=[6, 4, 0], ch=[10, 4, 0], L=dict(p=[0.5, 0.25, -0.45] if en else [0.3, -0.12, -0.22], e=[1, -0.4, -0.6], c=fist), R=dict(p=[0.15, -0.05, 0.7])),
        chamber=dict(hips=H(0, -0.055, 0.02)),
        strike=dict(hips=H(-0.02, -0.07, 0.22), hr=[-32, 11, 0], sp=[-14, 7, 0], ch=[-18, 7, 4], hd=[-2, 10, 0],
            L=dict(p=[-0.3, 0.06 if en else 0.08, 1.0], e=[1, 0.1, -0.1], palm=[0, -1, 0], flex=-35 if en else 0, c=fist),
            R=dict(p=[0.06, -0.12, 0.3], e=[-0.8, -1, -0.3], palm=[1, 0, 0]),
            fr=fr(0.12, 0, pitch=0, yaw=-8), fl=fl(0.1, 0, pitch=46, yaw=8))))

    kick_arms = dict(R=dict(p=[-0.32, -0.72, -0.42], e=[-1, -0.2, -0.4]), L=dict(p=[0.3, 0.35, 0.45] if en else [-0.12, 0.14, 0.46], e=[1, -0.8, 0]))
    add('roundhouse', attack(g, (0.17, 0.09, 0.34), limb='footR', over=0.045,
        anti=dict(hips=[0.02, 0.89, -0.1], hr=[hr0 + 8, -2, -4], fl=fl(0.02, 0, yaw=72, pitch=18), fr=dict(p=[R0[0] - 0.06, 0.16, R0[1] - 0.14], pitch=40), R=dict(p=[-0.25, -0.2, 0.55])),
        chamber=dict(hips=[0.02, 0.92, -0.03], hr=[58, -4, -16], sp=[-6, -2, -4], fl=fl(0.02, 0, yaw=95, pitch=30),
            fr=dict(k=[-0.34, -0.14, 0.22], pitch=45, knee=[-0.1, 0.5, 1]), **kick_arms),
        strike=dict(hips=[0.01, 0.935, 0.1], hr=[84 if en else 92, -6, -36], sp=[-14, -4, -8], ch=[-16, -2, -6], hd=[0, 8, -8],
            fr=dict(k=[0.06, 0.34 if en else 0.46, 0.9], pitch=50, knee=[-0.6, 1, 0]), fl=fl(0.04, 0, yaw=118, pitch=26)),
        back=dict(hips=[0.02, 0.91, -0.02], hr=[60, -2, -12], sp=[-4, 2, -2], ch=[-4, 2, 0], hd=[0, 8, 0],
            fr=dict(k=[-0.18, -0.3, 0.3], pitch=35, knee=[0, 0.4, 1]), fl=fl(0.02, 0, yaw=88, pitch=24))))

    if en:
        add('heavy', attack(g, (0.24, 0.12, 0.4), limb='handR', over=0.08,
            anti=dict(hips=H(0.02, -0.02, -0.12), hr=[-8, -4, -6], sp=[-10, -6, -6], ch=[-14, -6, -4], hd=[0, 8, 0], R=dict(p=[-0.55, 0.55, -0.4], e=[-1, 0.1, -0.3], palm=[0, -0.3, 1], flex=-25, c=[0.2, 0.8]), L=dict(p=[0.15, 0.05, 0.75]), fr=fr(0, 0.07)),
            chamber=dict(hips=H(0.02, 0.04, -0.02), R=dict(p=[-0.4, 0.85, -0.25]), fr=fr(0.18, 0.12)),
            strike=dict(hips=H(-0.03, -0.15, 0.26), hr=[52, 18, 8], sp=[14, 16, 8], ch=[18, 14, 6], hd=[0, 14, 0],
                R=dict(p=[0.42, -0.04, 0.95], e=[-1, 0.3, 0], palm=[0.3, -1, 0], flex=20, c=[0.3, 0.9]),
                L=dict(p=[0.65, -0.4, -0.45], e=[0.6, 0.2, -1]), fr=fr(0.28), fl=fl(0, 0, pitch=30, yaw=30)),
            follow=dict(R=dict(p=[0.55, -0.7, 0.45]), hips=H(-0.03, -0.19, 0.27), ch=[24, 18, 8])))
    else:
        add('heavy', attack(g, (0.22, 0.1, 0.36), limb='handL', over=0.08,
            anti=dict(hips=H(0, -0.06, -0.08), hr=[52, 4, 0], sp=[8, 6, 0], ch=[14, 4, 0], L=dict(p=[0.4, -0.3, -0.3], e=[1, 0, -0.5], palm=[0, -1, 0]), R=dict(p=[0.05, 0, 0.75]), fr=fr(0.02, 0.05)),
            chamber=dict(hips=H(0, -0.08, 0), L=dict(p=[0.72, 0.1, -0.05], e=[1, 0.4, -0.5]), fr=fr(0.2, 0.09)),
            strike=dict(hips=H(-0.02, -0.08, 0.3), hr=[-24, 14, -4], sp=[-14, 9, 0], ch=[-20, 8, 6], hd=[-4, 12, 0],
                L=dict(p=[-0.48, 0.1, 0.92], e=[0.8, 0.8, 0], palm=[0, -1, 0]),
                R=dict(p=[-0.25, -0.45, -0.2], e=[-0.6, -0.4, -1], palm=[1, 0, 0]),
                fr=fr(0.3, 0, pitch=0, yaw=-10), fl=fl(0.14, 0, pitch=52, yaw=-4)),
            follow=dict(L=dict(p=[-0.66, 0, 0.7]), ch=[-26, 10, 7])))

    add('sweep', attack(g, (0.19, 0.1, 0.34), limb='footR', over=0.04,
        anti=dict(hips=[0.02, 0.6, -0.12], hr=[0, 14, 0], sp=[0, 14, 0], R=dict(p=[-0.3, -0.3, 0.55]), L=dict(p=[0.45, -0.7, 0.3], c=0.1), fr=fr(-0.1), fl=fl(-0.05, 0, pitch=45)),
        chamber=dict(hips=[0.05, 0.44, -0.18], hr=[-10, 18, 12], fr=dict(k=[-0.7, -0.38, -0.05], pitch=20, knee=[-0.3, 1, 0.3]), L=dict(p=[0.4, -0.95, 0.25], e=[1, 0, -0.6], palm=[0, -1, 0], flex=-60, c=0.05)),
        strike=dict(hips=[0.03, 0.44, -0.12], hr=[66, 6, -16], sp=[0, 12, -10], ch=[-8, 8, -8], hd=[0, 10, 0],
            fr=dict(k=[-0.04, -0.38, 0.95], pitch=55, yaw=40, knee=[0, 1, 0]), fl=fl(0.02, 0, yaw=80, pitch=55),
            R=dict(p=[-0.75, -0.2, -0.45]), L=dict(p=[0.35, -0.95, -0.1])),
        follow=dict(hr=[92, 6, -14], fr=dict(k=[0.5, -0.4, 0.75])),
        back=dict(hips=[0, 0.55, -0.05], hr=[50, 10, 0], fr=dict(k=[-0.3, -0.5, 0.4], pitch=20))))

    add('uppercut', attack(g, (0.17, 0.11, 0.4), limb='handR', over=0.09,
        anti=dict(hips=H(0, -0.17, 0), hr=[hr0 - 14, 18, 4], sp=[-6, 14, 4], ch=[-8, 10, 4], hd=[0, 10, 0], R=dict(p=[-0.3, -0.72, 0.12], e=[-0.8, 0, -1], palm=[0, 1, 0], c=1), L=dict(p=[-0.1, 0, 0.55])),
        chamber=dict(hips=H(0, -0.2, 0.08), R=dict(p=[-0.2, -0.9, 0.25])),
        strike=dict(hips=[-0.01, 0.965, 0.22], hr=[54, -8, -4], sp=[10, -10, -4], ch=[14, -14, -6], hd=[2, -12, 0],
            R=dict(p=[0.14, 0.42, 0.92], e=[-0.5, -1, 0.3], palm=[0, 0, -1], c=1),
            L=dict(p=[0.28, -0.66, -0.3], e=[1, 0.2, -0.7], palm=[-1, 0, 0]),
            fr=fr(0.12, 0, pitch=48), fl=fl(0.08, 0, pitch=55)),
        through=True, follow=dict(hips=[-0.01, 1.0, 0.2], R=dict(p=[0.08, 0.95, 0.42]), ch=[18, -18, -6], fr=fr(0.12, 0.05, pitch=55))))

    add('axekick', attack(g, (0.24, 0.12, 0.36), limb='footR', over=0.05,
        anti=dict(hips=[0, 0.9, -0.1], hr=[hr0 - 6, -6, 0], fl=fl(0, 0, yaw=60, pitch=14), fr=dict(k=[-0.12, -0.35, 0.5], pitch=30, knee=[0, 0.3, 1])),
        chamber=dict(hips=[0, 0.945, -0.02], hr=[30, -20, -8], sp=[0, -6, 0], ch=[0, -4, 0], hd=[0, 6, 0], fl=fl(0, 0, yaw=66, pitch=30),
            fr=dict(k=[-0.14, 0.34, 0.8], pitch=10, knee=[0, 1, -0.3]), **kick_arms),
        strike=dict(hips=[0, 0.9, 0.14], hr=[36, -16, -6], sp=[0, 4, 0], ch=[0, 8, 0],
            fr=dict(k=[-0.04, 0.16, 0.98], pitch=-5, knee=[0, 1, 0]), fl=fl(0.04, 0, yaw=62, pitch=20)),
        follow=dict(hips=[0, 0.78, 0.22], hr=[34, 14, 0], sp=[0, 14, 0], fr=dict(k=[-0.04, -0.62, 0.74], pitch=0)),
        back=dict(hips=H(0, -0.04, 0.08), fr=fr(0.1, 0.02))))

    # throw: reach, seize, heave round and hurl
    reach = pose(g, hips=H(0, -0.05, 0.22), hr=[12, 14, 0], sp=[0, 10, 0], ch=[0, 8, 0], fr=fr(0.2), R=dict(p=[0.06, 0, 0.97], e=[-1, -0.4, 0], palm=[1, 0, 0], c=0.15, flex=0), L=dict(p=[-0.14, -0.02, 0.95], e=[1, -0.4, 0], palm=[-1, 0, 0], c=0.15, flex=0))
    seize = pose(reach, R=dict(c=0.9, p=[0.1, 0.02, 0.82]), L=dict(c=0.9, p=[-0.18, -0.06, 0.8]))
    heave = pose(seize, hips=H(0, -0.02, -0.06), hr=[-24, -12, -6], sp=[-12, -10, -6], ch=[-14, -8, -4], R=dict(p=[-0.5, 0.55, 0.45], e=[-1, -0.3, -0.3]), L=dict(p=[-0.14, 0.25, 0.82]), fr=fr(0, 0.06))
    slam = pose(seize, hips=H(0, -0.2, 0.2), hr=[58, 34, 6], sp=[12, 22, 6], ch=[14, 16, 4], hd=[0, 20, 0], R=dict(p=[0.1, -0.66, 0.74]), L=dict(p=[-0.08, -0.56, 0.84]), fr=fr(0.24), fl=fl(0, 0, pitch=40, yaw=70))
    if gz:
        reach = pose(reach, R=dict(p=[-0.02, -0.04, 1.0]), L=dict(p=[0.02, -0.06, 1.0]))
        seize = pose(seize, R=dict(p=[0.0, -0.02, 0.94]), L=dict(p=[0.0, -0.1, 0.94]))
        heave = pose(heave, R=dict(p=[-0.62, 0.5, 0.6]), L=dict(p=[0.16, 0.26, 0.98]))
        slam = pose(slam, R=dict(p=[-0.02, -0.5, 0.88]), L=dict(p=[0.02, -0.44, 0.92]))
    if style == 'enma':     # the club stays out to the side while the free claw and the club hand do the work
        out_ = dict(d=[-0.85, 0.25, -0.45], two=0)
        reach, seize, heave, slam = [pose(p, W=out_) for p in (reach, seize, heave, slam)]
    T = 0.8
    add('throw', clip(keys=[K(0, g), K(0.06, pose(g, hips=H(0, -0.07, -0.05), R=dict(p=[-0.3, -0.1, 0.55], c=0.1), L=dict(p=[0.3, -0.1, 0.45], c=0.1))), K(0.12, reach, 'acc', 'angry'), K(0.2, seize, 'out'),
        K(0.2 + 0.6 * 0.3, heave, 'io', 'shout'), K(0.2 + 0.6 * 0.46, slam, 'acc', 'shout'), K(0.2 + 0.6 * 0.66, pose(slam, hips=H(0, -0.22, 0.2)), 'out'), K(0.8, g, 'io', 'neutral')],
        dur=T, phases=(0.12, 0.08, 0.6), limb='handR', fade=0.07, look=0.4))

    # ---- air normals ----
    add('airPunch', attack(tuck, (0.1, 0.1, 0.22), limb='handR', over=0.06, plant=False,
        anti=dict(hr=[8, 2, 0], R=dict(p=[-0.35, 0.05, 0.1], e=[-1, -0.3, -0.5], c=1)),
        chamber=dict(R=dict(p=[-0.4, 0.18, 0.15])),
        strike=dict(hr=[50, 22, 0], sp=[8, 8, 0], ch=[14, 8, 0], hd=[0, 18, 0],
            R=dict(p=[0.18, -0.36, 0.98], e=[-1, 0.2, 0], palm=[0, -1, 0]), L=dict(p=[0.45, -0.1, -0.5], e=[1, 0, -0.5]),
            fr=dict(k=[-0.06, -0.66, -0.1]), fl=dict(k=[0.12, -0.3, -0.5]))))
    add('airKick', attack(tuck, (0.13, 0.14, 0.24), limb='footR', over=0.05, plant=False,
        anti=dict(fr=dict(k=[-0.12, -0.3, 0.3]), hr=[30, -4, 0]),
        chamber=dict(fr=dict(k=[-0.22, -0.12, 0.32], knee=[-0.2, 0.6, 1]), hr=[62, -14, -12]),
        strike=dict(hr=[78, -16, -26], sp=[-12, -4, -6], ch=[-14, -2, -4], hd=[0, 16, -4],
            fr=dict(k=[0.02, -0.28, 0.98], pitch=30, knee=[-0.5, 1, 0]), fl=dict(k=[0.2, -0.34, -0.16], pitch=50),
            R=dict(p=[-0.6, -0.2, -0.6], e=[-1, -0.2, 0]), L=dict(p=[0.1, 0.15, 0.5]))))
    if en:
        add('airSpike', attack(tuck, (0.2, 0.12, 0.3), limb='handR', over=0.08, plant=False,
            anti=dict(hr=[10, -14, 0], sp=[0, -14, 0], ch=[0, -12, 0], R=dict(p=[0.22, 0.85, -0.3], e=[-1, 0, 0], c=[0.8, 0.9]), L=dict(p=[-0.22, 0.85, -0.3], e=[1, 0, 0], c=[0.8, 0.9])),
            chamber=dict(fr=dict(k=[-0.1, -0.55, -0.2]), fl=dict(k=[0.14, -0.45, -0.55])),
            strike=dict(hr=[8, 36, 0], sp=[0, 24, 0], ch=[0, 18, 0], hd=[0, 34, 0],
                R=dict(p=[0.3, -0.66, 0.7], e=[-1, 0.2, 0.2]), L=dict(p=[-0.3, -0.66, 0.7], e=[1, 0.2, 0.2]),
                fr=dict(k=[-0.1, -0.36, 0.35]), fl=dict(k=[0.14, -0.55, -0.4]))))
    else:
        add('airSpike', attack(tuck, (0.2, 0.12, 0.3), limb='footR', over=0.05, plant=False,
            anti=dict(hr=[30, 10, 0], fr=dict(k=[-0.15, 0.05, 0.55], knee=[0, 1, 0])),
            chamber=dict(hr=[40, -20, 0], fr=dict(k=[-0.08, 0.28, 0.86], knee=[0, 1, -0.2])),
            strike=dict(hr=[40, 26, 0], sp=[0, 14, 0], ch=[0, 8, 0], hd=[0, 30, 0],
                fr=dict(k=[-0.02, -0.56, 0.84], pitch=-10), fl=dict(k=[0.16, -0.3, -0.4]),
                R=dict(p=[-0.3, -0.1, -0.85]), L=dict(p=[0.35, 0.55, 0.4])),
            follow=dict(fr=dict(k=[-0.02, -0.86, 0.45]))))

    # ---- hit reactions ----
    def react(name, keys, **o):
        base = dict(fade=0.05, look=0, expr='hurt', then='idle'); base.update(o)
        add(name, timed(keys, **base))
    high = pose(g, hips=H(0, -0.01, -0.13), hr=[hr0 - 8, -10, 0], sp=[-6, -14, -4], ch=[-12, -20, -6], hd=[-18, -38, -12],
        R=dict(p=[-0.5, -0.66, 0.02], e=[-1, 0, -0.6], c=0.35), L=dict(p=[0.48, 0.3, 0.56], e=[1, -0.8, 0], c=0.35), fr=fr(-0.04, 0.05, pitch=-6))
    react('hitHigh', [K(0, mix(g, high, 0.35)), K(0.07, high, 'snap'), K(0.14, mix(high, g, 0.2), 'io'), K(0.28, mix(high, g, 0.72), 'io'), K(0.38, pose(mix(g, high, -0.08), L=dict(p=[-0.14, 0.0, 0.62])), 'io'), K(0.48, g, 'io')])
    gut = pose(g, hips=H(0, -0.08, -0.19), hr=[hr0 + 6, 26, 0], sp=[0, 24, 4], ch=[-4, 18, 4], hd=[-6, 18, 8],
        R=dict(p=[0.22, -0.72, 0.42], e=[-1, 0, -0.5], c=0.4), L=dict(p=[-0.24, -0.66, 0.42], e=[1, 0, -0.5], c=0.4), fr=fr(-0.04))
    react('hitLow', [K(0, mix(g, gut, 0.4)), K(0.07, gut, 'snap'), K(0.16, mix(gut, g, 0.15), 'io'), K(0.32, mix(gut, g, 0.68), 'io'), K(0.42, mix(g, gut, -0.07), 'io'), K(0.52, g, 'io')])
    heavy_hit = pose(g, hips=H(0.02, -0.04, -0.3), hr=[hr0 - 18, -18, -6], sp=[-8, -20, -8], ch=[-14, -26, -10], hd=[-24, -46, -16],
        R=dict(p=[-0.6, -0.62, -0.42], e=[-1, 0.1, -0.2], c=0.25, flex=25), L=dict(p=[0.12, 0.18, 0.82], e=[1, -0.9, 0], c=0.4), fr=fr(-0.1, 0.2, pitch=-18), fl=fl(-0.14))
    react('hitHeavy', [
        K(0, mix(g, heavy_hit, 0.35)), K(0.08, heavy_hit, 'snap'),
        K(0.2, pose(heavy_hit, hips=H(0.02, -0.1, -0.36), ch=[-10, -14, -6], fr=fr(-0.3, 0.02)), 'out'),
        K(0.45, pose(g, hips=H(0, -0.17, -0.22), sp=[0, 20, 0], ch=[0, 12, 0], hd=[0, 22, 6], R=dict(p=[-0.2, -0.7, 0.45]), L=dict(p=[0.35, -0.6, 0.2]), fr=fr(-0.12), fl=fl(-0.12)), 'io'),
        K(0.8, g, 'io', 'angry')])

    # launched: arched back, limbs dragging behind the motion, slowly turning over
    arch = pose(air, hips=[0, 0.95, -0.05], hr=[22, -22, -6], sp=[-4, -18, -4], ch=[-8, -22, -4], hd=[-8, -40, -10],
        R=dict(p=[-0.3, -0.25, 0.9], e=[-1, -0.6, 0], c=0.3), L=dict(p=[0.4, 0.5, 0.75], e=[1, -0.5, 0], c=0.3),
        fr=dict(k=[-0.14, -0.7, 0.55], pitch=35, knee=[0, 0.3, 1]), fl=dict(k=[0.2, -0.86, 0.2], pitch=50), spin=[0, 0, 0])
    react('launch', [
        K(0, mix(g, arch, 0.7)), K(0.07, pose(arch, ch=[-10, -30, -6], spin=[-8, 0, 0]), 'snap'),
        K(0.34, pose(arch, spin=[-36, 0, 4], fr=dict(k=[-0.14, -0.52, 0.68])), 'lin'),
        K(0.75, pose(arch, spin=[-70, 0, 8], R=dict(p=[-0.6, 0.35, 0.5]), L=dict(p=[0.65, 0.55, 0.3]), fl=dict(k=[0.2, -0.7, 0.45])), 'lin'),
        K(1.35, pose(arch, spin=[-96, 0, 10], sp=[0, -8, 0], ch=[0, -10, 0], hd=[0, -25, 0], R=dict(p=[-0.65, 0.45, 0.4]), L=dict(p=[0.7, 0.55, 0.2])), 'lin')], plant=False, then=None)

    splat = pose(air, hips=[0, 0.95, -0.1], hr=[34, -6, 0], sp=[6, -10, 0], ch=[12, -12, 0], hd=[0, -26, 0],
        R=dict(p=[-0.35, 0.6, -0.65], e=[0, -1, -0.5], palm=[0, 0, 1], c=0.2), L=dict(p=[0.4, -0.45, -0.7], e=[0, -1, -0.5], palm=[0, 0, 1], c=0.2),
        fr=dict(k=[-0.2, -0.68, 0.62], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.25, -0.8, -0.52], pitch=45, knee=[0, 0, 1]))
    react('wallSplat', [
        K(0, pose(splat, hips=[0, 0.95, -0.2], ch=[12, -26, 0], hd=[0, -45, 0])),
        K(0.05, pose(splat, hips=[0, 0.95, -0.16], sp=[6, -2, 0], ch=[12, -2, 0]), 'snap'),
        K(0.2, splat, 'out'),
        K(0.55, pose(splat, hips=[0, 0.9, -0.08], hd=[8, 20, 12], sp=[6, 4, 4], R=dict(p=[-0.35, -0.5, -0.65]), L=dict(p=[0.4, -0.7, -0.5])), 'io')], plant=False, then=None)

    lying = pose(air, hips=[0, 0.165, -0.1], hr=[0, -88, 0], sp=[0, 1, 0], ch=[0, -2, 0], hd=[12, -78, 0],
        R=dict(p=[-0.82, -0.12, -0.2], e=[0, 0.2, 1], palm=[0, 1, 0], flex=0, c=0.3), L=dict(p=[0.72, -0.13, 0.35], e=[0.3, 0.2, -1], palm=[0, 1, 0], flex=0, c=0.4),
        fr=dict(k=[-0.16, -0.06, 0.98], pitch=15, yaw=-28, knee=[0, 1, 0]), fl=dict(k=[0.3, -0.04, 0.82], pitch=10, yaw=30, knee=[0.2, 1, 0]), spin=[0, 0, 0])
    slam_down = pose(lying, hips=[0, 0.13, -0.02], sp=[0, 10, 0], ch=[0, 8, 0], hd=[8, -58, 0], R=dict(p=[-0.7, 0.3, -0.1]), L=dict(p=[0.6, 0.35, 0.3]), fr=dict(k=[-0.14, 0.42, 0.86]), fl=dict(k=[0.24, 0.28, 0.8]))

    def bounce(h):
        return [
            K(0, pose(lying, hips=[0, 0.5, 0.02], hr=[8, -58, 0], ch=[0, -14, 0], hd=[0, -40, 0], R=dict(p=[-0.6, 0.2, 0.55]), L=dict(p=[0.6, 0.3, 0.5]), fr=dict(k=[-0.14, -0.3, 0.85]), fl=dict(k=[0.2, -0.5, 0.65]))),
            K(0.08, slam_down, 'in'),
            K(0.22, pose(lying, hips=[0, 0.165 + h, -0.14], sp=[0, -6, 0], ch=[0, -10, 0], hd=[12, -88, 0], R=dict(p=[-0.75, 0.12, -0.2]), L=dict(p=[0.68, 0.14, 0.3]), fr=dict(k=[-0.14, 0.3, 0.9]), fl=dict(k=[0.25, 0.12, 0.85])), 'out'),
            K(0.38, pose(lying, hips=[0, 0.15, -0.12], fr=dict(k=[-0.16, -0.1, 0.95])), 'in'),
            K(0.47, pose(lying, hips=[0, 0.2, -0.11], fr=dict(k=[-0.16, 0.04, 0.96])), 'out'),
            K(0.62, lying, 'io', 'closed')]
    react('knockdown', bounce(0.17), plant=False, then=None, fade=0.05)
    react('groundbounce', bounce(0.62), plant=False, then=None, fade=0.04)
    react('getup', [
        K(0, lying),
        K(0.24, pose(lying, hips=[0, 0.19, -0.12], hr=[0, -70, 0], sp=[0, 16, 0], ch=[0, 14, 0], hd=[0, -20, 0], fr=dict(k=[-0.44, 0.55, 0.42], knee=[-0.4, 0.3, 1]), fl=dict(k=[0.34, 0.4, 0.55], knee=[0.2, 0.3, 1]), R=dict(p=[-0.5, -0.5, -0.3]), L=dict(p=[0.5, -0.5, -0.3])), 'io', 'hurt'),
        K(0.4, pose(g, hips=[0.1, 0.42, -0.16], hr=[hr0 + 12, 30, -20], sp=[0, 18, -8], ch=[6, 10, -6], hd=[0, -8, 4], L=dict(p=[0.42, -0.94, 0.12], e=[1, 0, -0.7], palm=[0, -1, 0], flex=-70, c=0.05), R=dict(p=[-0.16, -0.66, 0.5], c=0.5), fr=dict(p=[-0.6, 0, 0.36], pitch=4, yaw=-28), fl=dict(k=[0.56, -0.42, -0.45], pitch=68)), 'io', 'hurt'),
        K(0.58, pose(g, hips=[0.02, 0.67, -0.14], hr=[hr0, 16, -6], sp=[0, 18, 0], hd=[0, 14, 0], R=dict(p=[-0.1, -0.55, 0.5]), L=dict(p=[0.45, -0.9, 0.2], palm=[0, -1, 0], flex=-60, c=0.1), fr=dict(p=[-0.36, 0, R0[1] - 0.04], yaw=-20), fl=dict(p=[0.36, 0, L0[1] - 0.12], pitch=62)), 'io', 'angry'),
        K(0.72, pose(g, hips=H(0, -0.14, -0.05), sp=[0, 12, 0], fr=dict(p=[-0.3, 0, R0[1]]), fl=dict(p=[0.3, 0, L0[1]])), 'io'),
        K(0.95, g, 'io')], fade=0.08, expr='angry')

    # ---- specials ----
    if en:      # javelin
        add('fireball', attack(g, (0.3, 0.12, 0.38), limb='handR', over=0.06,
            anti=dict(hips=H(0, -0.02, -0.14), hr=[-18, -6, -4], sp=[-8, -6, -4], ch=[-10, -6, -4], R=dict(p=[-0.5, 0.3, -0.6], e=[-0.8, -0.6, 0], palm=[0, 1, 0], c=[0.8, 0.85]), L=dict(p=[-0.1, 0.12, 0.92], palm=[0, -1, 0], flex=-10), fr=fr(0, 0.1)),
            chamber=dict(hips=H(0, 0.02, -0.05), R=dict(p=[-0.64, 0.56, -0.42]), fr=fr(0.2, 0.2), ch=[-14, -10, -4]),
            strike=dict(hips=H(-0.02, -0.1, 0.28), hr=[56, 14, 6], sp=[12, 12, 6], ch=[16, 10, 4], hd=[0, 10, 0],
                R=dict(p=[0.24, 0.22, 0.97], e=[-1, 0.2, 0], palm=[0, -1, 0], c=[0.1, 0.3]), L=dict(p=[0.6, -0.45, -0.45], e=[1, 0, -0.6]),
                fr=fr(0.34), fl=fl(0.06, 0, pitch=42, yaw=24)),
            follow=dict(R=dict(p=[0.5, -0.4, 0.75]), ch=[22, 18, 6], hips=H(-0.02, -0.14, 0.3))))
    else:       # rear palm thrust
        add('fireball', attack(g, (0.26, 0.12, 0.34), limb='handL', over=0.06,
            anti=dict(hips=H(0, -0.08, -0.08), hr=[48, 6, 0], ch=[14, 4, 0], L=dict(p=[0.4, -0.68, -0.2], e=[0.6, 0, -1], palm=[0, 1, 0], c=0.25), R=dict(p=[0.1, -0.36, 0.62], e=[-1, -0.5, 0], palm=[0, -1, 0], c=0.25)),
            chamber=dict(hips=H(0, -0.1, -0.02), L=dict(p=[0.46, -0.66, -0.3])),
            strike=dict(hips=H(-0.01, -0.09, 0.22), hr=[-14, 10, 0], sp=[-10, 6, 0], ch=[-14, 6, 0], hd=[-2, 10, 0],
                L=dict(p=[-0.3, -0.08, 1.0], e=[1, -0.4, 0], palm=[0, -1, 0], flex=-72, c=[0.05, 0.3], spread=1),
                R=dict(p=[-0.12, -0.55, -0.05], e=[-0.6, -0.2, -1], palm=[0, 1, 0], c=0.9),
                fr=fr(0.16, 0, pitch=0), fl=fl(0.04, 0, pitch=36, yaw=14))))

    # charge: braced and trembling while the aura builds
    if en:
        charge_p = pose(g, hips=[0, 0.72, 0], hr=[-10, -4, 0], sp=[0, -8, 0], ch=[0, -12, 0], hd=[0, -14, 0],
            R=dict(p=[-0.55, -0.5, -0.6], e=[-0.6, 0.2, -1], palm=[0.3, 0.2, 1], flex=-25, c=[0.3, 0.85]), L=dict(p=[0.42, -0.05, 0.86], e=[0.6, 0.2, -1], palm=[-0.3, 0.2, 1], flex=-25, c=[0.3, 0.85]),
            fr=dict(p=[-0.4, 0, 0.52], yaw=-30), fl=dict(p=[0.42, 0, -0.44], yaw=46, pitch=0))
    else:
        charge_p = pose(g, hips=[0, 0.73, -0.01], hr=[-8, 14, 0], sp=[0, 10, 0], ch=[0, 2, 0], hd=[0, 14, 0],
            R=dict(p=[-0.3, -0.56, -0.24], e=[-0.5, 0.1, -1], palm=[0, 1, 0], c=1), L=dict(p=[0.12, -0.46, 0.5], e=[0.7, 0, -1], palm=[0, 1, 0], c=1),
            fr=dict(p=[-0.28, 0, 0.45], yaw=-20, pitch=0), fl=dict(p=[0.3, 0, -0.36], yaw=45, pitch=4))

    def charge(t):
        out = list(charge_p)
        w = TAU * t / 1.2           # whole cycles per loop, so the tremble never pops at the seam
        j = sin(w * 14) * sin(w * 8); k = sin(w * 11 + 1.7); b = sin(w * 1.5 * 2 / 2) if False else sin(w * 2)
        out[HIPS + 1] += b * 0.014 + j * 0.005; out[CH + 1] += k * 1.3 - b * 3; out[HD + 1] += j * 1.8 - b * 2
        out[HRH + 1] += j * 0.016 + b * 0.02; out[HL + 1] += k * 0.016 + b * 0.02
        return out
    add('charge', clip(cyc=charge, dur=1.2, loop=True, fade=0.14, look=0.3, expr='shout', step=1))
    coil = pose(g, hips=H(0, -0.2, 0), hr=[14, 20, 0], sp=[0, 20, 0], ch=[0, 14, 0], hd=[0, 24, 0], R=dict(p=[0.14, -0.1, 0.56], e=[-1, -0.5, 0], c=1), L=dict(p=[-0.14, -0.46, 0.48], e=[1, -0.5, 0], c=1))
    burst = pose(charge_p, hips=[0, 0.86 if en else 0.91, 0], hr=[10, -8, 0], sp=[0, -14, 0], ch=[0, -20, 0], hd=[0, -26, 0], R=dict(p=[-0.52, -0.62, -0.5]), L=dict(p=[0.52, -0.5, 0.62]))
    add('powerup', timed([K(0, coil), K(0.16, pose(coil, hips=H(0, -0.24, 0)), 'out', 'angry'), K(0.23, mix(coil, burst, 1.08), 'acc', 'shout'), K(0.33, burst, 'io'), K(0.65, pose(burst, ch=[0, -17, 0])), K(0.95, g, 'io', 'angry')], fade=0.07, look=0.2, then='idle'))

    # ---- beam ----
    if en:      # a sun held over the head
        gather = pose(g, hips=[0, 0.78, -0.08], hr=[8, -6, 0], sp=[0, -10, 0], ch=[0, -14, 0], hd=[0, -6, 0],
            R=dict(p=[0.06, 0.9, -0.18], e=[-1, -0.2, -0.2], palm=[0.8, 0.4, 0], flex=-30, c=[0.2, 0.7]), L=dict(p=[-0.06, 0.9, -0.18], e=[1, -0.2, -0.2], palm=[-0.8, 0.4, 0], flex=-30, c=[0.2, 0.7]),
            fr=dict(p=[-0.3, 0, 0.4], yaw=-18), fl=dict(p=[0.34, 0, -0.3], yaw=50))
        thrust = pose(g, hips=[0, 0.72, 0.14], hr=[6, 14, 0], sp=[0, 8, 0], ch=[0, 8, 0], hd=[0, 8, 0],
            R=dict(p=[0.22, -0.06, 0.98], e=[-1, -0.1, 0], palm=[0, -1, 0], flex=-62, c=[0.12, 0.7]), L=dict(p=[-0.22, -0.44, 0.9], e=[1, -0.5, 0], palm=[0, 1, 0], flex=-62, c=[0.12, 0.7]),
            fr=dict(p=[-0.3, 0, 0.52], yaw=-16), fl=dict(p=[0.34, 0, -0.4], yaw=48, pitch=10))
    else:       # cupped at the hip nearest the camera, coiled away from the target
        gather = pose(g, hips=[-0.02, 0.78, -0.12], hr=[-34, 8, 0], sp=[-8, 8, 0], ch=[-10, 6, 0], hd=[0, 10, 0],
            R=dict(p=[-0.3, -0.6, -0.04], e=[-1, 0.1, -0.7], palm=[0.2, -1, 0], flex=5, c=[0.15, 0.45]), L=dict(p=[-0.48, -0.66, 0.34], e=[0.2, -0.8, 0.6], palm=[-0.2, 1, 0], flex=5, c=[0.15, 0.45]),
            fr=dict(p=[-0.16, 0, 0.42], yaw=-8, pitch=0), fl=dict(p=[0.24, 0, -0.3], yaw=40, pitch=8))
        thrust = pose(g, hips=[0, 0.78, 0.1], hr=[10, 13, 0], sp=[0, 6, 0], ch=[0, 6, 0], hd=[0, 8, 0],
            R=dict(p=[0.3, -0.16, 0.98], e=[-1, -0.5, 0], palm=[0.15, -1, 0], flex=-74, c=[0.05, 0.3]), L=dict(p=[-0.3, -0.34, 0.94], e=[1, -0.6, 0], palm=[-0.15, 1, 0], flex=-74, c=[0.05, 0.3]),
            fr=dict(p=[-0.14, 0, 0.52], yaw=-4, pitch=0), fl=dict(p=[0.24, 0, -0.4], yaw=45, pitch=26))

    def beam_charge(t):
        out = list(gather)
        w = TAU * t
        j = sin(w * 11) * sin(w * 6); b = 0.5 - 0.5 * cos(w)
        out[HIPS + 1] += j * 0.004 - 0.02 - b * 0.012; out[CH + 1] += j * 0.8; out[CH] -= 0 if en else 4 + b * 3; out[HR] -= 0 if en else 4 + b * 2
        out[HRH + 1] += j * 0.012; out[HL + 1] -= j * 0.012; out[HD + 1] += 3 + b * 2
        return out
    add('beamCharge', clip(cyc=beam_charge, dur=1.0, loop=True, fade=0.2, look=0.4, expr='angry', step=1))
    if style == 'enma':       # the club held out to the side while the beam goes
        thrust = pose(thrust, W=dict(d=[-0.72, 0.69, 0.0], two=0))
        gather = pose(gather, W=dict(d=[-0.9, 0.3, -0.32], two=0))
    kickback = pose(thrust, hips=[0, thrust[HIPS + 1] - 0.015, thrust[HIPS + 2] - 0.07], sp=[0, 2, 0], ch=[0, 1, 0], R=dict(p=[0.22, -0.06, 0.9] if en else [0.3, -0.16, 0.89]), L=dict(p=[-0.22, -0.44, 0.82] if en else [-0.3, -0.34, 0.85]))
    S, A, Rr = 0.12, 1.3, 0.42
    add('beamFire', clip(keys=[
        K(0, gather), K(S * 0.4, mix(gather, thrust, -0.08), 'io', 'angry'), K(S, thrust, 'acc', 'shout'),
        K(S + 0.05, mix(gather, thrust, 1.07), 'out'), K(S + 0.14, kickback, 'io'), K(S + 0.34, thrust, 'io'), K(S + 0.6, kickback, 'io'), K(S + 0.9, thrust, 'io'), K(S + A, mix(thrust, kickback, 0.8), 'lin', 'shout'),
        K(S + A + Rr * 0.35, pose(thrust, hips=H(0, -0.06, -0.06), ch=[0, -8, 0], R=dict(p=[-0.44, -0.6, 0.64]), L=dict(p=[0.3, -0.45, 0.68])), 'out', 'angry'),
        K(S + A + Rr, g, 'io', 'neutral')], dur=S + A + Rr, phases=(S, A, Rr), limb='handR', fade=0.07, look=0.2))

    add('teleport', timed([
        K(0, g), K(0.07, pose(coil, hips=H(0, -0.34, 0), R=dict(p=[0.02, 0.02, 0.56], e=[-1, -0.3, 0], c=0.6 if en else 0.1), L=dict(p=[-0.02, -0.34, 0.46], e=[1, -0.5, 0])), 'snap'),
        K(0.2, pose(g, hips=H(0, -0.18, 0), sp=[0, 12, 0]), 'out'), K(0.36, g)], fade=0.04, then='idle'))

    # ---- super choreography ----
    rush = pose(g, hips=[0, 0.8, 0.1], hr=[22, 34, 0], sp=[6, 10, 0], ch=[8, 6, 0], hd=[0, 8, 0],
        R=dict(p=[-0.45, -0.3, 0.75] if en else [0.3, -0.12, 0.5], e=[-1, -0.2, 0.3]), L=dict(p=[0.6, -0.25, -0.6] if en else [0.35, -0.2, -0.82], e=[1, 0, -0.3]),
        fr=dict(k=[-0.08, -0.66, 0.56], pitch=0, knee=[0, 0, 1]), fl=dict(k=[0.1, -0.52, -0.74], pitch=62, knee=[0, 0, 1]))

    def rush_dash(t):
        out = list(rush); f = sin(TAU * t / 0.4 * 3)
        out[HIPS + 1] += f * 0.008; out[HL + 1] += f * 0.02; out[FL + 9] += f * 0.025
        return out
    add('rushDash', clip(cyc=rush_dash, dur=0.4, loop=True, plant=False, fade=0.05, expr='shout', step=1))

    # flurry: alternating strikes, each one snapping out in a frame or two
    flurry_base = pose(g, hips=H(0, -0.06, 0.14), hr=[14, 14, 0], sp=[0, 8, 0], ch=[0, 8, 0], hd=[0, 10, 0], fr=fr(0.18), fl=fl(-0.05, 0, pitch=36))

    def pulse(x): return sm(x / 0.14) if x < 0.14 else 1 if x < 0.34 else 1 - sm((x - 0.34) / 0.38) if x < 0.72 else 0

    def flurry(t):
        out = list(flurry_base)
        P = 0.26
        u = t / P
        pr, pl = pulse(frac(u)), pulse(frac(u + 0.5))
        n = math.floor(u + 1e-6)
        hs = [[0.12, -0.2], [-0.25, 0.3], [0.3, 0.05]]
        high, high2 = hs[n % 3]
        for i in range(2):
            o = HRH if i else HL
            p = pr if i else pl
            side = -1 if i else 1
            h = high if i else high2
            bx, by, bz = out[o], out[o + 1], out[o + 2]
            tx = -side * 0.45 if en else -side * 0.22
            ty = -0.35 + h * 0.5 if en else 0.02 + h * 0.4
            tz = 0.98
            sx, sy, sz = (side * 0.6, 0.45, 0.1) if en else (bx, by, bz * 0.5)
            out[o], out[o + 1], out[o + 2] = sx + (tx - sx) * p, sy + (ty - sy) * p, sz + (tz - sz) * p
            out[o + 3] = side; out[o + 4] = -0.4
            out[o + 6] *= 1 - p; out[o + 7] += (-1 - out[o + 7]) * p; out[o + 8] *= 1 - p
        tw = pr - pl
        out[HR] += tw * 16; out[CH] += tw * 18; out[HIPS + 1] += sin(TAU * u * 2) * 0.012
        return out
    add('flurry', clip(cyc=flurry, dur=0.26 * 6, loop=True, fade=0.06, look=0.5, expr='shout', limb='handR', step=1))

    if en:      # double-handed obliteration
        add('finisher', attack(g, (0.38, 0.18, 0.55), limb='handR', over=0.06,
            anti=dict(hips=H(0, -0.2, -0.14), hr=[6, 22, 0], sp=[0, 18, 0], ch=[0, 14, 0], R=dict(p=[-0.4, -0.75, -0.3], c=[0.8, 0.9]), L=dict(p=[0.4, -0.75, -0.3], c=[0.8, 0.9])),
            chamber=dict(hips=H(0, 0.14, -0.04), hr=[10, -18, 0], sp=[0, -18, 0], ch=[0, -20, 0], hd=[0, -4, 0], R=dict(p=[0.2, 0.92, -0.3], e=[-1, 0, 0]), L=dict(p=[-0.2, 0.92, -0.3], e=[1, 0, 0]), fr=fr(0.1, 0.22), fl=fl(0, 0, pitch=34)),
            strike=dict(hips=[0, 0.63, 0.3], hr=[8, 34, 0], sp=[0, 22, 0], ch=[0, 16, 0], hd=[0, 18, 0],
                R=dict(p=[0.26, -0.5, 0.86], e=[-1, 0.3, 0], palm=[1, -0.3, 0]), L=dict(p=[-0.26, -0.5, 0.86], e=[1, 0.3, 0], palm=[-1, -0.3, 0]),
                fr=fr(0.3), fl=fl(-0.08, 0, pitch=40)),
            follow=dict(hips=[0, 0.58, 0.32], ch=[0, 22, 0], R=dict(p=[0.26, -0.72, 0.68]), L=dict(p=[-0.26, -0.72, 0.68]))))
    else:       # thunder lance: the whole body behind one straight fist
        add('finisher', attack(g, (0.34, 0.18, 0.5), limb='handL', over=0.05,
            anti=dict(hips=[0.04, 0.68, -0.2], hr=[58, 12, 0], sp=[10, 10, 0], ch=[16, 8, 0], hd=[0, 8, 0], L=dict(p=[0.35, -0.4, -0.5], e=[1, -0.2, -0.4], palm=[0, 1, 0]), R=dict(p=[0.1, 0.02, 0.85], c=0.2, palm=[0, -1, 0])),
            chamber=dict(hips=[0.04, 0.66, -0.14], L=dict(p=[0.5, -0.3, -0.55])),
            strike=dict(hips=[-0.02, 0.73, 0.44], hr=[-30, 24, 0], sp=[-16, 12, 0], ch=[-22, 10, 0], hd=[-2, 14, 0],
                L=dict(p=[-0.28, 0.02, 1.02], e=[1, 0.3, 0], palm=[0, -1, 0]), R=dict(p=[-0.4, -0.4, -0.7], e=[-1, 0.2, -0.3], c=1),
                fr=dict(p=[-0.12, 0, 0.9], yaw=-8, pitch=0), fl=dict(p=[0.2, 0, -0.36], yaw=20, pitch=55)),
            back=dict(hips=H(0, -0.08, 0.14), fr=fr(0.22, 0.04))))

    if en:
        ult = [K(0, g),
            K(0.4, pose(coil, hips=[0, 0.62, -0.05], R=dict(p=[0.14, -0.14, 0.62], c=[0.3, 0.9]), L=dict(p=[-0.14, -0.48, 0.56], c=[0.3, 0.9])), 'io', 'angry'),
            K(0.72, pose(coil, hips=[0, 0.6, -0.05], sp=[0, 24, 0]), 'io'),
            K(0.84, pose(burst, hips=[0, 0.84, 0], sp=[0, -18, 0], ch=[0, -24, 0], hd=[0, -34, 0], R=dict(p=[-0.45, 0.22, -0.75], e=[-0.3, -1, -0.3], palm=[0, 1, 0.3]), L=dict(p=[0.45, 0.5, 0.64], e=[0.3, -1, -0.3], palm=[0, 1, 0.3])), 'acc', 'shout'),
            K(2.2, pose(burst, hips=[0, 0.86, 0], sp=[0, -14, 0], ch=[0, -18, 0], hd=[0, -26, 0], R=dict(p=[-0.5, 0.16, -0.76], palm=[0, 1, 0.3]), L=dict(p=[0.48, 0.44, 0.68], palm=[0, 1, 0.3])), 'lin')]
    else:
        sky = dict(sp=[0, -6, 0], ch=[4, -8, 0], hd=[0, 4, 0], L=dict(p=[0.3, -0.72, 0.05], e=[1, -0.2, -0.5], c=1), fr=fr(-0.08, 0, pitch=0), fl=fl(0, 0, pitch=8))
        ult = [K(0, g),
            K(0.32, pose(coil, R=dict(p=[0.1, -0.3, 0.55])), 'io', 'closed'),
            K(0.62, pose(coil, hips=H(0, -0.23, 0)), 'io'),
            K(0.74, pose(g, sky, hips=[0, 0.91, -0.02], hr=[34, -6, 0], R=dict(p=[-0.14, 1.02, 0.1], e=[-1, 0, 0.2], palm=[0, 0, 1], c=[0, 0.05])), 'acc', 'shout'),
            K(2.2, pose(g, sky, hips=[0, 0.9, -0.02], hr=[34, -5, 0], R=dict(p=[-0.12, 1.02, 0.14], e=[-1, 0, 0.2], palm=[0, 0, 1], c=[0, 0.05])), 'lin', 'angry')]
    add('ultCharge', timed(ult, fade=0.14, look=0.3))

    # ultSlam: hang at the top of the leap, then come down like a meteor into a three-point crouch
    hang = pose(air, hips=[0, 1.0, -0.06], hr=[10 if en else 58, -22, 0], sp=[0, -16, 0], ch=[0, -18, 0], hd=[0, 16, 0],
        R=dict(p=[0.18, 0.9, -0.34], e=[-1, 0, 0], c=[0.3, 0.8]) if en else dict(p=[-0.5, 0.35, -0.55], e=[-1, -0.4, 0], c=1),
        L=dict(p=[-0.18, 0.9, -0.34], e=[1, 0, 0], c=[0.3, 0.8]) if en else dict(p=[-0.1, -0.05, 0.9], e=[1, -0.5, 0], c=0.2),
        fr=dict(k=[-0.12, -0.45, 0.4], pitch=30), fl=dict(k=[0.14, -0.4, -0.6], pitch=55))
    impact = pose(g, hips=[0, 0.5, 0.12], hr=[10 if en else 34, 36, 0], sp=[0, 22, 0], ch=[6, 12, 0], hd=[0, 8, 0],
        R=dict(p=[0.3 if en else 0.1, -0.85, 0.5], e=[-1, 0.3, 0], palm=[0.3, -1, 0] if en else [1, 0, 0], flex=-40 if en else 0),
        L=dict(p=[-0.3, -0.85, 0.5], e=[1, 0.3, 0], palm=[-0.3, -1, 0], flex=-40) if en else dict(p=[0.6, -0.1, -0.7], e=[1, 0, -0.3], c=0.2),
        fr=dict(p=[-0.3, 0, 0.5], yaw=-20, pitch=0), fl=dict(p=[0.28, 0, -0.55], yaw=30, pitch=62))
    S, A, Rr = 0.42, 0.3, 0.6
    add('ultSlam', clip(keys=[
        K(0, pose(tuck, hr=[20, 4, 0])), K(S * 0.5, hang, 'out', 'angry'), K(S - 0.06, pose(hang, hr=[10 if en else 62, -26, 0], ch=[0, -22, 0]), 'io', 'shout'),
        K(S, impact, 'acc', 'shout'), K(S + 0.05, mix(hang, impact, 1.05), 'out'), K(S + 0.16, impact, 'io'),
        K(S + A, mix(impact, g, 0.04), 'lin', 'angry'), K(S + A + Rr * 0.55, mix(impact, g, 0.55), 'io'), K(S + A + Rr, g, 'io', 'neutral')],
        dur=S + A + Rr, phases=(S, A, Rr), limb='body' if en else 'handR', fade=0.09, look=0.2))

    # ---- character moments ----
    if en:
        folded = pose(g, hips=[0, 0.91, -0.02], hr=[20, -2, 0], sp=[0, -4, 0], ch=[0, -8, 0], hd=[0, -8, 0],
            R=dict(p=[-0.66, -0.58, 0.24], e=[-1, 0, -0.3], palm=[1, 0, -0.3], flex=0, c=[0.7, 0.8]), L=dict(p=[0.34, -0.72, 0.22], e=[1, 0, -0.3], palm=[-1, 0, -0.3], flex=0, c=[0.7, 0.8]),
            fr=dict(p=[-0.3, 0, 0.25], yaw=-24, pitch=0), fl=dict(p=[0.33, 0, -0.05], yaw=38, pitch=0))
        roar = pose(charge_p, hips=[0, 0.74, 0], sp=[0, -12, 0], ch=[0, -18, 0], hd=[0, -30, 0], R=dict(p=[-0.5, -0.05, -0.68]), L=dict(p=[0.45, 0.3, 0.8]))
        add('intro', timed([
            K(0, folded, 'io', 'closed'), K(0.7, pose(folded, hd=[0, -14, 0]), 'io', 'smirk'),
            K(1.15, pose(coil, hips=[0, 0.68, 0], R=dict(p=[-0.3, -0.16, 0.6])), 'io', 'angry'),
            K(1.3, mix(coil, roar, 1.08), 'acc', 'shout'), K(1.45, roar, 'io'), K(1.95, pose(roar, ch=[0, -12, 0]), 'lin'),
            K(2.45, g, 'io', 'angry')], fade=0.14, then='idle'))
        point = pose(g, hips=H(0, 0.08, 0), hr=[30, -2, 0], sp=[0, -4, 0], ch=[6, -4, 0], hd=[0, -6, 8], R=dict(p=[0.14, 0.08, 0.96], e=[-1, -0.6, 0], palm=[0, 1, 0], flex=-10, c=[0.2, 0.3], idx=-1), L=dict(p=[0.34, -0.78, -0.02], e=[1, 0, -0.5], c=0.6))
        add('taunt', timed([K(0, g), K(0.3, point, 'snap', 'smirk'), K(0.55, pose(point, R=dict(c=[0.8, 0.9], idx=0)), 'io'), K(0.72, point, 'io'), K(0.9, pose(point, R=dict(c=[0.8, 0.9], idx=0)), 'io'), K(1.1, point, 'io'), K(1.55, g, 'io', 'angry')], then='idle'))
        add('win', timed([
            K(0, g), K(0.35, coil, 'io', 'smirk'),
            K(0.85, pose(folded, hd=[0, -20, 6]), 'io', 'smirk'), K(1.15, pose(folded, ch=[0, -13, 0], hd=[0, -24, 6]), 'io', 'shout'),
            K(1.35, pose(folded, ch=[0, -6, 0], hd=[0, -16, 6]), 'io'), K(1.55, pose(folded, ch=[0, -13, 0], hd=[0, -22, 6]), 'io'),
            K(2.1, pose(folded, hd=[6, -10, 6]), 'io', 'smirk')], fade=0.18, look=0.2))
    else:
        relaxed = pose(g, hips=[0, 0.945, -0.02], hr=[34, 0, 0], sp=[0, 2, 0], ch=[0, 4, 0], hd=[-6, 22, 0],
            R=dict(p=[-0.46, -0.86, 0.12], e=[-1, 0, -0.6], palm=[1, 0, 0], c=0.4), L=dict(p=[0.46, -0.86, 0.04], e=[1, 0, -0.6], palm=[-1, 0, 0], c=0.4),
            fr=dict(p=[-0.16, 0, 0.2], yaw=-14, pitch=0), fl=dict(p=[0.18, 0, -0.04], yaw=40, pitch=0))
        knuckles = pose(relaxed, hd=[8, 2, -12], R=dict(p=[0.4, -0.38, 0.45], e=[-1, -0.4, 0], palm=[1, 0, 0], c=1), L=dict(p=[-0.45, -0.34, 0.45], e=[1, -0.4, 0], palm=[-1, 0, 0], c=[0.3, 0.5]))
        snap_jab = pose(g, hips=H(0, -0.04, 0.1), hr=[48, 8, 0], ch=[10, 4, 0], R=dict(p=[0.15, 0.08, 1.0], palm=[0, -1, 0], c=1), fr=fr(0.1))
        add('intro', timed([
            K(0, relaxed, 'io', 'closed'), K(0.5, pose(relaxed, hd=[0, 4, 0]), 'io', 'smirk'),
            K(0.85, knuckles, 'io'), K(1.05, pose(knuckles, hd=[-8, 2, 12]), 'io'),
            K(1.3, pose(g, hips=H(0, -0.14, 0), R=dict(p=[-0.22, -0.3, 0.45], e=[-1, -0.6, 0])), 'io', 'angry'),
            K(1.42, snap_jab, 'acc', 'shout'), K(1.62, snap_jab, 'lin'),
            K(2.1, g, 'io', 'neutral')], fade=0.14, then='idle', join=True))          # the knuckle crack: fist in palm
        beckon = pose(g, hips=H(0, 0.04, -0.04), hr=[36, -4, 0], sp=[0, -4, 0], hd=[0, -2, 10], R=dict(p=[0.12, -0.2, 0.92], e=[-0.4, -1, 0], palm=[0, 1, 0], flex=-8, c=[0.05, 0.1]), L=dict(p=[0.3, -0.8, -0.05], e=[1, 0, -0.6], c=0.9))
        curl = pose(beckon, R=dict(c=[0.9, 1], flex=24))
        add('taunt', timed([K(0, g), K(0.24, beckon, 'snap', 'smirk'), K(0.42, curl, 'io'), K(0.56, beckon, 'io'), K(0.72, curl, 'io'), K(0.88, beckon, 'io'), K(1.35, g, 'io', 'neutral')], then='idle'))
        victory = pose(g, hips=[0.02, 0.94, -0.02], hr=[52, -4, -3], sp=[6, -4, 0], ch=[6, -8, 3], hd=[22, -4, -6],
            R=dict(p=[-0.22, 0.95, 0.24], e=[-1, -0.1, 0.4], palm=[0, 0, -1], c=1), L=dict(p=[0.38, -0.72, -0.02], e=[1, 0, -0.4], palm=[-1, 0, 0], flex=20, c=0.8),
            fr=dict(p=[-0.1, 0, 0.24], yaw=0, pitch=0), fl=dict(p=[0.2, 0, -0.14], yaw=62, pitch=4))
        add('win', timed([
            K(0, g), K(0.3, pose(coil, R=dict(p=[0.2, -0.5, 0.3])), 'io', 'angry'),
            K(0.46, mix(coil, victory, 1.07), 'acc', 'shout'), K(0.62, victory, 'io'),
            K(1.3, pose(victory, ch=[6, -11, 3]), 'io', 'smirk'), K(2.0, victory, 'io', 'smirk')], fade=0.15, look=0.2))

    kneel = pose(g, hips=[0.02, 0.5, -0.08], hr=[hr0, 14, -4], sp=[0, 16, 0], ch=[0, 14, 0], hd=[0, 34, 6],
        R=dict(p=[-0.1, -0.82, 0.45], e=[-1, -0.2, -0.5], palm=[0, -1, 0], flex=-30, c=0.3), L=dict(p=[0.3, -0.94, 0.05], e=[1, 0, -0.5], palm=[-1, 0, 0], c=0.3),
        fr=fr(-0.04), fl=fl(-0.2, 0, pitch=68))
    add('lose', timed([
        K(0, g), K(0.35, pose(gut, hips=H(0, -0.14, -0.12)), 'out', 'hurt'), K(0.9, kneel, 'in', 'hurt'),
        K(1.05, pose(kneel, hips=[0.02, 0.47, -0.08], hd=[0, 42, 8]), 'out'), K(1.8, pose(kneel, sp=[0, 20, 0], hd=[0, 46, 8]), 'io', 'closed')], fade=0.1, look=0))

    # ---- signature moves (fighters override these) ----
    # sig1: a catch and counter: both hands open forward, weight back, then held
    catch = pose(g, hips=H(0, -0.12, -0.06), hr=[hr0 + 16, 2, 0], sp=[0, 4, 0], ch=[4, 2, 0], hd=[0, 8, 0],
        R=dict(p=[0.22, -0.05, 0.78], e=[-0.8, -0.8, 0], palm=[0.3, -0.2, 1], flex=-40, c=0.15, spread=1), L=dict(p=[-0.15, -0.42, 0.62], e=[0.8, -0.8, 0], palm=[-0.3, 0.6, 0.8], flex=-30, c=0.15, spread=1),
        fr=fr(0.06, 0, pitch=2), fl=fl(-0.08, 0, pitch=14))
    if gz: catch = pose(catch, R=dict(p=[-0.14, -0.36, 0.9]), L=dict(p=[0.14, -0.5, 0.82]))
    add('sig1', timed([K(0, g), K(0.06, mix(g, catch, 1.1), 'snap', 'angry'), K(0.14, catch, 'io'), K(0.34, pose(catch, hips=H(0.015, -0.135, -0.075), ch=[9, 4, 0]), 'io'), K(0.55, pose(catch, hips=H(-0.01, -0.115, -0.05), ch=[1, 1, 0]), 'io'), K(0.87, g, 'io', 'neutral')], fade=0.05, look=0.6))
    # sig2: drive the heel or both fists into the ground
    up = pose(g, hips=H(0, 0.03, -0.04), hr=[hr0, -8, 0], sp=[0, -10, 0], ch=[0, -12, 0], R=dict(p=[-0.46, 0.68, 0.46], e=[-1, 0, 0], c=1), L=dict(p=[0.46, 0.64, 0.44], e=[1, 0, 0], c=1), fr=fr(0.0, 0.16, pitch=20))
    down = pose(g, hips=[0, 0.52, 0.06], hr=[hr0, 30, 0], sp=[0, 20, 0], ch=[0, 14, 0], hd=[0, 12, 0], R=dict(p=[0.12, -0.9, 0.55], e=[-1, 0.4, 0], palm=[1, -0.2, 0], c=1), L=dict(p=[-0.12, -0.9, 0.55], e=[1, 0.4, 0], palm=[-1, -0.2, 0], c=1), fr=fr(0.1), fl=fl(-0.08, 0, pitch=36))
    if gz:
        up = pose(up, R=dict(p=[-0.6, 0.55, 0.55]), L=dict(p=[0.6, 0.52, 0.55]))
        down = pose(down, hips=[0, 0.62, 0.0], R=dict(p=[-0.14, -0.7, 0.82]), L=dict(p=[0.14, -0.7, 0.82]))
    add('sig2', attack(g, (0.3, 0.07, 0.36), limb='handR', over=0.04,
        anti=dict(hips=H(0, -0.12, 0), sp=[0, 14, 0]), chamber=up, strike=down) if False else
        clip(keys=[K(0, g), K(0.1, pose(g, hips=H(0, -0.12, 0), sp=[0, 14, 0]), 'io', 'angry'), K(0.23, up, 'io'), K(0.3, down, 'acc', 'shout'), K(0.34, pose(down, hips=[0, 0.5, 0.07]), 'out'), K(0.46, down, 'io'), K(0.73, g, 'io', 'neutral')],
             dur=0.73, phases=(0.3, 0.07, 0.36), limb='handR', fade=0.08, look=0.4))

    # ---- both at once (the double ultimate) ----
    gather = pose(g, hips=H(0, -0.16, -0.06), hr=[hr0 + 6, 8, 0], sp=[0, 10, 0], ch=[0, 6, 0], hd=[0, 12, 0],
        R=dict(p=[-0.42, -0.6, 0.12], e=[-1, -0.3, -0.7], palm=[0, 1, 0], c=0.9), L=dict(p=[0.42, -0.6, 0.12], e=[1, -0.3, -0.7], palm=[0, 1, 0], c=0.9),
        fr=fr(0.06, 0, pitch=4), fl=fl(-0.06, 0, pitch=10))
    burst = pose(gather, hips=H(0, -0.06, -0.02), sp=[0, -8, 0], ch=[0, -12, 0], hd=[0, -6, 0], R=dict(p=[-0.66, -0.44, 0.08]), L=dict(p=[0.66, -0.44, 0.08]))
    add('dualCharge', timed([K(0, g), K(8 / 60, pose(g, hips=H(0, -0.06, 0)), 'io', 'angry'), K(20 / 60, gather, 'io', 'angry'), K(28 / 60, pose(gather, hips=H(0, -0.19, -0.07), sp=[0, 14, 0]), 'io'),
        K(34 / 60, burst, 'acc', 'shout'), K(40 / 60, pose(burst, ch=[0, -9, 0]), 'io', 'shout')], fade=0.1, look=0.8))
    push = pose(g, hips=H(0, -0.14, 0.12), hr=[hr0 + 8, 20, 0], sp=[0, 14, 0], ch=[0, 10, 0], hd=[0, 14, 0],
        R=dict(p=[0.06, -0.14, 0.9], e=[-1, -0.6, -0.2], palm=[0.3, 0, 1], flex=-40, c=0.2, spread=1), L=dict(p=[-0.06, -0.3, 0.84], e=[1, -0.6, -0.2], palm=[-0.3, 0, 1], flex=-40, c=0.2, spread=1),
        fr=fr(0.12, 0, pitch=0), fl=fl(-0.2, 0, pitch=34))

    def lock(t):
        w = TAU * t / (130 / 60)
        out = list(push)
        strain = sin(w * 7) * 0.006
        if gz: out[HIPS + 1] += 0.09
        out[HIPS + 2] += 0.05 * sin(w) + strain; out[HIPS + 1] += 0.02 * sin(2 * w - 0.6) + strain
        out[HR + 1] += 4 * sin(w - 0.4); out[CH + 1] += 5 * sin(w - 0.9); out[CH] += 6 * sin(2 * w); out[HD + 1] += 4 * sin(w - 1.4)
        out[HRH + 2] += 0.035 * sin(w - 1.1) + 0.012 * sin(w * 7 + 1); out[HL + 2] += 0.035 * sin(w - 1.5) + 0.012 * sin(w * 7 + 3)
        out[FL + 2] -= 0.05 * sm(sin(w) * 2); out[FR + 2] -= 0.035 * sm(sin(w - 1.2) * 2)          # driven back, a foot at a time
        return out
    add('dualLock', clip(cyc=lock, dur=130 / 60, loop=True, fade=0.1, expr='shout', look=0.8))
    drift = pose(tuck, hips=[0, 0.95, 0], hr=[8, -16, 4], sp=[0, -10, 0], ch=[0, -10, 0], hd=[0, 16, 0],
        R=dict(p=[-0.66, 0.34, 0.2], e=[-0.4, -1, -0.3], palm=[0, -1, 0], c=0.2), L=dict(p=[0.7, 0.1, 0.3], e=[0.4, -1, -0.3], palm=[0, -1, 0], c=0.25),
        fr=dict(k=[-0.14, -0.62, 0.34], pitch=20), fl=dict(k=[0.18, -0.82, -0.2], pitch=40))

    def fall(t):
        w = TAU * t / (70 / 60)
        out = list(drift)
        out[SPIN] += 14 * sin(w - 0.5); out[SPIN + 2] += 9 * sin(w)
        out[HRH + 1] += 0.1 * sin(w); out[HL + 1] += 0.1 * sin(w - 1.9); out[HRH] += 0.06 * sin(w - 0.8); out[HL] += 0.06 * sin(w - 2.6)
        out[FR + 9] += 0.08 * sin(w - 1.2); out[FL + 9] += 0.08 * sin(w - 3.0); out[HD] += 8 * sin(w - 2.0)
        return out
    add('dualFall', clip(cyc=fall, dur=70 / 60, loop=True, plant=False, fade=0.15, expr='hurt', look=0.3))
    hard = pose(g, hips=H(0, -0.36, 0), hr=[hr0, 22, 0], sp=[0, 18, 0], ch=[0, 10, 0], hd=[0, 16, 0],
        R=dict(p=[-0.5, -0.66, 0.4], e=[-1, -0.2, -0.5], c=0.5), L=dict(p=[0.45, -0.82, 0.4], e=[1, -0.2, -0.5], palm=[0, -1, 0], flex=-50, c=0.1),
        fr=fr(0.08), fl=fl(-0.14, 0, pitch=30))
    add('dualLand', timed([K(0, pose(g, hips=H(0, 0.04, 0), fr=fr(0.04, 0.14, pitch=30), fl=fl(-0.1, 0.1, pitch=40), R=dict(p=[-0.6, 0.1, 0.2]), L=dict(p=[0.62, 0.0, 0.2]))),
        K(8 / 60, hard, 'in', 'angry'), K(13 / 60, pose(hard, hips=H(0, -0.39, 0), sp=[0, 22, 0]), 'out'), K(24 / 60, pose(hard, hips=H(0, -0.24, 0), hd=[0, -2, 0]), 'io'), K(40 / 60, g, 'io', 'neutral')], fade=0.06, look=0.5))

    clips['_stance'] = g
    return clips
