# blender -b -P look.py -- <file.blend> <base.npy or -> <out folder> <view,view..>   Flat-lit check pictures of a fighter in T-pose.
import bpy, sys, os, math, numpy as np
from mathutils import Vector
f, base, out, views = sys.argv[sys.argv.index('--') + 1:][:4]; os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=f); S = bpy.context.scene
o = max((o for o in S.objects if o.type == 'MESH'), key=lambda o: len(o.data.polygons)); H = max((o.matrix_world @ Vector(c)).z for c in o.bound_box)
if base != '-':
    b = np.load(base).astype(np.float32); h, w = b.shape[:2]; a = np.ones((h, w, 4), np.float32); a[..., :3] = np.clip(b, 0, 1)
    im = bpy.data.images.new('b', w, h, float_buffer=True); im.colorspace_settings.name = 'Non-Color'; im.pixels.foreach_set(a.ravel())
    m = bpy.data.materials.new('look'); m.use_nodes = True; nt = m.node_tree; t = nt.nodes.new('ShaderNodeTexImage'); t.image = im; p = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); p.inputs['Roughness'].default_value = .8
    nt.links.new(t.outputs[0], p.inputs['Base Color']); o.data.materials.clear(); o.data.materials.append(m)
S.render.engine = 'CYCLES'; S.cycles.samples = 24; S.cycles.use_denoising = False; S.view_settings.view_transform = 'Standard'
pr = bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type = 'METAL'; pr.get_devices(); S.cycles.device = 'GPU'
for d in pr.devices: d.use = True
w = bpy.data.worlds.new('w'); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[0].default_value = (.8, .8, .8, 1); S.world = w
l = bpy.data.objects.new('l', bpy.data.lights.new('l', 'SUN')); l.data.energy = 1.2; l.rotation_euler = (.9, .2, .4); S.collection.objects.link(l)
c = bpy.data.objects.new('c', bpy.data.cameras.new('c')); c.data.type = 'ORTHO'; S.collection.objects.link(c); S.camera = c
V = {'front': (0, -1, 0, .5, 1.08), 'back': (0, 1, 0, .5, 1.08), 'left': (1, 0, 0, .5, 1.08), 'right': (-1, 0, 0, .5, 1.08),
     'legsl': (1, -.25, 0, .34, .5), 'legsr': (-1, -.25, 0, .34, .5), 'head': (.35, -1, .1, .91, .24), 'headb': (-.4, 1, .1, .91, .24), 'heads': (1, 0, .05, .91, .24)}
for v in views.split(','):
    x, y, z, at, s = V[v]; d = Vector((x, y, z)).normalized(); t = Vector((0, 0, H * at)); c.location = t + d * 4; c.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler(); c.data.ortho_scale = H * s
    S.render.resolution_x = S.render.resolution_y = 1000; S.render.filepath = os.path.join(out, v + '.png'); bpy.ops.render.render(write_still=True)
