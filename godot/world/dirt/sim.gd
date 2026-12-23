extends RefCounted
## CPU side of the dirt: collects stamps, emitters and forces for the frame, decides what needs to run, serves height queries.

const Passes := preload("passes.gd")
const Wind := preload("res://world/wind.gd")
const Pieces := preload("pieces.gd")

const STAMP := { crater = 0, trench = 1, scuff = 2, blast = 3, footprint = 4 }
enum { GRIT, CLOD, ROCK }
const SPLASH_UP := 133.0                             # braking of the splash on the way up: shared.wgsl SPLASH_G, LOB_G
const LOB_UP := 90.0
const LOB_DOWN := 20.0
const SHARE := [0.3, 0.64, 0.06]                    # how a stamp's ejected volume splits over the classes
const AWAKE := 46.0                                 # seconds a dug area keeps being simulated (heal time)
const GRIT_LIFE := 45.0                             # no grain lives longer than this after it was thrown
const SLIDE_BUSY := 4.0                             # loose soil is still pouring this long after a stamp: four iterations, then one

var gpu := Passes.new()
var pieces := Pieces.new()
var stage := 0
var _shelf: Array = [null, null]               # per stage: what the CPU knows of the ground that is not being played
var heal := 1.0
var live := { grit = 0, clod = 3072, rock = 64, lumps = 0 }
var time := 1.0

# GPU readbacks replace the full strip. Shelved and rest-height strips stay immutable.
var _rest_strip := PackedFloat32Array()
var _strip := PackedFloat32Array()
var _strip_x := (Passes.STRIP.col + 0.5) * Passes.CELL - 24.0
var _strip_z := (Passes.STRIP.row + 0.5) * Passes.CELL - 24.0
var _strip_step := 2.0 * Passes.CELL

var _stamps: Array[Dictionary] = []
var _emits: Array = [[], [], []]
var _forces: Array[Dictionary] = []
var lifts := {}                                     # key -> continuous force
var _cursor := [0, 0, 0]
var _frame := 0
var _need_reset := true
var _rect_until := 0.0
var _strip_pending := false
var _grit_until := 0.0
var _grit_used := 0
var grit_groups := 0
var _slide_until := 0.0
var _busy_until := 0.0
var _enabled := true
var _motion_until := 0.0              # debris thrown or pushed just now may still be rolling
var _again: Array = []                              # [time, centre, radius]: loose soil keeps sliding after the stamp

func setup() -> void:
	gpu.setup()
	pieces.setup(gpu.B.stage)
	_bake_strip()
	_strip = _rest_strip
	gpu.on_strip = func(data: PackedFloat32Array) -> void: _strip = data
	gpu.on_args = func(a: PackedInt32Array) -> void:
		live.grit = a[1] + a[6] + a[11]
		live.clod = a[16] + a[21] + a[26]
		live.rock = a[31] + a[36] + a[41] + a[46]
		live.lumps = a[51]
		gpu.clod_casters = a[50] + 300             # margin for lumps that appear before the next read-back

func _bake_strip() -> void:
	_rest_strip.resize(Passes.STRIP.w * Passes.STRIP.h)
	for j in Passes.STRIP.h:
		for i in Passes.STRIP.w: _rest_strip[j * Passes.STRIP.w + i] = Terrain.base_height(_strip_x + i * _strip_step, _strip_z + j * _strip_step)

## A crack segment: opens in the height field, glows if hot, stays.
func fissure(a: Vector2, b: Vector2, width: float, depth: float, heat: float) -> void:
	gpu.marks.segment(a, b, width, depth, heat, fposmod(a.x * 5.7 + a.y * 3.3, 37.0))
	_rect_until = time + AWAKE
	var mid := (a + b) * 0.5
	Core.casters.invalidate(Vector3(mid.x, 0, mid.y), a.distance_to(b) * 0.5 + width * 3.0)

## The other arena (stage 1: black glass) or back. Height, marks and everything lying around are kept per stage.
func set_stage(to: int) -> void:
	to = clampi(to, 0, 1)
	if to == stage: return
	if _need_reset: gpu.reset(); _need_reset = false
	_shelf[stage] = { strip = _strip, pieces = pieces.items, rect = _rect_until - time }
	gpu.switch_stage(stage, to)
	var was: Variant = _shelf[to]
	_clear_queues(); lifts.clear(); _again.clear()
	_grit_until = 0.0; _slide_until = 0.0; _busy_until = time + 1.0
	if was == null:
		_strip = _rest_strip; pieces.restore([[], [], [], [], []]); _rect_until = 0.0
	else:
		_strip = was.strip; pieces.restore(was.pieces); _rect_until = time + maxf(was.rect, 2.0); _strip_pending = true
	stage = to
	_stage_uniform()
	Core.casters.invalidate(Vector3.ZERO, 24.0)

func _stage_uniform() -> void:
	Core.gpu.write(gpu.B.stage, PackedFloat32Array([stage, pieces.heat_scale, 0, 0]))

## stamp({type, x, z, radius, depth, x1?, z1?, rim, heat, damp, rate, limit}) -> index for emitters, or -1 when full
func stamp(s: Dictionary) -> int:
	if _stamps.size() >= Passes.MAX_STAMPS: return -1
	_stamps.append(s)
	var a := Vector2(s.x, s.z); var b := Vector2(s.x1, s.z1) if s.type == "trench" or s.type == "scuff" else a
	var mid := (a + b) * 0.5
	var c := Vector3(mid.x, 0, mid.y); var r: float = a.distance_to(b) * 0.5 + s.radius * 2.5
	Core.casters.invalidate(c, r)
	pieces.settle(mid, r)
	if _again.size() < 16: _again.append([time + 1.2, c, r])
	return _stamps.size() - 1

## emit(GRIT, {kind, pos, radius, dir, speed, end, count, stamp, heat, damp, spread})
func emit(cls: int, o: Dictionary) -> void:
	if _emits[cls].size() >= Passes.MAX_EMIT or o.count < 1: return
	var e := o.duplicate(); e.count = roundi(o.count)
	_emits[cls].append(e)

## One-shot impulse: {pos, radius, strength, up, dir?}
func force(o: Dictionary) -> void:
	if _forces.size() < Passes.MAX_FORCES: _forces.append(o)

## Levitation that lasts until unlift(key) or the duration runs out.
func lift(key: String, o: Dictionary) -> void:
	var l := { strength = 0.0, up = 1.0, radius = 2.4, age = 0.0, duration = 30.0 }
	l.merge(o, true)
	lifts[key] = l

func unlift(key: String) -> void: lifts.erase(key)

## Whether anything of the dirt moved by itself this frame: otherwise the motion pass stays off and costs nothing.
func in_motion() -> bool:
	return Core.toggles.dirt and Core.time.dt > 0.0 and (time < _motion_until or pieces.moving())

func ground_height(x: float, z: float) -> float:
	if not Core.toggles.dirt: return Terrain.base_height(x, z)
	var u := (x - _strip_x) / _strip_step; var v := (z - _strip_z) / _strip_step
	var i := floori(u); var j := floori(v)
	var w: int = Passes.STRIP.w
	if i < 0 or j < 0 or i >= w - 1 or j >= Passes.STRIP.h - 1: return Terrain.base_height(x, z)
	var fu := u - i; var fv := v - j; var k := j * w + i
	return lerpf(lerpf(_strip[k], _strip[k + 1], fu), lerpf(_strip[k + w], _strip[k + w + 1], fu), fv)

func _clear_queues() -> void:
	_stamps.clear(); _emits = [[], [], []]; _forces.clear()

func reset() -> void:
	_need_reset = true
	_clear_queues(); lifts.clear(); _again.clear()
	gpu.marks.reset(); pieces.reset(); gpu.forget_stages(); _shelf = [null, null]
	stage = 0; _stage_uniform()
	_rect_until = 0.0; _grit_until = 0.0; _slide_until = 0.0; _busy_until = 0.0; _motion_until = 0.0
	_strip = _rest_strip
	gpu.generation += 1
	live = { grit = 0, clod = 3072, rock = 64, lumps = 0 }
	gpu.clod_casters = 3072
	Core.casters.invalidate(Vector3.ZERO, 24.0)

func _set_casters(on: bool) -> void:
	for c in gpu.casters: c.visible = on
	pieces.set_visible(on)

var peak_cpu_ms := 0.0               # the slowest frame of the CPU side so far (bench.gd reads and clears it)

## The 'sim' phase.
func run() -> void:
	var t0 := Time.get_ticks_usec()
	_step()
	peak_cpu_ms = maxf(peak_cpu_ms, (Time.get_ticks_usec() - t0) / 1000.0)

func _step() -> void:
	var on: bool = Core.toggles.dirt
	if on != _enabled:
		_enabled = on
		_set_casters(on)
		if _need_reset: gpu.reset(); _need_reset = false
		gpu.publish(on)
		if on: gpu.marks.show()
		else: gpu.marks.hide()
		gpu.generation += 1
		_strip_pending = on
		Core.casters.invalidate(Vector3.ZERO, 24.0)
	if not on:
		_clear_queues(); lifts.clear(); gpu.marks.clear_queues()
		return
	var dt := minf(Core.time.dt, 1.0 / 30.0)
	time += dt
	_frame += 1
	if _need_reset: gpu.reset(); _need_reset = false
	for k in range(_again.size() - 1, -1, -1):
		if time >= _again[k][0]: Core.casters.invalidate(_again[k][1], _again[k][2]); _again.remove_at(k)

	# ---- forces: one-shot impulses, then the continuous lifts
	var all: Array[Dictionary] = _forces.duplicate()
	for key: String in lifts.keys():
		var l: Dictionary = lifts[key]
		l.age += dt
		if l.age > l.duration: lifts.erase(key); continue
		if l.has("follow"):
			var p: Variant = l.follow.call()
			if p != null: l.pos = p
		l.strength = minf(1.0, 0.3 + l.age / 0.35)
		if all.size() < Passes.MAX_FORCES: all.append(l)
	if not all.is_empty():
		var f := PackedFloat32Array(); f.resize(all.size() * 12)
		for k in all.size():
			var o: Dictionary = all[k]; var p: Vector3 = o.pos; var i: int = k * 12
			var d: Vector3 = o.dir if o.get("dir") != null else Vector3.ZERO
			f[i] = p.x; f[i + 1] = p.y; f[i + 2] = p.z; f[i + 3] = o.radius
			f[i + 4] = d.x; f[i + 5] = d.y; f[i + 6] = d.z; f[i + 7] = o.strength
			f[i + 8] = o.get("type", 1 if o.get("dir") != null else 0) if not o.has("age") else 2.0; f[i + 9] = o.get("up", 0.0)
		Core.gpu.write(gpu.B.forces, f)

	# ---- stamps
	if not _stamps.is_empty():
		var f := PackedFloat32Array(); f.resize(_stamps.size() * 16)
		for k in _stamps.size():
			var s: Dictionary = _stamps[k]; var i: int = k * 16
			var values := [s.x, s.z, s.radius, s.depth, s.get("x1", s.x), s.get("z1", s.z), STAMP[s.type], s.get("rim", 0.4), s.get("heat", 0.0), s.get("damp", 1.0),
				s.get("seed", fposmod(s.x * 17.3 + s.z * 9.1 + time * 3.7, 40.0)), s.get("rate", 9.0), s.get("limit", 0.22)]
			for n in values.size(): f[i + n] = values[n]
		Core.gpu.write(gpu.B.stamps, f)
		_rect_until = time + AWAKE
		_slide_until = time + SLIDE_BUSY

	# ---- emitters. Volume per grain = class share of the stamp's ejecta / grains of that class for that stamp.
	var counts := {}
	for c in 3:
		for e: Dictionary in _emits[c]:
			var s: int = e.get("stamp", -1)
			if s >= 0: (counts.get_or_add(s, [0, 0, 0]) as Array)[c] += e.count
	var totals := [0, 0, 0]
	var rings := [Passes.GRIT_RING, Passes.CLOD_RING, Passes.ROCK_RING]
	for c in 3:
		if _emits[c].is_empty(): continue
		var f := PackedFloat32Array(); f.resize(Passes.MAX_EMIT * 20)
		var ints: Array = []
		for k in _emits[c].size():
			var e: Dictionary = _emits[c][k]; var i: int = k * 20
			var count: int = clampi(e.count, 0, rings[c] - totals[c])
			var frac := 0.0; var st := 255
			var n: Variant = counts.get(e.get("stamp", -1))
			if n != null and n[c] > 0:
				var present := 0.0
				for q in 3:
					if n[q] > 0: present += SHARE[q]
				frac = SHARE[c] / present / n[c]
				st = e.stamp
			var p: Vector3 = e.pos
			var d: Vector3 = e.dir if e.get("dir") != null else Vector3.ZERO
			var q: Vector3 = e.get("end", Vector3.ZERO)
			var values := [p.x, p.y, p.z, e.get("radius", 0.2), d.x, d.y, d.z, e.get("speed", 2.0), q.x, q.y, q.z, 0.0]
			for m in values.size(): f[i + m] = values[m]
			f[i + 16] = frac; f[i + 17] = e.get("heat", 0.0); f[i + 18] = e.get("damp", 0.5); f[i + 19] = e.get("spread", fposmod(k * 1.7 + time * 5.0, 6.0))
			ints.append([i * 4 + 48, totals[c], count, e.kind, st])
			totals[c] += count
		var bytes := f.to_byte_array()
		for n: Array in ints:
			for m in 4: bytes.encode_u32(n[0] + m * 4, n[m + 1])
		Core.gpu.write(gpu.B["emit%d" % c], bytes)

	# Only the contiguous tail of the emission ring can contain grains
	# since the last reset. Keep the full space where clods can split.
	if time >= _grit_until: _grit_used = 0
	_grit_used = mini(Passes.GRIT_RING, _grit_used + totals[0])
	if totals[0] > 0 or totals[1] > 0: _grit_until = time + GRIT_LIFE
	grit_groups = ceili((_grit_used + Passes.GRIT - Passes.GRIT_RING) / 64.0) if time < _grit_until else 0
	if totals[1] > 0 or not all.is_empty() or not _stamps.is_empty(): _busy_until = time + 0.5
	if totals[0] > 0 or totals[1] > 0 or totals[2] > 0 or not all.is_empty(): _motion_until = time + 8.0
	var u := PackedByteArray(); u.resize(64)
	var words := [int(time * 1000.0), _stamps.size(), all.size(), 0, 0, _frame, _cursor[0], totals[0], _cursor[1], totals[1], _cursor[2], totals[2]]
	for k in words.size(): u.encode_u32(k * 4, words[k])
	u.encode_float(12, heal); u.encode_float(16, dt)
	var wind := Wind.at(Vector3(0, 1, 0))
	u.encode_float(48, wind.x); u.encode_float(52, wind.z)
	Core.gpu.write(gpu.B.sim, u)

	Core.gpu.mark("dirt.marks")
	gpu.marks.run(dt)
	# Cooling is common to all the slabs, including the ones already at rest.
	var heat := pieces.heat_scale
	pieces.update(dt)
	if heat != pieces.heat_scale: _stage_uniform()

	Core.gpu.mark("dirt.ground")
	if time < _rect_until:
		if not _stamps.is_empty(): _strip_pending = true
		# a wanted copy is made even while the game is paused
		var strip := _strip_pending or (dt > 0.0 and _frame % 6 == 0)
		if strip: _strip_pending = false
		gpu.ground(_stamps.size(), 0 if dt <= 0.0 else (4 if time < _slide_until else 1), strip)
	elif _strip_pending:
		_strip_pending = false
		gpu.ground(0, 0, true)

	Core.gpu.mark("dirt.grains")
	var busy: bool = time < _busy_until or live.lumps > 0
	gpu.grains(totals, grit_groups, busy, _frame % 2 == 0)

	for c in 3: _cursor[c] = (_cursor[c] + totals[c]) % rings[c]
	_clear_queues()
