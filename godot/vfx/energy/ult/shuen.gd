extends "base.gd"
## HITMAN, SHUEN: no magic at all. Steel sparks off the knife, muzzle flashes, tracers, brass in the air, gun smoke, one rocket
## and a real fireball. The only light is what burns powder.

const Projectiles := preload("../projectiles.gd")

var rocket: Props.Prop
var rocket_t := -1.0
var from := Vector3.ZERO
var to := Vector3.ZERO
var fire_at := Vector3.ZERO
var burning := false

func sky() -> Array: return [Vector3(0.02, 0.019, 0.02), 0.28, Vector3(0.05, 0.042, 0.038), 0.0, 0, 0.0]

func begin() -> void: rocket = null; rocket_t = -1.0; burning = false

func _muzzle() -> Vector3:
	var tip := ap("weaponTip")
	var hand := ap("handR")
	# the pistol's barrel is short: never put the flash further than the weapon reaches
	return tip if part != "ult2" else hand + (tip - hand).limit_length(0.24)

func _shoot(aimed: Vector3) -> void:
	var m := _muzzle()
	var dir := (aimed - m).normalized()
	# the flash: a tongue of burning powder down the barrel line, a hot star at the mouth of it, and its light
	var s := shot(Kit.MUZZLE, m + dir * 0.34, 0.13); s.face = Kit.AXIS; s.dir = dir; s.box(0.55, 0.34, 0.72, 0.46); s.pull = 0.7; s.k = 1.2
	kit.star(m + dir * 0.1, 0.34, 0.11, f, randf() * PI, 7, 0.0, 0.7)
	kit.core(m + dir * 0.08, 0.19, 0.1, f, 0.0, 1.0, 1.2, 0.75)
	# the tracer: one thin line to the body and a little past it
	var tr := shot(Kit.BULLET, m.lerp(aimed, 0.55), 0.07); tr.face = Kit.AXIS; tr.dir = dir; tr.box(m.distance_to(aimed) * 0.45, 0.03, m.distance_to(aimed) * 0.45, 0.02); tr.pull = 0.4
	line(m, aimed + dir * (0.6 + randf()), 0.008, 0.11)
	var smoke := shot(Kit.SMOKE, m + dir * 0.15, 0.7); smoke.p0 = 1.0; smoke.p1 = 1.0; smoke.vel = dir * 0.9 + Vector3(0, 0.45, 0); smoke.drag = 2.0; smoke.size(0.05, 0.24); smoke.alpha = 0.7
	for i in 2: props._eject(m - dir * (0.34 + i * 0.05) + Vector3(0, 0.06, 0.1 + i * 0.05), dir)
	sparks(aimed, dir, 14.0, 6.0)
	flash(m + Vector3(0, 0, 0.35), Vector3(1.0, 0.72, 0.36), 190.0, 7.0, 0.13)

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var p: float = e.power
	match part:
		"ultIn", "ult1":
			# knife: a thin steel arc and a spray of sparks
			var s := shot(Kit.SLASH, pos, 0.12, Kit.NEUTRAL); s.ang = kit.angle(e.dir) + Kit.rnd(1.2) + 1.2; s.box(0.75, 0.16, 0.85, 0.18); s.p0 = 0.14 * signf(Kit.rnd()); s.pull = 0.5
			sparks(pos, e.dir + Vector3(0, 0.4, 0), 40.0, 9.0)
			for i in 5: kit.needle(pos, kit.screen_dir(kit.angle(e.dir) + Kit.rnd(1.0)) * (6.0 + randf() * 6.0), 0.22, 0.008, 0.12, Kit.NEUTRAL, 8.0)
			flash(pos + Vector3(0, 0, 0.5), Vector3(1.0, 0.85, 0.7), 25.0, 3.0, 0.08)
		"ult4":
			pass          # the explosion is its own picture
		_:
			sparks(pos, e.dir, 20.0 + p * 30.0, 7.0)
			dust(pos, 3.0, 0.18, 2.0, 0.7)

func _explode() -> void:
	var c := vp("pelvis")
	emit("explosion", { pos = c, power = 1.0 })
	emit("explosion", { pos = c + Vector3(d * 0.6, 0.3, -0.5), power = 0.7 })
	var g := ground(c, 0.05)
	emit("dustRing", { pos = g, radius = 0.8, speed = 14.0, size = 0.6, count = 60 })
	chips(g, 60.0, 11.0)
	rubble(g + Vector3(0, 0.3, 0), 12, 0.17, 8.0)
	kit.heat(c, 5.0, 0.5, 0.05)
	kit.decals.add(1, g, 2.6, 6.0, Kit.NEUTRAL, 0.0, 0.0)
	flash(c + Vector3(0, 0.6, 1.2), Vector3(1.0, 0.62, 0.28), 520.0, 18.0, 0.6)
	fire_at = g; burning = true

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"shot":
			_shoot(vp("chest") + Vector3(Kit.rnd(0.15), Kit.rnd(0.3), 0.1))
		"rocket":
			rocket = take("rocket")
			from = _muzzle(); to = vp("pelvis"); rocket_t = age
			var dir := (to - from).normalized()
			var s := shot(Kit.MUZZLE, from + dir * 0.3, 0.1); s.face = Kit.AXIS; s.dir = dir; s.box(0.5, 0.4, 0.8, 0.6); s.pull = 0.5
			emit("gunsmoke", { pos = from - dir * 0.9, dir = -dir, count = 26 })
			emit("gunsmoke", { pos = from, dir = dir, count = 10 })
			flash(from, Vector3(1.0, 0.7, 0.4), 140.0, 8.0, 0.12)
		"explosion": _explode()

func tick(dt: float) -> void:
	if rocket and rocket_t >= 0.0:
		var dur := 14.0 / 60.0
		var u := (age - rocket_t) / dur
		if part == "ult4" and t >= 34.0 or u >= 1.6:
			place(rocket, Vector3(0, -5, 0)); rocket_t = -1.0
		else:
			var p := from.lerp(to, minf(1.0, u))
			var dir := (to - from).normalized()
			place(rocket, p, aim(dir) * Basis(Vector3.BACK, age * 6.0) * Basis.from_scale(Vector3.ONE * 1.4))
			var flame := live(Kit.TONGUE, p - dir * 0.45, Kit.NEUTRAL if false else f); flame.face = Kit.AXIS; flame.dir = -dir; flame.box(0.3, 0.14, 0.3, 0.14)
			var sm := shot(Kit.SMOKE, p - dir * 0.6, 0.8); sm.p0 = 1.0; sm.p1 = 1.0; sm.vel = Vector3(0, 0.35, 0); sm.size(0.08, 0.34); sm.alpha = 0.8
			glow("rocket", p, Vector3(1.0, 0.6, 0.3), 14.0, 5.0, 0.5)
	if burning:
		var k := clampf(1.0 - (age - rocket_t) * 0.0, 0.0, 1.0)
		glow("fire", fire_at + Vector3(0, 0.7, 0.6), Vector3(1.0, 0.45, 0.14), 34.0 * k, 9.0, 0.6)
		if beat_every(3.0):
			var p := fire_at + Vector3(Kit.rnd(1.6), 0.08, -0.6 + Kit.rnd(0.6))
			emit("embers", { pos = p, count = 10, speed = 2.5, radius = 0.3 })
			var s := kit.tongue(p, Vector3(Kit.rnd(0.4), 1.4 + randf() * 1.4, 0), 0.16, 0.48, 0.1, 0.03, 0.4, f, 1.0, -0.3); s.k = 0.85
		if beat_every(9.0):
			var s := shot(Kit.SMOKE, fire_at + Vector3(Kit.rnd(1.2), 0.5, -0.8), 1.8); s.p0 = 1.0; s.p1 = 1.0; s.vel = Vector3(0.2, 0.8, 0); s.size(0.25, 0.9); s.alpha = 0.55
	elif part == "ult3" and beat_every(4.0, 14.0, 52.0):
		var s := shot(Kit.SMOKE, _muzzle(), 0.9); s.p0 = 1.0; s.p1 = 1.0; s.vel = Vector3(0, 0.5, 0); s.size(0.04, 0.18); s.alpha = 0.5
	if part == "ultEnd":
		if t < 24.0 and beat_every(5.0):
			var s := shot(Kit.SMOKE, _muzzle(), 0.8); s.p0 = 1.0; s.p1 = 1.0; s.vel = Vector3(0, 0.4, 0); s.size(0.03, 0.12); s.alpha = 0.45
