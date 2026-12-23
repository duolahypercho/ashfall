extends GameModule
## The two places the fight happens in, and what the fight does to them.
## Stage 0 is the volcanic caldera (sky, parallax-mapped cracked ground, ruins, rim mountains), stage 1 the Hollow.
## Everything of both is built at load. Switch `pom` swaps materials between two compiled variants, so "off" costs nothing.

const DIR := "res://world/arena/"
const Bake := preload("bake.gd")
const Layout := preload("layout.gd")
const Far := preload("far.gd")
const G := preload("geom.gd")
const Breakables := preload("breakables.gd")
const Hollow := preload("hollow.gd")
const Shatter := preload("shatter.gd")
const Reactions := preload("reactions.gd")

const SUN_DIR := Vector3(0.42, 0.36, -0.83)
const SUN_COLOR := Vector3(9.5, 6.3, 3.9)
const ROUND_BREAKS := 11      # normal moves break at most this many things in one round, further blows only crack
const PER_FRAME := 3          # things that react in one frame: a big blast spreads over a few, as a wave

var stage := 0
var triangles := {}
var cpu := { ms = 0.0, worst = 0.0, damage_ms = 0.0 }    # this module's own time per frame, for the tests
var breakables: Array = []         # one set per stage
var hollow := Hollow.new()
var shatter := Shatter.new()
var _bake := Bake.new()
var _roots: Array[Node3D] = []
var _ambients: Array[Vector3] = []
var _pom_mats: Array = []          # [flat, pom] pairs
const GOLD_DUST := Vector4(0.80, 0.62, 0.20, 0.8); const JADE_DUST := Vector4(0.10, 0.52, 0.36, 0.15)
var _dust_gold := 1.0
var _pom_nodes: Array = []         # [node, pair]
var _pom := -1
var _buffers: Array[RID] = []
var _set_a := Texture2DArrayRD.new()
var _set_b := Texture2DArrayRD.new()
var _static_casters: Array = [[], []]
var _static_proxies: Array = [[], []]
var _sky_passes: Array = [[], []]
var _hollow_sky: Gpu.Program
var _lights: Array = []
var _switch := -1                  # step of a change of stage under way
var _reactions: Reactions
var _queue: Array = []             # [set, thing, strength, from, dir, power, order, ultimate]
var round_breaks := 0
var _time := 0.0
var _warm := 3
var _mark_bound := RID()
var _slabs: MultiMeshInstance3D
var _slab_caster := {}
var _slab_rows: RID
var _rise: Array = []              # [slot, position, yaw, height, t]
var _raised := false

func _exit_tree() -> void:
	_set_a.texture_rd_rid = RID()
	_set_b.texture_rd_rid = RID()

func setup() -> void:
	var t0 := Time.get_ticks_msec()
	# the sky bakes read the sun direction from the frame uniforms
	Core.sun.dir = SUN_DIR.normalized(); Core.sun.color = SUN_COLOR; Core.exposure = 1.0
	Core.upload()
	await _bake.bake_materials(self)
	_set_a.texture_rd_rid = _bake.set_a
	_set_b.texture_rd_rid = _bake.set_b
	_ambients.append(await _bake.bake_sunset(self))
	Core.sun.dir = Hollow.SUN_DIR.normalized(); Core.upload()
	_ambients.append(await _bake.bake_hollow(self) + Vector3(0.035, 0.018, 0.03))
	Core.sun.dir = SUN_DIR.normalized(); Core.upload()
	_bake.use_sky(0)
	Core.sky_ambient = _ambients[0]
	var t1 := Time.get_ticks_msec()
	for i in 2:
		var r := Node3D.new(); r.name = "Stage%d" % i; Core.world.add_child(r); _roots.append(r)
	_passes()
	_ground()
	var layout := Layout.new()
	var meshes := layout.build()
	_add_near(layout)
	var ruins := _take_breakables(meshes)
	var mats := _materials()
	_props(meshes, mats.static_pair)
	var far := _material(DIR + "far.gdshader", { soil_rock = Palette.SOIL.rock, soil_rockdark = Palette.SOIL.rock_dark })
	triangles.far = Far.build(far, _roots[0])
	_standing_slabs(meshes, mats.static_pair)

	hollow.root = _roots[1]
	hollow.build(meshes, mats.local_pair[0])
	_hollow_casters()
	var pick := func(name: String) -> ShaderMaterial: return mats.crystal if name.begins_with("crystal") else mats.local_pair[1]
	for i in 2:
		var b := Breakables.new()
		b.ground = (func(x: float, z: float) -> float: return Core.ground(x, z)) if i == 0 else Hollow.floor_at
		b.build(meshes, ruins if i == 0 else hollow.list, _roots[i], pick)
		breakables.append(b)
	for i in 2:
		for c in _roots[i].get_children():
			if c is MultiMeshInstance3D and c.material_override == mats.local_pair[1]: _pom_nodes.append([c, mats.local_pair])
	_static_proxies[1] = hollow.proxies
	_break_hollow_lanterns()
	shatter.setup()
	shatter.switch_stage = set_stage
	_activate(0)
	_apply_pom()
	print("arena: bake %d ms, build %d ms, triangles %s, breakables %d + %d" % [t1 - t0, Time.get_ticks_msec() - t1, triangles, breakables[0].things.size(), breakables[1].things.size()])

func ready_late() -> void: _reactions = Reactions.new(self)

# ---- what others call ------------------------------------------------------------------------------

## A blow at pos: everything breakable within radius takes it, strongest close by. power 0..1 as in the `hit` event.
func damage(pos: Vector3, radius: float, power: float, dir := Vector3.ZERO, ultimate_blow := false) -> void:
	var set_: Breakables = breakables[stage]
	for t: Breakables.Thing in set_.things:
		var d := set_.distance(t, pos)
		if d >= radius: continue
		var from := pos - dir.normalized() * 0.8 if dir.length_squared() > 1e-4 else pos
		_queue.append([set_, t, power * (1.0 - 0.65 * d / radius), from, dir, power, d, ultimate_blow])

## The same along a segment (beams): each thing once per `done`.
func damage_line(a: Vector3, b: Vector3, radius: float, power: float, dir: Vector3, done: Dictionary) -> void:
	var set_: Breakables = breakables[stage]
	for t: Breakables.Thing in set_.things:
		if done.has(t): continue
		var mid := (t.lo + t.hi) / 2.0
		var near := Geometry3D.get_closest_point_to_segment(mid, a, b)
		var d := set_.distance(t, near)
		if d >= radius: continue
		done[t] = true
		_queue.append([set_, t, power * (1.0 - 0.5 * d / radius), near, dir, power, a.distance_to(near) * 0.2, false])

func burn_torii() -> void:
	for t: Breakables.Thing in breakables[stage].things:
		if t.kind != "torii": continue
		breakables[stage].ignite(t)
		if t.level == 0: breakables[stage].hurt(t, 0.3, (t.lo + t.hi) / 2.0, Vector3.FORWARD, 0.4)

## The lasting change an ultimate leaves on the ruins (the ground's share is the dirt module's).
func ultimate(id: String, at: Vector3) -> void:
	damage(at, 14.0, 0.95, Vector3.UP if id == "seiran" else Vector3.ZERO, true)
	# the shock reaches the far torii too: it burns, then loses one end of the lintel, then the rest
	for t: Breakables.Thing in breakables[stage].things:
		if t.kind == "torii": breakables[stage].hurt(t, 0.7, (t.lo + t.hi) / 2.0 + Vector3(at.x * 0.3, -2.0, 8.0), Vector3(-0.3 * signf(at.x), 0.0, -1.0), 0.7)
	match id:
		"raiken": burn_torii()
		"enma", "hitman":
			for t: Breakables.Thing in breakables[stage].things:
				if breakables[stage].distance(t, at) < 9.0 and t.kind != "crystal": breakables[stage].ignite(t, 0.7)
		"gozan": _raise_slabs(at)

func set_stage(i: int) -> void:
	i = clampi(i, 0, 1)
	if i == stage and _switch < 0: return
	stage = i
	_queue.clear()
	_switch = 0
	Core.events.emit("stage:switch", { stage = i })

## True while a change of stage is being applied (three frames): proxies, lights and casters are not complete yet.
func changing() -> bool: return _switch >= 0

## True while the breaking glass of a change still shows the old picture.
func picture_covered() -> bool: return shatter.covering()

## Keep the snapshot resolution until the last pieces of glass fall away.
func holding_snapshot() -> bool: return shatter.active

## The GI proxies a stage would show right now, whether or not it is the one on screen.
func stage_proxies(i: int) -> Array:
	var list: Array = _static_proxies[i].duplicate()
	for t: Breakables.Thing in breakables[i].things:
		if not t.rubble.is_empty(): list.append(t.rubble)
		if not t.removed: list.append_array(t.proxies)
	return list

## The fixed glow lights of a stage, as Core.lights.add() takes them (lantern lights come and go and are not listed).
func stage_lights(i: int) -> Array: return hollow.lights if i == 1 else []

## Puts a stage's sun, ambient light, sky and picture in place without changing the stage: for baking at load. Call again
## with the current stage to put it back.
func light_stage(i: int) -> void: _light_and_sky(i)

func begin_break(pos: Vector3, dur: float, from: int, to: int) -> void: shatter.start(pos, dur, from, to)

func enter_stage(i: int) -> void:
	shatter.enter()
	set_stage(i)

func reset() -> void:
	_queue.clear(); _rise.clear(); round_breaks = 0
	for b: Breakables in breakables:
		b.reset()
	_break_hollow_lanterns()
	for i in _slabs.multimesh.instance_count: _put_slab(i, Breakables.NONE)
	_raised = false
	shatter.stop()
	stage = 0
	_activate(0)

func update(dt: float, real_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_time += dt
	if int(Core.toggles.pom) != _pom: _apply_pom()
	_marks()
	if _warm > 0 and Core.fb.has("color"):
		_warm -= 1
		if _warm == 0:
			shatter.warm()
			# The second sky would otherwise compile under the breaking glass.
			Core.gpu.pipeline_for(_hollow_sky, Core.fb.color)
	if _switch >= 0: _step_switch()
	if _reactions != null: _reactions.update(dt)
	var set_: Breakables = breakables[stage]
	if not _queue.is_empty():
		_queue.sort_custom(func(a, b): return a[6] < b[6])
		var n := 0
		while n < PER_FRAME and not _queue.is_empty():
			var q: Array = _queue.pop_front()
			var t: Breakables.Thing = q[1]
			var strength: float = q[2]
			if not q[7] and round_breaks >= ROUND_BREAKS and t.level < 2: strength = minf(strength, Breakables._thresholds(t.kind)[1] - 0.02 - t.damage)
			var was := t.level
			if q[0].hurt(t, strength, q[3], q[4], q[5]):
				n += 1
				if was < 2 and t.level >= 2 and not q[7]: round_breaks += 1
	set_.step(dt)
	if stage == 1:
		hollow.update(_time)
		set_.hover(_time)
	_rising(dt)
	shatter.update(dt)      # in step with the rules, which slow time down for the break
	cpu.ms = (Time.get_ticks_usec() - t0) / 1000.0
	cpu.worst = maxf(cpu.worst, cpu.ms)

# ---- stages ----------------------------------------------------------------------------------------

func _light_and_sky(i: int) -> void:
	Core.sun.dir = (SUN_DIR if i == 0 else Hollow.SUN_DIR).normalized()
	Core.sun.color = SUN_COLOR if i == 0 else Hollow.SUN_COLOR
	Core.sky_ambient = _ambients[i]
	_bake.use_sky(i)
	for k in 2:
		_roots[k].visible = k == i
		for p in _sky_passes[k]: p.enabled = k == i

func _casters(i: int) -> void:
	for k in 2:
		for c: Dictionary in _static_casters[k]: c.visible = k == i
		breakables[k].set_active(k == i)
	_slab_caster.visible = i == 0 and _raised

func _proxies(i: int) -> void:
	for p in _static_proxies[1 - i]: Core.proxies.remove(p)
	breakables[1 - i].drop_extras()
	for l in _lights: l.remove()
	_lights.clear()
	for p in _static_proxies[i]:
		if not Core.proxies.list.has(p): Core.proxies.add(p)
	breakables[i].restore_extras()
	breakables[i].light_up()
	if i == 1:
		for o: Dictionary in hollow.lights: _lights.append(Core.lights.add(o))

## All at once (load and reset).
func _activate(i: int) -> void:
	_switch = -1
	_light_and_sky(i); _casters(i); _proxies(i)

## Spread over three frames, under the white of the change.
func _step_switch() -> void:
	match _switch:
		0: _light_and_sky(stage)
		1: _casters(stage)
		2:
			_proxies(stage)
			Core.events.emit("camera:cut", {})
	_switch = _switch + 1 if _switch < 2 else -1

# ---- load ------------------------------------------------------------------------------------------

func _material(path: String, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load(path)
	for k: String in params: m.set_shader_parameter(k, params[k])
	return m

func _pair(name: String, params: Dictionary) -> Array:
	var p := [_material(DIR + name + ".gdshader", params), _material(DIR + name + "_pom.gdshader", params)]
	_pom_mats.append(p)
	return p

func _apply_pom() -> void:
	_pom = int(Core.toggles.pom)
	for e: Array in _pom_nodes: e[0].material_override = e[1][_pom]

func _materials() -> Dictionary:
	var params := { set_a = _set_a, set_b = _set_b, soil_rock = Palette.SOIL.rock, soil_rockdark = Palette.SOIL.rock_dark, soil_dust = Palette.SOIL.dust, soil_damp = Palette.SOIL.damp }
	return { static_pair = _pair("props", params), local_pair = _pair("props_break", params), crystal = _material(DIR + "crystal.gdshader", {}) }

# the marks texture belongs to the dirt module, which is set up after this one
func _marks() -> void:
	if Core.mod.has("dirt") and "gold" in Core.mod.dirt:       # a lab stub has none
		var gold: float = Core.mod.dirt.gold
		if gold != _dust_gold:
			_dust_gold = gold
			var dust: Vector4 = GOLD_DUST if gold > 0.5 else JADE_DUST
			for p: Array in _pom_mats:
				for m: ShaderMaterial in p: m.set_shader_parameter("mark_dust", dust)
	if not Core.tex.has("mark") or Core.tex.mark == _mark_bound: return
	_mark_bound = Core.tex.mark
	for p: Array in _pom_mats:
		for m: ShaderMaterial in p: m.set_shader_parameter("mark_map", Core.shared("mark"))

func _passes() -> void:
	var g := Core.gpu
	var sky := g.render(DIR + "sky_draw.wgsl", "vs", "fs", { depth = "test" })
	var sky_set := g.bind(sky, 1, [_bake.sky_hi, _bake.sky_noise])
	_sky_passes[0].append(Core.add_pass("backdrop", "arena.sky", func(l: int, fb: RID): g.draw(l, sky, fb, [sky_set]), 0))
	var smoke := g.render(DIR + "smoke.wgsl", "vs", "fs", { depth = "test", blend = "premul", topology = "strip" })
	var smoke_set := g.bind(smoke, 1, [Core.tex.sky])
	_sky_passes[0].append(Core.add_pass("backdrop", "arena.smoke", func(l: int, fb: RID): g.draw(l, smoke, fb, [smoke_set], 4), 20))
	_hollow_sky = g.render(DIR + "hollow_draw.wgsl", "vs", "fs", { depth = "test" })
	var deep_set := g.bind(_hollow_sky, 1, [_bake.hollow_hi])
	_sky_passes[1].append(Core.add_pass("backdrop", "arena.hollow", func(l: int, fb: RID): g.draw(l, _hollow_sky, fb, [deep_set]), 0))

# ---- ground ----------------------------------------------------------------------------------------
# One static grid of rows. The fight lane has 4.5 cm cells, where the dirt digs; other rows are coarser and neighbouring rows
# with different spacing are zipped together, so there are no cracks. Split into chunks so off-screen ground costs nothing.
# The Hollow's floor draws the same meshes (those under the slab) with its own material.

# [z end, row spacing, column spacing in the middle]
const BANDS := [[-135.0, 0.0, 0.0], [-60.0, 4.0, 0.5], [-40.0, 1.4, 0.4], [-24.0, 0.5, 0.25], [-16.0, 0.2, 0.18], [-4.0, 0.11, 0.09], [6.0, 0.045, 0.045], [12.0, 0.11, 0.09], [24.0, 0.2, 0.18], [60.0, 1.2, 0.4]]
const X_CUTS := [-135.0, -60.0, -40.0, -24.0, -14.0, -7.0, 0.0, 7.0, 14.0, 24.0, 40.0, 60.0, 135.0]

## Columns of one row between two cuts, both ends included.
static func _columns(a: float, b: float, core: float) -> PackedFloat32Array:
	var m := minf(absf(a), absf(b))
	var step := core if m < 14.0 else maxf(core, 0.2 if m < 24.0 else (0.6 if m < 40.0 else (1.6 if m < 60.0 else 4.0)))
	var n := maxi(1, ceili((b - a) / step - 0.01))
	var out := PackedFloat32Array(); out.resize(n + 1)
	for i in n + 1: out[i] = lerpf(a, b, i / float(n))
	return out

func _ground() -> void:
	var params := { set_a = _set_a, set_b = _set_b, soil_dry = Palette.SOIL.dry, soil_light = Palette.SOIL.dry_light, soil_damp = Palette.SOIL.damp, soil_dust = Palette.SOIL.dust, soil_rockdark = Palette.SOIL.rock_dark }
	var pairs := [_pair("ground", params), _pair("ground_hollow", params)]
	var rows: Array[Vector2] = [Vector2(BANDS[0][0], BANDS[1][2])]       # (z, column spacing)
	for k in range(1, BANDS.size()):
		var z0: float = BANDS[k - 1][0]; var z1: float = BANDS[k][0]
		var n := maxi(1, ceili((z1 - z0) / BANDS[k][1] - 0.01))
		for i in range(1, n + 1): rows.append(Vector2(lerpf(z0, z1, i / float(n)), BANDS[k][2]))
	var tris := 0
	const CH := 40
	for first in range(0, rows.size() - 1, CH):
		var last := mini(first + CH, rows.size() - 1)
		for cut in X_CUTS.size() - 1:
			var p := PackedVector3Array(); var idx := PackedInt32Array()
			var prev := PackedFloat32Array(); var prev_base := 0
			for r in range(first, last + 1):
				var xs := _columns(X_CUTS[cut], X_CUTS[cut + 1], rows[r].y)
				var base := p.size()
				for x in xs: p.append(Vector3(x, 0.0, rows[r].x))
				if not prev.is_empty():
					var i := 0; var j := 0; var ni := prev.size() - 1; var nj := xs.size() - 1
					while i < ni or j < nj:
						if j == nj or (i < ni and prev[i + 1] <= xs[j + 1] + 1e-4):
							idx.append(prev_base + i); idx.append(prev_base + i + 1); idx.append(base + j); i += 1
						else:
							idx.append(prev_base + i); idx.append(base + j + 1); idx.append(base + j); j += 1
				prev = xs; prev_base = base
			var arr := []; arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = p; arr[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.custom_aabb = AABB(Vector3(X_CUTS[cut], -3.0, rows[first].x), Vector3(X_CUTS[cut + 1] - X_CUTS[cut], 12.0, rows[last].x - rows[first].x))
			var under_slab: bool = X_CUTS[cut + 1] > -22.0 and X_CUTS[cut] < 22.0 and rows[last].x > -16.0 and rows[first].x < 13.0
			for s in (2 if under_slab else 1):
				var mi := MeshInstance3D.new(); mi.mesh = mesh
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				_roots[s].add_child(mi)
				_pom_nodes.append([mi, pairs[s]])
			tris += idx.size() / 3
	triangles.ground = tris

# ---- rocks and ruins -------------------------------------------------------------------------------

# Things within reach of a normal fight: just behind the lane and at its two ends, low in the middle so nobody is hidden.
func _add_near(layout: Layout) -> void:
	var put := func(name: String, x: float, z: float, y: float, o := {}) -> void:
		var d := { layer = 3, ground = Terrain.base_height(x, z) }
		d.merge(o, true)
		layout._put(name, x, y, z, d)
	put.call("lantern", -8.3, -3.1, -0.06, { rot = Vector3(0, 0.35, 0), s = 0.92 })
	put.call("lantern", 8.6, -3.4, -0.06, { rot = Vector3(0, -0.3, 0), s = 0.9 })
	put.call("lantern", -14.7, 1.7, -0.06, { rot = Vector3(0, 0.6, 0) })
	put.call("lantern", 14.9, 2.1, -0.06, { rot = Vector3(0, -0.7, 0) })
	put.call("monolith0", -13.7, -4.3, -0.35, { rot = Vector3(0, 0.7, 0.04), s = 0.78, layer = 2 })
	put.call("monolith1", 13.9, -4.9, -0.35, { rot = Vector3(0, -0.6, -0.05), s = 0.82, layer = 2 })
	put.call("pillar", -11.8, -4.0, -0.2, { rot = Vector3(0, 1.2, 0.03), s = 0.82 })
	put.call("drum", 11.3, -3.7, 0.0, { rot = Vector3(0, 0.8, 0), s = 0.9 })
	put.call("drum", 15.4, 0.4, 0.0, { rot = Vector3(0, 2.1, 0), s = 0.8 })
	for c: Array in [[-6.9, -4.6, 0.2], [6.9, -5.0, -0.25], [-15.6, -0.6, 1.3], [-10.0, -5.8, 0.1]]:
		var x: float = c[0]; var z: float = c[1]; var yaw: float = c[2]
		put.call("block0", x, z, 0.2, { rot = Vector3(0, yaw, 0.02) })
		put.call("block1", x + 1.15 * cos(yaw), z - 1.15 * sin(yaw), 0.2, { rot = Vector3(0.02, yaw + 0.08, 0) })
		put.call("block2", x + 0.55 * cos(yaw), z - 0.55 * sin(yaw), 0.72, { rot = Vector3(0, yaw - 0.1, 0.03) })
	put.call("rock1", -10.4, -2.6, 0.18, { s = 0.62, layer = 2, rot = Vector3(0.1, 1.0, 0) })
	put.call("rock2", 10.3, -2.4, 0.15, { s = 0.52, layer = 2, rot = Vector3(0, 2.3, 0.1) })
	put.call("rock3", 15.9, -2.4, 0.3, { s = Vector3(0.95, 0.85, 0.8), layer = 2 })
	put.call("rock0", -16.6, 2.9, 0.25, { s = 0.8, layer = 2, rot = Vector3(0, 0.4, 0) })

# pulls the instances that can break out of the static layout
func _take_breakables(meshes: Dictionary) -> Array:
	var out := []
	for name: String in meshes:
		var kind := Breakables.kind_of(name)
		if not name.begins_with("lantern") and not name.begins_with("block") and name not in ["pillar", "drum", "torii"] and not name.begins_with("monolith") and not name.begins_with("rock"): continue
		var keep := []
		for inst: Dictionary in meshes[name].instances:
			var o: Vector3 = inst.xform.origin
			var yes := absf(o.x) < 24.0 and o.z > -20.0 and o.z < 10.0
			if kind == "torii": yes = true
			elif kind == "rock": yes = absf(o.x) < 19.0 and o.z > -12.0 and o.z < 9.0 and meshes[name].radius * _max_scale(inst.xform.basis) > 0.45
			if yes: out.append({ name = name, inst = inst })
			else: keep.append(inst)
		meshes[name].instances = keep
	return out

func _props(meshes: Dictionary, pair: Array) -> void:
	var eye := Vector3(0, 1.6, 9)
	var proxies: Array[Dictionary] = []
	var tris := 0
	# level of detail per instance, chosen once by its size seen from the usual camera (the camera stays near the lane)
	var groups := []
	for name: String in meshes:
		var split := [[], [], []]
		var full: Dictionary = meshes[name]
		for inst: Dictionary in full.instances:
			var size: float = full.radius * _max_scale(inst.xform.basis) / eye.distance_to(inst.xform.origin)
			var lod := 0 if size > 0.085 else (1 if size > 0.028 else 2)
			split[mini(lod, full.lods.size())].append(inst)
		for lod in 3:
			if split[lod].is_empty(): continue
			var mesh: Dictionary = full if lod == 0 else full.lods[lod - 1]
			groups.append([name, lod, { mesh = mesh.mesh, radius = mesh.radius, instances = split[lod], proxy = full.proxy }])
	for g: Array in groups:
		var name: String = g[0]
		var d: Dictionary = g[2]
		var list: Array = d.instances
		var n := list.size()
		list.sort_custom(func(a, b): return eye.distance_squared_to(a.xform.origin) < eye.distance_squared_to(b.xform.origin))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true
		mm.mesh = d.mesh; mm.instance_count = n
		var rows := PackedFloat32Array()
		var center := Vector3.ZERO
		for i in n:
			var inst: Dictionary = list[i]
			var x: Transform3D = inst.xform
			var r: float = d.radius * _max_scale(x.basis)
			mm.set_instance_transform(i, x)
			# the last value is the object size, which scales the damp foot so pebbles are not swallowed by it
			mm.set_instance_color(i, Color(inst.tint.x, inst.tint.y, inst.tint.z, r))
			mm.set_instance_custom_data(i, Color(inst.layer, inst.paint, inst.ground, inst.seed))
			var b := x.basis; var o := x.origin
			rows.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
			center += o
		center /= n
		var radius := 0.0
		for i in n: radius = maxf(radius, center.distance_to(list[i].xform.origin) + d.radius * _max_scale(list[i].xform.basis))
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.name = "%s_%d" % [name, g[1]]
		_roots[0].add_child(mi)
		_pom_nodes.append([mi, pair])
		var buf := Core.gpu.buffer("arena rows " + name, rows)
		_buffers.append(buf)
		_static_casters[0].append(Core.casters.add({ name = "arena." + name, mesh = d.mesh, surface = 0, xform = Transform3D.IDENTITY, instances = buf, count = n, instance_radius = d.radius,
			center = center, radius = radius, dynamic = false, visible = true }))
		tris += d.mesh.surface_get_array_index_len(0) / 3 * n

		# GI only needs the masses that bounce light into the fight: large and reasonably near
		for inst: Dictionary in list:
			var x: Transform3D = inst.xform
			var r: float = d.radius * _max_scale(x.basis)
			if r < 0.45 or x.origin.length() > 48.0: continue
			var albedo: Vector3 = Vector3(0.2, 0.075, 0.05) if inst.paint > 0.5 else Palette.SOIL.rock * inst.tint * (0.9 if inst.layer == 3 else 0.8)
			for pr: Array in d.proxy:
				var half: Vector3 = pr[2]
				proxies.append({ shape = pr[0], xform = x * Transform3D(Basis.from_scale(half), pr[1]), albedo = albedo, emissive = Vector3.ZERO, key = x.origin.length() - r * 4.0 })
	# most important first, in case the tracer keeps only so many
	proxies.sort_custom(func(a, b): return a.key < b.key)
	for p in proxies:
		p.erase("key")
		_static_proxies[0].append(p)
	triangles.props = tris

static func _max_scale(b: Basis) -> float:
	var s := b.get_scale().abs()
	return maxf(s.x, maxf(s.y, s.z))

# the hollow's basalt columns cast long moon shadows toward the lane
func _hollow_casters() -> void:
	for node in _roots[1].get_children():
		if not node is MultiMeshInstance3D or not node.material_override.shader.resource_path.ends_with("basalt.gdshader"): continue
		var mm: MultiMesh = node.multimesh
		var rows := PackedFloat32Array(); var center := Vector3.ZERO
		for i in mm.instance_count:
			var x := mm.get_instance_transform(i); var b := x.basis; var o := x.origin
			rows.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
			center += o / mm.instance_count
		var buf := Core.gpu.buffer("arena hollow rows", rows)
		_buffers.append(buf)
		_static_casters[1].append(Core.casters.add({ name = "arena.hollow", mesh = mm.mesh, surface = 0, xform = Transform3D.IDENTITY, instances = buf, count = mm.instance_count,
			instance_radius = 1.2, center = center, radius = 30.0, dynamic = false, visible = false }))

# ---- gozan's slabs ---------------------------------------------------------------------------------

func _standing_slabs(meshes: Dictionary, pair: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true
	mm.mesh = meshes.slab.mesh; mm.instance_count = 6
	mm.custom_aabb = AABB(Vector3(-30, -5, -15), Vector3(60, 15, 30))
	_slabs = MultiMeshInstance3D.new(); _slabs.multimesh = mm
	_slabs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _slabs.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_roots[0].add_child(_slabs)
	_pom_nodes.append([_slabs, pair])
	var rows := PackedFloat32Array(); rows.resize(72)
	_slab_rows = Core.gpu.buffer("arena slab rows", rows)
	_slab_caster = Core.casters.add({ name = "arena.slabs", mesh = meshes.slab.mesh, surface = 0, xform = Transform3D.IDENTITY, instances = _slab_rows, count = 6, instance_radius = 1.6, stamp = 0,
		center = Vector3.ZERO, radius = 20.0, dynamic = false, visible = false })
	for i in 6:
		mm.set_instance_color(i, Color(1, 1, 1, 1.2)); mm.set_instance_custom_data(i, Color(2, 0, 0, 0.13 * i))
		mm.set_instance_transform(i, Breakables.NONE)

func _put_slab(i: int, x: Transform3D) -> void:
	_slabs.multimesh.set_instance_transform(i, x)
	var b := x.basis; var o := x.origin
	Core.gpu.write(_slab_rows, PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]), i * 48)
	_slab_caster.stamp += 1

# standing stone slabs heave up out of the ground on both sides of the lane and stay
func _raise_slabs(at: Vector3) -> void:
	if stage != 0: return
	_rise.clear()
	var places := [[-2.6, -2.2, 0.3], [2.4, -2.5, -0.4], [0.2, -3.4, 0.05], [-4.4, -3.0, 0.6], [4.6, -2.0, -0.7], [1.4, 2.6, 0.9]]
	for i in places.size():
		var p: Array = places[i]
		var pos := Vector3(clampf(at.x + p[0], -15.0, 15.0), 0, p[1])
		pos.y = Core.ground(pos.x, pos.z)
		_rise.append([i, pos, p[2], 0.55 if p[1] > 0.0 else 1.0 + 0.25 * (i % 3), -0.07 * i])
	_slab_caster.visible = true
	_raised = true

func _rising(dt: float) -> void:
	if _rise.is_empty(): return
	var done := true
	for r: Array in _rise:
		if r[4] >= 1.0: continue
		done = false
		r[4] = minf(1.0, r[4] + dt / 0.35)
		var u: float = clampf(r[4], 0.0, 1.0)
		var up := 1.0 - (1.0 - u) * (1.0 - u)
		var h: float = r[3]
		var b := Basis.from_euler(Vector3(0.12 * sin(r[0] * 2.3), r[2], PI / 2.0 + 0.1 * cos(r[0] * 1.7))) * Basis.from_scale(Vector3(h / 1.1, 1.0, 0.8))
		_put_slab(r[0], Transform3D(b, r[1] + Vector3(0, lerpf(-h - 0.3, h * 0.42, up), 0)) if r[4] > 0.0 else Breakables.NONE)
	if done: _rise.clear()

# the two lanterns of the Hollow stand broken from the start: roof tipped, flame out
func _break_hollow_lanterns() -> void:
	var set_: Breakables = breakables[1]
	for t: Breakables.Thing in set_.things:
		if t.inst.get("broken", false): set_.hurt(t, 0.3, t.xf.origin, Vector3.RIGHT, 0.0)
