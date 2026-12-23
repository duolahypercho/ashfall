extends RefCounted
## ONE wind for the whole world: a gentle breeze from the left whose strength and heading wander, a gust every few seconds that
## travels across the arena as a front, and the shock waves of blows and explosions. Hair and cloth read it
## (fighters/anim/cloth.gd); dust, embers and leaves can.
##   const Wind := preload("res://world/wind.gd")
##   Wind.at(pos)       the air's velocity at a world point, metres per second (everything together). Cheap: 60 a frame is fine.
##   Wind.breeze()      only the steady part
##   Wind.blast(pos, strength, radius)      a shock wave: `strength` metres per second at its centre, nothing past `radius`
## Nothing repeats: the times and strengths of the gusts are hashed from their number, the rest is noise over game time. In THE
## HOLLOW (stage 1) the air stands; blasts still move it.

const SPEED := 0.95                    # metres per second of the breeze
const GUST := 4.5                      # what a full gust adds
const EVERY := Vector2(4.0, 8.0)       # seconds from one gust to the next
const UPWIND := 9.0                    # metres left of the middle where a gust begins
const FRONT := 5.5                     # metres per second a gust front travels
const WAVE := 18.0                     # metres per second a shock wave travels
const MOST := 14                       # shock waves kept

static var _frame := -1
static var _bus: EventBus = null
static var _t := 0.0
static var _dir := Vector3(0.94, 0.0, 0.34)
static var _side := Vector3(-0.34, 0.0, 0.94)
static var _base := Vector3(0.9, 0.0, 0.33)
static var _still := 1.0               # 1 out in the open, near 0 in the Hollow
static var _born := Vector2(-99.0, -99.0)        # when the last two gusts set out
static var _power := Vector2.ZERO
static var _count := 0
static var _next := 1.5
## per shock wave: centre, then (born, strength, radius, felt). felt: hits and super beats, which view.gust() already gives
## the fighters' own cloth, so cloth leaves those out.
static var _at := PackedVector3Array()
static var _wave := PackedColorArray()

static func at(pos: Vector3) -> Vector3:
	_sync()
	return _base + gusts(pos, true)

static func breeze() -> Vector3:
	_sync()
	return _base

## Gusts and shock waves (everything that is not the steady breeze) at pos. all = false leaves out what view.gust() covers.
static func gusts(pos: Vector3, all := false) -> Vector3:
	_sync()
	var out := Vector3.ZERO
	# fronts: each sets out upwind and slides downwind, so it reaches the fighter on the left before the one on the right
	var along := pos.x * _dir.x + pos.z * _dir.z + UPWIND
	for i in 2:
		var age := _t - _born[i] - along / FRONT          # seconds since this front got here
		if age <= 0.0 or age >= 1.6: continue
		var k := smoothstep(0.0, 0.3, age) * (1.0 - smoothstep(0.75, 1.6, age)) * _power[i] * _still
		# inside a gust the air tumbles: a little aside, a little up, different at each height
		var roll := _noise(along * 0.7 + pos.y * 1.9 + _t * 2.3) - 0.5
		out += _dir * (GUST * k) + _side * (roll * 1.6 * k) + Vector3(0, (0.45 + roll) * 0.9 * k, 0)
	return out + waves(pos, all)

## Is any shock wave on its way?
static func busy() -> bool: return not _at.is_empty()

## Only the shock waves at pos.
static func waves(pos: Vector3, all := false) -> Vector3:
	_sync()
	var out := Vector3.ZERO
	for i in _at.size():
		var w := _wave[i]
		if w.a > 0.5 and not all: continue
		var from := pos - _at[i]
		var far := from.length()
		if far >= w.b: continue
		var age := _t - w.r - far / WAVE           # seconds since the front passed here
		if age < 0.0 or age > 1.0: continue
		var push := w.g * (1.0 - far / w.b) * minf(1.0, age * 25.0 + 0.3) * exp(-age * 4.0)
		if far > 0.05: from /= far
		else: from = Vector3.UP
		out += (from + Vector3(0, 0.25, 0)) * push
	return out

static func blast(pos: Vector3, strength: float, radius: float, felt := false) -> void:
	_sync()
	if _at.size() >= MOST:
		_at.remove_at(0); _wave.remove_at(0)
	_at.append(pos); _wave.append(Color(_t, strength, maxf(radius, 0.1), 1.0 if felt else 0.0))

## A gust sets out now (the clock calls this by itself every few seconds; tests use it to have one when they look).
static func gust() -> void:
	var slot := _count % 2
	_count += 1
	_born[slot] = _t
	_power[slot] = 0.8 + 0.4 * _noise(_count * 7.31)
	_next = _t + lerpf(EVERY.x, EVERY.y, _noise(_count * 3.17 + 50.0))

## Value noise, 0..1: smooth, and it never comes round again.
static func _noise(x: float) -> float:
	var i := floorf(x)
	var f := x - i
	var a := fposmod(sin(i * 127.1 + 311.7) * 43758.5453, 1.0)
	var b := fposmod(sin(i * 127.1 + 438.8) * 43758.5453, 1.0)
	return a + (b - a) * f * f * (3.0 - 2.0 * f)

## Once per frame, by whoever asks first.
static func _sync() -> void:
	if _bus != Core.events: _listen()
	var frame: int = Core.time.frame
	if frame == _frame: return
	_frame = frame
	_t += clampf(Core.time.dt, 0.0, 0.1)
	var arena = Core.mod.get("arena")
	var stage: int = arena.stage if arena != null and "stage" in arena else 0
	_still = 1.0 if stage == 0 else 0.04
	# from the left, a little toward the camera or away, never turning round
	var heading := 0.25 + (_noise(_t / 23.0) - 0.5) * 0.9 + (_noise(_t / 7.0 + 40.0) - 0.5) * 0.3
	_dir = Vector3(cos(heading), 0.0, sin(heading))
	_side = Vector3(-_dir.z, 0.0, _dir.x)
	_base = _dir * (SPEED * (0.55 + 0.9 * _noise(_t / 9.0 + 7.0)) * _still)
	if _t >= _next: gust()
	while not _at.is_empty() and _t - _wave[0].r > 2.0:
		_at.remove_at(0); _wave.remove_at(0)

static func _listen() -> void:
	_bus = Core.events
	_at.clear(); _wave.clear()
	var put := func(p: Dictionary, strength: float, radius: float, felt: bool) -> void:
		if p.get("pos") is Vector3: blast(p.pos, strength, radius, felt)
	_bus.on("world:break", func(p): put.call(p, 1.6 + minf(p.get("size", 0.5), 2.0), 3.0 + 2.5 * minf(p.get("size", 0.5), 2.0), false))
	_bus.on("world:land", func(p): put.call(p, 0.6 + minf(p.get("size", 0.3), 1.5), 2.5, false))
	_bus.on("clash", func(p): put.call(p, 3.5 * p.get("power", 0.6), 7.0, false))
	_bus.on("projectile:hit", func(p): put.call(p, 2.5, 3.5, false))
	_bus.on("stage:break", func(p): put.call(p, 6.0, 25.0, false))
	_bus.on("super:start", func(p):
		var fighters = Core.mod.get("fighters")
		if fighters != null and p.get("f", -1) >= 0: blast(fighters.views[p.f].get_point("pelvis") - Vector3(0, 0.5, 0), 2.6, 6.0))
	# what the fighters' own cloth already gets through view.gust()
	_bus.on("hit", func(p):
		if p.get("power", 0.0) > 0.45: put.call(p, 3.0 * p.power, 3.2, true))
	_bus.on("beam:hit", func(p): put.call(p, 2.0, 5.0, true))
	_bus.on("super:beat", func(p): put.call(p, 5.0 if p.get("beat") == "finish" else 3.0, 6.0, true))
