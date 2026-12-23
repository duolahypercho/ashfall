# blender -b -P stage1.py -- <id> <height m> [triangles]
# Studio model -> game mesh in metres (feet on 0, facing -Y, T-pose), with position, base colour, roughness/metal, normal and occlusion maps baked at 4K.
# Output: work/<id>/low.blend, work/<id>/*.npy (float16, HxWx3, first row = v 0). The next stage paints the texture fixes.
import bpy, sys, os, math, time, numpy as np
from mathutils import Matrix
fid, height = sys.argv[sys.argv.index('--') + 1:][:2]; height = float(height)
tris = int(sys.argv[sys.argv.index('--') + 3]) if len(sys.argv) > sys.argv.index('--') + 3 else 160000
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.join(here, '..', '..', '..'); work = os.path.join(here, 'work', fid); os.makedirs(work, exist_ok=True)
RES = 4096
t0 = time.time(); log = lambda *a: print('[%.0fs]' % (time.time() - t0), *a, flush=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(root, 'art', 'tripo', fid + '.glb'))
hi = next(o for o in bpy.context.scene.objects if o.type == 'MESH'); bpy.context.view_layer.objects.active = hi
hi.parent = None; hi.matrix_world = Matrix.Rotation(-math.pi / 2, 4, 'Z') @ hi.matrix_world
bpy.ops.object.select_all(action='DESELECT'); hi.select_set(True); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
co = np.empty(len(hi.data.vertices) * 3, np.float32); hi.data.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
k = height / (co[:, 2].max() - co[:, 2].min()); feet = co[co[:, 2] < co[:, 2].min() + .03 / k]; mid = (feet.min(0) + feet.max(0)) / 2
co = (co - [mid[0], mid[1], co[:, 2].min()]) * k; hi.data.vertices.foreach_set('co', co.ravel()); hi.data.update(); hi.name = 'high'
for o in list(bpy.context.scene.objects):
    if o is not hi: bpy.data.objects.remove(o)
log('high', len(hi.data.polygons))
low = hi.copy(); low.data = hi.data.copy(); low.name = low.data.name = fid; bpy.context.scene.collection.objects.link(low)
bpy.ops.object.select_all(action='DESELECT'); low.select_set(True); bpy.context.view_layer.objects.active = low
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.remove_doubles(threshold=2e-6); bpy.ops.object.mode_set(mode='OBJECT')   # uv seams split the points
if low.data.attributes.get('custom_normal'): low.data.attributes.remove(low.data.attributes['custom_normal'])
# hands and face keep three times the density of the rest
v = np.empty(len(low.data.vertices) * 3, np.float32); low.data.vertices.foreach_get('co', v); v = v.reshape(-1, 3)
span = abs(v[:, 0]).max(); w = np.clip((abs(v[:, 0]) - span * .80) / (span * .05), 0, 1)
face = (v[:, 2] > height * .84) & (v[:, 2] < height * .945) & (v[:, 1] < np.percentile(v[v[:, 2] > height * .84][:, 1], 45)) & (abs(v[:, 0]) < height * .05); w[face] = 1
g = low.vertex_groups.new(name='keep')                       # lower weight = kept denser (measured: hands get 24k of 160k); never use 0, it collapses the rest
g.add(np.nonzero(w <= .5)[0].tolist(), 1.0, 'REPLACE'); g.add(np.nonzero(w > .5)[0].tolist(), .95, 'REPLACE')
def surface(me):
    a = np.empty(len(me.polygons), np.float32); me.polygons.foreach_get('area', a); return a.sum()
before = surface(low.data)
m = low.modifiers.new('d', 'DECIMATE'); m.ratio = tris / len(low.data.polygons); m.use_collapse_triangulate = True; m.vertex_group = 'keep'; m.vertex_group_factor = .05
bpy.ops.object.modifier_apply(modifier='d'); low.vertex_groups.clear(); bpy.ops.object.shade_smooth()
u = np.empty(len(low.data.loops) * 2, np.float32); low.data.uv_layers[0].data.foreach_get('uv', u); u = u.reshape(-1, 3, 2); e1, e2 = u[:, 1] - u[:, 0], u[:, 2] - u[:, 0]
c = np.empty(len(low.data.polygons) * 3, np.float32); low.data.polygons.foreach_get('center', c); c = c.reshape(-1, 3)
log('low', len(low.data.vertices), 'points', len(low.data.polygons), 'triangles; hands', int((abs(c[:, 0]) > span * .8).sum()), '; surface kept', round(float(surface(low.data) / before), 4), '; sheet covered', round(float(abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]).sum() / 2), 3))
assert surface(low.data) / before > .97, 'the reduction damaged the model'

S = bpy.context.scene; S.render.engine = 'CYCLES'; S.cycles.samples = 1; S.render.bake.margin = 12
p = bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type = 'METAL'; p.get_devices()
for d in p.devices: d.use = True
S.cycles.device = 'GPU'
mat = hi.data.materials[0]; nt = mat.node_tree; out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'); bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); em = nt.nodes.new('ShaderNodeEmission')
def feeds(name): return bsdf.inputs[name].links[0].from_socket if bsdf.inputs[name].links else None
def emit(sock): nt.links.new(sock, em.inputs[0]); nt.links.new(em.outputs[0], out.inputs[0])
lm = bpy.data.materials.new('bake'); lm.use_nodes = True; low.data.materials.clear(); low.data.materials.append(lm); tn = lm.node_tree.nodes.new('ShaderNodeTexImage'); lm.node_tree.nodes.active = tn
def bake(name, kind, **kw):
    im = bpy.data.images.new(name, RES, RES, float_buffer=True, alpha=False); im.colorspace_settings.name = 'Non-Color'; tn.image = im
    bpy.ops.object.select_all(action='DESELECT'); hi.select_set(True); low.select_set(True); bpy.context.view_layer.objects.active = low
    bpy.ops.object.bake(type=kind, use_selected_to_active=True, cage_extrusion=height * .003, max_ray_distance=height * .008, **kw)
    a = np.empty(RES * RES * 4, np.float32); im.pixels.foreach_get(a); a = a.reshape(RES, RES, 4)[:, :, :3]; np.save(os.path.join(work, name + '.npy'), a.astype(np.float16)); log(name, a.reshape(-1, 3).mean(0).round(3)); bpy.data.images.remove(im)
emit(feeds('Base Color')); bake('base', 'EMIT')                                  # linear values
r, mt = feeds('Roughness'), feeds('Metallic'); cb = nt.nodes.new('ShaderNodeCombineColor')
if r: nt.links.new(r, cb.inputs[0])
if mt: nt.links.new(mt, cb.inputs[1])
emit(cb.outputs[0]); bake('rm', 'EMIT')
geo = nt.nodes.new('ShaderNodeNewGeometry'); emit(geo.outputs['Position']); bake('pos', 'EMIT'); emit(geo.outputs['Normal']); bake('gnormal', 'EMIT')   # Position is stored as is: no colour conversion on float images
nt.links.new(bsdf.outputs[0], out.inputs[0]); bake('normal', 'NORMAL', normal_space='TANGENT')
S.cycles.samples = 48; w = bpy.data.worlds.new('w'); S.world = w; w.light_settings.distance = height * .12; bake('ao', 'AO')
bpy.data.objects.remove(hi); bpy.ops.outliner.orphans_purge(do_recursive=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(work, 'low.blend')); log('done')
