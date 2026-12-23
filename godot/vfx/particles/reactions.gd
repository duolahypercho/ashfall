extends RefCounted
## Gameplay events -> particle effects.

const FX := preload("effects.gd")

var fx: FX
var reset: Callable
var charging: Array = [null, null]
var dashes: Array = [null, null]
var trails: Array = []
var beats := ["", ""]         # the part of the ultimate each fighter is in
var beams := {}

func bind(effects: FX, on_reset: Callable) -> void:
	fx = effects; reset = on_reset
	var ev := Core.events
	var map := {
		"hit": _hit, "block": _block, "clash": _clash, "footstep": _footstep, "jump": _jump, "teleport": _teleport, "powerup": _powerup, "signature": _signature,
		"dash": _dash.bind(false), "backdash": _dash.bind(true), "airdash": _airdash, "land": _impact.bind(0.75), "knockdown": _impact.bind(1.05), "groundbounce": _impact.bind(1.1),
		"wallbounce": _wallbounce, "slide": _slide, "charge:start": _charge_start, "charge:stop": _charge_stop, "projectile:spawn": _projectile_spawn, "projectile:hit": _projectile_hit,
		"beam:charge": _beam_charge, "beam:start": _beam_start, "beam:hit": _beam_hit, "beam:end": _beam_end, "super:start": _super_start, "super:beat": _super_beat, "match:reset": _match_reset }
	for k in map: ev.on(k, map[k])

func clear() -> void:
	charging = [null, null]; dashes = [null, null]; trails.clear(); beams.clear()

func _view(f: int) -> Node3D:
	var m: Variant = Core.mod.get("fighters")
	return m.views[f] if m != null and f < m.views.size() else null

func _pos(f: int) -> Vector3:
	var v := _view(f)
	return v.global_position if v else Vector3.ZERO

func _id(f: int) -> String: return Core.fighter_ids[f]

## Point between the hands.
func _hands(f: int) -> Vector3:
	var v := _view(f)
	if v == null: return Vector3(0, 1, 0)
	return (v.get_point("handL") + v.get_point("handR")) * 0.5

## The fighter's own material, thrown from a point: what makes ten fighters look different. k scales the amount.
func _flavor(f: int, pos: Vector3, dir: Vector3, k: float, o := {}) -> void:
	var a := { dir = dir, spread = o.get("spread", 0.65), up = o.get("up", 1.4), speed = o.get("speed", Vector2(1.0, 4.5)), radius = o.get("radius", 0.15) }
	if o.has("swirl"): a.swirl = o.swirl
	var col: Dictionary = Palette.of(f)
	match _id(f):
		"raiken": fx.spark_cone(pos, dir, { count = 50 * k, speed = 9.0, spread = 1.0, tint = FX.tint(f), life = 0.3 })
		"enma":
			fx.embers(pos, { count = 40 * k, speed = 3.0, tint = FX.tint(f), up = 1.6 })
			fx.puff(pos, { count = 3 * k, speed = 1.2, size = 0.24, life = 1.0, color = FX.HELL_SMOKE, buoy = 1.0, variant = FX.WISP })
		"gozan": fx.scatter(FX.CHIP, pos, 9 * k, a)
		"kuroha": fx.scatter(FX.FEATHER, pos, 8 * k, a)
		"seiran":
			a.color = (col.main as Vector3).lerp(FX.prop_color(FX.LEAF), 0.6) * 0.55
			fx.scatter(FX.LEAF, pos, 10 * k, a)
		"hisame":
			fx.scatter(FX.ICE, pos, 8 * k, a)
			fx.puff(pos, { count = 3 * k, speed = 1.0, size = 0.3, life = 0.9, color = FX.FROST, density = 0.5, buoy = -0.1 })
		"wukong":
			fx.cloud(pos, 4 * k, 0.2, 1.6)
		"lingyu":
			a.color = (col.accent as Vector3) * 0.85
			fx.scatter(FX.PETAL, pos, 14 * k, a)
		"hitman":
			fx.scatter(FX.CASING, pos, 4 * k, a)
			fx.gunsmoke(pos, dir, 5 * k)
		"jackpot": fx.scatter(FX.COIN, pos, 7 * k, a)

# ---- contact ----------------------------------------------------------------------------------

func _hit(e: Dictionary) -> void:
	var power: float = e.get("power", 0.4); var dir: Vector3 = (e.get("dir", Vector3.UP) as Vector3).normalized(); var f: int = e.attacker
	var pos: Vector3 = e.pos
	var sup: bool = e.get("kind", "") in ["super", "ultimate"]
	var knife := _knife(f, e)
	# flesh and cloth: what flies is the attacker's own matter. Steel on steel stays with block and clash.
	if power >= 0.55 or sup:
		var final := power >= 0.99
		_burst(f, pos, dir, 1.3 if final else clampf(power + 0.25, 0.7, 1.0), knife)
		if _id(f) != "raiken" and _id(f) != "seiran": fx.puff(pos, { dir = dir, spread = 0.45, count = 2 + power * 3, speed = 2 + power * 3, size = 0.14 + power * 0.18, life = 0.55, color = FX.DUST, density = 0.4, buoy = 0.4 })
		if pos.y < 2.2: fx.dust_ring(pos, { radius = 0.35, speed = 3 + power * 6, size = 0.22 + power * 0.18, count = 12 + power * 18, life = 1.0, density = 0.75 })
	else:
		_tap(f, pos, dir, power, knife)
		if power > 0.3: fx.puff(pos, { dir = dir, spread = 0.45, count = 2 + power * 4, speed = 2 + power * 3, size = 0.14 + power * 0.18, life = 0.5, color = FX.DUST, density = 0.4, buoy = 0.4 })
	fx.push(pos, 1.5 + power * 2.5, 3 + power * 7, dir * power * 4)

## HITMAN's knife: his close weapon moves, and the two parts of his ultimate that cut.
func _knife(f: int, e: Dictionary) -> bool:
	if _id(f) != "hitman": return false
	if e.get("kind", "") in ["super", "ultimate"]: return beats[f] == "ultIn" or beats[f] == "ult1"
	return e.get("limb", "") == "weapon" and str(e.get("move", "")) in ["jab", "cross", "uppercut", "airPunch", "airSpike"]

## A thin straight line of sparks where an edge went through.
func _slash(f: int, pos: Vector3, k: float) -> void:
	var v := _view(f); var facing: float = v.facing if v else 1.0
	var along := Vector3(facing * 0.55, -0.83 if randf() < 0.5 else 0.83, 0.1).normalized()
	var reach := 0.9 * k
	fx.sparks({ pos = pos - along * (reach * 0.5), line = along * reach, shape = FX.S_LINE, radius = 0.004, dir = along, spread = 0.015, count = 130 * k, speed = Vector2(1.5, 7), life = Vector2(0.1, 0.3), size = Vector2(0.0055, 0), type = FX.SPARK, tint = FX.MOLTEN })

## The strike of a heavy blow or an ultimate, one kind of matter and one way of moving per fighter. k about 0.7 .. 1.3.
func _burst(f: int, pos: Vector3, dir: Vector3, k: float, knife: bool) -> void:
	# a blow into the floor still has to throw its matter up where it is seen
	var aim := Vector3(dir.x, absf(dir.y) * 0.6 + 0.35, 0.0).normalized()
	var col: Dictionary = Palette.of(f); var t := FX.tint(f)
	match _id(f):
		"raiken":
			fx.around(pos, FX.ARC, 12 * k, Vector2(0.3, 0.75), Vector2(0.07, 0.17), 0.008, t, 0.2)
			fx.linger(0.25, func(_dt: float, x: float, l: Dictionary):
				fx.around(pos + Vector3(randf_range(-0.5, 0.5), randf_range(-0.4, 0.5), 0) * k, FX.ARC, FX.take(l, "arc", 45 * k * (1.0 - x)), Vector2(0.15, 0.45), Vector2(0.05, 0.11), 0.006, t, 0.05))
			fx.spark_cone(pos, aim, { count = 24 * k, speed = 8.0, spread = 1.0, tint = t, life = 0.22, size = 0.005 })
		"enma":
			fx.sparks({ pos = pos, dir = aim, spread = 0.8, radius = 0.1, count = 80 * k, speed = Vector2(1.2, 5.5), life = Vector2(0.5, 1.6), size = Vector2(0.022, 0), type = FX.COAL, tint = t, up = 1.2 })
			fx.flakes(pos, aim, 26 * k, 5.0, t)
			fx.scatter(FX.CHIP, pos, 7 * k, { dir = aim, spread = 0.8, speed = Vector2(2, 5), color = Vector3(0.05, 0.035, 0.03), size = 0.045 })
			fx.puff(pos, { count = 3 * k, speed = 1.4, size = 0.26, life = 0.9, color = FX.HELL_SMOKE, buoy = 0.9, variant = FX.WISP, density = 0.8 })
		"gozan":
			fx.scatter(FX.CHIP, pos, 14 * k, { dir = aim, spread = 0.75, speed = Vector2(2.0, 6.0), size = 0.1, up = 1.6 })
			fx.scatter(FX.CHIP, pos, 16 * k, { dir = aim, spread = 0.9, speed = Vector2(1.5, 5.0), size = 0.06, up = 1.8, color = Vector3(0.10, 0.19, 0.035) })          # moss, torn off in clods
			fx.scatter(FX.CHIP, pos, 20 * k, { dir = aim, spread = 1.0, speed = Vector2(2.0, 7.0), size = 0.026 })
			fx.puff(pos, { dir = aim, spread = 1.0, count = 7 * k, speed = 2.6, size = 0.34, life = 1.1, color = FX.DUST_DARK, density = 0.8, buoy = 0.1 })
		"kuroha":
			fx.scatter(FX.FEATHER, pos, 24 * k, { shape = FX.S_FAN, dir = Vector3(0, 0, 1), spread = 0.3, radius = 0.12, speed = Vector2(3.0, 7.0), size = 0.14, up = 0.6, life = Vector2(0.9, 2.2) })
			fx.around(pos, FX.STREAK, 10 * k, Vector2(4, 8), Vector2(0.1, 0.22), 0.006, t)
		"seiran":
			fx.scatter(FX.LEAF, pos, 18 * k, { shape = FX.S_RING, radius = 0.3, spread = 0.1, speed = Vector2(1.0, 3.0), up = 1.4, swirl = 0.7, size = 0.13, color = _leaf(f) })
			fx.around(pos, FX.STREAK, 60 * k, Vector2(2.5, 6.0), Vector2(0.18, 0.4), 0.0055, t, 0.35)
		"hisame":
			fx.scatter(FX.NEEDLE, pos, 30 * k, { shape = FX.S_FAN, dir = Vector3(0, 0, 1), spread = 0.3, radius = 0.1, speed = Vector2(2.5, 7.0), up = 0.8, size = 0.13 })
			fx.sparks({ pos = pos, spread = 1.0, radius = 0.22, count = 190 * k, speed = Vector2(0.4, 3.0), life = Vector2(0.6, 1.7), size = Vector2(0.013, 0), type = FX.SNOW })
			fx.puff(pos, { count = 3 * k, speed = 0.8, size = 0.3, life = 0.9, color = FX.FROST, density = 0.3, buoy = -0.15, spread = 1.0 })
		"wukong":
			fx.scatter(FX.HAIR, pos, 34 * k, { shape = FX.S_FAN, dir = Vector3(0, 0, 1), spread = 0.4, radius = 0.1, speed = Vector2(2.0, 5.5), up = 1.0, size = 0.12 })
			fx.scatter(FX.HAIR, pos, 36 * k, { dir = aim, spread = 1.0, radius = 0.2, speed = Vector2(1.0, 4.0), up = 1.2, size = 0.085, color = Vector3(0.75, 0.36, 0.07) })
			fx.spark_cone(pos, aim, { count = 30 * k, speed = 7.0, spread = 0.9, tint = FX.MOLTEN, life = 0.3, size = 0.005 })
		"lingyu":
			fx.scatter(FX.ICE, pos, 20 * k, { shape = FX.S_FAN, dir = Vector3(0, 0, 1), spread = 0.35, radius = 0.1, speed = Vector2(2.0, 5.5), up = 1.2, size = 0.11, color = Vector3(0.05, 0.62, 0.34) })
			fx.scatter(FX.PETAL, pos, 24 * k, { dir = aim, spread = 1.0, radius = 0.2, speed = Vector2(1.0, 4.5), up = 1.2, size = 0.095, color = (col.accent as Vector3) * 0.85 })
		"hitman":
			if knife:
				_slash(f, pos, k)
				return
			# hot metal: heavy orange sparks that arc down and bounce
			fx.spark_cone(pos, aim, { count = 60 * k, speed = 7.0, spread = 0.95, tint = FX.MOLTEN, life = 0.6, size = 0.005, up = 1.6 })
			fx.scatter(FX.CASING, pos, 9 * k, { dir = aim, spread = 0.8, speed = Vector2(1.5, 4.5), up = 2.0, size = 0.078 })
			fx.puff(pos, { dir = aim, spread = 0.6, count = 7 * k, speed = 1.8, size = 0.3, life = 1.2, color = Vector3(0.10, 0.10, 0.115), density = 0.85, buoy = 0.5, variant = FX.WISP })
		"jackpot":
			fx.scatter(FX.COIN, pos, 14 * k, { dir = aim, spread = 0.8, speed = Vector2(1.5, 5.0), up = 2.0, size = 0.058 })
			for c: Vector3 in [Vector3(0.95, 0.05, 0.55), Vector3(0.05, 0.85, 0.35), Vector3(1.0, 0.72, 0.08), Vector3(0.08, 0.45, 1.0)]:
				fx.scatter(FX.CONFETTI, pos, 11 * k, { dir = aim, spread = 1.0, radius = 0.15, speed = Vector2(1.0, 5.0), up = 1.6, color = c })
			for c: Vector3 in [Vector3(0.55, 0.02, 0.03), Vector3(0.02, 0.28, 0.12)]:
				fx.scatter(FX.TOKEN, pos, 4 * k, { dir = aim, spread = 0.8, speed = Vector2(1.5, 4.5), up = 2.0, color = c, size = 0.065 })

## A light hit: a small tint and one or two pieces of the fighter's matter.
func _tap(f: int, pos: Vector3, dir: Vector3, power: float, knife: bool) -> void:
	var t := FX.tint(f); var col: Dictionary = Palette.of(f)
	var aim := Vector3(dir.x, absf(dir.y) * 0.6 + 0.35, 0.0).normalized()
	fx.spark_cone(pos, dir, { count = 8 + power * 50, speed = 5 + power * 6, spread = 0.6, tint = t, life = 0.22, size = 0.005 })
	var one := { dir = aim, spread = 0.7, radius = 0.05, speed = Vector2(1.0, 3.0), up = 1.2 }
	match _id(f):
		"raiken": fx.around(pos, FX.ARC, 3, Vector2(0.15, 0.35), Vector2(0.05, 0.1), 0.006, t)
		"enma": fx.sparks({ pos = pos, dir = aim, spread = 0.7, count = 3, speed = Vector2(1, 3), life = Vector2(0.4, 0.9), size = Vector2(0.018, 0), type = FX.COAL, tint = t })
		"gozan": fx.scatter(FX.CHIP, pos, 2, one)
		"kuroha": fx.scatter(FX.FEATHER, pos, 2, one)
		"seiran": fx.scatter(FX.LEAF, pos, 2, one.merged({ color = _leaf(f) }))
		"hisame": fx.scatter(FX.NEEDLE, pos, 2, one.merged({ size = 0.09 }))
		"wukong": fx.scatter(FX.HAIR, pos, 2, one)
		"lingyu": fx.scatter(FX.PETAL, pos, 2, one.merged({ color = (col.accent as Vector3) * 0.85 }))
		"hitman":
			if knife: _slash(f, pos, 0.5)
			else: fx.scatter(FX.CASING, pos, 1, one)
		"jackpot":
			fx.scatter(FX.COIN, pos, 1, one)
			fx.scatter(FX.CONFETTI, pos, 2, one)

func _block(e: Dictionary) -> void:
	# flat, wide fan of blue-white sparks standing across the blow; its plane leans toward the camera so it reads as an ellipse, not a line
	var d: Vector3 = e.get("dir", Vector3.RIGHT)
	var lean := Vector3((signf(d.x) if d.x != 0.0 else 1.0) * 0.62, 0.05, 0.75).normalized()
	fx.sparks({ pos = e.pos, dir = lean, shape = FX.S_FAN, spread = 0.25, radius = 0.06, count = 90 + e.get("power", 0.4) * 260, speed = Vector2(3, 12), life = Vector2(0.12, 0.42), size = Vector2(0.0065, 0), type = FX.SPARK, tint = FX.BLOCK, up = 0.4 })
	fx.dust_ring(e.pos, { radius = 0.3, speed = 2.6, size = 0.2, count = 14, life = 0.6, density = 0.55 })
	fx.push(e.pos, 1.8, 4)

func _clash(e: Dictionary) -> void:
	var power: float = e.get("power", 0.8); var pos: Vector3 = e.pos
	if e.get("hold", false):
		fx.sparks({ pos = pos, spread = 1.0, count = 240, radius = 0.08, speed = Vector2(3, 12), life = Vector2(0.15, 0.5), size = Vector2(0.008, 0), type = FX.SPARK })
		fx.push(pos, 2.5, 4)
		return
	fx.sparks({ pos = pos, spread = 1.0, count = 500 + power * 500, radius = 0.08, speed = Vector2(4, 17), life = Vector2(0.18, 0.75), size = Vector2(0.008, 0), type = FX.SPARK })
	fx.spark_cone(pos, Vector3.UP, { count = 120, spread = 1.0, speed = 9.0, tint = FX.BLOCK })
	fx.flakes(pos, Vector3.UP, 30)
	fx.dust_ring(pos, { radius = 0.4, speed = 7 + power * 3, size = 0.45, count = 44, life = 1.4 })
	fx.push(pos, 4, 10)

# ---- motion -----------------------------------------------------------------------------------

func _dash(e: Dictionary, back: bool) -> void:
	var dir: Vector3 = e.get("dir", Vector3.RIGHT)
	var sgn := 1.0 if dir.x >= 0.0 else -1.0
	var v := _view(e.f)
	var travel: float = sgn if not back else -sgn * (v.facing if v else sgn)
	var d := Vector3(-travel, 0.35, 0)
	fx.puff(FX.ground(e.pos, 0.18), { dir = d, spread = 0.55, count = 12, speed = 3.4, size = 0.42, life = 1.0, density = 0.85 })
	fx.sparks({ pos = FX.ground(e.pos, 0.05), dir = d, spread = 0.5, count = 24, speed = Vector2(1, 5), life = Vector2(0.3, 0.9), size = Vector2(0.006, 0), type = FX.EMBER })
	fx.scatter(FX.CHIP, FX.ground(e.pos, 0.05), 5, { dir = d, spread = 0.4, size = 0.022, speed = Vector2(1, 4) })
	dashes[e.f] = { t = 0.0, last = e.pos }

func _airdash(e: Dictionary) -> void:
	var dir: Vector3 = e.get("dir", Vector3.UP)
	fx.puff(e.pos, { dir = -dir, spread = 0.5, count = 6, speed = 3.0, size = 0.3, life = 0.5, density = 0.45, color = FX.DUST_PALE, variant = FX.WISP })
	fx.push(e.pos, 1.6, 4)

func _footstep(e: Dictionary) -> void:
	fx.puff(FX.ground(e.pos, 0.09), { count = 4, speed = 1.1, size = 0.2 + minf(0.12, e.get("speed", 4.0) * 0.008), life = 0.75, density = 0.75, up = 0.15 })

func _jump(e: Dictionary) -> void:
	fx.dust_ring(e.pos, { radius = 0.25, speed = 3.4, size = 0.24, count = 18, life = 0.9, density = 0.85 })

func _impact(e: Dictionary, gain: float) -> void:
	var s := minf(1.4, e.get("speed", 6.0) / 14.0) * gain
	fx.dust_ring(e.pos, { radius = 0.2 + s * 0.35, speed = 2.5 + s * 9, size = 0.2 + s * 0.4, count = 14 + s * 30, life = 0.9 + s * 0.6, density = 0.85 })
	if s > 0.55:
		fx.puff(FX.ground(e.pos, 0.3), { count = 6 + s * 10, speed = 2 + s * 3, size = 0.3 + s * 0.4, life = 1.6, color = FX.DUST_DARK, up = s * 2 })
		fx.embers(FX.ground(e.pos), { count = 30 * s, speed = 4.0, radius = 0.5 })
		fx.scatter(FX.CHIP, FX.ground(e.pos, 0.08), 16 * s, { spread = 0.9, speed = Vector2(1.5, 3.0 + s * 3), up = 2.0, radius = 0.35 })

func _wallbounce(e: Dictionary) -> void:
	fx.puff(e.pos, { count = 16, speed = 4.0, size = 0.5, life = 1.3 })
	fx.spark_cone(e.pos, e.get("dir", Vector3.UP), { count = 120, spread = 0.8 })
	fx.scatter(FX.CHIP, e.pos, 20, { dir = e.get("dir", Vector3.UP), speed = Vector2(2, 6) })

func _slide(e: Dictionary) -> void:
	var d: Vector3 = e.get("dir", Vector3.RIGHT)
	fx.puff(FX.ground(e.pos), { dir = Vector3(-signf(d.x), 0.5, 0), spread = 0.5, count = 7, speed = 3.0, size = 0.32, life = 0.9 })

func _teleport(e: Dictionary) -> void:
	var id := _id(e.f)
	for at: Vector3 in [e.from, e.to]:
		var p := at + Vector3(0, 1, 0)
		var smoke_color: Vector3 = FX.DUST_PALE
		if id == "enma": smoke_color = FX.HELL_SMOKE
		elif id == "kuroha": smoke_color = Vector3(0.09, 0.06, 0.15)
		fx.puff(p, { count = 7, speed = 1.6, size = 0.36, life = 0.55, density = 0.55, color = smoke_color, radius = 0.3, variant = FX.WISP })
		fx.sparks({ pos = p, spread = 1.0, count = 70, radius = 0.35, speed = Vector2(1, 5), life = Vector2(0.2, 0.55), size = Vector2(0.007, 0), type = FX.SPARK, tint = FX.tint(e.f) })
		fx.dust_ring(at, { radius = 0.2, speed = 3.0, size = 0.2, count = 14, life = 0.7, density = 0.7 })
		if id == "kuroha": fx.scatter(FX.FEATHER, p, 16, { spread = 1.0, radius = 0.35 })

# ---- energy -----------------------------------------------------------------------------------

func _charge_start(e: Dictionary) -> void: charging[e.f] = { t = 0.0, pulse = 0.0, acc = {}, dt = 0.0 }

func _charge_stop(e: Dictionary) -> void:
	if charging[e.f] == null: return
	charging[e.f] = null
	_release(e.f, 0.7)

func _release(f: int, power: float) -> void:
	var p := _hands(f)
	fx.sparks({ pos = p, spread = 1.0, count = 130 + power * 260, radius = 0.12, speed = Vector2(4, 8 + power * 8), life = Vector2(0.2, 0.6), size = Vector2(0.008, 0), type = FX.SPARK, tint = FX.tint(f) })
	if _id(f) == "enma": fx.puff(p, { count = 6, speed = 2.5, size = 0.4, life = 1.1, color = FX.HELL_SMOKE, density = 0.8, spread = 1.0 })

func _powerup(e: Dictionary) -> void:
	var at := FX.ground(e.pos); var t := FX.tint(e.f)
	fx.dust_ring(at, { radius = 0.6, speed = 13.0, size = 0.46, count = 54, life = 1.6, density = 0.85 })
	fx.dust_ring(at, { radius = 0.3, speed = 5.0, size = 0.25, count = 18, life = 1.2, density = 0.6 })
	fx.embers(at, { count = 220, speed = 7.0, radius = 0.9, tint = t, up = 2.5 })
	fx.spark_cone(at + Vector3(0, 0.8, 0), Vector3.UP, { count = 190, spread = 0.85, speed = 13.0, tint = t, life = 0.6 })
	_flavor(e.f, at + Vector3(0, 0.7, 0), Vector3.UP, 1.8, { spread = 0.95, speed = Vector2(2, 6), up = 2.0, radius = 0.6 })
	fx.scatter(FX.CHIP, at, 14, { spread = 1.0, radius = 0.8, speed = Vector2(2, 5), up = 2.5, size = 0.03 })
	fx.push(at, 6, 12)

# ---- projectiles ------------------------------------------------------------------------------

## What a shot is made of: by its kind (game/roster.gd), else by who fired it.
const SHOTS := { boulder = "gozan", feather = "kuroha", ice = "hisame", staff = "wukong", jade = "lingyu", bullet = "hitman", rocket = "rocket", coin = "jackpot", spear = "enma", tornado = "tornado" }

func _style(p: Dictionary) -> String: return SHOTS.get(p.get("kind", ""), _id(p.f))

func _projectile_spawn(e: Dictionary) -> void:
	var p: Dictionary = e.p
	trails.append({ p = p, last = p.pos, acc = {}, moved = 0.0, small = 0.0, dt = 0.0 })
	var f: int = p.f; var style := _style(p); var d: Vector3 = (p.vel as Vector3).normalized()
	if style == "hitman":
		fx.gunsmoke(p.pos, d, 9)
		fx.spark_cone(p.pos, d, { count = 40, speed = 14.0, spread = 0.15, life = 0.18 })
		fx.scatter(FX.CASING, p.pos - d * 0.55, 2, { dir = Vector3(-d.x * 0.4, 1, 0.5), spread = 0.25, speed = Vector2(2, 3), up = 0.5 })
	elif style == "rocket":
		fx.gunsmoke(p.pos - d * 0.9, -d, 24)                       # backblast
		fx.spark_cone(p.pos - d * 0.9, -d, { count = 120, speed = 11.0, spread = 0.4, life = 0.3 })
		fx.dust_ring(p.pos, { radius = 0.4, speed = 5.0, size = 0.3, count = 20, life = 1.0, density = 0.6 })
	elif style != "jackpot": _release(f, 0.2)

func _projectile_hit(e: Dictionary) -> void:
	var p: Dictionary = e.p; var f: int = p.f; var style := _style(p); var at: Vector3 = e.pos
	var power: float = 0.3 + p.get("power", 0.5) * (0.2 if e.get("blocked", false) else 0.6)
	match style:
		"rocket":
			fx.explosion(at + Vector3(0, 0, -0.4), 0.7)
			fx.scatter(FX.CHIP, at, 18, { spread = 1.0, speed = Vector2(2, 6), up = 2.0 })
		"raiken", "enma", "kuroha":
			fx.explosion(at, power, f)
			_flavor(f, at, Vector3.UP, 1.0, { spread = 1.0 })
		"hitman":
			fx.spark_cone(at, -(p.vel as Vector3).normalized(), { count = 70, speed = 10.0, spread = 0.7, life = 0.3 })
			fx.puff(at, { count = 3, speed = 1.5, size = 0.18, life = 0.5, color = FX.GUNSMOKE, density = 0.5 })
		"jackpot":
			fx.scatter(FX.COIN, at, 6, { spread = 1.0, speed = Vector2(1, 3.5), up = 1.8 })
			fx.spark_cone(at, Vector3.UP, { count = 50, spread = 1.0, speed = 6.0, tint = FX.HOT, life = 0.3 })
		_:
			# ice, air, stone and jade do not burn: a burst of the material itself
			fx.spark_cone(at, Vector3.UP, { count = 80 + power * 150, spread = 1.0, speed = 9.0, tint = FX.tint(f) })
			fx.puff(at, { count = 5, speed = 3.0, size = 0.26, life = 0.7, spread = 1.0, color = FX.FROST if style == "hisame" else FX.DUST, density = 0.34 })
			fx.push(at, 2.5, 6)
			if style == "tornado":
				fx.scatter(FX.LEAF, at, 24, { spread = 1.0, radius = 0.35, speed = Vector2(1.5, 5), color = _leaf(f) })
				fx.stop("sig%dtornado" % f)
			else: _flavor(f, at, Vector3.UP, 1.3, { spread = 1.0 })

func _leaf(f: int) -> Vector3: return (Palette.of(f).main as Vector3).lerp(FX.prop_color(FX.LEAF), 0.6) * 0.6

## A spinning column of leaves and wind standing on the ground under `at`. l carries the whole-particle remainders.
func _funnel(l: Dictionary, f: int, at: Vector3) -> void:
	at = FX.ground(at, 0.1)
	fx.scatter(FX.LEAF, at, FX.take(l, "leaf", 95), { shape = FX.S_RING, radius = 0.45, spread = 0.1, speed = Vector2(1, 2.5), up = 1.8, swirl = 1.6, color = _leaf(f), size = 0.11, life = Vector2(0.9, 1.6) })
	# stacked rings of wind, wider the higher they are
	for h in 6:
		var y := at + Vector3(0, 0.05 + h * 0.36, 0); var r := 0.28 + h * 0.11
		fx.smoke({ pos = y, shape = FX.S_SPIRAL, radius = r, count = FX.take(l, "w%d" % h, 17), speed = Vector2(2.4, 3.4), life = Vector2(0.28, 0.46), size = Vector2(0.14, 0.24 + h * 0.03), drag = 2.2, buoy = 1.5, variant = FX.WISP, color = FX.DUST_PALE, density = 0.85 })
		fx.sparks({ pos = y, shape = FX.S_SPIRAL, radius = r * 1.2, count = FX.take(l, "a%d" % h, 34), type = FX.SPARK, tint = FX.tint(f), speed = Vector2(3.5, 6), life = Vector2(0.1, 0.22), size = Vector2(0.0045, 0) })
	fx.push(at + Vector3(0, 1, 0), 1.8, -4, Vector3(0, 2, 0))

func _trail(t: Dictionary) -> void:
	var p: Dictionary = t.p; var pos: Vector3 = p.pos; var f: int = p.f; var style := _style(p)
	if style == "tornado":
		_funnel(t, f, pos)
		return
	var moved := pos.distance_to(t.last)
	if moved < 0.05 or moved > 4.0:
		if moved > 4.0: t.last = pos
		return
	t.moved += moved; t.small += moved
	var n := floorf(t.moved / 0.11); t.moved -= n * 0.11
	var m := floorf(t.small / 0.45); t.small -= m * 0.45        # one step every 45 cm for the solid things
	var line: Vector3 = pos - t.last; var last: Vector3 = t.last
	var tnt := FX.tint(f); var back := -line.normalized()
	var smoke := { pos = last, line = line, shape = FX.S_LINE, radius = 0.03, spread = 1.0, count = n, speed = Vector2(0.05, 0.4), life = Vector2(0.2, 0.45), size = Vector2(0.05, 0.16), drag = 2.0, buoy = 0.5 }
	var spark := { pos = last, line = line, shape = FX.S_LINE, radius = p.get("radius", 0.2), spread = 1.0, count = n * 3, speed = Vector2(0.3, 2.4), life = Vector2(0.15, 0.5), size = Vector2(0.0065, 0), type = FX.SPARK, tint = tnt }
	var drop := { dir = back, spread = 0.8, radius = 0.12, speed = Vector2(0.3, 1.8), up = 0.6 }
	match style:
		"enma":
			smoke.merge({ color = FX.HELL_SMOKE, density = 0.65, heat = 0.25, tint = f + 1 }); fx.smoke(smoke)
			spark.type = FX.EMBER; fx.sparks(spark)
		"hisame":
			smoke.merge({ color = FX.FROST, density = 0.55, buoy = -0.2, life = Vector2(0.4, 0.9), size = Vector2(0.08, 0.26), variant = FX.WISP }, true); fx.smoke(smoke)
			fx.sparks(spark); fx.scatter(FX.ICE, pos, m, drop.merged({ size = 0.05 }))
		"wukong":
			smoke.merge({ color = FX.CLOUD, density = 1.2, variant = FX.BALL, count = n * 0.7, size = Vector2(0.1, 0.22) }, true); fx.smoke(smoke)
			spark.count = n; fx.sparks(spark)
		"hitman":
			smoke.merge({ color = FX.GUNSMOKE, density = 0.6, variant = FX.WISP, life = Vector2(0.3, 0.7), size = Vector2(0.02, 0.1) }, true); fx.smoke(smoke)
			spark.count = n; spark.radius = 0.03; fx.sparks(spark)
		"rocket":
			smoke.merge({ color = FX.GUNSMOKE, density = 1.0, life = Vector2(0.7, 1.5), size = Vector2(0.1, 0.42), count = n * 1.6 }, true); fx.smoke(smoke)
			spark.type = FX.EMBER; spark.tint = FX.HOT; fx.sparks(spark)
		"gozan":
			smoke.merge({ color = FX.DUST, density = 0.8, size = Vector2(0.1, 0.3) }, true); fx.smoke(smoke)
			fx.scatter(FX.CHIP, pos, m * 2, drop)
		"kuroha":
			smoke.merge({ color = Vector3(0.08, 0.05, 0.14), density = 0.6, variant = FX.WISP }); fx.smoke(smoke)
			fx.sparks(spark); fx.scatter(FX.FEATHER, pos, m, drop)
		"seiran":
			fx.sparks(spark); fx.scatter(FX.LEAF, pos, m * 2, drop.merged({ color = _leaf(f) }))
		"lingyu":
			fx.sparks(spark); fx.scatter(FX.PETAL, pos, m * 3, drop.merged({ color = (Palette.of(f).accent as Vector3) * 0.85 }))
		"jackpot":
			fx.sparks(spark); fx.scatter(FX.COIN, pos, m * 2, drop)
		_:
			smoke.merge({ color = FX.soot(f), density = 0.3, tint = f + 1 }); fx.smoke(smoke)
			fx.sparks(spark)
	fx.push(pos, 1.2, 2)
	t.last = pos

# ---- beams ------------------------------------------------------------------------------------

func _beam_charge(e: Dictionary) -> void: beams[e.b.id] = { b = e.b, hit = null, acc = {}, dt = 0.0 }

func _beam_start(e: Dictionary) -> void:
	if not beams.has(e.b.id): _beam_charge(e)
	_release(e.b.f, 1.0)
	fx.dust_ring(e.b.origin, { radius = 0.5, speed = 9.0, size = 0.5, count = 40, life = 1.4 })
	fx.push(e.b.origin, 5, 10)

func _beam_hit(e: Dictionary) -> void:
	if beams.has(e.b.id): beams[e.b.id].hit = e.pos
	fx.explosion(e.pos + Vector3(0, 0, -0.5), 0.6, e.b.f)

func _beam_end(e: Dictionary) -> void:
	var o: Variant = beams.get(e.b.id)
	if o != null and o.hit != null: fx.explosion(o.hit + Vector3(0, 0, -0.5), 0.45)
	beams.erase(e.b.id)

func _beam_tick(o: Dictionary) -> void:
	var b: Dictionary = o.b; var f: int = b.f
	if b.phase == "charge" and _view(f):
		fx.sparks({ pos = _hands(f), shape = FX.S_SHELL, radius = 2.1, count = FX.take(o, "mote", 320), type = FX.MOTE | (f << 8), tint = FX.tint(f), speed = Vector2(1, 3), life = Vector2(0.45, 0.9), size = Vector2(0.008, 0) })
		fx.smoke({ pos = FX.ground(_pos(f)), shape = FX.S_SPIRAL, radius = 1.5, count = FX.take(o, "spiral", 26), speed = Vector2(2.4, 4), life = Vector2(0.6, 1), size = Vector2(0.1, 0.26), drag = 1.7, buoy = 0.5, variant = FX.WISP, color = FX.DUST_PALE, density = 0.8, up = 0.5 })
	elif b.phase == "fire" and b.length > 0.5:
		var origin: Vector3 = b.origin; var dir: Vector3 = b.dir
		var end: Vector3 = o.hit if o.hit != null else origin + dir * b.length
		var reach: float = minf(b.length, (o.hit as Vector3).distance_to(origin)) if o.hit != null else b.length
		var line := Vector3(dir.x * reach, 0, dir.z * reach)
		# dust walls torn up along both sides of the path: the far one towers, the near one stays low so the fighters read
		for side: float in [-1.0, 1.0]:
			var from := FX.ground(origin, 0.15); from.z += side * (0.45 + b.radius)
			fx.smoke({ pos = from, line = line, shape = FX.S_LINE, radius = 0.12, dir = Vector3(dir.x * 0.35, 0.4 if side > 0 else 0.85, side * 0.6), spread = 0.22, count = FX.take(o, "wall%d" % int(side), reach * (1.6 if side > 0 else 3.8)),
				speed = Vector2(1.5, 3.5 if side > 0 else 6.0), life = Vector2(0.7, 1.4), size = Vector2(0.12, 0.2 if side > 0 else 0.5), drag = 3.0, buoy = 0.35, variant = FX.PUFF, color = FX.DUST, density = 0.4 if side > 0 else 0.7 })
		fx.scatter(FX.CHIP, FX.ground(origin + dir * reach * randf(), 0.08), FX.take(o, "stones", 24), { spread = 0.8, speed = Vector2(2, 5), up = 2.0 })
		fx.sparks({ pos = origin, line = dir * reach, shape = FX.S_LINE, radius = b.radius * 0.9, dir = dir, spread = 0.45, count = FX.take(o, "ember", 420), speed = Vector2(2, 9), life = Vector2(0.4, 1.3), size = Vector2(0.01, 0), type = FX.EMBER, tint = FX.tint(f) })
		fx.sparks({ pos = end, dir = -dir, spread = 0.85, radius = 0.2, count = FX.take(o, "spray", 120), speed = Vector2(2, 16), life = Vector2(0.15, 0.8), size = Vector2(0.007, 0), type = FX.SPARK, tint = FX.tint(f) })
		fx.smoke({ pos = end, spread = 0.9, radius = 0.35, count = FX.take(o, "boom", 10), speed = Vector2(1, 3.2), life = Vector2(0.45, 0.95), size = Vector2(0.2, 0.52), drag = 3.5, buoy = 0.9, variant = FX.BALL, color = FX.soot(f), density = 0.85, heat = 1.1, tint = f + 1 })
		fx.push(end, 3, 4)

# ---- supers -----------------------------------------------------------------------------------

func _super_start(e: Dictionary) -> void:
	var at := _pos(e.f)
	fx.dust_ring(at, { radius = 0.4, speed = 5.0, size = 0.35, count = 30, life = 1.6, density = 0.8 })
	_flavor(e.f, at + Vector3(0, 0.4, 0), Vector3.UP, 1.2, { spread = 0.9, radius = 0.7, speed = Vector2(0.5, 2.5), swirl = 1.6 })

func _super_beat(e: Dictionary) -> void:
	var f: int = e.f
	beats[f] = str(e.beat)
	if e.beat == "slam" or e.beat == "finish":
		var victim: Vector3 = _pos(1 - f) if _view(1 - f) else e.pos
		fx.column(victim, 1.15, 1.5, f)
		_flavor(f, FX.ground(victim, 0.3), Vector3.UP, 2.5, { spread = 0.9, speed = Vector2(2, 7), up = 2.5, radius = 0.5 })
		fx.scatter(FX.CHIP, FX.ground(victim, 0.1), 40, { spread = 0.9, speed = Vector2(3, 8), up = 2.5, radius = 0.7, size = 0.075 })
	elif e.beat == "launch":
		fx.dust_ring(e.pos, { radius = 0.4, speed = 10.0, size = 0.45, count = 50, life = 1.5 })
		fx.embers(FX.ground(e.pos), { count = 120, speed = 6.0, radius = 0.6, tint = FX.tint(f), up = 3.0 })

# ---- signature moves ---------------------------------------------------------------------------

## signature {f, id, phase, pos, ...}: ids and phases as listed at the top of game/roster.gd.
func _signature(e: Dictionary) -> void:
	var f: int = e.f; var id: String = e.id; var phase: String = str(e.get("phase", ""))
	var p: Vector3 = e.pos if e.get("pos") != null else _pos(f)
	var v := _view(f); var facing: float = v.facing if v else 1.0
	var col: Dictionary = Palette.of(f)
	match id:
		"cancel":
			if phase == "flash": fx.sparks({ pos = p, spread = 1.0, count = 160, radius = 0.45, speed = Vector2(1.5, 7), life = Vector2(0.12, 0.34), size = Vector2(0.007, 0), type = FX.SPARK, tint = FX.BLOCK })
		"escape":
			if phase == "substitute":
				var from: Vector3 = (e.get("from", p) as Vector3) + Vector3(0, 1, 0)
				fx.scatter(FX.FEATHER, from, 30, { spread = 1.0, radius = 0.4, speed = Vector2(0.6, 3.5) })
				fx.puff(from, { count = 9, speed = 2.0, size = 0.4, life = 0.7, color = Vector3(0.07, 0.045, 0.13), density = 0.9, radius = 0.3, variant = FX.WISP })
			else:
				fx.dust_ring(p, { radius = 0.5, speed = 10.0, size = 0.34, count = 36, life = 0.9 })
				fx.spark_cone(p, Vector3.UP, { count = 220, spread = 1.0, speed = 12.0, tint = FX.BLOCK, life = 0.4 })
				fx.push(p, 4, 14)
		"sidestep": fx.puff(FX.ground(p, 0.1), { count = 6, speed = 1.6, size = 0.26, life = 0.7, density = 0.7, spread = 1.0 })
		"armor":
			fx.spark_cone(p, Vector3(-facing, 0.3, 0.4).normalized(), { count = 90, speed = 10.0, spread = 0.8, tint = FX.tint(f), life = 0.3 })
			fx.flakes(p, Vector3.UP, 16, 6.0, FX.tint(f))
			fx.scatter(FX.CHIP, p, 7, { spread = 1.0, size = 0.03 })
		"burn":
			var key := "burn%d_%.1f" % [f, p.x]
			if phase == "end": fx.stop(key)
			elif phase == "tick": fx.embers(p, { count = 26, speed = 2.5, radius = 0.2, tint = FX.tint(f), up = 2.0 })
			elif phase == "start":
				var at := FX.ground(Vector3(e.get("x", p.x), 0, 0), 0.08); var r: float = e.get("radius", 0.9)
				fx.linger(e.get("dur", 2.0), func(_dt: float, t: float, l: Dictionary):
					var k := 1.0 - t * t
					fx.smoke({ pos = at + Vector3(randf_range(-r, r), 0.05, randf_range(-0.35, 0.35)), spread = 0.15, radius = 0.08, count = FX.take(l, "fire", 26 * k), speed = Vector2(0.2, 1.0), life = Vector2(0.4, 0.8), size = Vector2(0.08, 0.24), drag = 2.0, buoy = 2.2, variant = FX.BALL, color = FX.soot(f), density = 0.75, heat = 1.0, tint = f + 1 })
					fx.embers(at, { count = FX.take(l, "ember", 60 * k), speed = 1.4, radius = r, tint = FX.tint(f), up = 1.6, life = 1.0 }), key)
		"wall":
			var at := Vector3(e.get("x", p.x), 0, 0)
			var tall: float = e.get("height", 2.0)
			if phase == "hit":
				fx.scatter(FX.CHIP, p, 16, { spread = 1.0, size = 0.055, speed = Vector2(1.5, 4.5) })
				fx.puff(p, { count = 6, speed = 2.0, size = 0.3, life = 0.9, spread = 1.0 })
				return
			var up := phase == "raise"
			for i in 5:
				var z := (i - 2) * 0.32
				fx.puff(FX.ground(at, 0.2) + Vector3(0, 0, z), { count = 4 if up else 7, speed = 2.6, size = 0.36, life = 1.2, up = 1.0, density = 0.9 })
				fx.scatter(FX.CHIP, FX.ground(at, 0.15) + Vector3(0, 0.0 if up else (i % 3) * 0.3 * tall, z), 7 if up else 13, { spread = 0.8, size = 0.05 if up else 0.085, speed = Vector2(1, 3.5 if up else 5.5), up = 2.0 })
			fx.dust_ring(at, { radius = 0.45, speed = 5.0 if up else 7.0, size = 0.3, count = 26, life = 1.1 })
		"clone":
			if phase == "strike": return
			var c := p if phase == "pop" else FX.ground(Vector3(e.get("x", p.x), 0, 0), 1.0)
			if _id(f) == "wukong": fx.cloud(c, 14, 0.42, 2.2)
			else:
				fx.scatter(FX.FEATHER, c, 34, { spread = 1.0, radius = 0.45, speed = Vector2(0.6, 3.5) })
				fx.puff(c, { count = 12, speed = 2.0, size = 0.42, life = 0.8, color = Vector3(0.07, 0.045, 0.13), density = 0.9, radius = 0.3, variant = FX.WISP })
			fx.sparks({ pos = c, spread = 1.0, count = 80, radius = 0.4, speed = Vector2(1, 4), life = Vector2(0.2, 0.6), size = Vector2(0.007, 0), type = FX.SPARK, tint = FX.tint(f) })
		"tornado":
			# the travelling funnel follows the projectile (_trail); these are the moments it does something
			if phase == "lift" or phase == "return":
				fx.scatter(FX.LEAF, p, 26, { spread = 1.0, radius = 0.35, speed = Vector2(1.5, 5), up = 2.0, color = _leaf(f) })
				fx.puff(p, { count = 8, speed = 3.0, size = 0.28, life = 0.6, spread = 1.0, variant = FX.WISP, color = FX.DUST_PALE })
			elif phase == "spawn":
				fx.linger(e.get("dur", 1.5), func(_dt: float, _t: float, l: Dictionary): _funnel(l, f, p), "sig%dtornado" % f)
		"icefield":
			var key := "ice%d" % f
			var at := FX.ground(Vector3(e.get("x", p.x), 0, 0), 0.08); var r: float = e.get("radius", 1.6)
			if phase == "end":
				fx.stop(key)
				fx.scatter(FX.ICE, at, 34, { shape = FX.S_RING, radius = 1.1, spread = 0.5, speed = Vector2(0.5, 2.0), up = 2.0 })
				fx.frost(at, 10, 1.0, 0.8)
				return
			fx.scatter(FX.ICE, at, 46, { shape = FX.S_RING, radius = r * 0.55, spread = 0.3, speed = Vector2(0.4, 2.2), up = 2.6, size = 0.135, life = Vector2(1.0, 2.4) })
			fx.frost(at, 26, 0.5, r * 2.0)
			fx.linger(e.get("dur", 4.0), func(_dt: float, t: float, l: Dictionary):
				if t > 0.95: return
				fx.smoke({ pos = at + Vector3(randf_range(-r, r), 0.02, randf_range(-0.8, 0.8)), spread = 1.0, radius = 0.3, count = FX.take(l, "mist", 16), speed = Vector2(0.1, 0.5), life = Vector2(1.0, 1.8), size = Vector2(0.2, 0.46), drag = 1.5, buoy = -0.1, variant = FX.ROLL, color = FX.FROST, density = 0.32 })
				fx.sparks({ pos = at, shape = FX.S_RING, radius = randf_range(0.2, r), count = FX.take(l, "glint", 60), type = FX.EMBER, tint = FX.BLOCK, speed = Vector2(0.05, 0.3), life = Vector2(0.3, 0.9), size = Vector2(0.006, 0) }), key)
		"stance":
			if phase == "end": return
			var c := p if p.y > 0.5 else p + Vector3(0, 1, 0)
			var caught := phase == "catch"
			fx.frost(p, 16 if caught else 8, 0.6, 3.5 if caught else 1.6)
			fx.sparks({ pos = c, shape = FX.S_SHELL, radius = 1.0, count = 90, type = FX.EMBER, tint = FX.BLOCK, speed = Vector2(0.2, 0.8), life = Vector2(0.4, 0.9), size = Vector2(0.008, 0), up = 0.5 })
			fx.scatter(FX.ICE, c, 20 if caught else 8, { shape = FX.S_SHELL, radius = 0.7, speed = Vector2(0.1, 2.5 if caught else 0.5), up = 1.8, size = 0.085 })
		"extend":
			if phase == "end": return
			var from := p if p.y > 0.4 else p + Vector3(0, 1.1, 0)
			var line := Vector3(facing * e.get("reach", 3.0), 0, 0)
			fx.cloud(from + line, 6, 0.22, 1.8)
			fx.smoke({ pos = from, line = line, shape = FX.S_LINE, radius = 0.04, spread = 1.0, count = 14, speed = Vector2(0.1, 0.6), life = Vector2(0.3, 0.6), size = Vector2(0.05, 0.13), drag = 3.0, variant = FX.BALL, color = FX.CLOUD, density = 1.1 })
			fx.sparks({ pos = from, line = line, shape = FX.S_LINE, radius = 0.1, spread = 1.0, count = 120, speed = Vector2(0.4, 3), life = Vector2(0.2, 0.6), size = Vector2(0.007, 0), type = FX.EMBER, tint = FX.HOT })
		"orbs":
			var broken := phase == "broken"
			fx.scatter(FX.PETAL, p, 30 if broken else 12, { spread = 1.0, radius = 0.25, speed = Vector2(0.4, 3.0 if broken else 1.6), size = 0.085, color = (col.accent as Vector3) * 0.85 })
			fx.sparks({ pos = p, shape = FX.S_SHELL, radius = 0.45, count = 70, type = FX.EMBER, tint = FX.tint(f), speed = Vector2(0.3, 1.2), life = Vector2(0.4, 0.9), size = Vector2(0.008, 0), up = 0.3 })
		"laser":
			if phase != "fire": return
			var from: Vector3 = e.get("from", _hands(f)); var d: Vector3 = ((e.get("to", from + Vector3(facing, 0, 0)) as Vector3) - from).normalized()
			fx.gunsmoke(from, d, 10)
			fx.spark_cone(from, d, { count = 60, speed = 18.0, spread = 0.1, life = 0.16 })
		"reload":
			var h := _hands(f)
			if phase == "start":
				fx.scatter(FX.CASING, h, 6, { dir = Vector3(-facing, 0.3, 0.6), spread = 0.4, speed = Vector2(0.6, 2.0), up = 0.8 })
				fx.gunsmoke(h + Vector3(facing * 0.45, 0.05, 0), Vector3(facing * 0.2, 1, 0), 8)
			else: fx.spark_cone(h, Vector3.UP, { count = 24, spread = 1.0, speed = 3.0, life = 0.25 })
		"reels":
			var head := Vector3(p.x, maxf(p.y, 2.0), p.z)
			if phase == "heal":
				fx.sparks({ pos = p + Vector3(0, 0.1, 0), shape = FX.S_SHELL, radius = 0.9, count = 160, type = FX.MOTE | (f << 8), tint = FX.tint(f), speed = Vector2(0.4, 1.4), life = Vector2(0.5, 1.2), size = Vector2(0.01, 0) })
				fx.scatter(FX.LEAF, FX.ground(p, 0.4), 12, { radius = 0.5, speed = Vector2(0.5, 1.5), color = (col.accent as Vector3) * 0.5 })
			elif phase == "dud":
				fx.puff(p + Vector3(0, 0.6, 0), { count = 12, speed = 0.9, size = 0.3, life = 1.2, color = FX.GUNSMOKE, buoy = 0.5 })
			elif phase.begins_with("stop") or phase == "result":
				fx.scatter(FX.COIN, head, 3, { spread = 0.6, speed = Vector2(0.8, 2.0), up = 1.5 })
				fx.sparks({ pos = head, spread = 1.0, radius = 0.1, count = 40, speed = Vector2(1, 4), life = Vector2(0.15, 0.4), size = Vector2(0.006, 0), type = FX.SPARK, tint = FX.tint(f) })
		"slam":
			if phase == "hit" or phase == "start": _slam(f, p)
			elif phase == "grab": fx.puff(FX.ground(p, 0.15), { count = 8, speed = 2.0, size = 0.3, life = 0.8, spread = 1.0 })
			elif phase == "mark" or phase == "coins_mark":
				var at := Vector3(e.get("x", p.x), 0, 0)
				fx.dust_ring(at, { radius = e.get("radius", 1.1), speed = 0.6, size = 0.14, count = 18, life = 0.6, density = 0.6 })
				if phase == "coins_mark":
					var above := at + Vector3(0, 3.4, 0)
					fx.linger(1.1, func(_dt: float, _t: float, l: Dictionary):
						fx.scatter(FX.COIN, above, FX.take(l, "coin", 70), { dir = Vector3.DOWN, spread = 0.25, radius = 0.8, speed = Vector2(0.5, 2.0), up = 0.0, size = 0.06, life = Vector2(1.6, 3.0) })
						fx.sparks({ pos = above, spread = 1.0, radius = 0.8, count = FX.take(l, "glint", 60), speed = Vector2(0.2, 1.5), life = Vector2(0.3, 0.9), size = Vector2(0.006, 0), type = FX.EMBER, tint = FX.HOT }), "coins%d" % f)

func _slam(f: int, p: Vector3) -> void:
	var g := FX.ground(p, 0.15)
	fx.dust_ring(g, { radius = 0.5, speed = 11.0, size = 0.55, count = 56, life = 1.5 })
	fx.scatter(FX.CHIP, g, 30, { shape = FX.S_RING, radius = 0.6, spread = 0.6, speed = Vector2(1.5, 4.5), up = 2.6, size = 0.065 })
	_flavor(f, g + Vector3(0, 0.3, 0), Vector3.UP, 1.6, { spread = 0.95, speed = Vector2(2, 5), up = 2.4, radius = 0.5 })

func _match_reset(_e: Dictionary) -> void: reset.call()

# ---- continuous emitters ----------------------------------------------------------------------

## Material that rises around a charging fighter.
func _aura(f: int, c: Dictionary, k: float, root: Vector3) -> void:
	var ring := FX.ground(root, 0.06)
	var up := { shape = FX.S_RING, radius = 0.6, spread = 0.05, speed = Vector2(0.1, 0.5), up = 5.0, life = Vector2(0.8, 1.4) }
	match _id(f):
		"gozan": fx.scatter(FX.CHIP, ring, FX.take(c, "a", 30 * k), up.merged({ up = 4.5, size = 0.065 }, true))
		"kuroha": fx.scatter(FX.FEATHER, ring, FX.take(c, "a", 26 * k), up.merged({ swirl = 1.2 }))
		"seiran": fx.scatter(FX.LEAF, ring, FX.take(c, "a", 36 * k), up.merged({ swirl = 1.2 }))
		"hisame":
			fx.scatter(FX.ICE, ring, FX.take(c, "a", 26 * k), up.merged({ up = 4.2, size = 0.09 }, true))
			fx.smoke({ pos = ring, shape = FX.S_RING, radius = 0.6, count = FX.take(c, "m", 14 * k), speed = Vector2(0.3, 1), life = Vector2(0.7, 1.3), size = Vector2(0.14, 0.34), drag = 2.0, buoy = -0.1, variant = FX.ROLL, color = FX.FROST, density = 0.55 })
		"wukong": fx.smoke({ pos = ring, shape = FX.S_RING, radius = 0.7, count = FX.take(c, "a", 16 * k), speed = Vector2(0.2, 0.8), life = Vector2(0.5, 0.9), size = Vector2(0.1, 0.26), drag = 2.0, buoy = 0.6, variant = FX.BALL, color = FX.CLOUD, density = 1.1 })
		"lingyu": fx.scatter(FX.PETAL, ring, FX.take(c, "a", 45 * k), up.merged({ swirl = 1.2, size = 0.08, color = (Palette.of(f).accent as Vector3) * 0.85 }))
		"hitman": fx.gunsmoke(ring + Vector3(randf_range(-0.5, 0.5), 0.1, 0.2), Vector3.UP, FX.take(c, "a", 14 * k))
		"jackpot": fx.scatter(FX.COIN, ring, FX.take(c, "a", 26 * k), up.merged({ up = 4.6, size = 0.055 }, true))

func update(dt: float) -> void:
	# motes home in on the hands even after the charge ends
	for f in 2:
		if _view(f): fx.attractor(f, _hands(f), 1.0)
	for f in 2:
		var v := _view(f)
		var c: Variant = charging[f]
		if c != null and v:
			c.t += dt; c.pulse -= dt; c.dt = dt
			var root := v.global_position; var k := minf(1.0, c.t * 1.4); var p := _hands(f); var t := FX.tint(f)
			fx.sparks({ pos = p, shape = FX.S_SHELL, radius = 1.8, count = FX.take(c, "mote", 120 * k + 20), type = FX.MOTE | (f << 8), tint = t, speed = Vector2(0.8, 2.6), life = Vector2(0.5, 1.0), size = Vector2(0.016 if _id(f) == "enma" else 0.01, 0) })
			fx.smoke({ pos = FX.ground(root), shape = FX.S_SPIRAL, radius = 1.8, count = FX.take(c, "spiral", 34 * k), speed = Vector2(3.6, 5), life = Vector2(0.6, 1.0), size = Vector2(0.1, 0.28), drag = 1.1, buoy = 0.8, variant = FX.WISP, color = FX.DUST_PALE, density = 0.85, up = 0.6 })
			fx.embers(FX.ground(root, 0.05), { count = FX.take(c, "ember", 50 * k), speed = 1.2, radius = 1.0, tint = t, up = 1.8 })
			if _id(f) == "enma": fx.smoke({ pos = p, spread = 0.5, radius = 0.12, count = FX.take(c, "soot", 12 * k), speed = Vector2(0.4, 1.2), life = Vector2(0.5, 1.0), size = Vector2(0.1, 0.3), drag = 2.0, buoy = 1.4, variant = FX.WISP, color = FX.HELL_SMOKE, density = 0.85 })
			_aura(f, c, k, root)
			if c.pulse <= 0.0:
				c.pulse = 0.34
				fx.dust_ring(root, { radius = 0.45, speed = 4 + k * 3, size = 0.16 + k * 0.05, count = 18, life = 0.7, density = 0.55 })
		var ds: Variant = dashes[f]
		if ds != null and v:
			ds.t += dt
			var root := v.global_position; var last: Vector3 = ds.last
			var moved := Vector2(root.x - last.x, root.z - last.z).length()
			if ds.t > 0.32 or root.y > 0.5: dashes[f] = null
			elif moved > 0.22 and moved < 4.0:
				var n := minf(8.0, floorf(moved / 0.22)); var sgn := signf(root.x - last.x)
				if sgn == 0.0: sgn = 1.0
				# low trail that rolls backwards and rises
				fx.smoke({ pos = FX.ground(last), line = Vector3(root.x - last.x, 0, root.z - last.z), shape = FX.S_LINE, radius = 0.1, dir = Vector3(-sgn, 0.45, 0), spread = 0.25, count = n * 3, speed = Vector2(0.5, 3), life = Vector2(0.7, 1.4), size = Vector2(0.18, 0.56), drag = 3.0, buoy = 0.75, variant = FX.ROLL, color = FX.DUST, density = 0.95 })
				ds.last = root
				fx.push(root + Vector3(0, 0.8, 0), 1.6, 3, Vector3(sgn * 3, 0, 0))
	for i in range(trails.size() - 1, -1, -1):
		if not trails[i].p.alive: trails.remove_at(i)
		else: _trail(trails[i])
	for o in beams.values():
		o.dt = dt
		_beam_tick(o)
