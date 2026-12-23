extends RefCounted
## Shared plumbing: pooled shape instances (one-shots animate on the GPU, live ones are rewritten each frame), ribbon segments,
## ground decals, distortion shapes and lights. Everything is preallocated.

const Styles := preload("styles.gd")

enum { STAR, CORE, RING, SHARD, PLATE, SLASH, ORB, NEEDLE, PETALS, SLICES, GLOW, CONVERGE, SPEAR, TONGUE, FEATHER, ROCK, CRYSTAL, FLAKE, CLOUD, JADE, COIN, SYMBOL, ROCKET, BULLET, MUZZLE, WINDBLADE, SMOKE, TORNADO, WALL, REEL, STAFF, SWOOSH, STANCE, CARTRIDGE, PETALSOFT, CARD }
enum { CAM, AXIS, PLANE, FLAT, UPRIGHT }
enum { R_BOLT, R_TRAIL, R_ENERGY, R_STREAK, R_FIRE, R_SILK, R_LASER, R_WIND, R_SMOKE }

const INST := 32            # floats per shape instance
const SEG := 20             # floats per ribbon segment
const DECAL := 12
const LIGHT_GAIN := 0.3
const MAX_LIGHTS := 24
const NEUTRAL := 2

class Spec extends RefCounted:
	var kind := 0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var dir := Vector3.RIGHT
	var life := 0.2
	var delay := 0.0
	var age := 0.0              # live shapes only
	var sx0 := 0.5; var sy0 := 0.5; var sx1 := 0.5; var sy1 := 0.5
	var ang := 0.0; var spin := 0.0; var drag := 0.0; var grav := 0.0
	var pal := 0
	var k := 1.0
	var p0 := 0.0; var p1 := 0.0; var p2 := 0.0
	var alpha := 1.0; var pull := 0.0; var fade := 0.0
	var face := 0
	var seed := 0.0

	func size(a: float, b := -1.0) -> void:
		sx0 = a; sy0 = a; sx1 = a if b < 0.0 else b; sy1 = sx1

	func box(x0: float, y0: float, x1: float, y1: float) -> void:
		sx0 = x0; sy0 = y0; sx1 = x1; sy1 = y1

## A buffer of shape instances. `add` hands out the same Spec object every time; it is written when the next one is asked for
## or at flush(), so a caller only sets fields.
class Batch extends RefCounted:
	static var clock := 0.0        # seconds the picture has run (energy.gd): born-at of every one-shot, see overBody() in fx.wgsl
	var cap := 0
	var ring := false                  # true: one-shots that live until their own death; false: rebuilt every frame
	var data := PackedFloat32Array()
	var buffer := RID()
	var count := 0                     # instances to draw
	var head := 0
	var lo := 1 << 30; var hi := 0     # dirty range
	var last_death := -1.0
	var spec := Spec.new()
	var _open := false
	var _fresh := PackedInt32Array()

	func _init(n: int, is_ring: bool, name: String) -> void:
		cap = n; ring = is_ring
		data.resize(n * INST)
		buffer = Core.gpu.buffer(name, data.size() * 4)

	func add(kind: int, pos: Vector3, life: float, pal: int) -> Spec:
		commit()
		var s := spec
		s.kind = kind; s.pos = pos; s.vel = Vector3.ZERO; s.dir = Vector3.RIGHT; s.life = life; s.delay = 0.0; s.age = 0.0
		s.sx0 = 0.5; s.sy0 = 0.5; s.sx1 = 0.5; s.sy1 = 0.5; s.ang = 0.0; s.spin = 0.0; s.drag = 0.0; s.grav = 0.0
		s.pal = pal; s.k = 1.0; s.p0 = 0.0; s.p1 = 0.0; s.p2 = 0.0; s.alpha = 1.0; s.pull = 0.0; s.fade = 0.0; s.face = 0; s.seed = randf()
		_open = true
		return s

	func commit() -> void:
		if not _open: return
		_open = false
		var i := 0
		if ring:
			i = head; head = (head + 1) % cap; count = maxi(count, i + 1)
			_fresh.append(i)
		else:
			if count >= cap: return
			i = count; count += 1
		var s := spec; var o := i * INST; var d := data
		d[o] = s.pos.x; d[o + 1] = s.pos.y; d[o + 2] = s.pos.z; d[o + 3] = s.kind
		d[o + 4] = s.vel.x; d[o + 5] = s.vel.y; d[o + 6] = s.vel.z; d[o + 7] = s.delay if ring else Core.time.game - s.age
		d[o + 8] = s.dir.x; d[o + 9] = s.dir.y; d[o + 10] = s.dir.z; d[o + 11] = s.life
		d[o + 12] = s.sx0; d[o + 13] = s.sy0; d[o + 14] = s.sx1; d[o + 15] = s.sy1
		d[o + 16] = s.ang; d[o + 17] = s.spin; d[o + 18] = s.drag; d[o + 19] = s.grav
		d[o + 20] = s.pal; d[o + 21] = s.k; d[o + 22] = s.p0; d[o + 23] = s.p1
		d[o + 24] = s.alpha; d[o + 25] = s.pull; d[o + 26] = s.p2; d[o + 27] = s.fade
		d[o + 28] = s.face; d[o + 29] = s.seed
		d[o + 30] = s.delay if ring else 0.0; d[o + 31] = 0.0 if ring else 1.0      # born on the picture's clock; 1 = rewritten every frame
		lo = mini(lo, i); hi = maxi(hi, i + 1)

	func flush() -> void:
		commit()
		# one-shots are born on the frame that first draws them, whenever their event fired
		for i in _fresh:
			var o := i * INST
			data[o + 7] += Core.time.game
			data[o + 30] += clock
			last_death = maxf(last_death, data[o + 7] + data[o + 11])
		_fresh.clear()
		if ring and Core.time.game > last_death: count = 0; head = 0
		if hi > lo: Core.gpu.write(buffer, data.slice(lo * INST, hi * INST), lo * INST * 4)
		lo = 1 << 30; hi = 0

	func begin_frame() -> void:
		if not ring: count = 0

	func clear() -> void:
		_open = false; _fresh.clear(); count = 0; head = 0; last_death = -1.0
		data.fill(0.0); lo = 0; hi = cap

class Segments extends RefCounted:
	var cap := 0
	var data := PackedFloat32Array()
	var buffer := RID()
	var count := 0
	var style := 0; var pal := 0; var k := 1.0; var seed := 0.0
	var _has := false
	var _l := Vector3.ZERO; var _r := Vector3.ZERO; var _u := 0.0; var _a := 1.0

	func _init(n: int) -> void:
		cap = n
		data.resize(n * SEG)
		buffer = Core.gpu.buffer("energy.ribbons", data.size() * 4)

	func begin(s: int, p: int, intensity := 1.0, sd := 0.0) -> void:
		style = s; pal = p; k = intensity; seed = sd; _has = false

	## Next cross section: inner and outer edge, u along the ribbon, alpha.
	func edge(inner: Vector3, outer: Vector3, u: float, a := 1.0) -> void:
		if _has and count < cap:
			var o := count * SEG; var d := data
			count += 1
			d[o] = _l.x; d[o + 1] = _l.y; d[o + 2] = _l.z; d[o + 3] = _u
			d[o + 4] = _r.x; d[o + 5] = _r.y; d[o + 6] = _r.z; d[o + 7] = u
			d[o + 8] = inner.x; d[o + 9] = inner.y; d[o + 10] = inner.z; d[o + 11] = _a
			d[o + 12] = outer.x; d[o + 13] = outer.y; d[o + 14] = outer.z; d[o + 15] = a
			d[o + 16] = style; d[o + 17] = pal; d[o + 18] = k; d[o + 19] = seed
		_l = inner; _r = outer; _u = u; _a = a; _has = true

	## Camera-facing polyline through pts[0..n-1]; width in metres goes from w0 to w1, swollen by `belly` in the middle.
	func line(eye: Vector3, pts: PackedVector3Array, n: int, w0: float, w1: float, a := 1.0, belly := 0.0) -> void:
		_has = false
		for i in n:
			var p := pts[i]; var u := i / float(n - 1)
			var t := pts[mini(n - 1, i + 1)] - pts[maxi(0, i - 1)]
			var side := t.cross(eye - p).normalized() * (lerpf(w0, w1, u) * (1.0 + belly * sin(PI * (0.1 + u * 0.85))) * 0.5)
			edge(p - side, p + side, u, a)

	func flush() -> void:
		if count: Core.gpu.write(buffer, data.slice(0, count * SEG))

class Decals extends RefCounted:
	const MAX := 40
	const SEGMENTS := 48
	const RINGS := 14
	var data := PackedFloat32Array()
	var buffer := RID()
	var indices := RID()
	var count := 0
	var _head := 0
	var _used := 0
	var _fresh := 0
	var _next_death := INF
	var _draw := PackedFloat32Array()
	var _frame_time := PackedFloat32Array([0.0])

	func _init() -> void:
		data.resize(MAX * DECAL)
		_draw.resize(data.size())
		var g := Core.gpu
		buffer = g.buffer("energy.decals", data.size() * 4)
		# Share the four corners of neighbouring cells. Keep the two sides of
		# the radial seam separate, and the same winding and diagonal as before.
		var grid := PackedInt32Array()
		for y in RINGS:
			for x in SEGMENTS:
				var a := y * (SEGMENTS + 1) + x
				var b := a + SEGMENTS + 1
				grid.append(a); grid.append(a + 1); grid.append(b)
				grid.append(b); grid.append(a + 1); grid.append(b + 1)
		var ib := g.buffer("energy.decal_grid", grid, "index")
		indices = g.rd.index_array_create(ib, 0, grid.size())

	## kind 0 shockwave ring, 1 fissures (hot = seconds of glow), 2 frost field, 3 burning ground
	func add(kind: int, pos: Vector3, radius: float, life: float, pal: int, intensity := 1.0, hot := 1.2, r0 := 0.1, delay := 0.0) -> void:
		var o := _head * DECAL
		_used = maxi(_used, _head + 1)
		_head = (_head + 1) % MAX
		_fresh = mini(_fresh + 1, MAX)
		data[o] = pos.x; data[o + 1] = pos.z; data[o + 2] = r0; data[o + 3] = radius
		data[o + 4] = delay; data[o + 5] = life; data[o + 6] = randf(); data[o + 7] = kind
		data[o + 8] = pal; data[o + 9] = intensity; data[o + 10] = hot

	func flush() -> void:
		if _fresh == 0 and Core.time.game < _next_death: return
		# Keep the ring and alpha blending order. Compact only the GPU copy
		# on a spawn or expiry, so a long fissure cannot keep old rings drawing.
		for i in _fresh:
			var slot := (_head - 1 - i + MAX) % MAX
			data[slot * DECAL + 4] += Core.time.game
		_fresh = 0
		_next_death = INF
		count = 0
		_frame_time[0] = Core.time.game  # same precision as frame.time.x in the shader
		for i in _used:
			var o := i * DECAL
			var death := data[o + 4] + data[o + 5]
			if death <= _frame_time[0]: continue
			_next_death = minf(_next_death, death)
			for j in DECAL: _draw[count * DECAL + j] = data[o + j]
			count += 1
		if count: Core.gpu.write(buffer, _draw.slice(0, count * DECAL))
		else: clear()

	func clear() -> void:
		_head = 0; _used = 0; _fresh = 0; count = 0; _next_death = INF

var shots: Batch             # one-shot designed shapes
var live: Batch              # shapes that follow gameplay, rewritten every frame
var warp: Batch              # one-shot distortion
var warp_live: Batch
var ribbons: Segments
var decals: Decals
var lights: Array[Registries.Light] = []

var eye := Vector3.ZERO; var right := Vector3.RIGHT; var up := Vector3.UP; var fwd := Vector3.FORWARD

func _init() -> void:
	shots = Batch.new(768, true, "energy.shots")
	live = Batch.new(256, false, "energy.live")
	warp = Batch.new(64, true, "energy.warp")
	warp_live = Batch.new(32, false, "energy.warp_live")
	ribbons = Segments.new(1800)
	decals = Decals.new()

func view() -> void:
	var t := Core.camera.global_transform
	eye = t.origin; right = t.basis.x.normalized(); up = t.basis.y.normalized(); fwd = -t.basis.z.normalized()

## Screen-plane angle of a world direction.
func angle(d: Vector3) -> float: return atan2(d.dot(up), d.dot(right))
## World direction at a screen-plane angle.
func screen_dir(a: float) -> Vector3: return right * cos(a) + up * sin(a)
static func rnd(k := 1.0) -> float: return (randf() - 0.5) * 2.0 * k

# ---- shorthands ---------------------------------------------------------------------------

func core(pos: Vector3, size: float, life: float, pal: int, ang := 0.0, squash := 1.0, k := 1.0, pull := 0.6) -> Spec:
	var s := shots.add(CORE, pos, life, pal)
	s.ang = ang; s.box(size * 1.1, size * 1.1 * squash, size * 0.7, size * 0.5 * squash); s.k = k; s.pull = pull
	return s

func star(pos: Vector3, size: float, life: float, pal: int, ang := 0.0, spikes := 12, bias := 0.0, pull := 0.55) -> Spec:
	var s := shots.add(STAR, pos, life, pal)
	s.ang = ang; s.size(size * 0.78, size * 1.12); s.p0 = spikes; s.p1 = bias; s.pull = pull
	return s

## normal ZERO = facing the camera
func ring(pos: Vector3, size: float, life: float, pal: int, thick := 0.12, pull := 0.0, normal := Vector3.ZERO, squash := 1.0, ang := 0.0) -> Spec:
	var s := shots.add(RING, pos, life, pal)
	if normal != Vector3.ZERO: s.face = PLANE; s.dir = normal.normalized()
	s.ang = ang; s.box(size, size * squash, size, size * squash); s.p0 = thick; s.pull = pull
	return s

## A needle flying along vel, or lying along dir when vel is zero.
func needle(pos: Vector3, vel: Vector3, len: float, width: float, life: float, pal: int, drag := 8.0, pull := 0.4) -> Spec:
	var s := shots.add(NEEDLE, pos, life, pal)
	s.face = AXIS; s.vel = vel; s.dir = vel if vel != Vector3.ZERO else right; s.drag = drag
	s.box(len * 0.45, width, len, width * 0.55); s.pull = pull
	return s

## A tumbling piece (shard, rock, coin, feather ...): flies, slows, falls.
func piece(kind: int, pos: Vector3, vel: Vector3, size: float, life: float, pal: int, grav := 9.0, drag := 3.0) -> Spec:
	var s := shots.add(kind, pos, life, pal)
	s.vel = vel; s.drag = drag; s.grav = grav; s.size(size, size * 0.8); s.ang = randf() * TAU; s.spin = rnd(7.0); s.pull = 0.3
	if kind == SHARD:
		s.face = AXIS; s.dir = vel; s.box(size * 1.8, size * 0.55, size, size * 0.35)
	return s

func tongue(pos: Vector3, vel: Vector3, len0: float, len1: float, w0: float, w1: float, life: float, pal: int, drag := 2.0, pull := 0.0) -> Spec:
	var s := shots.add(TONGUE, pos, life, pal)
	s.face = AXIS; s.vel = vel; s.dir = vel; s.drag = drag; s.box(len0, w0, len1, w1); s.pull = pull
	return s

## Lens ripple (ring) or round shimmer.
func heat(pos: Vector3, size: float, life: float, strength: float, ripple := true) -> void:
	var s := warp.add(0, pos, life, 0)
	s.size(size); s.k = strength; s.p2 = 0.0 if ripple else 2.0

# ---- lights ----------------------------------------------------------------------------------

func _keep(l: Registries.Light) -> Registries.Light:
	for i in range(lights.size() - 1, -1, -1):
		if lights[i].dead or lights[i].age >= lights[i].life: lights.remove_at(i)
	if lights.size() >= MAX_LIGHTS:
		var k := 0
		for i in lights.size():
			if lights[i].life != INF: k = i; break
		lights[k].remove(); lights.remove_at(k)
	lights.append(l)
	return l

func flash(pos: Vector3, color: Vector3, intensity: float, reach: float, life: float, flicker := 0.0) -> Registries.Light:
	return _keep(Core.lights.add({ pos = pos, color = color, intensity = intensity * LIGHT_GAIN, reach = reach, life = life, size = 0.3, flicker = flicker }))

## A light the caller drives every frame and removes.
func hold(pos: Vector3, color: Vector3, intensity: float, reach: float, flicker := 0.25) -> Registries.Light:
	return _keep(Core.lights.add({ pos = pos, color = color, intensity = intensity, reach = reach, size = 0.3, flicker = flicker }))

func begin_frame() -> void:
	live.begin_frame(); warp_live.begin_frame(); ribbons.count = 0

func flush() -> void:
	shots.flush(); live.flush(); warp.flush(); warp_live.flush(); ribbons.flush(); decals.flush()

func clear() -> void:
	shots.clear(); live.clear(); warp.clear(); warp_live.clear(); ribbons.count = 0; decals.clear()
	for l in lights: l.remove()
	lights.clear()
