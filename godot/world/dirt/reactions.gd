extends RefCounted
## Game events -> dirt.

const Sim := preload("sim.gd")
const Effects := preload("effects.gd")
const Ultimates := preload("ultimates.gd")

## How hard each fighter treats the ground.
const MASS := { gozan = 1.5, enma = 1.25, hitman = 1.05, raiken = 1.0, kuroha = 1.0, hisame = 1.0, wukong = 0.85, jackpot = 0.8, seiran = 0.75, lingyu = 0.7 }

var sim: Sim
var fx: Effects
var ultimates: Ultimates
var _dug_to := {}                     # beam id -> how far along it the holes have been torn
var _rng := RandomNumberGenerator.new()
var _beam_cracked := {}               # fighter -> this beam has already been heard cracking
var stage_cpu_ms := 0.0               # what the last stage switch cost the dirt on the CPU (bench.gd)
var _beams: Array = []
var _trails := {}
var _waves: Array = []                              # ground waves under way: [projectile, last x]
var _coins := {}                                    # fighter -> the slam that was marked is coin rain

func _init(s: Sim, e: Effects) -> void:
	sim = s; fx = e
	ultimates = Ultimates.new(s, e)
	_rng.seed = 991
	var handlers := { "dash": _dash, "backdash": _backdash, "slide": _slide, "footstep": _footstep, "jump": _jump, "land": _land, "teleport": _teleport,
		"hit": _hit, "block": _block, "knockdown": _bounce, "groundbounce": _bounce, "wallbounce": _wallbounce, "super:beat": _beat,
		"projectile:hit": _projectile_hit, "clash": _clash, "charge:start": _charge_start, "charge:stop": _charge_stop, "super:end": _charge_stop,
		"powerup": _powerup, "beam:start": _beam_start, "beam:end": _beam_end, "signature": _signature, "projectile:spawn": _projectile_spawn, "ult:fx": _ult_fx }
	for type: String in handlers:
		var fn: Callable = handlers[type]
		Core.events.on(type, func(p: Dictionary) -> void:
			if Core.toggles.dirt: fn.call(p))
	Core.events.on("match:reset", func(_p: Dictionary) -> void: reset())
	# these two keep the ground right even while the feature is off
	# the ground changes with the place (stage:switch, under the breaking glass); stage:enter alone does it when there is no arena
	for type: String in ["stage:switch", "stage:enter"]: Core.events.on(type, func(p: Dictionary) -> void:
		_beams.clear(); _trails.clear(); _waves.clear()
		fx.reset()
		if Core.toggles.dirt:
			var t0 := Time.get_ticks_usec()
			sim.set_stage(p.get("stage", 0))
			stage_cpu_ms = (Time.get_ticks_usec() - t0) / 1000.0)
	Core.events.on("round:start", func(_p: Dictionary) -> void: sim.gpu.marks.thaw())

func reset() -> void:
	_beams.clear(); _trails.clear(); _waves.clear(); _coins.clear(); _dug_to.clear(); _rng.seed = 991; fx.reset(); ultimates.reset(); sim.reset()

func _id(f: int) -> String:
	return Core.fighter_ids[f] if f >= 0 and f < Core.fighter_ids.size() else ""

func _mass(f: int) -> float: return MASS.get(_id(f), 1.0)

func _view(f: int) -> Node3D:
	if f < 0 or not Core.mod.has("fighters"): return null
	var views: Variant = Core.mod.fighters.get("views")
	return views[f] if views != null and f < views.size() else null

func _root(f: int) -> Variant:
	var v := _view(f)
	return v.global_position if v != null else null

## Dashes and slides keep carving for a moment, following the feet.
func _trail(e: Dictionary, seconds: float, width: float, depth: float, speed: float, count: float) -> void:
	if e.pos.y > 0.25: return
	var m := _mass(e.f)
	var d := Vector3(e.dir.x, 0, e.dir.z).normalized()
	var o := { width = width * pow(m, 0.3), depth = depth * m, speed = speed, count = count * m }
	var a: Vector3 = e.pos + d * -0.15; var b: Vector3 = e.pos + d * 0.55
	fx.scuff(a, b, o.width, o.depth, o.speed, o.count)
	_trails[e.f] = { last = b, t = seconds, o = o }

func _dash(e: Dictionary) -> void: _trail(e, 0.28, 0.25, 0.11, 4.8, 1000)
func _backdash(e: Dictionary) -> void: _trail(e, 0.3, 0.23, 0.095, 4.2, 800)
func _slide(e: Dictionary) -> void: _trail(e, 0.4, 0.32, 0.11, 4.4, 750)

func _footstep(e: Dictionary) -> void:
	var v := _view(e.f)
	fx.footprint(e.pos, v.get("facing") if v != null else 1.0, minf(1.0, e.get("speed", 3.0) / 9.0), _mass(e.f))

func _jump(e: Dictionary) -> void:
	if e.pos.y < 0.3: fx.footprint(e.pos, 1.0, 0.8, _mass(e.get("f", -1)))

func _land(e: Dictionary) -> void:
	if e.pos.y < 0.3: fx.land(e.pos, e.get("speed", 5.0), _mass(e.get("f", -1)))

func _teleport(e: Dictionary) -> void:
	var m := _mass(e.f)
	if e.to.y < 0.5: fx.land(e.to, 4.0, m)
	if e.from.y < 0.5: fx.land(e.from, 3.0, m)

## What a fighter's element leaves where it touches the ground. size 1 = a projectile or a heavy blow.
func _element(f: int, pos: Vector3, size := 1.0) -> void:
	var at := Vector3(pos.x, 0, pos.z)
	match _id(f):
		"raiken":
			fx.mark({ kind = "glass", pos = at, radius = 0.3 * size, amount = 0.9 })
			fx.mark({ kind = "glass", pos = at, radius = 1.25 * size, shape = "branches" })
			fx.mark({ kind = "char", pos = at, radius = 0.95 * size, shape = "branches", amount = 0.6 })
		"enma":
			fx.mark({ kind = "char", pos = at, radius = 0.8 * size })
			if size > 0.7:
				var a := at.x * 3.1 + at.z
				fx.fissure(at, at + Vector3(cos(a), 0, sin(a)) * 1.3 * size, 0.07, 0.16, 1.0, 1, 0.15)
				_cracked(at, size, Vector3(cos(a), 0, sin(a)))
		"gozan": sim.pieces.plates(at, 0.5 * size, 4 if size > 0.7 else 2)
		"kuroha":
			for k in 3:
				var d := Vector3(0.45, 0, 0.3) * size
				var o := Vector3((k - 1) * 0.16 * size, 0, 0)
				fx.mark({ kind = "char", pos = at + o - d, pos2 = at + o + d, radius = 0.04, amount = 0.8 })
		"seiran":
			# the wind combs the loose soil into curved furrows
			for k in 3:
				var r := (0.45 + k * 0.22) * size
				var last := at + Vector3(r, 0, 0)
				for n in 6:
					var t := (n + 1) / 6.0 * 2.4
					var next := at + Vector3(cos(t) * r, 0, sin(t) * r * 0.8)
					sim.fissure(Vector2(last.x, last.z), Vector2(next.x, next.z), 0.045, 0.022, 0.0)
					last = next
		"hisame":
			fx.mark({ kind = "frost", pos = at, radius = 0.85 * size })
		"wukong": fx.mark({ kind = "gold", pos = at, radius = 0.55 * size, amount = 0.7 })
		"lingyu": fx.mark({ kind = "jade", pos = at, radius = 0.6 * size, amount = 0.85 })
		"hitman":
			fx.mark({ kind = "char", pos = at, radius = 0.45 * size })
		"jackpot":
			fx.mark({ kind = "gold", pos = at, radius = 0.45 * size, amount = 0.8 })
			if size > 0.7: sim.pieces.coins(at, 0.5 * size, 6, 1.2)

## Every kind of move leaves its own trace, lighter moves a lighter one.
func _hit(e: Dictionary) -> void:
	var kind: String = e.get("kind", "medium")
	if kind == "super":
		# the strike of a super or an ultimate that reaches down to the floor throws the earth up behind the pair
		var low: Variant = _root(e.victim)
		if e.get("power", 0.0) >= 0.85 and low != null and low.y < 1.3: fx.splash(low, clampf(_mass(e.get("attacker", -1)), 0.85, 1.15))
		return
	var power: float = e.get("power", 0.0)
	var f: int = e.get("attacker", -1)
	var m := _mass(f)
	var root: Variant = _root(e.victim)
	if root == null or root.y > 0.6: return
	var from: Variant = _root(f)
	var move: String = e.get("move", "")
	var dir: Vector3 = e.get("dir", Vector3.RIGHT)
	var ahead := Vector3(signf(dir.x) if dir.x != 0.0 else 1.0, 0, 0)
	if move == "sweep" and from != null:
		# the leg drags an arc through the dust
		fx.scuff(from + ahead * 0.2 + Vector3(0, 0, -0.45), from + ahead * 0.85 + Vector3(0, 0, 0.1), 0.11, 0.028 * m, 3.0, 380.0 * m)
	if kind == "light" or power * m < 0.3:
		# the attacker plants a foot and the dust jumps
		if from != null and from.y < 0.15:
			fx.scuff(from + ahead * 0.05, from + ahead * 0.4, 0.085, 0.016 * m, 2.0, 160.0 * m)
		fx.footprint(root, 1.0, 0.45, m)
	elif kind != "heavy" and kind != "special" and kind != "throw" and power * m < 0.5:
		fx.dent(root, 0.34, 0.028 * m, 2.0, dir, 0.0, 0.6 * m)
		if from != null and from.y < 0.15: fx.footprint(from + ahead * 0.3, ahead.x, 0.7, m)
	else:
		fx.dent(root, 0.45 + power * m * 0.35, 0.05 + power * m * 0.045, 2.4 + power * 1.5, dir, 0.0, m)
		# a heavy blow: one plate of the crust comes loose behind the victim, the stones around jump
		sim.pieces.plates(root + ahead * 0.55, 0.45, 2 if power * m > 0.75 else 1, 0.0, 0.7)
		sim.force({ pos = Vector3(root.x, 0, root.z), radius = 1.6 + power, strength = 1.6 * m, up = 1.6 * power * m })
		_element(f, root, 0.45 + 0.35 * power)

func _block(e: Dictionary) -> void:
	# a heavy blocked blow drives the defender's heels back through the soil
	var power: float = e.get("power", 0.0) * _mass(e.get("attacker", -1))
	var root: Variant = _root(e.get("victim", -1))
	if power < 0.55 or root == null or root.y > 0.2: return
	var d := Vector3(e.dir.x, 0, e.dir.z).normalized()
	fx.scuff(root, root + d * (0.2 + 0.35 * power), 0.16, 0.035 * power, 2.6, 260.0 * power)

func _bounce(e: Dictionary) -> void:
	var speed: float = e.get("speed", 12.0)
	# the body that lands counts, and so does whoever threw it
	var f: int = e.get("f", -1)
	var m := pow(_mass(1 - f if f >= 0 else -1), 0.75) * pow(_mass(f), 0.25)
	var body: Variant = _root(f)
	var other: Variant = _root(1 - f if f >= 0 else -1)
	var away: Variant = Vector3(signf(body.x - other.x), 0, 0) if body != null and other != null and absf(body.x - other.x) > 0.05 else null
	if speed >= 14.0 and speed <= 18.0: fx.splash(e.pos, 0.7)
	if speed > 18.0: fx.slam(e.pos, m, away)
	else: fx.crater(e.pos, minf(1.8, 1.05 + speed * 0.045) * pow(m, 0.4), 0.19 * minf(1.15, m), 4.2 + minf(1.4, speed * 0.08), false, 0.0, away, m)

func _wallbounce(e: Dictionary) -> void:
	if e.pos.y < 1.8: fx.dent(e.pos, 0.65, 0.085, 3.2, -e.dir if e.get("dir") != null else null, 0.0, _mass(e.get("f", -1)))

func _ult_fx(e: Dictionary) -> void: ultimates.effect(e)

func _beat(e: Dictionary) -> void:
	var part: String = e.get("beat", "")
	if e.has("ult") or part.begins_with("ult"):
		ultimates.beat(e)
		return
	if not e.get("beat", "") in ["slam", "finish", "quake", "crash"]: return
	# the hole belongs under whoever is being driven into the ground
	var other: Variant = _root(1 - e.f)
	var pos: Vector3 = other if other != null and absf(other.x - e.pos.x) < 4.0 else e.pos
	# still in the air: the hole comes with the impact (groundbounce), not with the start of the move
	if other != null and other.y > 0.9: return
	fx.slam(pos, _mass(e.f))

func _projectile_hit(e: Dictionary) -> void:
	if e.pos.y >= 2.0: return
	var p: Variant = e.get("p")
	var f: int = p.get("f", -1) if p is Dictionary else -1
	var kind: String = p.get("kind", "orb") if p is Dictionary else "orb"
	_element(f, e.pos, 0.35 if kind in ["bullet", "coin", "feather"] else 1.0)
	if kind == "rocket": fx.crater(e.pos, 1.2, 0.2, 5.2, false, 0.6); return
	if kind == "boulder": fx.crater(e.pos, 1.15, 0.2, 4.6, false, 0.0, null, _mass(f)); return
	if kind in ["bullet", "coin", "feather"]: fx.blast(e.pos, 0.3, 2.0, 1.4, 0.012); return   # small and fast: only a puff
	match _id(f):
		"enma": fx.dent(e.pos, 0.75, 0.11, 3.8, null, 1.0, _mass(f))
		"gozan": fx.dent(e.pos, 0.85, 0.14, 4.0, null, 0.0, _mass(f))
		"hisame", "seiran", "lingyu": fx.dent(e.pos, 0.5, 0.06, 3.0, null, 0.0, _mass(f))
		_: fx.dent(e.pos, 0.62, 0.09, 3.6, null, 0.45, _mass(f))

func _clash(e: Dictionary) -> void:
	if e.pos.y >= 2.0: return
	var size: float = e.get("size", 1.0)
	fx.blast(e.pos, 0.9 * lerpf(0.6, 1.0, size), (1.4 if e.get("hold", false) else 4.5) * e.get("power", 1.0) * lerpf(0.4, 1.0, size))

func _charge_start(e: Dictionary) -> void:
	var f: int = e.f
	if _root(f) == null: return
	fx.levitate("charge%d" % f, func() -> Variant: return _root(f), 2.4, 1.0, 30.0, _mass(f))

func _charge_stop(e: Dictionary) -> void: fx.stop("charge%d" % e.f)

func _powerup(e: Dictionary) -> void:
	fx.stop("charge%d" % e.f)
	fx.powerup(e.pos, _mass(e.f))

func _beam_start(e: Dictionary) -> void:
	_beams.append(e.b)
	_beam_cracked.erase(e.b.get("f", -1))
	_dug_to.erase(e.b.get("id", e.b.get("f", -1)))
func _beam_end(e: Dictionary) -> void: _beams.erase(e.b)

## A ground wave tears its way along the floor.
func _projectile_spawn(e: Dictionary) -> void:
	var p: Dictionary = e.p
	if p.get("kind", "") == "wave": _waves.append([p, p.pos.x])

## The fighters' own mechanics (game/roster.gd lists ids and phases). `id` names the mechanic, `f` its owner.
func _signature(e: Dictionary) -> void:
	var pos: Variant = e.get("pos")
	if not pos is Vector3: return
	var f: int = e.get("f", -1)
	var m := _mass(f)
	var at := Vector3(pos.x, 0, pos.z)
	match [str(e.get("id", "")), str(e.get("phase", ""))]:
		["wall", "raise"]: fx.crater(at, 1.1, 0.22, 4.6, false, 0.0, null, 1.5)       # the stone tears out of the ground
		["wall", "hit"]: fx.blast(at, 0.7, 2.5, 1.8, 0.015)
		["wall", "break"], ["wall", "crumble"]:
			fx.blast(at, 1.3, 5.0, 3.0, 0.05)
			# the rubble of the wall itself
			sim.emit(Sim.ROCK, { kind = 5, pos = at + Vector3(0, 0.8, 0), radius = 0.7, speed = 3.0, count = 14 })
			sim.emit(Sim.CLOD, { kind = 5, pos = at + Vector3(0, 0.8, 0), radius = 0.8, speed = 3.5, count = 240 })
		["burn", "start"]: fx.dent(at, e.get("radius", 0.8), 0.035, 1.8, null, 1.0)
		["burn", "tick"]: fx.dent(at, 0.3, 0.012, 1.2, null, 1.0, 0.4)
		["icefield", "start"]: fx.blast(at, e.get("radius", 1.5) * 0.6, 1.6, 0.8, 0.012)
		["tornado", "lift"]: fx.blast(at, 1.2, 5.0, 4.0, 0.015)                          # it lifts what lies around
		["clone", "spawn"], ["clone", "pop"]: fx.land(at, 3.0, m)
		["stance", "catch"], ["armor", "absorb"]: fx.land(at, 5.0, m)
		["orbs", "broken"]:
			if pos.y < 1.5: fx.blast(at, 0.35, 2.0, 1.2, 0.01)
		["slam", "coins_mark"]: _coins[f] = true
		["slam", "mark"]: _coins.erase(f)
		["slam", "hit"]:
			# jackpot's desk or one coin of the rain, or a command grab driving someone into the floor
			if _coins.get(f, false): fx.dent(at, 0.4, 0.05, 3.0, null, 0.0, 0.7)
			else: fx.crater(at, 1.35 * pow(m, 0.35), 0.21 * minf(1.2, m), 4.8, false, 0.0, null, m)

func _waves_update() -> void:
	for i in range(_waves.size() - 1, -1, -1):
		var p: Dictionary = _waves[i][0]
		if not p.alive: _waves.remove_at(i); continue
		var x: float = p.pos.x; var last: float = _waves[i][1]
		if absf(x - last) < 0.9: continue
		var at := Vector3(x, 0, p.pos.z); var forward := Vector3(signf(x - last), 0, 0); var m := _mass(p.get("f", -1))
		fx.dent(at, 0.75, 0.16, 4.8, forward, 0.0, m)
		sim.emit(Sim.ROCK, { kind = 0, pos = at, radius = 0.5, speed = 4.5, count = 3 * m })
		_waves[i][1] = x

## The ground splits with no scene around it: tell whoever makes the sound of it (ultimate cracks are heard through their own events).
func _cracked(at: Vector3, size: float, dir: Vector3) -> void:
	Core.events.emit("world:break", { kind = "fissure", pos = at, size = size, dir = dir, power = clampf(size, 0.3, 1.0) })

## A beam that runs low tears separate holes as it reaches them, each its own size, with ground left standing and the thrown
## earth heaped between: the lane stays walkable and never becomes one straight ditch.
func _gouge(beam: Dictionary, a: Vector3, b: Vector3, ultimate: bool) -> void:
	var f: int = beam.get("f", -1)
	var key: int = beam.get("id", f)
	var reach := a.distance_to(b)
	var d: float = _dug_to.get(key, _rng.randf_range(0.5, 1.4))
	var m := _mass(f)
	while d < minf(reach, 20.0):
		var at: Vector3 = a + beam.dir * d + Vector3(0, 0, _rng.randf_range(-0.35, 0.3))
		at.y = 0.0
		d += _rng.randf_range(1.6, 2.7) if not ultimate else _rng.randf_range(1.4, 2.2)
		if absf(at.x) > 14.0: continue
		var radius := _rng.randf_range(0.45, 0.75) * (1.3 if ultimate else 1.0)
		fx.crater(at, radius, _rng.randf_range(0.07, 0.13) * (1.4 if ultimate else 1.0), 3.8 if not ultimate else 4.8, false, 0.55, beam.dir, 0.55 * m)
		_beam_scar(f, at, radius)
	_dug_to[key] = d

## What the element of the beam leaves at one of its holes.
func _beam_scar(f: int, at: Vector3, radius: float) -> void:
	var kind: String = { raiken = "glass", hisame = "frost", wukong = "gold", lingyu = "jade", jackpot = "gold" }.get(_id(f), "char")
	fx.mark({ kind = kind, pos = at, radius = radius * 1.25, amount = 0.45 if kind in ["gold", "jade", "glass"] else 0.7 })
	if _id(f) == "raiken": fx.mark({ kind = "glass", pos = at, radius = radius * 2.0, shape = "branches", seed = at.x, amount = 0.7 })
	elif _id(f) == "enma":
		var side := Vector3(_rng.randf_range(-0.8, 0.8), 0, _rng.randf_range(-1.2, -0.4))
		fx.fissure(at, at + side, 0.08, 0.18, 1.0, 1, 0.2)
		if not _beam_cracked.has(f): _beam_cracked[f] = true; _cracked(at, 1.4, side.normalized())

func update(dt: float) -> void:
	if dt <= 0.0: return
	_waves_update()
	for i in range(_beams.size() - 1, -1, -1):
		var beam: Dictionary = _beams[i]
		if beam.phase != "fire":
			if beam.phase == "end": _beams.remove_at(i)
			continue
		# only a beam that runs low enough scorches the ground
		if beam.origin.y > 2.4 or beam.length < 1.0: continue
		var a: Vector3 = beam.origin + beam.dir * 0.5; var b: Vector3 = beam.origin + beam.dir * beam.length
		var ultimate: bool = beam.kind == "ultimate"
		_gouge(beam, a, b, ultimate)

	for f: int in _trails.keys():
		var t: Dictionary = _trails[f]
		var p: Variant = _root(f)
		t.t -= dt
		if p == null or t.t <= 0.0: _trails.erase(f); continue
		var moved := Vector2(p.x - t.last.x, p.z - t.last.z).length()
		if p.y < 0.25 and moved > 0.45 and moved < 3.0:
			var o: Dictionary = t.o
			fx.scuff(t.last, p, o.width, o.depth, o.speed, o.count * 0.5)
			t.last = p
