"""Geometry kit for the weapon models. Everything is authored in Godot axes (X right, Y up, Z forward = the shaft);
to_blender() turns it into Blender axes so that the glTF export lands on the authored numbers again."""
import math
import bmesh
from mathutils import Vector, Matrix, noise

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))


def to_blender(p):
    return (p[0], -p[2], p[1])


class Part:
    def __init__(self, name, pivot=(0, 0, 0), parent=None):
        self.name, self.pivot, self.parent = name, V(pivot), parent
        self.verts, self.faces, self.fmat = [], [], []

    def add(self, verts, faces, mats):
        n = len(self.verts)
        self.verts += [V(v) for v in verts]
        if isinstance(mats, str): mats = [mats] * len(faces)
        self.faces += [[i + n for i in f] for f in faces]
        self.fmat += list(mats)

    def tris(self):
        return sum(len(f) - 2 for f in self.faces)


class Model:
    def __init__(self, name):
        self.name = name
        self.parts, self.empties = {}, {}

    def part(self, name, pivot=(0, 0, 0), parent=None):
        if name not in self.parts: self.parts[name] = Part(name, pivot, parent)
        return self.parts[name]

    def empty(self, name, pos, parent=None):
        self.empties[name] = (V(pos), parent)


# ---- primitives -------------------------------------------------------------------------------------------------------

def _finish(bm, part, mats):
    bm.verts.index_update()
    verts = [v.co.copy() for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    part.add(verts, faces, mats)
    bm.free()


def _mesh(verts, faces):
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in verts]
    keys = []
    for k, f in enumerate(faces):
        loop = []
        for i in f:
            if vs[i] not in loop: loop.append(vs[i])
        if len(loop) < 3: continue
        try:
            bm.faces.new(loop); keys.append(k)
        except ValueError:
            pass
    return bm, keys


def emit(part, verts, faces, mats, xf=None, recalc=True):
    """Add a closed or open shell; normals are made to point outwards."""
    if xf is not None: verts = [xf @ V(v) for v in verts]
    bm, keys = _mesh(verts, faces)
    if isinstance(mats, str): mats = [mats] * len(faces)
    mats = [mats[k] for k in keys]
    if recalc: bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    _finish(bm, part, mats)


def loft(part, rings, mat, caps=True, closed=True, xf=None):
    """rings: equally long point loops. mat: a key or fn(ring, side) -> key."""
    n = len(rings[0])
    verts = [V(p) for r in rings for p in r]
    faces, mats = [], []
    fm = mat if callable(mat) else (lambda i, j: mat)
    for i in range(len(rings) - 1):
        for j in range(n if closed else n - 1):
            a, b = i * n + j, i * n + (j + 1) % n
            faces.append([a, b, b + n, a + n]); mats.append(fm(i, j))
    if caps:
        faces.append(list(range(n))[::-1]); mats.append(fm(0, 0))
        faces.append([(len(rings) - 1) * n + j for j in range(n)]); mats.append(fm(len(rings) - 2, 0))
    emit(part, verts, faces, mats, xf)


def lathe(part, profile, seg, mat, centre=(0, 0, 0), axis='z', squash=(1.0, 1.0), xf=None, phase=0.0):
    """profile: [(along, radius[, material of the segment that starts here])], turned about an axis through centre."""
    c = V(centre)
    ax = {'x': (Y, Z, X), 'y': (Z, X, Y), 'z': (X, Y, Z)}[axis]
    rings = []
    for p in profile:
        s, r = p[0], max(p[1], 1e-5)
        rings.append([c + ax[2] * s + ax[0] * (r * math.cos(phase + 2 * math.pi * j / seg) * squash[0])
                      + ax[1] * (r * math.sin(phase + 2 * math.pi * j / seg) * squash[1]) for j in range(seg)])
    mats = [p[2] if len(p) > 2 else mat for p in profile]
    loft(part, rings, lambda i, j: mats[max(0, min(i, len(mats) - 1))], caps=True, xf=xf)


def tube(part, path, radius, sides, mat, caps=True, flat=1.0, up=None, xf=None):
    """A swept circle (or flattened circle) along a path. radius: number or list."""
    path = [V(p) for p in path]
    n = len(path)
    rad = radius if isinstance(radius, (list, tuple)) else [radius] * n
    rings, prev = [], None
    for i, p in enumerate(path):
        t = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        if prev is None:
            ref = V(up) if up is not None else (Y if abs(t.y) < 0.9 else X)
            a = (ref - t * ref.dot(t)).normalized()
        else:
            a = (prev - t * prev.dot(t)).normalized()
        prev = a
        b = t.cross(a)
        rings.append([p + a * (rad[i] * math.cos(2 * math.pi * j / sides)) + b * (rad[i] * flat * math.sin(2 * math.pi * j / sides)) for j in range(sides)])
    loft(part, rings, mat, caps=caps, xf=xf)


def helix(z0, z1, r, turns, per_turn=16, phase=0.0, sq=(1.0, 1.0), centre=(0, 0)):
    n = max(2, int(turns * per_turn))
    return [V((centre[0] + r * sq[0] * math.cos(phase + 2 * math.pi * turns * i / n), centre[1] + r * sq[1] * math.sin(phase + 2 * math.pi * turns * i / n), z0 + (z1 - z0) * i / n)) for i in range(n + 1)]


def torus(part, centre, R, r, mat, seg=40, sides=10, axis='z', sq=(1.0, 1.0), xf=None):
    c = V(centre)
    ax = {'x': (Y, Z, X), 'y': (Z, X, Y), 'z': (X, Y, Z)}[axis]
    verts, faces = [], []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        d = ax[0] * math.cos(a) * sq[0] + ax[1] * math.sin(a) * sq[1]
        for j in range(sides):
            b = 2 * math.pi * j / sides
            verts.append(c + d * (R + r * math.cos(b)) + ax[2] * (r * math.sin(b)))
    for i in range(seg):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            c2, d2 = ((i + 1) % seg) * sides + (j + 1) % sides, ((i + 1) % seg) * sides + j
            faces.append([a, b, c2, d2])
    emit(part, verts, faces, mat, xf)


def _bevel(bm, width, segments, angle=0.6):
    if width <= 0: return
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > angle]
    bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type='OFFSET', segments=segments, profile=0.5, affect='EDGES', clamp_overlap=True)


def box(part, centre, size, mat, bevel=0.004, seg=2, rot=None, taper=None, xf=None):
    """taper: (sx, sy) scale of the +Z end."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = V((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        if taper and v.co.z > 0: v.co.x *= taper[0]; v.co.y *= taper[1]
    _bevel(bm, bevel, seg)
    m = Matrix.Translation(V(centre)) @ (rot if rot is not None else Matrix.Identity(4))
    if xf is not None: m = xf @ m
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    _finish(bm, part, [mat] * len(bm.faces))


def extrude(part, pts, thick, mat, plane='zy', at=0.0, bevel=0.003, seg=2, xf=None):
    """A 2D outline pulled into a plate. plane 'zy': pts are (z, y), thickness along X centred at `at`."""
    def p3(a, b, t):
        return {'zy': V((t, b, a)), 'xy': V((a, b, t)), 'xz': V((a, t, b))}[plane]
    n = len(pts)
    verts = [p3(a, b, at - thick / 2) for a, b in pts] + [p3(a, b, at + thick / 2) for a, b in pts]
    faces = [list(range(n))[::-1], [n + i for i in range(n)]]
    faces += [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
    bm, _ = _mesh(verts, faces)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    _bevel(bm, bevel, seg)
    if xf is not None: bmesh.ops.transform(bm, matrix=xf, verts=bm.verts)
    _finish(bm, part, [mat] * len(bm.faces))


def ball(part, centre, r, mat, sub=4, scale=(1, 1, 1), disp=None, xf=None, angular=0.0, seed=0):
    """Icosphere; disp(unit) -> radius factor."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    for v in bm.verts:
        u = v.co.normalized()
        k = disp(u) if disp else 1.0
        v.co = V((u.x * r * scale[0] * k, u.y * r * scale[1] * k, u.z * r * scale[2] * k)) + V(centre)
    if xf is not None: bmesh.ops.transform(bm, matrix=xf, verts=bm.verts)
    _finish(bm, part, [mat] * len(bm.faces))


def stud(part, base, direction, radius, height, mat, sides=8):
    """A squat four-to-eight sided spike with a collar, pointing along direction."""
    d = V(direction).normalized()
    q = Z.rotation_difference(d)
    m = Matrix.Translation(V(base)) @ q.to_matrix().to_4x4()
    lathe(part, [(-height * 0.15, radius * 1.15), (height * 0.12, radius * 1.15), (height * 0.2, radius * 0.9), (height * 0.85, radius * 0.22), (height, 0.0)], sides, mat, xf=m)


def frame(origin, direction, up=(0, 1, 0)):
    """Matrix whose local +Z is direction."""
    z = V(direction).normalized()
    u = V(up); u = (u - z * u.dot(z)).normalized()
    x = u.cross(z)
    return Matrix(((x.x, u.x, z.x, origin[0]), (x.y, u.y, z.y, origin[1]), (x.z, u.z, z.z, origin[2]), (0, 0, 0, 1)))


def fbm(p, octaves=4, seed=0.0):
    s, a, f = 0.0, 0.5, 1.0
    for i in range(octaves):
        s += a * noise.noise(V((p[0] * f + seed, p[1] * f + seed * 1.7, p[2] * f - seed * 0.6)))
        a *= 0.5; f *= 2.03
    return s
