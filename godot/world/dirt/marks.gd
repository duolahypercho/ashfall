extends RefCounted
## The mark field (Core.tex.mark) and the fissures: what the CPU queues and the passes that draw it into the ground.

const DIR := "res://world/dirt/wgsl/"
const KIND := { char = 0, frost = 1, glass = 2, wet = 3, jade = 4, gold = 4, ice = 5 }
const SHAPE := { disc = 0, ring = 1, line = 2, spiral = 3, lotus = 4, branches = 5 }
const MAX_BRUSH := 24                # per frame; more waits for the next one
const MAX_SEGS := 96                 # per frame
const RES := 1024
const BAND := 64                     # rows faded per frame: the whole field every 16 frames

var state: RID                       # 16 bytes per texel
var crack: RID                       # f32 depth of fissures per texel
var gold := 1.0                      # what the dust channel was last: 1 gold, 0 jade

var _brushes: Array[Dictionary] = []
var _segs: Array = []                # [from x, from z, to x, to z, half width, depth, heat, seed]
var _paint: Gpu.Program; var _fade: Gpu.Program; var _show: Gpu.Program; var _cut: Gpu.Program
var _ubo: Array[RID] = []; var _paint_sets: Array[RID] = []
var _fade_ubo: RID; var _fade_set: RID; var _show_set: RID
var _job: RID; var _seg_buf: RID; var _cut_set: RID
var _band := 0
var _since := PackedFloat32Array()
var _clock := 0.0
var _thaw := 0                       # frames of fading left that must drop the held ice

## The texture first, so the ground shader can bind it whatever happens later.
func setup_texture() -> void:
	var g := Core.gpu
	Core.tex.mark = g.texture("ground marks", { size = [RES, RES], format = "rgba8unorm", usage = "sampled+storage" })
	g.rd.texture_clear(Core.tex.mark, Color(0, 0, 0, 0), 0, 1, 0, 1)
	var wrapped := Core.shared("mark")
	if not ProjectSettings.has_setting("shader_globals/g_mark"):
		RenderingServer.global_shader_parameter_add("g_mark", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, wrapped)
	else: RenderingServer.global_shader_parameter_set("g_mark", wrapped)

func setup(sim_ubo: RID, ground_state: RID, tile_until: RID) -> void:
	var g := Core.gpu
	state = g.buffer("dirt.mark_state", RES * RES * 16)
	crack = g.buffer("dirt.crack", RES * RES * 4)
	_paint = g.compute(DIR + "mark.wgsl", "paint"); _fade = g.compute(DIR + "mark.wgsl", "fade"); _show = g.compute(DIR + "mark.wgsl", "show")
	for k in MAX_BRUSH:
		_ubo.append(g.buffer("dirt.brush", 48, "uniform"))
		_paint_sets.append(g.bind(_paint, 1, [_ubo[k], state, Core.tex.mark, ground_state]))
	_fade_ubo = g.buffer("dirt.fade", 48, "uniform")
	_fade_set = g.bind(_fade, 1, [_fade_ubo, state, Core.tex.mark, ground_state])
	_show_set = g.bind(_show, 1, [null, state, Core.tex.mark, ground_state])
	_cut = g.compute(DIR + "fissure.wgsl")
	_job = g.buffer("dirt.fissure_job", 16, "uniform")
	_seg_buf = g.buffer("dirt.fissure_segs", MAX_SEGS * 32)
	_cut_set = g.bind(_cut, 1, [sim_ubo, _job, _seg_buf, ground_state, crack, tile_until, Core.tex.height])
	_since.resize(RES / BAND)

## { kind, pos, pos2?, radius, amount = 1, shape = "disc" (line when pos2 is given), seed?, reach = 1 }
func add(o: Dictionary) -> void:
	if not KIND.has(o.kind): push_warning("dirt.mark: unknown kind %s" % o.kind); return
	var b := o.duplicate()
	if not b.has("seed"): b.seed = fposmod(b.pos.x * 7.31 + b.pos.z * 3.17, 41.0)
	if o.kind == "jade" or o.kind == "gold":
		gold = 1.0 if o.kind == "gold" else 0.0
	_brushes.append(b)
	if _brushes.size() > 96: _brushes.pop_front()

func segment(a: Vector2, b: Vector2, width: float, depth: float, heat: float, seed: float) -> void:
	if _segs.size() < 512: _segs.append([a.x, a.y, b.x, b.y, width, depth, heat, seed])

func thaw() -> void: _thaw = RES / BAND

func clear_queues() -> void:
	_brushes.clear(); _segs.clear()

func reset() -> void:
	clear_queues(); _thaw = 0
	var rd := Core.gpu.rd
	rd.buffer_clear(state, 0, RES * RES * 16); rd.buffer_clear(crack, 0, RES * RES * 4)
	rd.texture_clear(Core.tex.mark, Color(0, 0, 0, 0), 0, 1, 0, 1)

func show() -> void:
	Core.gpu.dispatch(_show, [_show_set], RES / 8, RES / 8)

func hide() -> void:
	Core.gpu.rd.texture_clear(Core.tex.mark, Color(0, 0, 0, 0), 0, 1, 0, 1)

static func _texel(w: float) -> int: return floori((w + 24.0) / 48.0 * RES)

func _brush_bytes(a: Vector2, b: Vector2, radius: float, amount: float, shape: int, seed: float, words: Array) -> PackedByteArray:
	var bytes := PackedFloat32Array([a.x, a.y, b.x, b.y, radius, amount, shape, seed, 0, 0, 0, 0]).to_byte_array()
	for k in 4: bytes.encode_u32(32 + k * 4, words[k])
	return bytes

func run(dt: float) -> void:
	var g := Core.gpu; var rd := g.rd
	_clock += dt
	# ---- fissures
	if not _segs.is_empty():
		var n := mini(_segs.size(), MAX_SEGS)
		var f := PackedFloat32Array()
		var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
		for k in n:
			var s: Array = _segs[k]
			for v in 8: f.append(s[v])
			var pad: Vector2 = Vector2.ONE * (s[4] * 2.6 + 0.1)
			lo = lo.min(Vector2(minf(s[0], s[2]), minf(s[1], s[3])) - pad)
			hi = hi.max(Vector2(maxf(s[0], s[2]), maxf(s[1], s[3])) + pad)
		_segs = _segs.slice(n)
		var x0 := clampi(_texel(lo.x), 0, RES - 1); var y0 := clampi(_texel(lo.y), 0, RES - 1)
		var w := clampi(_texel(hi.x), 0, RES - 1) - x0 + 1; var h := clampi(_texel(hi.y), 0, RES - 1) - y0 + 1
		rd.buffer_update(_seg_buf, 0, n * 32, f.to_byte_array())
		rd.buffer_update(_job, 0, 16, PackedInt32Array([n, x0, y0, 0]).to_byte_array())
		g.dispatch_size(_cut, [_cut_set], w, h)
	# ---- brushes, one dispatch each over its own rectangle
	var count := mini(_brushes.size(), MAX_BRUSH)
	for k in count:
		var o: Dictionary = _brushes[k]
		var a := Vector2(o.pos.x, o.pos.z)
		var p2: Variant = o.get("pos2")
		var b: Vector2 = Vector2(p2.x, p2.z) if p2 != null else a
		var shape: int = SHAPE[o.get("shape", "line" if p2 != null else "disc")]
		var radius: float = o.get("radius", 1.0)
		var pad := Vector2.ONE * radius * 1.45
		var lo := a.min(b) - pad if shape == 2 else a - pad
		var hi := a.max(b) + pad if shape == 2 else a + pad
		var x0 := clampi(_texel(lo.x), 0, RES - 1); var y0 := clampi(_texel(lo.y), 0, RES - 1)
		var w := clampi(_texel(hi.x), 0, RES - 1) - x0 + 1; var h := clampi(_texel(hi.y), 0, RES - 1) - y0 + 1
		rd.buffer_update(_ubo[k], 0, 48, _brush_bytes(a, b, radius, o.get("amount", 1.0), shape, o.seed, [KIND[o.kind], x0, y0, int(o.get("reach", 1.0) * 1000.0)]))
		g.dispatch_size(_paint, [_paint_sets[k]], w, h)
	_brushes = _brushes.slice(count)
	# ---- slow fading, one band of rows per frame
	var since := _clock - _since[_band]
	_since[_band] = _clock
	var thawing := 1 if _thaw > 0 else 0
	_thaw = maxi(0, _thaw - 1)
	rd.buffer_update(_fade_ubo, 0, 48, _brush_bytes(Vector2.ZERO, Vector2.ZERO, 0.0, minf(since, 2.0), 0, 0.0, [thawing, 0, _band * BAND, 0]))
	g.dispatch_size(_fade, [_fade_set], RES, BAND)
	_band = (_band + 1) % (RES / BAND)
