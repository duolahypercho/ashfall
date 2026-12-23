# Shared by the SEIRAN and LINGYU scripts: pictures of the part labels, cutting loose / closing / lining, body and chain weights.
import bpy, bmesh, os, math, numpy as np
from mathutils import Vector
import riglib as R
ss = R.ss

COLS = [(.55, .55, .55), (.1, .3, 1), (.1, .8, .2), (1, .6, .1), (1, .1, .8), (.9, .9, .2), (1, .05, .05), (.05, .9, .9), (.5, .1, .9), (.4, .2, .05), (.05, .3, .15), (1, .7, .75)]

def get(col, attr, k, t=np.float32):
    a = np.empty(len(col) * k, t); col.foreach_get(attr, a); return a.reshape(-1, k) if k > 1 else a

def show_parts(ob, lab, out, views=('front', 'back', 'left', 'right', 'q', 'qb'), size=700, at=.5, zoom=1.08):
    """Flat lit colours per part label, a little shading from the normals."""
    os.makedirs(out, exist_ok=True); S = bpy.context.scene; me = ob.data
    a = me.color_attributes.new('lab', 'FLOAT_COLOR', 'CORNER')
    c = np.ones((len(me.loops), 4), np.float32); c[:, :3] = np.array(COLS, np.float32)[np.repeat(lab.astype(int), 3)]; a.data.foreach_set('color', c.ravel())
    m = bpy.data.materials.new('lab'); m.use_nodes = True; nt = m.node_tree; o = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'); em = nt.nodes.new('ShaderNodeEmission')
    at_ = nt.nodes.new('ShaderNodeAttribute'); at_.attribute_name = 'lab'; geo = nt.nodes.new('ShaderNodeNewGeometry'); dot = nt.nodes.new('ShaderNodeVectorMath'); dot.operation = 'DOT_PRODUCT'
    nt.links.new(geo.outputs['Normal'], dot.inputs[0]); nt.links.new(geo.outputs['Incoming'], dot.inputs[1]); mul = nt.nodes.new('ShaderNodeVectorMath'); mul.operation = 'SCALE'
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs['To Min'].default_value = .25; nt.links.new(dot.outputs['Value'], mr.inputs['Value'])
    nt.links.new(at_.outputs['Color'], mul.inputs[0]); nt.links.new(mr.outputs[0], mul.inputs['Scale']); nt.links.new(mul.outputs[0], em.inputs[0]); nt.links.new(em.outputs[0], o.inputs[0])
    old = list(me.materials); me.materials.clear(); me.materials.append(m)
    S.render.engine = 'CYCLES'; S.cycles.samples = 4; S.cycles.use_denoising = False; S.view_settings.view_transform = 'Standard'; S.cycles.device = 'GPU'
    pr = bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type = 'METAL'; pr.get_devices()
    for d in pr.devices: d.use = True
    w = bpy.data.worlds.new('w2'); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[0].default_value = (.8, .8, .8, 1); S.world = w
    cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); cam.data.type = 'ORTHO'; S.collection.objects.link(cam); S.camera = cam
    V = dict(front=(0, -1, 0), back=(0, 1, 0), left=(1, 0, 0), right=(-1, 0, 0), q=(.8, -1, .2), qb=(-.6, 1, .25), top=(0, -.05, 1))
    H = max(v.co.z for v in me.vertices); S.render.resolution_x = S.render.resolution_y = size
    for v in views:
        d = Vector(V[v]).normalized(); t = Vector((0, 0, H * at)); cam.location = t + d * 4; cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler(); cam.data.ortho_scale = H * zoom
        S.render.filepath = os.path.join(out, v + '.png'); bpy.ops.render.render(write_still=True)
    me.materials.clear()
    for q in old: me.materials.append(q)
    me.color_attributes.remove(me.color_attributes['lab']); bpy.data.objects.remove(cam)

# ---------------------------------------------------------------------------------------------------------------- cutting loose
def cut_loose(bm, part, split, decide):
    """split(f1, f2, edge) -> bool: cut here. decide(own part, other part, mid point) -> 'fill' | 'rise' | None for each new rim.
    Returns the edges to fill and the rim edges to rise."""
    key = lambda e: tuple(sorted(tuple(round(c, 6) for c in v.co) for v in e.verts))
    cut, partner = [], {}
    for e in bm.edges:
        if len(e.link_faces) == 2:
            a, b = e.link_faces
            if a[part] != b[part] and split(a, b, e): cut.append(e); partner[key(e)] = (a[part], b[part])
    bmesh.ops.split_edges(bm, edges=cut)
    fill, rise = [], []
    for e in bm.edges:
        if len(e.link_faces) != 1: continue
        k = key(e)
        if k not in partner: continue
        own = e.link_faces[0][part]; a, b = partner[k]; other = b if own == a else a
        what = decide(own, other, (e.verts[0].co + e.verts[1].co) / 2)
        if what == 'fill': fill.append(e)
        elif what == 'rise': rise.append(e)
    print('cut edges', len(cut), 'to fill', len(fill), 'to rise', len(rise))
    return fill, rise

def close(bm, part, edges, depth=.012, paint=None):
    """Closes the openings with a fan per connected rim: the centre sits a little inside, each triangle takes the plain colour of the face at its rim edge.
    Works for whole loops and for the open arcs left where a cut simply ends."""
    uvl = bm.loops.layers.uv.active; flag = bm.faces.layers.int.get('fill') or bm.faces.layers.int.new('fill'); bm.normal_update(); at = {}
    for e in edges:
        for v in e.verts: at.setdefault(v, []).append(e)
    seen = set(); made = 0
    for e0 in edges:
        if e0 in seen: continue
        comp = []; st = [e0]; seen.add(e0)
        while st:
            e = st.pop(); comp.append(e)
            for v in e.verts:
                for f in at[v]:
                    if f not in seen and f.link_faces[0][part] == e.link_faces[0][part]: seen.add(f); st.append(f)
        verts = {v for e in comp for v in e.verts}
        if len(comp) < 2: continue
        mid = sum((v.co for v in verts), Vector()) / len(verts); nn = sum((e.link_faces[0].normal for e in comp), Vector())
        nn = nn.normalized() if nn.length > 1e-6 else Vector((0, 1, 0))
        size = max((v.co - mid).length for v in verts); cp = mid - nn * min(depth * .5, size * .25); c = bm.verts.new(cp)
        N = 4; rows = {v: [v] for v in verts}                     # rings from the rim to the middle: a membrane, not long thin spokes
        for v in verts:
            for k in range(1, N): rows[v].append(bm.verts.new(v.co.lerp(cp, k / N)))
            rows[v].append(c)
        for e in comp:
            f = e.link_faces[0]; l = e.link_loops[0]; uv = l[uvl].uv.copy(); own = f[part]
            p, q = l.link_loop_next.vert, l.vert
            alt = paint(own, mid) if paint else None
            for k in range(N):
                vs = (rows[p][k], rows[q][k], rows[q][k + 1], rows[p][k + 1]) if k < N - 1 else (rows[p][k], rows[q][k], c)
                try: g = bm.faces.new(vs)
                except ValueError: continue
                g[part] = own; g[flag] = 1; g.smooth = True; made += 1
                for u in g.loops: u[uvl].uv = uv if alt is None else alt + Vector(((u.vert.co.x - mid.x) * .01, (u.vert.co.z - mid.z) * .01))
        inner = [v for r in rows.values() for v in r[1:-1]] + [c]
        for _ in range(60): bmesh.ops.smooth_vert(bm, verts=inner, factor=.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    print('filled triangles', made)

def line(bm, part, faces, thick):
    """An inner side for a sheet: the faces copied `thick` inwards, sharing the rim."""
    uvl = bm.loops.layers.uv.active; bm.normal_update(); vn = {v: v.normal.copy() for f in faces for v in f.verts}; inner = {}
    def get_(v):
        if v not in inner:
            edge = any(len(e.link_faces) == 1 for e in v.link_edges); inner[v] = v if edge else bm.verts.new(v.co - vn[v] * thick)
        return inner[v]
    made = 0
    for f in faces:
        if f.normal.z < -.6: continue
        src = list(reversed(f.loops[:])); vs = [get_(l.vert) for l in src]
        if len(set(vs)) < 3 or all(a is l.vert for a, l in zip(vs, src)): continue
        try: g = bm.faces.new(vs)
        except ValueError: continue
        g[part] = f[part]; g.smooth = True; made += 1
        for l, m in zip(g.loops, src): l[uvl].uv = m[uvl].uv
    print('lining faces', made)

# ---------------------------------------------------------------------------------------------------------------- weights
FINGERS = ('index', 'middle', 'ring', 'pinky')

def body_weights(co, J, tips, add, n):
    """The shared skeleton's weights from this body's own joints (Blender axes). tips: finger/thumb end points of the left hand."""
    x, y, z = co.T; ax = np.abs(x); P = np.stack([ax, y, z], 1)
    j = lambda b: np.array(J[b + 'L'] if b + 'L' in J else J[b], np.float32)
    sh, el_, wr_, th, kn, ft, toe_ = j('upperArm'), j('foreArm'), j('hand'), j('thigh'), j('shin'), j('foot'), j('toe')
    limb = ss(-.04, .04, ax - (sh[0] + .30 * np.maximum(0, sh[2] - .02 - z))) * (z > sh[2] - .16)
    low = 1 - ss(th[2] - .09, th[2] + .05, z - .10 * np.clip(ax - .10, 0, .1))
    trunk = (1 - limb) * (1 - low)
    hs, sc = ss(J['spine'].z - .055, J['spine'].z + .055, z), ss(J['chest'].z - .07, J['chest'].z + .07, z)
    up = ss(J['neck'].z - .02, J['neck'].z + .03, z) * (ax < .10); hd = ss(J['head'].z - .028, J['head'].z + .025, z + np.clip(-.02 - (y - J['head'].y), 0, .05))
    clav = .65 * ss(.05, sh[0], ax) * ss(sh[2] - .11, sh[2] - .02, z) * (1 - up)
    add('hips', trunk * (1 - hs)); add('spine', trunk * hs * (1 - sc)); add('chest', trunk * hs * sc * (1 - np.maximum(up, hd)) * (1 - clav))
    add('neck', trunk * np.maximum(up, hd) * (1 - hd)); add('head', trunk * hd)
    def seg_t(pts):                                                  # distance to a polyline and arc length on it
        best = np.full(n, 1e9); s = np.zeros(n); acc = 0.
        for a, b in zip(pts[:-1], pts[1:]):
            d = b - a; L = np.linalg.norm(d); t = np.clip((P - a) @ d / (d @ d), 0, 1); q = np.linalg.norm(P - a - t[:, None] * d, axis=1); m = q < best; best[m] = q[m]; s[m] = acc + t[m] * L; acc += L
        return best, s
    fpts = {f: [j(f + str(k)) for k in (1, 2, 3)] + [np.array(tips[f], np.float32)] for f in FINGERS + ('thumb',)}
    lanes = np.stack([np.abs(y - np.interp(ax, [p[0] for p in fpts[f]], [p[1] for p in fpts[f]])) for f in FINGERS], 1); lane = np.argmin(lanes, 1)
    dth, sth = seg_t(fpts['thumb']); dfi = np.min(np.stack([seg_t([np.array(wr_, np.float32)] + fpts[f])[0] for f in FINGERS], 1), 1)
    index_y = np.interp(ax, [p[0] for p in fpts['index']], [p[1] for p in fpts['index']])
    for s, sg in (('L', 1), ('R', -1)):
        side = ss(-.012, .012, x * sg); on = (x * sg > 0).astype(np.float32)
        add('clavicle' + s, trunk * hs * sc * clav * on)
        el, wr = ss(-.038, .038, ax - el_[0]), ss(-.02, .02, ax - wr_[0]); arm = limb * on
        add('upperArm' + s, arm * (1 - el)); add('foreArm' + s, arm * el * (1 - wr)); hand = arm * wr
        T = fpts['thumb']; l1 = np.linalg.norm(T[1] - T[0]); l2 = l1 + np.linalg.norm(T[2] - T[1])
        th_ = (1 - ss(.016, .026, dth)) * (y < index_y - .011) * ss(-.012, .012, sth - .012)
        k1, k2 = ss(-.008, .008, sth - l1), ss(-.006, .006, sth - l2)
        add('thumb1' + s, hand * th_ * (1 - k1)); add('thumb2' + s, hand * th_ * k1 * (1 - k2)); add('thumb3' + s, hand * th_ * k1 * k2)
        rest = hand * (1 - th_); used = np.zeros(n, np.float32)
        for i, f in enumerate(FINGERS):
            jx = [p[0] for p in fpts[f]]; m = rest * (lane == i); k = [ss(-.011, .011, ax - jx[0]), ss(-.007, .007, ax - jx[1]), ss(-.006, .006, ax - jx[2])]
            add(f + '1' + s, m * k[0] * (1 - k[1])); add(f + '2' + s, m * k[1] * (1 - k[2])); add(f + '3' + s, m * k[2]); used += (lane == i) * k[0]
        add('hand' + s, rest * (1 - used))
        leg = low * side * (1 - limb); kz = z - .12 * (y - kn[1]); knee = 1 - ss(kn[2] - .07, kn[2] + .07, kz)
        ank = 1 - ss(ft[2] - .02, ft[2] + .032, z - .15 * np.clip(-(y - ft[1]) - .02, 0, .1)); toe = ss(-toe_[1] - .015, -toe_[1] + .02, -y) * (z < .1)
        add('thigh' + s, leg * (1 - knee)); add('shin' + s, leg * knee * (1 - ank)); add('foot' + s, leg * ank * (1 - toe)); add('toe' + s, leg * ank * toe)

class Weights(dict):
    def __init__(self, n): super().__init__(); self.n = n
    def add(self, bone, val): self[bone] = self.get(bone, 0) + val * np.ones(self.n, np.float32)
    def take(self, free, parts):                                     # hand a share of each vertex over to other bones
        for b in self: self[b] = self[b] * (1 - free)
        for b, v in parts.items(): self.add(b, free * v)

def hang(w, co, chains, amount, sigma=.03):
    """chains: (name, pts). Gives `amount` of each vertex to the chains nearest to it, along their bones."""
    idx = np.nonzero(amount > 1e-4)[0]
    if not len(idx): return
    q = co[idx]; D = []; B = []
    for name, pts in chains:
        P = np.array(pts, np.float32); best = np.full(len(q), 1e9)
        for a, b in zip(P[:-1], P[1:]):
            d = b - a; t = np.clip((q - a) @ d / (d @ d), 0, 1); best = np.minimum(best, np.linalg.norm(q - a - t[:, None] * d, axis=1))
        D.append(best); B.append(R.chain_weights(q, pts)[0])
    D = np.stack(D, 1); g = np.exp(-(D - D.min(1, keepdims=True)) / sigma); g /= g.sum(1, keepdims=True); parts = {}
    for k, (name, pts) in enumerate(chains):
        for i, share in enumerate(B[k]):
            v = np.zeros(w.n, np.float32); v[idx] = g[:, k] * share; parts[name + str(i + 1)] = v
    w.take(amount.astype(np.float32), parts)

def ring(w, co, chains, angles, centre, amount, gap=None):
    """A skirt: chains around the body at `angles` (radians from the front, his left positive, rising). gap = index of the chain
    before the opening: no weight is shared across it."""
    idx_ = np.nonzero(amount > 1e-4)[0]
    if not len(idx_): return
    q = co[idx_]; A = np.array(angles); n = len(A); phi = np.arctan2(q[:, 0] - centre[0], -(q[:, 1] - centre[1]))
    hi = np.searchsorted(A, phi) % n; lo = (hi - 1) % n; g = (A[hi] - A[lo]) % (2 * np.pi); f = ((phi - A[lo]) % (2 * np.pi)) / g
    if isinstance(gap, dict):                                    # several openings: {chain before it: height below which it is open}
        f = ss(0, 1, f) * .5 + f * .5
        for k_, top in gap.items(): f = np.where((lo == k_) & (q[:, 2] < top), (f > .5) * 1., f)
    elif gap is not None: f = np.where(lo == gap, (f > .5) * 1., f)
    parts = {}
    for k, (name, pts) in enumerate(chains):
        lat = np.where(lo == k, 1 - f, 0) + np.where(hi == k, f, 0)
        for i, share in enumerate(R.chain_weights(q, pts)[0]):
            v = np.zeros(w.n, np.float32); v[idx_] = lat * share; parts[name + str(i + 1)] = v
    w.take(amount.astype(np.float32), parts)
