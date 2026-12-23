extends RefCounted
## The Hollow: a floating slab of black glass and basalt over a sea of magma, under a huge cracked moon. Built at load,
## shown when the stage changes. The floor itself is the arena's ground shader with HOLLOW (arena.gd builds it).

const G := preload("geom.gd")
const SUN_DIR := Vector3(-0.52, 0.42, -0.744)
const SUN_COLOR := Vector3(3.4, 4.3, 7.0)

var root: Node3D
var proxies: Array[Dictionary] = []       # magma and masses for the GI, added while the stage is shown
var lights: Array = []                    # magma glow on fighters and rocks, added while the stage is shown
var list: Array = []                      # breakables of this stage
var _spin: Array = []                     # [node, centre, axis, speed, bob]
var _rng := RandomNumberGenerator.new()

## the outline of the slab, the same function as in ground.gdshaderinc
static func edge(x: float, z: float) -> float:
	var n := 0.16 * sin(x * 0.7 + z * 0.3) + 0.10 * sin(z * 1.3 - x * 0.45) + 0.06 * sin(x * 2.1 + z * 1.7)
	return pow(absf(x) / 21.0, 4.0) + pow(absf(z + 1.5) / 13.0, 4.0) + n

static func floor_at(x: float, z: float) -> float:
	return Core.ground(x, z) if edge(x, z) <= 1.0 else -1e6

func _mat(path: String, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load(path)
	for k: String in params: m.set_shader_parameter(k, params[k])
	return m

func _mesh_node(mesh: Mesh, mat: Material, xf := Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.material_override = mat; mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(mi)
	return mi

func _multi(mesh: Mesh, mat: Material, xfs: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
	mm.mesh = mesh; mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_custom_data(i, Color(3, 0, 0, _rng.randf()))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(mi)
	return mi

## A six-sided prism with a slanted, pointed head: basalt column and glass crystal alike. Stands on y = 0.
static func prism(h: float, r: float, seed: int, tip := 0.35) -> G.Msh:
	var m := G.Msh.new(); var rand := G.Rng.new(seed)
	var ring := func(y: float, rad: float, jitter: float) -> PackedInt32Array:
		var ids := PackedInt32Array()
		for i in 6:
			var a := i / 6.0 * TAU
			ids.append(m.vert(Vector3(cos(a) * rad, y + (rand.next() - 0.5) * jitter, sin(a) * rad), G.STONE))
		return ids
	var a: PackedInt32Array = ring.call(0.0, r * 1.05, 0.0)
	var b: PackedInt32Array = ring.call(h * (1.0 - tip), r, h * 0.08)
	var top := m.vert(Vector3((rand.next() - 0.5) * r, h, (rand.next() - 0.5) * r), G.STONE)
	var bottom := m.vert(Vector3(0, -0.02, 0), G.STONE)
	for i in 6:
		var j := (i + 1) % 6
		m.tri(a[i], b[i], a[j]); m.tri(a[j], b[i], b[j]); m.tri(b[i], top, b[j]); m.tri(a[j], bottom, a[i])
	return m

# hard edges: every triangle gets its own corners before the normals are made
static func flat(m: G.Msh) -> G.Msh:
	var out := G.Msh.new()
	for i in m.t.size(): out.t.append(out.vert(m.p[m.t[i]], m.kind[m.t[i]]))
	return out

func build(meshes: Dictionary, props_mat: ShaderMaterial) -> void:
	_rng.seed = 5077
	_underside()
	_sea()
	_columns()
	_shards()
	_islands()
	_old_arena(meshes, props_mat)
	_breakables(meshes)
	for p: Array in [[Vector3(-19, -0.4, -5), Vector3(1.6, 0.25, 3.0)], [Vector3(19, -0.4, -4), Vector3(1.6, 0.25, 3.0)], [Vector3(-8, -0.45, -13.2), Vector3(3.5, 0.25, 0.9)],
			[Vector3(7, -0.45, -13.6), Vector3(3.0, 0.25, 0.9)], [Vector3(-13, -0.5, 8.5), Vector3(2.0, 0.2, 1.0)], [Vector3(13, -0.5, 8.5), Vector3(2.0, 0.2, 1.0)]]:
		proxies.append({ shape = "ellipsoid", xform = Transform3D(Basis.from_scale(p[1]), p[0] + Vector3(0, 0.45, 0)), albedo = Vector3(0.02, 0.01, 0.01), emissive = Vector3(3.2, 0.62, 0.07) })
	for l: Array in [[Vector3(-13, 0.35, -5.5), 6.0, 8.0], [Vector3(13, 0.35, -5.0), 6.0, 8.0], [Vector3(-2, 0.25, -11.0), 4.5, 8.0]]:
		lights.append({ pos = l[0], color = Vector3(1.0, 0.27, 0.04), intensity = l[1], reach = l[2], size = 0.8, flicker = 0.15 })

# the broken rock under the slab, hanging down to a point
func _underside() -> void:
	const N := 260
	var mid := Vector3(0, 0, -1.5)
	var rim := PackedVector3Array()
	for i in N:
		var a := i / float(N) * TAU
		var dir := Vector3(cos(a), 0, sin(a))
		var lo := 0.0; var hi := 40.0
		for k in 24:
			var r := (lo + hi) / 2.0
			if edge(mid.x + dir.x * r, mid.z + dir.z * r) > 1.0: hi = r
			else: lo = r
		rim.append(mid + dir * lo)
	var rings := [[0.0, 1.004, 0.0], [-0.35, 1.0, 0.1], [-1.3, 0.985, 0.6], [-3.2, 0.9, 1.6], [-6.0, 0.68, 2.6], [-9.5, 0.42, 3.0], [-14.0, 0.14, 2.0], [-17.0, 0.01, 0.0]]
	var m := G.Msh.new()
	for j in rings.size():
		for i in N:
			var p := rim[i]
			var y: float = rings[j][0]
			var q: Vector3 = mid + (p - mid) * rings[j][1]
			var jag: float = rings[j][2]
			# columns of basalt: neighbours share their drop in small groups, so the underside reads as broken prisms
			var g := i / 5
			q.y = (Terrain.base_height(p.x, p.z) - 0.02 if j < 2 else 0.0) + y + G.noise(g * 3.7, j * 1.9, 0.5) * jag * 2.6
			q.x += G.noise(g * 5.1, j * 2.3, 1.5) * jag; q.z += G.noise(g * 5.3, j * 2.9, 2.5) * jag
			m.vert(q, G.STONE)
	for j in rings.size() - 1:
		for i in N:
			var a := j * N + i; var b := j * N + (i + 1) % N; var c := a + N; var d := b + N
			m.tri(a, b, c); m.tri(b, d, c)
	_mesh_node(G.finish(flat(m)).mesh, _mat("res://world/arena/basalt.gdshader", { veins = 1.0, under = 1.0 }))

func _sea() -> void:
	var plane := PlaneMesh.new(); plane.size = Vector2(1100, 1100)
	_mesh_node(plane, _mat("res://world/arena/magma.gdshader"), Transform3D(Basis.IDENTITY, Vector3(0, -42, -120)))

# clusters of basalt columns along the back and the ends of the slab
func _columns() -> void:
	var mat := _mat("res://world/arena/basalt.gdshader", { under = 0.12, veins = 0.0 })
	var meshes := []
	for k in 3: meshes.append(G.finish(flat(prism(1.0, 0.3, 41 + k * 7, 0.08 + k * 0.03))).mesh)
	var xfs := [[], [], []]
	for c: Array in [[-17.5, -7.0, 3.4, 16], [-14.0, -11.5, 2.2, 12], [-8.0, -12.8, 1.1, 8], [6.5, -13.0, 1.3, 9], [13.0, -11.0, 2.6, 13], [17.8, -5.5, 3.8, 16], [19.0, 3.0, 1.8, 8], [-19.0, 4.0, 2.0, 9], [0.5, -13.8, 0.6, 5]]:
		for i in int(c[3]):
			var x: float = c[0] + _rng.randf_range(-1.4, 1.4); var z: float = c[1] + _rng.randf_range(-0.8, 0.8)
			var h: float = c[2] * _rng.randf_range(0.45, 1.6)
			if edge(x, z) > 0.97: continue
			var s := _rng.randf_range(0.7, 1.35)
			xfs[i % 3].append(Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.09, 0.09), _rng.randf() * TAU, _rng.randf_range(-0.09, 0.09))) * Basis.from_scale(Vector3(s, h, s)), Vector3(x, Terrain.base_height(x, z) - 0.1, z)))
		proxies.append({ shape = "box", xform = Transform3D(Basis.from_scale(Vector3(1.3, c[2] * 0.45, 0.7)), Vector3(c[0], c[2] * 0.4, c[1])), albedo = Vector3(0.05, 0.045, 0.055), emissive = Vector3.ZERO })
	for k in 3: _multi(meshes[k], mat, xfs[k])

# shards of black glass hanging in the air, each cluster turning slowly
func _shards() -> void:
	var mat := _mat("res://world/arena/crystal.gdshader")
	var mesh: Mesh = G.finish(flat(G.merge([prism(0.62, 0.17, 9, 0.5), G.transform(prism(0.45, 0.17, 10, 0.55), Vector3.ZERO, Vector3(PI, 0, 0))]))).mesh
	for c: Array in [[Vector3(-13, 4.2, -10), 14, 3.0, 1.0], [Vector3(12, 5.0, -12), 16, 3.5, 1.1], [Vector3(-26, 2.0, -18), 20, 6.0, 2.0], [Vector3(24, 1.0, -22), 20, 6.0, 2.2],
			[Vector3(2, 8.5, -30), 24, 9.0, 1.8], [Vector3(-9, -5.0, -20), 18, 6.0, 2.4], [Vector3(16, -6.0, -8), 12, 4.0, 1.5], [Vector3(-23, 3.0, 2), 10, 3.0, 0.9]]:
		var centre: Vector3 = c[0]; var xfs := []
		for i in int(c[1]):
			var off := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.55, 0.55), _rng.randf_range(-1, 1)) * float(c[2])
			var s: float = c[3] * _rng.randf_range(0.25, 1.0)
			xfs.append(Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf() * TAU, _rng.randf_range(-0.6, 0.6))) * Basis.from_scale(Vector3(s, s * _rng.randf_range(0.8, 1.8), s)), off))
		var node := _multi(mesh, mat, xfs)
		node.position = centre
		_spin.append([node, centre, Vector3(_rng.randf_range(-0.2, 0.2), 1, _rng.randf_range(-0.2, 0.2)).normalized(), _rng.randf_range(0.02, 0.06) * (1.0 if _rng.randf() < 0.5 else -1.0), 0.3])

# far islands of rock, silhouettes against the glow
func _islands() -> void:
	var mat := _mat("res://world/arena/basalt.gdshader", { under = 1.5, veins = 0.0, far_haze = 0.85 })
	var mesh: Mesh = G.finish(G.warp(G.boulder(811, 16, 22, 0.55, 0.13), func(p: Vector3) -> Vector3:
		return Vector3(p.x, p.y * (0.45 if p.y > 0.0 else 1.9 - 1.2 * Vector2(p.x, p.z).length()), p.z))).mesh
	for c: Array in [[-52, -4, -80, 11], [38, 3, -95, 14], [70, -10, -70, 12], [-95, 8, -130, 20], [12, -16, -60, 7], [-24, -20, -55, 8], [105, 12, -160, 24], [-40, -24, -28, 6],
			[44, -22, -36, 8], [8, 14, -190, 16], [-70, -18, -40, 10], [58, 18, -120, 9]]:
		var s: float = c[3]
		var node := _mesh_node(mesh, mat, Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(Vector3(s, s * _rng.randf_range(0.7, 1.1), s)), Vector3(c[0], c[1], c[2])))
		_spin.append([node, node.position, Vector3.UP, 0.006, 0.6])

# what is left of the first arena hangs around the slab, turning slowly: half the torii, walls, slabs
func _old_arena(meshes: Dictionary, mat: ShaderMaterial) -> void:
	var torii: Dictionary = meshes.torii.parts
	var half := G.merge([torii.post1, torii.foot1])
	for key: String in ["kasagi", "cap", "nuki"]:
		var cut: Array = preload("cut.gd").split(torii[key], Plane(Vector3(1, 0.3, 0.1).normalized(), Vector3(0.2, 8.6, 0)), 0.25)
		half = G.merge([half, cut[1]])
	var mesh: Mesh = G.finish(G.transform(half, Vector3(-2.4, -5.5, 0))).mesh
	var put := func(m: Mesh, pos: Vector3, rot: Vector3, s: float, speed: float, paint: float) -> void:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true; mm.mesh = m; mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3.ZERO))
		mm.set_instance_color(0, Color(1, 1, 1, 2.0))
		mm.set_instance_custom_data(0, Color(3, paint, -40.0, _rng.randf()))
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat; mi.position = pos; mi.rotation = rot
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(mi)
		_spin.append([mi, pos, Vector3(0.15, 1, 0.1).normalized(), speed, 0.45])
	put.call(mesh, Vector3(12.5, 3.4, -24.0), Vector3(0.12, -0.3, 0.34), 0.92, 0.025, 1.0)
	put.call(meshes.pillar.mesh, Vector3(-19.5, 2.6, -15.0), Vector3(0.5, 0.3, 0.9), 1.3, -0.05, 0.0)
	put.call(meshes.lantern.mesh, Vector3(-11.0, 5.6, -19.0), Vector3(0.4, 0.0, -0.5), 1.2, 0.08, 0.0)
	put.call(meshes.monolith0.mesh, Vector3(27.0, -3.0, -26.0), Vector3(-0.5, 0.2, 0.7), 1.4, 0.03, 0.0)
	put.call(meshes.slabBroken.mesh, Vector3(4.0, 7.2, -26.0), Vector3(0.3, 0.6, 0.25), 1.6, -0.06, 0.6)
	for i in 16:
		var side := -1.0 if i % 2 else 1.0
		var pos := Vector3(side * _rng.randf_range(9, 34), _rng.randf_range(-7, 8), _rng.randf_range(-36, -17))
		put.call(meshes["block%d" % (i % 4)].mesh if i % 3 else meshes["rock%d" % (i % 4)].mesh, pos, Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU, _rng.randf_range(0.7, 1.5), _rng.randf_range(-0.15, 0.15), 0.0)

func _inst(pos: Vector3, rot: Vector3, s: Vector3, extra := {}) -> Dictionary:
	var d := { xform = Transform3D(Basis.from_euler(rot, EULER_ORDER_XYZ) * Basis.from_scale(s), pos), layer = 3, paint = 0.0, tint = Vector3(0.55, 0.55, 0.68), ground = pos.y if pos.y < 1.0 else -40.0, seed = _rng.randf() }
	d.merge(extra, true)
	return d

# glass columns, two broken lanterns and pieces hanging low enough to be hit
func _breakables(meshes: Dictionary) -> void:
	for k in 2:
		var m := flat(prism(1.9 + k * 0.4, 0.3, 77 + k, 0.3))
		var d := G.finish(m); d.src = m; d.parts = {}; d.proxy = [["cylinder", Vector3(0, 0.8, 0), Vector3(0.3, 0.8, 0.3)]]
		meshes["crystal%d" % k] = d
	var i := 0
	for c: Array in [[-8.6, -3.0, 0.75], [-9.3, -3.4, 0.5], [8.9, -3.3, 0.8], [9.7, -2.7, 0.45], [-14.2, -2.2, 0.9], [14.6, -1.8, 1.15], [-5.6, -6.6, 0.5], [5.4, -7.2, 0.55], [-12.5, 3.2, 0.5], [12.8, 3.6, 0.6],
			[-11.4, -7.4, 1.25], [11.0, -8.0, 1.3]]:
		var x: float = c[0]; var z: float = c[1]; var s: float = c[2]
		list.append({ name = "crystal%d" % (i % 2), inst = _inst(Vector3(x, Terrain.base_height(x, z) - 0.05, z), Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf() * TAU, _rng.randf_range(-0.12, 0.12)), Vector3(s, s, s)) })
		i += 1
	for c: Array in [[-10.2, -4.4, 0.3], [10.6, -4.6, -0.4]]:
		list.append({ name = "lantern", inst = _inst(Vector3(c[0], Terrain.base_height(c[0], c[1]) - 0.08, c[1]), Vector3(0.03, c[2], -0.05), Vector3.ONE, { lit = false, broken = true }) })
	for c: Array in [[-11.0, 3.0, -5.5, 0], [11.8, 3.5, -6.5, 1], [-15.5, 2.2, -2.5, 1], [15.8, 2.4, -3.0, 0], [-4.8, 4.6, -10.0, 1], [6.2, 4.2, -10.5, 0]]:
		list.append({ name = "block%d" % int(c[3]), inst = _inst(Vector3(c[0], c[1], c[2]), Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf() * TAU, _rng.randf_range(-0.4, 0.4)), Vector3.ONE * _rng.randf_range(0.9, 1.3), { hover = 0.16 }) })

func update(time: float) -> void:
	for s: Array in _spin:
		var n: Node3D = s[0]
		var k: float = s[1].x * 0.7 + s[1].z * 0.3
		if not n.has_meta("s0"): _r0(n)
		n.transform = Transform3D(Basis(s[2], time * s[3]) * Basis.from_euler(n.get_meta("r0")) * Basis.from_scale(n.get_meta("s0")), s[1] + Vector3(0, sin(time * 0.35 + k) * s[4], 0))

func _r0(n: Node3D) -> Vector3:
	n.set_meta("r0", n.rotation); n.set_meta("s0", n.scale)
	return n.rotation
