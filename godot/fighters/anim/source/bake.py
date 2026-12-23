# The bake: clips -> glTF actions + JSON. Used by build_anims.py (the shared library) and build_moves.py (one fighter).
#
# The library build makes: rig.blend   the control rig (IK and pole controls, one Action per clip with the key poses and strike/recover
#                    markers), the deform armature with the baked Actions, the mannequin and stick stand-ins
#        ../library.glb   deform armature, mannequin, baked clips
#        ../library.json  timing and flags per clip
import bpy, sys, os, json, math, time
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
from poses import *
import rig, mannequin
from rig import BONES, IDX, REST, PARENT, SIDES, NAMES, V

OUT = os.path.dirname(HERE)
T0 = time.time()


def bl(v): return Vector((v[0], -v[2], v[1]))          # body -> Blender (Z up, facing -Y)


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = FPS


def new_armature(name, bones):
    """bones: [(name, parent, head, tail)] in Blender coordinates."""
    data = bpy.data.armatures.new(name)
    ob = bpy.data.objects.new(name, data)
    scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode='EDIT')
    made = {}
    for n, parent, head, tail in bones:
        b = data.edit_bones.new(n)
        b.head = head; b.tail = tail; b.roll = 0
        if parent: b.parent = made[parent]
        made[n] = b
    bpy.ops.object.mode_set(mode='OBJECT')
    return ob


# ---- the deform armature: every bone points up, so every exported rest rotation is identity ----------------------------
deform = new_armature('Armature', [(n, p, bl(pos), bl(pos) + Vector((0, 0, 0.03))) for n, p, pos in BONES])

# ---- the mannequin --------------------------------------------------------------------------------------------------
m = mannequin.build()
mesh = bpy.data.meshes.new('Mannequin')
mesh.from_pydata([bl(c) for c in m.co], [], m.faces)
for name, col in (('suit', (0.05, 0.07, 0.14, 1)), ('skin', (0.55, 0.33, 0.24, 1)), ('accent', (0.02, 0.02, 0.03, 1))):
    mat = bpy.data.materials.new(name); mat.diffuse_color = col; mesh.materials.append(mat)
for poly, mi in zip(mesh.polygons, m.mats):
    poly.material_index = mi; poly.use_smooth = True
mesh.validate()
body = bpy.data.objects.new('Mannequin', mesh)
scene.collection.objects.link(body)
groups = {n: body.vertex_groups.new(name=n) for n in NAMES}
for i, w in enumerate(m.weights):
    for bone, v in w.items():
        if v > 0.001: groups[bone].add([i], v, 'REPLACE')
body.parent = deform
body.modifiers.new('Armature', 'ARMATURE').object = deform

# ---- the control rig ------------------------------------------------------------------------------------------------
UP = Vector((0, 0, 0.06))
BACK = Vector((0, 0.06, 0))          # a bone pointing +Y with no roll has the armature's own axes: channels read directly
ctl = []


def add(n, parent, head, tail=None): ctl.append((n, parent, head, head + BACK if tail is None else tail))


R = lambda n: bl(REST[IDX[n]])
add('hips', None, R('hips')); add('spine', 'hips', R('spine')); add('chest', 'spine', R('chest'))
add('neck', 'chest', R('neck')); add('head', 'neck', R('head'))
for s in ('L', 'R'):
    add('clav_' + s, 'chest', R('clavicle' + s), R('upperArm' + s))
    elbow = R('foreArm' + s) + Vector((0, 0.012, 0))          # a slight bend, so the solver knows which way
    add('ua_' + s, 'clav_' + s, R('upperArm' + s), elbow)
    add('fa_' + s, 'ua_' + s, elbow, R('hand' + s))
    add('sh_' + s, None, R('upperArm' + s))                    # follows the shoulder, never turns
    add('hand_' + s, 'sh_' + s, R('upperArm' + s))
    add('elbow_' + s, 'sh_' + s, R('upperArm' + s))
    knee = R('shin' + s) + Vector((0, -0.012, 0))
    add('th_' + s, 'hips', R('thigh' + s), knee)
    add('sn_' + s, 'th_' + s, knee, R('foot' + s))
    add('foot_' + s, None, Vector((0, 0, 0)))                  # location = the ball of the foot
    add('ankle_' + s, 'foot_' + s, -bl(SIDES[0 if s == 'L' else 1].toe_rel))
control = new_armature('Rig', ctl)
pb = control.pose.bones
for n in ('hips', 'spine', 'chest', 'head', 'foot_L', 'foot_R'):
    pb[n].rotation_mode = 'YXZ'
control.data.bones['head'].use_inherit_rotation = False
for s in ('L', 'R'):
    c = pb['sh_' + s].constraints.new('COPY_LOCATION'); c.target = control; c.subtarget = 'clav_' + s; c.head_tail = 1.0
    for end, tgt, pole, angle in (('fa_' + s, 'hand_' + s, 'elbow_' + s, 180 if s == 'L' else 0), ('sn_' + s, 'ankle_' + s, None, 0)):
        k = pb[end].constraints.new('IK'); k.target = control; k.subtarget = tgt; k.chain_count = 2
        if pole:
            k.pole_target = control; k.pole_subtarget = pole; k.pole_angle = math.radians(angle)

# pose channel -> (bone, property, index, factor). Body (x, y, z) is Blender (x, -z, y).
CHAN = {}


def vec(o, bone, prop, k=1.0):
    CHAN[o] = (bone, prop, 0, k); CHAN[o + 1] = (bone, prop, 2, k); CHAN[o + 2] = (bone, prop, 1, -k)


def euler(o, bone):
    CHAN[o] = (bone, 'rotation_euler', 2, math.pi / 180)
    CHAN[o + 1] = (bone, 'rotation_euler', 0, math.pi / 180)
    CHAN[o + 2] = (bone, 'rotation_euler', 1, -math.pi / 180)


def prop(o, bone, name, count=1):
    pb[bone][name] = [0.0] * count if count > 1 else 0.0
    for i in range(count): CHAN[o + i] = (bone, '["%s"]' % name, i if count > 1 else 0, 1.0)


vec(HIPS, 'hips', 'location'); euler(HR, 'hips'); euler(SP, 'spine'); euler(CH, 'chest'); euler(HD, 'head')
prop(SPIN, 'hips', 'spin', 3)
for s, base, idx in (('L', HL, IDX_L), ('R', HRH, IDX_R)):
    vec(base, 'hand_' + s, 'location', SIDES[0].l1 + SIDES[0].l2); vec(base + 3, 'elbow_' + s, 'location', 0.4)
    prop(base + 6, 'hand_' + s, 'palm', 3); prop(base + 9, 'hand_' + s, 'flex'); prop(base + 10, 'hand_' + s, 'curl', 2)
    prop(idx, 'hand_' + s, 'index'); prop(idx + 1, 'hand_' + s, 'spread')
for s, base in (('L', FL), ('R', FR)):
    vec(base, 'foot_' + s, 'location'); euler(base + 3, 'foot_' + s)
    prop(base + 6, 'foot_' + s, 'toe'); prop(base + 7, 'foot_' + s, 'hipw'); prop(base + 8, 'foot_' + s, 'hipk', 3); prop(base + 11, 'foot_' + s, 'knee', 3)
prop(WR, 'hand_R', 'weapon_dir', 3); prop(WR_ON, 'hand_R', 'weapon_on'); prop(TWO, 'hand_R', 'two_hands'); prop(LPOS, 'hand_R', 'left_grip')
prop(WL, 'hand_L', 'weapon_dir', 3); prop(WL_ON, 'hand_L', 'weapon_on')
for k in range(4): prop(PROPS + 7 * k, 'hips', 'prop%d' % (k + 1), 7)
assert sorted(CHAN) == list(range(N))

INTERP = {'io': ('BEZIER', 'AUTO'), 'lin': ('LINEAR', 'AUTO'), 'in': ('QUAD', 'EASE_IN'), 'acc': ('QUAD', 'EASE_IN'), 'out': ('QUAD', 'EASE_OUT'), 'snap': ('QUART', 'EASE_OUT')}
# during startup the body arrives ahead of the hands (share of the lead): hips, spine, chest, then elbow, then fist
CHAIN = {'hips': 1.0, 'spine': 0.72, 'chest': 0.5, 'head': 0.8, 'feet': 0.45, 'elbow': 0.24, 'arms': 0.0}
DRAG = {'hips': 0.0, 'feet': 0.0, 'spine': 0.022, 'chest': 0.038, 'elbow': 0.05, 'arms': 0.066, 'head': 0.085}
# seconds each part answers late in unphased clips: a blow arrives somewhere and travels from there
ORDER = {'hitHigh': dict(head=0.0, chest=0.028, spine=0.045, hips=0.062, elbow=0.05, arms=0.07, feet=0.075),
         'hitLow': dict(hips=0.0, spine=0.012, chest=0.038, head=0.065, elbow=0.04, arms=0.055, feet=0.03),
         'hitHeavy': dict(chest=0.0, head=0.024, spine=0.02, hips=0.038, elbow=0.05, arms=0.07, feet=0.06),
         None: dict(hips=0.0, feet=0.0, spine=0.014, chest=0.028, head=0.045, elbow=0.036, arms=0.052)}


def channel_bag(action, ob):
    slot = action.slots.new(id_type='OBJECT', name=ob.name)
    layer = action.layers.new('Layer')
    strip = layer.strips.new(type='KEYFRAME')
    return slot, strip.channelbag(slot, ensure=True)


def put_curve(cb, path, index, frames, values, interp):
    fc = cb.fcurves.new(path, index=index)
    if max(values) - min(values) < 1e-7: frames, values, interp = frames[:1], values[:1], interp[:1]
    n = len(frames)
    fc.keyframe_points.add(n)
    for k, (f, v, (ip, ea)) in enumerate(zip(frames, values, interp)):
        kp = fc.keyframe_points[k]
        kp.co = (f, v); kp.interpolation = ip; kp.easing = ea
        kp.handle_left_type = 'AUTO_CLAMPED'; kp.handle_right_type = 'AUTO_CLAMPED'
    fc.update()
    return fc


def key_times(c, group, short):
    """Frame of every key for one body part: startup leads, recovery and reactions drag."""
    keys = c['keys']
    S = round(c['phases'][0] * FPS) / FPS if c['phases'] else 0.0
    active_end = (c['phases'][0] + c['phases'][1]) if c['phases'] else 1e9
    lead = min(5.0 / FPS, S * 0.42)
    order = ORDER.get(short, ORDER[None])
    out = []
    for i, k in enumerate(keys):
        t = k[0]
        if c['phases']:
            if t <= S + 1e-4:
                if abs(t - S) < 0.009: t = S
                t = t - lead * CHAIN[group] * min(1.0, t / max(S * 0.5, 1e-3))
            elif t > active_end + 0.02 and i < len(keys) - 1:
                t += DRAG[group]
        elif 0 < i < len(keys) - 1:
            t += order[group]
        f = t * FPS
        if abs(f - round(f)) < 0.05: f = float(round(f))
        if out and f <= out[-1] + 0.3: f = out[-1] + 0.3
        out.append(f)
    return out


def group_of(o):
    if o < SP: return 'hips'
    if o < CH: return 'spine'
    if o < HD: return 'chest'
    if o < HL: return 'head'
    if o < FL: return 'elbow' if (o - HL) % 12 in (3, 4, 5) else 'arms'
    if o < SPIN: return 'feet'
    if o < IDX_R: return 'hips'
    if o >= PROPS: return 'hips'          # props move exactly on their keys
    return 'arms'


def control_action(name, c, frames_total, short):
    act = bpy.data.actions.new('rig|' + name)
    act.use_fake_user = True
    slot, cb = channel_bag(act, control)
    if c['keys']:
        times = {g: key_times(c, g, short) for g in CHAIN}
        keys = c['keys']
        interp = [INTERP[keys[i + 1][2]] if i + 1 < len(keys) else INTERP['io'] for i in range(len(keys))]
        poses = [k[1] for k in keys]
        frame_of = lambda g: times[g]
    else:
        step = c['step'] if not c['speed'] else 2
        n = max(2, int(round(frames_total / step)))
        fr = [frames_total * i / n for i in range(n + 1)]
        cyc = c['cyc']
        sample = lambda f: cyc(f / frames_total) if c['speed'] else cyc(f / FPS)
        if c['loop']:
            base = [sample(f) for f in fr[:-1]]
            base.append(base[0])
            # two keys of the neighbouring cycles, so the tangents at the seam are continuous
            fr = [fr[-3] - frames_total, fr[-2] - frames_total] + fr + [frames_total + fr[1], frames_total + fr[2]]
            poses = [base[-3], base[-2]] + base + [base[1], base[2]]
        else:          # a one-way function of time ends where it ends, not where it began
            poses = [sample(f) for f in fr]
        interp = [INTERP['io']] * len(fr)
        frame_of = lambda g: fr
    for o in range(N):
        bone, prop_, index, k = CHAN[o]
        path = 'pose.bones["%s"]%s' % (bone, prop_ if prop_.startswith('[') else '.' + prop_)
        offset = 0.0
        values = [p[o] * k for p in poses]
        put_curve(cb, path, index, list(frame_of(group_of(o))), values, list(interp))
    if c['phases']:
        S, A, _ = c['phases']
        act.pose_markers.new('strike').frame = round(S * FPS)
        act.pose_markers.new('recover').frame = round((S + A) * FPS)
    return act, slot, cb


PROP_BONES = [IDX['prop%d' % (k + 1)] for k in range(4)]


def sample_pose(curves, frame):
    out = [0.0] * N
    for o, fc in curves:
        out[o] = fc.evaluate(frame) / CHAN[o][3]
    for i in (HL, HRH):
        out[i + 10] = min(1.0, max(0.0, out[i + 10])); out[i + 11] = min(1.0, max(0.0, out[i + 11]))
    return out


# the controls' rest positions are subtracted here, so a channel value is what the pose says:
# hips location is relative to the hips' rest, hands to the shoulder (rest = shoulder), feet to the origin
REST_HIPS = REST[IDX['hips']]

solver = rig.Solver()

# where the weight is: (bone or pair of bones, share)
MASS = [('hips', 'hips', 0.20), ('spine', 'chest', 0.16), ('chest', 'neck', 0.22), ('head', 'head', 0.08)]
for side in 'LR':
    MASS += [('thigh' + side, 'shin' + side, 0.10), ('shin' + side, 'foot' + side, 0.05), ('upperArm' + side, 'foreArm' + side, 0.03), ('foreArm' + side, 'hand' + side, 0.02)]


def pelvis_dips(curves, frames, c, shift):
    """The pelvis drop the planted legs ask for, spread over the neighbouring frames, so it never notches a path."""
    need = []
    for f in range(frames + 1):
        ch = sample_pose(curves, f)
        ch[HIPS] += REST_HIPS[0] + shift[f][0]; ch[HIPS + 1] += REST_HIPS[1] / rig.HIPS_K; ch[HIPS + 2] += REST_HIPS[2] + shift[f][1]
        solver.solve(ch)
        need.append(solver.need)
    at = lambda v, i: v[i % frames] if c['loop'] else v[min(frames, max(0, i))]
    top = [max(at(need, f + j) for j in range(-5, 6)) for f in range(frames + 1)]
    return [sum(at(top, f + j) * (6 - abs(j)) for j in range(-5, 6)) / 36.0 for f in range(frames + 1)]


def balance(curves, frames, c):
    """Hips offsets (x, z) that keep the centre of mass over the support: over the one foot that carries, or between two."""
    zero = [(0.0, 0.0)] * (frames + 1)
    if not c['plant'] or c['speed']: return zero
    raw = []
    for f in range(frames + 1):
        ch = sample_pose(curves, f)
        ch[HIPS] += REST_HIPS[0]; ch[HIPS + 1] += REST_HIPS[1] / rig.HIPS_K; ch[HIPS + 2] += REST_HIPS[2]
        solver.solve(ch)
        p = solver.p
        if p[IDX['hips']].y < 0.45 or abs(ch[SPIN]) > 1: raw.append((0.0, 0.0)); continue
        com = Vector((0, 0, 0))
        for a, b, m in MASS: com += (p[IDX[a]] + p[IDX[b]]) * (0.5 * m)
        com /= sum(m for _, _, m in MASS)
        feet = [(p[IDX['foot' + s]] + p[IDX['toe' + s]]) * 0.5 for i, s in enumerate('LR') if solver.contacts[i]]
        if not feet: raw.append((0.0, 0.0)); continue
        if len(feet) == 1:
            want, k = feet[0], 0.55
        else:
            ab = feet[1] - feet[0]; ab.y = 0
            t = (com - feet[0]).dot(ab) / max(ab.length_squared, 1e-6)
            want, k = feet[0] + ab * min(0.82, max(0.18, t)), 0.4
        dx, dz = (want.x - com.x) * k, (want.z - com.z) * k
        d = math.hypot(dx, dz)
        if d > 0.13: dx, dz = dx * 0.13 / d, dz * 0.13 / d
        raw.append((dx, dz))
    out = []
    for f in range(frames + 1):          # spread over a few frames, so the correction itself never jerks
        acc = [0.0, 0.0]; total = 0.0
        for j in range(-6, 7):
            i = (f + j) % frames if c['loop'] else min(frames, max(0, f + j))
            w = 7 - abs(j)
            acc[0] += raw[i][0] * w; acc[1] += raw[i][1] * w; total += w
        out.append((acc[0] / total, acc[1] / total))
    return out

def bake(sets, export_actions=True, raw=None):
    """sets: {prefix: {name: clip}} -> (json clips, actions)."""
    library = {}
    exports = []
    for prefix, clips in sets.items():
        for short, c in clips.items():
            name = (prefix + '/' + short) if prefix else short
            frames = max(1, int(round(c['dur'] * FPS)))
            if c['loop'] and not c['speed']: frames = int(round(c['dur'] * FPS))
            # the hips control stores an offset from its rest
            if c['keys']:
                c = dict(c, keys=[(t, _off, e, x) for t, _off, e, x in [(k[0], [v - (REST_HIPS[0] if i == HIPS else REST_HIPS[1] / rig.HIPS_K if i == HIPS + 1 else REST_HIPS[2] if i == HIPS + 2 else 0.0) for i, v in enumerate(k[1])], k[2], k[3]) for k in c['keys']]])
            else:
                inner = c['cyc']
                c = dict(c, cyc=lambda u, f=inner: [v - (REST_HIPS[0] if i == HIPS else REST_HIPS[1] / rig.HIPS_K if i == HIPS + 1 else REST_HIPS[2] if i == HIPS + 2 else 0.0) for i, v in enumerate(f(u))])
            act, slot, cb = control_action(name, c, frames, short)
            by = {}
            for fc in cb.fcurves: by[(fc.data_path, fc.array_index)] = fc
            curves = []
            for o in range(N):
                bone, prop_, index, k = CHAN[o]
                path = 'pose.bones["%s"]%s' % (bone, prop_ if prop_.startswith('[') else '.' + prop_)
                curves.append((o, by[(path, index)]))
            quats = [[] for _ in NAMES]
            hips = []
            contacts = []
            aims = False
            props = [[] for _ in range(4)]
            solver.joined = bool(c['join'])
            shift = balance(curves, frames, c)
            dips = pelvis_dips(curves, frames, c, shift) if c['plant'] else [0.0] * (frames + 1)
            for f in range(frames + 1):
                ch = sample_pose(curves, f)
                ch[HIPS] += REST_HIPS[0] + shift[f][0]; ch[HIPS + 1] += (REST_HIPS[1] - dips[f]) / rig.HIPS_K; ch[HIPS + 2] += REST_HIPS[2] + shift[f][1]
                solver.solve(ch)
                loc = solver.locals_()
                for i in range(len(NAMES)):
                    q = loc[i]
                    if quats[i] and q.dot(quats[i][-1]) < 0: q.negate()
                    quats[i].append(q)
                hips.append(solver.p[IDX['hips']] - REST[IDX['hips']])
                contacts.append((1 if solver.contacts[0] else 0) | (2 if solver.contacts[1] else 0))
                aims = aims or ch[WR_ON] > 0.5
                for k in range(4):
                    pp = solver.p[PROP_BONES[k]]
                    props[k].append((pp.x, pp.y, pp.z, max(0.0, ch[PROPS + 7 * k + 6])))
            if raw is not None: raw.append((name.replace('/', '__'), quats, hips, props))
            if export_actions:
                # baked action on the deform armature
                act_ = bpy.data.actions.new(name.replace('/', '__'))
                act_.use_fake_user = True
                bslot, bcb = channel_bag(act_, deform)
                xs = list(range(frames + 1))
                lin = [('LINEAR', 'AUTO')] * (frames + 1)
                for i, n in enumerate(NAMES):
                    if all(abs(q.w) > 0.999999 for q in quats[i]): continue
                    path = 'pose.bones["%s"].rotation_quaternion' % n
                    for k in range(4):
                        fc = bcb.fcurves.new(path, index=k)
                        fc.keyframe_points.add(frames + 1)
                        flat = [0.0] * (2 * (frames + 1))
                        for f in range(frames + 1): flat[f * 2] = f; flat[f * 2 + 1] = quats[i][f][k]
                        fc.keyframe_points.foreach_set('co', flat)
                        fc.update()
                for k in range(3):
                    fc = bcb.fcurves.new('pose.bones["hips"].location', index=k)
                    fc.keyframe_points.add(frames + 1)
                    flat = [0.0] * (2 * (frames + 1))
                    for f in range(frames + 1): flat[f * 2] = f; flat[f * 2 + 1] = hips[f][k]
                    fc.keyframe_points.foreach_set('co', flat)
                    fc.update()
                for k in range(4):
                    if max(v[3] for v in props[k]) <= 0.001: continue
                    for path, vals in (('location', [v[:3] for v in props[k]]), ('scale', [(v[3], v[3], v[3]) for v in props[k]])):
                        for axis in range(3):
                            fc = bcb.fcurves.new('pose.bones["prop%d"].%s' % (k + 1, path), index=axis)
                            fc.keyframe_points.add(frames + 1)
                            flat = [0.0] * (2 * (frames + 1))
                            for f in range(frames + 1): flat[f * 2] = f; flat[f * 2 + 1] = vals[f][axis]
                            fc.keyframe_points.foreach_set('co', flat)
                            fc.update()
                exports.append((name.replace('/', '__'), act_, bslot))
            ph = c['phases']
            library[name] = dict(frames=frames, loop=c['loop'], then=c['then'], plant=c['plant'], look=c['look'], expr=c['expr'], limb=c['limb'],
                                 fade=round(c['fade'], 3), speed=round(c['speed'], 3), cycle=round(c['cycle'], 4), weapon=aims,
                                 strike=round(ph[0] * FPS) / FPS if ph else 0.0, recover=round((ph[0] + ph[1]) * FPS) / FPS if ph else 0.0,
                                 contact=''.join(str(x) for x in contacts))
            if c['hold'] is not None: library[name]['hold'] = c['hold']
            if c['props']: library[name]['props'] = c['props']
            if c['join']: library[name]['join'] = True
            if c['fan']: library[name]['fan'] = c['fan']
            if c['tail']: library[name]['tail'] = c['tail']
        print('set "%s": %d clips  %.0f s' % (prefix, len(clips), time.time() - T0), flush=True)

    return library, exports


def write_json(path, library):
    json.dump(dict(fps=FPS, height=rig.HEAD_TOP, bones={n: [round(v, 5) for v in REST[IDX[n]]] for n in NAMES}, clips=library), open(path, 'w'), separators=(',', ':'))


def export(path, objects, exports):
    deform.animation_data_create()
    for name, act, slot in exports:
        tr = deform.animation_data.nla_tracks.new(); tr.name = name
        st = tr.strips.new(name, 0, act); st.action_slot = slot
    for o in scene.collection.objects: o.select_set(o in objects)
    bpy.context.view_layer.objects.active = deform
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_animations=True, export_animation_mode='NLA_TRACKS', export_force_sampling=True,
                              export_optimize_animation_size=False, export_skins=True, export_materials='EXPORT', export_apply=False)


def write_glb(path, raw):
    """A minimal glTF written straight from the solved frames: far quicker than the exporter. Body space is glTF space.
    raw: [(name, quats per bone, hips offsets, props)] as bake() collects them."""
    import struct
    blob = bytearray(); views = []; accessors = []

    def add(values, kind, ctype=5126, minmax=False):
        width = dict(SCALAR=1, VEC3=3, VEC4=4, MAT4=16)[kind]
        fmt = {5126: 'f', 5123: 'H'}[ctype]
        data = struct.pack('<%d%s' % (len(values), fmt), *values)
        while len(blob) % 4: blob.append(0)
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(data)))
        blob.extend(data)
        a = dict(bufferView=len(views) - 1, componentType=ctype, count=len(values) // width, type=kind)
        if minmax:
            a['min'] = [min(values[i::width]) for i in range(width)]; a['max'] = [max(values[i::width]) for i in range(width)]
        accessors.append(a)
        return len(accessors) - 1

    n = len(NAMES)
    local = [rig.LOCAL[i] for i in range(n)]
    nodes = [dict(name=NAMES[i], translation=list(local[i])) for i in range(n)]
    for i in range(n):
        if rig.PARENT[i] >= 0: nodes[rig.PARENT[i]].setdefault('children', []).append(i)
    ibm = []
    for i in range(n):
        r = REST[i]
        ibm += [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -r.x, -r.y, -r.z, 1]
    pos = add([0, 0, 0, 0.001, 0, 0, 0, 0.001, 0], 'VEC3', minmax=True)
    joints = add([0] * 12, 'VEC4', 5123)
    weights = add([1, 0, 0, 0] * 3, 'VEC4')
    animations = []
    times = {}
    for name, quats, hips, props in raw:
        frames = len(hips)
        if frames not in times: times[frames] = add([f / FPS for f in range(frames)], 'SCALAR', minmax=True)
        samplers = []; channels = []

        def track(node, what, values, kind):
            samplers.append(dict(input=times[frames], output=add(values, kind), interpolation='LINEAR'))
            channels.append(dict(sampler=len(samplers) - 1, target=dict(node=node, path=what)))

        for i in range(1, n):
            if all(abs(q.w) > 0.999999 for q in quats[i]): continue
            track(i, 'rotation', [v for q in quats[i] for v in (q.x, q.y, q.z, q.w)], 'VEC4')
        h = IDX['hips']
        track(h, 'translation', [v for p in hips for v in (local[h] + p)], 'VEC3')
        for k in range(4):
            if max(v[3] for v in props[k]) <= 0.001: continue
            track(PROP_BONES[k], 'translation', [c for v in props[k] for c in v[:3]], 'VEC3')
            track(PROP_BONES[k], 'scale', [v[3] for v in props[k] for _ in range(3)], 'VEC3')
        animations.append(dict(name=name, samplers=samplers, channels=channels))
    arm = n; mesh_node = n + 1
    nodes.append(dict(name='Armature', children=[0, mesh_node]))
    nodes.append(dict(name='speck', mesh=0, skin=0))
    while len(blob) % 4: blob.append(0)
    doc = dict(asset=dict(version='2.0'), scene=0, scenes=[dict(nodes=[arm])], nodes=nodes,
               meshes=[dict(primitives=[dict(attributes=dict(POSITION=pos, JOINTS_0=joints, WEIGHTS_0=weights))])],
               skins=[dict(joints=list(range(n)), inverseBindMatrices=add(ibm, 'MAT4'), skeleton=0)],
               animations=animations, accessors=accessors, bufferViews=views)
    while len(blob) % 4: blob.append(0)
    doc['buffers'] = [dict(byteLength=len(blob))]
    text = json.dumps(doc, separators=(',', ':')).encode()
    text += b' ' * ((4 - len(text) % 4) % 4)
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(text) + len(blob)))
        f.write(struct.pack('<II', len(text), 0x4E4F534A) + text)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + bytes(blob))
