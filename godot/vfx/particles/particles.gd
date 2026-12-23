extends GameModule
## GPU particles: lit flipbook smoke and dust, sparks, embers, ash, energy motes, explosions, and small solid things
## (feathers, leaves, petals, ice, coins, stone, brass). emit(kind, opts): see effects.gd. Events: reactions.gd.

const Effects := preload("effects.gd")
const Reactions := preload("reactions.gd")
const Bake := preload("bake.gd")
const Wind := preload("res://world/wind.gd")

const DIR := "res://vfx/particles/"
const SMOKE_CAP := 2048
const SMOKE_RING := 1536
const SPARK_CAP := 32768
const SPARK_RING := 24576
const PROP_CAP := 1024
const AMBIENT_CAP := 2000
const SIM_BYTES := 688
const ENTRIES: Array[String] = ["spawnSmoke", "spawnSparks", "spawnProps", "updateSmoke", "sortSmoke", "updateSparks", "split", "initAmbient", "updateAmbient", "updateProps"]

var kinds: Array[String] = Effects.KINDS
var fx := Effects.new()
var reactions := Reactions.new()
var bake_ms := 0.0
var atlas: Array[RID] = []

var _b := {}                     # buffers
var _p := {}                     # programs
var _s := {}                     # bind groups of the sim entries
var _set_light: RID; var _set_smoke: RID; var _set_comp: RID; var _set_sparks: RID; var _set_ash: RID; var _set_props: RID; var _set_motion: RID
var hidden := false             # pictures only: draw nothing, keep everything
var motion_vectors := true     # off only for matched pictures
var cpu_usec := 0              # main-thread time this module has used since a bench last reset it (event handlers not included)
var _moving := 0                # solid particles that moved in the last frame the GPU has reported back
var _spawned := 0               # frames for which new solids are assumed to move, until the report arrives
var _half: RID; var _half_fb: RID
var _mask: Array[RID] = []; var _mask_sets: Array[RID] = []; var _mask_size := Vector2i.ZERO
var _passes: Array[Dictionary] = []
var _heads := [0, 0, 0]          # ring heads: smoke, spark, prop
var _seed := 1
var _needs_reset := true
var _draw := PackedFloat32Array()

func emit(kind: String, o := {}) -> void: fx.emit(kind, o)

func reset() -> void:
	_needs_reset = true
	fx.clear()
	reactions.clear()

func setup() -> void:
	var g := Core.gpu
	var t0 := Time.get_ticks_msec()
	atlas = await Bake.run(get_tree())
	bake_ms = Time.get_ticks_msec() - t0
	print("[particles] flipbooks baked in %d ms" % bake_ms)

	_b = {
		sim = g.buffer("particles.sim", SIM_BYTES, "uniform"), emitters = g.buffer("particles.emitters", Effects.MAX_EM * Effects.EMITTER_BYTES),
		smoke = g.buffer("particles.smoke", SMOKE_CAP * 96), sparks = g.buffer("particles.sparks", SPARK_CAP * 48), ambient = g.buffer("particles.ambient", AMBIENT_CAP * 32),
		keys = g.buffer("particles.keys", SMOKE_CAP * 4), alive = g.buffer("particles.alive", SPARK_CAP * 4), args = g.buffer("particles.args", 64, "indirect"),
		splits = g.buffer("particles.splits", (4 + 512 * 8) * 4), largs = g.buffer("particles.largs", 16, "indirect"),
		alive_props = g.buffer("particles.aliveProps", PROP_CAP * 4), props = g.buffer("particles.props", PROP_CAP * 128), moving = g.buffer("particles.moving", PROP_CAP * 4),
		lit = g.buffer("particles.lit", SMOKE_CAP * 9 * 112), draw = g.buffer("particles.draw", 16 * 16, "uniform")
	}
	_draw.resize(64)
	var slots := [_b.sim, _b.emitters, _b.smoke, _b.sparks, _b.ambient, _b.keys, _b.alive, _b.args, _b.splits, _b.largs, _b.alive_props, _b.props, _b.moving]
	for e in ENTRIES:
		_p[e] = g.compute(DIR + "sim.wgsl", e)
		_s[e] = g.bind(_p[e], 1, slots)

func ready_late() -> void:
	var g := Core.gpu
	_p.light = g.compute(DIR + "light.wgsl")
	for e in ["down", "spreadX", "spreadY"]: _p[e] = g.compute(DIR + "mask.wgsl", e)
	_p.smoke = g.render(DIR + "smoke.wgsl", "vs", "fs", { blend = "premul" })
	_p.comp = g.render(DIR + "composite.wgsl", "vs", "fs", { blend = "premul" })
	_p.spark = g.render(DIR + "sparks.wgsl", "vs", "fs", { blend = "add", depth = "test", topology = "strip" })
	_p.ash = g.render(DIR + "sparks.wgsl", "vsAmbient", "fsAmbient", { blend = "premul", depth = "test", topology = "strip" })
	_p.props = g.render(DIR + "props.wgsl", "vs", "fs", { depth = "write" })
	_set_light = g.bind(_p.light, 1, [_b.smoke, _b.keys, _b.lit, _b.args])
	_set_ash = g.bind(_p.ash, 1, [_b.draw, _b.sparks, _b.alive, _b.ambient])
	_set_props = g.bind(_p.props, 1, [_b.props, _b.alive_props])
	_p.motion = g.render(DIR + "props.wgsl", "mv", "fsMotion", { depth = "test" })
	_set_motion = g.bind(_p.motion, 1, [_b.props, _b.moving])
	Core.on_resize(_resize)
	reactions.bind(fx, reset)
	_passes = [
		Core.add_pass("sim", "particles.sim", _sim),
		Core.add_pass("screen", "particles.smoke", _smoke, 90),
		Core.add_pass("opaque", "particles.props", _draw_props, 10),
		Core.add_pass("backdrop", "particles.composite", _composite, 20),
		Core.add_pass("transparent", "particles.sparks", _draw_sparks, 10),
		Core.add_pass("motion", "particles.motion", _draw_motion, 10)
	]

func _resize(w: int, h: int) -> void:
	var g := Core.gpu
	g.free_rid(_half)
	var size := Vector2i(ceili(w / 2.0), ceili(h / 2.0))
	_half = g.texture("particles.half", { size = size, format = "rgba16float", usage = "sampled+render" })
	_half_fb = g.framebuffer([_half])
	for t in _mask: g.free_rid(t)
	_mask_size = Vector2i(maxi(1, w / 8), maxi(1, h / 8))
	_mask.assign([0, 1].map(func(_i): return g.texture("particles.mask", { size = _mask_size, format = "rgba16float" })))
	_mask_sets.assign([g.bind(_p.down, 1, [Core.tex.lin_depth, Core.tex.normal, null, _mask[0]]),
		g.bind(_p.spreadX, 1, [null, null, _mask[0], _mask[1]]), g.bind(_p.spreadY, 1, [null, null, _mask[1], _mask[0]])])
	_set_smoke = g.bind(_p.smoke, 1, [_b.smoke, _b.keys, atlas[0], atlas[1], Core.tex.lin_depth, _b.lit, g.samplers.trilinear, _mask[0]])
	_set_sparks = g.bind(_p.spark, 1, [_b.draw, _b.sparks, _b.alive, _b.ambient, _mask[0]])
	_set_comp = g.bind(_p.comp, 1, [_half, Core.tex.lin_depth, Core.tex.normal])
	# Prepare both lighting consumers even on stages with no ambient smoke.
	for p: Gpu.Program in [_p.props, _p.light]:
		Core.mod.vsm.bind(p, 2)
		Core.mod.gi.bind(p, 3)

func update(dt: float, _real_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_update(dt)
	cpu_usec += Time.get_ticks_usec() - t0

func _update(dt: float) -> void:
	var on: bool = Core.toggles.particles
	for p in _passes: p.enabled = on and not hidden
	if on and hidden:
		for p in [_passes[0], _passes[1]]: p.enabled = true      # the simulation and the smoke buffer go on
		return
	if not on:
		# off costs nothing, and nothing stale comes back when it is switched on again
		if not _needs_reset: reset()
		return
	reactions.update(dt)
	fx.update(dt)
	# the passes that have nothing to do are not even opened
	var smoking := fx.sim_time < fx.smoke_until or not fx.smoke_list.is_empty()
	_passes[1].enabled = smoking; _passes[3].enabled = smoking
	_passes[2].enabled = fx.sim_time < fx.prop_until or not fx.prop_list.is_empty()
	# the motion pass only when something moves: the GPU counts, the count comes back a frame or two late
	if not fx.prop_list.is_empty(): _spawned = 4
	else: _spawned = maxi(0, _spawned - 1)
	if fx.sim_time < fx.prop_until: Core.gpu.rd.buffer_get_data_async(_b.args, func(d: PackedByteArray) -> void: _moving = d.decode_u32(0), 52, 4)
	else: _moving = 0
	_passes[5].enabled = motion_vectors and (_p.motion.pipelines.is_empty() or (_passes[2].enabled and (_moving > 0 or _spawned > 0)))

func _pack(list: Array, out: PackedByteArray, cap: int, n: int) -> Vector2i:
	var total := 0
	for e in list:
		if n >= Effects.MAX_EM or total + e.count > cap: continue
		e.b.encode_u32(112, total)
		out.append_array(e.b)
		total += e.count; n += 1
	return Vector2i(total, n)

func _sim() -> void:
	var t0 := Time.get_ticks_usec()
	_simulate()
	cpu_usec += Time.get_ticks_usec() - t0

func _simulate() -> void:
	var g := Core.gpu
	var init := _needs_reset
	if init:
		for k in ["smoke", "sparks", "splits", "props"]: g.rd.buffer_clear(_b[k], 0, _buffer_bytes(k))
		_heads = [0, 0, 0]
		_needs_reset = false

	# pack emitters: smoke first, then sparks, then solids
	var data := PackedByteArray()
	var smoke := _pack(fx.smoke_list, data, SMOKE_CAP, 0)
	# The draw list is padded for sorting. Spawn only into real ring slots so
	# a burst cannot write different particles into the same slot concurrently.
	smoke.x = mini(smoke.x, SMOKE_RING)
	var spark := _pack(fx.spark_list, data, 16384, smoke.y)
	var prop := _pack(fx.prop_list, data, PROP_CAP, spark.y)
	fx.smoke_list.clear(); fx.spark_list.clear(); fx.prop_list.clear()
	if not data.is_empty(): g.write(_b.emitters, data)

	_seed += 1
	var u := PackedByteArray()
	u.append_array(PackedInt32Array([smoke.x, spark.x, smoke.y, spark.y - smoke.y, _heads[0], _heads[1], 0, 0, prop.x, prop.y - spark.y, _heads[2], 0]).to_byte_array())
	u.encode_u32(24, (_seed * 2654435761) & 0xffffffff)
	var f := PackedFloat32Array()
	for k in 16:                                                                 # the one world wind, gust by gust along the fight line
		var w := Wind.at(Vector3(-16.0 + 32.0 * k / 15.0, 1.0, 0.0))
		f.append_array([w.x, w.y, w.z, 0.0])
	f.append_array([0, 0, 0, 0])
	for k in 2:
		var c: Vector3 = Palette.of(k).main
		if Core.fighter_ids[k] == "enma": c = Vector3(1.0, 0.22, 0.04)
		f.append_array([c.x, c.y, c.z, 0])
	f.append_array([0, 0, 0, 0])
	f.append_array(fx.attract)
	for i in range(fx.push_count * 8, 64): fx.push_data[i] = 0.0
	f.append_array(fx.push_data)
	fx.push_count = 0
	u.append_array(f.to_byte_array())
	g.write(_b.sim, u)
	g.write(_b.args, PackedInt32Array([24, 0, 0, 0, 4, 0, 0, 0, 120, 0, 0, 0, 120, 0, 0, 0]))
	g.write(_b.splits, PackedInt32Array([0]))
	_heads[0] = (_heads[0] + smoke.x) % SMOKE_RING
	_heads[1] = (_heads[1] + spark.x) % SPARK_RING
	_heads[2] = (_heads[2] + prop.x) % PROP_CAP
	fx.sim_time += Core.time.dt

	if init: _run("initAmbient", ceili(AMBIENT_CAP / 64.0))
	if smoke.x: _run("spawnSmoke", ceili(smoke.x / 64.0))
	if spark.x: _run("spawnSparks", ceili(spark.x / 64.0))
	if prop.x: _run("spawnProps", ceili(prop.x / 64.0))
	if fx.sim_time < fx.smoke_until: _run("updateSmoke", SMOKE_RING / 64); _run("sortSmoke", 1)
	if fx.sim_time < fx.spark_until: _run("updateSparks", SPARK_CAP / 64); _run("split", 8)
	if fx.sim_time < fx.prop_until: _run("updateProps", PROP_CAP / 64)
	_run("updateAmbient", ceili(AMBIENT_CAP / 64.0))
	_ramps()

func _buffer_bytes(k: String) -> int:
	return { smoke = SMOKE_CAP * 96, sparks = SPARK_CAP * 48, splits = (4 + 512 * 8) * 4, props = PROP_CAP * 128 }[k]

func _run(entry: String, x: int) -> void:
	Core.gpu.dispatch(_p[entry], [_s[entry]], x)

## Spark colours: 0 natural, 1 player 0, 2 player 1, 3 block and frost, 4 molten metal (orange, never white).
func _ramps() -> void:
	var list := [[Palette.SPARK.hot, Palette.SPARK.mid, Palette.SPARK.cold]]
	for k in 2:
		var c: Dictionary = Palette.of(k)
		list.append([c.hot, c.main, c.accent * (0.3 if Core.fighter_ids[k] == "enma" else 0.45)])
	list.append([Vector3(0.86, 0.95, 1.0), Vector3(0.28, 0.6, 1.0), Vector3(0.04, 0.09, 0.4)])
	list.append([Vector3(1.0, 0.34, 0.035), Vector3(0.75, 0.15, 0.012), Vector3(0.25, 0.025, 0.004)])
	for i in 5:
		for j in 3:
			var v: Vector3 = list[i][j]; var o := (i * 3 + j) * 4
			_draw[o] = v.x; _draw[o + 1] = v.y; _draw[o + 2] = v.z
	_draw[60] = maxf(1.0, absf(Core.camera.position.z))          # focus on the fight line
	Core.gpu.write(_b.draw, _draw)

# half resolution smoke: after the shadow map, the probes and the linear depth exist
func _smoke() -> void:
	var t0 := Time.get_ticks_usec()
	_draw_smoke()
	cpu_usec += Time.get_ticks_usec() - t0

func _draw_smoke() -> void:
	var g := Core.gpu
	if fx.sim_time >= fx.smoke_until: return
	for k in 3: g.dispatch_size(_p[["down", "spreadX", "spreadY"][k]], [_mask_sets[k]], _mask_size.x, _mask_size.y)
	g.dispatch_indirect(_p.light, [_set_light, Core.mod.vsm.bind(_p.light, 2), Core.mod.gi.bind(_p.light, 3)], _b.largs)
	var l := g.begin(_half_fb, Color(0, 0, 0, 0))
	g.draw_indirect(l, _p.smoke, _half_fb, [_set_smoke], _b.args, 0)
	g.end()

func _composite(l: int, fb: RID) -> void:
	if fx.sim_time < fx.smoke_until: Core.gpu.draw(l, _p.comp, fb, [_set_comp])

func _draw_props(l: int, fb: RID) -> void:
	if fx.sim_time < fx.prop_until:
		Core.gpu.draw_indirect(l, _p.props, fb, [_set_props, Core.mod.vsm.bind(_p.props, 2), Core.mod.gi.bind(_p.props, 3)], _b.args, 32)

func _draw_sparks(l: int, fb: RID) -> void:
	# The first ambient frame has the scene framebuffer, even without an emitter.
	# Build the optional pipelines here so the first strike only submits draws.
	if _p.ash.pipelines.is_empty():
		Core.gpu.pipeline_for(_p.smoke, _half_fb)
		for p in [_p.spark, _p.comp, _p.props]: Core.gpu.pipeline_for(p, fb)
	Core.gpu.draw(l, _p.ash, fb, [_set_ash], 4, AMBIENT_CAP)
	if fx.sim_time < fx.spark_until: Core.gpu.draw_indirect(l, _p.spark, fb, [_set_sparks], _b.args, 16)

func _draw_motion(l: int, fb: RID) -> void:
	if _p.motion.pipelines.is_empty(): Core.gpu.pipeline_for(_p.motion, fb)
	if fx.sim_time < fx.prop_until: Core.gpu.draw_indirect(l, _p.motion, fb, [_set_motion], _b.args, 48)
