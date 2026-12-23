extends "base.gd"
## LINGYU, HOUOU: jade and lotus. Five real jade orbs orbit and touch, twelve real swords hang in a ring overhead and fall in
## order, one finger sends them flying into a burst of petals. Soft, turning, green-white with lotus pink.

var orbs: Array = []
var swords: Array = []          # [prop, ring angle, fall start age or -1, landing x, z, down]
var anchor := Vector3.ZERO
var fallen := 0
var home: Array = []
var blooms: Array = []         # [centre, radius, born]

func sky() -> Array: return [Vector3(0.001, 0.012, 0.014), 0.36, Vector3(0.005, 0.02, 0.018), 0.03, 0, 0.0]
func mood() -> Array: return [Vector3(0.35, 0.95, 0.62), 12.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.0

func begin() -> void: orbs.clear(); swords.clear(); fallen = 0; anchor = Vector3.ZERO; blooms.clear()

func _petals(p: Vector3, n: int, speed := 3.0) -> void:
	emit("petal", { pos = p, count = maxi(2, int(n * 0.4)), speed = speed, spread = 1.0 })

func _lotus(p: Vector3, radius: float) -> void:
	blooms.append([p, radius, age])

## Two rows of petals standing in the air as a cup, opening one after another.
func _bloom(b: Array) -> void:
	var c: Vector3 = b[0]
	var u: float = age - b[2]
	var fade := clampf((2.4 - u) / 0.6, 0.0, 1.0)
	if fade <= 0.0: return
	for i in 14:
		var outer := i < 9
		var open := clampf((u - i * 0.045) / 0.35, 0.0, 1.0)
		if open <= 0.0: continue
		var an := (i / 9.0 if outer else (i - 9) / 5.0 + 0.1) * TAU
		var tilt := lerpf(1.45, 0.42 if outer else 0.95, 1.0 - pow(1.0 - open, 3.0))
		var dir := Vector3(cos(an) * cos(tilt), sin(tilt), sin(an) * cos(tilt))
		var half: float = b[1] * (0.5 if outer else 0.4) * (0.4 + 0.6 * open)
		var s := live(Kit.PETALSOFT, c + dir * (half + b[1] * 0.08), -1, i * 0.07); s.face = Kit.AXIS; s.dir = dir
		s.box(half, half * 0.5, half, half * 0.5); s.alpha = fade * open; s.pull = 0.0

## A burst of jade splinters: solid green facets, not rings.
func _shards(pos: Vector3, n: int, speed: float) -> void:
	for i in n:
		var dir := kit.screen_dir(randf() * TAU) + Vector3(0, 0, Kit.rnd(0.6))
		var s := kit.piece(Kit.CRYSTAL, pos, dir * (speed * (0.4 + randf() * 0.6)), 0.05 + randf() * 0.07, 0.45 + randf() * 0.3, f, 5.0, 3.0)
		s.box(0.11, 0.035, 0.08, 0.025); s.face = Kit.AXIS; s.dir = dir

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var p: float = e.power
	_shards(pos, int(5 + p * 8), 6.0)
	kit.core(pos, 0.2 + p * 0.15, 0.08, f, randf() * PI)
	kit.heat(pos, 0.6 + p, 0.25, 0.025)
	_petals(pos, int(6 + p * 14))
	flash(pos + Vector3(0, 0, 0.7), col().hot, 40.0 + p * 70.0, 6.0, 0.22)
	if p >= 0.99:
		_lotus(ground(pos, 0.15), 1.5)
		_shards(pos, 34, 10.0)
		kit.ring(pos, 2.0, 0.3, f, 0.02, -0.4)
		kit.decals.add(0, ground(pos), 4.0, 0.6, f, 0.7, 0.8, 0.4)
		kit.heat(pos, 3.5, 0.4, 0.04)
		_petals(pos, 90, 7.0)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"orbs_orbit":
			anchor = Vector3(v().global_position.x, 0, 0)
			_lotus(ground(anchor + Vector3(0, 0, -0.55), 0.1), 1.25)
			for i in 5: orbs.append(take("jade_orb"))
		"swords_ring":
			anchor = Vector3(v().global_position.x, 0, 0)
			for o in orbs:
				if o: place(o, Vector3(0, -5, 0))
			for i in 12: swords.append([take("jian"), i * TAU / 12.0, -1.0, 0.0, 0.0, false])
		"sword_fall":
			var n := 0
			for i in swords.size():
				var s: Array = swords[(i * 5 + fallen * 2) % swords.size()]
				if s[2] >= 0.0 or n >= 3: continue
				n += 1
				s[2] = age + n * 0.03
				s[3] = vp("pelvis").x + Kit.rnd(0.65)
				s[4] = Kit.rnd(0.5)
			fallen += 1
		"sword_return":
			var from := vp("chest")
			var to := ap("chest")
			var pts := PackedVector3Array(); pts.resize(14)
			for j in 14: pts[j] = from.lerp(to, j / 13.0) + Vector3(0, sin(j / 13.0 * PI) * 1.2, 0.2)
			for j in 13: line(pts[j], pts[j + 1], 0.03, 0.2 + j * 0.012)
			_petals(to, 20, 2.0)

func tick(_dt: float) -> void:
	var c := vp("pelvis")
	for b: Array in blooms: _bloom(b)
	if part == "ult1":
		for i in orbs.size():
			var an := age * 3.6 + i * TAU / 5.0
			var p := c + Vector3(cos(an) * 1.15, 0.2 + sin(an * 1.7 + i) * 0.45, sin(an) * 0.8)
			place(orbs[i], p, Basis(Vector3.UP, an * 2.0) * Basis.from_scale(Vector3.ONE * 1.6))
			var pts := PackedVector3Array(); pts.resize(14)
			for j in 14:
				var back := an - j * 0.13
				pts[j] = c + Vector3(cos(back) * 1.15, 0.2 + sin(back * 1.7 + i) * 0.45, sin(back) * 0.8)
			ribbon(Kit.R_SILK, pts, 0.028, 0.004, 0.8, i * 0.2)
			# the light inside the stone, and the air bending round it
			var h := live(Kit.CORE, p + Vector3(0, 0, 0.06)); h.size(0.075 + 0.02 * sin(age * 9.0 + i)); h.pull = 0.35
			if beat_every(5.0, float(i)): kit.heat(p, 0.45, 0.2, 0.018)
			if beat_every(7.0, float(i)): _shards(p, 1, 1.2)
		glow("orbs", c + Vector3(0, 0.3, 1.0), col().main, 14.0, 6.0)
	var centre := anchor + Vector3(0, 2.55, -0.1)
	for i in swords.size():
		var s: Array = swords[i]
		if s[0] == null: continue
		var up := clampf((t - 4.0 - i * 1.2) / 6.0, 0.0, 1.0) if part == "ult2" else 1.0
		var an: float = s[1] + age * 0.7
		var hang := centre + Vector3(cos(an) * 1.5, sin(age * 3.0 + i) * 0.06, sin(an) * 0.9)
		if s[2] < 0.0 or age < s[2]:
			if part != "ult2" and part != "ult3": continue
			place(s[0], hang + Vector3(0, (1.0 - up) * 1.5, 0), aim(Vector3(cos(an) * -0.18, -1.0, 0)) * Basis.from_scale(Vector3.ONE * up * 1.15))
			if up >= 1.0:
				var g := live(Kit.CORE, hang + Vector3(0, -0.95, 0.05)); g.size(0.11); g.pull = 0.2
		else:
			var u := clampf((age - s[2]) / 0.09, 0.0, 1.0)
			var land := ground(Vector3(s[3], 0, s[4]), 0.72)
			var p := hang.lerp(land, u * u)
			var dir := (land - hang).normalized()
			place(s[0], p, aim(dir) * Basis.from_scale(Vector3.ONE * 1.15))
			if u < 1.0: line(p - dir * 1.3, p, 0.04, 0.09)
			elif not s[5]:
				s[5] = true
				kit.ring(land + Vector3(0, -0.6, 0), 0.7, 0.2, f, 0.1, 0.2, Vector3.UP)
				chips(land + Vector3(0, -0.6, 0), 8.0, 4.0)
				_petals(land, 6)
	if not swords.is_empty() and part == "ult2":
		# the ring itself, a thin circle of light holding them
		var pts := PackedVector3Array(); pts.resize(33)
		for j in 33:
			var an := j / 32.0 * TAU
			pts[j] = centre + Vector3(cos(an) * 1.5, 0.62, sin(an) * 0.9)
		ribbon(Kit.R_SILK, pts, 0.022, 0.022, clampf(t / 10.0, 0.0, 1.0))
		glow("swords", centre + Vector3(0, -0.6, 1.0), col().hot, 16.0, 7.0)
	if part == "ult3":
		if t < 22.0:
			var tip := ap("handR") + Vector3(a().facing * 0.15, 0.05, 0.1)
			var s := live(Kit.CORE, tip); s.size(0.12 + 0.2 * t / 22.0); s.pull = 0.5
		if at(21.0):
			line(ap("handR"), vp("chest") + Vector3(d * 0.6, 0, 0), 0.09, 0.22)
			_shards(ap("handR"), 10, 4.0)
	if beat_every(6.0): _petals(anchor + Vector3(Kit.rnd(2.5), 2.6, Kit.rnd(1.0)) if anchor != Vector3.ZERO else c + Vector3(0, 2, 0), 3, 0.6)
