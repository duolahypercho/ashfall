extends RefCounted
## Procedural low-poly meshes for grit, clods and rocks, plus the rock support points used by the rigid body solver.

class Rand:
	var seed := 1
	func _init(s: int) -> void: seed = s
	func next() -> float:
		seed = (seed * 16807) % 2147483647
		return seed / 2147483647.0

static func _v(a: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in a: out.append(Vector3(p[0], p[1], p[2]))
	return out

static func _octa() -> Dictionary:
	return { v = _v([[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]),
		f = [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]] }

static func _icosa() -> Dictionary:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := _v([[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]])
	for i in v.size(): v[i] = v[i].normalized()
	return { v = v, f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]] }

static func _subdivide(m: Dictionary) -> Dictionary:
	var mids := {}
	var faces := []
	# a plain Array: a lambda would capture a copy of a packed one
	var list: Array = Array(m.v)
	var mid := func(a: int, b: int) -> int:
		var k := a * 100000 + b if a < b else b * 100000 + a
		if not mids.has(k):
			mids[k] = list.size()
			list.append(((list[a] as Vector3) + (list[b] as Vector3)).normalized())
		return mids[k]
	for t: Array in m.f:
		var a: int = t[0]; var b: int = t[1]; var c: int = t[2]
		var ab: int = mid.call(a, b); var bc: int = mid.call(b, c); var ca: int = mid.call(c, a)
		faces.append([a, ab, ca]); faces.append([ab, b, bc]); faces.append([ca, bc, c]); faces.append([ab, bc, ca])
	return { v = PackedVector3Array(list), f = faces }

## Jittered, squashed lump.
static func _lump(base: Dictionary, seed: int, jitter: float, scale: Vector3) -> Dictionary:
	var r := Rand.new(seed)
	var v := PackedVector3Array()
	for p: Vector3 in base.v:
		var k := 1.0 - jitter + r.next() * jitter * 2.0
		v.append(p * k * scale)
	return { f = base.f, v = v }

## Rock: a sphere cut by random planes. The flat facets are what let it come to rest on a side.
static func _rock(seed: int, scale: Vector3, cuts: int) -> Dictionary:
	var r := Rand.new(seed)
	var base := _subdivide(_subdivide(_icosa()))
	var planes := []
	for i in cuts:
		var x := r.next() - 0.5; var y := r.next() - 0.5; var z := r.next() - 0.5
		var n := Vector3(x, y, z).normalized()
		planes.append([n, 0.58 + r.next() * 0.24])
	planes.append([Vector3(0, -1, 0), 0.6])
	var v := PackedVector3Array()
	for p: Vector3 in base.v:
		var qx := p.x * (1.0 + (r.next() - 0.5) * 0.11); var qy := p.y * (1.0 + (r.next() - 0.5) * 0.11); var qz := p.z * (1.0 + (r.next() - 0.5) * 0.11)
		var q := Vector3(qx * (1.0 + 0.16 * sin(p.y * 3.1 + seed)), qy * (1.0 + 0.16 * sin(p.z * 3.1 + seed)), qz * (1.0 + 0.16 * sin(p.x * 3.1 + seed)))
		for pl: Array in planes:
			var over: float = q.dot(pl[0]) - pl[1]
			if over > 0.0: q -= (pl[0] as Vector3) * over * 0.96
		v.append(q * scale * 1.18)
	return { v = v, f = base.f }

## Concatenates variants into one vertex array (w = variant) and one global index array.
static func _pack(variants: Array) -> Dictionary:
	var verts := PackedFloat32Array(); var indices := PackedInt32Array(); var draws := []
	for variant in variants.size():
		var m: Dictionary = variants[variant]
		var base := verts.size() / 4; var first := indices.size()
		for p: Vector3 in m.v: verts.append(p.x); verts.append(p.y); verts.append(p.z); verts.append(variant)
		for f: Array in m.f: indices.append(f[0] + base); indices.append(f[1] + base); indices.append(f[2] + base)
		draws.append({ first = first, count = (m.f as Array).size() * 3 })
	return { verts = verts, indices = indices, draws = draws }

## A small mesh for the shadow map. Godot wants clockwise front faces, the source meshes are counter-clockwise.
static func _caster(m: Dictionary) -> Dictionary:
	var idx := PackedInt32Array(); var radius := 0.0
	for f: Array in m.f: idx.append(f[0]); idx.append(f[2]); idx.append(f[1])
	for p: Vector3 in m.v: radius = maxf(radius, p.length())
	var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = m.v; a[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return { mesh = mesh, radius = radius }

static func build() -> Dictionary:
	var grit := _pack([
		_lump(_octa(), 11, 0.4, Vector3(1.25, 0.6, 1.0)),
		_lump(_octa(), 23, 0.45, Vector3(1.0, 0.95, 0.9)),
		_lump(_octa(), 37, 0.4, Vector3(1.55, 0.55, 0.7))])
	var clod := _pack([
		_lump(_icosa(), 5, 0.3, Vector3(1.15, 0.82, 1.0)),
		_lump(_subdivide(_octa()), 9, 0.27, Vector3(1.05, 0.9, 1.05)),
		_lump(_icosa(), 13, 0.36, Vector3(1.3, 0.7, 0.95))])
	var rocks := [
		_rock(101, Vector3(1.15, 0.72, 1.0), 9),
		_rock(211, Vector3(1.0, 0.95, 0.9), 12),
		_rock(307, Vector3(1.35, 0.68, 0.85), 8),
		_rock(401, Vector3(0.92, 0.8, 1.15), 10)]
	# Variant uniform: vec4 inertia + 20 support points.
	var support := PackedFloat32Array(); support.resize(4 * 21 * 4)
	for k in rocks.size():
		var v: PackedVector3Array = rocks[k].v
		var ext := Vector3.ZERO
		for p in v: ext = ext.max(p.abs())
		var o := k * 84
		support[o] = (ext.y * ext.y + ext.z * ext.z) / 5.0; support[o + 1] = (ext.x * ext.x + ext.z * ext.z) / 5.0; support[o + 2] = (ext.x * ext.x + ext.y * ext.y) / 5.0
		for i in 20:
			var y := 1.0 - 2.0 * (i + 0.5) / 20.0; var s := sqrt(1.0 - y * y); var a := i * 2.39996
			var d := Vector3(cos(a) * s, y, sin(a) * s)
			var best := v[0]; var bd := -INF
			for p in v:
				var q := p.dot(d)
				if q > bd: bd = q; best = p
			var w := o + 4 + i * 4
			support[w] = best.x; support[w + 1] = best.y; support[w + 2] = best.z
	return { grit = grit, clod = clod, rock = _pack(rocks), support = support, rock_casters = rocks.map(_caster), clod_caster = _caster(_lump(_icosa(), 5, 0.25, Vector3(1.1, 0.85, 1.0))) }
