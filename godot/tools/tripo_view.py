# blender -b -P tools/tripo_view.py -- <in.glb> <out folder>   Facts and check pictures of a generated model (orthographic, same framing as the drawings).
import bpy, sys, os, json, math
from mathutils import Vector
src, out = sys.argv[sys.argv.index('--') + 1:][:2]; os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
obs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
for o in obs: o.matrix_world = __import__("mathutils").Matrix.Rotation(-math.pi / 2, 4, "Z") @ o.matrix_world   # Studio exports face +X, the drawings -Y
bpy.context.view_layer.update()
pts = [o.matrix_world @ v.co for o in obs for v in o.data.vertices]
lo = Vector([min(p[i] for p in pts) for i in range(3)]); hi = Vector([max(p[i] for p in pts) for i in range(3)])
facts = {'objects': [(o.name, len(o.data.vertices), sum(len(p.vertices) - 2 for p in o.data.polygons)) for o in obs], 'min': list(lo), 'max': list(hi), 'images': [(i.name, list(i.size)) for i in bpy.data.images if i.size[0]]}
for o in obs:   # loose parts
    import numpy as np
    n = len(o.data.vertices); e = np.empty(len(o.data.edges) * 2, np.int32); o.data.edges.foreach_get('vertices', e); e = e.reshape(-1, 2); lab = np.arange(n)
    while True:
        m = np.minimum(lab[e[:, 0]], lab[e[:, 1]]); new = lab.copy(); np.minimum.at(new, e[:, 0], m); np.minimum.at(new, e[:, 1], m); new = new[new]
        if (new == lab).all(): break
        lab = new
    c = np.unique(lab, return_counts=True)[1]; facts['parts (vertices, uv seams split them)'] = [int(len(c)), sorted(map(int, c))[-8:]]
print('FACTS', json.dumps(facts))
S = bpy.context.scene; S.render.engine = 'CYCLES'; S.cycles.samples = 24; S.cycles.use_denoising = True
try:
    p = bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type = 'METAL'; p.get_devices()
    for d in p.devices: d.use = True
    S.cycles.device = 'GPU'
except Exception as e: print('cpu', e)
S.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); S.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.75, .78, .85, 1); w.node_tree.nodes['Background'].inputs[1].default_value = .7
sun = bpy.data.objects.new('s', bpy.data.lights.new('s', 'SUN')); sun.data.energy = 2.6; sun.data.angle = .1; S.collection.objects.link(sun)
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); S.collection.objects.link(cam); S.camera = cam; cam.data.type = 'ORTHO'
C = (lo + hi) / 2; H = hi.z - lo.z; span = max(H, hi.x - lo.x, hi.y - lo.y)
clay = bpy.data.materials.new('clay'); clay.use_nodes = True
b = next(n for n in clay.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Base Color'].default_value = (.45, .43, .42, 1); b.inputs['Roughness'].default_value = .6
def shot(name, az, el=0, at=C, scale=span * 1.08, res=1000, mat=None):
    d = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el))); cam.location = at + d * span * 3; cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sun.rotation_euler = Vector((math.sin(az - .7) , -math.cos(az - .7), .9)).to_track_quat('Z', 'Y').to_euler()
    cam.data.ortho_scale = scale; S.render.resolution_x = S.render.resolution_y = res; bpy.context.view_layer.material_override = mat; S.render.filepath = os.path.join(out, name + '.png'); bpy.ops.render.render(write_still=True)
R = math.radians
for n, a in (('front', 0), ('left', 90), ('back', 180), ('right', 270)): shot(n, R(a)); shot(n + '_clay', R(a), mat=clay)
head = Vector((C.x, C.y, hi.z - H * .11)); hand = lambda s: Vector((C.x + s * (hi.x - lo.x) * .455, C.y, lo.z + H * .745))
for n, a in (('face', 0), ('face34', 35)): shot(n, R(a), 0, head, H * .24); shot(n + '_clay', R(a), 0, head, H * .24, mat=clay)
shot('hand_left', 0, R(60), hand(1), H * .16); shot('hand_right', 0, R(60), hand(-1), H * .16); shot('hand_left_clay', 0, R(60), hand(1), H * .16, mat=clay)
shot('boots', R(25), R(10), Vector((C.x, C.y, lo.z + H * .13)), H * .3); shot('chest', R(20), 0, Vector((C.x, C.y, lo.z + H * .66)), H * .32)
