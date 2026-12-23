extends RefCounted
## Procedural meshes for rocks and ruins, ported one to one (same random numbers, so the same stones as the web version).
## Triangles are counter-clockwise here; finish() flips them to Godot's winding.

enum { STONE, ROPE, PAPER, FLAME }
const M32 := 0xFFFFFFFF

class Msh extends RefCounted:
	var p := PackedVector3Array()
	var t := PackedInt32Array()
	var kind := PackedByteArray()
	var _weld := {}
	func add(v: Vector3, k: int) -> int:
		var key := Vector3i((v * 2000.0).round())
		var i: int = _weld.get(key, -1)
		if i < 0:
			i = p.size(); p.append(v); kind.append(k); _weld[key] = i
		return i
	func vert(v: Vector3, k: int) -> int:
		p.append(v); kind.append(k); return p.size() - 1
	func tri(a: int, b: int, c: int) -> void:
		if a != b and b != c and a != c: t.append(a); t.append(b); t.append(c)

## mulberry32
class Rng extends RefCounted:
	var a := 0
	func _init(seed: int) -> void: a = seed & M32
	func next() -> float:
		a = (a + 0x6D2B79F5) & M32
		var t := ((a ^ (a >> 15)) * (1 | a)) & M32
		t = ((t + (((t ^ (t >> 7)) * (61 | t)) & M32)) & M32) ^ t
		return float(t ^ (t >> 14)) / 4294967296.0
	func range_(lo: float, hi: float) -> float: return lo + next() * (hi - lo)

static func _hash(x: int, y: int, z: int) -> float:
	var h := (x * 374761393 + y * 668265263 + z * 1442695041) & M32
	h = ((h ^ (h >> 13)) * 1274126177) & M32
	return float(h ^ (h >> 16)) / 4294967296.0

## value noise, -0.5..0.5
static func noise(x: float, y: float, z: float) -> float:
	var fx0 := floorf(x); var fy0 := floorf(y); var fz0 := floorf(z)
	var ix := int(fx0); var iy := int(fy0); var iz := int(fz0)
	var fx := x - fx0; var fy := y - fy0; var fz := z - fz0
	var u := fx * fx * (3.0 - 2.0 * fx); var v := fy * fy * (3.0 - 2.0 * fy); var w := fz * fz * (3.0 - 2.0 * fz)
	return lerpf(
		lerpf(lerpf(_hash(ix, iy, iz), _hash(ix + 1, iy, iz), u), lerpf(_hash(ix, iy + 1, iz), _hash(ix + 1, iy + 1, iz), u), v),
		lerpf(lerpf(_hash(ix, iy, iz + 1), _hash(ix + 1, iy, iz + 1), u), lerpf(_hash(ix, iy + 1, iz + 1), _hash(ix + 1, iy + 1, iz + 1), u), v), w) - 0.5

static func fbm(x: float, y: float, z: float, oct := 3) -> float:
	var s := 0.0; var a := 1.0
	for i in oct:
		s += a * noise(x, y, z)
		x = x * 2.03 + 17.1; y = y * 2.03 + 3.7; z = z * 2.03 + 9.2; a *= 0.5
	return s

static func merge(parts: Array) -> Msh:
	var out := Msh.new()
	for m: Msh in parts:
		var base := out.p.size()
		out.p.append_array(m.p); out.kind.append_array(m.kind)
		for i in m.t: out.t.append(i + base)
	return out

static func transform(m: Msh, pos := Vector3.ZERO, rot := Vector3.ZERO, scale := Vector3.ONE) -> Msh:
	var x := Transform3D(Basis.from_euler(rot, EULER_ORDER_XYZ) * Basis.from_scale(scale), pos)
	for i in m.p.size(): m.p[i] = x * m.p[i]
	return m

static func warp(m: Msh, fn: Callable) -> Msh:
	for i in m.p.size(): m.p[i] = fn.call(m.p[i])
	return m

# Three's IcosahedronGeometry(1, detail): each face cut into (detail+1)^2 triangles.
static func _ico(detail: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
		Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	var cols := detail + 1
	var out := []
	for face in 20:
		var a: Vector3 = v[f[face * 3]]; var b: Vector3 = v[f[face * 3 + 1]]; var c: Vector3 = v[f[face * 3 + 2]]
		var grid := []
		for i in cols + 1:
			var aj := a.lerp(c, i / float(cols)); var bj := b.lerp(c, i / float(cols)); var rows := cols - i
			var line := []
			for j in rows + 1: line.append((aj if j == 0 and i == cols else aj.lerp(bj, j / float(rows))).normalized())
			grid.append(line)
		for i in cols:
			for j in 2 * (cols - i) - 1:
				var k := j / 2
				if j % 2 == 0: out.append_array([grid[i][k + 1], grid[i + 1][k], grid[i][k]])
				else: out.append_array([grid[i][k + 1], grid[i + 1][k + 1], grid[i + 1][k]])
	return out

## A unit sphere sheared flat by random planes, then displaced with noise and banded with strata.
static func boulder(seed: int, detail := 15, cuts := 14, rough := 0.34, strata := 0.06) -> Msh:
	var r := Rng.new(seed); var m := Msh.new()
	var planes: Array[Plane] = []
	for i in cuts:
		var x := r.next() * 2.0 - 1.0; var y := r.next() * 1.6 - 0.8; var z := r.next() * 2.0 - 1.0
		planes.append(Plane(Vector3(x, y, z).normalized(), 0.56 + r.next() * 0.36))
	var ox := r.next() * 50.0; var oy := r.next() * 50.0; var oz := r.next() * 50.0
	var done := {}
	var ids := PackedInt32Array()
	for src: Vector3 in _ico(detail):
		var key := Vector3i((src * 100000.0).round())
		if not done.has(key):
			var p := src
			p *= 1.0 + fbm(p.x * 1.3 + ox, p.y * 1.3 + oy, p.z * 1.3 + oz, 2) * rough
			for pl in planes:
				var k := p.dot(pl.normal) - pl.d
				if k > 0.0: p -= pl.normal * (k * 0.96)
			var s := p.y * 6.5 + fbm(p.x * 2.0 + oz, p.y * 2.0, p.z * 2.0 + ox, 2) * 1.6
			var band := floorf(s); var f := s - band
			var ledge := (_hash(int(band), seed, 5) - 0.5) * 2.0 * strata * minf(1.0, minf(f * 6.0, (1.0 - f) * 6.0)) - strata * 0.5 * maxf(0.0, 1.0 - minf(f, 1.0 - f) * 9.0)
			p.x *= 1.0 + ledge; p.z *= 1.0 + ledge
			p *= 1.0 + fbm(p.x * 4.2 + ox, p.y * 4.2 + oy, p.z * 4.2 + oz, 3) * 0.085
			if p.y < -0.55: p.y = -0.55 + (p.y + 0.55) * 0.25
			done[key] = m.add(p, STONE)
		ids.append(done[key])
	for i in range(0, ids.size(), 3): m.tri(ids[i], ids[i + 1], ids[i + 2])
	return m

# sample positions along one box axis: dense on the rounded rim, even in the middle
static func _rim(h: float, r: float, step: float) -> PackedFloat32Array:
	var inner := h - r; var n := maxi(1, roundi(2.0 * inner / step))
	var out := PackedFloat32Array([-h, -h + r * 0.3])
	for i in n + 1: out.append(-inner + 2.0 * inner * i / n)
	out.append(h - r * 0.3); out.append(h)
	return out

## Dressed stone block centred on the origin: rounded edges, chipped corners, pitted faces. broken: -1 or 1 snaps that x end off.
static func block(sx: float, sy: float, sz: float, o := {}) -> Msh:
	var seed: int = o.get("seed", 1); var r: float = o.get("r", 0.05); var step: float = o.get("step", 0.16); var chips: int = o.get("chips", 5)
	var chip: float = o.get("chip", 0.14); var rough: float = o.get("rough", 0.022); var broken: int = o.get("broken", 0)
	var m := Msh.new(); var rand := Rng.new(seed)
	var h := Vector3(sx, sy, sz) / 2.0
	r = minf(r, minf(h.x, minf(h.y, h.z)) * 0.6)
	var inner := h - Vector3(r, r, r)
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var u := (axis + 1) % 3; var v := (axis + 2) % 3
			var U := _rim(h[u], r, step); var V := _rim(h[v], r, step)
			var grid := []
			for b in V:
				var line := PackedInt32Array()
				for a in U:
					var p := Vector3.ZERO; p[axis] = side * h[axis]; p[u] = a; p[v] = b
					var q := p.clamp(-inner, inner)
					line.append(m.add(q + (p - q).normalized() * r, STONE))
				grid.append(line)
			for j in V.size() - 1:
				for i in U.size() - 1:
					var a: int = grid[j][i]; var b: int = grid[j][i + 1]; var c: int = grid[j + 1][i]; var d: int = grid[j + 1][i + 1]
					if side > 0.0: m.tri(a, b, d); m.tri(a, d, c)
					else: m.tri(a, d, b); m.tri(a, c, d)
	var planes: Array[Plane] = []
	for i in chips:
		var c := Vector3.ZERO
		for k in 3: c[k] = -h[k] if rand.next() < 0.5 else h[k]
		if rand.next() < 0.45:
			var k := int(floorf(rand.next() * 3.0))
			c[k] *= rand.next() * 1.6 - 0.8      # an edge instead of a corner
		var n := Vector3.ZERO
		for k in 3: n[k] = signf(c[k]) * (0.4 + rand.next())
		n = n.normalized()
		planes.append(Plane(n, n.dot(c) - chip * (0.35 + rand.next())))
	var off := rand.next() * 40.0
	for i in m.p.size():
		var p := m.p[i]
		var src := p
		for pl in planes:
			var k := p.dot(pl.normal) - pl.d - fbm(src.x * 7.0 + off, src.y * 7.0, src.z * 7.0, 2) * chip * 0.5
			if k > 0.0: p -= pl.normal * k
		if broken != 0 and p.x * broken > h.x - sx * 0.14:
			var cut := h.x - sx * 0.02 - absf(fbm(src.y * 4.5 + off, src.z * 4.5, seed, 3)) * sx * 0.19 - (p.y + h.y) * sx * 0.012
			if p.x * broken > cut: p.x = cut * broken + (p.x * broken - cut) * 0.06 * broken
		var n := Vector3(fbm(p.x * 2.6 + off, p.y * 2.6, p.z * 2.6, 3), fbm(p.x * 2.6, p.y * 2.6 + off, p.z * 2.6, 3), fbm(p.x * 2.6, p.y * 2.6, p.z * 2.6 + off, 3))
		m.p[i] = p + n * rough * 2.5
	return m

## Weathered stone column standing on y = 0. broken > 0 snaps the top unevenly.
static func column(h: float, r0: float, r1: float, o := {}) -> Msh:
	var seed: int = o.get("seed", 1); var radial: int = o.get("radial", 36); var step: float = o.get("step", 0.22); var rough: float = o.get("rough", 0.035)
	var broken: float = o.get("broken", 0.0); var flutes: int = o.get("flutes", 0); var cracks: float = o.get("cracks", 0.05)
	var m := Msh.new(); var rows := maxi(4, roundi(h / step)); var off := Rng.new(seed).next() * 40.0
	var rings := []
	var ring := func(y: float, rad: float) -> void:
		var ids := PackedInt32Array()
		for i in radial:
			var a := i / float(radial) * TAU; var c := cos(a); var s := sin(a)
			var rr := rad * (1.0 + fbm(c * 1.7 + off, y * 0.9, s * 1.7, 3) * rough * 4.0)
			if flutes: rr *= 1.0 - 0.035 * absf(sin(a * flutes / 2.0))
			var cr := absf(fbm(c * rad * 2.2 + off * 2.0, y * 0.75, s * rad * 2.2, 3))
			rr -= cracks * maxf(0.0, 1.0 - cr / 0.06)
			var yy := y
			if broken > 0.0 and y > h - broken: yy = minf(y, h - broken + absf(fbm(c * 2.3 + off, s * 2.3, seed, 3)) * broken * 1.5)
			ids.append(m.vert(Vector3(c * rr, yy, s * rr), STONE))
		rings.append(ids)
	ring.call(0.0, r0 * 0.9)
	for j in rows + 1:
		var t := j / float(rows); var edge := 0.95 if j == 0 or j == rows else 1.0
		ring.call(t * h + (0.04 if j == 0 else (-0.04 if j == rows else 0.0)), (r0 + (r1 - r0) * t) * edge)
	ring.call(h, r1 * 0.86); ring.call(h, r1 * 0.45)
	for j in rings.size() - 1:
		for i in radial:
			var a: int = rings[j][i]; var b: int = rings[j][(i + 1) % radial]; var c: int = rings[j + 1][i]; var d: int = rings[j + 1][(i + 1) % radial]
			m.tri(a, c, b); m.tri(b, c, d)
	var cap := func(r: PackedInt32Array, y: float, flip: bool) -> void:
		var c := m.vert(Vector3(0, y, 0), STONE)
		for i in radial:
			var a := r[i]; var b := r[(i + 1) % radial]
			if flip: m.tri(c, a, b)
			else: m.tri(c, b, a)
	var top: PackedInt32Array = rings[rings.size() - 1]
	var sum := 0.0
	for i in top: sum += m.p[i].y
	cap.call(top, sum / radial, false)
	cap.call(rings[0], 0.0, true)
	return m

## Tube along a polyline; closed loops the path. radius: float or Callable(t).
static func tube(path: PackedVector3Array, radius: Variant, sides := 6, closed := false, kind := ROPE) -> Msh:
	var m := Msh.new(); var n := path.size(); var rings := []
	for i in n:
		var prev := path[(i - 1 + n) % n if closed else maxi(0, i - 1)]; var next := path[(i + 1) % n if closed else mini(n - 1, i + 1)]
		var t := (next - prev).normalized()
		var a := Vector3.UP.cross(t)
		if a.length_squared() < 1e-4: a = Vector3.RIGHT
		a = a.normalized()
		var b := t.cross(a)
		var rad: float = radius.call(i / float(n - 1)) if radius is Callable else radius
		var ids := PackedInt32Array()
		for k in sides:
			var an := k / float(sides) * TAU
			ids.append(m.vert(path[i] + a * cos(an) * rad + b * sin(an) * rad, kind))
		rings.append(ids)
	for i in (n if closed else n - 1):
		for k in sides:
			var a: int = rings[i][k]; var b: int = rings[i][(k + 1) % sides]; var c: int = rings[(i + 1) % n][k]; var d: int = rings[(i + 1) % n][(k + 1) % sides]
			m.tri(a, b, d); m.tri(a, d, c)
	return m

## Thick twisted rope around a rounded-rectangle cross-section at height y, sagging toward +z.
static func rope_band(hx: float, hz: float, y: float, radius: float, sag := 0.1) -> Msh:
	var parts := []
	for phase: float in [0.0, 2.09, 4.19]:
		var path := PackedVector3Array()
		for i in 96:
			var a := i / 96.0 * TAU; var c := cos(a); var s := sin(a)
			var k := pow(pow(absf(c), 4.0) + pow(absf(s), 4.0), -0.25); var tw := a * 26.0 + phase
			var out := 1.0 + cos(tw) * radius * 0.5 / maxf(hx, hz)
			path.append(Vector3(c * k * (hx + radius * 0.6) * out, y - sag * pow(maxf(0.0, s), 2.0) + sin(tw) * radius * 0.55, s * k * (hz + radius * 0.6) * out))
		parts.append(tube(path, radius * 0.66, 6, true))
	return merge(parts)

## Folded paper streamer hanging from (x, y, z), facing +z.
static func shide(x: float, y: float, z: float, s := 1.0) -> Msh:
	var m := Msh.new(); var w := 0.11 * s; var h := 0.17 * s; var ox := x; var oy := y
	for i in 4:
		var zz := z + (i % 2) * 0.012
		var b := m.vert(Vector3(ox, oy, zz), PAPER); m.vert(Vector3(ox + w, oy, zz), PAPER); m.vert(Vector3(ox + w, oy - h, zz + 0.01), PAPER); m.vert(Vector3(ox, oy - h, zz + 0.01), PAPER)
		m.tri(b, b + 3, b + 2); m.tri(b, b + 2, b + 1)
		ox += (-1.0 if i % 2 else 1.0) * w * 0.55; oy -= h * 0.86
	return m

## Smooth normals, edge wear from convexity (UV2.x), kind (UV2.y). Returns { mesh: ArrayMesh, radius }.
static func finish(m: Msh) -> Dictionary:
	var n := m.p.size()
	var nrm := PackedVector3Array(); nrm.resize(n)
	var sum := PackedVector3Array(); sum.resize(n)
	var len := PackedFloat32Array(); len.resize(n)
	var cnt := PackedInt32Array(); cnt.resize(n)
	var index := PackedInt32Array(); index.resize(m.t.size())
	for i in range(0, m.t.size(), 3):
		var ids := [m.t[i], m.t[i + 1], m.t[i + 2]]
		var fn := (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]])
		for k in 3:
			var v: int = ids[k]
			nrm[v] += fn
			for o: int in [ids[(k + 1) % 3], ids[(k + 2) % 3]]:
				sum[v] += m.p[o]; cnt[v] += 1; len[v] += m.p[o].distance_to(m.p[v])
		index[i] = ids[0]; index[i + 1] = ids[2]; index[i + 2] = ids[1]
	var uv2 := PackedVector2Array(); uv2.resize(n)
	var radius := 0.0
	for i in n:
		nrm[i] = nrm[i].normalized() if nrm[i].length_squared() > 0.0 else Vector3.UP
		var wear := 0.0
		if cnt[i] > 0:
			var d := (m.p[i] - sum[i] / cnt[i]).dot(nrm[i])
			wear = clampf(d / (len[i] / cnt[i] + 1e-6) * 5.0 - 0.08, 0.0, 1.0)
		uv2[i] = Vector2(wear, m.kind[i])
		radius = maxf(radius, m.p[i].length())
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = m.p; a[Mesh.ARRAY_NORMAL] = nrm; a[Mesh.ARRAY_TEX_UV2] = uv2; a[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return { mesh = mesh, radius = radius }
