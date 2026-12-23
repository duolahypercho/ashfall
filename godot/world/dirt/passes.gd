extends RefCounted
## All GPU resources and passes of the dirt module. The CPU only says what happens (stamps, emitters, forces); every grain lives on the GPU.

const Shapes := preload("shapes.gd")
const Marks := preload("marks.gd")
const DIR := "res://world/dirt/wgsl/"

const RES := 1024
const CELL := 48.0 / 1024.0
const GRIT := 131072
const GRIT_RING := 98304
const CLODS := 12288
const CLOD_RING := 9216
const ROCKS := 384
const ROCK_RING := 320
const MAX_STAMPS := 32
const MAX_EMIT := 64
const MAX_FORCES := 16
const BODY_BYTES := 112
const CLOD_CASTERS := 4096
const CELLS := 32768
const STRIP := { w = 300, h = 128, col = 213, row = 384 }      # 28 m of the lane, 6 m to each side
const ARG_WORDS := 52

var B := {}
var marks := Marks.new()
var _stash := {}                     # the other stage's ground, while this one is played
var _saved := [false, false]
var casters: Array[Dictionary] = []
var clod_casters := 3072
var generation := 0                  # bumped by reset: read-backs still on their way show the old world and are dropped
var on_strip := Callable()           # (PackedFloat32Array)
var on_args := Callable()            # (PackedInt32Array)

var _p := {}
var _shapes := {}
var _s := {}
var _classes: Array[Dictionary] = []
var _args_template := PackedByteArray()
var _strip_busy := 0
var _args_busy := 0
var _tile_zero := PackedInt32Array([0, 1, 1, 0]).to_byte_array()
var _budget_zero := PackedByteArray()

func _g() -> Gpu: return Core.gpu

func setup() -> void:
	var g := _g()
	marks.setup_texture()                # first: the ground shader binds it
	var shapes := Shapes.build()
	var colors := ""
	for c in [["SOIL_DRY", Palette.SOIL.dry], ["SOIL_DRY_LIGHT", Palette.SOIL.dry_light], ["SOIL_DAMP", Palette.SOIL.damp], ["SOIL_ROCK", Palette.SOIL.rock], ["SOIL_ROCK_DARK", Palette.SOIL.rock_dark]]:
		colors += "const %s = vec3f(%f, %f, %f);\n" % [c[0], c[1].x, c[1].y, c[1].z]
	g.chunk("dirt.colors", colors)

	var sizes := {
		state = RES * RES * 16, tile_until = 4096 * 4, list = 4096 * 4, budget = MAX_STAMPS * 12, dep = RES * RES * 4, scratch = RES * RES * 4, strip = STRIP.w * STRIP.h * 4,
		grit = GRIT * 64, grit_vis = GRIT * 3 * 4, clod = CLODS * BODY_BYTES, pred = CLODS * 16, out = CLODS * 16, cell_count = CELLS * 4, cell_items = CELLS * 8 * 4,
		wake = CLODS * 4, clod_count = 16, clod_vis = CLODS * 3 * 4, clod_inst = CLOD_CASTERS * 48, rock = ROCKS * BODY_BYTES, rock_vis = ROCKS * 4 * 4, rock_inst = ROCKS * 48 }
	for n in sizes: B[n] = g.buffer("dirt." + n, sizes[n])
	B.tile_args = g.buffer("dirt.tile_args", 16, "indirect")
	B.draw_args = g.buffer("dirt.draw_args", ARG_WORDS * 4, "indirect")
	B.sim = g.buffer("dirt.sim", 64, "uniform")
	B.stamps = g.buffer("dirt.stamps", MAX_STAMPS * 64, "uniform")
	B.forces = g.buffer("dirt.forces", MAX_FORCES * 48, "uniform")
	for k in 3: B["emit%d" % k] = g.buffer("dirt.emit%d" % k, MAX_EMIT * 80, "uniform")
	B.stage = g.buffer("dirt.stage", 16, "uniform")
	B.shapes = g.buffer("dirt.shapes", shapes.support, "uniform")
	_budget_zero.resize(MAX_STAMPS * 12)

	marks.setup(B.sim, B.state, B.tile_until)
	for n: String in KEPT: _stash[n] = g.buffer("dirt.stash." + n, _size(n))
	_stash.swap = g.buffer("dirt.stash.swap", RES * RES * 16)
	_programs()
	_shapes = shapes
	_casters(shapes)

# ---- compute -----------------------------------------------------------------------------------------

func _compute(name: String, file: String, entry: String, group1: Array, group2: Array = [], constants := {}) -> void:
	var g := _g()
	var p := g.compute(DIR + file + ".wgsl", entry, constants)
	var sets := [g.bind(p, 1, group1)]
	if not group2.is_empty(): sets.append(g.bind(p, 2, group2))
	_p[name] = p; _s[name] = sets

func _programs() -> void:
	var h: RID = Core.tex.height
	_compute("scan", "scan", "main", [B.sim, B.stamps, B.tile_until, B.list, B.tile_args])
	var ground := [B.sim, B.stamps, B.state, B.tile_until, B.list, B.budget, B.dep, B.scratch, marks.crack]
	for e in ["carve", "rim", "age", "slide", "settle"]: _compute(e, "ground", e, ground)
	for e in ["emit", "init", "publish_all", "flatten"]: _compute(e, "ground", e, ground, [h])
	_compute("strip", "ground", "strip", [B.sim, B.stamps, B.state, B.tile_until, B.list, B.budget, B.dep, B.strip, marks.crack])
	_compute("grit", "grit", "main", [B.sim, B.grit, B.grit_vis, B.draw_args, B.dep, B.tile_until], [B.forces])
	var spawn := ["spawnGrit", "spawnClod", "spawnRock"]
	for k in 3: _compute(spawn[k], "spawn", spawn[k], [B.sim, B["emit%d" % k], B.budget, B.grit, B.rock if k == 2 else B.clod], [B.forces])
	var clod := [B.sim, B.clod, B.pred, B.out, B.cell_count, B.cell_items, B.wake, B.draw_args]
	_compute("predict", "clod", "predict", clod, [B.forces], { SECOND = 0 })
	_compute("predict2", "clod", "predict", clod, [B.forces], { SECOND = 1 })
	for e in ["clear", "grid", "solve"]: _compute(e, "clod", e, clod, [B.forces])
	var finish := [B.sim, B.clod, B.out, B.grit, B.dep, B.tile_until]
	_compute("snapshot", "clodfinish", "snapshot", finish, [B.forces])
	_compute("finish", "clodfinish", "finish", finish, [B.forces])
	_compute("clod_list", "clodlist", "main", [B.clod, B.clod_vis, B.draw_args, B.clod_inst, B.clod_count])
	_compute("rock", "rock", "main", [B.sim, B.rock, B.rock_vis, B.draw_args, B.dep, B.tile_until, B.rock_inst, B.shapes], [B.forces])
	_compute("seed_clods", "seed", "clods", [B.clod])
	_compute("seed_rocks", "seed", "rocks", [B.rock])

func _run(l: int, name: String, x: int, y := 1) -> void:
	var g := _g()
	g._bind_compute(l, _p[name], _s[name], PackedByteArray())
	g.rd.compute_list_dispatch(l, x, y, 1)
	g.rd.compute_list_add_barrier(l)

func _indirect(l: int, name: String) -> void:
	var g := _g()
	g._bind_compute(l, _p[name], _s[name], PackedByteArray())
	g.rd.compute_list_dispatch_indirect(l, B.tile_args, 0)
	g.rd.compute_list_add_barrier(l)

func _whole(name: String) -> void:
	var rd := _g().rd
	var l := rd.compute_list_begin()
	_run(l, name, RES / 16, RES / 16)
	rd.compute_list_end()

## Clean ground, no grains, seeded pebbles and rocks.
func reset() -> void:
	var g := _g(); var rd := g.rd
	for n in ["grit", "clod", "rock", "dep", "tile_until", "wake", "scratch", "clod_inst", "rock_inst", "out", "pred"]: rd.buffer_clear(B[n], 0, _size(n))
	var l := rd.compute_list_begin()
	_run(l, "init", RES / 16, RES / 16)
	_run(l, "seed_clods", 48)
	_run(l, "seed_rocks", 4)
	rd.compute_list_end()

func _size(n: String) -> int:
	match n:
		"state", "mark_state": return RES * RES * 16
		"crack": return RES * RES * 4
		"grit": return GRIT * 64
		"clod": return CLODS * BODY_BYTES
		"rock": return ROCKS * BODY_BYTES
		"dep", "scratch": return RES * RES * 4
		"tile_until": return 4096 * 4
		"wake": return CLODS * 4
		"clod_inst": return CLOD_CASTERS * 48
		"rock_inst": return ROCKS * 48
	return CLODS * 16

## The other stage: keep this one's ground, marks and lying stones, bring back the other's or start it clean.
const KEPT := ["state", "mark_state", "crack", "dep", "tile_until", "clod", "rock"]

func _live(n: String) -> RID:
	return marks.state if n == "mark_state" else (marks.crack if n == "crack" else B[n])

func switch_stage(from: int, to: int) -> void:
	var rd := Core.gpu.rd
	generation += 1
	if _saved[to]:
		# swap through the spare buffer: one stash serves both stages
		for n: String in KEPT:
			var size := _size(n)
			rd.buffer_copy(_live(n), _stash.swap, 0, 0, size)
			rd.buffer_copy(_stash[n], _live(n), 0, 0, size)
			rd.buffer_copy(_stash.swap, _stash[n], 0, 0, size)
		for n: String in ["grit", "wake", "clod_inst", "rock_inst"]: rd.buffer_clear(B[n], 0, _size(n))
		publish(true)
		marks.show()
	else:
		for n: String in KEPT: rd.buffer_copy(_live(n), _stash[n], 0, 0, _size(n))
		marks.reset()
		reset()
	_saved[from] = true

func forget_stages() -> void:
	_saved = [false, false]

## The toggle: off publishes the untouched rest shape, on brings the dug ground back.
func publish(dug: bool) -> void: _whole("publish_all" if dug else "flatten")

## Ground pass: find awake tiles, dig, heap, let loose soil slide, write tex.height.
func ground(stamps: int, slides: int, strip: bool) -> void:
	var g := _g(); var rd := g.rd
	rd.buffer_update(B.tile_args, 0, 16, _tile_zero)
	if stamps: rd.buffer_update(B.budget, 0, _budget_zero.size(), _budget_zero)
	# the scan writes the indirect arguments, so it needs its own list
	var l := rd.compute_list_begin()
	_run(l, "scan", 64)
	rd.compute_list_end()
	l = rd.compute_list_begin()
	if stamps: _indirect(l, "carve"); _indirect(l, "rim")
	_indirect(l, "age")
	for i in slides: _indirect(l, "slide"); _indirect(l, "settle")
	_indirect(l, "emit")
	if strip: _run(l, "strip", ceili(STRIP.w / 16.0), ceili(STRIP.h / 16.0))
	rd.compute_list_end()
	if strip and _strip_busy < 3 and on_strip.is_valid():
		_strip_busy += 1
		var gen := generation
		rd.buffer_get_data_async(B.strip, func(data: PackedByteArray) -> void:
			_strip_busy -= 1
			if gen == generation: on_strip.call(data.to_float32_array()))

## Spawns and simulates every grain, rebuilds the visible lists and caster matrices.
func grains(totals: Array, grit_groups: int, lumps_busy: bool, read_args: bool) -> void:
	var g := _g(); var rd := g.rd
	rd.buffer_update(B.draw_args, 0, _args_template.size(), _args_template)
	rd.buffer_clear(B.clod_inst, 0, CLOD_CASTERS * 48)
	rd.buffer_clear(B.clod_count, 0, 16)
	# one list for all grain work: on Apple GPUs every extra pass costs more than its dispatches
	var l := rd.compute_list_begin()
	if totals[0]: _run(l, "spawnGrit", ceili(totals[0] / 64.0))
	if totals[1]: _run(l, "spawnClod", ceili(totals[1] / 64.0))
	if totals[2]: _run(l, "spawnRock", ceili(totals[2] / 16.0))
	var n := CLODS / 64
	# predict always runs (it is what notices a body or a blast waking a lump); the solver only when some lump needs it
	if lumps_busy:
		_run(l, "snapshot", n)
		for predict in ["predict"]:
			_run(l, "clear", CELLS / 64)
			_run(l, predict, n)
			_run(l, "grid", n)
			_run(l, "solve", n)
			_run(l, "finish", n)
	else: _run(l, "predict", n)
	_run(l, "clod_list", n)
	if grit_groups: _run(l, "grit", grit_groups)
	_run(l, "rock", ROCKS / 16)
	rd.compute_list_end()
	for k in casters.size() - 1: rd.buffer_copy(B.rock_inst, casters[k].instances, k * 96 * 48, 0, 96 * 48)
	if read_args and _args_busy < 3 and on_args.is_valid():
		_args_busy += 1
		var gen := generation
		rd.buffer_get_data_async(B.draw_args, func(data: PackedByteArray) -> void:
			_args_busy -= 1
			if gen == generation: on_args.call(data.to_int32_array()))

# ---- draws -------------------------------------------------------------------------------------------

## In ready_late: the shader chunks of the shadow map and the GI exist only once their modules do.
func setup_draws() -> void: _draws(_shapes)

func _draws(shapes: Dictionary) -> void:
	var g := _g()
	var list := [
		{ vs = "vsGrit", fs = "fsSoil", mesh = shapes.grit, vis = B.grit_vis, body = B.grit, args = 0 },
		{ vs = "vsClod", fs = "fsSoil", mesh = shapes.clod, vis = B.clod_vis, body = B.clod, args = 15 },
		{ vs = "vsRock", fs = "fsRock", mesh = shapes.rock, vis = B.rock_vis, body = B.rock, args = 30 }]
	var template := PackedInt32Array(); template.resize(ARG_WORDS)
	for c: Dictionary in list:
		var indices: PackedInt32Array = c.mesh.indices
		var ib := g.buffer("dirt.idx." + c.vs, indices, "index")
		c.index = g.rd.index_array_create(ib, 0, indices.size())
		c.program = g.render(DIR + "draw.wgsl", c.vs, c.fs, { depth = "write", cull = "back" })
		var verts := g.buffer("dirt.mesh." + c.vs, c.mesh.verts)
		c.set = g.bind(c.program, 1, [verts, c.vis, c.body, B.stage])
		c.motion = g.render(DIR + "draw.wgsl", c.vs.replace("vs", "mv"), "fsMotion", { depth = "test", cull = "back" })
		c.motion_set = g.bind(c.motion, 1, [verts, c.vis, c.body])
		for v in c.mesh.draws.size():
			var d: Dictionary = c.mesh.draws[v]
			template[c.args + v * 5] = d.count; template[c.args + v * 5 + 2] = d.first
	_classes.assign(list)
	_args_template = template.to_byte_array()

func draw(l: int, fb: RID) -> void:
	var g := _g()
	for c in _classes:
		if not g.use(l, c.program, fb, [c.set]): continue
		var vsm: RID = Core.mod.vsm.bind(c.program, 2)
		var gi: RID = Core.mod.gi.bind(c.program, 3)
		if vsm.is_valid(): g.rd.draw_list_bind_uniform_set(l, vsm, 2)
		if gi.is_valid(): g.rd.draw_list_bind_uniform_set(l, gi, 3)
		g.rd.draw_list_bind_index_array(l, c.index)
		for v in c.mesh.draws.size(): g.rd.draw_list_draw_indirect(l, true, B.draw_args, (c.args + v * 5) * 4)

## The motion vectors of what is moving, for TAA and motion blur.
func draw_motion(l: int, fb: RID) -> void:
	var g := _g()
	for c in _classes:
		if not g.use(l, c.motion, fb, [c.motion_set]): continue
		g.rd.draw_list_bind_index_array(l, c.index)
		for v in c.mesh.draws.size(): g.rd.draw_list_draw_indirect(l, true, B.draw_args, (c.args + v * 5) * 4)

# ---- shadow casters ----------------------------------------------------------------------------------

func _casters(shapes: Dictionary) -> void:
	var g := _g()
	for k in shapes.rock_casters.size():
		var m: Dictionary = shapes.rock_casters[k]
		var inst := g.buffer("dirt.cast.rock%d" % k, 96 * 48)
		casters.append(Core.casters.add({ name = "dirt.rock%d" % k, mesh = m.mesh, instances = inst, count = 96, instance_radius = m.radius, center = Vector3(0, 0.5, 0), radius = 18.0, dynamic = true, visible = true }))
	var cm: Dictionary = shapes.clod_caster
	casters.append(Core.casters.add({ name = "dirt.clod", mesh = cm.mesh, instances = B.clod_inst, indirect = B.clod_count, count = func() -> int: return mini(CLOD_CASTERS, clod_casters), instance_radius = cm.radius, center = Vector3(0, 0.5, 0), radius = 18.0, dynamic = true, visible = true }))
