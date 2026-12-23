extends "base.gd"
## HISAME, ZETTAI: stillness. The colour drains to winter, snow hangs where it is, a breath shows, one hair-thin cut that does
## nothing, and then, late, the ice bursts.

var flakes: Array = []          # [pos, size, seed]
var cut_age := -1.0
var cut_at: Array = []
var cut_a := Vector3.ZERO
var cut_b := Vector3.ZERO
var shards: Array = []          # [pos, dir, len, born]
var burst_age := -1.0

func sky() -> Array: return [Vector3(0.012, 0.026, 0.065), 0.32, Vector3(0.04, 0.07, 0.13), 0.04, 6, 0.45]
func mood() -> Array: return [Vector3(0.42, 0.62, 1.0), 16.0]     # the ultimate's colour as a light in the scene

func begin() -> void: flakes.clear(); shards.clear(); cut_age = -1.0; burst_age = -1.0; cut_at = []

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos
	if e.power >= 0.99:
		_burst()
		return
	line(pos - Vector3(d * 0.8, 0, -0.2), pos + Vector3(d * 0.5, 0, 0.2), 0.03, 0.16)
	for i in 8: kit.piece(Kit.FLAKE, pos, kit.screen_dir(randf() * TAU) * (1.0 + randf() * 2.0), 0.05 + randf() * 0.05, 0.6, f, 0.6, 4.0).spin = 2.0
	flash(pos + Vector3(0, 0, 0.8), col().hot, 40.0, 5.0, 0.2)

func _burst() -> void:
	if burst_age >= 0.0: return
	burst_age = age
	var c := vp("pelvis")
	var g := ground(c, 0.02)
	for i in 30:
		var an := -0.25 + randf() * (PI + 0.5)
		var dir := Vector3(cos(an), sin(an), Kit.rnd(0.5)).normalized()
		shards.append([c + dir * 0.45, dir, 0.18 + randf() * randf() * 1.6, age + randf() * 0.05])
	for i in 9:
		var x := g.x + Kit.rnd(1.6)
		shards.append([Vector3(x, g.y, Kit.rnd(0.7)), Vector3((x - g.x) * 0.45, 1.0, 0).normalized(), 0.3 + randf() * 0.55, age + randf() * 0.12])
	emit("ice", { pos = c, count = 90, speed = 9.0, spread = 1.0 })
	emit("frost", { pos = g, count = 26, radius = 1.4 })
	kit.ring(c, 3.2, 0.34, f, 0.05, -0.5)
	kit.decals.add(2, g, 2.5, 8.0, f, 0.8)
	for i in 18: kit.piece(Kit.FLAKE, c, kit.screen_dir(i * TAU / 18.0) * (4.0 + randf() * 5.0), 0.12, 0.7, f, 1.0, 4.0).spin = 3.0
	kit.heat(c, 3.5, 0.35, 0.03)
	flash(c + Vector3(0, 0.4, 1.2), col().core, 300.0, 12.0, 0.45)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"snow":
			for i in 90: flakes.append([Vector3(vfoot().x + Kit.rnd(5.0), 0.15 + randf() * 3.0, Kit.rnd(2.0)), 0.018 + randf() * 0.04, randf()])
		"cut":
			cut_age = age; cut_at = mark()
			var c := vp("chest")
			cut_a = c + Vector3(-3.6, -0.3, 0.45); cut_b = c + Vector3(3.6, 0.45, 0.45)
		"ice_burst": _burst()

func tick(dt: float) -> void:
	if flakes.is_empty() and part in ["ult2", "ult3"]: fx("snow", {})
	# snow that barely moves
	for fl: Array in flakes:
		fl[0].y -= dt * 0.05
		var s := live(Kit.FLAKE, fl[0], -1, fl[2]); s.size(fl[1]); s.ang = fl[2] * TAU + age * 0.15; s.pull = 0.0
	if part == "ult1" and beat_every(34.0, 4.0):
		var mouth := ap("head") + Vector3(a().facing * 0.14, -0.06, 0.05)
		for i in 4:
			var s := shot(Kit.SMOKE, mouth, 1.1, Kit.NEUTRAL); s.p0 = 1.0; s.p1 = 1.0; s.vel = Vector3(a().facing * (0.25 + i * 0.08), 0.05 + randf() * 0.1, 0); s.size(0.03, 0.14); s.alpha = 0.45; s.delay = i * 0.06
	if cut_age >= 0.0:
		# one razor line, three ticks of light, then only the frost it left in the air
		var n := since(cut_at)
		var pts := PackedVector3Array(); pts.resize(10)
		var reach := clampf((n + 0.5) / 1.5, 0.0, 1.0)
		for j in 10: pts[j] = cut_a.lerp(cut_b, j / 9.0 * reach)
		if n < 3.0:
			kit.ribbons.begin(Kit.R_STREAK, f, 1.0)
			kit.ribbons.line(kit.eye, pts, 10, 0.012 + 0.006 * n, 0.012 + 0.006 * n, 1.0)
		elif n < 40.0:
			var k := 1.0 - (n - 3.0) / 37.0
			kit.ribbons.begin(Kit.R_STREAK, f, 1.0)
			kit.ribbons.line(kit.eye, pts, 10, 0.004, 0.004, 0.3 * k)
			for j in 22:
				var u := (j + 0.5) / 22.0
				var p := cut_a.lerp(cut_b, u) + Vector3(0, sin(j * 7.3) * 0.035 - (1.0 - k) * 0.08, 0)
				var fl := live(Kit.FLAKE, p, -1, fmod(j * 0.37, 1.0)); fl.size(0.012 + 0.012 * fmod(j * 0.61, 1.0)); fl.alpha = 0.7 * k; fl.pull = 0.2
	for s: Array in shards:
		var u: float = age - s[3]
		if u < 0.0: continue
		var grow := 1.0 - pow(1.0 - minf(1.0, u / 0.09), 3.0)
		var fade := clampf((1.7 - u) / 0.4, 0.0, 1.0)
		if fade <= 0.0: continue
		var half: float = s[2] * 0.5 * grow
		var c := live(Kit.CRYSTAL, s[0] + s[1] * half, -1, s[2]); c.face = Kit.AXIS; c.dir = s[1]; c.box(half, half * 0.27, half, half * 0.27); c.alpha = fade; c.pull = 0.25
	if burst_age >= 0.0: glow("ice", vp("chest") + Vector3(0, 0, 0.8), col().main, 26.0 * clampf(1.0 - (age - burst_age) / 1.6, 0.0, 1.0), 7.0, 0.0)
	else: glow("cold", ap("chest") + Vector3(-d * 0.8, 0.6, -0.6), col().main, 5.0, 4.0, 0.0)
	if part == "ultEnd" and at(14.0):
		kit.decals.add(2, afoot(), 1.4, 3.0, f, 1.0)
		emit("frost", { pos = afoot(), count = 14, radius = 0.6 })
