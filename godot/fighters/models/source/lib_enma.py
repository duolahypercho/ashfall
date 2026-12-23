# Shared by rig_enma.py and rig_gozan.py: skeleton, weight helpers, chains, material and export (the same files and settings as RAIKEN).
import bpy, os, sys, math, heapq, numpy as np
from mathutils import Vector
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(here, '..', '..', 'anim', 'source'))
from rig import BONES

def get(col, attr, k, t=np.float32):
    a = np.empty(len(col) * k, t); col.foreach_get(attr, a); return a.reshape(-1, k) if k > 1 else a
def ss(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

class Fighter:
    def __init__(f, fid):
        f.id = fid; f.W = os.path.join(here, 'work', fid, '')
        bpy.ops.wm.open_mainfile(filepath=f.W + 'low.blend'); f.S = bpy.context.scene; f.ob = bpy.data.objects[fid]; f.me = f.ob.data
        f.base = np.load(f.W + 'base_fixed.npy').astype(np.float32)
    def read(f):
        me = f.me; f.n = len(me.vertices); f.co = get(me.vertices, 'co', 3).copy(); f.nrm = get(me.vertices, 'normal', 3).copy()
        nf = len(me.polygons); f.tri = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); f.uv = get(me.uv_layers[0].data, 'uv', 2)
        f.vuv = np.zeros((f.n, 2), np.float32); f.vuv[f.tri.ravel()] = f.uv
        f.e = np.unique(np.sort(np.concatenate([f.tri[:, [0, 1]], f.tri[:, [1, 2]], f.tri[:, [2, 0]]]), 1), axis=0); f.deg = np.maximum(np.bincount(f.e.ravel(), minlength=f.n), 1)
        f.w = {}
    def sample(f, a, srgb=True):
        H, WD = a.shape[:2]; c = a[np.clip((f.vuv[:, 1] * H).astype(int), 0, H - 1), np.clip((f.vuv[:, 0] * WD).astype(int), 0, WD - 1)]
        return np.clip(c, 0, 1) ** .4545 if srgb else c
    def spread(f, v, times, k=.5):                              # mean over mesh neighbours
        v = v.astype(np.float32).copy(); two = v.ndim == 2; deg = f.deg[:, None] if two else f.deg
        for _ in range(times):
            q = np.zeros_like(v); np.add.at(q, f.e[:, 0], v[f.e[:, 1]]); np.add.at(q, f.e[:, 1], v[f.e[:, 0]]); v += (q / deg - v) * k
        return v
    def thickness(f, mask, far=.12):                             # how much solid lies behind each vertex
        from mathutils.bvhtree import BVHTree
        bvh = BVHTree.FromPolygons([tuple(v) for v in f.co], [tuple(t) for t in f.tri.tolist()]); out = np.full(f.n, far, np.float32)
        for i in np.nonzero(mask)[0]:
            n = Vector(f.nrm[i]); hit = bvh.ray_cast(Vector(f.co[i]) - n * .002, -n, far)
            if hit[0] is not None: out[i] = hit[3] + .002
        return out
    def grow(f, seeds, inside, bend=30.0):                       # labels spread over the surface; crossing a concave crease is expensive
        near = [[] for _ in range(f.n)]
        e = f.e[inside[f.e[:, 0]] & inside[f.e[:, 1]]]; a, b = e[:, 0], e[:, 1]; d = f.co[b] - f.co[a]; L = np.linalg.norm(d, axis=1)
        ang = np.arccos(np.clip((f.nrm[a] * f.nrm[b]).sum(1), -1, 1)); concave = ((f.nrm[b] - f.nrm[a]) * d).sum(1) < 0
        cost = L * (1 + np.where(concave, bend * np.maximum(0, ang - .12), .5 * ang))
        for i, j, c in zip(a.tolist(), b.tolist(), cost.tolist()): near[i].append((j, c)); near[j].append((i, c))
        lab = np.zeros(f.n, np.int8); heap = [(0., int(i), int(seeds[i])) for i in np.nonzero(seeds * inside)[0]]; heapq.heapify(heap)
        while heap:
            d, i, l = heapq.heappop(heap)
            if lab[i]: continue
            lab[i] = l
            for j, c in near[i]:
                if not lab[j]: heapq.heappush(heap, (d + c, j, l))
        return lab

    def lids(f, emit_min, tone_at=.09):
        """Upper lids of their own: a skin-coloured strip the shape of each eye waits above it, inside the brow, and face.gd slides it down and forward by the bone's
        `travel` (extra) until it covers the whole eye. The eye's shape is taken from the glow map's eye texels (red and green above emit_min)."""
        from mathutils.bvhtree import BVHTree
        P = np.load(f.W + 'pos.npy').astype(np.float32); E = np.load(f.W + 'emit.npy').astype(np.float32)
        eye = (E[..., 0] > emit_min[0]) & (E[..., 1] > emit_min[1]); pts = P[eye]; assert len(pts) > 40, 'no eye texels'
        bvh = BVHTree.FromPolygons([tuple(v) for v in f.co], [tuple(t) for t in f.tri.tolist()]); uv = f.uv.reshape(-1, 3, 2)
        def hit(x, z):
            h = bvh.ray_cast(Vector((x, -3, z)), Vector((0, 1, 0)), 6); assert h[0] is not None; return h[0].y, h[2]
        f.lid_parts = []
        for s, sg in (('L', 1), ('R', -1)):
            q = pts[pts[:, 0] * sg > 0]; x0, x1 = np.percentile(q[:, 0], [.3, 99.7]); xs = np.linspace(x0 - .005, x1 + .005, 11); lo, hi = [], []
            for x in xs:
                c = q[np.abs(q[:, 0] - x) < .006]
                if len(c) < 3: c = q[np.argsort(np.abs(q[:, 0] - x))[:40]]
                lo.append(c[:, 2].min() - .007); hi.append(c[:, 2].max() + .0015)
            top_ = .007; T = float(max(b - a for a, b in zip(lo, hi))) + top_; verts, faces, uvs, weights = [], [], [], []; nz = 7
            def tone(x, z):
                t = uv[hit(x, z)[1]].mean(0); H, WD = f.base.shape[:2]; return t, f.base[int(np.clip(t[1], 0, .999) * H), int(np.clip(t[0], 0, .999) * WD)]
            for i, x in enumerate(xs):
                cand = [tone(x, z) for z in (lo[i] - .005, lo[i] - .011, hi[i] + .004, hi[i] + .010, lo[i] - .018)]
                skin = min(cand, key=lambda q: abs(float(q[1].max()) - .09))[0]          # hide or stone, never tooth or horn
                if i == 0: one = sorted((tone(xx, zz) for xx in xs[2:-2:2] for zz in (min(lo) - .006, max(hi) + .005)), key=lambda q: abs(float(q[1].max()) - tone_at))[0][0]
                skin = one; h = hi[i] - lo[i]
                for k in range(nz):                                  # rolled up in the upper edge of the eye; face.gd pulls the lower rows down over it
                    z = hi[i] - h * k / (nz - 1); w = (hi[i] + top_ - z) / T; surf = min(hit(x + dx, z + dz)[0] for dx in (-.0035, 0, .0035) for dz in (-.0025, 0, .0025))
                    surf = max(surf, float(np.percentile(q[:, 1], 2)) - .0015)      # over the eye, not out on the brow spikes
                    y = surf - .0062 + .2 * T * w
                    verts.append((float(x), float(y), float(hi[i] + top_))); uvs.append(skin); weights.append(float(w))
            for i in range(len(xs) - 1):
                for k in range(nz - 1):
                    a, b, c, d = i * nz + k, (i + 1) * nz + k, (i + 1) * nz + k + 1, i * nz + k + 1; faces += [(a, c, b), (a, d, c)]                        # facing the front
            f.lid_parts.append(('face_lid' + s, verts, faces, [tuple(uvs[v]) for t in faces for v in t], weights))
            f.extra.setdefault('face_lid' + s, {})['travel'] = T
            print('lid', s, 'eye texels', len(q), 'width mm', round(float(x1 - x0) * 1000, 1), 'travel mm', round(T * 1000, 1))

    # ---- skeleton
    def skeleton(f, joints, shift):
        """joints: rows (name, x, y, z) in the coordinates of low.blend; L joints are mirrored to R. shift is added to y."""
        f.J = {b: Vector((p[0], -p[2], p[1])) for b, _, p in BONES}; f.parent = {b: q for b, q, _ in BONES}; f.order = [b for b, _, _ in BONES]; f.tips = {}; f.extra = {}; f.shift = shift
        done = {'root'}
        for name, x, y, z in joints:
            if name + 'L' in f.J:
                f.J[name + 'L'] = Vector((x, y + shift, z)); f.J[name + 'R'] = Vector((-x, y + shift, z)); done |= {name + 'L', name + 'R'}
            else: f.J[name] = Vector((x, y + shift, z)); done.add(name)
        for b in f.order:                                        # props (rig.py) stand at the origin and carry no skin
            if b.startswith('prop'): f.J[b] = Vector((0, 0, 0)); done.add(b)
        assert not [b for b in f.order if b not in done], [b for b in f.order if b not in done]
    def bone(f, name, parent, at):
        f.order.append(name); f.parent[name] = parent; f.J[name] = Vector((at[0], at[1] + f.shift, at[2]))
    def chain(f, name, parent, pts, stiff=None, tie=None):
        for i, p in enumerate(pts[:-1]):
            f.bone(name + str(i + 1), parent if i == 0 else name + str(i), p)
        f.tips[name + str(len(pts) - 1)] = Vector(pts[-1]) - Vector(pts[-2])
        ex = f.extra.setdefault(name + '1', {})
        if stiff is not None: ex['stiff'] = float(stiff)
        if tie: ex['tie'] = tie + '1'

    # ---- weights
    def add(f, bone, val): f.w[bone] = f.w.get(bone, 0) + val * np.ones(f.n, np.float32)
    def take(f, free, parts):                                    # hand a share of each vertex over to other bones
        for b in f.w: f.w[b] = f.w[b] * (1 - free)
        for b, v in parts.items(): f.add(b, free * v)
    def along(f, chains, mask, sigma=.05):
        """chains: (name, pts in low.blend coordinates). Returns bone -> share (sums to 1 on mask), arc position 0..1 of the nearest chain."""
        p = f.co[mask].astype(np.float64); D, U = [], []
        for name, pts in chains:
            q = np.array(pts, np.float64); q[:, 1] += f.shift; best = np.full(len(p), 1e9); u = np.zeros(len(p))
            for i in range(len(q) - 1):
                a, b = q[i], q[i + 1]; t = np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1); d = np.linalg.norm(p - a - t[:, None] * (b - a), axis=1)
                m = d < best; best[m] = d[m]; u[m] = i + t[m]
            D.append(best); U.append(u)
        D = np.stack(D, 1); g = np.exp(-(D - D.min(1, keepdims=True)) / sigma); g /= g.sum(1, keepdims=True); parts = {}
        for k, (name, pts) in enumerate(chains):
            nseg = len(pts) - 1; v = np.clip(U[k] - .5, 0, nseg - 1); lo = np.floor(v).astype(int); fr = v - lo
            for j in range(nseg):
                val = np.zeros(f.n, np.float32); val[mask] = g[:, k] * (np.where(lo == j, 1 - fr, 0) + np.where(lo + 1 == j, fr, 0)); parts[name + str(j + 1)] = val
        u = np.zeros(f.n, np.float32); u[mask] = np.array(U)[D.argmin(1), np.arange(len(p))] / np.array([len(c[1]) - 1 for c in chains])[D.argmin(1)]
        return parts, u
    def finish(f, calm, fixed=()):
        """calm: per vertex smoothing amount 0..1. fixed: (mask 0..1, {bone: weight}) laid over the result, for rigid pieces."""
        n = f.n; M = np.stack([np.broadcast_to(np.asarray(f.w.get(b, 0), np.float32), (n,)) for b in f.order], 1).astype(np.float32); M = np.clip(M, 0, None)
        M /= np.maximum(M.sum(1, keepdims=True), 1e-6)
        for _ in range(8):
            q = np.zeros_like(M); np.add.at(q, f.e[:, 0], M[f.e[:, 1]]); np.add.at(q, f.e[:, 1], M[f.e[:, 0]]); M += (q / f.deg[:, None] - M) * (.55 * calm)[:, None]
        for mask, bones in fixed:
            T = np.zeros_like(M)                                  # a weight may be a number or one per vertex
            for b, v in bones.items(): T[:, f.order.index(b)] = v
            M = M * (1 - mask[:, None]) + T * mask[:, None]
        o4 = np.argsort(-M, 1)[:, :4]; v4 = np.take_along_axis(M, o4, 1); v4[v4 < .01] = 0; s = v4.sum(1, keepdims=True); print('weight sum before normalise', float(s.min()), float(s.max())); assert s.min() > .2
        v4 /= s; f.o4, f.v4 = o4, v4

    # ---- files
    def export(f, emit=None, emit_strength=1.0, inner=None):
        S, ob, me, W = f.S, f.ob, f.me, f.W
        arm = bpy.data.armatures.new('Armature'); ar = bpy.data.objects.new('Armature', arm); S.collection.objects.link(ar); bpy.context.view_layer.objects.active = ar; bpy.ops.object.mode_set(mode='EDIT')
        for b in f.order:
            q = arm.edit_bones.new(b); q.head = f.J[b]; q.tail = f.J[b] + Vector((0, 0, .03)); q.roll = 0
            if f.parent[b]: q.parent = arm.edit_bones[f.parent[b]]
        bpy.ops.object.mode_set(mode='OBJECT')
        for b, t in f.tips.items(): arm.bones[b]['tip'] = [t.x, t.z, -t.y]
        for b, ex in f.extra.items():
            for k, v in ex.items(): arm.bones[b][k] = v
        for i, b in enumerate(f.order):
            g = ob.vertex_groups.new(name=b)
            for k in range(4):
                m = np.nonzero((f.o4[:, k] == i) & (f.v4[:, k] > 0))[0]; q = np.round(f.v4[m, k], 3)
                for val in np.unique(q): g.add(m[q == val].tolist(), float(val), 'REPLACE')
        ob.modifiers.new('Armature', 'ARMATURE').object = ar; ob.parent = ar; ob.name = me.name = f.id.capitalize()
        def image(name, a, data):
            im = bpy.data.images.new(name, a.shape[1], a.shape[0], alpha=False); im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'; px = np.ones(a.shape[:2] + (4,), np.float32); px[..., :3] = np.clip(a, 0, 1); im.pixels.foreach_set(px.ravel())
            im.filepath_raw = W + name + '.png'; im.file_format = 'PNG'; im.save(); im.pack(); return im
        L = lambda n: np.load(W + n + '.npy').astype(np.float32)
        def srgb(a): return np.where(a <= .0031308, a * 12.92, 1.055 * np.clip(a, 1e-6, 1) ** (1 / 2.4) - .055)
        rm, ao = L('rm_fixed'), L('ao_fixed')[..., :1]
        i1 = image(f.id + '_albedo', srgb(L('base_fixed')), False); i2 = image(f.id + '_orm', np.concatenate([ao, rm[..., :1], rm[..., 1:2]], 2), True); i3 = image(f.id + '_normal', L('normal_fixed'), True)
        mat = bpy.data.materials.new(f.id); mat.use_nodes = True; nt = mat.node_tree; p = next(q for q in nt.nodes if q.type == 'BSDF_PRINCIPLED')
        def tex(im): t = nt.nodes.new('ShaderNodeTexImage'); t.image = im; return t.outputs[0]
        nt.links.new(tex(i1), p.inputs['Base Color']); sep = nt.nodes.new('ShaderNodeSeparateColor'); nt.links.new(tex(i2), sep.inputs[0]); nt.links.new(sep.outputs[1], p.inputs['Roughness']); nt.links.new(sep.outputs[2], p.inputs['Metallic'])
        nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex(i3), nm.inputs['Color']); nt.links.new(nm.outputs[0], p.inputs['Normal'])
        if emit: nt.links.new(tex(image(f.id + '_emission', srgb(L(emit)), False)), p.inputs['Emission Color']); p.inputs['Emission Strength'].default_value = emit_strength
        if inner:                                                 # a second surface with its own tiling maps (tile_base, tile_orm, tile_normal)
            slot = next(i for i, m in enumerate(me.materials) if m and m.name == inner)
            which = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get('material_index', which)
            m2 = bpy.data.materials.new(inner); m2.use_nodes = True; n2 = m2.node_tree; p2 = next(q for q in n2.nodes if q.type == 'BSDF_PRINCIPLED')
            def tx(im): t = n2.nodes.new('ShaderNodeTexImage'); t.image = im; return t.outputs[0]
            n2.links.new(tx(image(f.id + '_stone_albedo', srgb(L('tile_base')), False)), p2.inputs['Base Color'])
            s2 = n2.nodes.new('ShaderNodeSeparateColor'); n2.links.new(tx(image(f.id + '_stone_orm', L('tile_orm'), True)), s2.inputs[0]); n2.links.new(s2.outputs[1], p2.inputs['Roughness']); n2.links.new(s2.outputs[2], p2.inputs['Metallic'])
            q2 = n2.nodes.new('ShaderNodeNormalMap'); n2.links.new(tx(image(f.id + '_stone_normal', L('tile_normal'), True)), q2.inputs['Color']); n2.links.new(q2.outputs[0], p2.inputs['Normal'])
            me.materials.clear(); me.materials.append(mat); me.materials.append(m2); me.polygons.foreach_set('material_index', (which == slot).astype(np.int32))
        else:
            me.materials.clear(); me.materials.append(mat)
        for bone, verts, faces, uvs, weights in getattr(f, 'lid_parts', []):
            off = np.array(f.lid_offset); m2 = bpy.data.meshes.new(bone); m2.from_pydata([tuple(np.array(v) + off) for v in verts], [], faces); m2.update()
            m2.uv_layers.new(name=me.uv_layers[0].name).data.foreach_set('uv', np.array(uvs, np.float32).ravel()); m2.materials.append(me.materials[0])
            for p_ in m2.polygons: p_.use_smooth = True
            m2.normals_split_custom_set_from_vertices([(0.0, -.97, .24)] * len(verts))     # as it lies when shut, not as it waits
            m2.attributes.new('dbg', 'INT', 'FACE').data.foreach_set('value', np.full(len(m2.polygons), 9, np.int32))
            o = bpy.data.objects.new(bone, m2); S.collection.objects.link(o); gl = o.vertex_groups.new(name=bone); gh = o.vertex_groups.new(name='head')      # the share that does not move stays with the head
            for i_, w_ in enumerate(weights): gl.add([i_], w_, 'REPLACE'); gh.add([i_], 1.0 - w_, 'REPLACE')
            bpy.ops.object.select_all(action='DESELECT'); o.select_set(True); ob.select_set(True); bpy.context.view_layer.objects.active = ob; bpy.ops.object.join(); me = ob.data
        bpy.ops.wm.save_as_mainfile(filepath=W + 'rigged.blend')
        out = os.path.join(here, '..', f.id); os.makedirs(out, exist_ok=True); bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); ar.select_set(True)
        path = os.path.join(out, f.id + '.glb')
        bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format='GLB', export_animations=False, export_extras=True, export_yup=True, export_all_influences=False, export_tangents=True, export_image_format='AUTO', export_def_bones=False)
        chains = len({b.rstrip('0123456789') for b in f.tips})
        print('bones', len(f.order), 'chains', chains, 'vertices', len(me.vertices), 'triangles', len(me.polygons), 'glb MB', round(os.path.getsize(path) / 1e6, 1))
