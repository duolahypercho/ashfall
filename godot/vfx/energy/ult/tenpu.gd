extends "base.gd"
## SEIRAN, TENPU: visible wind. A tornado that grows round them and lifts them with every loose stone, a spiral stair of air
## she runs up, fan-cut crescents, and at the end the air falling in on itself. Fresh green-white, always turning.

var storm := 0.0          # 0..1 size of the tornado
var centre := Vector3.ZERO
var lifted: Array = []          # [prop, radius, phase, height, size]

func sky() -> Array: return [Vector3(0.003, 0.02, 0.02), 0.25, Vector3(0.012, 0.035, 0.026), 0.0, 5, 0.6]
func mood() -> Array: return [Vector3(0.28, 0.9, 0.55), 14.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.0

func begin() -> void: storm = 0.0; lifted.clear(); centre = Vector3.ZERO

func _crescent(pos: Vector3, angle: float, size: float) -> void:
	var s := shot(Kit.WINDBLADE, pos, 0.24); s.ang = angle; s.vel = kit.screen_dir(angle) * 3.0; s.drag = 7.0; s.box(size * 0.35, size * 0.55, size * 0.75, size); s.pull = 0.5

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var an := kit.angle(e.dir)
	for i in 3: _crescent(pos, an + (i - 1) * 1.1 + Kit.rnd(0.3), 0.45 + e.power * 0.35)
	for i in 12: kit.needle(pos, kit.screen_dir(randf() * TAU) * (6.0 + randf() * 8.0), 0.6, 0.012, 0.2, f, 7.0)
	emit("leaf", { pos = pos, count = 10, speed = 6.0 })
	flash(pos + Vector3(0, 0, 0.8), col().hot, 50.0 + e.power * 80.0, 7.0, 0.18)
	if e.power >= 0.99:
		var g := ground(pos, 0.05)
		kit.decals.add(0, g, 7.0, 0.6, f, 1.0, 1.2, 0.4)
		emit("dustRing", { pos = g, radius = 0.6, speed = 13.0, size = 0.6, count = 60 })
		for i in 14: _crescent(Vector3(pos.x, 0.5, pos.z), i * TAU / 14.0, 1.0)
		chips(g, 30.0, 8.0)
		flash(pos + Vector3(0, 0.5, 1.0), col().core, 240.0, 12.0, 0.3)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"gust":
			var p := ap("chest")
			for i in 5: _crescent(p + Vector3(d * (0.4 + i * 0.35), Kit.rnd(0.35), 0), 0.0 if d > 0 else PI, 0.5 + i * 0.16)
			dust(afoot() + Vector3(d, 0.1, 0), 8.0, 0.4, 5.0)
		"tornado":
			centre = vfoot()
			for i in 12: lifted.append([take("boulder"), 0.7 + randf() * 1.3, randf() * TAU, randf(), 0.09 + randf() * 0.17])
		"air_collapse":
			var c := vp("chest")
			for i in 4:
				var s := shot(Kit.RING, c, 0.26); s.size(3.4 - i * 0.6, 0.15); s.p0 = 0.05; s.delay = i * 0.03; s.pull = 0.4
			for i in 26:
				var dir := kit.screen_dir(i * TAU / 26.0)
				kit.needle(c + dir * 3.4, -dir * 16.0, 0.9, 0.02, 0.2, f, 3.0)
			kit.heat(c, 4.0, 0.3, 0.05)
			storm = 0.0

func tick(dt: float) -> void:
	if part == "ult1": storm = minf(1.0, storm + dt * 1.3)
	elif part == "ult2": storm = minf(1.0, storm + dt)
	elif part == "ultEnd": storm = maxf(0.0, storm - dt * 2.0)
	elif part == "ult3" and t > 26.0: storm = 0.0
	if centre != Vector3.ZERO and storm > 0.01:
		var h := 2.3 * storm + 0.4
		var s := live(Kit.TORNADO, centre + Vector3(0, h, -0.5)); s.face = Kit.UPRIGHT; s.box(h * 0.6, h, h * 0.6, h); s.p1 = storm; s.pull = -0.2; s.alpha = 0.5
		for k in 4:
			var pts := PackedVector3Array(); pts.resize(18)
			var y0 := fposmod(age * 1.3 + k * 0.25, 1.0) * h * 1.7
			for j in 18:
				var an := age * (8.0 + k) + k * 1.7 - j * 0.2
				var y := y0 + j * 0.035
				var r := (0.25 + y * 0.3) * storm * 1.4
				pts[j] = centre + Vector3(cos(an) * r, y, sin(an) * r * 0.7)
			ribbon(Kit.R_WIND, pts, 0.08, 0.0, storm, k * 0.27)
		glow("wind", centre + Vector3(0, 1.2, 0.9), col().main, 12.0 * storm, 7.0, 0.4)
		if beat_every(4.0): emit("leaf", { pos = centre + Vector3(Kit.rnd(1.0), 0.2, Kit.rnd(0.6)), count = 4, speed = 5.0 })
		if beat_every(8.0): dust(centre + Vector3(Kit.rnd(1.2), 0.1, Kit.rnd(0.6)), 4.0, 0.35, 3.0)
	for l: Array in lifted:
		if l[0] == null: continue
		if storm <= 0.01:
			place(l[0], centre + Vector3(0, -3, 0), Basis.from_scale(Vector3.ONE * 0.001)); continue
		var an: float = l[2] + age * (3.0 + 2.0 / l[1])
		var y: float = (0.2 + l[3] * 2.8) * storm + sin(age * 3.0 + l[2]) * 0.2
		var r: float = l[1] * (0.4 + y * 0.28)
		place(l[0], centre + Vector3(cos(an) * r, y, sin(an) * r * 0.7), Basis(Vector3(0.4, 0.8, 0.2).normalized(), age * 5.0 + l[2]) * Basis.from_scale(Vector3.ONE * float(l[4])))
	if part == "ult2":
		# the stair of wind she runs up
		var pts := PackedVector3Array(); pts.resize(20)
		var top := ap("pelvis")
		for j in 20:
			var u := j / 19.0
			pts[j] = centre.lerp(top, u) + Vector3(cos(u * 9.0 - age * 4.0) * 0.6 * (1.0 - u * 0.5), 0, sin(u * 9.0 - age * 4.0) * 0.6)
		ribbon(Kit.R_SILK, pts, 0.28, 0.08, minf(1.0, t / 8.0))
	if part == "ultEnd" and t < 20.0 and beat_every(3.0):
		_crescent(ap("handR"), Kit.rnd(3.0), 0.25)
