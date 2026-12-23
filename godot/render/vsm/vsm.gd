extends GameModule
## Virtual shadow map for the sun: sparse pages over a 6 level clipmap, marked, allocated, culled and drawn on the GPU,
## cached across frames (address space in shared.wgsl). Runs in the "shadow" phase, after tex.lin_depth, so this frame's depth
## drives this frame's pages:  mark -> age cache -> allocate (free, then least recently used) -> redraw list ->
## cull casters -> draw static pages, draw dynamic pages. The volumetric light (volumetric.gd) reads the result.

const Volumetric := preload("volumetric.gd")
const Casters := preload("casters.gd")
const DIR := "res://render/vsm/"
const LEVELS := 6
const SLOTS := 6144
const NS := 2048                 # physical static pages, atlas 64 x 32
const ND := 768                  # physical dynamic pages, atlas 32 x 24
const PAGE := 128
const MAXR := 2048               # static pages one frame can redraw
const MAX_DIRTY := 64
const UBO_SIZE := (28 + LEVELS * 4 + MAX_DIRTY * 4) * 4
const WORK_HEADER := (16 + SLOTS * 2) * 4
const BOUNDS_AT := WORK_HEADER + NS * 5 * 4
const Z_TOP := 150.0             # light-space depth covered, fixed so cached pages never go stale when the camera moves
const Z_RANGE := 300.0
const BUDGET := 160              # static pages refreshed per frame outside of camera cuts
const GRID_INDICES := 24 * 64 * 6

var stats := { resident = 0, requested = 0, rendered = 0, pending = 0, dynamic = 0, failed = 0, cached_percent = 0.0, dynamic_overflow = 0, casters = 0, skipped = 0, cpu_ms = 0.0, places = 0, dropped = 0, levels = LEVELS, physical = NS }

var _gpu: Gpu
var _fog: Volumetric
var _ubo: RID; var _table: RID; var _work: RID; var _pages: RID; var _slots: RID; var _page_list: RID
var _tiles: RID
var _atlas_s: RID; var _atlas_d: RID; var _fb_s: RID; var _fb_d: RID; var _cmp: RID
var _grid: RID; var _grid_array: RID
var _p := {}                      # programs
var _s := {}                      # fixed bind groups
var _consumer := {}               # [shader, group] -> bind group
var _wgsl := ""
var _casters := Casters.new()
var _dirty: Array[Vector4] = []   # world spheres waiting to go to the GPU
var _drop_all := true
var _height_dirty := true
var _cut_frames := 3
var _frame := 1000
var _was_on := true
var _last_sun := Vector3.ZERO
var _reading := false
var _right := Vector3.RIGHT
var _up := Vector3.UP
var _head := PackedInt32Array()
var _retry := 0                  # frames until a static draw that ran out of places may force a redraw again

# ---- consumer side ------------------------------------------------------------------------------------

## WGSL with sunShadow(), vsmPoint() and vsmDebug() at bind group `group`. Also registers the shared types.
func wgsl(group: int) -> String:
	if _wgsl.is_empty():
		Core.gpu.chunk("vsm_shared", FileAccess.get_file_as_string(DIR + "shared.wgsl"))
		_wgsl = FileAccess.get_file_as_string(DIR + "sample.wgsl")
	return _wgsl.replace("$G", str(group))

## The bind group for wgsl(group) in `program`. Cheap to call every frame.
func bind(program: Gpu.Program, group: int) -> RID:
	if program == null or not program.ok: return RID()
	var per: Dictionary = _consumer.get_or_add(program.shader, {})
	if not per.has(group):
		_make_shared()
		per[group] = _gpu.bind(program, group, [_ubo, _table, _atlas_s, _atlas_d, _cmp])
	return per[group]

# ---- setup --------------------------------------------------------------------------------------------

func _make_shared() -> void:
	if _ubo.is_valid(): return
	_gpu = Core.gpu
	wgsl(0)
	_ubo = _gpu.buffer("vsm.u", UBO_SIZE, "uniform")
	_table = _gpu.buffer("vsm.table", SLOTS * 4)
	_atlas_s = _gpu.texture("vsm.static", { size = [64 * PAGE, 32 * PAGE], format = "depth32float", usage = "sampled+render" })
	_atlas_d = _gpu.texture("vsm.dynamic", { size = [32 * PAGE, 24 * PAGE], format = "depth32float", usage = "sampled+render" })
	_cmp = _gpu.sampler({ filter = "linear", compare = "less" })

func setup() -> void:
	_make_shared()
	_fb_s = _gpu.framebuffer([_atlas_s]); _fb_d = _gpu.framebuffer([_atlas_d])
	for fb in [_fb_s, _fb_d]: _gpu.begin(fb, null, 1.0); _gpu.end()

	_work = _gpu.buffer("vsm.work", BOUNDS_AT + Casters.MAX_SKIN * 16)
	var pages := PackedInt32Array(); pages.resize(NS * 8)
	for i in NS: pages[i * 8 + 2] = -1
	_pages = _gpu.buffer("vsm.pages", pages)
	_slots = _gpu.buffer("vsm.slots", SLOTS * 16)
	_page_list = _gpu.buffer("vsm.pagelist", (MAXR + ND) * 32)
	_tiles = _gpu.buffer("vsm.tiles", 64 * 64 * 8)
	_head.resize(16)

	# terrain patch topology: 25 x 65 vertices per page
	var grid := PackedInt32Array(); grid.resize(GRID_INDICES)
	var k := 0
	for y in 64:
		for x in 24:
			var a := y * 25 + x
			for v in [a, a + 1, a + 25, a + 25, a + 1, a + 26]: grid[k] = v; k += 1
	_grid = _gpu.buffer("vsm.grid", grid, "index")
	_grid_array = _gpu.rd.index_array_create(_grid, 0, GRID_INDICES)

	for e in ["pixels", "rays", "coarse"]: _p[e] = _gpu.compute(DIR + "mark.wgsl", e)
	for e in ["age", "publish", "finalize"]: _p[e] = _gpu.compute(DIR + "alloc.wgsl", e)
	for l in LEVELS:
		_p["alloc%d" % l] = _gpu.compute(DIR + "alloc.wgsl", "alloc", { LEVEL = l })
		_p["build%d" % l] = _gpu.compute(DIR + "alloc.wgsl", "build", { LEVEL = l })
	for e in ["classify", "count", "emit"]: _p[e] = _gpu.compute(DIR + "cull.wgsl", e)
	for g in 3: _p["prefix%d" % g] = _gpu.compute(DIR + "cull.wgsl", "prefix", { RANK = g })
	_p.skin = _gpu.compute(DIR + "skin.wgsl", "reduce")
	for key in ["bin", "finish"]:
		_p[key] = _gpu.compute(DIR + "skin_pages.wgsl", key, { SKIN_AT = Casters.SKIN_AT, RUN = Casters.SKIN_RUN, COPIES = Casters.SKIN_COPIES })
	_p.reduce = _gpu.compute(DIR + "terrain.wgsl", "reduce")
	_p.bounds = _gpu.compute(DIR + "terrain.wgsl", "bounds")

	var depth := { depth = "less", targets = 0 }
	var pos := [{ location = 0, format = "float32x3", stride = 12 }]
	var pages_at := [[0, "uniform"], [1, "storage"]]
	var drawn := pages_at + [[2, "storage"]]
	_p.reset = _raster("VS_RESET", 0, { depth = "always", targets = 0 }, pages_at)
	_p.terrain = _raster("VS_TERRAIN", 0, depth, pages_at + [[3, "texture"], [4, "sampler"]])
	for dyn in 2:
		_p["mesh%d" % dyn] = _raster("VS_MESH", dyn, depth.merged({ vertex = pos }), drawn, [[0, "storage"]])
	_p.skinned = _raster("VS_SKIN", 1, depth, drawn, [[0, "uniform"], [1, "storage"], [2, "storage"], [3, "storage"]])
	_casters.setup(_gpu, _p.skin, _p.bin, _p.skinned, _p.mesh0)

	# one bind group per program, group 1: each shader has its own layout
	var k_ := _casters
	var alloc_res := [_ubo, _work, _pages, _slots, _page_list, _table, k_.slot_dirty]
	var cull_res := [_ubo, _work, _slots, k_.args, k_.visible, k_.rows, k_.owner, k_.table, k_.mesh_table, k_.state, k_.slot_dirty, k_.cursor, k_.params, k_.md_info]
	for n in _p:
		var p: Gpu.Program = _p[n]
		if n in ["age", "publish", "finalize"] or n.begins_with("alloc") or n.begins_with("build"): _s[n] = _gpu.bind(p, 1, alloc_res)
		elif n in ["classify", "count", "emit"] or n.begins_with("prefix"): _s[n] = _gpu.bind(p, 1, cull_res)
		elif n == "skin": _s[n] = _gpu.bind(p, 1, [_ubo, _work])
		elif n in ["bin", "finish"]: _s[n] = _gpu.bind(p, 1, [k_.args, k_.skin_draws, k_.visible, _page_list])
		elif n in ["reduce", "bounds"]: _s[n] = _gpu.bind(p, 1, [_ubo, _page_list, _tiles])
		elif n == "reset": _s[n] = _gpu.bind(p, 1, [_ubo, _page_list])
		elif n == "terrain": _s[n] = _gpu.bind(p, 1, [_ubo, _page_list, null, Core.tex.height, _gpu.samplers.linear])
		elif n.begins_with("mesh") or n == "skinned": _s[n] = _gpu.bind(p, 1, [_ubo, _page_list, k_.visible])
	for d in 2: _s["rows%d" % d] = _gpu.bind(_p["mesh%d" % d], 2, [k_.rows])
	_s.finalize_args = _gpu.bind(_p.finalize, 2, [k_.args])

	Core.on_resize(func(_w: int, _h: int):
		for e in ["pixels", "rays", "coarse"]: _s[e] = _gpu.bind(_p[e], 1, [_ubo, _work, Core.tex.lin_depth]))
	Core.add_pass("shadow", "vsm.pages", _pass, 0)
	_fog = Volumetric.new()
	_fog.setup(self)

## A vertex-only program from raster.glsl, shaped like the ones Gpu makes from WGSL so the same bind and draw calls work.
func _raster(variant: String, dyn: int, opts: Dictionary, set1: Array, set2 := []) -> Gpu.Program:
	var src := RDShaderSource.new()
	src.source_vertex = "#version 450\n#define %s\n#define DYN %d\n" % [variant, dyn] + FileAccess.get_file_as_string(DIR + "raster.glsl")
	var spirv := _gpu.rd.shader_compile_spirv_from_source(src)
	var p := Gpu.Program.new()
	p.name = "raster." + variant
	if spirv.compile_error_vertex != "": _gpu.fail("raster.glsl %s: %s" % [variant, spirv.compile_error_vertex]); return p
	p.shader = _gpu.shader(spirv, p.name)
	if not p.shader.is_valid(): _gpu.fail("shader %s was refused by the driver" % p.name); return p
	p.opts = opts
	var group := 1
	for set_list in [set1, set2]:
		if not set_list.is_empty():
			p.layout[group] = set_list.map(func(b): return { binding = b[0], kind = b[1], name = "", detail = "" })
		group += 1
	return p

# ---- per frame ----------------------------------------------------------------------------------------

func _write_uniforms(on: bool) -> void:
	var cam := Core.camera
	var pos := cam.global_position
	var S := Core.sun.dir.normalized()
	if _last_sun.distance_squared_to(S) > 1e-8: _last_sun = S; _drop_all = true
	var cx := pos.dot(_right); var cy := pos.dot(_up)
	var pixel := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / Core.size.y
	var f := PackedFloat32Array(); f.resize(UBO_SIZE / 4)
	var head := [_right.x, _right.y, _right.z, Z_TOP, _up.x, _up.y, _up.z, Z_RANGE, S.x, S.y, S.z, pixel, cx, cy, 1.0 if on else 0.0, 1.0,
		pos.x, pos.y, pos.z, tan(Core.sun.angular) * 1.35,      # penumbra spread: the sun's disc, a little wider so contact hardening reads at fighting distances
		-Core.FIELD_SIZE / 2.0, -Core.FIELD_SIZE / 2.0, Core.FIELD_SIZE, 0.0]      # the heightfield, for the terrain raster
	for i in head.size(): f[i] = head[i]
	if Core.reset_history: _cut_frames = 2
	var budget := MAXR if _cut_frames > 0 else BUDGET
	if _cut_frames > 0 and on: _cut_frames -= 1

	# more changes than fit: fold the rest into one sphere around them
	if _dirty.size() > MAX_DIRTY:
		var rest := _dirty.slice(MAX_DIRTY - 1)
		var mid := Vector3.ZERO
		for d in rest: mid += Vector3(d.x, d.y, d.z) / rest.size()
		var r := 0.0
		for d in rest: r = maxf(r, mid.distance_to(Vector3(d.x, d.y, d.z)) + d.w)
		_dirty.resize(MAX_DIRTY - 1); _dirty.append(Vector4(mid.x, mid.y, mid.z, r))
	var base := 28 + LEVELS * 4
	for i in _dirty.size():
		var d := _dirty[i]; var w := Vector3(d.x, d.y, d.z)
		f[base + i * 4] = w.dot(_right); f[base + i * 4 + 1] = w.dot(_up); f[base + i * 4 + 2] = d.w + 0.02

	var bytes := f.to_byte_array()
	bytes.encode_u32(96, _frame); bytes.encode_u32(100, budget); bytes.encode_u32(104, _dirty.size()); bytes.encode_u32(108, 1 if _drop_all else 0)
	for l in LEVELS:
		var ps := 0.25 * (1 << l)
		bytes.encode_s32(112 + l * 16, floori(cx / ps) - 16); bytes.encode_s32(116 + l * 16, floori(cy / ps) - 16)
	_gpu.write(_ubo, bytes)

func _pass() -> void:
	var t0 := Time.get_ticks_usec()
	if not Core.toggles.vsm:
		if _was_on: _write_uniforms(false); _was_on = false
		_dirty.clear()
		return
	if not _was_on: _was_on = true; _drop_all = true; _height_dirty = true; _cut_frames = 2
	_frame += 1
	for d in Core.casters.dirty: _dirty.append(d); _height_dirty = true      # the core clears them after this phase

	var S := Core.sun.dir.normalized()
	_right = Vector3.UP.cross(S)
	_right = Vector3.RIGHT if _right.length_squared() < 0.25 else _right.normalized()
	_up = S.cross(_right).normalized()

	_head.fill(0)
	_head[0] = 6                            # reset quads (non-indexed)
	_head[4] = GRID_INDICES                 # terrain patches
	_head[13] = 1; _head[14] = 1            # height bounds dispatch
	_casters.update(_dirty)
	stats.casters = _casters.list.size(); stats.skipped = _casters.skipped
	_write_uniforms(true)
	_gpu.write(_casters.args, _head)
	_dirty.clear(); _drop_all = false

	var rd := _gpu.rd
	rd.buffer_clear(_work, 0, WORK_HEADER)
	rd.buffer_clear(_work, BOUNDS_AT, Casters.MAX_SKIN * 16)
	rd.buffer_clear(_casters.cursor, 0, (Casters.MD_ARGS + Casters.MAX_SKIN) * 4)
	rd.buffer_clear(_casters.slot_dirty, 0, SLOTS * 4)
	rd.buffer_clear(_casters.skin_draws, 0, Casters.MAX_SKIN * 16)

	# One compute list per stage with barriers inside it: a list per dispatch costs far more on Metal than these tiny dispatches.
	_gpu.mark("vsm.mark")
	_open()
	if _height_dirty: _run("reduce", [_s.reduce], 8, 8); _height_dirty = false
	_run("pixels", [_s.pixels], ceili(Core.size.x / 32.0), ceili(Core.size.y / 32.0))
	_run("rays", [_s.rays], 6, 4)
	_run("coarse", [_s.coarse], 2, 2)
	for e in _casters.skinned:
		if e.seen > 0: _run("skin", [_s.skin, e.skin_set], ceili(e.verts / 64.0))
	_barrier()
	var each := ceili(_casters.high / 64.0)
	if each: _run("classify", [_s.classify], each)
	_close()

	_gpu.mark("vsm.alloc")
	_open()
	_run("age", [_s.age], NS / 64)
	for l in range(LEVELS - 1, -1, -1): _barrier(); _run("alloc%d" % l, [_s["alloc%d" % l]], 16)
	_barrier()
	for l in range(LEVELS - 1, -1, -1): _run("build%d" % l, [_s["build%d" % l]], 16)      # levels do not share slots
	_barrier()
	_run("publish", [_s.publish], SLOTS / 64)
	_run("finalize", [_s.finalize, _s.finalize_args], 1)
	_barrier()
	_run("bounds", [_s.bounds], 0)
	if each: _run("count", [_s["count"]], each)
	_barrier()
	var draws := ceili((Casters.MAX_SKIN + _casters.meshes.draws.size() * 2) / 64.0)
	for g in 3: _run("prefix%d" % g, [_s["prefix%d" % g]], draws); _barrier()
	if each: _run("emit", [_s.emit], each)
	if not _casters.skinned.is_empty():
		_barrier()
		for e in _casters.skinned:
			if e.seen > 0: _run("bin", [_s.bin, e.bin_set], ceili(e.indices / float(Casters.SKIN_RUN * 64)))
		_barrier()
		_run("finish", [_s.finish])
	_close()

	_gpu.mark("vsm.static")
	var l := _gpu.begin(_fb_s)
	_gpu.draw_indirect(l, _p.reset, _fb_s, [_s.reset], _casters.args, 0)
	if _gpu.use(l, _p.terrain, _fb_s, [_s.terrain]):
		rd.draw_list_bind_index_array(l, _grid_array)
		rd.draw_list_draw_indirect(l, true, _casters.args, 16)
	_draw_meshes(l, _fb_s, 0)
	_gpu.end()

	_gpu.mark("vsm.dynamic")
	l = _gpu.begin(_fb_d, null, 1.0)
	_draw_meshes(l, _fb_d, 1)
	_draw_skinned(l, _fb_d)
	_gpu.end()

	_read_stats()
	stats.cpu_ms = snappedf(lerpf(stats.cpu_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.1), 0.001)

var _list := 0

func _open() -> void: _list = _gpu.rd.compute_list_begin()
func _close() -> void: _gpu.rd.compute_list_end()
func _barrier() -> void: _gpu.rd.compute_list_add_barrier(_list)

## One dispatch inside the open list. x = 0: indirect, from the argument buffer. sets[0] is group 1.
func _run(prog: String, sets: Array, x := 1, y := 1) -> void:
	var p: Gpu.Program = _p[prog]
	if not p.pipeline.is_valid(): return
	var rd := _gpu.rd
	rd.compute_list_bind_compute_pipeline(_list, p.pipeline)
	if p.set0.is_valid(): rd.compute_list_bind_uniform_set(_list, p.set0, 0)
	for i in sets.size():
		if (sets[i] as RID).is_valid(): rd.compute_list_bind_uniform_set(_list, sets[i], i + 1)
	if x == 0: rd.compute_list_dispatch_indirect(_list, _casters.args, 48)
	else: rd.compute_list_dispatch(_list, x, y, 1)

## Every rigid caster, one multi-draw: each (mesh, lod) takes its instances from the list.
func _draw_meshes(l: int, fb: RID, dyn: int) -> void:
	var n := _casters.meshes.draws.size()
	if n == 0 or not _gpu.use(l, _p["mesh%d" % dyn], fb, [_s["mesh%d" % dyn], _s["rows%d" % dyn]]): return
	var rd := _gpu.rd
	rd.draw_list_bind_vertex_array(l, _casters.meshes.varray)
	rd.draw_list_bind_index_array(l, _casters.meshes.iarray)
	rd.draw_list_draw_indirect(l, true, _casters.args, (16 + dyn * 5) * 4, n, 40)

func _draw_skinned(l: int, fb: RID) -> void:
	var rd := _gpu.rd
	var bound := false
	for e in _casters.skinned:
		if e.seen <= 0: continue
		if not bound:
			if not _gpu.use(l, _p.skinned, fb, [_s.skinned, e.draw_set]): return
			bound = true
		else: rd.draw_list_bind_uniform_set(l, e.draw_set, 2)
		rd.draw_list_draw_indirect(l, false, _casters.skin_draws, e.s * 16)

# ---- stats --------------------------------------------------------------------------------------------

func _read_stats() -> void:
	if _reading: return
	_reading = _gpu.rd.buffer_get_data_async(_work, _on_stats, 0, 64) == OK

func _on_stats(bytes: PackedByteArray) -> void:
	_reading = false
	if bytes.size() < 64: return
	var c := bytes.to_int32_array()
	stats.resident = c[8]; stats.requested = c[9]; stats.pending = c[10]; stats.failed = c[11]
	stats.rendered = maxi(0, mini(c[6], MAXR) - c[10])
	stats.dynamic = mini(c[7], ND)
	stats.dynamic_overflow = maxi(0, c[7] - ND) + maxi(0, c[12] - (ND - 256))
	stats.places = mini(c[13], Casters.PLACES); stats.dropped = c[14]
	# a cached page drawn without some caster would keep the hole: draw it again, but not every frame
	_retry -= 1
	if c[15] > 0 and _retry <= 0: _drop_all = true; _retry = 90
	stats.cached_percent = snappedf(100.0 * (1.0 - minf(1.0, float(stats.rendered) / c[9])), 0.1) if c[9] else 100.0
