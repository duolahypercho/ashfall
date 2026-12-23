"""Model -> Blender objects -> UV atlas -> Cycles bake (occlusion, edges) -> painted PBR maps -> GLB."""
import math, os, time
import bpy, bmesh
import numpy as np
from mathutils import Vector
import kit
import mats

TMP = os.path.join(os.path.dirname(__file__), 'tmp')
OUT = os.path.dirname(os.path.dirname(__file__))


def log(*a):
    print('PIPE', *a, flush=True)


def build_objects(model):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    keys = sorted({k for p in model.parts.values() for k in p.fmat})
    nodes, meshes = {}, []
    for p in model.parts.values():
        if not p.faces:
            o = bpy.data.objects.new(p.name, None)
        else:
            me = bpy.data.meshes.new(p.name)
            me.from_pydata([kit.to_blender(v - p.pivot) for v in p.verts], [], p.faces)
            att = me.attributes.new('mat', 'INT', 'FACE')
            att.data.foreach_set('value', [keys.index(k) for k in p.fmat])
            me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))
            me.set_sharp_from_angle(angle=math.radians(38))
            o = bpy.data.objects.new(p.name, me); meshes.append(o)
        scene.collection.objects.link(o); nodes[p.name] = o
    for p in model.parts.values():
        nodes[p.name].rotation_euler = (getattr(p, 'rot_x', 0.0), 0.0, 0.0)
    for name, (pos, parent) in model.empties.items():
        e = bpy.data.objects.new(name, None); e.empty_display_size = 0.04
        scene.collection.objects.link(e); nodes[name] = e
    # parents and places (all rest rotations are identity)
    def world(name):
        return model.parts[name].pivot if name in model.parts else model.empties[name][0]
    for name, o in nodes.items():
        parent = model.parts[name].parent if name in model.parts else model.empties[name][1]
        if parent:
            o.parent = nodes[parent]; o.location = kit.to_blender(world(name) - world(parent))
        else:
            o.location = kit.to_blender(world(name))
    bpy.context.view_layer.update()
    return nodes, meshes, keys


def select(objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


def unwrap(meshes):
    for o in meshes:
        o.data.uv_layers.new(name='UVMap')
    select(meshes)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=0.0, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.select_all(action='SELECT')
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=True, margin_method='FRACTION', margin=0.0022, shape_method='AABB')
    bpy.ops.object.mode_set(mode='OBJECT')


def bake(meshes, size, edge_r, ao_dist):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 20
    scene.cycles.device = 'CPU'
    scene.render.threads_mode = 'FIXED'; scene.render.threads = 6
    scene.world = bpy.data.worlds.new('w')
    img = bpy.data.images.new('bake', size, size, alpha=True, float_buffer=True)
    img.colorspace_settings.name = 'Non-Color'
    m = bpy.data.materials.new('bake'); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    ao = nt.nodes.new('ShaderNodeAmbientOcclusion'); ao.samples = 12; ao.inputs['Distance'].default_value = ao_dist
    bev = nt.nodes.new('ShaderNodeBevel'); bev.samples = 8; bev.inputs['Radius'].default_value = edge_r
    geo = nt.nodes.new('ShaderNodeNewGeometry')
    dot = nt.nodes.new('ShaderNodeVectorMath'); dot.operation = 'DOT_PRODUCT'
    comb = nt.nodes.new('ShaderNodeCombineColor')
    em = nt.nodes.new('ShaderNodeEmission'); out = nt.nodes.new('ShaderNodeOutputMaterial')
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = img; nt.nodes.active = tex
    nt.links.new(bev.outputs['Normal'], dot.inputs[0]); nt.links.new(geo.outputs['True Normal'], dot.inputs[1])
    nt.links.new(ao.outputs['AO'], comb.inputs['Red'])
    nt.links.new(dot.outputs['Value'], comb.inputs['Green'])
    nt.links.new(comb.outputs['Color'], em.inputs['Color'])
    nt.links.new(em.outputs['Emission'], out.inputs['Surface'])
    for o in meshes:
        o.data.materials.clear(); o.data.materials.append(m)
    select(meshes)
    img.pixels.foreach_set(np.tile(np.array([1, 1, 0, 0], np.float32), size * size))
    bpy.ops.object.bake(type='EMIT', margin=6, use_clear=False)
    a = np.empty(size * size * 4, np.float32); img.pixels.foreach_get(a); a = a.reshape(size, size, 4)
    occ = np.clip(a[..., 0], 0, 1)
    edge = np.clip((1.0 - a[..., 1]) * 6.0, 0, 1)
    return occ, edge


def rasterize(meshes, size):
    """Per texel: position and normal in Godot axes (rest pose, world), material, object-local position, metres per texel."""
    P = np.zeros((size, size, 3), np.float32); N = np.zeros_like(P); L = np.zeros_like(P)
    M = np.full((size, size), -1, np.int16); T = np.zeros((size, size), np.float32)
    ntri = 0
    for o in meshes:
        me = o.data
        me.calc_loop_triangles()
        mw = o.matrix_world
        co = np.array([mw @ v.co for v in me.vertices], np.float64)
        co = np.stack([co[:, 0], co[:, 2], -co[:, 1]], 1)
        origin = mw.translation; origin = np.array([origin.x, origin.z, -origin.y])
        cn = np.array([c.vector for c in me.corner_normals], np.float64)
        cn = cn @ np.array(mw.to_3x3().normalized(), np.float64).T
        cn = np.stack([cn[:, 0], cn[:, 2], -cn[:, 1]], 1)
        uv = np.empty(len(me.loops) * 2, np.float64); me.uv_layers.active.data.foreach_get('uv', uv); uv = uv.reshape(-1, 2) * size
        mat = np.empty(len(me.polygons), np.int32); me.attributes['mat'].data.foreach_get('value', mat)
        for lt in me.loop_triangles:
            ntri += 1
            p = co[list(lt.vertices)]; q = uv[list(lt.loops)]; n = cn[list(lt.loops)]
            x0, y0 = np.floor(q.min(0) - 1).astype(int); x1, y1 = np.ceil(q.max(0) + 1).astype(int)
            x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, size), min(y1, size)
            if x1 <= x0 or y1 <= y0: continue
            d = (q[1, 0] - q[0, 0]) * (q[2, 1] - q[0, 1]) - (q[2, 0] - q[0, 0]) * (q[1, 1] - q[0, 1])
            if abs(d) < 1e-9: continue
            gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            b1 = ((gx - q[0, 0]) * (q[2, 1] - q[0, 1]) - (q[2, 0] - q[0, 0]) * (gy - q[0, 1])) / d
            b2 = ((q[1, 0] - q[0, 0]) * (gy - q[0, 1]) - (gx - q[0, 0]) * (q[1, 1] - q[0, 1])) / d
            b0 = 1 - b1 - b2
            e = -0.9 / max(math.sqrt(abs(d)), 1.0)      # a little past the edge, so no seam shows
            inside = (b0 >= e) & (b1 >= e) & (b2 >= e)
            strict = (b0 >= 0) & (b1 >= 0) & (b2 >= 0)
            inside &= strict | (M[y0:y1, x0:x1] < 0)
            if not inside.any(): continue
            w = np.stack([b0[inside], b1[inside], b2[inside]], 1)
            yy, xx = np.nonzero(inside); yy += y0; xx += x0
            pos = w @ p
            P[yy, xx] = pos; L[yy, xx] = pos - origin
            nn = w @ n; nn /= np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9
            N[yy, xx] = nn
            M[yy, xx] = mat[lt.polygon_index]
            a3 = np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0]))
            T[yy, xx] = math.sqrt(a3 / abs(d))
    return P, N, L, M, T, ntri


def dilate(img, mask, n):
    img = img.copy(); mask = mask.copy()
    for _ in range(n):
        for ax, s in ((0, 1), (0, -1), (1, 1), (1, -1)):
            m2 = np.roll(mask, s, ax) & ~mask
            img[m2] = np.roll(img, s, ax)[m2]
            mask |= m2
    return img


def upsample(a, size):
    k = size // a.shape[0]
    if k == 1: return a
    n = a.shape[0]
    c = (np.arange(size) + 0.5) / k - 0.5
    i0 = np.clip(np.floor(c).astype(int), 0, n - 1); i1 = np.clip(i0 + 1, 0, n - 1); f = np.clip(c - i0, 0, 1).astype(np.float32)
    r = a[i0] * (1 - f)[:, None] + a[i1] * f[:, None]
    return r[:, i0] * (1 - f) + r[:, i1] * f


def save_image(name, rgb, path, srgb):
    size = rgb.shape[0]
    img = bpy.data.images.new(name, size, size, alpha=False)
    img.colorspace_settings.name = 'sRGB' if srgb else 'Non-Color'
    rgba = np.ones((size, size, 4), np.float32); rgba[..., :3] = np.clip(rgb, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path; img.file_format = 'PNG'; img.save()
    return img


def paint(model, meshes, keys, occ, edge, size):
    P, N, L, M, T, ntri = rasterize(meshes, size)
    mask = M >= 0
    occ = upsample(occ, size); edge = upsample(edge, size)
    n = int(mask.sum())
    base = np.zeros((n, 3), np.float32); rough = np.zeros(n, np.float32); metal = np.zeros(n, np.float32)
    height = np.zeros(n, np.float32); emis = np.zeros((n, 3), np.float32)
    flatM = M[mask]
    for i, key in enumerate(keys):
        s = flatM == i
        if not s.any(): continue
        ctx = mats.Ctx(P[mask][s], N[mask][s], L[mask][s], occ[mask][s], edge[mask][s], T[mask][s], model)
        r = mats.run(key, ctx)
        base[s] = r.base; rough[s] = r.rough; metal[s] = r.metal; height[s] = r.height; emis[s] = r.emis
    def full(v, fill):
        a = np.full((size, size) + v.shape[1:], fill, np.float32); a[mask] = v
        return dilate(a, mask, 8)
    bimg = full(base, 0.5); rimg = full(rough, 0.5); mimg = full(metal, 0.0); himg = full(height, 0.0)
    oimg = full(0.3 + 0.7 * np.power(occ[mask], 0.9), 1.0)
    # height (metres) to a tangent-space normal, +Y up as glTF wants it; rows grow with v
    Tm = np.maximum(dilate(T, mask, 8), 1e-5)
    du = (np.roll(himg, -1, 1) - np.roll(himg, 1, 1)) / (2 * Tm)
    dv = (np.roll(himg, -1, 0) - np.roll(himg, 1, 0)) / (2 * Tm)
    du = np.clip(du, -1.5, 1.5); dv = np.clip(dv, -1.5, 1.5)
    nrm = np.stack([-du, -dv, np.ones_like(du)], -1); nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    pre = os.path.join(TMP, model.name)
    out = {
        'base': save_image('base', bimg, pre + '_base.png', True),
        'orm': save_image('orm', np.stack([oimg, rimg, mimg], -1), pre + '_orm.png', False),
        'normal': save_image('normal', nrm * 0.5 + 0.5, pre + '_normal.png', False),
    }
    if emis.max() > 0.01: out['emission'] = save_image('emission', full(emis, 0.0), pre + '_emission.png', True)
    return out, ntri


def material(model, maps):
    m = bpy.data.materials.new(model.name); m.use_nodes = True
    m.use_backface_culling = True
    nt = m.node_tree; nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial'); b = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(b.outputs['BSDF'], out.inputs['Surface'])
    def tex(img):
        t = nt.nodes.new('ShaderNodeTexImage'); t.image = img
        return t
    nt.links.new(tex(maps['base']).outputs['Color'], b.inputs['Base Color'])
    orm = tex(maps['orm']); sep = nt.nodes.new('ShaderNodeSeparateColor')
    nt.links.new(orm.outputs['Color'], sep.inputs['Color'])
    nt.links.new(sep.outputs['Green'], b.inputs['Roughness']); nt.links.new(sep.outputs['Blue'], b.inputs['Metallic'])
    grp = bpy.data.node_groups.get('glTF Material Output')
    if grp is None:
        grp = bpy.data.node_groups.new('glTF Material Output', 'ShaderNodeTree')
        grp.interface.new_socket('Occlusion', in_out='INPUT', socket_type='NodeSocketFloat')
        grp.nodes.new('NodeGroupInput')
    g = nt.nodes.new('ShaderNodeGroup'); g.node_tree = grp
    nt.links.new(sep.outputs['Red'], g.inputs['Occlusion'])
    nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex(maps['normal']).outputs['Color'], nm.inputs['Color'])
    nt.links.new(nm.outputs['Normal'], b.inputs['Normal'])
    if 'emission' in maps:
        nt.links.new(tex(maps['emission']).outputs['Color'], b.inputs['Emission Color'])
        b.inputs['Emission Strength'].default_value = 1.0
    return m


def run(model, size=2048, edge_r=0.004, ao_dist=0.08):
    t0 = time.time()
    nodes, meshes, keys = build_objects(model)
    unwrap(meshes)
    occ, edge = bake(meshes, size // 2, edge_r, ao_dist)
    log(model.name, 'baked', int(time.time() - t0), 's')
    maps, ntri = paint(model, meshes, keys, occ, edge, size)
    log(model.name, 'painted', int(time.time() - t0), 's')
    mat = material(model, maps)
    for o in meshes:
        o.data.materials.clear(); o.data.materials.append(mat)
        mod = o.modifiers.new('wn', 'WEIGHTED_NORMAL'); mod.keep_sharp = True; mod.weight = 60
    for img in maps.values(): img.pack()
    path = os.path.join(OUT, model.name + '.glb')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_apply=True, export_yup=True, export_attributes=False, export_animations=False)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(TMP, model.name + '.blend'), compress=True)
    log(model.name, 'DONE tris', ntri, 'parts', len(meshes), 'bytes', os.path.getsize(path), int(time.time() - t0), 's')
