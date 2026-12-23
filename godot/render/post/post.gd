extends GameModule
## Everything between the lit HDR image and the display:
## TAA / temporal upsampling -> tex.prev_color -> motion blur -> bloom and glare -> one composite pass (lens, grade, tone map,
## screen language, grain) -> tex.out.
##
##   hdr, set_hdr(on)     extended output when the screen can, tone mapped to 1.0 otherwise
##   fx                   screen language, see fx.gd (impact_frame speed_lines radial_blur chroma flash letterbox desaturate exposure_kick focus)
##   governor             automatic resolution, on while Core.quality.auto

const FxScript := preload("fx.gd")
const Reactions := preload("reactions.gd")
const Governor := preload("governor.gd")
const FORMAT := "rgba16float"
const TILE := 32
const BLOOM_STRENGTH := 0.055
const SHARPEN := 0.16

var hdr := false                      # true while the picture goes out in extended range
var peak := 1.0                       # display peak in paper white units, 1.0 in SDR
var force_peak := 0.0                 # > 0 pretends to have a screen with this peak (tests without an HDR screen)
var fx := FxScript.new()
var governor := Governor.new()
var bloom_strength := BLOOM_STRENGTH
var history_resets := 0               # read by the tests
var grain := 1.0                      # film grain amount (tests switch it off to compare pictures)

var _hdr_wanted := true
var _reactions := Reactions.new()
var _p := {}                          # programs
var _ubo_taa: RID; var _ubo_bloom: RID; var _ubo_out: RID; var _dummy: RID
var _out_size := Vector2i.ZERO
var _res := {}                        # textures sized by the output
var _s := {}                          # bind groups that reference the 3D render resolution
var _finish_sets := {}
var _output_sets := {}                # persist while the window stays the same size
var _color: RID
var _index := 0
var _history_valid := false
var _resized_only := false            # the render size changed but the history, which is output sized, still fits
var _cut := false
var _last_usec := 0
var _f := PackedFloat32Array()

func setup() -> void:
	var g := Core.gpu
	var dir := "res://render/post/"
	_p.taa = g.compute(dir + "taa.wgsl")
	for n in ["tile", "neighbour", "gather"]: _p[n] = g.compute(dir + "motionblur.wgsl", n)
	for n in ["downFirst", "down", "up", "extract", "streak1", "streak2", "glare"]: _p[n] = g.compute(dir + "bloom.wgsl", n)
	_p.composite = g.compute(dir + "composite.wgsl")
	_p.keep = g.compute(KEEP)
	_ubo_taa = g.buffer("post.taa", 16, "uniform"); _ubo_bloom = g.buffer("post.bloom", 16, "uniform"); _ubo_out = g.buffer("post.composite", 128, "uniform")
	_dummy = g.texture("post.dummy", { size = [1, 1], format = FORMAT })
	_f.resize(32)
	_reactions.install(fx)
	for cue in ["move:start", "move:active", "projectile:spawn", "super:start", "super:beat", "hit", "block", "clash", "world:break", "dual:start", "dual:result", "stage:break", "stage:enter"]:
		Core.events.on(cue, governor.protect)
	Core.events.on("camera:cut", func(_e): _cut = true)
	Core.events.on("setting", _setting)
	Core.on_resize(_resize)
	set_hdr(true)

# copies the resolved picture, at another size, into tex.prev_color (only needed below full resolution)
const KEEP := """
#include <frame>
@group(1) @binding(0) var src : texture_2d<f32>;
@group(1) @binding(1) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (all(id.xy < textureDimensions(dst))) { textureStore(dst, id.xy, textureSampleLevel(src, sLinear, (vec2f(id.xy) + 0.5) * frame.res.zw, 0.0)); }
}
"""

func _setting(e: Dictionary) -> void:
	if e.get("key", "") == "hdr": set_hdr(bool(e.value))
	elif e.get("key", "") == "fx_intensity": fx.intensity = float(e.value)

func set_hdr(on: bool) -> void:
	_hdr_wanted = on
	if DisplayServer.window_is_hdr_output_supported(): DisplayServer.window_request_hdr_output(on)
	_read_display()

func _read_display() -> void:
	var p := 1.0
	if _hdr_wanted:
		if force_peak > 0.0: p = force_peak
		elif DisplayServer.window_is_hdr_output_supported() and DisplayServer.window_is_hdr_output_enabled():
			p = DisplayServer.window_get_output_max_linear_value()
	peak = maxf(1.0, p)
	hdr = peak > 1.0

func _resize(_w: int, _h: int) -> void:
	_s.clear()
	_color = RID()
	if Core.out_size == _out_size:
		_resized_only = true
		return
	_output_sets.clear()
	_out_size = Core.out_size
	var g := Core.gpu
	for t: RID in _res.get("all", []): g.free_rid(t)
	var w := _out_size.x; var h := _out_size.y
	var all: Array[RID] = []
	var make := func(label: String, size: Vector2i, mips := 1) -> RID:
		var t := g.texture("post." + label, { size = size, format = FORMAT, mips = mips })
		all.append(t)
		return t
	var half := Vector2i(maxi(1, w >> 1), maxi(1, h >> 1))
	var levels := clampi(int(floor(log(mini(half.x, half.y)) / log(2.0))) - 1, 2, 7)
	var quarter := Vector2i(maxi(1, w >> 2), maxi(1, h >> 2))
	var tiles := Vector2i(ceili(w / float(TILE)), ceili(h / float(TILE)))
	_res = { all = all, half = half, quarter = quarter, tiles = tiles, levels = levels }
	_res.hist = [make.call("historyA", _out_size), make.call("historyB", _out_size)]
	_res.blurred = make.call("motionBlur", _out_size)
	_res.tileA = make.call("tileA", tiles); _res.tileB = make.call("tileB", tiles)
	_res.down = make.call("bloomDown", half, levels); _res.up = make.call("bloomUp", half, levels - 1)
	for n in ["ext", "s1", "s2", "glare"]: _res[n] = make.call(n, quarter)
	# slices die with their textures
	var down_m: Array[RID] = []; var up_m: Array[RID] = []
	for i in levels: down_m.append(g.mip(_res.down, i))
	for i in levels - 1: up_m.append(g.mip(_res.up, i))
	_res.down_m = down_m; _res.up_m = up_m
	_history_valid = false

func update(_dt: float, real_dt: float) -> void:
	fx.update(real_dt)
	_read_display()

func _attacking(game: Node) -> bool:
	if not game.projectiles.is_empty() or not game.beams.is_empty() or game.state.clash != null: return true
	for player: Dictionary in game.state.players:
		if player.move != null or player.state in ["attack", "super", "cine", "charge"]: return true
	return false

func choose_scale() -> void:
	var now := Time.get_ticks_usec()
	var arena: Node = Core.mod.get("arena")
	var swapping: bool = arena != null and arena.has_method("holding_snapshot") and arena.holding_snapshot()
	governor.tick((now - _last_usec) / 1000.0 if _last_usec else 16.7,
		swapping or Core.mod.game.hitstop > 0.0 or fx.impact_drawing() >= 0 or _attacking(Core.mod.game))
	_last_usec = now

const OUTPUT_PASSES := ["downFirst", "down", "up", "extract", "streak1", "streak2", "glare", "neighbour"]
func _group(key: String, program: String, res: Array) -> RID:
	# The bloom chain, glare and neighbour tiles normally read only output-sized
	# textures. With no TAA or motion blur the first pass can read raw scene colour.
	var cache := _output_sets if program in OUTPUT_PASSES and not key.ends_with("_raw") else _s
	var s: RID = cache.get(key, RID())
	if not s.is_valid():
		s = Core.gpu.bind(_p[program], 1, res)
		cache[key] = s
	return s

func _run(key: String, program: String, res: Array, size: Vector2i) -> void:
	Core.gpu.dispatch_size(_p[program], [_group(key, program, res)], size.x, size.y)

# Camera cuts bypass motion blur. Both TAA histories can become the
# input on the first super, so bind their three consumers during warmup.
func _finish_input(key: String, src: RID) -> Dictionary:
	if _finish_sets.has(key): return _finish_sets[key]
	var t := Core.tex
	var up: Array[RID] = _res.up_m
	_finish_sets[key] = {
		first = _group("bloom_first_" + key, "downFirst", [_ubo_bloom, src, null, _res.down_m[0]]),
		extract = _group("ext_" + key, "extract", [_ubo_bloom, src, null, _res.ext]),
		out = _group("out_" + key, "composite", [_ubo_out, src, up[0], up[mini(1, up.size() - 1)], _res.glare, t.distortion, t.lin_depth, t.normal, t.out])
	}
	return _finish_sets[key]

func encode() -> void:
	var g := Core.gpu; var t := Core.tex
	if _color != t.color:
		_color = t.color; _s.clear(); _finish_sets.clear()
		if Core.toggles.taa:
			for i in 2: _finish_input("h%d" % i, _res.hist[i])
		else: _finish_input("raw", _color)
		if Core.toggles.motion_blur: _finish_input("mb", _res.blurred)
	var size := Core.size; var out := _out_size
	var native := size == out
	var cut := _cut or (Core.reset_history and not _resized_only)
	_resized_only = false; _cut = false

	# ---- temporal anti-aliasing and upsampling
	var src: RID = _color; var src_key := "raw"
	if Core.toggles.taa:
		_index ^= 1
		var reset := cut or not _history_valid
		if reset: history_resets += 1
		g.write(_ubo_taa, PackedFloat32Array([1.0 if reset else 0.0, out.x / float(size.x), out.y / float(size.y), 0.0]))
		g.mark("post.taa")
		_run("taa%d" % _index, "taa", [_ubo_taa, _color, t.motion, t.lin_depth, _res.hist[1 - _index], _res.hist[_index]], out)
		src = _res.hist[_index]; src_key = "h%d" % _index
		_history_valid = true
	else: _history_valid = false

	# the screen-space GI reads this next frame
	g.mark("post.keep")
	if native and src_key != "raw": g.rd.texture_copy(src, t.prev_color, Vector3.ZERO, Vector3.ZERO, Vector3(size.x, size.y, 1), 0, 0, 0, 0)
	else: _run("keep_" + src_key, "keep", [src, t.prev_color], size)

	# ---- motion blur (nothing to blur across a cut)
	if Core.toggles.motion_blur and not cut:
		g.mark("post.motion_blur")
		_run("mb_tile", "tile", [t.motion, null, null, null, _res.tileA], _res.tiles)
		_run("mb_neigh", "neighbour", [null, _res.tileA, null, null, _res.tileB], _res.tiles)
		_run("mb_" + src_key, "gather", [t.motion, _res.tileB, t.lin_depth, src, _res.blurred], out)
		src = _res.blurred; src_key = "mb"

	# ---- bloom and glare
	# Fully opaque impact drawings use the ungraded image for their outlines.
	# Save the entire bloom chain unless some of the normal scene will show.
	var inputs := _finish_input(src_key, src)
	var kick := fx.write(_f)
	var bloom: bool = Core.toggles.bloom and _f[20] < 1.0
	if bloom:
		g.mark("post.bloom")
		g.write(_ubo_bloom, PackedFloat32Array([Core.exposure, 0, 0, 0]))
		var half: Vector2i = _res.half; var levels: int = _res.levels
		var down: Array[RID] = _res.down_m; var up: Array[RID] = _res.up_m
		g.dispatch_size(_p.downFirst, [inputs.first], half.x, half.y)
		for i in range(1, levels):
			_run("bloom_down%d" % i, "down", [_ubo_bloom, down[i - 1], null, down[i]], Vector2i(maxi(1, half.x >> i), maxi(1, half.y >> i)))
		for i in range(levels - 2, -1, -1):
			_run("bloom_up%d" % i, "up", [_ubo_bloom, down[levels - 1] if i == levels - 2 else up[i + 1], down[i], up[i]], Vector2i(maxi(1, half.x >> i), maxi(1, half.y >> i)))
		var q: Vector2i = _res.quarter
		g.dispatch_size(_p.extract, [inputs.extract], q.x, q.y)
		_run("streak1", "streak1", [null, _res.ext, null, _res.s1], q)
		_run("streak2", "streak2", [null, _res.s1, null, _res.s2], q)
		_run("glare", "glare", [null, _res.s2, _res.ext, _res.glare], q)

	# ---- composite
	g.mark("post.composite")
	_f[0] = kick; _f[1] = 1.0; _f[2] = bloom_strength * (1.0 - 0.75 * fx.quiet) if bloom else 0.0; _f[3] = SHARPEN if Core.toggles.taa else 0.0
	_f[4] = peak; _f[5] = 1.0 if hdr else 0.0; _f[6] = grain; _f[7] = 0.0
	g.write(_ubo_out, _f)
	g.dispatch_size(_p.composite, [inputs.out], out.x, out.y)
	g.mark("~")
