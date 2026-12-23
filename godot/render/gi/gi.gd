extends GameModule
## Global illumination: DDGI probes (world space) plus visibility-bitmask SSGI/AO (half resolution screen space).
## Port of src/render/gi. Toggles: gi (probes; off = sky/ground hemisphere), ssgi (screen space bounce and occlusion).
## There is one probe set per arena, both baked and converged at load, so a change of stage is a swap of bind groups.

const Probes := preload("probes.gd")
const Screen := preload("screen.gd")
const PARAM_BYTES := (16 + 32 + 32 + 4 + 16) * 4
## ground albedo per arena, dry and freshly dug (the sunset's soil, the hollow's black glass)
const SOIL := [[Palette.SOIL.dry, Palette.SOIL.damp], [Vector3(0.035, 0.029, 0.038), Vector3(0.02, 0.017, 0.022)]]
const CONVERGE := 128          # probe updates at load, per arena
const FOREIGN_FRAMES := 4      # after a change of stage the last picture still shows the other arena
# (and while the arena's glass-break overlay is up it shows pieces of the old picture, which must not come back as bounce light)

## cpu_ms: this module's time in its GI pass this frame, rebake_ms: the part spent on a rebake
var stats := {}
## Test hooks: furnace = white furnace energy test, force_hysteresis >= 0 overrides the probe hysteresis.
var state := { furnace = false, force_hysteresis = -1.0 }
var probes: RefCounted         # the set of the arena being shown
var sets: Array = []
var screen: RefCounted
var _shared: RefCounted
var _cur := 0
var _params: RID
var _use: RID
var _data := PackedByteArray()
var _use_sets := {}
var _consumer := ""
var _watch_power := 0.0
var _watch_pos := Vector3.ZERO
var _reaction := 0.0
var _frames := 0
var _foreign := 0
var _recalm := false           # take the next light state as it is, without reacting to it
var _was_probes := false
var _was_screen := false

func setup() -> void:
	var g := Core.gpu
	g.chunk("gi_grid", Probes.grid_chunk())
	_consumer = FileAccess.get_file_as_string("res://render/gi/wgsl/consumer.wgsl")
	_data.resize(PARAM_BYTES)
	_params = g.buffer("gi.params", PARAM_BYTES, "uniform")
	_use = g.buffer("gi.use", 64, "uniform")
	_shared = Probes.Shared.new()
	sets = [Probes.new(_shared, _params)]
	probes = sets[0]
	screen = Screen.new(_params)
	screen.probes = probes
	Core.on_resize(_on_resize)
	Core.add_pass("gi", "gi.probes", _probe_pass)
	Core.add_pass("screen", "gi.screen", _screen_pass)

# The arenas exist now: bake and converge a probe field for each, so no volume or texture is ever made during a fight.
func ready_late() -> void:
	var arena: Node = Core.mod.get("arena")
	Core.lights.update(0.0, 0.0)
	Core.capsules.update(0.0)
	if arena != null and arena.has_method("stage_proxies"):
		sets.append(Probes.new(_shared, _params))
		var shown := Core.lights.list
		var glow: Array[Registries.Light] = []
		Core.lights.list = glow
		for o: Dictionary in arena.stage_lights(1): Core.lights.add(o)
		Core.lights.update(0.0, 0.0)
		arena.light_stage(1)
		await _converge(1, arena.stage_proxies(1))
		sets[1].version = -1          # compare with the real list on the first visit
		arena.light_stage(0)
		Core.lights.list = shown
		Core.lights.update(0.0, 0.0)
	await _converge(0, Core.proxies.list)

func _converge(i: int, list: Array) -> void:
	var set_: RefCounted = sets[i]
	Core.upload()
	set_.rebake(list, Core.proxies.version, true)
	for k in CONVERGE:
		_write_params(set_, i, 64, 0.965, true, false, false)
		set_.update(64)
		# a few per frame: one huge submission can outlast the driver's fence on a loaded machine
		if k % 8 == 7: await RenderingServer.frame_post_draw

func _on_resize(w: int, h: int) -> void:
	for s in _use_sets.values():
		if s.is_valid() and Core.gpu.rd.uniform_set_is_valid(s): Core.gpu.free_rid(s)
	_use_sets.clear()
	screen.resize(w, h)
	_was_screen = false

func wgsl(group: int) -> String: return _consumer.replace("GI_GROUP", str(group))

func bind(p: Gpu.Program, group: int) -> RID:
	var c: int = screen.current()
	var key := "%d:%d:%d:%d" % [p.shader.get_id(), group, c, _cur]
	if not _use_sets.has(key):
		# every variant at once, so a change of stage creates nothing
		for k in sets.size():
			for parity in 2:
				_use_sets["%d:%d:%d:%d" % [p.shader.get_id(), group, parity, k]] = Core.gpu.bind(p, group, [_use, screen.out, screen.geom[parity], sets[k].sh[0], sets[k].sh[1], sets[k].sh[2]])
	return _use_sets[key]

# ---- reaction to sudden light changes: flashes here last 100 ms, far shorter than the calm hysteresis ----

func _react() -> void:
	var power := 0.0
	var pos := Vector3.ZERO
	var L := Core.lights.data
	for i in Core.lights.count:
		var o := i * 12
		if L[o + 11] == 1.0: continue
		var p := (L[o + 8] * 0.21 + L[o + 9] * 0.72 + L[o + 10] * 0.07) * minf(L[o + 3], 14.0) / 8.0
		power += p
		pos += Vector3(L[o] + L[o + 4], L[o + 1] + L[o + 5], L[o + 2] + L[o + 6]) * 0.5 * p
	var C := Core.capsules.data
	for i in Core.capsules.count:
		var o := i * 20
		var emit := C[o + 11]
		if emit <= 0.0: continue
		var a := Vector3(C[o], C[o + 1], C[o + 2])
		var length := a.distance_to(Vector3(C[o + 4], C[o + 5], C[o + 6]))
		var p := emit * (C[o + 16] * 0.21 + C[o + 17] * 0.72 + C[o + 18] * 0.07) * C[o + 3] * (length + 2.0 * C[o + 3]) * 20.0
		power += p
		pos += a * p
	if power > 0.0: pos /= power
	if _recalm:
		_recalm = false
		_watch_power = power; _watch_pos = pos; _reaction = 0.0
		return
	var top := maxf(power, _watch_power)
	var delta := absf(power - _watch_power) / maxf(top, 6.0)
	if power > 1.0 and _watch_power > 1.0: delta += pos.distance_to(_watch_pos) * 0.5 * minf(1.0, top / 20.0)
	_reaction = maxf(_reaction * 0.78, clampf((delta - 0.08) * 2.2, 0.0, 1.0))
	_watch_power += (power - _watch_power) * 0.5
	_watch_pos = pos

# ---- capsules grouped by owner module so rays can skip a whole body with one sphere test ----

func _clusters() -> int:
	var first := 0
	var n := 0
	var C := Core.capsules.data
	for grp: Registries.CapGroup in Core.capsules.groups.values():
		var count := mini(grp.count, Core.capsules.count - first)
		if count <= 0: continue
		var c := mini(n, 7)
		var start := _data.decode_u32((48 + 28) * 4) if n > 7 else first
		var total := first + count - start
		var lo := Vector3.ONE * 1e9
		var hi := Vector3.ONE * -1e9
		var speed := 0.0
		for i in range(start, start + total):
			var o := i * 20
			var r := Vector3.ONE * C[o + 3]
			for k in [o, o + 4]:
				var p := Vector3(C[k], C[k + 1], C[k + 2])
				lo = lo.min(p - r); hi = hi.max(p + r)
			for k in [o + 8, o + 12]: speed = maxf(speed, Vector3(C[k], C[k + 1], C[k + 2]).length())
		var mid := (lo + hi) * 0.5
		_vec4(4 + c, mid.x, mid.y, mid.z, lo.distance_to(hi) * 0.5)
		var at := (48 + c * 4) * 4
		_data.encode_u32(at, start); _data.encode_u32(at + 4, total); _data.encode_float(at + 8, speed)
		first += count; n += 1
	return mini(n, 8)

func _vec4(index: int, a: float, b: float, c: float, d: float) -> void:
	var o := index * 16
	_data.encode_float(o, a); _data.encode_float(o + 4, b); _data.encode_float(o + 8, c); _data.encode_float(o + 12, d)

func _write_params(set_: RefCounted, stage: int, rays: int, hysteresis: float, probes_on: bool, ssgi_on: bool, reset: bool) -> void:
	_frames += 1
	# uniform random rotation of the ray set (Shoemake)
	var i := (_frames % 4096) + 1
	var u := Core.halton(i, 2)
	var v := Core.halton(i, 3) * TAU
	var t := Core.halton(i, 5) * TAU
	var s1 := sqrt(1.0 - u)
	var s2 := sqrt(u)
	_vec4(0, s1 * sin(v), s1 * cos(v), s2 * sin(t), s2 * cos(t))
	_vec4(1, rays, hysteresis, _reaction, set_.age)
	_vec4(2, float(probes_on), float(ssgi_on), float(reset), float(state.furnace))
	_vec4(3, screen.w, screen.h, 1.0 / screen.w, 1.0 / screen.h)
	_data.encode_u32(80 * 4, _clusters())
	_data.encode_u32(82 * 4, Core.quality.tier)
	_data.encode_u32(83 * 4, 1 if _foreign > 0 or _overlaid() else 0)
	var box: AABB = set_.box
	var c := box.get_center()
	var h := box.size * 0.5
	_vec4(21, c.x, c.y, c.z, clampf(set_.blend_left / 0.15, 0.0, 1.0))
	_vec4(22, h.x, h.y, h.z, 0)
	var dry: Vector3 = SOIL[stage][0]
	var damp: Vector3 = SOIL[stage][1]
	_vec4(23, dry.x, dry.y, dry.z, 0)
	_vec4(24, damp.x, damp.y, damp.z, 0)
	Core.gpu.write(_params, _data)

func _overlaid() -> bool:
	var arena: Node = Core.mod.get("arena")
	return arena != null and arena.has_method("picture_covered") and arena.picture_covered()

# Everything the two layers share is decided once per frame, here, before any GI pass is recorded.
func _probe_pass() -> void:
	var t0 := Time.get_ticks_usec()
	var g := Core.gpu
	var probes_on: bool = Core.toggles.gi
	var ssgi_on: bool = Core.toggles.ssgi
	var arena: Node = Core.mod.get("arena")
	var stage := int(arena.get("stage")) if sets.size() > 1 else 0
	var changed := stage != _cur
	if changed:
		probes.abort()
		_cur = stage
		probes = sets[stage]
		screen.probes = probes
		probes.version = -1       # compare its volume with the list the arena is about to set up
		_foreign = FOREIGN_FRAMES
		_recalm = true
	if probes_on and not _was_probes: probes.age = 0      # stale after being off
	_was_probes = probes_on

	var rebake_ms := 0.0
	# the arena takes three frames to change over, its proxy list is only complete after them
	var mid_switch: bool = sets.size() > 1 and arena.changing()
	if probes_on and not mid_switch:
		var t1 := Time.get_ticks_usec()
		probes.rebake(Core.proxies.list, Core.proxies.version)
		rebake_ms = (Time.get_ticks_usec() - t1) / 1000.0
	if probes_on: probes.blend_left = maxf(0.0, probes.blend_left - Core.time.real_dt)

	_react()
	var rays := 64 if Core.quality.tier >= 3 else 48
	var hysteresis: float = state.force_hysteresis if state.force_hysteresis >= 0.0 else 0.965 - 0.5 * _reaction
	var reset := Core.reset_history or (ssgi_on and not _was_screen) or changed
	_was_screen = ssgi_on
	_write_params(probes, stage, rays, hysteresis, probes_on, ssgi_on, reset)
	_foreign = maxi(0, _foreign - 1)

	# uvw of the 3D textures: probe k sits at texel centre k
	var origin := Probes.ORIGIN - Probes.SPACING * 0.5
	var inv := Vector3(1.0 / (Probes.NX * Probes.SPACING.x), 1.0 / (Probes.NY * Probes.SPACING.y), 1.0 / (Probes.NZ * Probes.SPACING.z))
	g.write(_use, PackedFloat32Array([float(probes_on), float(ssgi_on), 0, 0, screen.w, screen.h, 0, 0, origin.x, origin.y, origin.z, 0, inv.x, inv.y, inv.z, 0]))

	if probes_on: probes.update(rays)
	stats = { probes = Probes.PROBES, reaction = _reaction, rays = rays, stage = stage, rebaking = probes.busy, bakes = probes.bakes,
		cpu_ms = (Time.get_ticks_usec() - t0) / 1000.0, rebake_ms = rebake_ms }

func _screen_pass() -> void:
	if Core.toggles.gi or Core.toggles.ssgi: screen.run(Core.toggles.ssgi)
