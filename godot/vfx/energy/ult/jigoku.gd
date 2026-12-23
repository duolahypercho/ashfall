extends "base.gd"
## ENMA, JIGOKU: hell. Everything heats from below: a ring of molten ground, climbing tongues, black smoke, embers. Slow,
## heavy, orange light that breathes; the two great swings leave fat fire crescents.

var ring_at := Vector3.ZERO

func sky() -> Array: return [Vector3(0.03, 0.002, 0.001), 0.45, Vector3(0.14, 0.02, 0.002), 0.06, 2, 0.45]
func mood() -> Array: return [Vector3(1.0, 0.3, 0.05), 26.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.5

func begin() -> void: ring_at = Vector3.INF

func _lava(c: Vector3) -> void:
	ring_at = c
	kit.decals.add(4, c, 3.4, 7.0, f, 1.0)
	for i in 14:
		var an := i * TAU / 14.0
		var p := ground(c + Vector3(cos(an + Kit.rnd(0.25)) * (2.7 + randf() * 0.6), 0, sin(an) * (1.5 + randf() * 0.5)), 0.06)
		var h := 0.25 + randf() * randf() * 1.1
		var s := kit.tongue(p, Vector3(Kit.rnd(0.9), 0.8 + randf() * 2.2, 0), h * 0.35, h, h * (0.16 + randf() * 0.22), 0.04, 0.35 + randf() * 0.6, f, 1.0, 0.0); s.delay = randf() * 0.35; s.k = 0.7 + randf() * 0.5
	emit("embers", { pos = c + Vector3(0, 0.3, 0), count = 140, speed = 4.0, radius = 2.2, color = f })
	flash(c + Vector3(0, 0.6, 0.8), col().main, 260.0, 10.0, 0.5)

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var p: float = e.power
	var s := shot(Kit.PETALS, pos, 0.2 + p * 0.1); s.size(0.2, 0.7 + p * 0.9); s.p0 = 11; s.p1 = 1.6; s.p2 = 0.3; s.pull = 0.3
	for i in int(5 + p * 9):
		var dir := kit.screen_dir(kit.angle(e.dir) + Kit.rnd(1.8))
		kit.tongue(pos + dir * 0.25, dir * (3.0 + randf() * 5.0), 0.25, 0.7, 0.14, 0.05, 0.3, f, 5.0, 0.3)
	for i in 4:
		var k := shot(Kit.SMOKE, pos + kit.screen_dir(randf() * TAU) * 0.4, 0.7)
		k.vel = Vector3(Kit.rnd(0.6), 1.2 + randf(), 0); k.drag = 1.5; k.size(0.14, 0.5); k.alpha = 0.85; k.pull = -0.4
	emit("embers", { pos = pos, count = 40 + p * 100, speed = 4.0, radius = 0.3, color = f })
	flash(pos + Vector3(0, 0.3, 0.9), col().accent, 60.0 + p * 140.0, 9.0, 0.3)
	if part == "ult4" or p >= 0.99:
		var g := ground(Vector3(v().global_position.x, 0, 0), 0.05)
		emit("column", { pos = g, power = 1.0, duration = 1.1, color = f })
		_lava(g)
		kit.heat(pos, 4.5, 0.5, 0.04)
		chips(g, 40.0, 8.0)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"throw_up":
			for i in 10:
				var q := vp("pelvis") + Vector3(Kit.rnd(0.35), Kit.rnd(0.2), Kit.rnd(0.2))
				var s := kit.tongue(q, Vector3(0, -3.0 - randf() * 3.0, 0), 0.3, 0.8, 0.12, 0.04, 0.4, f, 2.0, 0.2); s.delay = i * 0.04
		"flames":
			_lava(afoot())

func beat(name: String) -> void:
	if name == "ult3" or name == "ult4": arcs.start(f, "weapon", "heavy")
	if name == "ultIn": kit.ring(ap("chest"), 1.8, 0.3, f, 0.05, -0.5)

func tick(dt: float) -> void:
	var hand := ap("handR")
	# the hand and the club smoulder throughout
	if beat_every(2.0, 0.0):
		var src := ap("weaponTip") if part in ["ult3", "ult4", "ultEnd"] else hand
		kit.tongue(src, Vector3(Kit.rnd(0.5), 1.5 + randf() * 1.5, 0), 0.08, 0.3, 0.07, 0.02, 0.28, f, 1.0, -0.2)
	if beat_every(6.0):
		emit("embers", { pos = ground(Vector3((a().global_position.x + v().global_position.x) * 0.5, 0, 0.2), 0.1), count = 18, speed = 2.0, radius = 2.4, color = f })
	if ring_at != Vector3.INF:
		var k := 0.8 + 0.2 * sin(age * 7.0)
		glow("lava", ring_at + Vector3(0, 0.25, 0.2), Vector3(1.0, 0.34, 0.05), 85.0 * k, 7.5, 0.3)
		if beat_every(3.0):
			var an := randf() * TAU
			var p := ground(ring_at + Vector3(cos(an) * (2.6 + randf() * 0.8), 0, sin(an) * (1.4 + randf() * 0.6)), 0.05)
			var h := 0.12 + randf() * randf() * 0.6
			kit.tongue(p, Vector3(Kit.rnd(0.8), 0.6 + randf() * 1.6, 0), h * 0.3, h, h * (0.18 + randf() * 0.2), 0.02, 0.25 + randf() * 0.4, f, 1.0, -0.2).k = 0.7 + randf() * 0.4
	match part:
		"ultIn":
			if beat_every(2.0):
				var s := shot(Kit.SMOKE, ap("pelvis") - Vector3(d * 0.4, Kit.rnd(0.5), 0.2), 0.5); s.size(0.2, 0.55); s.alpha = 0.8
		"ult1":
			glow("grip", ap("head") + Vector3(0, -0.2, 0.7), col().accent, 14.0 + 8.0 * sin(age * 9.0), 4.0)
		"ult4":
			# both fall wrapped in fire
			if t > 20.0:
				for who in [ap("weaponTip"), vp("chest")]:
					var s := kit.tongue(who + Vector3(Kit.rnd(0.15), 0.1, -0.1), Vector3(-d * 1.0, 4.0 + randf() * 3.0, 0), 0.25, 0.8, 0.22, 0.06, 0.24, f, 3.0, -0.3)
					s.k = 0.9
				glow("comet", ap("weaponTip"), col().hot, 30.0, 8.0, 0.4)
