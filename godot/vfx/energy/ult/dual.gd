extends "base.gd"
## The double ultimate: two powers, each with its fighter's own matter, push against each other; light grows out of the meeting
## point and the world cracks; both fall through the dark; they land in the new place.

var meet := Vector3(0, 1.3, 0)
var breaking := -1.0

func sky() -> Array: return [Vector3(0.008, 0.006, 0.02), 0.5, Vector3(0.03, 0.02, 0.05), 0.1, 0, 0.0]
func aura_level() -> float: return 0.7

func begin() -> void: breaking = -1.0

## One piece of fighter p's own matter, thrown from `from` toward `to`.
func _matter(p: int, from: Vector3, to: Vector3, speed: float) -> void:
	var dir := (to - from).normalized()
	var v := dir * speed + Vector3(0, Kit.rnd(1.2), Kit.rnd(0.8))
	var life := clampf(from.distance_to(to) / maxf(1.0, speed), 0.12, 0.5)
	var kind := -1
	match str(Core.fighter_ids[p]):
		"raiken": arcs.bolt(from, from.lerp(to, 0.45 + randf() * 0.55) + Vector3(0, Kit.rnd(0.5), 0), p, 0.04, 0.1, 1, 0.22)
		"enma": kit.tongue(from, v, 0.2, 0.6, 0.14, 0.05, life, p, 0.0)
		"gozan":
			var k := shot(Kit.ROCK, from, life, p); k.vel = v; k.size(0.11, 0.08); k.spin = Kit.rnd(9.0); k.k = 0.0
		"kuroha": kind = Kit.FEATHER
		"seiran": kind = Kit.WINDBLADE
		"hisame": kind = Kit.CRYSTAL
		"wukong": kind = Kit.CLOUD
		"lingyu": kind = Kit.JADE
		"hitman": kind = Kit.BULLET
		"jackpot": kind = Kit.COIN
	if kind >= 0:
		var k := shot(kind, from, life, p); k.vel = v; k.size(0.13, 0.09); k.p0 = 1.0
		if kind in [Kit.CRYSTAL, Kit.BULLET, Kit.FEATHER]:
			k.face = Kit.AXIS; k.dir = dir; k.box(0.24, 0.08, 0.2, 0.06)
		elif kind == Kit.WINDBLADE: k.ang = kit.angle(dir); k.size(0.1, 0.17)
		else: k.spin = Kit.rnd(8.0)

func beat(name: String) -> void:
	match name:
		"dualCharge":
			for p in 2: kit.ring(views[p].get_point("chest"), 2.2, 0.3, p, 0.07, -0.4)
		"dualBreak":
			breaking = 0.0
			flash(meet + Vector3(0, 0, 1.0), Vector3(0.9, 0.93, 1.0), 260.0, 20.0, 0.25)
			kit.star(meet, 2.0, 0.05, 0, 0.3, 14, 0.0, -0.9)
			kit.star(meet, 1.6, 0.05, 1, 0.55, 12, 0.0, -0.8)
			# the world cracks like a pane: straight broken lines out of the meeting point
			for i in 17:
				var a0 := i * TAU / 17.0 + Kit.rnd(0.12)
				var p0 := meet + Vector3(0, 0, -1.3)
				for seg in 3:
					a0 += Kit.rnd(0.45)
					var p1 := p0 + kit.screen_dir(a0) * (0.6 + randf() * 1.1)
					line(p0, p1, 0.028 - seg * 0.007, 0.55 + seg * 0.12, Kit.NEUTRAL)
					p0 = p1
		"dualFall": breaking = -1.0
		"dualLand":
			for p in 2:
				var g := ground(views[p].global_position, 0.05)
				kit.decals.add(0, g, 4.0, 0.6, p, 1.0, 1.2, 0.4, 0.5)

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos
	var p: int = e.attacker
	kit.star(pos, 0.8, 0.16, p, kit.angle(e.dir), 10, 0.8)
	for i in 8: _matter(p, pos, pos + kit.screen_dir(randf() * TAU), 5.0)

func tick(dt: float) -> void:
	var game: Variant = Core.mod.get("game")
	var clash: Variant = game.state.get("clash") if game else null
	if clash != null and clash.get("pos") != null: meet = clash.pos
	elif part in ["dualCharge", "dualMeet"]: meet = (views[0].get_point("chest") + views[1].get_point("chest")) * 0.5
	match part:
		"dualCharge":
			if beat_every(2.0):
				for p in 2:
					var c: Vector3 = views[p].get_point("chest")
					_matter(p, c + kit.screen_dir(randf() * TAU) * 1.5, c, 5.0)
		"dualLock":
			for p in 2:
				var c: Vector3 = views[p].get_point("chest") + Vector3(0, 0, 0.1)
				if beat_every(4.0): _matter(p, c.lerp(meet, 0.1) + Vector3(0, Kit.rnd(0.3) - 0.2, Kit.rnd(0.2)), c.lerp(meet, 0.75) + Vector3(0, -0.2, 0), 7.0)
				for k in 2:
					var pts := PackedVector3Array(); pts.resize(14)
					for j in 14:
						var u := j / 13.0
						var wob := sin(u * 8.0 - age * 22.0 + k * PI + p) * 0.18 * sin(u * PI)
						pts[j] = c.lerp(meet + Vector3(0, -0.2, 0), u * 0.82) + Vector3(0, wob * 0.6, cos(u * 8.0 - age * 22.0 + k * PI) * 0.12)
					ribbon(Kit.R_ENERGY, pts, 0.035, 0.09, 0.85, k * 0.37 + p * 0.2, p)
			if beat_every(20.0): emit("dustRing", { pos = ground(meet, 0.05), radius = 0.4, speed = 8.0, size = 0.35, count = 24 })
			glow("meet", meet + Vector3(0, 0, 1.2), Vector3(0.8, 0.85, 1.0), 12.0 + 6.0 * sin(age * 18.0), 8.0, 0.4)
		"dualBreak":
			breaking += dt
			var k := clampf(t / 50.0, 0.0, 1.0)
			# the light that swallows the picture: a core in layers, never just a white disc
			var s := live(Kit.CONVERGE, meet, 0); s.age = minf(0.99, k); s.size(1.4 + 1.2 * k); s.p0 = 1.0; s.pull = -0.8
			var o := live(Kit.ORB, meet, 1, 0.3); o.size(0.2 + k * k * 0.7); o.pull = -0.7
			var c := live(Kit.CORE, meet, Kit.NEUTRAL); c.size(0.15 + k * k * k * 0.45); c.pull = -0.6
			glow("meet", meet + Vector3(0, 0, 1.5), Vector3(0.9, 0.93, 1.0), 20.0 + 50.0 * k * k, 14.0, 0.1)
			if beat_every(3.0): chips(ground(meet + Vector3(Kit.rnd(5.0), 0, Kit.rnd(2.0)), 0.05), 14.0, 9.0)
		"dualFall":
			glow("meet", meet, Vector3.ZERO, 0.0)
			for p in 2:
				var c: Vector3 = views[p].get_point("pelvis")
				# they fall: their own matter and hard lines of air stream upward past them
				if beat_every(2.0):
					var from := c + Vector3(Kit.rnd(1.3), -1.6 - randf(), Kit.rnd(0.5) - 0.4)
					_matter(p, from, from + Vector3(0, 4, 0), 7.0)
				if beat_every(1.0):
					kit.needle(c + Vector3(Kit.rnd(3.0), -2.0 + Kit.rnd(1.5), -0.8 + Kit.rnd(0.5)), Vector3(0, 14.0, 0), 1.6, 0.014, 0.2, p, 1.0, 0.0)
				glow("fall%d" % p, c + Vector3(0, 0.3, 1.0), Palette.of(p).hot, 14.0, 4.5)
		"dualLand":
			for p in 2: glow("fall%d" % p, Vector3.ZERO, Vector3.ZERO, 0.0)
			if at(30.0):
				for p in 2:
					var g := ground(views[p].global_position, 0.05)
					emit("dustRing", { pos = g, radius = 0.5, speed = 10.0, size = 0.45, count = 40 })
					chips(g, 24.0, 6.0)
					for i in 14: _matter(p, g + Vector3(0, 0.3, 0), g + kit.screen_dir(i * TAU / 14.0) * 2.0, 6.0)
