extends RefCounted
## What each ultimate does to the ground. The rules announce every effect with its exact tick: ult:fx { f, ult, name, pos, from, to, dur, long }
## (names in game/ultdata.gd); name "map" is the final strike and carries the lasting change. A guarded entry has no "map": nothing lasting.

const Sim := preload("sim.gd")
const Effects := preload("effects.gd")

const NAMES := { raiken = "tenrai", enma = "jigoku", gozan = "daisango", kuroha = "yamiyo", seiran = "tenpu", hisame = "zettai", wukong = "seiten", lingyu = "houou", hitman = "shuen", jackpot = "allin" }

var sim: Sim
var fx: Effects
var _rng := RandomNumberGenerator.new()

func _init(s: Sim, e: Effects) -> void:
	sim = s; fx = e; _rng.seed = 4321

func reset() -> void: _rng.seed = 4321

static func _floor(p: Vector3) -> Vector3: return Vector3(clampf(p.x, -12.5, 12.5), 0, clampf(p.z, -1.0, 1.0))

func _around(c: Vector3, angle: float, r: float) -> Vector3: return c + Vector3(cos(angle) * r, 0, sin(angle) * r)

## Both at once: the clash splits the ground where the powers meet, and the world tears open before it goes.
func beat(e: Dictionary) -> void:
	if e.get("ult", "") != "dual": return
	var c := _floor(e.pos)
	match e.get("beat", ""):
		"dualLock":
			fx.fissure(c, c + Vector3(0.3, 0, -5.0), 0.14, 0.4, 1.0, 3, 1.6)
			fx.fissure(c, c + Vector3(-0.3, 0, 4.0), 0.12, 0.35, 1.0, 2, 1.6)
			fx.mark({ kind = "char", pos = c, radius = 1.6 })
		"dualBreak":
			fx.crater(c, 1.8, 0.28, 5.0, true, 1.0)
			for k in 7:
				var a := k * TAU / 7.0 + 0.4
				fx.fissure(c, _around(c, a, 5.5), 0.13, 0.4, 1.0, 2, 0.5)

func effect(e: Dictionary) -> void:
	var f: int = e.get("f", 0)
	var v := _floor(e.pos)                       # the victim's feet, on the ground
	var from := _floor(e.get("from", e.pos))     # the attacker
	var dir := 1.0 if v.x >= from.x else -1.0
	match [e.get("ult", ""), e.get("name", "")]:
		# ---- raiken: dashes scorch glass, the bolt leaves a glassed crater
		["tenrai", "dash"]:
			var a := _rng.randf() * TAU
			var d := Vector3(cos(a), 0, sin(a) * 0.5) * 1.6
			fx.mark({ kind = "glass", pos = v - d, pos2 = v + d, radius = 0.09 })
			fx.mark({ kind = "char", pos = v - d, pos2 = v + d, radius = 0.2, amount = 0.55 })
			fx.scuff(v - d * 0.6, v + d * 0.4, 0.13, 0.04, 4.0, 420.0)
			fx.mark({ kind = "glass", pos = v, radius = 0.8, shape = "branches", seed = a })
		["tenrai", "map"]:
			fx.crater(v, 2.2, 0.34, 5.6, true, 0.9)
			fx.mark({ kind = "glass", pos = v, radius = 1.8 })
			fx.mark({ kind = "char", pos = v, radius = 2.4, shape = "ring" })
			fx.mark({ kind = "glass", pos = v, radius = 5.0, shape = "branches", seed = 11.0 })
			fx.mark({ kind = "char", pos = v, radius = 4.2, shape = "branches", seed = 29.0, amount = 0.8 })
		# ---- enma: a lava ring, and the lane stays split
		["jigoku", "throw_up"]: fx.blast(from, 0.8, 3.5, 2.2, 0.02)
		["jigoku", "map"]:
			fx.slam(v, 1.25)
			var last := _around(v, 0.0, 2.7)
			for k in range(1, 25):
				var next := _around(v, k / 24.0 * TAU, 2.7 + _rng.randf_range(-0.18, 0.18))
				fx.fissure(last, next, 0.16, 0.28, 1.0, 0, 0.0)
				last = next
			fx.mark({ kind = "char", pos = v, radius = 3.6, amount = 0.9 })
			fx.fissure(v, v + Vector3(0.7, 0, -7.5), 0.24, 0.55, 1.0, 4, 0.4)
			fx.fissure(v, v + Vector3(-0.8, 0, 6.0), 0.2, 0.5, 1.0, 3, 0.4)
			fx.fissure(v + Vector3(-2.6, 0, 0.45), v + Vector3(-6.0, 0, 0.9), 0.1, 0.25, 1.0, 1, 0.5)
			fx.fissure(v + Vector3(2.6, 0, -0.45), v + Vector3(6.0, 0, -0.8), 0.1, 0.25, 1.0, 1, 0.5)
		["jigoku", "flames"]: fx.mark({ kind = "char", pos = from, radius = 1.0 })
		# ---- gozan: stone hands, clapping walls, a torn pillar, a dropped slab: standing slabs and their holes
		["daisango", "stone_hands"]:
			for s: float in [-0.35, 0.35]: fx.dent(v + Vector3(s, 0, 0.1), 0.45, 0.09, 3.0, null, 0.0, 1.0)
		["daisango", "walls_rise"]:
			for s: float in [-1.15, 1.15]:
				var at := v + Vector3(s, 0, 0)
				fx.fissure(at + Vector3(0, 0, -1.6), at + Vector3(0, 0, 1.6), 0.22, 0.3, 0.0, 2, 0.3)
				sim.pieces.plates(at, 0.8, 3, 0.0, 1.3)
		["daisango", "walls_clap"]: fx.dent(v, 1.0, 0.14, 4.6, null, 0.0, 1.5)
		["daisango", "pillar_rise"]:
			var hole := Vector3(v.x - dir * 1.8, 0, -2.1)
			fx.crater(hole, 1.25, 0.42, 5.2, true, 0.0, null, 1.5)
			sim.pieces.standing(hole + Vector3(0, 0, -1.2), 3)
		["daisango", "pillar_swing"]: fx.blast(v, 1.4, 5.0, 2.6, 0.03)
		["daisango", "map"]:
			fx.crater(v, 2.4, 0.36, 5.8, true, 0.0, null, 1.5)
			sim.pieces.standing(v, 7)
		# ---- kuroha: cuts score the soil, feather blades leave their scars
		["yamiyo", "clone"]:
			var a := _rng.randf() * PI
			var d := Vector3(cos(a), 0, sin(a) * 0.6) * 1.3
			fx.fissure(v - d, v + d * 0.8, 0.055, 0.08, 0.0, 0, 0.06)
			fx.mark({ kind = "char", pos = v - d, pos2 = v + d, radius = 0.07 })
		["yamiyo", "wings"]: fx.blast(v, 1.4, 4.0, 2.0, 0.015)
		["yamiyo", "map"]:
			fx.crater(v, 1.6, 0.26, 5.0, true)
			fx.mark({ kind = "char", pos = v, radius = 1.4, amount = 0.7 })
			for k in 9:
				# a long narrow scar where each blade went in, the soil split a little past it on both sides
				var at := _around(v, k * 2.4, 1.9 + _rng.randf() * 2.0)
				var a := _rng.randf() * PI
				var d := Vector3(cos(a), 0, sin(a) * 0.7) * _rng.randf_range(0.3, 0.55)
				fx.fissure(at - d, at + d, 0.05, 0.11, 0.0, 0, 0.0)
				fx.mark({ kind = "char", pos = at - d * 1.5, pos2 = at + d * 1.5, radius = 0.09, amount = 0.9 })
		# ---- seiran: a spiral is carved into the soil as the tornado grows
		["tenpu", "gust"]: fx.blast(v, 1.0, 4.0, 1.6, 0.015)
		["tenpu", "tornado"]:
			fx.levitate("tornado", func() -> Variant: return v + Vector3(0, 0.3, 0), 3.2, 1.0, 1.4)
			_spiral(v, 3.6, 1.1)
		["tenpu", "air_collapse"]:
			fx.stop("tornado")
			fx.blast(v, 2.4, 7.0, 3.6, 0.07)
		["tenpu", "map"]:
			fx.dent(v, 1.1, 0.12, 4.0)
			fx.mark({ kind = "char", pos = v, radius = 3.6, shape = "spiral", amount = 0.6, seed = 8.0 })
		# ---- hisame: the lane is ice for the rest of the round
		["zettai", "snow"]: fx.mark({ kind = "frost", pos = from, radius = 2.4, amount = 0.6 })
		["zettai", "cut"]: fx.mark({ kind = "frost", pos = v + Vector3(-1.8, 0, 0.4), pos2 = v + Vector3(1.8, 0, -0.4), radius = 0.12 })
		["zettai", "ice_burst"]:
			fx.mark({ kind = "ice", pos = v, radius = 2.8 })
			fx.blast(v, 1.6, 5.0, 3.4, 0.03)
			sim.pieces.plates(v, 1.5, 7, 0.0, 1.0)
			for k in 7: fx.fissure(v, _around(v, k / 7.0 * TAU + 0.3, 2.6), 0.05, 0.08, 0.0, 1, 0.1)
		["zettai", "map"]:
			for k in 14:
				var j := k
				fx.after(k * 0.06, func() -> void:
					for s: float in [-1.0, 1.0]:
						var x := clampf(v.x + s * j * 1.05, -13.2, 13.2)
						fx.mark({ kind = "ice", pos = Vector3(x - s * 1.1, 0, 0), pos2 = Vector3(x, 0, 0), radius = 1.7, seed = j * 2.3 + s }))
		# ---- wukong: a trench as long as the staff
		["seiten", "staff_grow"]: fx.dent(v, 0.7, 0.09, 3.6)
		["seiten", "map"]:
			var a := v + Vector3(-dir * 3.8, 0, 0); var b := v + Vector3(dir * 3.4, 0, 0)
			fx.trench(a, b, 0.6, 0.34, 0.36, 0.28, 0.25, 6.0, 1.2)
			fx.mark({ kind = "gold", pos = a, pos2 = b, radius = 0.75, amount = 0.75 })
			fx.crater(b, 1.3, 0.24, 5.0, true)
			sim.pieces.plates(v, 1.1, 6)
		# ---- lingyu: orbiting orbs, falling swords, a lotus in the soil
		["houou", "orbs_orbit"]:
			for k in 5:
				var at := _around(v, k * TAU * 0.4 - 1.57, 1.3)
				fx.after(0.17 + k * 0.2, func() -> void:
					fx.mark({ kind = "jade", pos = at, radius = 0.5 })
					fx.dent(at, 0.36, 0.04, 2.4, null, 0.0, 0.7))
		["houou", "swords_ring"]: _lotus(v, 2.8)
		["houou", "sword_fall"]:
			sim.pieces.shards(v, _rng.randf_range(2.1, 2.5), 7)
			fx.dent(_around(v, _rng.randf() * TAU, 1.6), 0.4, 0.05, 3.0, null, 0.0, 0.7)
		["houou", "map"]:
			fx.blast(v, 1.4, 5.0, 2.6, 0.03)
			fx.mark({ kind = "jade", pos = v, radius = 2.8, shape = "lotus" })
		# ---- hitman: bullets, and the bazooka's crater with its burning cracks
		["shuen", "shot"]:
			var at := v + Vector3(_rng.randf_range(-0.9, 0.9), 0, _rng.randf_range(-0.7, 0.7))
			fx.blast(at, 0.3, 2.2, 1.6, 0.02)
			fx.mark({ kind = "char", pos = at, radius = 0.14, amount = 0.8, seed = at.x * 5.0 })
		["shuen", "map"]:
			fx.crater(v, 2.5, 0.45, 6.6, true, 1.0, null, 1.2)
			fx.mark({ kind = "char", pos = v, radius = 3.4 })
			fx.mark({ kind = "char", pos = v, radius = 5.5, shape = "branches", seed = 3.0, amount = 0.7 })
			sim.pieces.plates(v, 3.3, 9, 0.8, 1.2)
			for k in 6:
				var a := k * 1.13 + 0.3
				fx.fissure(_around(v, a, 1.9), _around(v, a + 0.2, 3.9), 0.08, 0.2, 0.9, 1, 0.3)
		# ---- jackpot: keys, the desk, and the machine that pays out
		["allin", "chair_roll"]: fx.scuff(from, from + Vector3(dir * 1.6, 0, 0), 0.14, 0.04, 3.0, 500.0)
		["allin", "keys"]: fx.blast(v, 0.8, 3.0, 2.0, 0.02)
		["allin", "desk_slam"]: fx.dent(v, 0.75, 0.09, 3.4)
		["allin", "coins"]:
			sim.pieces.coins(v, 2.6, 180, 4.5)
			sim.pieces.coins(v + Vector3(-3.2, 0, 0.4), 1.2, 40, 3.5)
			sim.pieces.coins(v + Vector3(3.4, 0, -0.5), 1.4, 50, 3.5)
		["allin", "map"]:
			fx.crater(v, 1.9, 0.27, 5.0, true)
			fx.mark({ kind = "gold", pos = v, radius = 2.8, amount = 0.85 })

func _spiral(c: Vector3, radius: float, seconds: float) -> void:
	for k in 12:
		var i := k
		fx.after(seconds * k / 12.0, func() -> void:
			fx.mark({ kind = "char", pos = c, radius = radius, shape = "spiral", reach = (i + 1) / 12.0, amount = 0.55, seed = 8.0 })
			# the grooves themselves: three arms of the same curve as the mark
			for arm in 3:
				for n in 3:
					var t0 := (i + n / 3.0) / 12.0; var t1 := (i + (n + 1) / 3.0) / 12.0
					var a := _around(c, (t0 * 1.6 + arm / 3.0 + 0.1667) * TAU, t0 * radius)
					var b := _around(c, (t1 * 1.6 + arm / 3.0 + 0.1667) * TAU, t1 * radius)
					sim.fissure(Vector2(a.x, a.z), Vector2(b.x, b.z), 0.09, 0.07, 0.0))

func _lotus(c: Vector3, radius: float) -> void:
	for k in 10:
		var i := k
		fx.after(k * 0.09, func() -> void:
			fx.mark({ kind = "jade", pos = c, radius = radius, shape = "lotus", reach = (i + 1) / 10.0 }))
	# shallow grooves along the outer petals
	for k in 8:
		var j := k
		fx.after(0.25 + k * 0.06, func() -> void:
			var last := Vector2.ZERO
			for n in 9:
				var ang := (j + n / 8.0) / 8.0 * TAU - TAU / 16.0
				var r := radius * (0.5 + 0.5 * pow(absf(cos(ang * 4.0)), 0.6))
				var p := Vector2(c.x + cos(ang) * r, c.z + sin(ang) * r)
				if n: sim.fissure(last, p, 0.055, 0.05, 0.0)
				last = p)
