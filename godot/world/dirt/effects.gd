extends RefCounted
## The recipes: what a crater, a furrow, a beam trench or a levitation is made of.
## `mass` scales how much earth a move throws: 1 = an average fighter.

const Sim := preload("sim.gd")

var sim: Sim
var _later: Array = []                              # [time, Callable]: second waves
var _splashed: Array = []
var _recent: Array = []                             # craters of the last moments, so a slam plus its bounce is one hole
var _rng := RandomNumberGenerator.new()

func _init(s: Sim) -> void:
	sim = s
	_rng.seed = 1234

static func _flat(v: Vector3) -> Vector3: return Vector3(v.x, 0, v.z)

func crater(pos: Vector3, radius := 1.4, depth := 0.2, speed := 4.8, super_hit := false, heat := 0.0, dir: Variant = null, mass := 1.0) -> void:
	var now := sim.time
	_recent = _recent.filter(func(c: Dictionary) -> bool: return now - c.at < 0.45)
	for c: Dictionary in _recent:
		if Vector2(c.x - pos.x, c.z - pos.z).length() < c.radius * 0.8 and c.radius >= radius * 0.85: return
	_recent.append({ x = pos.x, z = pos.z, radius = radius, at = now })

	var stamp := sim.stamp({ type = "crater", x = pos.x, z = pos.z, radius = radius, depth = depth, rim = 0.68, heat = heat, damp = 1.0, limit = 0.45 if super_hit else 0.22 })
	var at := _flat(pos); var k := pow(radius / 1.3, 2.0) * mass
	var flat_dir: Variant = null if dir == null else _flat(dir)
	var base := { kind = 0, pos = at, dir = flat_dir, stamp = stamp, heat = heat, damp = 0.75 }
	# the curtain, then a faster narrow plume out of the middle
	sim.emit(Sim.GRIT, base.merged({ radius = radius, speed = speed, count = minf(6800, 2100 * k) }))
	sim.emit(Sim.GRIT, base.merged({ radius = radius * 0.45, speed = speed * 1.28, count = minf(2400, 640 * k) }))
	sim.emit(Sim.CLOD, base.merged({ radius = radius * 0.9, speed = speed * 0.94, count = minf(650, 180 * k) }))
	sim.emit(Sim.CLOD, base.merged({ radius = radius * 0.4, speed = speed * 1.14, count = minf(200, 50 * k) }))
	sim.emit(Sim.ROCK, base.merged({ radius = radius * 0.75, speed = speed * 0.93, count = minf(36, 9 * k) }))
	# broken crust heaped on the lip, so the rim has a silhouette from the fight camera
	sim.emit(Sim.CLOD, { kind = 2, pos = at, radius = radius * 1.02, speed = 0.7, count = minf(400, 120 * k), damp = 0.55 })
	sim.emit(Sim.ROCK, { kind = 2, pos = at, radius = radius * 1.05, speed = 0.6, count = minf(12, 4 * k) })
	sim.force({ pos = at, radius = radius * 1.7, strength = speed * 0.45, up = speed * 0.2 })
	sim.pieces.knock(pos, radius * 1.9, minf(1.0, speed / 6.0))
	if super_hit: splash(pos, clampf(radius / 2.2, 0.6, 1.2) * clampf(mass, 0.85, 1.2))
	# a strong impact breaks the crust: slabs stand up around the rim
	if radius >= 0.95: sim.pieces.plates(pos, radius * 1.06, clampi(roundi((2.0 + radius * 1.8) * minf(1.3, mass)), 3, 7), heat * 0.8, minf(1.25, 0.6 + speed * 0.09))

## The splash of a heavy slam, a super or an ultimate: tongues of earth shoot up behind the fight line and out to the sides,
## coarse lumps at their tips and crumbs trailing, and a few big stones arc high and thud down. Nothing of it comes forward.
func splash(pos: Vector3, power := 1.0) -> void:
	var now := sim.time
	_splashed = _splashed.filter(func(c: Dictionary) -> bool: return now - c.at < 0.4)
	for c: Dictionary in _splashed:
		if absf(c.x - pos.x) < 2.0: return
	_splashed.append({ x = pos.x, at = now })
	var up: float = Sim.SPLASH_UP
	# a crown fanned out from the point of impact: the inner tongues nearly upright and tallest, the outer ones leaning
	# further and lower, none spaced, tall or timed like its neighbour
	var fan := [-44.0, -31.0, -17.0, -5.0, 8.0, 21.0, 34.0, 47.0]
	for k in fan.size():
		var lean := deg_to_rad(fan[k] + _rng.randf_range(-5.0, 5.0))
		var out := absf(lean) / deg_to_rad(50.0)
		var height := 2.7 * power * (1.0 - 0.4 * out) * _rng.randf_range(0.7, 1.1)
		var rise := sqrt(2.0 * up * height)
		# the sideways speed is held back by the air, the climb is braked harder: 0.48 gives the lean that is seen
		var tip := Vector3(rise * tan(lean) * 0.48, rise, -_rng.randf_range(0.5, 2.4))
		var at := Vector3(pos.x + sin(lean) * 0.6 + _rng.randf_range(-0.15, 0.15), 0, minf(pos.z, 0.0) - _rng.randf_range(0.6, 1.2))
		var much := power * (1.2 - 0.35 * out)
		var throw := func() -> void:
			sim.emit(Sim.GRIT, { kind = 6, pos = at, radius = 0.22, dir = tip, end = Vector3(0.18, 0.9, 0), count = 1900 * much })
			sim.emit(Sim.CLOD, { kind = 6, pos = at, radius = 0.14, dir = tip, end = Vector3(0.8, 1.0, 0), count = 26 * much })
		var late := _rng.randi_range(0, 3)
		if late == 0: throw.call()
		else: after(late / 60.0, throw)
	# the big stones: thrown exactly, so that the puff where each comes down can be timed
	for k in 6:
		var side := -1.0 if k % 2 == 0 else 1.0
		var height := _rng.randf_range(1.6, 2.9) * power
		var v := Vector3(side * _rng.randf_range(1.0, 4.5), sqrt(2.0 * Sim.LOB_UP * height), -_rng.randf_range(0.6, 2.4))
		var at := Vector3(pos.x + side * _rng.randf_range(0.3, 1.2), 0, minf(pos.z, 0.0) - _rng.randf_range(0.6, 1.0))
		sim.emit(Sim.ROCK, { kind = 7, pos = at, radius = 2.0, dir = v, count = 1 })
		var flight := v.y / Sim.LOB_UP + sqrt(2.0 * height / Sim.LOB_DOWN)
		var lands := Vector3(at.x + v.x * flight, 0, at.z + v.z * flight)
		after(flight, func() -> void: sim.emit(Sim.GRIT, { kind = 2, pos = lands, radius = 0.16, speed = 1.7, count = 260, damp = 0.5 }))

## Ground slam of a super: the big hole, then more debris that hangs longer and comes down late.
func slam(pos: Vector3, mass := 1.0, dir: Variant = null) -> void:
	var size := pow(mass, 0.35)
	crater(pos, 2.9 * size, 0.45 * minf(1.0, size), 6.4 * pow(mass, 0.2), true, 0.7, dir, mass)
	var at := _flat(pos)
	_later.append([sim.time + 0.16, func() -> void:
		sim.emit(Sim.ROCK, { kind = 0, pos = at, dir = dir, radius = 1.6 * size, speed = 6.6, count = 12 * mass })
		sim.emit(Sim.CLOD, { kind = 0, pos = at, dir = dir, radius = 1.4 * size, speed = 6.2, count = 90 * mass, damp = 0.7 })
		sim.emit(Sim.GRIT, { kind = 0, pos = at, dir = dir, radius = 1.2 * size, speed = 6.0, count = 700 * mass, damp = 0.6 })])

## A furrow from a to b with its low fan of grit thrown backwards.
func scuff(a: Vector3, b: Vector3, width := 0.17, depth := 0.065, speed := 4.2, count := 700.0) -> void:
	var dir := _flat(b) - _flat(a)
	var length := dir.length()
	if length < 0.05: return
	dir /= length
	var stamp := sim.stamp({ type = "scuff", x = a.x, z = a.z, x1 = b.x, z1 = b.z, radius = width, depth = depth, rim = 0.55, damp = 1.0 })
	var back := -dir
	var pos := Vector3((a.x + b.x) / 2.0, 0, (a.z + b.z) / 2.0)
	var reach := maxf(width, length * 0.4)
	sim.emit(Sim.GRIT, { kind = 1, pos = pos, dir = back, radius = reach, speed = speed, count = count, stamp = stamp, spread = 0.55, damp = 0.5 })
	sim.emit(Sim.CLOD, { kind = 1, pos = pos, dir = back, radius = reach, speed = speed * 0.85, count = count * 0.06, stamp = stamp, spread = 0.5, damp = 0.6 })
	sim.force({ pos = pos, radius = length * 0.7 + 0.4, strength = speed * 0.55, up = 1.1, dir = back })

func footprint(pos: Vector3, facing: float, strength: float, mass := 1.0) -> void:
	sim.stamp({ type = "footprint", x = pos.x, z = pos.z, x1 = facing, z1 = 0.0, radius = (0.085 + 0.05 * strength) * pow(mass, 0.3), depth = (0.014 + 0.018 * strength) * mass, rim = 1.0, damp = 0.6 })
	sim.emit(Sim.GRIT, { kind = 2, pos = pos, radius = 0.12, speed = 0.9 + strength * 1.4, count = (40 + 130 * strength) * mass, damp = 0.3 })

func land(pos: Vector3, speed: float, mass := 1.0) -> void:
	var k := minf(1.0, speed * mass / 11.0)
	if k < 0.08: return
	sim.stamp({ type = "footprint", x = pos.x, z = pos.z, x1 = 1.0, z1 = 0.0, radius = (0.16 + 0.16 * k) * pow(mass, 0.3), depth = (0.018 + 0.03 * k) * mass, rim = 1.0, damp = 0.8 })
	sim.emit(Sim.GRIT, { kind = 2, pos = pos, radius = 0.3 + 0.2 * k, speed = 1.3 + 2.6 * k, count = (140 + 800 * k * k) * mass, damp = 0.4 })
	sim.emit(Sim.CLOD, { kind = 2, pos = pos, radius = 0.3, speed = 1.0 + 2.0 * k, count = (6 + 34 * k * k) * mass, damp = 0.4 })
	sim.force({ pos = pos, radius = 0.6 + 0.9 * k, strength = (0.8 + 2.4 * k) * mass, up = 0.5 + 1.6 * k })

## Shallow dent: heavy hits, wall impacts, projectiles.
func dent(pos: Vector3, radius := 0.6, depth := 0.085, speed := 3.0, dir: Variant = null, heat := 0.0, mass := 1.0) -> void:
	var at := _flat(pos)
	var stamp := sim.stamp({ type = "crater", x = pos.x, z = pos.z, radius = radius, depth = depth, rim = 0.5, heat = heat, damp = 1.0, limit = 0.22 })
	var k := radius / 0.6 * mass
	var flat_dir: Variant = null if dir == null else _flat(dir)
	sim.emit(Sim.GRIT, { kind = 0, pos = at, dir = flat_dir, radius = radius, speed = speed, count = 700 * k, stamp = stamp, heat = heat, damp = 0.6 })
	sim.emit(Sim.CLOD, { kind = 0, pos = at, dir = flat_dir, radius = radius, speed = speed * 0.9, count = 45 * k, stamp = stamp, heat = heat, damp = 0.6 })
	sim.force({ pos = at, radius = radius * 2.0, strength = speed * 0.55, up = speed * 0.4 })
	sim.pieces.knock(pos, radius * 1.6, minf(0.7, speed / 7.0))

## One frame of a beam digging from a to b.
func trench(a: Vector3, b: Vector3, radius := 0.5, depth := 0.4, limit := 0.45, dt := 1.0 / 60.0, heat := 1.0, throw_speed := 3.6, mass := 1.0) -> void:
	var length := (_flat(b) - _flat(a)).length()
	if length < 0.2 or dt <= 0.0: return
	var stamp := sim.stamp({ type = "trench", x = a.x, z = a.z, x1 = b.x, z1 = b.z, radius = radius, depth = depth, rim = 0.55, heat = heat, damp = 1.0, rate = dt * 1.1, limit = limit, seed = 7.3 })
	var k := minf(1.5, length / 7.0) * dt * 60.0 * mass
	var spray := { kind = 3, pos = _flat(a), end = _flat(b), radius = radius * 0.9, speed = throw_speed, stamp = stamp, heat = 0.55, damp = 0.7 }
	sim.emit(Sim.GRIT, spray.merged({ count = 340 * k }))
	sim.emit(Sim.CLOD, spray.merged({ speed = throw_speed * 0.95, count = 15 * k }, true))
	if _rng.randf() < 0.18: sim.emit(Sim.ROCK, spray.merged({ count = 1 }))
	sim.force({ pos = _flat(b), radius = 1.5, strength = 2.6, up = 2.4 })

## Strips loose material and flings whatever lies around.
func blast(pos: Vector3, radius := 1.2, strength := 4.0, up := 2.2, depth := 0.02) -> void:
	var at := _flat(pos)
	var stamp := sim.stamp({ type = "blast", x = pos.x, z = pos.z, radius = radius, depth = depth, rim = 0.5, damp = 0.6 })
	sim.emit(Sim.GRIT, { kind = 2, pos = at, radius = radius * 0.6, speed = strength * 0.8, count = 900 * radius, stamp = stamp, damp = 0.3 })
	sim.force({ pos = at, radius = radius * 2.2, strength = strength, up = up })
	sim.pieces.knock(pos, radius * 1.8, minf(1.0, strength / 6.0))

func powerup(pos: Vector3, mass := 1.0) -> void:
	dent(pos, 1.0 * pow(mass, 0.3), 0.085 * mass, 3.2, null, 0.0, mass)
	sim.emit(Sim.GRIT, { kind = 2, pos = pos, radius = 0.8, speed = 4.8, count = 1100 * mass, damp = 0.4 })
	sim.force({ pos = _flat(pos), radius = 3.4, strength = 4.4 * mass, up = 1.3 })

## Anti-gravity: what lies around lifts, hovers and trembles until stop(); the ground keeps giving up more.
func mark(o: Dictionary) -> void: sim.gpu.marks.add(o)

## Runs fn after `seconds` of game time.
func after(seconds: float, fn: Callable) -> void: _later.append([sim.time + seconds, fn])

## A jagged crack from a to b with side branches, opening over `open` seconds. Narrow and shallow where it crosses the lane (the shader sees to that).
func fissure(a: Vector3, b: Vector3, width := 0.12, depth := 0.35, heat := 0.0, branches := 3, open := 0.25) -> void:
	var from := Vector2(a.x, a.z); var to := Vector2(b.x, b.z)
	var length := from.distance_to(to)
	if length < 0.05: return
	var side := (to - from).orthogonal().normalized()
	var steps := clampi(ceili(length / 0.55), 1, 30)
	var points: Array[Vector2] = [from]
	for i in range(1, steps + 1):
		var t := i / float(steps)
		points.append(from.lerp(to, t) + side * (_rng.randf_range(-0.22, 0.22) if i < steps else 0.0) * minf(1.0, length * 0.3))
	for i in steps:
		var p := points[i]; var q := points[i + 1]
		var w := width * (1.0 - 0.55 * i / float(steps))
		var cut := func() -> void:
			sim.fissure(p, q, w, depth, heat)
			mark({ kind = "char", pos = Vector3(p.x, 0, p.y), pos2 = Vector3(q.x, 0, q.y), radius = w * (2.6 if heat > 0.0 else 1.5), amount = 0.8 if heat > 0.0 else 0.35 })
		if open > 0.0: after(open * i / steps, cut)
		else: cut.call()
	for n in branches:
		var i := 1 + _rng.randi() % maxi(1, steps)
		var p := points[mini(i, points.size() - 1)]
		var dir := (to - from).normalized().rotated(_rng.randf_range(0.6, 1.25) * (1.0 if n % 2 else -1.0))
		var q := p + dir * length * _rng.randf_range(0.12, 0.3)
		var m := p.lerp(q, 0.5) + dir.orthogonal() * _rng.randf_range(-0.2, 0.2)
		var cut := func() -> void:
			sim.fissure(p, m, width * 0.55, depth * 0.6, heat * 0.8)
			sim.fissure(m, q, width * 0.35, depth * 0.4, heat * 0.6)
		if open > 0.0: after(open * i / steps + 0.05, cut)
		else: cut.call()

func levitate(key: String, follow: Callable, radius := 2.4, up := 1.0, duration := 30.0, mass := 1.0) -> void:
	var p: Variant = follow.call()
	if p == null: return
	sim.lift(key, { pos = p, follow = follow, radius = radius, up = up, duration = duration, clock = 0.0, mass = mass })
	sim.stamp({ type = "blast", x = p.x, z = p.z, radius = 0.85, depth = 0.028, rim = 0.7, damp = 0.7 })

func stop(key: String) -> void: sim.unlift(key)

func update(dt: float) -> void:
	for i in range(_later.size() - 1, -1, -1):
		if sim.time >= _later[i][0]:
			var fn: Callable = _later[i][1]
			_later.remove_at(i)
			fn.call()
	for l: Dictionary in sim.lifts.values():
		if not l.has("clock") or dt <= 0.0: continue
		var p: Variant = l.follow.call()
		if p == null: continue
		l.clock += dt
		while l.clock > 1.0 / 30.0:
			l.clock -= 1.0 / 30.0
			sim.emit(Sim.CLOD, { kind = 4, pos = p, radius = l.radius * 0.85, count = 3 * l.mass, damp = 0.6 })
			sim.emit(Sim.GRIT, { kind = 4, pos = p, radius = l.radius * 0.7, count = 16 * l.mass, damp = 0.4 })
			if _rng.randf() < 0.32: sim.emit(Sim.ROCK, { kind = 4, pos = p, radius = l.radius * 0.85, count = 1 })

func reset() -> void:
	_later.clear(); _recent.clear(); _splashed.clear()
	_rng.seed = 1234
