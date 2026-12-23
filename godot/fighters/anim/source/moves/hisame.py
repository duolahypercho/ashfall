# HISAME, winter guard, naginata school. Economy and stillness: the feet push, the hips lead, the shaft travels long
# lines and the hands slide on it; every blow is held for a beat and comes home under the line it went out on.
# Poses are written as "where the right fist is and where the shaft points" (body space); at() solves the arm for it.
from kit import *
import rig
from rig import IDX, SIDES, V

OLD = stance('hisame')          # the shared stance: right hand in front, chest to the far side
_S = rig.Solver()
ARM = SIDES[0].l1 + SIDES[0].l2
SCALE = 1.097          # this model against the rig (its hips rest at 1.02, the rig's at 0.93)


def _joints(p):
    q = list(p); q[SPIN:SPIN + 3] = [0.0, 0.0, 0.0]
    _S.joined = False
    _S.solve(q)
    return _S.p


def _reach(p, chan, bone, want):
    for i in range(6):
        e = V(*want) - _joints(p)[IDX[bone]]
        for k in range(3): p[chan + k] += e[k] / ARM * 0.85


# this model's trunk, head and thighs as capsules (as the game measures them), in the rig's metres
BODY = [('hips', (0, 0.036, -0.008), 0.128), ('spine', (0, 0.063, 0.004), 0.130), ('chest', (0, 0.173, -0.019), 0.130), ('head', (0.002, 0.108, -0.062), 0.108)]


def _closest(a, b, c, d):
    """Closest points of segments ab and cd."""
    u, v, w = b - a, d - c, a - c
    A, B, C, D_, E = u.dot(u), u.dot(v), v.dot(v), u.dot(w), v.dot(w)
    den = A * C - B * B
    s = max(0.0, min(1.0, (B * E - C * D_) / den)) if den > 1e-9 else 0.0
    t = (B * s + E) / C if C > 1e-9 else 0.0
    if t < 0 or t > 1:
        t = max(0.0, min(1.0, t))
        s = max(0.0, min(1.0, (B * t - D_) / A)) if A > 1e-9 else 0.0
    return a + u * s, c + v * t


def _worst(p, arms=True):
    """The deepest thing wrong with this pose: (metres, way out, what)."""
    J = _joints(p)
    Q = _S.q
    solid = [(J[IDX[n]] + Q[IDX[n]] @ V(*o), J[IDX[n]] + Q[IDX[n]] @ V(*o), r, n) for n, o, r in BODY]
    thighs = [(J[IDX['thigh' + s]].lerp(J[IDX['shin' + s]], 0.2), J[IDX['shin' + s]], 0.1, 'thigh' + s) for s in 'LR']
    segs = []
    d = V(*p[WR:WR + 3]).normalized()
    g = J[IDX['weaponR']]
    # 3 cm of air round the shaft: in the game the trunk leads the hands by a few frames
    segs.append((g + d * 0.15, g + d * 1.25, 0.046, 'shaft', solid + thighs))
    segs.append((g - d * 0.15, g - d * 0.78, 0.046, 'butt', solid + thighs))
    if arms:
        for s in ('R', 'L'):
            o = 'L' if s == 'R' else 'R'
            upper = (J[IDX['upperArm' + o]], J[IDX['foreArm' + o]], 0.06, 'upperArm' + o)
            segs.append((J[IDX['foreArm' + s]].lerp(J[IDX['hand' + s]], 0.3), J[IDX['weapon' + s]], 0.045, 'arm' + s, solid + [upper]))
    best = (0.0, None, '')
    for a, b, r, name, others in segs:
        for c, e, ro, other in others:
            x, y = _closest(a, b, c, e)
            gap = x - y
            depth = r + ro - gap.length
            if depth > best[0]:
                n = gap.normalized() if gap.length > 1e-4 else V(-1, 0, 0)
                best = (depth, n, name + ' in ' + other)
    return best


def _clear(p, what):
    """Moves the grip until nothing of the shaft or the arms is inside the body."""
    for turn in range(10):
        depth, n, name = _worst(p)
        if depth <= 0.008: return
        if name.startswith('arm') and turn % 3 == 0:          # an elbow that swings out costs less than a moved blade
            o = (HL if name[3] == 'L' else HRH) + 3
            side = 1 if name[3] == 'L' else -1
            keep = list(p[o:o + 3])
            tries = [keep] + [[side * x, y, z] for x, y, z in ((1, -0.3, -0.6), (1, 0.1, 0.1), (0.8, -1, 0.3), (1, 0.6, -0.3), (0.3, -1, -0.4), (1, -0.2, -1.4))]
            score = []
            for e in tries:
                p[o:o + 3] = e
                score.append(_worst(p)[0] + (0.0 if e is keep else 0.012))
            p[o:o + 3] = tries[score.index(min(score))]
            depth, n, name = _worst(p)
            if depth <= 0.008: return
        g = _joints(p)[IDX['weaponR']]
        # the way out of the trunk is forward or to the camera side, never through the back
        if name.endswith(('chest', 'spine', 'hips')) and n.z < 0: n = V(n.x - 0.4, n.y, 0.2).normalized()
        _reach(p, HRH, 'weaponR', g + n * (depth + 0.004))
    depth, n, name = _worst(p)
    if depth > 0.03: print('  hisame: %s: %s %.0f cm' % (what, name, depth * 100))


# The blows below are written with the right hand leading. HISAME fights with the LEFT hand leading and the chest to
# the fight camera (the right side of the screen's near side), so at() changes hands where it stands: the right fist takes
# the rear place, the left one goes up the shaft (runtime: SLIDE), the trunk and face turn to the camera and the feet swap.
def _feet_swapped(kw):
    out = dict(kw)
    out.pop('fr', None); out.pop('fl', None)
    for a, b in (('fr', 'fl'), ('fl', 'fr')):
        if a not in kw: continue
        f = dict(kw[a])
        for key in ('p', 'k', 'knee'):
            if key in f: f[key] = [-f[key][0], f[key][1], f[key][2]]
        for key in ('yaw', 'roll'):
            if key in f: f[key] = -f[key]
        out[b] = f
    return out


def _turned(kw):
    out = dict(kw)
    if 'hr' in out: y = out['hr']; out['hr'] = [max(-52, min(-14, y[0] - 22)), y[1], y[2]]
    for key in ('sp', 'ch'):
        if key in out: y = out[key]; out[key] = [max(-20, min(2, y[0] - 5)), y[1], y[2]]
    if 'hd' in out: y = out['hd']; out['hd'] = [y[0] - 24, y[1], y[2]]
    return out


def at(base, r=None, l=None, d=None, lp=None, two=None, fix=True, conv=True, swap=True, **kw):
    """pose(), with r = the place of the leading grip in body space and d = where the shaft points."""
    if conv:
        if swap: kw = _feet_swapped(kw)
        if 'spin' not in kw: kw = _turned(kw)
    p = pose(base, **kw)
    if d is not None:
        d = list(d)
        if conv and abs(d[0]) > 0.7 and 'spin' not in kw and (two if two is not None else p[TWO]) > 0.5: d = [-d[0], d[1], d[2]]
        p[WR:WR + 3] = d; p[WR_ON] = 1
    if lp is not None: p[LPOS] = abs(lp) if conv else lp
    if two is not None: p[TWO] = two
    if conv and r is not None and p[TWO] > 0.5:
        dn = V(*p[WR:WR + 3]).normalized()
        if abs(dn.x) <= 0.7:
            back = abs(p[LPOS])
            shift = min(back * 0.8, 0.36) if dn.z > 0.3 else 0.0
            r = (r[0] + dn.x * (shift - back), r[1] + dn.y * (shift - back), r[2] + dn.z * (shift - back))
    # heights are written for a figure standing upright; this stance carries the shoulders 17 cm lower
    if r is not None: r = (r[0], r[1] - 0.17 * min(1.0, max(0.0, (r[1] - 0.6) / 0.6)), r[2])
    if r is not None: _reach(p, HRH, 'weaponR', r)
    if l is not None: _reach(p, HL, 'weaponL', l)
    if p[TWO] > 0.5:
        # the rear hand slides: take the farthest place on the shaft it can really hold
        want_lp, best = p[LPOS], None
        for i in range(12):
            lpos = want_lp * (1 - i * 0.05)
            if abs(lpos) < 0.2: break
            p[LPOS] = lpos
            J = _joints(p)
            miss = (J[IDX['weaponL']] - (J[IDX['weaponR']] + V(*p[WR:WR + 3]).normalized() * lpos)).length
            if best is None or miss < best[0] - 0.008: best = (miss, lpos)
            if miss < 0.04: break
        p[LPOS] = best[1]
        if best[0] > 0.09: print('  hisame: off hand %.0f cm off the shaft  r=%s d=%s lp=%.2f' % (best[0] * 100, r, p[WR:WR + 3], want_lp))
    if fix and p[WR_ON] > 0.5: _clear(p, 'r=%s d=%s' % (r, [round(x, 2) for x in p[WR:WR + 3]]))
    return p


# idle: chest and face to the camera, the rear fist beside the right hip, the shaft running forward and up across the
# front of the body with room all round, the leading (left) foot and hand toward the opponent
G = at(OLD, conv=False, r=(-0.33, 1.1, -0.02), d=[0.1, 0.3, 0.95], lp=0.5, two=1, hips=[0, 0.855, -0.02],
       hr=[-38, 4, 0], sp=[-10, 3, 0], ch=[-12, 3, 0], hd=[-30, 6, 0],
       R=dict(e=[-0.6, -0.4, -1], palm=[1, 0, 0], c=[0.8, 0.85]), L=dict(e=[0.4, -1, 0.1], palm=[-1, 0, 0], c=[0.8, 0.85]),
       fr=dict(p=[-0.17, 0, -0.22], yaw=-52, pitch=10), fl=dict(p=[0.11, 0, 0.4], yaw=-8, pitch=4))


def _between(keys, depth=2):
    """Two good poses can have a bad half way between them (a butt through the ribs on the way round): look, and where
    it is so, put a cleared pose there."""
    out = [keys[0]]
    for k in keys[1:]:
        a = out[-1]
        gap = k[0] - a[0]
        if gap >= 3 and abs(a[1][SPIN + 1] - k[1][SPIN + 1]) < 120:
            m = mix(a[1], k[1], 0.5)
            if m[WR_ON] > 0.5 and _worst(m)[0] > 0.022:
                _clear(m, 'between tick %s and %s' % (a[0], k[0]))
                mk = (a[0] + gap / 2, m, 'lin') + tuple(a[3:4])
                if depth > 1:
                    out += _between([a, mk], depth - 1)[1:]
                    out += _between([mk, k], depth - 1)[1:]
                    continue
                out.append(mk)
        out.append(k)
    return out


def seq(keys, ticks, S=None, A=0, limb=None, expr='angry', **o):
    """keys: (tick, pose, ease[, face]). S: the strike tick."""
    keys = _between(keys)
    out = [K(k[0] / 60, k[1], k[2] if len(k) > 2 else 'io', k[3] if len(k) > 3 else None) for k in keys]
    c = clip(keys=out, dur=ticks / 60, limb=limb, expr=expr, fade=0.09, look=0.3)
    if S is not None: c['phases'] = (S / 60, A / 60, (ticks - S - A) / 60)
    c.update(o)
    return c


def feet(r=None, l=None):
    d = {}
    if r: d['fr'] = r
    if l: d['fl'] = l
    return d


def home():
    """On the way back to the stance the hands pass in front of the left hip, never through it."""
    return list(G)


def normals(c):
    # ---- J: a short straight thrust. The rear hand draws the shaft back a hand's width, the front foot slides in. 8/3/13
    load = at(G, r=(-0.25, 1.14, 0.3), d=[0.02, 0.12, 1], lp=-0.42, hips=[0, 0.845, -0.08], hr=[-30, 4, 0], ch=[-12, 2, 0], hd=[0, 8, 0],
              fr=dict(p=[-0.12, 0.05, 0.46], pitch=10))
    thrust = at(load, r=(-0.22, 1.34, 0.68), d=[0.13, 0.03, 1], lp=-0.6, hips=[0, 0.79, 0.2], hr=[2, 9, 0], sp=[2, 7, 0], ch=[6, 5, 0], hd=[0, 10, 0],
                fr=dict(p=[-0.12, 0, 0.68], pitch=0), fl=dict(p=[0.18, 0, -0.3], pitch=38, yaw=42))
    c['jab'] = seq([(0, G), (3.5, load, 'io'), (8, thrust, 'acc', 'shout'), (11, at(thrust, r=(-0.22, 1.34, 0.7), hips=[0, 0.785, 0.215]), 'out'),
                     (24, G, 'io', 'neutral')],
                   24, 8, 3, limb='weapon')

    # ---- J J: the second thrust comes from the high guard: hilt up beside the ear, then down the line into the chest. 10/4/16
    high = at(G, r=(-0.2, 1.56, 0.3), d=[0.04, -0.08, 1], lp=-0.42, hips=[0, 0.86, -0.04], hr=[-30, -2, 0], sp=[-6, -2, 0], ch=[-12, -2, 0], hd=[0, 8, 0],
              R=dict(e=[-1, -0.2, -0.6]), fr=dict(p=[-0.12, 0.08, 0.5], pitch=14))
    deep = at(high, r=(-0.23, 1.22, 0.74), d=[0.16, 0.12, 0.98], lp=-0.48, hips=[0, 0.71, 0.3], hr=[18, 16, 0], sp=[6, 8, 0], ch=[10, 6, 0], hd=[0, 8, 0],
              R=dict(e=[-1, -0.6, -0.2]), L=dict(e=[1, -0.9, 0.0]), fr=dict(p=[-0.13, 0, 0.88], pitch=0), fl=dict(p=[0.2, 0, -0.32], pitch=46, yaw=34))
    c['cross'] = seq([(0, G), (4.5, high, 'io'), (7, at(high, r=(-0.22, 1.56, 0.26), hips=[0, 0.84, -0.06]), 'io'), (10, deep, 'acc', 'shout'),
                      (14, at(deep, r=(-0.23, 1.27, 0.74), hips=[0, 0.695, 0.32]), 'out'),
                      (21, pose(G, hips=[0, 0.8, 0.12], W=dict(d=[0.05, 0.26, 0.96]), fl=dict(p=[0.12, 0.06, 0.6])), 'io'),
                      (30, G, 'io', 'neutral')], 30, 10, 4, limb='weapon')

    # ---- close J: the blade goes up and back, the butt comes up out of the same circle into the ribs. 8/3/13
    # the trunk turns the other way for this one (near shoulder through), which brings the right fist forward onto the
    # butt half while the left stays behind it toward the blade: no hand ever changes places
    up = at(G, conv=False, r=(-0.3, 1.22, 0.42), d=[-0.12, 0.95, 0.2], lp=0.32, hips=[0, 0.83, -0.03], hr=[-6, 4, 0], sp=[-2, 2, 0], ch=[-4, 0, 0], hd=[-14, 10, 0])
    over = at(up, conv=False, r=(-0.42, 1.2, 0.46), d=[-0.1, 0.5, -0.86], lp=0.4, hips=[0, 0.8, 0.02], hr=[6, 8, 0], sp=[2, 4, 0], ch=[4, 2, 0])
    ribs = at(over, conv=False, r=(-0.24, 1.2, 0.66), d=[-0.04, -0.04, -1], lp=0.55, hips=[0, 0.78, 0.18], hr=[20, 10, 0], sp=[6, 6, 0], ch=[8, 6, 0], hd=[-8, 12, 0], L=dict(e=[1, 0.3, 0.2]),
              fr=dict(p=[-0.13, 0, 0.6], yaw=-10, pitch=0), fl=dict(p=[0.16, 0, -0.2], yaw=30, pitch=30))
    c['jabC'] = seq([(0, G), (3, up, 'in'), (5.5, over, 'lin'), (8, ribs, 'lin', 'shout'), (11, at(ribs, conv=False, r=(-0.24, 1.2, 0.68), hips=[0, 0.77, 0.2]), 'out'),
                     (15, over, 'io'), (19, up, 'lin'), (24, G, 'io', 'neutral')], 24, 8, 3, limb='weapon')

    # ---- close J J: the whole shaft across the chest, and the body behind it shoves. 10/4/16
    turn = at(G, r=(-0.24, 1.18, 0.4), d=[-0.75, 0.2, 0.63], lp=-0.52, hips=[0, 0.82, -0.04], hr=[-12, 4, 0], hd=[0, 10, 0])
    tuck = at(G, r=(-0.29, 1.2, 0.24), d=[-1, 0.04, 0.02], lp=-0.55, hips=[0, 0.78, -0.1], hr=[-4, 6, 0], sp=[0, 4, 0], ch=[0, 2, 0], hd=[0, 12, 0],
              R=dict(e=[-1, -0.9, -0.3]), L=dict(e=[1, -0.9, -0.3]))
    shove = at(tuck, r=(-0.29, 1.36, 0.74), d=[-1, 0.02, 0.02], hips=[0, 0.79, 0.24], hr=[-4, 14, 0], sp=[0, 8, 0], ch=[0, 4, 0], hd=[0, 2, 0],
               fr=dict(p=[-0.14, 0, 0.66], pitch=0), fl=dict(p=[0.2, 0, -0.28], pitch=50, yaw=30))
    c['crossC'] = seq([(0, G), (2.5, turn, 'io'), (5.5, tuck, 'io'), (10, shove, 'acc', 'shout'), (14, at(shove, r=(-0.29, 1.35, 0.76), hips=[0, 0.78, 0.26]), 'out'),
                       (21, at(tuck, r=(-0.28, 1.22, 0.4), hips=[0, 0.82, 0.08]), 'io'), (25.5, turn, 'io'), (30, G, 'io', 'neutral')], 30, 10, 4, limb='weapon')

    # ---- K: the shaft goes up across the chest, and the front leg drives straight out underneath it. 13/5/20
    port = at(G, r=(-0.06, 1.52, 0.36), d=[0.5, 0.82, 0.28], lp=-0.52, hips=[0.07, 0.86, -0.04], hr=[-10, 2, 0], hd=[0, 8, 0], swap=False,
              R=dict(e=[-1, -0.6, 0.2]), L=dict(e=[1, -0.5, -0.2]), fl=dict(p=[0.09, 0, 0.14], yaw=20, pitch=2), fr=dict(p=[-0.15, 0.06, -0.1], yaw=-30, pitch=30))
    knee = at(port, r=(-0.06, 1.56, 0.34), hips=[0.1, 0.89, 0.04], hr=[0, -6, 0], sp=[0, -4, 0], swap=False,
              fr=dict(k=[-0.05, -0.34, 0.5], pitch=10, knee=[0, 1, 0.3]), fl=dict(p=[0.08, 0, 0.16], yaw=40, pitch=4))
    kick = at(knee, r=(-0.07, 1.58, 0.3), hips=[0.09, 0.91, 0.2], hr=[6, -14, 0], sp=[0, -6, 0], ch=[0, -2, 0], hd=[0, 8, 0], swap=False,
              fr=dict(k=[-0.02, 0.02, 0.98], pitch=-28, knee=[0, 1, 0]), fl=dict(yaw=54))
    c['roundhouse'] = seq([(0, G), (4.5, port, 'io'), (8.5, knee, 'io'), (13, kick, 'acc', 'shout'), (18, at(kick, hips=[0.09, 0.91, 0.17]), 'out'),
                           (23, knee, 'io'), (30, pose(G, hips=[0.02, 0.83, 0.1], fr=dict(p=[-0.13, 0.02, 0.2], pitch=8)), 'io'), (38, G, 'io', 'neutral')],
                          38, 13, 5, limb='footR', look=0.35)

    # ---- S+K: a deep sink, the blade lies back along the floor, and one long reap takes the ankles from the side. 13/5/24
    back_ = at(G, r=(-0.34, 0.9, 0.14), d=[-0.7, -0.2, -0.68], lp=-0.46, hips=[0, 0.68, -0.06], hr=[-38, 14, 0], sp=[-8, 10, 0], ch=[-12, 6, 0], hd=[0, 8, 0],
               fr=dict(p=[-0.22, 0, 0.46], yaw=-16), fl=dict(p=[0.28, 0, -0.34], pitch=22))
    # the hips carry the blade round: the shaft keeps its place beside the trunk while the trunk turns, so it never cuts it
    def reap_(yaw, h, down=-0.36, fwd=0.5, **kw):
        a = math.radians(yaw)
        turned = lambda x, y, z: (x * math.cos(a) + z * math.sin(a), y, -x * math.sin(a) + z * math.cos(a))
        # the trunk turns less than the shaft: it leads by a few frames in the game, the arms follow
        # both hands stay on the shaft all the way round
        return at(back_, r=turned(-0.42, 0.78, fwd), d=turned(0.02, down, 0.93), lp=-0.42, hips=[0, h, 0.02], hr=[yaw * 0.3 - 8, 20, 0],
                  sp=[yaw * 0.08, 12, 0], ch=[yaw * 0.1, 6, 0], hd=[yaw * 0.2, 8, 0], **kw)
    side = reap_(-42, 0.56, down=-0.24, fr=dict(p=[-0.3, 0, 0.52], yaw=-20, pitch=0))
    reap = reap_(0, 0.52, fwd=0.58, fr=dict(p=[-0.3, 0, 0.52], yaw=-20, pitch=0), fl=dict(p=[0.3, 0, -0.36], pitch=38))
    thru = reap_(20, 0.52, fwd=0.56, down=-0.3, fr=dict(p=[-0.3, 0, 0.52], yaw=-20, pitch=0), fl=dict(p=[0.3, 0, -0.36], pitch=38))
    out_ = at(G, r=(-0.2, 1.0, 0.56), d=[-0.6, -0.05, 0.8], lp=-0.45, hips=[0, 0.76, -0.02], hr=[-30, 10, 0])
    c['sweep'] = seq([(0, G), (2.5, out_, 'io'), (5, back_, 'io'), (9.5, side, 'in', 'shout'), (13, reap, 'lin', 'shout'), (17, thru, 'out'),
                      (23, reap_(44, 0.53, down=-0.24, fl=dict(p=[0.3, 0, -0.36], pitch=38), fr=dict(p=[-0.3, 0, 0.52], yaw=-20, pitch=0)), 'io'),
                      (42, G, 'io', 'neutral')],
                     42, 13, 5, limb='weapon', look=0.3)

    # ---- L: the full circle. A small wind-up, a full turn on the balls of the feet with the blade held out,
    # and the cut arrives from behind the back; the body finishes the circle after it. 17/5/24
    def turn_(spin, r, d, h=0.8, lift=0.0, **kw):
        # written mirrored: the blade is on the left, the leading hand toward it, and the turn goes the other way round
        d = [-d[0], d[1], d[2]]
        kw = {key: ([-v[0], v[1], v[2]] if key in ('hr', 'sp', 'ch', 'hd') else v) for key, v in kw.items()}
        spin = -spin
        base = at(G, r=r, d=d, lp=0.54, hips=[0, h, 0.02], hr=[0, 6, 0], sp=[0, 4, 0], ch=[0, 2, 0], hd=[0, 6, 0], spin=[0, spin, 0],
                  R=dict(e=[-0.6, -1, -0.2]), L=dict(e=[0.8, -1, -0.2]),
                  fr=dict(p=[-0.16, lift, 0.2], pitch=18 + lift * 100, yaw=-20), fl=dict(p=[0.16, 0, -0.14], pitch=28, yaw=34))
        return pose(base, **kw)
    wind = turn_(22, (-0.4, 1.14, 0.18), [-0.82, 0.1, 0.56], h=0.77, hr=[10, 10, 0], sp=[8, 6, 0], ch=[14, 2, 0])
    t1 = turn_(-58, (-0.42, 1.22, 0.38), [-0.99, 0.02, 0.1], h=0.8, lift=0.05, ch=[-6, 2, 0])
    t2 = turn_(-168, (-0.42, 1.27, 0.38), [-1, 0.02, -0.06], h=0.82, lift=0.07, ch=[-8, 2, 0])
    cut = turn_(-274, (-0.42, 1.3, 0.42), [-0.98, 0.0, 0.18], h=0.76, ch=[-12, 6, 0], hd=[-50, 8, 0])
    c['heavy'] = seq([(0, G), (5.5, wind, 'io'), (9.5, t1, 'in'), (13.5, t2, 'lin', 'shout'), (17, cut, 'lin', 'shout'),
                      (22, turn_(-308, (-0.45, 1.25, 0.6), [-0.86, -0.04, 0.5], h=0.74, ch=[-18, 6, 0], hd=[-30, 8, 0]), 'out'),
                      (28, pose(home(), hips=[0, 0.78, 0.03], spin=[0, 340, 0]), 'io'),
                      (37, pose(home(), hips=[0, 0.83, 0.02], spin=[0, 358, 0]), 'io'),
                      (46, pose(G, spin=[0, 360, 0]), 'io', 'neutral')], 46, 17, 5, limb='weapon', plant=False, look=0.25)

    # ---- S+L: from the low rear guard the blade drops past the hip and comes up the whole front of them. 12/5/26
    waki = at(G, r=(-0.38, 0.98, 0.08), d=[-0.5, -0.4, -0.76], lp=-0.46, hips=[0, 0.7, -0.05], hr=[-38, 16, 0], sp=[-8, 12, 0], ch=[-12, 8, 0], hd=[0, 8, 0],
              fr=dict(p=[-0.14, 0, 0.42]), fl=dict(p=[0.2, 0, -0.34], pitch=14))
    pass_ = at(waki, r=(-0.42, 1.04, 0.45), d=[0.05, -0.55, 0.83], lp=-0.34, hips=[0, 0.7, 0.08], hr=[-28, 14, 0], sp=[-2, 8, 0], ch=[-4, 4, 0])
    rise = at(pass_, r=(-0.14, 1.4, 0.68), d=[0.06, 0.55, 0.83], lp=-0.38, hips=[0, 0.93, 0.16], hr=[-28, -6, 0], sp=[2, -8, 0], ch=[6, -10, 0], hd=[0, -4, 0],
              fr=dict(p=[-0.12, 0, 0.62], pitch=30), fl=dict(p=[0.18, 0, -0.24], pitch=46, yaw=44))
    top = at(rise, r=(-0.16, 1.68, 0.5), d=[0.18, 0.97, 0.16], lp=-0.4, hips=[0, 0.96, 0.17], ch=[8, -16, 0], hd=[0, -12, 0])
    drop_ = at(G, r=(-0.42, 1.08, 0.3), d=[-0.68, -0.55, -0.1], lp=-0.4, hips=[0, 0.76, -0.02], hr=[-32, 10, 0])
    c['uppercut'] = seq([(0, G), (2.3, drop_, 'io'), (4.8, waki, 'io'), (8.5, pass_, 'in', 'shout'), (12, rise, 'lin', 'shout'), (16, top, 'out'),
                         (23, at(top, r=(-0.22, 1.66, 0.5), hips=[0, 0.93, 0.15]), 'io'),
                         (32, pose(G, hips=[0, 0.84, 0.05], W=dict(d=[0.08, 0.52, 0.85])), 'io'),
                          (43, G, 'io', 'neutral')],
                        43, 12, 5, limb='weapon', look=0.3)

    # ---- forward+K: the vertical cut. Up over the head, a moment of nothing, then the long step and the blade to their knees.
    lift_ = at(G, r=(-0.2, 1.66, 0.34), d=[-0.06, 0.93, -0.36], lp=-0.42, hips=[0, 0.89, -0.05], hr=[-18, -2, 0], sp=[-4, -4, 0], ch=[-6, -4, 0], hd=[0, 8, 0],
               R=dict(e=[-1, -0.2, 0.2]), L=dict(e=[1, -0.5, 0.2]))
    jodan = at(lift_, r=(-0.18, 1.82, 0.14), d=[-0.06, 0.62, -0.78], lp=-0.4, hips=[0, 0.93, -0.06], sp=[-4, -8, 0], ch=[-6, -10, 0],
               fr=dict(p=[-0.12, 0.12, 0.5], pitch=10), fl=dict(pitch=30))
    over_ = at(jodan, r=(-0.22, 1.76, 0.52), d=[-0.05, 0.88, 0.47], lp=-0.42, hips=[0, 0.86, 0.12], sp=[0, 2, 0], ch=[0, 2, 0],
               fr=dict(p=[-0.13, 0.14, 0.72], pitch=0))
    chop = at(over_, r=(-0.3, 1.1, 0.78), d=[0.08, -0.46, 0.89], lp=-0.42, hips=[0, 0.68, 0.26], hr=[-10, 22, 0], sp=[-2, 14, 0], ch=[-2, 8, 0], hd=[0, 8, 0],
              R=dict(e=[-1, -0.5, -0.2]), L=dict(e=[1, -0.4, -0.5]), fr=dict(p=[-0.13, 0, 0.84], pitch=0), fl=dict(p=[0.2, 0, -0.32], pitch=34, yaw=44))
    front = at(G, r=(-0.1, 1.3, 0.5), d=[0.0, 0.55, 0.83], lp=-0.45, hips=[0, 0.87, -0.02])
    c['axekick'] = seq([(0, G), (3.5, front, 'io'), (7, lift_, 'io'), (13, jodan, 'out'), (17.5, over_, 'in', 'shout'), (19.3, at(chop, r=(-0.25, 1.45, 0.76), d=[0.0, 0.2, 0.98], hips=[0, 0.76, 0.2]), 'lin', 'shout'), (21, chop, 'lin', 'shout'),
                        (26, at(chop, r=(-0.31, 1.0, 0.78), d=[0.08, -0.56, 0.83], hips=[0, 0.64, 0.27]), 'out'),
                        (32, at(chop, r=(-0.31, 1.01, 0.77), d=[0.08, -0.53, 0.85], hips=[0, 0.65, 0.26]), 'io'),
                         (46, G, 'io', 'neutral')],
                       46, 21, 5, limb='weapon', look=0.35)


def air(c):
    hang = at(G, r=(-0.14, 1.17, 0.48), d=[0.1, 0.38, 0.92], lp=-0.42, hips=[0, 0.95, 0], hr=[-18, 8, 0], sp=[-4, 6, 0], ch=[-6, 2, 0], hd=[0, 12, 0],
              fr=dict(k=[-0.12, -0.62, 0.3], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.14, -0.72, -0.3], pitch=50, knee=[0, 0, 1]))
    hang = pose(hang, L=dict(e=[1, 0.3, -0.4]))          # the rear elbow out of the coat
    o = dict(plant=False, look=0.6)

    # air J: cocked beside the ear, a thrust down the line. 8/5/12
    cock = at(hang, r=(-0.32, 1.46, 0.26), d=[0.08, -0.08, 0.99], lp=-0.46, hr=[-30, 4, 0], ch=[-14, -4, 0], R=dict(e=[-1, 0.0, -0.4]))
    stab = at(cock, r=(-0.24, 1.14, 0.68), d=[0.08, -0.46, 0.88], lp=-0.45, hr=[-10, 18, 0], sp=[2, 10, 0], ch=[6, 8, 0], R=dict(e=[-1, -0.5, -0.2]),
              fr=dict(k=[-0.1, -0.5, 0.34]), fl=dict(k=[0.16, -0.6, -0.5]))
    c['airPunch'] = seq([(0, hang), (4, cock, 'io'), (8, stab, 'acc', 'shout'), (13, at(stab, r=(-0.24, 1.1, 0.7)), 'out'),

 (25, hang, 'io', 'neutral')], 25, 8, 5, limb='weapon', **o)

    # air K: the shaft is carried back high on the right, out of the way, and one leg goes out straight. 10/5/14
    carry = at(hang, r=(-0.34, 1.45, 0.12), d=[-0.34, 0.12, -0.93], lp=-0.42, hr=[-42, 0, 0], ch=[-10, -4, 0],
               R=dict(e=[-1, -0.6, 0]), L=dict(e=[0.6, -1, 0]), fr=dict(k=[-0.14, -0.35, 0.45], pitch=10), fl=dict(k=[0.14, -0.45, 0.0], pitch=40))
    boot = pose(carry, hips=[0, 0.96, 0.05], hr=[10, -22, 0], sp=[0, -6, 0], ch=[-6, 2, 0], hd=[0, 16, 0],
                fr=dict(k=[-0.02, -0.34, 0.92], pitch=-20, knee=[0, 1, 0.3]), fl=dict(k=[0.14, -0.36, -0.2], pitch=60))
    c['airKick'] = seq([(0, hang), (2.5, at(hang, r=(-0.34, 1.3, 0.4), d=[-0.12, 0.32, 0.94], hr=[-30, 4, 0]), 'io'), (5, carry, 'io'), (10, boot, 'acc', 'shout'), (15, pose(boot, hips=[0, 0.955, 0.06]), 'out'),
                        (21, carry, 'io'), (29, hang, 'io', 'neutral')], 29, 10, 5, limb='footR', **o)

    # air L: the naginata is raised point down, and the body falls behind it. 13/5/20
    raise_ = at(hang, r=(-0.32, 1.58, 0.68), d=[0.04, -0.38, 0.92], lp=-0.32, hr=[-24, -6, 0], sp=[-4, -6, 0], ch=[-8, -10, 0],
                R=dict(e=[-1, -0.3, 0]), L=dict(e=[1, -1, 0.0]), fr=dict(k=[-0.12, -0.42, 0.34]), fl=dict(k=[0.14, -0.5, -0.2]))
    drop = at(raise_, r=(-0.32, 1.14, 0.62), d=[0.06, -0.82, 0.57], lp=-0.28, hips=[0, 0.93, 0.04], hr=[-14, 26, 0], sp=[-2, 12, 0], ch=[-4, 8, 0], hd=[0, 18, 0],
              R=dict(e=[-1, -0.9, 0.0]), L=dict(e=[1, -0.7, 0.3]), fr=dict(k=[-0.18, -0.6, -0.2], pitch=60), fl=dict(k=[0.22, -0.45, -0.45], pitch=65))
    c['airSpike'] = seq([(0, hang), (6, raise_, 'io'), (9, at(raise_, r=(-0.32, 1.64, 0.62), hips=[0, 0.97, 0]), 'io'), (13, drop, 'acc', 'shout'),
                         (18, at(drop, r=(-0.32, 1.1, 0.64)), 'out'),  (38, hang, 'io', 'neutral')],
                        38, 13, 5, limb='weapon', **o)


# ---- ZETTAI ----------------------------------------------------------------------------------------------------------
def walk(c, throat):
    """ult1: HISAME lets go of the throat, breathes out, steps off the line and walks past. The rules move the root
    (ultdata.gd); the feet are planted in the world from that same path, so nothing slides."""
    path = [(0, -1.02, 0.0), (18, -1.0, -0.9), (40, 0.0, -1.1), (62, 1.0, -0.9), (80, 1.8, 0.0)]

    def root(t):
        a = path[0]
        for b in path[1:]:
            if t < b[0]:
                u = max(0.0, (t - a[0]) / (b[0] - a[0])); u = u * u * (3 - 2 * u)
                return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u
            a = b
        return a[1], a[2]

    def under(t, x, z):
        """World place of a foot that stands at (x, z) of the body at tick t."""
        rx, rz = root(t)
        return (rx + z * SCALE, rz - x * SCALE)

    # (lift tick, land tick, foot, tick whose body place it lands under, body x, body z, yaw)
    start = dict(r=under(0, -0.2, -0.28), l=under(0, 0.13, 0.62))
    # walking away into depth the left foot leads; coming back toward the camera the right foot does, so no shin crosses
    steps = [(2, 11, 'l', 16, 0.2, 0.06, 30), (9, 18, 'r', 22, -0.09, 0.2, -4),
             (18, 28, 'l', 34, 0.13, 0.06, 8), (27, 38, 'r', 44, -0.12, 0.1, -4), (36, 45, 'l', 50, 0.13, 0.06, 8),
             (44, 53, 'r', 59, -0.15, 0.1, -10), (52, 61, 'l', 66, 0.1, 0.06, 4), (58, 68, 'r', 74, -0.18, 0.1, -16),
             (66, 74, 'l', 79, 0.12, -0.02, 0), (72, 80, 'r', 80, -0.23, 0.2, -10)]

    def foot(f, t):
        at_, yaw = start[f], (-52 if f == 'r' else -8)
        for a, b, who, when, x, z, y in steps:
            if who != f: continue
            to = under(when, x, z)
            if t >= b: at_, yaw = to, y
            elif t > a:
                u = (t - a) / (b - a); s = u * u * (3 - 2 * u)
                return (at_[0] + (to[0] - at_[0]) * s, at_[1] + (to[1] - at_[1]) * s), yaw + (y - yaw) * s, sin(math.pi * u) * 0.05, 22 * sin(math.pi * min(1.0, u * 1.4))
            else: break
        return at_, yaw, 0.0, 0.0

    def feet_at(t):
        rx, rz = root(t)
        out = {}
        for f, name in (('r', 'fr'), ('l', 'fl')):
            (wx, wz), yaw, up, heel = foot(f, t)
            out[name] = dict(p=[-(wz - rz) / SCALE, up, (wx - rx) / SCALE], yaw=yaw, pitch=max(heel, 3.0))
        return out

    # what the arms and trunk do
    chest = at(throat, r=(-0.28, 1.24, 0.34), d=[-0.96, -0.12, 0.22], hips=[0, 0.86, 0.0], hr=[-6, 0, 0], sp=[0, -3, 0], ch=[0, -6, 0], hd=[0, 4, 0])
    lower = at(chest, r=(-0.34, 1.06, 0.2), d=[-0.62, -0.36, -0.7], lp=-0.5, hr=[-10, 2, 0], ch=[-4, 3, 0], hd=[0, 8, 0])
    carry = at(G, r=(-0.33, 0.98, 0.03), d=[-0.16, -0.24, -0.96], two=0, lp=-0.4, hips=[0, 0.89, 0.0], hr=[-4, 2, 0], sp=[0, 1, 0], ch=[0, 0, 0], hd=[0, 4, 0],
               R=dict(e=[-0.6, -0.2, -1], c=[0.8, 0.85]), L=dict(p=[0.16, -0.95, 0.02], e=[0.4, 0, -1], palm=[-1, 0, 0], c=0.25, flex=0))
    upper = [(0, throat), (7, chest), (13, lower), (20, carry), (80, carry)]

    def body(t):
        a = upper[0]
        for b in upper[1:]:
            if t < b[0]:
                u = (t - a[0]) / (b[0] - a[0])
                return mix(a[1], b[1], u * u * (3 - 2 * u))
            a = b
        return list(a[1])

    keys = []
    for t in range(0, 81, 2):
        p = body(t)
        walking = sm(min(1.0, max(0.0, (t - 16) / 8.0))) * sm(min(1.0, max(0.0, (80 - t) / 10.0)))
        w = TAU * (t - 18) / 20.0
        p = pose(p, feet_at(t), hips=[0.012 * sin(w) * walking, p[HIPS + 1] - 0.02 * walking + 0.012 * cos(2 * w) * walking, p[HIPS + 2]])
        p[HR] += 3.0 * sin(w) * walking; p[CH] -= 4.0 * sin(w) * walking; p[HRH + 2] += 0.02 * sin(w - 0.6) * walking; p[HL + 2] += 0.07 * sin(w) * walking
        keys.append((t, p, 'lin', 'closed' if 4 <= t < 56 else 'neutral'))
    c['ult1'] = seq(keys, 80, expr='neutral', look=0.0, fade=0.05)


def ultimate(c):
    # entry, 14: one long step, the shaft crosswise under their chin
    draw = at(G, r=(-0.3, 1.3, 0.24), d=[-0.92, 0.14, 0.36], lp=-0.54, hips=[0, 0.76, -0.08], hr=[-14, 10, 0], sp=[0, 6, 0], ch=[0, 4, 0], hd=[0, 8, 0],
              R=dict(e=[-1, -0.8, -0.2]), L=dict(e=[1, -0.8, -0.3]))
    glide = at(draw, r=(-0.29, 1.42, 0.42), d=[-1, 0.03, 0.04], hips=[0, 0.75, 0.1], fr=dict(p=[-0.13, 0.08, 0.66], pitch=-6), fl=dict(pitch=45))
    throat = at(glide, r=(-0.28, 1.52, 0.72), d=[-1, 0.0, 0.0], hips=[0, 0.8, 0.26], hr=[-6, 12, 0], sp=[0, 6, 0], ch=[0, 2, 0], hd=[0, 2, 0],
                fr=dict(p=[-0.13, 0, 0.66], pitch=0), fl=dict(p=[0.2, 0, -0.3], pitch=48, yaw=32))
    c['ultIn'] = seq([(0, G), (5, draw, 'io'), (10, glide, 'in'), (14, throat, 'out', 'angry')], 14, 14, 0, limb='weapon', look=0.3, fade=0.04)
    walk(c, throat)

    # one cut, 40: a sink with the blade hidden behind, and past them before it has been seen
    ready = c['ult1']['keys'][-1][1]
    low = dict(hips=[0, 0.64, 0.0], hr=[-40, 18, 0], sp=[-10, 12, 0], ch=[-14, 8, 0], hd=[0, 6, 0])
    feet_low = feet(dict(p=[-0.14, 0.03, 0.46], yaw=-8, pitch=6), dict(p=[0.22, 0.02, -0.34], yaw=50, pitch=16))
    coil = at(G, r=(-0.4, 0.96, 0.06), d=[-0.3, -0.2, -0.93], lp=-0.46, two=1, **dict(low, **feet_low))
    coil2 = at(coil, r=(-0.4, 0.92, 0.04), hips=[0, 0.6, -0.02], ch=[-18, 10, 0])
    mid = at(coil, r=(-0.5, 1.08, 0.48), d=[-0.98, -0.08, -0.14], lp=-0.46, hips=[0, 0.6, 0.12], hr=[-10, 20, 0], sp=[0, 12, 0], ch=[0, 6, 0],
             fr=dict(p=[-0.14, 0.06, 0.66], pitch=0), fl=dict(p=[0.2, 0.06, -0.5], pitch=50))
    cut = at(mid, r=(-0.3, 1.18, 0.66), d=[0.14, 0.02, 0.99], lp=-0.46, hips=[0, 0.6, 0.2], hr=[14, 18, 0], sp=[4, 10, 0], ch=[8, 4, 0],
             fr=dict(p=[-0.14, 0, 0.78], pitch=0))
    past = at(cut, r=(-0.04, 1.14, 0.56), d=[0.68, 0.04, 0.73], lp=-0.44, hr=[20, 10, 0], sp=[6, 6, 0], ch=[8, 4, 0], hd=[0, 2, 0],
              fl=dict(p=[0.22, 0, -0.5], pitch=40, yaw=40))
    zan = at(past, r=(-0.56, 0.92, 0.3), d=[-0.62, -0.3, 0.72], two=0, hips=[0, 0.58, 0.14], hr=[6, 20, 0], sp=[0, 12, 0], ch=[0, 8, 0], hd=[0, 4, 0],
             R=dict(e=[-0.6, -0.4, -1]), L=dict(p=[0.1, -0.72, -0.3], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.8))
    c['ult2'] = seq([(0, ready), (9, coil, 'io', 'closed'), (14, coil2, 'io', 'closed'), (17, mid, 'in', 'angry'), (19.5, cut, 'lin', 'angry'), (22, past, 'lin'),
                     (24.5, at(past, hd=[-24, -4, 0], r=(-0.34, 0.6, 0.74), d=[0.6, -0.22, 0.77], two=0, L=dict(p=[0.2, -0.75, -0.3], e=[0.6, 0, -1])), 'lin'),
                     (27, at(past, two=0, L=dict(p=[0.15, -0.75, -0.32], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.8), r=(-0.5, 0.72, 0.6), d=[0.4, -0.2, 0.9], hips=[0, 0.57, 0.18]), 'out'),
                     (33, zan, 'io', 'closed'), (40, at(zan, hips=[0, 0.575, 0.14], hd=[0, 9, 0]), 'io', 'closed')],
                    40, plant=False, look=0.0, expr='closed', fade=0.05)

    # 46, back to them: HISAME stands, lifts the blade, and one flick shakes it clean; on the flick the ice bursts (24)
    rise = at(zan, r=(-0.4, 1.06, 0.34), d=[-0.3, 0.3, 0.9], two=0, hips=[0, 0.86, 0.02], hr=[-6, 4, 0], sp=[0, 2, 0], ch=[0, 0, 0], hd=[0, 14, 0],
              R=dict(e=[-1, -0.6, -0.2]), L=dict(p=[0.14, -0.94, 0.0], c=0.3), fr=dict(p=[-0.13, 0, 0.32], yaw=-6, pitch=0), fl=dict(p=[0.17, 0, -0.14], yaw=36, pitch=0))
    high = at(rise, r=(-0.34, 1.5, 0.36), d=[-0.16, 0.9, 0.4], hips=[0, 0.9, 0.0], ch=[-6, -4, 0], hd=[0, 8, 0])
    flick = at(rise, r=(-0.56, 1.02, 0.28), d=[-0.6, -0.34, 0.72], hips=[0, 0.84, 0.03], hr=[-18, 6, 0], ch=[-8, 4, 0], hd=[14, 10, 0], R=dict(e=[-0.6, -0.4, -1]))
    c['ult3'] = seq([(0, zan), (11, rise, 'io', 'closed'), (18, high, 'io', 'neutral'), (21.5, at(high, r=(-0.34, 1.54, 0.33)), 'io'), (24, flick, 'acc', 'angry'),
                     (28, at(flick, r=(-0.57, 0.99, 0.28), d=[-0.62, -0.4, 0.68]), 'out'), (38, at(flick, hips=[0, 0.85, 0.02]), 'io'),
                     (46, at(flick, hips=[0, 0.855, 0.02], hd=[8, 8, 0]), 'io', 'neutral')], 46, 24, 4, limb='weapon', look=0.0, fade=0.05)

    # end, 40: the butt goes into the snow alongside; three quarters to the camera, eyes shut, one slow breath
    swing = at(flick, r=(-0.42, 1.22, 0.28), d=[-0.08, 0.99, 0.12], conv=False, hips=[0, 0.89, 0.0], hr=[-34, 0, 0], ch=[-12, -3, 0], hd=[-36, 4, 0],
               R=dict(e=[-1, -0.5, -0.4]))
    still = at(swing, conv=False, r=(-0.38, 0.9, 0.12), d=[0.0, 1, 0.03], two=0, hips=[0, 0.895, 0.0], hr=[-38, 0, 0], sp=[-10, -1, 0], ch=[-12, 0, 0], hd=[-46, 10, 0],
               R=dict(e=[-0.4, -0.2, -1]), L=dict(p=[0.04, -0.9, -0.1], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.4),
               fr=dict(p=[-0.14, 0, -0.1], yaw=-48, pitch=0), fl=dict(p=[0.11, 0, 0.18], yaw=-10, pitch=0))
    drop = at(still, conv=False, hips=[0, 0.86, 0.0])
    breathe_in = at(still, conv=False, hips=[0, 0.912, 0.0], sp=[-10, -4, 0], ch=[-12, -6, 0], hd=[-46, 6, 0])
    c['ultEnd'] = seq([(0, c['ult3']['keys'][-1][1]), (9, swing, 'io'), (12, at(swing, conv=False, r=(-0.42, 1.28, 0.27)), 'io'), (15, drop, 'acc'), (19, still, 'out', 'closed'),
                       (30, breathe_in, 'io', 'closed'), (40, at(still, conv=False, hd=[-46, 13, 0]), 'io', 'closed')], 40, expr='neutral', look=0.0, fade=0.05)


# ---- standing and going: own, because the stance is own --------------------------------------------------------------
def going(c):
    idle = alive(G, 5.0, weapon=0.05, depth=0.022, shift=0.028)
    idle['look'] = 0.3
    c['idle'] = idle
    c['walkF'] = stance_gait(G, 3.0, amp=0.25, lift=0.05, bob=0.016, sway=0.014, lean=3)
    c['walkB'] = stance_gait(G, 2.5, amp=0.22, lift=0.045, bob=0.014, sway=0.012, lean=0, push=10)
    c['walkF']['look'] = c['walkB']['look'] = 0.3


# ---- the rest of HISAME's own clips (the shared ones were made for the old stance) ------------------------------------
# Same convention as above: written right hand leading; at() turns it round.
def shared_clips(c):
    def loop(fn, dur):
        return clip(cyc=fn, dur=dur, loop=True, fade=0.15, look=0.3)

    # run: the naginata carried low behind in the one hand, the free arm pumping, the back long and still
    run = weapon_run(pose(G, two=0) if False else G,
                     lambda s, k, o: (o.__setitem__(HL + 2, o[HL + 2] + s * 0.3), o.__setitem__(HL + 1, o[HL + 1] + max(0, s) * 0.2), o.__setitem__(HRH + 1, o[HRH + 1] + k * 0.015)),
                     R=dict(p=[-0.44, -0.76, 0.0], e=[-1, 0, -0.7], palm=[1, 0, 0], c=[0.85, 0.9]),
                     L=dict(p=[0.3, -0.55, 0.2], e=[0.6, -0.4, -1], palm=[-1, 0, 0], c=0.45), W=dict(d=[-0.4, 0.14, -0.9], two=0))
    run['look'] = 0.3
    c['run'] = run

    # U, the ice shard: a short draw and the point is snapped out; the shard leaves the blade. 16/2/24
    draw = at(G, r=(-0.2, 1.3, 0.2), d=[0.04, 0.1, 1], lp=-0.44, hips=[0, 0.82, -0.08], hr=[-14, 4, 0], hd=[0, 8, 0])
    flick = at(draw, r=(-0.24, 1.34, 0.72), d=[0.14, 0.04, 0.99], lp=-0.5, hips=[0, 0.77, 0.2], hr=[14, 10, 0], sp=[2, 6, 0], ch=[6, 4, 0], fl=None) if False else \
        at(draw, r=(-0.24, 1.34, 0.72), d=[0.14, 0.04, 0.99], lp=-0.5, hips=[0, 0.77, 0.2], hr=[14, 10, 0], sp=[2, 6, 0], ch=[6, 4, 0], fr=dict(p=[-0.12, 0, 0.68], pitch=0))
    c['fireball'] = seq([(0, G), (9, draw, 'io'), (16, flick, 'acc', 'shout'), (23, at(flick, r=(-0.24, 1.36, 0.73), d=[0.14, 0.1, 0.99]), 'out'),
                         (33, at(draw, r=(-0.18, 1.2, 0.44), hips=[0, 0.83, 0.04]), 'io'), (43, G, 'io', 'neutral')], 43, 16, 7, limb='weapon')

    # the counter stance: the blade stands up by the far shoulder, nothing moves but the breath. 52
    ward = at(G, r=(-0.22, 1.3, 0.36), d=[0.08, 0.96, 0.26], lp=-0.42, hips=[0, 0.8, -0.06], hr=[-8, 2, 0], ch=[-4, -3, 0], hd=[0, 8, 0])
    c['sig1'] = seq([(0, G), (5, at(ward, r=(-0.22, 1.33, 0.36)), 'snap', 'angry'), (11, ward, 'io'), (30, at(ward, hips=[0, 0.788, -0.065]), 'io'),
                     (44, ward, 'io'), (52, G, 'io', 'neutral')], 52, expr='neutral', look=0.4, fade=0.05)

    # the frost field: the naginata goes up and its butt is driven into the ground. 20/2/20
    lifted = at(G, r=(-0.25, 1.52, 0.46), d=[0.02, 1, 0.1], lp=-0.4, hips=[0, 0.9, -0.02], hr=[0, -4, 0], sp=[0, -6, 0], ch=[0, -8, 0])
    slam = at(G, r=(-0.26, 1.05, 0.55), d=[0.02, 1, 0.12], lp=-0.36, hips=[0, 0.68, 0.04], hr=[0, 18, 0], sp=[0, 12, 0], ch=[0, 8, 0], hd=[0, 10, 0])
    c['sig2'] = seq([(0, G), (12, lifted, 'io', 'angry'), (16, at(lifted, hips=[0, 0.92, -0.02]), 'out'), (20, slam, 'acc', 'shout'),
                     (23, at(slam, hips=[0, 0.65, 0.05]), 'out'), (32, slam, 'io'), (42, G, 'io', 'neutral')], 42, 20, 2, limb='weapon', look=0.3)

    # finisher: one long step and the whole diagonal, from over the near shoulder to the far knee. 20/11/30
    up = at(G, r=(-0.26, 1.66, 0.3), d=[-0.2, 0.86, -0.46], lp=-0.4, hips=[0, 0.9, -0.06], hr=[-20, -2, 0], ch=[-10, -6, 0], hd=[0, 8, 0],
            R=dict(e=[-1, -0.2, 0.2]), fr=dict(p=[-0.13, 0.1, 0.5], pitch=10))
    mid = at(up, r=(-0.24, 1.46, 0.72), d=[-0.08, 0.5, 0.86], lp=-0.42, hips=[0, 0.82, 0.14], hr=[0, 10, 0], fr=dict(p=[-0.13, 0.08, 0.72], pitch=0))
    down = at(mid, r=(-0.3, 1.04, 0.72), d=[0.14, -0.5, 0.85], lp=-0.42, hips=[0, 0.66, 0.28], hr=[10, 24, 0], sp=[2, 14, 0], ch=[4, 8, 0],
              fr=dict(p=[-0.14, 0, 0.86], pitch=0), fl=dict(p=[0.2, 0, -0.3], pitch=40, yaw=44))
    c['finisher'] = seq([(0, G), (11, up, 'io'), (15, at(up, r=(-0.27, 1.7, 0.28)), 'io'), (18, mid, 'in', 'shout'), (20, down, 'lin', 'shout'),
                         (31, at(down, r=(-0.3, 1.0, 0.72), d=[0.14, -0.56, 0.82], hips=[0, 0.64, 0.29]), 'out'),
                         (46, at(G, r=(-0.2, 1.1, 0.46), d=[0.06, 0.06, 1], hips=[0, 0.8, 0.1]), 'io'), (61, G, 'io', 'neutral')], 61, 20, 11, limb='weapon')

    # flurry: the point goes in high, middle, low, each from a hand's width back. A loop of 94.
    def stab(h, d, hips):
        return at(G, r=(-0.24, h, 0.68), d=d, lp=-0.48, hips=[0, hips, 0.18], hr=[10, 8, 0], ch=[6, 4, 0])

    def back(h):
        return at(G, r=(-0.22, h, 0.34), d=[0.1, 0.08, 1], lp=-0.42, hips=[0, 0.82, 0.02], hr=[-12, 6, 0])
    keys = [(0, back(1.25))]
    t = 0
    for i, (h, d, y) in enumerate([(1.46, [0.1, 0.12, 0.99], 0.82), (1.2, [0.14, 0.0, 0.99], 0.78), (1.0, [0.12, -0.3, 0.95], 0.72)] * 2):
        keys += [(t + 7, stab(h, d, y), 'acc', 'shout'), (t + 15, back(min(1.3, h + 0.05)), 'io')]
        t += 15
    keys.append((94, back(1.25), 'io'))
    c['flurry'] = seq(keys, 94, expr='angry', look=0.3, limb='weapon', loop=True, fade=0.12)

    # the charge before ZETTAI: the blade is laid back along the side, the breath goes out, the head comes down. 132
    low = at(G, r=(-0.47, 0.98, 0.1), d=[-0.36, -0.2, -0.91], lp=-0.44, hips=[0, 0.68, -0.02], hr=[-20, 14, 0], sp=[-6, 10, 0], ch=[-8, 6, 0], hd=[0, 14, 0])
    c['ultCharge'] = seq([(0, G), (18, low, 'io', 'closed'), (36, at(low, hips=[0, 0.665, -0.03], hd=[0, 18, 0]), 'io', 'closed'),
                          (90, at(low, hips=[0, 0.69, -0.02]), 'io', 'closed'), (132, low, 'io', 'angry')], 132, expr='closed', look=0.2, fade=0.08)

    # ultSlam: up with it and down behind the point. 25/18/36
    crouch = at(G, r=(-0.2, 1.1, 0.4), d=[0.04, 0.5, 0.86], lp=-0.44, hips=[0, 0.6, 0.0], hr=[-10, 20, 0])
    high = at(G, r=(-0.3, 1.66, 0.4), d=[0.04, 0.9, 0.42], lp=-0.36, hips=[0, 0.96, 0.04], hr=[-14, -6, 0], ch=[-8, -10, 0], fr=dict(p=[-0.12, 0.14, 0.4], pitch=30))
    drive = at(G, r=(-0.3, 1.0, 0.66), d=[0.08, -0.6, 0.8], lp=-0.42, hips=[0, 0.58, 0.24], hr=[-6, 28, 0], sp=[-2, 16, 0], ch=[-2, 8, 0], fr=dict(p=[-0.14, 0, 0.8], pitch=0))
    c['ultSlam'] = seq([(0, G), (10, crouch, 'io'), (19, high, 'out', 'shout'), (25, drive, 'acc', 'shout'), (43, at(drive, hips=[0, 0.57, 0.25]), 'out'),
                        (60, at(G, r=(-0.2, 1.1, 0.46), d=[0.06, 0.1, 0.99], hips=[0, 0.78, 0.1]), 'io'), (79, G, 'io', 'neutral')], 79, 25, 18, limb='weapon')

    # the super: the shaft drawn back to the hip and held (loop), then run out to its full length and held
    coil = at(G, r=(-0.3, 1.14, 0.14), d=[0.08, 0.04, 1], lp=-0.4, hips=[0, 0.72, -0.1], hr=[-28, 10, 0], sp=[-6, 6, 0], ch=[-8, 4, 0], hd=[0, 10, 0])

    def gather(t):
        u = sin(TAU * t)
        return mix(coil, at_coil2, 0.5 - 0.5 * cos(TAU * t))
    at_coil2 = at(coil, r=(-0.3, 1.12, 0.1), hips=[0, 0.7, -0.11])
    c['beamCharge'] = loop(lambda t: mix(coil, at_coil2, 0.5 - 0.5 * cos(TAU * t)), 1.0)
    out = at(G, r=(-0.24, 1.32, 0.74), d=[0.14, 0.02, 0.99], lp=-0.5, hips=[0, 0.72, 0.24], hr=[12, 12, 0], sp=[2, 6, 0], ch=[6, 4, 0], fr=dict(p=[-0.13, 0, 0.84], pitch=0))
    c['beamFire'] = seq([(0, coil), (7, out, 'acc', 'shout'), (45, at(out, hips=[0, 0.71, 0.23]), 'io', 'shout'), (85, out, 'io', 'angry'),
                         (110, G, 'io', 'neutral')], 110, 7, 78, limb='weapon', look=0.2)

    # throw: the shaft goes across their chest, the hips turn under it, and they go over and away. Grab at 6, gone at 26.
    bar = at(G, r=(-0.29, 1.34, 0.68), d=[-1, 0.04, 0.02], lp=-0.52, hips=[0, 0.8, 0.18], hr=[-4, 10, 0], sp=[0, 6, 0], ch=[0, 4, 0], hd=[0, 2, 0],
             fr=dict(p=[-0.14, 0, 0.62], pitch=0))
    loaded = at(bar, r=(-0.33, 1.2, 0.56), d=[-0.96, -0.2, 0.2], hips=[0, 0.68, 0.14], hr=[24, 16, 0], sp=[8, 10, 0], ch=[10, 6, 0])
    over = at(bar, r=(-0.28, 1.52, 0.56), d=[-0.9, 0.42, 0.14], hips=[0, 0.86, 0.1], hr=[-30, -4, 0], sp=[-8, -6, 0], ch=[-12, -8, 0])
    cast = at(bar, r=(-0.34, 1.1, 0.66), d=[-0.86, -0.5, 0.1], hips=[0, 0.66, 0.24], hr=[-44, 24, 0], sp=[-10, 14, 0], ch=[-14, 8, 0])
    c['throw'] = seq([(0, G), (7, bar, 'acc', 'angry'), (13, loaded, 'io'), (21, over, 'io', 'shout'), (27, cast, 'acc', 'shout'), (34, at(cast, hips=[0, 0.64, 0.25]), 'out'),
                      (48, G, 'io', 'neutral')], 48, 7, 5, limb='weapon', look=0.4)

    # getting up, slowly: off the back onto one knee, the butt finds the ground, and climbs the shaft. 57
    down = at(G, r=(-0.46, 0.8, 0.14), d=[-0.2, 0.5, 0.84], two=0, hips=[0, 0.34, -0.16], hr=[0, -34, 0], sp=[0, -8, 0], ch=[0, 6, 0], hd=[0, 14, 0],
              L=dict(p=[0.4, -0.85, -0.3], e=[1, 0, -0.5], palm=[0, -1, 0], c=0.2), fr=dict(p=[-0.2, 0, 0.42]), fl=dict(p=[0.22, 0, 0.3]))
    knee = at(G, r=(-0.34, 1.0, 0.46), d=[0.0, 1, 0.04], two=0, hips=[0, 0.46, -0.04], hr=[0, 16, 0], sp=[0, 14, 0], ch=[0, 6, 0], hd=[0, 24, 0],
              L=dict(p=[0.14, -0.86, 0.3], e=[1, 0, -0.5], palm=[0, -1, 0], c=0.3), fr=dict(p=[-0.14, 0, -0.34], pitch=60), fl=dict(p=[0.14, 0, 0.36]))
    push = at(knee, r=(-0.34, 1.06, 0.46), hips=[0, 0.62, 0.02], hr=[0, 24, 0], hd=[0, 14, 0], fr=dict(p=[-0.16, 0, -0.26], pitch=34))
    stand = at(G, r=(-0.34, 1.16, 0.42), d=[0.02, 1, 0.08], two=0, hips=[0, 0.84, 0.0], hd=[0, 8, 0],
               L=dict(p=[0.2, -0.88, 0.05], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.4))
    c['getup'] = seq([(0, down, 'io', 'hurt'), (14, knee, 'io', 'closed'), (26, at(knee, hips=[0, 0.45, -0.04], hd=[0, 28, 0]), 'io', 'closed'),
                      (36, push, 'in', 'angry'), (48, stand, 'out'), (57, G, 'io', 'neutral')], 57, expr='angry', look=0.3, plant=True, fade=0.1, then='idle')

    # intro: standing behind the planted blade, eyes closed; one breath, the eyes open, both hands take it. 126
    stood = at(G, r=(-0.34, 1.12, 0.36), d=[0.02, 1, 0.06], two=0, hips=[0, 0.9, 0], hr=[-14, 0, 0], sp=[0, -2, 0], hd=[0, 10, 0],
               L=dict(p=[0.12, -0.92, -0.06], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.4), fr=dict(p=[-0.12, 0, 0.14], yaw=10, pitch=2), fl=dict(p=[0.14, 0, -0.1], yaw=40, pitch=4))
    c['intro'] = seq([(0, stood, 'io', 'closed'), (50, at(stood, hips=[0, 0.912, 0], ch=[0, -5, 0], hd=[0, 6, 0]), 'io', 'closed'),
                      (72, at(stood, hips=[0, 0.89, 0], hd=[0, 2, 0]), 'io', 'neutral'), (90, at(G, r=(-0.26, 1.4, 0.4), d=[0.06, 0.8, 0.6], hips=[0, 0.89, 0]), 'io'),
                      (108, at(G, r=(-0.14, 1.0, 0.5), d=[0.08, -0.14, 0.98], hips=[0, 0.82, 0.04]), 'in', 'angry'), (126, G, 'io', 'neutral')],
                     126, expr='neutral', look=0.4, fade=0.14, then='idle')

    # dashing in: low and flat, the blade back along the near side
    rush = at(G, r=(-0.46, 1.0, 0.1), d=[-0.36, 0.0, -0.93], two=0, hips=[0, 0.72, 0.06], hr=[0, 30, 0], sp=[0, 12, 0], ch=[0, 6, 0], hd=[0, 0, 0],
              R=dict(e=[-1, -0.2, -0.8]), L=dict(p=[0.2, -0.6, -0.55], e=[1, 0, -0.5], palm=[-1, 0, 0], c=0.3), fr=dict(p=[-0.15, 0.1, -0.4], pitch=50), fl=dict(p=[0.12, 0.02, 0.45], pitch=0))
    rush_c = loop(lambda t: pose(rush, hips=[rush[HIPS], rush[HIPS + 1] + 0.012 * sin(TAU * t / 0.4), rush[HIPS + 2]]), 24 / 60)
    rush_c['plant'] = False
    c['rushDash'] = rush_c

    # won: one shake of the blade, it goes to rest upright, eyes go up into the snow
    flick_w = at(G, r=(-0.56, 1.02, 0.3), d=[-0.6, -0.34, 0.72], two=0, hips=[0, 0.86, 0], hr=[-10, 4, 0], hd=[0, 8, 0], R=dict(e=[-0.6, -0.4, -1]),
                 L=dict(p=[0.2, -0.9, 0.0], e=[0.6, 0, -1], palm=[-1, 0, 0], c=0.4))
    rest = at(flick_w, r=(-0.4, 0.92, 0.16), d=[0.0, 1, 0.04], hips=[0, 0.9, 0], hr=[-18, -2, 0], sp=[-4, -2, 0], hd=[-10, -4, 0], R=dict(e=[-0.4, -0.2, -1]))
    gaze = at(rest, hips=[0, 0.908, 0], ch=[-6, -5, 0], hd=[-16, -20, 0])
    c['win'] = seq([(0, G), (16, at(G, r=(-0.3, 1.4, 0.4), d=[-0.16, 0.9, 0.4], hips=[0, 0.89, 0]), 'io'), (26, flick_w, 'acc', 'neutral'), (48, at(flick_w, hips=[0, 0.855, 0]), 'io'),
                    (82, rest, 'io', 'closed'), (120, gaze, 'io', 'closed'), (156, at(rest, hd=[-14, -16, 0]), 'io', 'smirk')], 156, expr='neutral', look=0.0, fade=0.15)

    # the double ultimate
    c['dualCharge'] = seq([(0, G), (16, low, 'io', 'angry'), (40, at(low, hips=[0, 0.66, -0.03]), 'io', 'angry')], 40, expr='angry', look=0.4)
    push_a = at(G, r=(-0.26, 1.32, 0.52), d=[0.14, 0.52, 0.84], lp=-0.46, hips=[0, 0.7, -0.02], hr=[0, 20, 0], sp=[0, 10, 0], ch=[0, 6, 0],
                fr=dict(p=[-0.16, 0, 0.42], pitch=0), fl=dict(p=[0.22, 0, -0.46], pitch=40, yaw=46))
    push_b = at(push_a, r=(-0.28, 1.28, 0.55), hips=[0, 0.67, 0.02], hr=[0, 25, 0], hd=[0, 8, 0])
    c['dualLock'] = loop(lambda t: mix(push_a, push_b, 0.5 - 0.5 * cos(TAU * t * 2 / 2.1667)), 130 / 60)
    fa = at(G, r=(-0.3, 1.2, 0.4), d=[0.1, 0.6, 0.8], lp=-0.4, hips=[0, 0.95, 0], hr=[-10, 20, 0], fr=dict(k=[-0.14, -0.6, 0.2], pitch=30, knee=[0, 0, 1]), fl=dict(k=[0.16, -0.7, -0.2], pitch=50, knee=[0, 0, 1]))
    fb = at(fa, r=(-0.33, 1.24, 0.36), hr=[-10, 26, 0], hips=[0, 0.93, 0])
    dual_fall = loop(lambda t: mix(fa, fb, 0.5 - 0.5 * cos(TAU * t / 1.1667)), 70 / 60)
    dual_fall['plant'] = False
    c['dualFall'] = dual_fall
    land = at(G, r=(-0.34, 1.05, 0.55), d=[0.1, 0.2, 0.97], lp=-0.44, hips=[0, 0.55, 0.02], hr=[0, 20, 0], sp=[0, 10, 0], ch=[0, 4, 0], hd=[0, 6, 0],
              fr=dict(p=[-0.2, 0, 0.5], pitch=0), fl=dict(p=[0.24, 0, -0.3], pitch=40))
    c['dualLand'] = seq([(0, fa), (6, land, 'acc', 'angry'), (16, at(land, hips=[0, 0.5, 0.05]), 'out'), (40, G, 'io', 'neutral')], 40, expr='angry', look=0.4)


def moves():
    c = {}
    going(c)
    normals(c)
    air(c)
    ultimate(c)
    shared_clips(c)
    return c
