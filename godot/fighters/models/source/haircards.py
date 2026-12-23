# Hair made of ribbons with fine strands, grown along every lock of the sculpted hair. Called by export_extras.py for the fighters listed in HAIR; not run on its own.
# build(ob, ar, fid) -> new object "haircards", skinned like the hair below it. flow_tangents(glb, ob) writes the direction of the hair into the tangents of the body mesh.
# Ribbon mesh: uv = strand atlas (u from root to tip), uv2 = (random per ribbon, height above the lock 0..1), colour = calm hair colour, tangent = along the hair.
import bpy, os, json, struct, numpy as np
from mathutils import Vector, kdtree
from mathutils.bvhtree import BVHTree
here = os.path.dirname(os.path.abspath(__file__))
# One or more zones per fighter. gap: distance between ribbons, length, width (m); lift: how far the top ribbons stand off; loose: share of single flying hairs; past: how far tips run on
# beyond the lock; lo, hi: limits in Blender axes (z up, y back); cut: share of the strongest hair value in the mask that counts as hair; droop: gravity on the tips
HAIR = {
    "raiken": [dict(gap=.0062, length=.15, width=.011, lift=.0035, loose=.10, past=.022)],
    "seiran": [dict(gap=.0090, length=.30, width=.012, lift=.0045, loose=.12, past=.040, droop=2)],
    "hisame": [dict(gap=.0066, length=.22, width=.010, lift=.0022, loose=.07, past=.020, lo=(-.13, -9, 1.60)), dict(gap=.0085, length=.075, width=.011, lift=.012, loose=.05, past=.018, hi=(9, 9, 1.60))],
    "hitman": [dict(gap=.0048, length=.085, width=.008, lift=.0022, loose=.08, past=.012)],
    "lingyu": [dict(gap=.0070, length=.26, width=.010, lift=.0026, loose=.08, past=.028, droop=2)],
    "gozan":  [dict(gap=.0150, length=.18, width=.017, lift=.006, loose=.06, past=.030, droop=1.5, lo=(-.55, -9, 1.5), hi=(.55, 9, 9))],
    "enma":   [dict(gap=.0105, length=.20, width=.016, lift=.007, loose=.10, past=.040, droop=1.5)],
    "jackpot": [dict(gap=.0072, length=.15, width=.007, lift=.0025, loose=.10, past=.016)],
    "wukong": [dict(gap=.0085, length=.13, width=.012, lift=.005, loose=.10, past=.024, lo=(-9, -9, 1.28), cut=.35), dict(gap=.0135, length=.085, width=.013, lift=.009, loose=.05, past=.016, hi=(9, 9, 1.28), cut=.35)],
}

def norm(a): return a / (np.linalg.norm(a, axis=-1, keepdims=True) + 1e-9)

def hair_of(ob, fid, o):
    me = ob.data; n = len(me.vertices); im = bpy.data.images.load(os.path.join(here, "..", fid, fid + "_mask.png")); im.colorspace_settings.name = "Non-Color"
    r = im.size[0]; px = np.empty(r * r * 4, np.float32); im.pixels.foreach_get(px); G = px.reshape(r, r, 4)[..., 1]
    uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2); vi = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", vi)
    ij = np.clip((uv * r).astype(int), 0, r - 1); g = np.zeros(n); np.maximum.at(g, vi, G[ij[:, 1], ij[:, 0]])
    alb = bpy.data.images.load(os.path.join(here, "work", fid, fid + "_albedo.png")); R = alb.size[0]; ax = np.empty(R * R * 4, np.float32); alb.pixels.foreach_get(ax); ax = ax.reshape(R, R, 4)[..., :3]
    ij = np.clip((uv * R).astype(int), 0, R - 1); c = ax[ij[:, 1], ij[:, 0]]; col = np.zeros((n, 3)); k = np.zeros(n); np.add.at(col, vi, c); np.add.at(k, vi, 1); col /= np.maximum(k, 1)[:, None]
    bpy.data.images.remove(im); bpy.data.images.remove(alb)
    return g, col

def spread(e, v, m, times, keep=.4):
    """Averages v over the edges between vertices of the mask m."""
    ok = m[e[:, 0]] & m[e[:, 1]]; a, b = e[ok, 0], e[ok, 1]; d = np.maximum(np.bincount(np.r_[a, b], minlength=len(m)), 1).reshape((-1,) + (1,) * (v.ndim - 1))
    for _ in range(times): q = np.zeros_like(v); np.add.at(q, a, v[b]); np.add.at(q, b, v[a]); v = np.where((d > 0) & m.reshape(d.shape), keep * v + (1 - keep) * q / d, v)
    return v

def flow_of(ob, m):
    me = ob.data; n = len(me.vertices); co = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3).astype(np.float64); N = np.empty(n * 3, np.float32); me.vertices.foreach_get("normal", N); N = N.reshape(-1, 3).astype(np.float64)
    e = np.empty(len(me.edges) * 2, np.int32); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2); d = co[e[:, 1]] - co[e[:, 0]]; L = np.linalg.norm(d, axis=1) + 1e-9
    b = (N[e[:, 1]] - N[e[:, 0]]) / L[:, None]; C = (b[:, :, None] * b[:, None, :]) * L[:, None, None]; T = np.zeros((n, 3, 3)); np.add.at(T, e[:, 0], C); np.add.at(T, e[:, 1], C)
    T = spread(e, T, m, 16); T += N[:, :, None] * N[:, None, :] * (np.trace(T, axis1=1, axis2=2)[:, None, None] * 10 + 1); f = np.linalg.eigh(T)[1][:, :, 0]; f = norm(f - N * (f * N).sum(1, keepdims=True))
    return co, N, e, f

def build(ob, ar, fid):
    zones = HAIR[fid]; rng = np.random.default_rng(3); me = ob.data; g, col = hair_of(ob, fid, None); m = g > g.max() * max(z.get("cut", .5) for z in zones)
    co, N, e, flow = flow_of(ob, m); head = ar.matrix_world @ ar.data.bones["head"].head_local; head = np.array(head) + [0, .02, .10]
    away = norm(co - head); flow *= np.where((flow * away).sum(1) < 0, -1, 1)[:, None]                          # hair runs away from the middle of the head
    soft = norm(spread(e, N, m, 10)); calm = spread(e, col, m, 12)
    me.calc_loop_triangles(); tri = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("vertices", tri); tri = tri.reshape(-1, 3); th = tri[m[tri].all(1)]
    hair = BVHTree.FromPolygons([tuple(v) for v in co], [tuple(t) for t in th.tolist()]); whole = BVHTree.FromPolygons([tuple(v) for v in co], [tuple(t) for t in tri.tolist()])
    def at(p, far=.02):
        q, nn, i, dist = hair.find_nearest(Vector(p), far)
        if q is None: return None
        t = th[i]; q = np.array(q); a, b, c = co[t]; v0, v1, v2 = b - a, c - a, q - a; d00, d01, d11, d20, d21 = v0 @ v0, v0 @ v1, v1 @ v1, v2 @ v0, v2 @ v1; den = d00 * d11 - d01 * d01
        if abs(den) < 1e-18: w = np.array([1., 0, 0])
        else: y = (d11 * d20 - d01 * d21) / den; z = (d00 * d21 - d01 * d20) / den; w = np.clip([1 - y - z, y, z], 0, 1); w /= w.sum()
        return q, t, w, np.array(nn)
    step = .006; ribbons = []; buried = 0
    for P in zones:
      mid = co[th].mean(1); inside = ((mid >= P.get("lo", (-9, -9, -9))) & (mid <= P.get("hi", (9, 9, 9)))).all(1)
      A = np.linalg.norm(np.cross(co[th[:, 1]] - co[th[:, 0]], co[th[:, 2]] - co[th[:, 0]]), axis=1) / 2 * inside; want = int(A.sum() / P["gap"] ** 2 * 2.2)
      f = rng.choice(len(th), want, p=A / A.sum()); r1, r2 = np.sqrt(rng.random(want)), rng.random(want); W = np.c_[1 - r1, r1 * (1 - r2), r1 * r2]; seeds = (co[th[f]] * W[..., None]).sum(1)
      # Poisson: drop seeds that sit too near an earlier one or deep between other locks
      kd = kdtree.KDTree(want); [kd.insert(Vector(s), i) for i, s in enumerate(seeds)]; kd.balance(); keep = np.ones(want, bool); order = []
      for i in range(want):
          if not keep[i]: continue
          order.append(i)
          for _, j, _ in kd.find_range(Vector(seeds[i]), P["gap"]):
              if j > i: keep[j] = False
      for i in order:
          h = at(seeds[i])
          if h is None: continue
          n0 = h[3]; free = 0
          for k in range(7): dr = norm(n0 + rng.normal(size=3) * .55); free += whole.ray_cast(Vector(h[0] + n0 * .0015), Vector(dr), .035)[0] is None
          if free < 2: buried += 1; continue
          deep = hair.ray_cast(Vector(h[0] - n0 * .0008), Vector(-n0), .05)[3]; thick = .05 if deep is None else deep
          ends = []
          for sign, reach in ((-1, P["length"] * rng.uniform(.25, .5)), (1, P["length"] * rng.uniform(.6, 1.1))):
              pts = []; p, t, w, nn = h; d = norm((flow[t] * w[:, None]).sum(0)) * sign; wrapped = False
              for _ in range(int(reach / step)):
                  fl = (flow[t] * w[:, None]).sum(0); fl = fl * np.sign(fl @ d) if fl @ d else d; d2 = norm(d * .45 + norm(fl) * .55); q = at(p + d2 * step, .012)
                  if q is None or (q[0] - p) @ d2 < step * .45 or q[3] @ nn < -.1: wrapped = True; break
                  p, t, w, nn = q; d = d2; pts.append(q)
              ends.append((pts, wrapped, d))
          (back, _, _), (fore, wrapped, d) = ends; line = back[::-1] + [h] + fore
          if len(line) < 5: continue
          X = np.array([q[0] for q in line]); NN = norm(np.array([(soft[q[1]] * q[2][:, None]).sum(0) for q in line])); CC = np.array([(calm[q[1]] * q[2][:, None]).sum(0) for q in line]); src = [(q[1], q[2]) for q in line]
          if wrapped:                                               # the tip runs on past the lock and thins out
              k = rng.integers(1, 1 + max(1, int(P["past"] / step))); dd = norm(X[-1] - X[-3]); ext = [X[-1] + dd * step * (j + 1) + np.array([0, 0, -1]) * .0004 * P.get("droop", 1) * (j + 1) ** 2 for j in range(k)]
              X = np.r_[X, ext]; NN = np.r_[NN, np.repeat(NN[-1:], k, 0)]; CC = np.r_[CC, np.repeat(CC[-1:], k, 0)]; src += [src[-1]] * k
          ribbons.append((X, NN, CC, src, P, thick))
    # ribbon meshes
    names = [v.name for v in ob.vertex_groups]; vw = [[(x.group, x.weight) for x in v.groups] for v in me.vertices]
    V, NV, CV, UV, UV2, F, GW = [], [], [], [], [], [], []
    for X, NN, CC, src, P, thick in ribbons:
        s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(X, axis=0), axis=1))]; L = s[-1]; SEG = int(np.clip(L / .018, 4, 12)); loose = rng.random() < P["loose"]; layer = rng.random(); row = 3 if loose else rng.choice(3, p=[.45, .35, .2]) if layer < .6 else rng.choice(3, p=[.1, .4, .5])
        for _ in range(3): X[1:-1] = X[1:-1] * .5 + (X[:-2] + X[2:]) * .25                                   # a hair never kinks
        u = np.linspace(0, 1, SEG + 1); xs = np.c_[[np.interp(u * L, s, X[:, k]) for k in range(3)]].T; ns = norm(np.c_[[np.interp(u * L, s, NN[:, k]) for k in range(3)]].T); cs = np.c_[[np.interp(u * L, s, CC[:, k]) for k in range(3)]].T
        t = norm(np.gradient(xs, axis=0)); side = norm(np.cross(ns, t)); roll = rng.normal() * .35 + (rng.normal() * .5 if loose else 0); side = norm(side * np.cos(roll) + ns * np.sin(roll))
        rise = (.0006 + P["lift"] * layer ** 1.5) * np.sin(np.clip(u * 1.9, 0, 1.45)) + (P["lift"] * rng.uniform(1, 3.2) * np.sin(u * np.pi * rng.uniform(.5, 1.0)) if loose else 0); xs = xs + ns * np.asarray(rise)[:, None] + side * (rng.normal() * .0022 * np.sin(u * 3 + rng.uniform(0, 6)))[:, None]
        w = min(P["width"] * rng.uniform(.65, 1.2), thick * 1.3 + .002) * (.62 + .38 * np.sin(np.clip(u * 1.5 + .15, 0, 1) * np.pi)) * np.interp(u, [0, .75, 1], [1, .9, .45]); flip = rng.random() < .5; tint = np.clip(rng.normal(1.0, .07), .82, 1.2); rid = rng.random(); at0 = len(V)
        for j in range(SEG + 1):
            i = min(int(np.searchsorted(s, u[j] * L)), len(src) - 1); tr, ww = src[i]; mix = {}
            for vv, q in zip(tr, ww):
                for gr, wt in vw[vv]: mix[gr] = mix.get(gr, 0) + wt * q
            top = sorted(mix.items(), key=lambda z: -z[1])[:4]; tot = sum(z[1] for z in top) or 1; top = [(gr, wt / tot) for gr, wt in top]
            for k in (-1, 1):
                V.append(xs[j] + side[j] * w[j] * .5 * k); NV.append(norm(ns[j] + side[j] * k * .28)); CV.append((*np.clip(cs[j] * tint, 0, 1), 1.0)); y = (k * (-1 if flip else 1) * .47 + .5 + row) / 4; UV.append((u[j], 1 - y)); UV2.append((rid, layer if not loose else 1.0)); GW.append(top)
            if j: q = at0 + j * 2; F.append((q - 2, q - 1, q + 1, q))
    for o in [o for o in bpy.data.objects if o.name.startswith("haircards")]: bpy.data.objects.remove(o)
    md = bpy.data.meshes.new("haircards"); md.from_pydata([tuple(v) for v in V], [], F); md.polygons.foreach_set("use_smooth", [True] * len(F)); lv = np.empty(len(md.loops), np.int32); md.loops.foreach_get("vertex_index", lv)
    for nm, a in (("UVMap", UV), ("UV2", UV2)): md.uv_layers.new(name=nm).data.foreach_set("uv", np.array(a, np.float32)[lv].ravel())
    ca = md.color_attributes.new("Col", "FLOAT_COLOR", "POINT"); ca.data.foreach_set("color", np.array(CV, np.float32).ravel()); md.color_attributes.active_color = ca; md.color_attributes.render_color_index = 0
    md.normals_split_custom_set_from_vertices([tuple(v) for v in NV]); mat = bpy.data.materials.new("haircards"); mat.use_nodes = True; md.materials.append(mat)
    b = next(x for x in mat.node_tree.nodes if x.type == "BSDF_PRINCIPLED"); vc = mat.node_tree.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"; mat.node_tree.links.new(vc.outputs[0], b.inputs["Base Color"])
    o = bpy.data.objects.new("haircards", md); bpy.context.scene.collection.objects.link(o); o.matrix_world = ob.matrix_world; gs = [o.vertex_groups.new(name=x) for x in names]
    for i, top in enumerate(GW):
        for gr, wt in top:
            if wt > .001: gs[gr].add([i], wt, "REPLACE")
    o.parent = ar; mo = o.modifiers.new("Armature", "ARMATURE"); mo.object = ar
    print("HAIR", fid, "ribbons", len(ribbons), "triangles", len(F) * 2, "buried", buried, "median length mm", round(float(np.median([np.linalg.norm(np.diff(r[0], axis=0), axis=1).sum() for r in ribbons])) * 1000)); ob["flow_done"] = 1
    return o, (co, flow, m)

def flow_tangents(path, data):
    """The body mesh in the file gets the hair direction as tangent wherever there is hair."""
    co, flow, m = data; raw = bytearray(open(path, "rb").read()); L = struct.unpack("<I", raw[12:16])[0]; g = json.loads(raw[20:20 + L]); base = 20 + L + 8; idx = np.nonzero(m)[0]
    kd = kdtree.KDTree(len(idx)); [kd.insert(Vector(co[i]), int(i)) for i in idx]; kd.balance(); done = 0
    def view(i, k): a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; return np.ndarray((a["count"], k), np.float32, raw, base + v.get("byteOffset", 0) + a.get("byteOffset", 0), (v.get("byteStride", 4 * k), 4))
    for me in g["meshes"]:
        if me["name"].startswith("haircards"): continue
        for p in me["primitives"]:
            X = view(p["attributes"]["POSITION"], 3); T = view(p["attributes"]["TANGENT"], 4); N = view(p["attributes"]["NORMAL"], 3)
            for i in range(len(X)):
                x = X[i]; q, j, d = kd.find(Vector((x[0], -x[2], x[1])))
                if d < 2e-5: f = flow[j]; t = np.array([f[0], f[2], -f[1]]); t -= N[i] * (t @ N[i]); T[i, :3] = t / (np.linalg.norm(t) + 1e-9); T[i, 3] = 1; done += 1
    open(path, "wb").write(raw); print("HAIR tangents", done)
