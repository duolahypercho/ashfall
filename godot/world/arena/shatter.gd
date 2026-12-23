extends RefCounted
## The change of stage on screen. stage:break takes a snapshot of the last picture and breaks it like glass. While the glass still
## covers everything the arena swaps the place behind it, so the new one shows through the gaps; stage:enter lets the last pieces fall. The panes are built once; a change allocates nothing.

const SWITCH_AT := 0.28          # share of the break after which the glass covers the whole picture
const FLASH_AT := 0.47
const FLASH := [0.55, 1.0, 0.6, 0.25]       # one value per frame: the whole burst is four frames

var active := false
var switch_stage := Callable()      # (stage) -> void
var _from := 0
var _to := 0
var _switched := false
var _flash := -1                   # frame of the burst, -1 before it
var _t := 0.0
var _dur := 0.83
var _after := -1.0
var _centre := Vector2.ZERO
var _pos := Vector3.ZERO
var _take := false
var _verts := 0
var _ubo: RID
var _buf: RID
var _shot: RID
var _set: RID
var _set_light: RID
var _shards: Gpu.Program
var _light: Gpu.Program
var _pass := {}
var _bend := {}
var _edges: Gpu.Program
var _set_edges: RID
var _ubytes := PackedByteArray()

func setup() -> void:
	var g := Core.gpu
	_ubo = g.buffer("arena shatter", 32, "uniform")
	_ubytes.resize(32)
	var data := _panes()
	_verts = data.size() / 8
	_buf = g.buffer("arena panes", data)
	_shards = g.render("res://world/arena/shatter.wgsl", "vs", "fs", { blend = "alpha" })
	_light = g.render("res://world/arena/shatter.wgsl", "lightVs", "lightFs", { blend = "alpha" })
	_edges = g.render("res://world/arena/shatter.wgsl", "vs", "refractFs", { blend = "add" })
	Core.on_resize(func(w: int, h: int) -> void:
		g.free_rid(_shot)
		_shot = g.texture("arena old picture", { size = [w, h], format = "rgba16float", usage = "sampled" })
		_set = g.bind(_shards, 1, [_ubo, _shot, _buf])
		_set_light = g.bind(_light, 1, [_ubo])
		_set_edges = g.bind(_edges, 1, [_ubo, null, _buf])
		if active: stop())
	Core.add_pass("sim", "arena.snapshot", _snapshot, -100)
	_pass = Core.add_pass("transparent", "arena.shatter", _draw, 200)
	_pass.enabled = false
	_bend = Core.add_pass("distortion", "arena.refract", _refract, 200)
	_bend.enabled = false

## Compile the pipelines while nothing is happening.
func warm() -> void:
	var g := Core.gpu
	for p in [_shards, _light]: g.pipeline_for(p, Core.fb.color)
	g.pipeline_for(_edges, Core.fb.distortion)

# A broken-glass web around the origin: radial cracks and uneven rings, neighbours sharing their corners.
func _panes() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new(); rng.seed = 33
	var radii := [0.0, 0.055, 0.12, 0.21, 0.33, 0.49, 0.68, 0.91, 1.19, 1.55, 2.0, 2.7]
	const SECT := 19
	var pts := []
	for i in radii.size():
		var ring := PackedVector2Array()
		var gap: float = (radii[i] - radii[maxi(0, i - 1)])
		for j in SECT:
			var a: float = (j + rng.randf_range(-0.34, 0.34)) / SECT * TAU + i * 0.045
			var r: float = radii[i] + (rng.randf_range(-0.3, 0.3) * gap if i > 0 else 0.0)
			ring.append(Vector2(cos(a), sin(a)) * r)
		pts.append(ring)
	var out := PackedFloat32Array()
	var add := func(poly: Array) -> void:
		var c := Vector2.ZERO
		for q: Vector2 in poly: c += q / poly.size()
		var r1 := rng.randf(); var r2 := rng.randf()
		for k in poly.size():
			var a: Vector2 = poly[k]; var b: Vector2 = poly[(k + 1) % poly.size()]
			if a.distance_squared_to(b) < 1e-8: continue
			for v: Array in [[c, 1.0], [a, 0.0], [b, 0.0]]:
				out.append_array([v[0].x, v[0].y, c.x, c.y, r1, r2, v[1], c.length()])
	for i in radii.size() - 1:
		for j in SECT:
			var k := (j + 1) % SECT
			var a: Vector2 = pts[i][j]; var b: Vector2 = pts[i + 1][j]; var c: Vector2 = pts[i + 1][k]; var d: Vector2 = pts[i][k]
			if i == 0: add.call([Vector2.ZERO, b, c])
			elif rng.randf() < 0.4:
				add.call([a, b, c]); add.call([a, c, d])
			else: add.call([a, b, c, d])
	return out

func start(pos: Vector3, dur: float, from: int, to: int) -> void:
	active = true; _take = true; _t = 0.0; _after = -1.0; _dur = clampf(dur, 0.3, 3.0); _pos = pos
	_from = from; _to = to; _switched = false; _flash = -1
	_pass.enabled = true; _bend.enabled = true

func enter() -> void:
	if active: _after = 0.0

func stop() -> void:
	active = false; _take = false
	_pass.enabled = false; _bend.enabled = false

## True while pieces of the old picture still cover a good part of the frame.
func covering() -> bool: return active and _after < 0.7

func update(real_dt: float) -> void:
	if not active: return
	_t += real_dt
	if _after >= 0.0:
		_after += real_dt
		if _after > 1.1: stop(); return
	elif _t > _dur + 3.0:                          # nobody came through: back to the place we were in
		stop(); switch_stage.call(_from); return
	var u := _t / _dur
	if not _switched and u >= SWITCH_AT: _switched = true; switch_stage.call(_to)
	if _flash >= 0 or u >= FLASH_AT: _flash += 1
	var burst: float = FLASH[_flash] if _flash >= 0 and _flash < FLASH.size() else 0.0
	var size := Vector2(Core.size)
	var aspect := size.x / size.y
	if _take:
		var cam := Core.camera
		var c := Vector2(0, 0)
		if not cam.is_position_behind(_pos):
			var s := cam.unproject_position(_pos) / size
			c = Vector2((s.x - 0.5) * aspect, 0.5 - s.y).clamp(Vector2(-aspect * 0.35, -0.3), Vector2(aspect * 0.35, 0.3))
		_centre = c
	_ubytes.encode_float(0, _centre.x); _ubytes.encode_float(4, _centre.y); _ubytes.encode_float(8, _t); _ubytes.encode_float(12, _dur)
	_ubytes.encode_float(16, maxf(0.0, _after)); _ubytes.encode_float(20, aspect); _ubytes.encode_float(24, burst)
	Core.gpu.write(_ubo, _ubytes)

# the last finished picture, before this frame draws over it
func _snapshot() -> void:
	if not _take: return
	_take = false
	Core.gpu.rd.texture_copy(Core.tex.prev_color, _shot, Vector3.ZERO, Vector3.ZERO, Vector3(Core.size.x, Core.size.y, 1), 0, 0, 0, 0)

func _draw(l: int, fb: RID) -> void:
	var g := Core.gpu
	g.draw(l, _shards, fb, [_set], _verts)
	g.draw(l, _light, fb, [_set_light])

func _refract(l: int, fb: RID) -> void:
	Core.gpu.draw(l, _edges, fb, [_set_edges], _verts)
