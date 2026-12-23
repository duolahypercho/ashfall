# pose_check.py for the two big fighters (wider frame), plus faces: clip "face" phase 1 angry, 2 hurt, 3 shout, 0 rest.
# blender -b -P pose_enma.py -- <rigged.blend> <out folder> <clip:phase[:view],...>   Plays clips of the shared library on a fighter and takes pictures. "bend" = extreme test pose.
import bpy, sys, os, math, numpy as np
from mathutils import Vector, Euler
f, out, want = sys.argv[sys.argv.index('--') + 1:][:3]; here = os.path.dirname(os.path.abspath(__file__)); os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=f); S = bpy.context.scene; ar = next(o for o in S.objects if o.type == 'ARMATURE'); body = next(o for o in S.objects if o.type == 'MESH')
bpy.ops.import_scene.gltf(filepath=os.path.join(here, '..', '..', 'anim', 'library.glb'))
for o in list(S.objects):
    if o not in (ar, body): bpy.data.objects.remove(o)
names = sorted(a.name for a in bpy.data.actions); print('CLIPS', len(names), names[:200])
S.render.engine = 'CYCLES'; S.cycles.samples = 24; S.cycles.use_denoising = False; S.cycles.device = 'GPU'; S.view_settings.view_transform = 'Standard'; pr = bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type = 'METAL'; pr.get_devices()
for d in pr.devices: d.use = True
w = bpy.data.worlds.new('w'); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[0].default_value = (.75, .75, .78, 1); S.world = w
l = bpy.data.objects.new('l', bpy.data.lights.new('l', 'SUN')); l.data.energy = 2; l.rotation_euler = (.9, .2, .5); S.collection.objects.link(l)
bpy.ops.mesh.primitive_plane_add(size=6)
c = bpy.data.objects.new('c', bpy.data.cameras.new('c')); c.data.type = 'ORTHO'; S.collection.objects.link(c); S.camera = c; S.render.resolution_x = S.render.resolution_y = 760
STR = {'enma': (1.6, 1.3, .8, 1.3), 'gozan': (.8, .7, .7, .5)}.get(body.name.lower(), (1, 1, 1, 1))
LOOKS = [[0, 0, 0, 0, 0, 0], [3, -.003, 11, .1, -.0015, .0005], [9, .001, -12, .75, -.0035, .0035], [17, -.0025, 13, .2, -.003, .003]]
V = {'r': (-1, -.42, .05), 'side': (1, -.15, .05), 'q': (.8, -1, .2), 'back': (-.6, 1, .2), 'front': (0, -1, .05), 'low': (.5, -1, -.02)}
for i, item in enumerate(want.split(',')):
    p = (item + ':::::').split(':'); clip, ph, view = p[0], float(p[1] or 0), p[2] or 'q'
    for b in ar.pose.bones: b.rotation_mode = 'QUATERNION'; b.rotation_quaternion = (1, 0, 0, 0); b.location = (0, 0, 0)
    ar.animation_data_clear()
    if clip == 'face':
        jaw, brow, tilt, lid, up, out_ = LOOKS[int(ph)]; P = ar.pose.bones
        if 'face_jaw' in P: P['face_jaw'].rotation_quaternion = Euler((math.radians(jaw * STR[0]), 0, 0)).to_quaternion()
        for q, sg in (('L', 1), ('R', -1)):
            if 'face_brow' + q in P: P['face_brow' + q].location = (0, brow * STR[1], 0); P['face_brow' + q].rotation_quaternion = Euler((0, 0, math.radians(tilt * STR[1]) * sg)).to_quaternion()
            if 'face_lid' + q in P: P['face_lid' + q].location = (0, -.0075 * lid * STR[2], 0)
            if 'face_mouth' + q in P: P['face_mouth' + q].location = (out_ * sg * STR[3], up * STR[3], 0)
    elif clip == 'bend':                                                            # Blender axes of these bones: x right, y up, z back
        R = lambda n, x=0, y=0, z=0: setattr(ar.pose.bones[n], 'rotation_quaternion', Euler([math.radians(v) for v in (x, y, z)]).to_quaternion())
        R('thighL', -95); R('shinL', 110); R('upperArmL', 0, 0, -75); R('foreArmL', 0, -110, 0); R('upperArmR', 0, 0, -60); R('spine', 18); R('chest', 12, 25); R('head', 0, 30)
        for s in 'LR':
            for g in ('index', 'middle', 'ring', 'pinky'):
                for k in '123': R(g + k + s, 0, 0, -75 if s == 'L' else 75)
    else:
        a = next(a for a in bpy.data.actions if a.name == clip or a.name.split('.')[0] == clip); ar.animation_data_create(); ar.animation_data.action = a
        if hasattr(a, 'slots') and len(a.slots): ar.animation_data.action_slot = a.slots[0]
        t = a.frame_range[0] + (a.frame_range[1] - a.frame_range[0]) * ph; S.frame_set(int(t), subframe=t % 1)
    bpy.context.view_layer.update(); h = ar.pose.bones['hips'].head; d = Vector(V[view]).normalized(); tgt = Vector((h.x, h.y, 1.25)); c.location = tgt + d * 6; c.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler(); c.data.ortho_scale = 3.2
    if len(p) > 4 and p[3]:                                                        # close-up: bone, width
        c.location = ar.pose.bones[p[3]].head + d * 3 + Vector((0, 0, float(p[5] or 0) if len(p) > 5 else 0)); c.data.ortho_scale = float(p[4] or .4)
    S.render.filepath = os.path.join(out, 'pose%02d.png' % i); bpy.ops.render.render(write_still=True)
