# Shared by fix_/mask_/rig_ scripts (first users: KUROHA, WUKONG). Texture helpers, the skeleton with chains, weights, export.
# Arrays are (H, W, 3), first row = v 0, base colour linear. Positions and joints in Blender axes (x his left, -y front, z up).
import numpy as np, os, struct, zlib, math

ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
def srgb(a): return np.where(a <= .0031308, a * 12.92, 1.055 * np.clip(a, 1e-6, 1) ** (1 / 2.4) - .055)
def linear(a): a = np.asarray(a, np.float32); return np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)

def hash3(i): v = np.sin(i[..., 0] * 127.1 + i[..., 1] * 311.7 + i[..., 2] * 74.7) * 43758.5453; return v - np.floor(v)
def noise(p):
    i = np.floor(p); f = p - i; f = f * f * (3 - 2 * f); r = 0
    for d in np.ndindex(2, 2, 2): r = r + np.prod(np.where(np.array(d), f, 1 - f), -1) * hash3(i + np.array(d, np.float32))
    return r

def blur(a, m, r, times=2):
    """Box mean over texels of mask m only, so nothing bleeds in from other parts."""
    w = m.astype(np.float32); a = a * w[..., None]
    for _ in range(times):
        for ax in (0, 1):
            def box(q):
                k = 2 * r + 1; c = np.cumsum(np.concatenate([np.zeros_like(np.take(q, range(k), ax)), q], ax), ax, dtype=np.float64); c = np.moveaxis(c, ax, 0); o = (c[k:] - c[:-k]) / k; return np.moveaxis(np.roll(o, -r, 0), 0, ax).astype(np.float32)
            a, w = box(a), box(w)
    return a / np.maximum(w, 1e-4)[..., None]

def fill(a, good):
    """Texels outside `good` take the colour of their surroundings."""
    levels = []; w = good.astype(np.float32); q = a * w[..., None]
    while q.shape[0] > 1:
        levels.append((q, w)); h = q.shape[0] // 2; q = q.reshape(h, 2, h, 2, -1).sum((1, 3)); w = w.reshape(h, 2, h, 2).sum((1, 3)); k = np.maximum(w, 1); q = q / k[..., None]; w = np.minimum(w, 1)
    r = q
    for q, w in reversed(levels): r = np.where(w[..., None] > 0, q, r.repeat(2, 0).repeat(2, 1))
    return r

def load(work, name): return np.load(os.path.join(work, name + '.npy')).astype(np.float32)
def save(work, name, a): np.save(os.path.join(work, name + '.npy'), a.astype(np.float16))

def basic_repairs(out, nrm, rm, ao, ok, keep_black):
    """Spots the bake rays missed (near black) and inward normals in touching folds. keep_black: texels that really are black."""
    black = ok & (out.max(2) < .0022) & ~keep_black
    grow = blur(black[..., None].astype(np.float32), ok, 3)[..., 0] > .10
    good = ok & ~(grow & ~keep_black); out = fill(out, good); nrm = fill(nrm, good)
    bad = blur((nrm[..., 2] < .70)[..., None].astype(np.float32), np.ones_like(ok), 3)[..., 0] > .12
    nrm[~good | bad] = (.5, .5, 1); print('filled', round(float((black).sum()) / max(1, ok.sum()), 4), 'normals flattened', round(float((bad & ok).mean()), 4))
    return out, nrm, fill(rm, good), fill(ao, ok)

def write_png(path, a):
    """a: uint8 (H, W, 3), first row = v 0."""
    a = a[::-1]; raw = b''.join(b'\0' + r.tobytes() for r in a); ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', a.shape[1], a.shape[0], 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 6)) + ch(b'IEND', b''))

def write_mask(path, skin, hair, eye, size=2048):
    m = np.stack([skin, hair, eye], -1).astype(np.float32)
    for _ in range(3): m = (m + np.roll(m, 1, 0) + np.roll(m, -1, 0) + np.roll(m, 1, 1) + np.roll(m, -1, 1)) / 5
    f = m.shape[0] // size; m = m.reshape(size, f, size, f, 3).mean((1, 3)); write_png(path, (np.clip(m, 0, 1) * 255 + .5).astype(np.uint8))

class Skel:
    """Joints of the shared bones (from rig.BONES) plus this fighter's own chains and face bones."""
    def __init__(self, BONES):
        from mathutils import Vector
        self.V = Vector
        self.J = {b: Vector((p[0], -p[2], p[1])) for b, _, p in BONES}; self.parent = {b: q for b, q, _ in BONES}; self.order = [b for b, _, _ in BONES]; self.extra = {}
    def put(self, name, x, y, z):
        """Sided bones are given for the left side (x > 0) and mirrored."""
        if name + 'L' in self.J: self.J[name + 'L'] = self.V((x, y, z)); self.J[name + 'R'] = self.V((-x, y, z))
        else: self.J[name] = self.V((x, y, z))
    def bone(self, name, parent, head): self.order.append(name); self.parent[name] = parent; self.J[name] = self.V(tuple(float(q) for q in head))
    def chain(self, name, parent, pts, stiff=None, tie=None):
        """pts: joints and the end of the last bone. tie: name of the neighbouring CHAIN of the same sheet."""
        for i, p in enumerate(pts[:-1]): self.bone(name + str(i + 1), parent if i == 0 else name + str(i), p)
        t = self.J[name + str(len(pts) - 1)]; d = self.V(tuple(float(q) for q in pts[-1])) - t
        self.extra.setdefault(name + str(len(pts) - 1), {})['tip'] = [d.x, d.z, -d.y]      # Godot axes
        e = self.extra.setdefault(name + '1', {})
        if stiff is not None: e['stiff'] = float(stiff)
        if tie: e['tie'] = tie + '1'

def chain_weights(co, pts, soft=.35):
    """For vertices co: share of each bone of a polyline chain, by the place along the chain. Returns [(N,) per bone] and the arc position 0..n."""
    P = np.array(pts, np.float32); best = np.full(len(co), 1e9, np.float32); s = np.zeros(len(co), np.float32)
    for i in range(len(P) - 1):
        a, e = P[i], P[i + 1] - P[i]; L2 = float(e @ e); t = ((co - a) @ e) / L2; tc = np.clip(t, 0 if i else -1e3, 1 if i < len(P) - 2 else 1e3); d = np.linalg.norm(co - a - tc[:, None] * e, axis=1)
        m = d < best; best[m] = d[m]; s[m] = i + tc[m]
    n = len(P) - 1; up = [ss(i - soft, i + soft, s) for i in range(1, n)]
    out = []
    for i in range(n):
        a = up[i - 1] if i else 1.; b = up[i] if i < n - 1 else 0.; out.append(np.clip(a - b, 0, 1) * np.ones_like(s))
    return out, s

def finalize(order, w, n, co, tri, free=None, rounds=5, locked=None):
    """w: bone -> (N,) or scalar. Smooth along the surface, keep four, normalise. free: 0..1 per vertex how much it may be smoothed."""
    M = np.stack([np.broadcast_to(np.asarray(w.get(b, 0), np.float32), (n,)) for b in order], 1).astype(np.float32); M = np.clip(M, 0, None)
    e = np.unique(np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1), axis=0); deg = np.maximum(np.bincount(e.ravel(), minlength=n), 1)[:, None]
    f = (np.ones(n) if free is None else free).astype(np.float32)
    for _ in range(rounds):
        q = np.zeros_like(M); np.add.at(q, e[:, 0], M[e[:, 1]]); np.add.at(q, e[:, 1], M[e[:, 0]]); M += (q / deg - M) * (.5 * f)[:, None]
    o4 = np.argsort(-M, 1)[:, :4]; v4 = np.take_along_axis(M, o4, 1); v4[v4 < .01] = 0; s = v4.sum(1); assert s.min() > .05, ('vertices without weight', int((s <= .05).sum()), co[s <= .05][:8]); v4 /= s[:, None]
    return o4, v4

def armature(S, ob, sk, o4, v4, name):
    import bpy
    arm = bpy.data.armatures.new('Armature'); ar = bpy.data.objects.new('Armature', arm); S.collection.objects.link(ar); bpy.context.view_layer.objects.active = ar; bpy.ops.object.mode_set(mode='EDIT')
    for b in sk.order:
        q = arm.edit_bones.new(b); q.head = sk.J[b]; q.tail = sk.J[b] + sk.V((0, 0, .03)); q.roll = 0
        if sk.parent[b]: q.parent = arm.edit_bones[sk.parent[b]]
    bpy.ops.object.mode_set(mode='OBJECT')
    for b, e in sk.extra.items():
        for k, v in e.items(): arm.bones[b][k] = v; ar.pose.bones[b][k] = v      # the glTF exporter takes bone extras from the pose bone
    for i, b in enumerate(sk.order):
        g = ob.vertex_groups.new(name=b)
        for k in range(4):
            m = np.nonzero((o4[:, k] == i) & (v4[:, k] > 0))[0]
            for q in np.unique(np.round(v4[m, k], 3)): g.add(m[np.round(v4[m, k], 3) == q].tolist(), float(q), 'REPLACE')
    ob.modifiers.new('Armature', 'ARMATURE').object = ar; ob.parent = ar; ob.name = ob.data.name = name
    return ar

def export(S, ob, ar, fid, work, out, base, rm, ao, nrm):
    """base linear, rm (R roughness, G metal), ao, nrm: arrays. Writes work/rigged.blend and out/<fid>.glb with albedo, ORM and normal."""
    import bpy
    ob.data.validate()                                            # a duplicate face from a lining or a cap makes exporters complain
    def image(name, a, data):
        im = bpy.data.images.new(name, a.shape[1], a.shape[0], alpha=False); im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'; px = np.ones(a.shape[:2] + (4,), np.float32); px[..., :3] = np.clip(a, 0, 1); im.pixels.foreach_set(px.ravel())
        im.filepath_raw = os.path.join(work, name + '.png'); im.file_format = 'PNG'; im.save(); im.pack(); return im
    i1 = image(fid + '_albedo', srgb(base), False); i2 = image(fid + '_orm', np.concatenate([ao[..., :1], rm[..., :1], rm[..., 1:2]], 2), True); i3 = image(fid + '_normal', nrm, True)
    mat = bpy.data.materials.new(fid); mat.use_nodes = True; nt = mat.node_tree; p = next(q for q in nt.nodes if q.type == 'BSDF_PRINCIPLED')
    def tex(im): t = nt.nodes.new('ShaderNodeTexImage'); t.image = im; return t.outputs[0]
    nt.links.new(tex(i1), p.inputs['Base Color']); sep = nt.nodes.new('ShaderNodeSeparateColor'); nt.links.new(tex(i2), sep.inputs[0]); nt.links.new(sep.outputs[1], p.inputs['Roughness']); nt.links.new(sep.outputs[2], p.inputs['Metallic'])
    nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tex(i3), nm.inputs['Color']); nt.links.new(nm.outputs[0], p.inputs['Normal']); ob.data.materials.clear(); ob.data.materials.append(mat)
    for q in list(ob.data.attributes):
        if q.name in ('part', 'flow', 'mouth'): ob.data.attributes.remove(q)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(work, 'rigged.blend'))
    os.makedirs(out, exist_ok=True); bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); ar.select_set(True)
    path = os.path.join(out, fid + '.glb')
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format='GLB', export_animations=False, export_extras=True, export_yup=True, export_all_influences=False, export_tangents=True, export_image_format='AUTO', export_def_bones=False)
    ob.data.calc_loop_triangles()
    print('bones', len(ar.data.bones), 'triangles', len(ob.data.loop_triangles), 'vertices', len(ob.data.vertices), 'glb MB', round(os.path.getsize(path) / 1e6, 1))

# ---- generic body weights (first users: HISAME, HITMAN). J: joints in the space of co, left side x > 0. ----------------------------------
def seg_dist(P, pts):
    """Distance of points P to a polyline, and the arc position (segment index + t)."""
    best = np.full(len(P), 1e9, np.float32); u = np.zeros(len(P), np.float32)
    for i in range(len(pts) - 1):
        a, e = np.array(pts[i], np.float32), np.array(pts[i + 1], np.float32) - np.array(pts[i], np.float32); t = np.clip((P - a) @ e / max(float(e @ e), 1e-9), 0, 1); d = np.linalg.norm(P - a - t[:, None] * e, axis=1)
        m = d < best; best[m] = d[m]; u[m] = i + t[m]
    return best, u

def body_weights(co, J, add, limb, low, head, neck, clav=.65, knee_w=.065, elbow_w=.045, wrist=(-.022, .022)):
    """Spine, arms with hands and fingers, legs. limb/low: how much a vertex belongs to an arm / a leg (0..1); head/neck: ramps from the caller."""
    x, y, z = co.T; ax = np.abs(x); n = len(co); Z = lambda b: J[b].z; X = lambda b: J[b].x
    trunk = (1 - limb) * (1 - low)
    hs, sc = ss(Z('spine') - .06, Z('spine') + .06, z), ss(Z('chest') - .09, Z('chest') + .07, z)
    up = np.maximum(neck, head)
    cl = clav * ss(.04, .17, ax) * ss(Z('upperArmL') - .13, Z('upperArmL') - .02, z) * (1 - up)
    add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - up) * (1 - cl))
    add('neck', trunk * hs * sc * np.clip(up - head, 0, 1)); add('head', trunk * hs * sc * head)
    Pm = np.stack([ax, y, z], 1).astype(np.float32); jv = lambda b: (J[b + 'L'].x, J[b + 'L'].y, J[b + 'L'].z)
    beyond = lambda a, b: (np.array(jv(b)) + (np.array(jv(b)) - np.array(jv(a))) * .9)
    fingers = ('index', 'middle', 'ring', 'pinky')
    fd = [seg_dist(Pm, [jv('hand'), jv(f + '1'), jv(f + '2'), jv(f + '3'), beyond(f + '2', f + '3')]) for f in fingers]
    td, tu = seg_dist(Pm, [jv('thumb1'), jv('thumb2'), jv('thumb3'), beyond('thumb2', 'thumb3')])
    D = np.stack([d for d, _ in fd], 1); lane = D.argmin(1)
    for s, sg in (('L', 1), ('R', -1)):
        side = ss(-.012, .012, x * sg); on = (x * sg > 0).astype(np.float32)
        add('clavicle' + s, trunk * hs * sc * cl * on)
        el = ss(-elbow_w, elbow_w, ax - X('foreArmL')); wr = ss(wrist[0], wrist[1], ax - X('handL')); arm = limb * on
        add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
        th = (1 - ss(-.006, .006, td - D.min(1))) * ss(X('handL') - .005, X('handL') + .02, ax)
        k1, k2 = ss(.85, 1.15, tu), ss(1.85, 2.15, tu)
        add('thumb1' + s, hand * th * (1 - k1)); add('thumb2' + s, hand * th * k1 * (1 - k2)); add('thumb3' + s, hand * th * k1 * k2)
        rest = hand * (1 - th); kn = np.zeros(n, np.float32)
        for i, f in enumerate(fingers):
            jx = [J[f + str(q) + 'L'].x for q in (1, 2, 3)]; m = rest * (lane == i); k = [ss(-.011, .011, ax - jx[0]), ss(-.007, .007, ax - jx[1]), ss(-.006, .006, ax - jx[2])]
            add(f + '1' + s, m * k[0] * (1 - k[1])); add(f + '2' + s, m * k[1] * (1 - k[2])); add(f + '3' + s, m * k[2]); kn += (lane == i) * k[0]
        add('hand' + s, rest * (1 - kn))
        leg = low * side; fz = Z('footL'); kz = z - .12 * (y - J['shinL'].y); knee = 1 - ss(Z('shinL') - knee_w, Z('shinL') + knee_w, kz)
        ank = 1 - ss(fz - .025, fz + .03, z - .15 * np.clip(J['footL'].y - y - .03, 0, .1)); toe = ss(0, .035, J['toeL'].y + .015 - y) * (z < fz)
        add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)

def fixed_pieces(M_order, o4, v4, pieces):
    """Lays rigid pieces over finished weights: pieces = [(mask 0..1, {bone: weight})]."""
    n = len(o4); M = np.zeros((n, len(M_order)), np.float32); np.put_along_axis(M, o4, v4.astype(np.float32), 1)
    for mask, bones in pieces:
        t = np.zeros(len(M_order), np.float32)
        for b, v in bones.items(): t[M_order.index(b)] = v
        M = M * (1 - mask[:, None]) + t[None] * mask[:, None]
    o = np.argsort(-M, 1)[:, :4]; v = np.take_along_axis(M, o, 1); v[v < .01] = 0; v /= v.sum(1, keepdims=True); return o, v
