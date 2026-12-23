extends RefCounted
## Precutting: splits a procedural mesh with a plane and closes both halves with a rough, jagged fracture face.

const G := preload("geom.gd")
const FRESH := 4      # kind of a broken face: paler and rougher than the weathered skin

static func _rough(p: Vector3, amp: float) -> float:
	return (G.noise(p.x * 7.0 + 3.1, p.y * 7.0, p.z * 7.0) + 0.5 * G.noise(p.x * 19.0, p.y * 19.0 + 5.7, p.z * 19.0)) * amp

## Returns [behind the plane, in front of it]. The plane normal points to the second half.
static func split(m: G.Msh, plane: Plane, jag := 0.09) -> Array:
	var out := [G.Msh.new(), G.Msh.new()]
	var maps := [{}, {}]
	var cuts := [PackedVector3Array(), PackedVector3Array()]      # pairs of points on the cut, per half
	var dist := PackedFloat32Array(); dist.resize(m.p.size())
	for i in m.p.size(): dist[i] = plane.distance_to(m.p[i])
	var take := func(side: int, i: int) -> int:
		var k: int = maps[side].get(i, -1)
		if k < 0: k = out[side].vert(m.p[i], m.kind[i]); maps[side][i] = k
		return k
	var cross := func(side: int, a: int, b: int) -> int:
		var key := Vector2i(mini(a, b), maxi(a, b))
		var k: int = maps[side].get(key, -1)
		if k < 0:
			var t := dist[key.x] / (dist[key.x] - dist[key.y])
			k = out[side].vert(m.p[key.x].lerp(m.p[key.y], t), m.kind[key.x]); maps[side][key] = k
		return k
	for t in range(0, m.t.size(), 3):
		var ids := [m.t[t], m.t[t + 1], m.t[t + 2]]
		for side in 2:
			var poly := PackedInt32Array(); var on := PackedInt32Array()
			for e in 3:
				var a: int = ids[e]; var b: int = ids[(e + 1) % 3]
				var ina := (dist[a] <= 0.0) == (side == 0); var inb := (dist[b] <= 0.0) == (side == 0)
				if ina: poly.append(take.call(side, a))
				if ina != inb:
					var c: int = cross.call(side, a, b)
					poly.append(c); on.append(c)
			for k in range(2, poly.size()): out[side].tri(poly[0], poly[k - 1], poly[k])
			if on.size() == 2: cuts[side].append(out[side].p[on[0]]); cuts[side].append(out[side].p[on[1]])
	for side in 2: _cap(out[side], cuts[side], plane.normal * (1.0 if side == 0 else -1.0), jag)
	return out

# A fan with a middle ring, both pushed in and out by noise, so the break reads as torn stone and not as a saw cut.
static func _cap(m: G.Msh, seg: PackedVector3Array, n: Vector3, jag: float) -> void:
	if seg.size() < 6: return
	var c := Vector3.ZERO
	for v in seg: c += v
	c /= seg.size()
	var cj := c + n * _rough(c, jag)
	var add := func(a: Vector3, b: Vector3, d: Vector3) -> void:
		var face := (b - a).cross(d - a)
		if face.length_squared() < 1e-12: return
		var i := m.vert(a, FRESH); var j := m.vert(b, FRESH); var k := m.vert(d, FRESH)
		if face.dot(n) < 0.0: m.t.append_array([i, k, j])
		else: m.t.append_array([i, j, k])
	for s in range(0, seg.size(), 2):
		var a := seg[s]; var b := seg[s + 1]
		var ma := a.lerp(c, 0.5); var mb := b.lerp(c, 0.5)
		ma += n * _rough(ma, jag); mb += n * _rough(mb, jag)
		add.call(a, b, mb); add.call(a, mb, ma); add.call(ma, mb, cj)
