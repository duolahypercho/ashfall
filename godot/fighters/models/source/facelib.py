# Shared by rig_<id>.py: opens the closed lips of a generated face, with a mouth cavity and teeth behind them, and gives the weights of the face bones.
import numpy as np, bmesh, math
def patches(base, rm, nrm, pos):
    """Paints teeth and mouth colours into an unused part of the maps (arrays H,W,3 linear, first row v = 0). Returns {name: (u0, v0, u1, v1)}."""
    free = np.abs(pos).sum(2) <= 1e-6; H, W = free.shape; k = 64; h, w = H // k, W // k; q = free[:h * k, :w * k].reshape(h, k, w, k).all((1, 3)); i = np.argwhere(q[:, :-1] & q[:, 1:])
    if len(i): r, c = i[len(i) // 2] * k; n = k
    else: n = 32; q = free.reshape(H // n, n, W // n, n).all((1, 3)); r, c = np.argwhere(q[:, :-1] & q[:, 1:])[0] * n
    x = (np.arange(n) + .5) / n; gap = np.minimum((x * 8) % 1, 1 - (x * 8) % 1); t = np.clip(gap / .10, 0, 1) ** .5; row = np.linspace(.75, 1, n)[:, None]
    base[r:r + n, c:c + n] = np.array([.62, .56, .47]) * (.35 + .65 * t[None, :, None]) * row[..., None]; g = np.linspace(0, 1, n)[:, None, None]; base[r:r + n, c + n:c + 2 * n] = np.array([.018, .003, .003]) * (1 - g) + np.array([.16, .030, .030]) * g
    rm[r:r + n, c:c + 2 * n] = (.32, 0, 0); nrm[r:r + n, c:c + 2 * n] = (.5, .5, 1); m = 3
    return dict(teeth=((c + m) / W, (r + m) / H, (c + n - m) / W, (r + n - m) / H), mouth=((c + n + m) / W, (r + m) / H, (c + 2 * n - m) / W, (r + n - m) / H))
def cut_mouth(bm, line, hw, ymax, uvp, scale=1.0, teeth=True, depth=.0045):    # depth: how far behind the lips the line is still cut (JACKPOT: sculpted teeth)
    """line(x) = height of the lip line, hw = half its width, ymax = only skin in front of this (character faces -Y). Marks new parts in the int layer `mouth`: 1 stays with the head, 2 goes with the jaw."""
    lay = bm.verts.layers.int.get("mouth") or bm.verts.layers.int.new("mouth"); uvl = bm.loops.layers.uv.active; near = lambda f: all(abs(v.co.x) < hw * 1.25 and v.co.y < ymax and abs(v.co.z - line(v.co.x)) < .02 * scale for v in f.verts)
    fs = [f for f in bm.faces if near(f)]; vs = {v for f in fs for v in f.verts}; old = {v: v.co.z for v in vs}
    for v in vs:
        v.co.z -= line(v.co.x)
        if abs(v.co.z) < .00045 * scale: v.co.z = 0.0             # no slivers next to the cut
    r = bmesh.ops.bisect_plane(bm, geom=list(vs) + list({e for f in fs for e in f.edges}) + fs, dist=2e-5 * scale, plane_co=(0, 0, 0), plane_no=(0, 0, 1))
    cut = [e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]; new = {v for e in cut for v in e.verts} | {g for g in r["geom_cut"] if isinstance(g, bmesh.types.BMVert)}
    for v in vs | new: v.co.z += line(v.co.x)
    on = lambda v: abs(v.co.x) <= hw and v.co.y < ymax and abs(v.co.z - line(v.co.x)) < 6e-5 * scale
    front = {}                                                    # lips folded inwards cross the line twice: keep the outer crossing
    for v in {v for e in bm.edges for v in e.verts if on(v)}: b = round(v.co.x / (.002 * scale)); front[b] = min(front.get(b, 9), v.co.y)
    ok = lambda v: on(v) and v.co.y < min(front.get(round(v.co.x / (.002 * scale)) + q, 9) for q in (-1, 0, 1)) + depth * scale
    cut = [e for e in bm.edges if not e.is_boundary and all(ok(v) for v in e.verts)]; print("mouth: cut", len(cut), "from", round(min(v.co.x for e in cut for v in e.verts), 4), "to", round(max(v.co.x for e in cut for v in e.verts), 4), "of", hw)
    bmesh.ops.split_edges(bm, edges=cut); bm.normal_update()
    rim = [e for e in bm.edges if e.is_boundary and all(on(v) for v in e.verts)]
    up = [e for e in rim if e.link_faces[0].calc_center_median().z > line(e.link_faces[0].calc_center_median().x)]; lo = [e for e in rim if e not in set(up)]
    chain = lambda es: sorted({v for e in es for v in e.verts}, key=lambda v: v.co.x); U, L = chain(up), chain(lo); ends = set(U) & set(L)
    for v in L:
        if v not in ends: v[lay] = 2
    n = min(len(U), len(L)); print("mouth: lip points", len(U), len(L))
    X = np.linspace(-hw * .95, hw * .95, 17); ys = np.array([v.co.y for v in U]); xs = np.array([v.co.x for v in U]); lip = lambda x: float(np.interp(x, xs, ys)); s = scale
    prof = [(.0014, .0006), (.005, .0045), (.018, .0075), (.030, .002), (.030, -.003), (.018, -.0065), (.005, -.0045), (.0014, -.0006)]; grid = []; u0, v0, u1, v1 = uvp["mouth"]
    for j, (d, h) in enumerate(prof):
        row = []
        for x in X: q = math.sqrt(max(0, 1 - (x / hw) ** 2)); v = bm.verts.new((x * (1 - .25 * min(1, d / .03)), lip(x) + d * s * (.25 + .75 * q), line(x) + h * s * q)); v[lay] = 1 if j < 4 else 2; row.append(v)
        grid.append(row)
    def quad(vs, uv):
        f = bm.faces.new(vs); f.smooth = True
        for l, t in zip(f.loops, uv): l[uvl].uv = t
        return f
    for j in range(len(prof) - 1):
        a, b = [v0 + (v1 - v0) * (0 if t < 4 else (t - 3) / 4) for t in (j, j + 1)]
        for i in range(16): quad((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]), ((u0, a), (u1, a), (u1, b), (u0, b)))
    if teeth:
        u0, v0, u1, v1 = uvp["teeth"]
        for tag, zs, k in ((1, (.0055, .001, -.0036), .86), (2, (-.0012, -.0048, -.0080), .74)):
            rows = []
            for m, z in enumerate(zs):
                row = []
                for i in range(13): t = i / 12; x = (t * 2 - 1) * hw * k; v = bm.verts.new((x, lip(x * .9) + ((.0040 if tag == 1 else .0056) + .010 * (x / hw) ** 4 - (.0006 if m == 1 else 0)) * s, line(x) + z * s)); v[lay] = tag; row.append(v)
                rows.append(row)
            for m in range(2):
                for i in range(12):
                    a, b = [u0 + (u1 - u0) * t / 12 for t in (i, i + 1)]; c, d = [v1 + (v0 - v1) * t / 2 for t in (m, m + 1)]; quad((rows[m][i], rows[m + 1][i], rows[m + 1][i + 1], rows[m][i + 1]), ((a, c), (a, d), (b, d), (b, c)))
ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
def jaw_weight(co, tag, skin, line, hw, chin, back, scale=1.0):
    """Weight of face_jaw. chin = lowest height that still moves fully, back = (y where it is full, y where it ends)."""
    x, y, z = co.T; L = np.array([line(q) for q in x]) if not isinstance(line(0.0), np.ndarray) else line(x); d = z - L; ramp = 1 - ss(-.015 * scale, .002 * scale, d); op = np.sqrt(np.clip(1 - (x / hw) ** 2, 0, 1)); low = np.where(np.abs(x) < hw, ramp + (1 - ramp) * op, ramp)
    w = np.where((d < -1e-5) | (tag == 2), low, np.where(np.abs(x) < hw, 0, ramp)); w = np.where(tag == 2, op, w); w = np.where(tag == 1, 0, w)
    return np.where(tag > 0, w, w * skin * ss(chin - .022 * scale, chin, z) * (1 - ss(back[0], back[1], y)))
def lid_weight(co, skin, side, X, top, height, rx, scale=1.0):
    """Upper lid: full at the lash line `top`, sharp below it, fading into the brow. height = opening of the eye."""
    x, y, z = co.T; t = (x * side - X) / rx; line = top - height * .55 * t * t; d = z - line
    return skin * (x * side > 0) * (1 - ss(.75, 1.25, np.abs(t))) * ss(-.0024 * scale, -.0004 * scale, d) * (1 - ss(.0015 * scale, .0075 * scale, d))
