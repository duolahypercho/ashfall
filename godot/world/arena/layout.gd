extends RefCounted
## What stands where. build() returns { name: { mesh, radius, proxy: [[shape, centre, half]], instances: [] } }.
## The fight lane (|x| < 13, -4 < z < 5) stays empty; a low open corridor behind the middle keeps the fighters readable.
## The order of the random calls matches the web version, so both place the same stones.

const G := preload("geom.gd")
const STRATA := 2
const MASONRY := 3

var meshes := {}
var rand: G.Rng

func R(a: float, b: float) -> float: return rand.range_(a, b)
static func _base(x: float, z: float) -> float: return Terrain.base_height(x, z)

## lods: coarser versions of the same shape, for instances that are small on screen
func _def(name: String, m: G.Msh, proxy: Array, lods := [], parts := {}) -> void:
	var d := G.finish(m); d.proxy = proxy; d.instances = []; d.lods = lods.map(G.finish); d.src = m; d.parts = parts; meshes[name] = d      # src and parts: what the breakables are cut from

## y is measured from the ground under (x, z); negative sinks the base. o: rot s layer paint tint ground
func _put(name: String, x: float, y: float, z: float, o := {}) -> void:
	var ground: float = o.ground if o.has("ground") else _base(x, z)
	var s: Variant = o.get("s", 1.0)
	var scale: Vector3 = s if s is Vector3 else Vector3(s, s, s)
	var xf := Transform3D(Basis.from_euler(o.get("rot", Vector3.ZERO), EULER_ORDER_XYZ) * Basis.from_scale(scale), Vector3(x, ground + y, z))
	meshes[name].instances.append({ xform = xf, layer = o.get("layer", STRATA), paint = o.get("paint", 0.0), tint = o.get("tint", Vector3.ONE), ground = ground, seed = rand.next() })

func build() -> Dictionary:
	rand = G.Rng.new(7041)
	_meshes()
	_place()
	return meshes

func _meshes() -> void:
	var ell := [["ellipsoid", Vector3.ZERO, Vector3(0.85, 0.75, 0.85)]]
	for i in 4: _def("rock%d" % i, G.boulder(11 + i * 31, 12, 11 + i * 3), ell, [G.boulder(11 + i * 31, 6, 11 + i * 3), G.boulder(11 + i * 31, 3, 11 + i * 3)])
	for i in 3: _def("stone%d" % i, G.boulder(301 + i * 17, 7, 9, 0.34, 0.04), ell, [G.boulder(301 + i * 17, 4, 9, 0.34, 0.04), G.boulder(301 + i * 17, 2, 9, 0.34, 0.04)])
	for i in 3: _def("pebble%d" % i, G.boulder(501 + i * 13, 2, 7, 0.34, 0.0), ell, [G.boulder(501 + i * 13, 2, 7, 0.34, 0.0), G.boulder(501 + i * 13, 1, 7, 0.34, 0.0)])
	for i in 2:
		var spire := G.warp(G.boulder(700 + i * 9, 15, 18, 0.34, 0.11), func(p: Vector3) -> Vector3:
			var k := 1.0 - maxf(0.0, p.y) * 0.45
			return Vector3(p.x * k, p.y * 2.6, p.z * k))
		var far_spire := G.warp(G.boulder(700 + i * 9, 6, 18, 0.34, 0.11), func(p: Vector3) -> Vector3:
			var k := 1.0 - maxf(0.0, p.y) * 0.45
			return Vector3(p.x * k, p.y * 2.6, p.z * k))
		_def("spire%d" % i, spire, [["ellipsoid", Vector3(0, 0.2, 0), Vector3(0.7, 2.2, 0.7)]], [far_spire, far_spire])

	var box := func(sx: float, sy: float, sz: float) -> Array: return [["box", Vector3.ZERO, Vector3(sx, sy, sz) / 2.0]]
	for i in 4:
		var coarse := G.block(1.1, 0.55, 0.7, { seed = 40 + i, r = 0.055, step = 0.3, chips = 4 + i, chip = 0.13 })
		_def("block%d" % i, G.block(1.1, 0.55, 0.7, { seed = 40 + i, r = 0.055, step = 0.13, chips = 4 + i, chip = 0.13 }), box.call(1.1, 0.55, 0.7), [G.block(1.1, 0.55, 0.7, { seed = 40 + i, r = 0.055, step = 0.18, chips = 4 + i, chip = 0.13 }), coarse])
	_def("slab", G.block(2.2, 0.3, 1.0, { seed = 61, r = 0.07, step = 0.13, chips = 7, chip = 0.16 }), box.call(2.2, 0.3, 1.0))
	_def("slabBroken", G.block(1.8, 0.34, 0.9, { seed = 62, r = 0.06, step = 0.11, chips = 6, broken = 1 }), box.call(1.8, 0.34, 0.9))
	_def("drum", G.column(1.25, 0.55, 0.54, { seed = 5, radial = 40, step = 0.12, flutes = 16, cracks = 0.04 }), [["cylinder", Vector3(0, 0.62, 0), Vector3(0.55, 0.62, 0.55)]])
	_def("pillar", G.column(3.6, 0.56, 0.47, { seed = 9, radial = 40, step = 0.13, flutes = 16, broken = 0.9, cracks = 0.06 }), [["cylinder", Vector3(0, 1.6, 0), Vector3(0.52, 1.6, 0.52)]])
	_def("plinth", G.block(1.5, 0.5, 1.5, { seed = 77, r = 0.08, step = 0.14, chips = 6 }), box.call(1.5, 0.5, 1.5))

	# rope-bound monoliths: 4.8 m tall in mesh units, base at y = 0
	for i in 2:
		var h := 4.8; var hx := 0.72 - i * 0.08; var hz := 0.52
		var taper := func(y: float) -> float: return 1.0 - 0.34 * (y / h)
		var body := G.warp(G.block(hx * 2.0, h, hz * 2.0, { seed = 90 + i, r = 0.2, step = 0.14, chips = 14, chip = 0.3, rough = 0.075 }), func(p: Vector3) -> Vector3:
			var yy := p.y + h / 2.0; var k: float = taper.call(yy)
			var top := maxf(0.0, yy - h * 0.82) * (-p.x if i else p.x) * 0.9
			return Vector3(p.x * k + G.fbm(yy * 0.9, i, 0) * 0.14, yy - maxf(0.0, top), p.z * k))
		var parts := [body]
		var named := { body = body }
		for b: Array in [[h * 0.60, 0.085, 0.16], [h * 0.555, 0.055, 0.05]]: parts.append(G.rope_band(hx * taper.call(b[0]) + 0.02, hz * taper.call(b[0]) + 0.02, b[0], b[1], b[2]))
		for sx: float in [-0.3, 0.2]: parts.append(G.shide(sx - 0.05, h * 0.60 - 0.22, hz * taper.call(h * 0.55) + 0.14, 1.05))
		named.rope = G.merge([parts[1], parts[2]]); named.papers = G.merge([parts[3], parts[4]])
		_def("monolith%d" % i, G.merge(parts), [["box", Vector3(0, 2.3, 0), Vector3(hx * 0.85, 2.3, hz * 0.85)]], [], named)

	_lantern()
	_torii()

# stone lantern, about 2.3 m
func _lantern() -> void:
	var post := func(x: float, z: float) -> G.Msh: return G.transform(G.block(0.09, 0.42, 0.09, { seed = 3, r = 0.02, step = 0.1, chips = 1, chip = 0.02, rough = 0.006 }), Vector3(x, 1.42, z))
	var flame := G.transform(G.block(0.2, 0.24, 0.2, { seed = 4, r = 0.08, step = 0.1, chips = 0, rough = 0.0 }), Vector3(0, 1.38, 0))
	flame.kind.fill(G.FLAME)
	var roof := G.warp(G.block(1.0, 0.34, 1.0, { seed = 8, r = 0.05, step = 0.09, chips = 5, chip = 0.11, rough = 0.012 }), func(p: Vector3) -> Vector3:
		var t := (p.y + 0.17) / 0.34; var k := 1.0 - 0.68 * t; var lift := pow(maxf(absf(p.x), absf(p.z)) * 2.0, 4.0) * 0.09 * (1.0 - t)
		return Vector3(p.x * k, p.y + lift + 1.83, p.z * k))
	var parts := {
		base = G.transform(G.block(0.78, 0.28, 0.78, { seed = 1, r = 0.06, step = 0.1, chips = 5, chip = 0.08 }), Vector3(0, 0.14, 0)),
		post = G.transform(G.column(0.86, 0.19, 0.16, { seed = 2, radial = 16, step = 0.1, cracks = 0.012 }), Vector3(0, 0.26, 0)),
		table = G.transform(G.block(0.66, 0.17, 0.66, { seed = 5, r = 0.04, step = 0.09, chips = 4, chip = 0.05, rough = 0.01 }), Vector3(0, 1.14, 0)),
		sticksL = G.merge([post.call(-0.21, -0.21), post.call(-0.21, 0.21)]),
		sticksR = G.merge([post.call(0.21, -0.21), post.call(0.21, 0.21)]),
		flame = flame,
		lid = G.transform(G.block(0.6, 0.09, 0.6, { seed = 6, r = 0.025, step = 0.09, chips = 2, chip = 0.04, rough = 0.008 }), Vector3(0, 1.66, 0)),
		roof = roof,
		knob = G.transform(G.boulder(31, 3, 4, 0.1, 0.0), Vector3(0, 2.09, 0), Vector3.ZERO, Vector3(0.11, 0.14, 0.11))
	}
	_def("lantern", G.merge(parts.values()), [["box", Vector3(0, 0.6, 0), Vector3(0.25, 0.6, 0.25)], ["box", Vector3(0, 1.6, 0), Vector3(0.42, 0.45, 0.42)]], [], parts)

# the great torii: about 10 m, one end of the lintel snapped off
func _torii() -> void:
	var parts := []
	var named := {}
	for side: int in [-1, 1]:
		parts.append(G.transform(G.column(9.0, 0.66, 0.5, { seed = 100 + side, radial = 36, step = 0.2, rough = 0.03, cracks = 0.09 }), Vector3(side * 3.55, 0, 0), Vector3(0, 0, side * 0.032)))
		named["post%d" % ((side + 1) / 2)] = parts[-1]
	for side: int in [-1, 1]:
		parts.append(G.transform(G.column(0.75, 0.98, 0.82, { seed = 120 + side, radial = 32, step = 0.12, cracks = 0.05 }), Vector3(side * 3.55, -0.05, 0)))
		named["foot%d" % ((side + 1) / 2)] = parts[-1]
	var sweep := func(x: float, amt: float) -> float: return pow(absf(x) / 5.6, 3.2) * amt
	parts.append(G.warp(G.block(10.4, 0.62, 1.15, { seed = 111, r = 0.09, step = 0.2, chips = 12, chip = 0.32, rough = 0.035, broken = -1 }), func(p: Vector3) -> Vector3: return Vector3(p.x, p.y + 9.22 + sweep.call(p.x, 0.75), p.z)))
	named.kasagi = parts[-1]
	parts.append(G.warp(G.block(10.9, 0.32, 1.42, { seed = 112, r = 0.08, step = 0.2, chips = 14, chip = 0.36, rough = 0.03, broken = -1 }), func(p: Vector3) -> Vector3: return Vector3(p.x + 0.1, p.y * (1.0 + pow(absf(p.x) / 5.6, 3.0) * 0.6) + 9.68 + sweep.call(p.x, 0.95), p.z)))
	named.cap = parts[-1]
	parts.append(G.warp(G.block(9.3, 0.6, 0.52, { seed = 113, r = 0.06, step = 0.18, chips = 9, chip = 0.18, broken = -1 }), func(p: Vector3) -> Vector3: return Vector3(p.x, p.y + 7.35 - p.x * 0.008, p.z)))
	named.nuki = parts[-1]
	parts.append(G.transform(G.block(0.9, 1.5, 0.42, { seed = 114, r = 0.06, step = 0.14, chips = 5 }), Vector3(0, 8.3, 0)))
	named.hub = parts[-1]
	var path := PackedVector3Array()
	for i in 80:
		var t := i / 79.0
		path.append(Vector3(-3.1 + 6.2 * t, 6.85 - sin(t * PI) * 0.85, 0.36))
	parts.append(G.tube(path, func(t: float) -> float: return 0.07 + sin(t * PI) * 0.13 + sin(t * 190.0) * 0.014, 9))
	named.rope = parts[-1]
	var papers := []
	for t: float in [0.22, 0.4, 0.6, 0.78]: papers.append(G.shide(-3.1 + 6.2 * t, 6.85 - sin(t * PI) * 0.95, 0.5, 2.6))
	named.papers = G.merge(papers)
	parts.append_array(papers)
	_def("torii", G.merge(parts), [
		["cylinder", Vector3(-3.55, 4.5, 0), Vector3(0.58, 4.5, 0.58)], ["cylinder", Vector3(3.55, 4.5, 0), Vector3(0.58, 4.5, 0.58)],
		["box", Vector3(0, 9.5, 0), Vector3(4.9, 0.45, 0.6)], ["box", Vector3(0, 7.35, 0), Vector3(4.4, 0.3, 0.26)]], [], named)

# broken walls: courses of blocks, ragged toward one end
func _wall(x0: float, z0: float, yaw: float, n: int, courses: int, fall: int) -> void:
	var c_ := cos(yaw); var s_ := sin(yaw)
	for c in courses:
		for i in n:
			var t := i / float(maxi(1, n - 1))
			var limit := courses * (1.0 - t * 0.85 if fall > 0 else 0.15 + t * 0.85) + R(-0.7, 0.9)
			if c > limit: continue
			var u := (i - n / 2.0) * 1.12 + (c % 2) * 0.55 + R(-0.13, 0.13)
			var x := x0 + c_ * u; var z := z0 - s_ * u + R(-0.13, 0.13)
			var top := c + 1 > limit - 0.5 and c > 0
			var name := "block%d" % int(floorf(R(0, 4)))
			var rx := R(-0.04, 0.04)
			if rand.next() < 0.1: rx += 0.12
			var ry := yaw + R(-0.11, 0.11)
			if rand.next() < 0.5: ry += PI
			var rz := R(-0.035, 0.035)
			if top: rz += R(-0.14, 0.14)
			var sx := R(0.55, 1.0) if top else R(0.9, 1.14)
			var sy := R(0.9, 1.05); var sz := R(0.85, 1.14)
			var tint := Vector3(R(0.85, 1.12), R(0.85, 1.12), R(0.85, 1.12))
			_put(name, x, 0.18 + c * 0.52 - (0.02 if top else 0.0), z, { rot = Vector3(rx, ry, rz), s = Vector3(sx, sy, sz), tint = tint, layer = MASONRY, ground = _base(x0 + c_ * u, z0 - s_ * u) })
	for i in 4:
		var u := R(-n / 2.0, n / 2.0) * 1.12
		var x := x0 + c_ * u + R(-0.4, 0.4); var z := z0 - s_ * u + R(0.7, 1.9)
		var name := "block%d" % int(floorf(R(0, 4)))
		var y := R(0.02, 0.14)
		var rot := Vector3(R(-0.3, 0.3), R(0, 6), R(-0.3, 0.3))
		_put(name, x, y, z, { rot = rot, s = R(0.55, 0.85), layer = MASONRY })

# big boulders, each with its own apron of stones
func _cluster(x: float, z: float, s: float, n := 7, layer := STRATA) -> void:
	var name := "rock%d" % int(floorf(R(0, 4)))
	var rot := Vector3(R(-0.15, 0.15), R(0, 6.28), R(-0.15, 0.15))
	var sc := Vector3(s * R(0.95, 1.2), s * R(0.7, 1.0), s * R(0.85, 1.1))
	_put(name, x, s * 0.28, z, { rot = rot, s = sc, layer = layer })
	for i in n:
		var a := R(0, 6.28); var d := s * R(0.95, 1.7); var px := x + cos(a) * d; var pz := z + sin(a) * d; var ps := s * R(0.08, 0.27)
		if absf(px) < 13.2 and pz > -4.3 and pz < 5.3: continue
		var nm := ("stone%d" if ps > 0.25 else "pebble%d") % int(floorf(R(0, 3)))
		var r := Vector3(R(0, 6), R(0, 6), R(0, 6))
		_put(nm, px, ps * 0.25, pz, { rot = r, s = Vector3(ps, ps * R(0.6, 1.0), ps), layer = layer })

# rubble: thicker behind the lane, a few pieces framing the foreground
func _rubble(n: int, x0: float, x1: float, z0: float, z1: float, s0: float, s1: float) -> void:
	for i in n:
		var x := R(x0, x1); var z := R(z0, z1); var s := s0 + (s1 - s0) * pow(rand.next(), 3.0)
		if absf(x) < 13.2 and z > -4.3 and z < 5.3: continue
		var rot := Vector3(R(0, 6), R(0, 6), R(0, 6))
		var sc := Vector3(s * R(0.8, 1.3), s * R(0.5, 0.9), s)
		_put(("stone%d" if s > 0.2 else "pebble%d") % (i % 3), x, s * 0.2, z, { rot = rot, s = sc, layer = STRATA if i % 4 else MASONRY })

func _place() -> void:
	var gx := -6.5; var gz := -31.0
	_put("torii", gx, -0.4, gz, { rot = Vector3(0.015, 0.12, 0.055), s = 0.9, layer = MASONRY, paint = 1.0 })
	_put("slabBroken", gx - 6.0, 0.12, gz + 2.2, { rot = Vector3(0.06, 0.5, 0.2), s = Vector3(1.3, 2.0, 1.2), layer = MASONRY, paint = 0.8 })
	for i in 4:
		for k in range(-2, 3):
			if (i == 3 and absi(k) == 2) or (i == 0 and k == 2): continue
			var x := gx + 2.0 + k * 2.18 + R(-0.08, 0.08); var z := -19.0 - i * 0.92
			var y := 0.04 + i * 0.22 + R(-0.03, 0.03)
			var rot := Vector3(R(-0.02, 0.02), R(-0.04, 0.04), R(-0.025, 0.025))
			_put("slab", x, y, z, { rot = rot, layer = MASONRY, ground = _base(x, -19.0) })

	# monoliths
	_put("monolith0", -9.6, -0.35, -9.4, { rot = Vector3(0, 0.28, 0.03), s = 1.1 })
	_put("monolith1", 8.3, -0.4, -10.6, { rot = Vector3(0.02, -0.34, -0.05), s = 1.0 })
	_put("monolith0", 12.6, -0.4, -14.5, { rot = Vector3(0, -0.55, 0.02), s = 1.3 })
	_put("monolith1", -16.5, -0.4, -13.5, { rot = Vector3(0, 0.6, 0.04), s = 1.15 })
	_put("monolith1", 19.0, -0.4, -8.0, { rot = Vector3(0, -0.9, -0.03), s = 0.95 })
	_put("monolith0", -20.0, -0.4, -6.5, { rot = Vector3(0, 0.9, -0.05), s = 0.9 })

	_wall(-7.2, -11.2, 0.14, 6, 5, -1)
	_wall(6.8, -13.4, -0.2, 6, 4, 1)
	_wall(-14.5, -7.2, 0.7, 4, 3, 1)
	_wall(15.6, -6.8, -0.75, 5, 4, -1)
	_wall(13.0, -22.0, -0.15, 7, 4, 1)
	_wall(-17.0, -23.0, 0.3, 6, 5, -1)

	# standing and toppled pillars
	_put("plinth", -3.4, 0.08, -14.6, { rot = Vector3(0, 0.3, 0), layer = MASONRY })
	_put("drum", -3.4, 0.3, -14.6, { rot = Vector3(0, 1.0, 0.02), s = 0.95, layer = MASONRY })
	_put("plinth", 4.4, 0.05, -16.8, { rot = Vector3(0, -0.2, 0), layer = MASONRY })
	_put("pillar", 4.4, 0.25, -16.8, { rot = Vector3(0, 2, -0.03), layer = MASONRY })
	_put("pillar", 9.6, -0.2, -18.5, { rot = Vector3(0, 0.5, 0.06), s = 1.15, layer = MASONRY })
	_put("pillar", -12.4, -0.3, -17.5, { rot = Vector3(0.05, 4, -0.09), s = 1.1, layer = MASONRY })
	# a column lying in pieces
	var drums := [[3.1, -8.1, 0.12], [4.5, -8.45, 0.3], [6.15, -8.7, 0.02]]
	for i in drums.size():
		var d: Array = drums[i]
		_put("drum", d[0] + 0.6, 0.42 - i * 0.02, d[1], { rot = Vector3(i * 1.3, d[2], PI / 2.0 + R(-0.04, 0.04)), s = 0.92, layer = MASONRY })
	_put("plinth", 8.2, 0.02, -7.7, { rot = Vector3(0.1, 0.6, -0.14), s = 0.8, layer = MASONRY })

	# lanterns
	for l: Array in [[-5.3, -6.9, 0.3, 1.0], [5.4, -6.3, -0.25, 0.92], [-9.2, -17.6, 0.1, 1.15], [1.3, -18.2, -0.1, 1.15], [16.5, -11.5, -0.5, 1.0]]:
		var x: float = l[0]; var z: float = l[1]
		var rx := R(-0.03, 0.03); var rz := R(-0.04, 0.04)
		_put("lantern", x, -0.06, z, { rot = Vector3(rx, l[2], rz), s = l[3], layer = MASONRY, ground = _base(x, z) + (0.15 if z < -17.0 else 0.0) })

	for c: Array in [[-12.6, -7.6, 1.7], [11.4, -6.6, 1.35], [-12.4, -12.5, 2.3], [13.8, -11, 2.2], [-17, -2.5, 2.1], [17.5, -1.5, 1.9], [-15.8, 3.5, 1.2], [15.5, 4.4, 1.3],
			[-24, -14, 3.6], [23, -16, 3.2], [-26, -1, 3.0], [27, -4, 3.4], [9, -27, 2.4], [-15.5, -31, 3.0], [18, -33, 3.8], [-29, -36, 4.6]]:
		_cluster(c[0], c[1], c[2])
	_cluster(3.5, -44.0, 2.0, 4)
	_cluster(-6.0, -52.0, 3.0, 4)

	# middle distance: scattered rocks and weathered spires, sparse down the centre
	for i in 90:
		var x := R(-75, 75); var z := R(-85, -26)
		if absf(x - 2.0) < 9.0 and z > -60.0: continue
		if Vector2(x - gx, z - gz).length() < 9.0: continue
		var s := R(0.5, 2.0) * (1.0 + maxf(0.0, -z - 45.0) * 0.02)
		if rand.next() < 0.14 and absf(x) > 17.0:
			var rot := Vector3(0, R(0, 6), R(-0.1, 0.1))
			_put("spire%d" % (i & 1), x, s * 0.9, z, { rot = rot, s = s })
		else:
			var name := "stone%d" % (i % 3) if z < -45.0 else "rock%d" % (i % 4)
			var rot := Vector3(R(-0.2, 0.2), R(0, 6), R(-0.2, 0.2))
			_put(name, x, s * 0.2, z, { rot = rot, s = Vector3(s, s * R(0.55, 0.9), s) })

	# low ledges of bare rock break up the open ash flats behind the gate
	for i in 70:
		var x := R(-55, 55); var z := R(-70, -23); var s := R(1.2, 4.2) * (0.55 if absf(x - 2.0) < 10.0 else 1.0)
		var rot := Vector3(R(-0.1, 0.1), R(0, 6), R(-0.1, 0.1))
		var sx := s * R(1.0, 1.8); var sy := s * R(0.24, 0.52)
		_put("stone%d" % (i % 3), x, s * 0.05, z, { rot = rot, s = Vector3(sx, sy, s) })

	# flanks beyond the fighters' range, for the wide shots
	for i in 46:
		var side := 1.0 if i % 2 else -1.0; var x := side * R(21, 48); var z := R(-25, 20); var s := R(0.6, 2.4)
		var rot := Vector3(R(-0.2, 0.2), R(0, 6), R(-0.2, 0.2))
		_put("stone%d" % (i % 3), x, s * 0.22, z, { rot = rot, s = Vector3(s, s * R(0.6, 1.0), s) })

	_rubble(110, -18, 18, -16, -5.2, 0.05, 0.42)
	for k in 16:
		var x := R(-14, 14); var z := R(-9, -5)
		_rubble(11, x - 0.7, x + 0.7, z - 0.5, z + 0.5, 0.025, 0.26)
	_rubble(45, -14, 14, -6.0, -4.35, 0.02, 0.08)
	_rubble(34, -13, -4.8, 5.4, 8.5, 0.03, 0.26)
	_rubble(34, 4.8, 13, 5.4, 8.5, 0.03, 0.26)
	_rubble(60, -24, -13.4, -5, 6, 0.06, 0.5)
	_rubble(60, 13.4, 24, -5, 6, 0.06, 0.5)
	_rubble(120, -30, 30, -34, -16, 0.12, 0.7)
