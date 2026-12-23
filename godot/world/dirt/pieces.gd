extends RefCounted
## What lies on the ground and is not soil: tilted slabs of broken crust, coin drifts, jade shards. A few hundred instances, moved on the CPU
## only while something is happening to them. Slabs and shards cast shadows.

const LANE := 1.6                    # inside |z| < LANE nothing may stand higher than LOW
const LOW := 0.24
const BEHIND := 0.3                  # nothing raised comes nearer the camera than this far behind the fighters
const CAP := [128, 128, 128, 420, 120]  # per mesh: three slab outlines, coins, shards
const THICK := 0.36                  # slab thickness relative to its radius

var _meshes: Array[Dictionary] = []  # program data per mesh: verts, rows, look, set, caster, items
var _program: Gpu.Program
var _motion: Gpu.Program
var _queued: Array = []               # coins not yet placed: a drift is thrown over a few frames
var _coins_until := 0.0              # game time until which some coin is still in the air
var _heat_until := 0.0
var heat_scale := 0.0
var time := 0.0
var rng := RandomNumberGenerator.new()
var items: Array = [[], [], [], [], []]

func setup(stage_ubo: RID) -> void:
	rng.seed = 77
	_program_path = "res://world/dirt/wgsl/piece.wgsl"
	_stage_ubo = stage_ubo
	var g := Core.gpu
	for k in 5:
		var tris: PackedFloat32Array = _coin() if k == 3 else (_shard() if k == 4 else _slab(19 + k * 13, 5 + k))
		var m := { count = tris.size() / 4, verts = g.buffer("dirt.piece.verts%d" % k, tris), rows = g.buffer("dirt.piece.rows%d" % k, CAP[k] * 48), look = g.buffer("dirt.piece.look%d" % k, CAP[k] * 16), was = g.buffer("dirt.piece.was%d" % k, CAP[k] * 48), dirty = false, moved = -1 }
		var points := PackedVector3Array(); var radius := 0.0
		for v in m.count:
			# clockwise front faces for Godot
			var j: int = v - v % 3 + [0, 2, 1][v % 3]
			var p := Vector3(tris[j * 4], tris[j * 4 + 1], tris[j * 4 + 2])
			points.append(p); radius = maxf(radius, p.length())
		var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = points
		var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		_meshes.append(m)
		# one shadow caster for all three slab outlines and none for the coins: the shadow map has a limited number of places
		if k == 0: _casters.append(_caster("dirt.slabs", mesh, g.buffer("dirt.piece.slab_shadows", 3 * CAP[0] * 48), radius))
		if k == 4: _casters.append(_caster("dirt.shards", mesh, m.rows, radius))

var _casters: Array[Dictionary] = []
var _program_path := ""
var _stage_ubo: RID

func _caster(name: String, mesh: Mesh, rows: RID, radius: float) -> Dictionary:
	return Core.casters.add({ name = name, mesh = mesh, instances = rows, count = 1, instance_radius = radius, center = Vector3(0, 0.3, 0), radius = 18.0, dynamic = false, stamp = 0, visible = true })

## The slabs' rows once more, back to back, for their shared shadow caster.
func _slab_shadows() -> void:
	var rows := PackedFloat32Array()
	for k in 3:
		for it: Dictionary in items[k]:
			if it.has("row"): rows.append_array(it.row)
	var n := rows.size() / 12
	if n: Core.gpu.rd.buffer_update(_casters[0].instances, 0, n * 48, rows.to_byte_array())
	else: Core.gpu.rd.buffer_clear(_casters[0].instances, 0, 48)
	_casters[0].count = maxi(1, n)
	_casters[0].stamp += 1

## In ready_late: the shader needs the chunks of the shadow map and the GI.
func setup_draws() -> void:
	_program = Core.gpu.render(_program_path, "vs", "fs", { depth = "write", cull = "back" })
	_motion = Core.gpu.render(_program_path, "mv", "fsMotion", { depth = "test", cull = "back" })
	for m in _meshes:
		m.set = Core.gpu.bind(_program, 1, [m.verts, m.rows, m.look, _stage_ubo])
		m.motion_set = Core.gpu.bind(_motion, 1, [m.verts, m.rows, m.look, null, m.was])

func draw(l: int, fb: RID) -> void:
	var g := Core.gpu
	if _program.pipelines.is_empty(): g.pipeline_for(_program, fb)
	# Get the current lighting sets on the first frame and once per draw
	# pass thereafter, even when the first shard has yet to appear.
	var vsm: RID = Core.mod.vsm.bind(_program, 2)
	var gi: RID = Core.mod.gi.bind(_program, 3)
	for k in 5:
		if items[k].is_empty(): continue
		var m := _meshes[k]
		if not g.use(l, _program, fb, [m.set]): continue
		if vsm.is_valid(): g.rd.draw_list_bind_uniform_set(l, vsm, 2)
		if gi.is_valid(): g.rd.draw_list_bind_uniform_set(l, gi, 3)
		g.rd.draw_list_draw(l, false, items[k].size(), m.count)

## True while something the CPU or the coin shader moves is on its way.
func moving() -> bool:
	if Core.time.game < _coins_until: return true
	for m in _meshes:
		if m.moved == Core.time.frame: return true
	return false

func draw_motion(l: int, fb: RID) -> void:
	var g := Core.gpu
	if _motion.pipelines.is_empty(): g.pipeline_for(_motion, fb)
	for k in 5:
		if items[k].is_empty(): continue
		var m := _meshes[k]
		var on: bool = Core.time.game < _coins_until if k == 3 else m.moved == Core.time.frame
		if on and g.use(l, _motion, fb, [m.motion_set]): g.rd.draw_list_draw(l, false, items[k].size(), m.count)

# ---- meshes ------------------------------------------------------------------------------------------

static func _tri(out: PackedFloat32Array, a: Vector3, b: Vector3, c: Vector3, face: float, inside: Vector3) -> void:
	# counter-clockwise seen from outside, whatever order the caller had
	if (b - a).cross(c - a).dot((a + b + c) / 3.0 - inside) < 0.0:
		var t := b; b = c; c = t
	for p: Vector3 in [a, b, c]: out.append(p.x); out.append(p.y); out.append(p.z); out.append(face)

## An irregular crust plate of radius 1: a ragged outline, a bumpy top at about y = 0 and thick broken sides.
func _slab(seed_value: int, corners: int) -> PackedFloat32Array:
	var r := RandomNumberGenerator.new(); r.seed = seed_value
	var n := corners + 4
	var top: Array[Vector3] = []; var bottom: Array[Vector3] = []; var inner: Array[Vector3] = []
	for i in n:
		var a := (i + r.randf_range(-0.35, 0.35)) / n * TAU
		var d := r.randf_range(0.62, 1.2)
		top.append(Vector3(cos(a) * d, r.randf_range(-0.09, 0.03), sin(a) * d))
		inner.append(Vector3(cos(a) * d * r.randf_range(0.4, 0.65), r.randf_range(-0.01, 0.1), sin(a) * d * r.randf_range(0.4, 0.65)))
		bottom.append(Vector3(cos(a) * d * r.randf_range(0.55, 0.95), -THICK * r.randf_range(0.6, 1.45), sin(a) * d * r.randf_range(0.55, 0.95)))
	var out := PackedFloat32Array(); var mid := Vector3(0, -THICK * 0.5, 0)
	var crown := Vector3(r.randf_range(-0.2, 0.2), 0.08, r.randf_range(-0.2, 0.2))
	for i in n:
		var j := (i + 1) % n
		_tri(out, crown, inner[i], inner[j], 0.0, mid)
		_tri(out, inner[i], top[i], top[j], 0.0, mid)
		_tri(out, inner[i], top[j], inner[j], 0.0, mid)
		_tri(out, Vector3(0, -THICK * 1.1, 0), bottom[i], bottom[j], 1.0, mid)
		_tri(out, top[i], bottom[i], bottom[j], 1.0, mid)
		_tri(out, top[i], bottom[j], top[j], 1.0, mid)
	return out

func _coin() -> PackedFloat32Array:
	var out := PackedFloat32Array(); var mid := Vector3.ZERO
	for i in 10:
		var a := i / 10.0 * TAU; var b := (i + 1) / 10.0 * TAU
		var p := Vector3(cos(a), 0, sin(a)); var q := Vector3(cos(b), 0, sin(b)); var up := Vector3(0, 0.14, 0)
		_tri(out, up, p + up, q + up, 0.0, mid)
		_tri(out, -up, p - up, q - up, 1.0, mid)
		_tri(out, p + up, p - up, q - up, 1.0, mid)
		_tri(out, p + up, q - up, q + up, 1.0, mid)
	return out

func _shard() -> PackedFloat32Array:
	var out := PackedFloat32Array(); var mid := Vector3(0, 0.3, 0)
	var ring := [Vector3(0.2, 0.3, 0.03), Vector3(0.02, 0.36, 0.13), Vector3(-0.17, 0.28, -0.01), Vector3(0.0, 0.33, -0.11)]
	for i in 4:
		var j := (i + 1) % 4
		_tri(out, Vector3(0.03, 1.2, 0.0), ring[i], ring[j], 0.0, mid)
		_tri(out, Vector3(0.0, -0.35, 0.0), ring[i], ring[j], 1.0, mid)
	return out

# ---- what happens to them ----------------------------------------------------------------------------

## The highest a slab may tilt so that nothing in the lane stands above LOW.
static func _tilt_limit(pos: Vector3, size: float, wanted: float) -> float:
	if pos.z + size * 1.2 <= -LANE: return wanted
	return minf(wanted, asin(clampf((LOW - 0.04) / (size * 2.3), 0.0, 1.0)))

func _add(k: int, it: Dictionary) -> void:
	if items[k].size() >= CAP[k]: items[k].pop_front()
	items[k].append(it)
	_meshes[k].dirty = true

## Slabs of crust lifted at the rim of an impact of `radius`, hinged on their outer edge, the inner edge raised.
func plates(pos: Vector3, radius: float, count: int, heat := 0.0, lift := 1.0) -> void:
	var start := rng.randf() * TAU
	for i in count:
		var a := start + (i + rng.randf_range(-0.32, 0.32)) / count * TAU
		# raised slabs stand on the far side and at the ends, never between the fight and the camera
		var out := Vector3(cos(a), 0, -absf(sin(a)))
		var at := Vector3(pos.x, 0, pos.z) + out * radius * rng.randf_range(0.82, 1.12)
		var lane := at.z > -LANE
		var size := clampf(radius * rng.randf_range(0.14, 0.27), 0.09, 0.26 if lane else 0.55)
		at.z = minf(at.z, -BEHIND - size * rng.randf_range(0.4, 1.6))
		var tilt := _tilt_limit(at, size, rng.randf_range(0.1, 0.42) * lift)
		var k := rng.randi() % 3
		_add(k, { pos = at, out = out, yaw = atan2(-out.z, out.x) + rng.randf_range(-0.4, 0.4), size = size, tilt = 0.0, target = tilt, t = -rng.randf() * 0.06, heat = heat, seed = rng.randf() * 40.0,
			roll = rng.randf_range(-0.12, 0.12), hop = 0.0, vy = rng.randf_range(0.6, 1.5) * lift, moving = true })
		# and a fragment that broke off it
		var side := Vector3(-out.z, 0, out.x) * size * rng.randf_range(0.9, 1.5) * (1.0 if i % 2 else -1.0)
		var bit := at + side + out * rng.randf_range(-0.6, 0.9) * size
		var small := size * rng.randf_range(0.28, 0.45)
		bit.z = minf(bit.z, -BEHIND - small)
		var lean := _tilt_limit(bit, small, rng.randf_range(0.05, 0.4))
		_add(rng.randi() % 3, { pos = bit, out = out, yaw = rng.randf() * TAU, size = small, tilt = 0.0, target = lean, t = -rng.randf() * 0.1, heat = heat, seed = rng.randf() * 40.0,
			roll = rng.randf_range(-0.4, 0.4), hop = 0.0, vy = rng.randf_range(0.8, 2.2) * lift, moving = true })
	if heat > 0.0: _heat_until = time + 25.0

## Great slabs left standing on end behind the fight (never in the lane), an arc around pos.
func standing(pos: Vector3, count: int) -> void:
	for i in count:
		var a := PI + (i + rng.randf_range(-0.3, 0.3) + 0.5) / count * PI
		var at := Vector3(pos.x + cos(a) * rng.randf_range(2.2, 4.0), 0, minf(pos.z + sin(a) * 2.0, -LANE - 1.0) - rng.randf() * 1.2)
		var out := Vector3(cos(a), 0, sin(a) * 0.4).normalized()
		var size := rng.randf_range(0.42, 0.72)
		_add(rng.randi() % 3, { pos = at, out = out, yaw = atan2(-out.z, out.x) + rng.randf_range(-0.5, 0.5), size = size, tilt = 0.0, target = rng.randf_range(1.0, 1.4), t = -i * 0.05, heat = 0.0, seed = rng.randf() * 40.0,
			roll = rng.randf_range(-0.2, 0.2), hop = 0.0, vy = rng.randf_range(1.0, 2.0), moving = true })

## The ground changes here: what lies on it follows it down (the height copy arrives some frames later).
func settle(center: Vector2, radius: float) -> void:
	for k in 5:
		if k == 3: continue
		for it: Dictionary in items[k]:
			if Vector2(it.pos.x, it.pos.z).distance_to(center) < radius + it.size:
				it.settle = time + 1.6
				it.moving = true

## A new impact knocks what already lies there: it jumps, slides outwards and settles differently.
func knock(pos: Vector3, radius: float, strength: float) -> void:
	for k in 5:
		for it: Dictionary in items[k]:
			var d := Vector2(it.pos.x - pos.x, it.pos.z - pos.z)
			if d.length() > radius: continue
			var push := (1.0 - d.length() / radius) * strength
			if k == 3:
				var away := d.normalized() * push * rng.randf_range(0.2, 0.7)
				it.pos += Vector3(away.x, 0, away.y)
				it.hop = 0.0; it.vy = push * rng.randf_range(1.6, 3.4)
				_throw(it)
				continue
			var n := d.normalized() if d.length() > 0.02 else Vector2(1, 0)
			it.vy = maxf(it.get("vy", 0.0), push * rng.randf_range(1.6, 3.4))
			it.vx = Vector2(n.x, n.y) * push * rng.randf_range(0.5, 2.0)
			if k < 3 and it.target < 0.95: it.target = _tilt_limit(it.pos, it.size, rng.randf_range(0.05, 0.45))
			it.yaw += rng.randf_range(-0.6, 0.6) * push
			it.moving = true
			_meshes[k].dirty = true

## Coins raining down around pos and lying where they fall, thickest in the middle.
func coins(pos: Vector3, spread: float, count: int, height := 2.5) -> void:
	for i in count:
		var a := rng.randf() * TAU; var r := spread * pow(rng.randf(), 0.9)
		var at := Vector3(pos.x + cos(a) * r, 0, pos.z + sin(a) * r * 0.6)
		_queued.append({ pos = at, yaw = rng.randf() * TAU, size = rng.randf_range(0.048, 0.072), tilt = rng.randf_range(-0.45, 0.45), hop = height * rng.randf_range(0.3, 1.0),
			vy = -rng.randf() * 1.5, stack = maxf(0.0, 1.0 - r / spread) * rng.randf() * 0.08, heat = 0.0, moving = false })

## Puts a coin in the air now; the shader does the rest.
func _throw(it: Dictionary) -> void:
	it.t0 = Core.time.game
	it.erase("row")
	_coins_until = maxf(_coins_until, Core.time.game + 1.8)
	_meshes[3].dirty = true

## Jade shards stuck in the ground around pos.
func shards(pos: Vector3, radius: float, count: int) -> void:
	for i in count:
		var a := (i + rng.randf_range(-0.3, 0.3)) / count * TAU
		var out := Vector3(cos(a), 0, -absf(sin(a)))
		var at := Vector3(pos.x, 0, pos.z) + out * radius * rng.randf_range(0.8, 1.15)
		at.z = minf(at.z, -BEHIND - rng.randf() * 0.5)
		# in the lane only the tip shows
		var size := rng.randf_range(0.1, 0.19) if absf(at.z) < LANE else rng.randf_range(0.22, 0.42)
		_add(4, { pos = at, out = out, yaw = atan2(-out.z, out.x), size = size, tilt = rng.randf_range(0.1, 0.5), hop = rng.randf_range(1.0, 2.2), vy = -5.0, moving = true, heat = 0.0, seed = rng.randf() * 40.0 })

func reset() -> void:
	items = [[], [], [], [], []]
	_queued.clear(); _coins_until = 0.0
	rng.seed = 77
	_heat_until = 0.0; heat_scale = 0.0
	for m in _meshes: m.dirty = true

func restore(saved: Array) -> void:
	items = saved
	_queued.clear()
	for m in _meshes: m.dirty = true

func update(dt: float) -> void:
	time += dt
	# at most this many coins are placed in one frame
	for i in mini(_queued.size(), 70):
		var it: Dictionary = _queued.pop_back()
		_add(3, it)
		_throw(it)
	var slabs := false
	for k in 5:
		var m := _meshes[k]
		for it: Dictionary in items[k]:
			if not it.moving or dt <= 0.0: continue
			m.dirty = true
			it.t = it.get("t", 0.0) + dt
			if it.has("row"): it.before = it.row
			if it.t < 0.0: continue
			if it.hop > 0.0 or it.vy != 0.0:
				it.vy -= 9.81 * dt
				it.hop += it.vy * dt
				var v: Vector2 = it.get("vx", Vector2.ZERO)
				it.pos += Vector3(v.x, 0, v.y) * dt
				it.pos.z = minf(it.pos.z, -BEHIND)
				if it.hop <= 0.0:
					it.hop = 0.0
					it.vy = -it.vy * 0.28 if it.vy < -1.4 else 0.0
					it.vx = v * 0.4
				if k < 3 and absf(it.pos.z) < LANE: it.hop = minf(it.hop, 0.5)
			if k < 3: it.tilt = move_toward(it.tilt, it.target, dt * (2.0 + absf(it.target - it.tilt) * 9.0))
			if it.hop <= 0.0 and it.vy == 0.0 and time >= it.get("settle", 0.0) and (k >= 3 or is_equal_approx(it.tilt, it.target)):
				it.moving = false
				# once settled, a slab may only now be near the lane after sliding
				if k < 3: it.tilt = _tilt_limit(it.pos, it.size, it.tilt)
		if m.dirty:
			_upload(k)
			if k < 3: slabs = true
	# The instance stamps let VSM refresh just the old and new footprints of each
	# moving piece. Only actual changes to terrain invalidate the ground.
	heat_scale = clampf((_heat_until - time) / 20.0, 0.0, 1.0)
	if slabs: _slab_shadows()

func _upload(k: int) -> void:
	var m := _meshes[k]; m.dirty = false
	var list: Array = items[k]
	var rows := PackedFloat32Array()
	var was := PackedFloat32Array()
	var moved := false
	var look := PackedFloat32Array(); look.resize(maxi(1, list.size()) * 4)
	for i in list.size():
		var it: Dictionary = list[i]
		# only what moves is placed again: a drift of coins lying still costs a copy
		if it.moving or it.has("before") or not it.has("row"): it.row = _place(k, it)
		rows.append_array(it.row)
		var before: PackedFloat32Array = it.get("before", it.row)
		if it.has("before"): moved = true; it.erase("before")
		was.append_array(before)
		if k == 3: look[i * 4] = 1.0; look[i * 4 + 1] = it.t0; look[i * 4 + 2] = it.hop; look[i * 4 + 3] = it.vy
		else: look[i * 4] = 2.0 if k == 4 else 0.0; look[i * 4 + 1] = it.heat; look[i * 4 + 2] = it.seed; look[i * 4 + 3] = it.size
	if list.is_empty(): rows.resize(12); was.resize(12)
	if moved:
		m.moved = Core.time.frame
		Core.gpu.rd.buffer_update(m.was, 0, was.size() * 4, was.to_byte_array())
	Core.gpu.rd.buffer_update(m.rows, 0, rows.size() * 4, rows.to_byte_array())
	Core.gpu.rd.buffer_update(m.look, 0, look.size() * 4, look.to_byte_array())
	if k == 4:
		_casters[1].count = maxi(1, list.size())
		_casters[1].stamp += 1

func _place(k: int, it: Dictionary) -> PackedFloat32Array:
	var s: float = it.size
	var turn := Basis(Vector3.UP, it.yaw)
	var origin := Vector3(it.pos.x, Core.ground(it.pos.x, it.pos.z) + (0.0 if k == 3 else it.hop), it.pos.z)
	var basis: Basis
	if k < 3:
		# hinge at local +x (the outer edge): rotate about z through that edge, then turn outwards
		basis = turn * Basis(Vector3(0, 0, 1), -it.tilt) * Basis(Vector3(1, 0, 0), it.roll)
		# the hinge edge rests on the ground where the hinge is, bedded in a little: nothing hangs over a hole
		var hinge := Vector3(it.pos.x, 0, it.pos.z) + turn * Vector3(s * 0.85, 0, 0)
		var under := minf(Core.ground(hinge.x, hinge.z), origin.y - it.hop)
		origin = Vector3(hinge.x, under + it.hop - s * 0.07, hinge.z) - basis * Vector3(s * 0.85, 0, 0)
	elif k == 3:
		basis = turn * Basis(Vector3(1, 0, 0), it.tilt)
		origin.y += s * 0.14 + it.stack
	else:
		basis = turn * Basis(Vector3(0, 0, 1), -it.tilt)
	basis = basis * Basis.from_scale(Vector3.ONE * s)
	return PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, origin.x, basis.x.y, basis.y.y, basis.z.y, origin.y, basis.x.z, basis.y.z, basis.z.z, origin.z])

func set_visible(on: bool) -> void:
	for c in _casters: c.visible = on

func count() -> Dictionary:
	return { plates = items[0].size() + items[1].size() + items[2].size(), coins = items[3].size(), shards = items[4].size() }
