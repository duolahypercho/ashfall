# The clips between standing and moving, per fighter, for matcher.gd: -> ../locomotion.glb + locomotion.json.
#   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P godot/fighters/anim/source/locomotion.py
# Each fighter's own idle, walk, run and crouch are read (from moves/<id>.py where the animator wrote one, else from
# variants.py) and the transitions are built between them, shaped by the fighter's habits in STYLE.
# Every clip carries `root`: the ground speed (m/s of the 1.80 m build, + forward) it was made for, at its ends and through it.
import importlib, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, 'moves'))
sys.dont_write_bytecode = True
from bake import *
import variants

IDS = ['raiken', 'enma', 'gozan', 'kuroha', 'seiran', 'hisame', 'wukong', 'lingyu', 'hitman', 'jackpot']
# start, stop, skid: seconds. dip: how far the hips drop before pushing. lean: degrees into the move. rock: how far the body
# carries past on a stop (degrees). bob: vertical life. sway: hips sideways. lift: foot height of the little steps.
STYLE = {
    'raiken':  dict(start=0.26, stop=0.30, skid=0.44, dip=0.06, lean=9, rock=7, bob=0.020, sway=0.03, lift=0.07),
    'enma':    dict(start=0.46, stop=0.62, skid=0.80, dip=0.10, lean=12, rock=12, bob=0.040, sway=0.05, lift=0.10, heavy=True),
    'gozan':   dict(start=0.54, stop=0.72, skid=0.92, dip=0.09, lean=10, rock=10, bob=0.045, sway=0.06, lift=0.09, heavy=True),
    'kuroha':  dict(start=0.20, stop=0.24, skid=0.38, dip=0.05, lean=11, rock=4, bob=0.012, sway=0.01, lift=0.12, peck=True),
    'seiran':  dict(start=0.30, stop=0.38, skid=0.50, dip=0.05, lean=7, rock=6, bob=0.014, sway=0.07, lift=0.08),
    'hisame':  dict(start=0.32, stop=0.34, skid=0.46, dip=0.015, lean=4, rock=2, bob=0.0, sway=0.01, lift=0.035),
    'wukong':  dict(start=0.22, stop=0.30, skid=0.44, dip=0.12, lean=10, rock=10, bob=0.055, sway=0.04, lift=0.16, spring=True),
    'lingyu':  dict(start=0.38, stop=0.46, skid=0.56, dip=0.012, lean=3, rock=3, bob=0.004, sway=0.025, lift=0.03),
    'hitman':  dict(start=0.24, stop=0.24, skid=0.40, dip=0.025, lean=5, rock=2, bob=0.008, sway=0.01, lift=0.05),
    'jackpot': dict(start=0.18, stop=0.28, skid=0.46, dip=0.07, lean=12, rock=11, bob=0.045, sway=0.06, lift=0.11, spring=True),
}


def smooth(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3 - 2 * x)


def bell(x): return math.sin(math.pi * min(1.0, max(0.0, x)))


sets_ = variants.all_sets()


def own_sets(fid):
    out = dict(sets_[''])
    if fid == 'gozan': out.update(sets_['enma'])
    out.update(sets_.get(fid, {}))
    try:                                        # read only: whatever the animator has that builds
        out.update(importlib.import_module(fid).moves())
    except Exception as e:
        print('locomotion: moves/%s.py not used (%s)' % (fid, e))
    return out


def at(c, x):
    """A pose of a clip: seconds for a loop, 0..1 of the cycle for a gait, its first key otherwise."""
    if c['cyc']: return list(c['cyc'](x))
    return list(c['keys'][0][1])


def clips_of(fid):
    s = STYLE[fid]
    own = own_sets(fid)
    idle, walk_f, walk_b, run, crouch = (own[n] for n in ('idle', 'walkF', 'walkB', 'run', 'crouch'))
    g = at(idle, 0.0)
    low = at(crouch, 0.0)
    out = {}
    lead, rear = (FL, FR) if g[FL + 2] >= g[FR + 2] else (FR, FL)
    # a crouch made on the other stance would swap the feet through each other: keep this stance's feet then
    if (low[FL + 2] - low[FR + 2]) * (g[FL + 2] - g[FR + 2]) < 0 or abs(low[FL] - low[FR]) < 0.26:
        for f in (FL, FR): low[f:f + 14] = g[f:f + 14]

    def add(name, dur, frame, root, **o):
        o.setdefault('fade', 0.1); o.setdefault('look', 0.8)
        c = clip(cyc=frame, dur=dur, **o)
        n = int(round(dur * FPS))
        c['root'] = [round(root(i / FPS / dur if dur else 0.0), 3) for i in range(n + 1)]
        c['step'] = 2
        out[name] = c

    def shape(p, x, direction, k=1.0):
        """The habits, on top of a blend, over the clip's own time x 0..1."""
        if s.get('peck'): p[HD + 1] += 16 * bell(x * 2 % 1.0) * k; p[HIPS + 2] += 0.02 * bell(x * 2 % 1.0) * k
        if s.get('spring'): p[HIPS + 1] += s['bob'] * bell((x - 0.45) / 0.55) * k
        p[HIPS] += s['sway'] * math.sin(math.tau * x) * 0.5 * k
        p[HR + 2] += s['sway'] * 60 * math.sin(math.tau * x) * k
        return apart(p)

    def apart(p, by=0.15):
        """Shins pass each other, never through: each foot keeps to its own side in any blend or step."""
        p[FR] = min(p[FR], -by); p[FL] = max(p[FL], by)
        return p

    # ---- start: weight back and down, the push, into the walk by distance covered ----------------------------------
    for name, walk, direction in (('startF', walk_f, 1.0), ('startB', walk_b, -1.0)):
        T = s['start'] * (1.0 if direction > 0 else 0.92)
        v, cycle = walk['speed'], walk['cycle']
        u0 = 0.02 if direction > 0 else 0.3

        def frame(t, walk=walk, direction=direction, T=T, v=v, cycle=cycle, u0=u0):
            x = t / T
            u = (u0 + direction * v * t / cycle) % 1.0
            p = mix(g, at(walk, u), smooth(x * 1.15))
            anti = bell(x / 0.6)
            p[HIPS + 1] -= s['dip'] * anti
            p[HIPS + 2] -= direction * 0.035 * bell(x / 0.4)            # the hips hang back a moment, then go
            lean = direction * s['lean'] * bell((x - 0.1) / 0.9)
            p[SP + 1] += lean * 0.45; p[CH + 1] += lean * 0.55; p[HD + 1] -= lean * 0.5
            return shape(p, x, direction, 0.7)

        add(name, T, frame, lambda x, v=v, d=direction: d * v)

    # ---- stop: the last stride dies, the weight carries past and comes back ------------------------------------------
    for name, walk, direction in (('stopF', walk_f, 1.0), ('stopB', walk_b, -1.0)):
        T = s['stop']
        v, cycle = walk['speed'], walk['cycle']

        def frame(t, walk=walk, direction=direction, T=T, v=v, cycle=cycle):
            x = t / T
            left = max(0.0, 1.0 - x / 0.55)
            covered = v * T * 0.55 * (1 - left * left) / 2
            u = (0.25 + direction * covered / cycle) % 1.0
            p = mix(at(walk, u), g, smooth(x / 0.7))
            past = math.sin(math.pi * min(1.0, x / 0.55)) - 0.35 * bell((x - 0.55) / 0.45)
            p[HIPS + 2] += direction * 0.05 * past
            p[HIPS + 1] -= s['dip'] * 0.8 * bell(x / 0.75)
            p[SP + 1] += direction * s['rock'] * 0.5 * past; p[CH + 1] += direction * s['rock'] * 0.5 * past; p[HD + 1] -= direction * s['rock'] * 0.3 * past
            for h in (HRH, HL): p[h + 2] += direction * 0.06 * past          # hands arrive after the body
            if fid == 'wukong': p[HRH] -= 0.24 * bell(x)
            return shape(p, x, direction, 0.5)

        add(name, T, frame, lambda x, v=v, d=direction: d * v * max(0.0, 1.0 - x / 0.55))

    # ---- turn around: the rules flip the facing at once; the body comes round after it --------------------------------
    # The whole stance starts turned about the ball of the leading foot and comes round: that foot pivots where it is, the
    # other lifts and steps about it. Hips and both legs turn together, so the knees never pass through the same place.
    T = s['start'] * 1.2
    px, pz = g[lead], g[lead + 2]

    def about(x_, z_, deg):
        c_, s_ = math.cos(math.radians(deg)), math.sin(math.radians(deg))
        dx, dz = x_ - px, z_ - pz
        return px + dx * c_ + dz * s_, pz - dx * s_ + dz * c_

    def turn(t):
        x = t / T
        p = list(g)
        a = 75 * (1.0 - smooth(x / 0.8))
        late = 1.0 - smooth((x - 0.15) / 0.8)
        for f in (FL, FR): p[f + 3] += a
        p[rear], p[rear + 2] = about(g[rear], g[rear + 2], a)
        p[rear + 1] += s['lift'] * bell(x / 0.75)
        p[lead + 4] += 14 * bell(x / 0.8)                      # up on the ball to pivot
        p[HIPS], p[HIPS + 2] = about(g[HIPS], g[HIPS + 2], a)
        p[HR] += a
        p[SP] += 8 * late; p[CH] += 12 * late; p[HD] -= a * 0.7          # the eyes are on the opponent before the hips are
        p[HIPS + 1] -= s['dip'] * 0.7 * bell(x)
        c_, s_ = math.cos(math.radians(a)), math.sin(math.radians(a))          # arms and weapon come round with the trunk
        for o in (HRH, HRH + 3, HRH + 6, HL, HL + 3, HL + 6, WR, WL):
            vx, vz = p[o], p[o + 2]
            p[o], p[o + 2] = vx * c_ + vz * s_, vz * c_ - vx * s_
        return p

    if fid not in ('enma', 'gozan'):          # their animator made their own
        add('turn', T, turn, lambda x: 0.0)

    # ---- walk to run: the lean builds, the stride opens ----------------------------------------------------------------
    T = s['start'] * 1.2
    vw, cw = walk_f['speed'], walk_f['cycle']
    vr, cr = run['speed'], run['cycle']

    def travelled(t): return vw * t + (vr - vw) * t * (t / T) * 0.5

    def mismatch(o):
        total = 0.0
        for i in range(9):
            t = T * i / 8
            a, b = at(walk_f, (0.02 + travelled(t) / cw) % 1.0), at(run, (o + travelled(t) / cr) % 1.0)
            total += abs(a[FL + 2] - b[FL + 2]) + abs(a[FR + 2] - b[FR + 2]) + 2.0 * abs((a[FL + 2] - a[FR + 2]) - (b[FL + 2] - b[FR + 2]))
        return total
    phase = min((i / 24.0 for i in range(24)), key=mismatch)

    def to_run(t):
        x = t / T
        d = travelled(t)
        p = mix(at(walk_f, (0.02 + d / cw) % 1.0), at(run, (phase + d / cr) % 1.0), smooth(x))
        p[HIPS + 1] -= s['dip'] * bell(x / 0.7)
        p[CH + 1] += s['lean'] * 0.7 * bell(x); p[HD + 1] -= s['lean'] * 0.4 * bell(x)
        return apart(p, 0.18)

    add('walkToRun', T, to_run, lambda x: vw + (vr - vw) * smooth(x))

    # ---- run to stop: brake on the lead foot, lean back against the slide, settle --------------------------------------
    T = s['skid']
    brake = pose(g, hips=[g[HIPS], g[HIPS + 1] - 0.17 - s['dip'], g[HIPS + 2] - 0.14], hr=[g[HR], -14, 0], sp=[0, -8, 0], ch=[0, -6, 0], hd=[0, 14, 0])
    brake[FL] = max(g[FL], 0.18); brake[FR] = min(g[FR], -0.18)
    brake[lead + 2] = 0.50; brake[lead + 4] = -16; brake[lead + 1] = 0.0
    brake[rear + 2] = -0.34; brake[rear + 4] = 26; brake[rear + 1] = 0.0
    if g[TWO] < 0.5:          # hands free of each other may fly out; two on one shaft stay where the grip is
        brake[HL] += 0.12; brake[HL + 1] += 0.1; brake[HRH] -= 0.12; brake[HRH + 2] -= 0.1

    def skid(t):
        x = t / T
        u = (0.02 + vr * min(t, T * 0.2) / cr) % 1.0
        if x < 0.42: p = mix(at(run, u), brake, smooth(x / 0.42))
        elif x < 0.6: p = list(brake); p[HIPS + 1] -= 0.02 * bell((x - 0.42) / 0.18)
        else:
            p = mix(brake, g, smooth((x - 0.6) / 0.4))
            p[CH + 1] += s['rock'] * bell((x - 0.6) / 0.4)
            p[lead + 1] += s['lift'] * 0.8 * bell((x - 0.6) / 0.35)          # the braced foot steps back under
        p[HRH + 2] += 0.14 * bell(x / 0.85); p[HL + 2] += 0.08 * bell(x / 0.85)          # hands carried clear of the chest
        if fid == 'wukong': p[HRH] -= 0.22 * bell(x)
        if fid == 'hitman':          # both hands stay on the rifle as he stands with it: only the legs and hips brake
            p[HRH:HRH + 12] = g[HRH:HRH + 12]; p[HL:HL + 12] = g[HL:HL + 12]; p[WR:WL] = g[WR:WL]; p[HR:HD + 3] = g[HR:HD + 3]; p[HRH + 2] += 0.1; p[HL + 2] += 0.08
        return apart(p, 0.16)

    add('runStop', T, skid, lambda x: vr * max(0.0, 1.0 - x / 0.55) ** 1.5, fade=0.08)

    # ---- down into the crouch and up out of it -------------------------------------------------------------------------
    T = 0.12 + s['stop'] * 0.45

    def down(t):
        x = t / T
        p = mix(g, low, smooth(x / 0.75))
        p[HIPS + 1] -= 0.035 * bell((x - 0.4) / 0.6) * (1.6 if s.get('heavy') or s.get('spring') else 1.0)
        p[SP + 1] += s['rock'] * 0.8 * bell(x); p[HD + 1] -= s['rock'] * 0.5 * bell(x)
        p[HRH + 2] += 0.12 * bell(x); p[HRH + 1] += 0.04 * bell(x / 0.6); p[HL + 1] += 0.05 * bell(x / 0.6)    # the hands stay up a moment while the hips drop
        return apart(p, 0.14)

    def up(t):
        x = t / T
        p = mix(low, g, smooth(x / 0.8))
        p[HIPS + 1] += 0.025 * bell((x - 0.6) / 0.4)
        p[CH + 1] += s['rock'] * 0.8 * bell(x / 0.7)                        # chest down to drive the legs, then up
        for h in (HRH, HL): p[h + 1] -= 0.05 * bell(x / 0.7)
        if fid == 'hisame':          # the shaft stays clear of the hips as they come up
            for i in (HRH, HL): p[i + 1] += 0.2 * bell(x / 0.9); p[i + 2] += 0.08 * bell(x / 0.9)
        return apart(p, 0.14)

    add('crouchIn', T, down, lambda x: 0.0, fade=0.06)
    add('crouchOut', T * 1.1, up, lambda x: 0.0, fade=0.06)

    # ---- a small adjusting step: lead foot, then the rear one follows ---------------------------------------------------
    T = s['start'] * 1.4

    def shuffle(t):
        x = t / T
        p = list(g)
        lead = FL if g[FL + 2] > g[FR + 2] else FR
        rear = FR if lead == FL else FL
        for f, x0 in ((lead, 0.0), (rear, 0.45)):
            y = (x - x0) / 0.5
            p[f + 1] += s['lift'] * 0.6 * bell(y)
            p[f + 2] += 0.07 * (bell(y) if x < 0.95 else 0.0)
        p[HIPS + 1] -= s['dip'] * 0.5 * bell(x)
        p[HIPS] += s['sway'] * bell(x * 2) * (1 if lead == FR else -1)
        return shape(p, x, 1.0, 0.4)

    add('shuffle', T, shuffle, lambda x: 0.0)
    return out


sets = {fid: clips_of(fid) for fid in IDS}
raw = []
library, _ = bake(sets, export_actions=False, raw=raw)
for fid in IDS:
    for name, c in sets[fid].items(): library[fid + '/' + name]['root'] = c['root']
write_json(os.path.join(OUT, 'locomotion.json'), library)
target = os.path.join(OUT, 'locomotion.glb')
if not os.path.exists(target + '.import'):          # same import settings as the library: nothing compressed away
    src = open(os.path.join(OUT, 'library.glb.import')).read()
    open(target + '.import', 'w').write('[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[params]\n' + src.split('[params]')[1])
write_glb(target, raw)
print('locomotion: %d clips  %.0f s' % (len(library), time.time() - T0))
