# Pose channels and clip helpers. A pose is a flat list of floats, so keys, inheritance and overshoot are one loop.
#
# Body space: +x the character's left, +y up, +z toward the opponent. Lengths are metres of the 1.80 m base.
#   hips        pelvis position          hr sp ch   pelvis / spine / chest [yaw, pitch, roll] deg (yaw+ left, pitch+ forward, roll+ right)
#   hd          head orientation in body space
#   L R         hands: p = wrist from the shoulder in ARM LENGTHS, e = elbow pole, palm = palm normal, flex = wrist bend (deg),
#               c = finger curl (number or [knuckle, tip]), idx = extra curl of the index finger (-1 points), spread
#   fl fr       feet: p = [x, lift, z] of the BALL of the foot, or k = ankle from the hip in LEG LENGTHS, yaw, pitch (+ heel up),
#               roll, toe, knee = knee pole
#   spin        whole-body rotation about the pelvis [pitch, yaw, roll]
#   prop1..4    free objects: p = [x, y, z] in body space, r = [yaw, pitch, roll] deg, s = scale (0 = not there)
#   W WL        weapon in the right / left hand: d = shaft direction, on = 1 when the clip aims it. W also: two = left hand
#               on the same shaft, lpos = where on the shaft (metres from the right grip, negative = toward the butt)

N = 112
PROPS = 84                  # four times [x, y, z, yaw, pitch, roll, scale]
HIPS, HR, SP, CH, HD = 0, 3, 6, 9, 12
HL, HRH, FL, FR, SPIN = 15, 27, 39, 53, 67
IDX_R, SPREAD_R, IDX_L, SPREAD_L = 70, 71, 72, 73
WR, WR_ON, TWO, LPOS, WL, WL_ON = 74, 77, 78, 79, 80, 83
C = dict(hips=HIPS, hr=HR, sp=SP, ch=CH, hd=HD, spin=SPIN)

FPS = 60


def _set3(a, o, v):
    a[o], a[o + 1], a[o + 2] = v


def _check(what, got, allowed):
    bad = set(got) - set(allowed)
    if bad: raise ValueError('%s does not know %s (it knows %s)' % (what, ', '.join(sorted(bad)), ', '.join(allowed)))


def _hand(a, o, h, io):
    _check('a hand', h, ('p', 'e', 'palm', 'flex', 'c', 'idx', 'spread'))
    if 'p' in h: _set3(a, o, h['p'])
    if 'e' in h: _set3(a, o + 3, h['e'])
    if 'palm' in h: _set3(a, o + 6, h['palm'])
    if 'flex' in h: a[o + 9] = h['flex']
    if 'c' in h:
        c = h['c'] if isinstance(h['c'], (list, tuple)) else [h['c'], h['c']]
        a[o + 10], a[o + 11] = c
    if 'idx' in h: a[io] = h['idx']
    if 'spread' in h: a[io + 1] = h['spread']


def _foot(a, o, f):
    _check('a foot', f, ('p', 'yaw', 'pitch', 'roll', 'toe', 'k', 'w', 'knee'))
    if 'p' in f:
        _set3(a, o, f['p']); a[o + 7] = 0
    if 'yaw' in f: a[o + 3] = f['yaw']
    if 'pitch' in f: a[o + 4] = f['pitch']
    if 'roll' in f: a[o + 5] = f['roll']
    if 'toe' in f: a[o + 6] = f['toe']
    if 'k' in f:
        _set3(a, o + 8, f['k']); a[o + 7] = 1
    if 'w' in f: a[o + 7] = f['w']
    if 'knee' in f: _set3(a, o + 11, f['knee'])


def apply(a, spec):
    for key, v in spec.items():
        if key == 'L': _hand(a, HL, v, IDX_L)
        elif key == 'R': _hand(a, HRH, v, IDX_R)
        elif key == 'fl': _foot(a, FL, v)
        elif key == 'fr': _foot(a, FR, v)
        elif key in ('prop1', 'prop2', 'prop3', 'prop4'):
            _check('a prop', v, ('p', 'r', 's'))
            o = PROPS + 7 * (int(key[4]) - 1)
            if 'p' in v: _set3(a, o, v['p'])
            if 'r' in v: _set3(a, o + 3, v['r'])
            if 's' in v: a[o + 6] = v['s']
        elif key == 'W':
            if 'd' in v: _set3(a, WR, v['d']); a[WR_ON] = 1
            if 'on' in v: a[WR_ON] = v['on']
            if 'two' in v: a[TWO] = v['two']
            if 'lpos' in v: a[LPOS] = v['lpos']
        elif key == 'WL':
            if 'd' in v: _set3(a, WL, v['d']); a[WL_ON] = 1
            if 'on' in v: a[WL_ON] = v['on']
        elif key in C: _set3(a, C[key], v)
        else: raise ValueError('a pose does not know "%s"' % key)
    return a


def pose(base, *specs, **kw):
    a = list(base) if base else [0.0] * N
    for s in specs:
        if s: apply(a, s)
    if kw: apply(a, kw)
    return a


def mix(a, b, k):
    o = [a[i] + (b[i] - a[i]) * k for i in range(N)]
    for h in (HL, HRH):
        for i in (10, 11): o[h + i] = min(1.0, max(0.0, o[h + i]))
    for f in (FL, FR):
        o[f + 7] = min(1.0, max(0.0, o[f + 7]))
        o[f + 1] = max(0.0, o[f + 1])          # never overshoot a foot into the ground
    for i in (WR_ON, TWO, WL_ON): o[i] = min(1.0, max(0.0, o[i]))
    return o


# ---- keyed clips -----------------------------------------------------------------------------------------------------
# A key is (time, pose, ease). ease names how the pose is ARRIVED at: io smooth through, lin, in, acc, out, snap.

def K(t, p, ease='io', expr=None):
    return (t, p, ease, expr)


def clip(keys=None, cyc=None, dur=None, **o):
    c = dict(loop=False, fade=0.12, look=1.0, plant=True, expr='neutral', then=None, limb=None, phases=None, speed=0.0, cycle=0.0,
             keys=keys, cyc=cyc, dur=dur if dur else (keys[-1][0] if keys else 1.0), step=3, hold=None, props=None, join=False, fan=None, tail=None)
    c.update(o)
    return c


CLIP_WORDS = ('loop', 'fade', 'look', 'plant', 'expr', 'then', 'limb', 'phases', 'speed', 'cycle', 'keys', 'cyc', 'dur', 'step', 'hold', 'props', 'join', 'fan', 'tail', 'root')


def timed(keys, **o):
    o.setdefault('fade', 0.12)
    return clip(keys=keys, **o)


def attack(g, phases, anti, chamber, strike, follow=None, back=None, through=False, over=0.07, limb=None, expr='shout', settle=0.07, **o):
    """Anticipate, chamber, snap across in about three frames, overshoot, hold, recover with drag, settle."""
    S, A, R = [round(v * FPS) / FPS for v in phases]
    a = pose(g, anti); c = pose(a, chamber); x = pose(c, strike)
    if limb in ('handR', 'handL', 'weapon', 'weaponTip') and o.get('plant', True):
        rear = FL if g[FL + 2] < g[FR + 2] else FR          # the rear heel turns and pushes
        if ('fl' if rear == FL else 'fr') not in strike:
            x[rear + 4] += 17; x[rear + 3] *= 0.68
        c[rear + 4] += 5
    hold = pose(x, follow) if follow else mix(x, c, 0.05)
    b = pose(g, back) if back else mix(hold, g, 0.55)
    ch = max(S - 0.052, S * 0.62)
    keys = [K(0, g), K(S * 0.42, a, 'io', 'angry'), K(ch, c, 'io', 'angry'), K(S, x, 'acc', expr)]
    if through:
        keys.append(K(S + 0.05, hold, 'out'))     # a launcher keeps travelling up through the contact
    else:
        keys += [K(S + 0.034, mix(c, x, 1 + over), 'out'), K(S + 0.092, x, 'io')]
    end = S + A + R
    # settle: a small undershoot past the stance, so the weight lands instead of stopping dead
    path = mix(hold, b, 0.45)                                   # the hand comes home under the line it went out on
    path[HL + 1] -= 0.045; path[HRH + 1] -= 0.045
    keys += [K(S + A, hold, 'out' if follow else 'lin', 'angry'), K(S + A + R * 0.2, path, 'io'), K(S + A + R * 0.46, b, 'io'), K(S + A + R * 0.78, mix(g, b, -settle), 'io'), K(end, g, 'io', 'neutral')]
    keys.sort(key=lambda k: k[0])
    out = []
    for k in keys:
        if out and k[0] <= out[-1][0] + 0.004:
            continue
        out.append(k)
    c = clip(keys=out, dur=end, limb=limb, fade=0.09, look=0.6, phases=(S, A, R))
    c.update(o)
    return c
