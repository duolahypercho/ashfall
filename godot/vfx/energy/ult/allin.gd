extends "base.gd"
## JACKPOT, ALLIN: a stream gone wrong: the screen's glow, keys flying off the keyboard, sweat, the slot machine out of the
## sky showing three sevens, coins everywhere. Magenta, slot-machine green and gold.

var machine: Props.Prop
var machine_at := Vector3.ZERO
var coins: Array = []          # [prop, pos, vel, rest]
var screen := 0.0
var sevens := false
var cards: Array = []          # [offset from the head, born, seed]
var next_card := 0.0

func sky() -> Array: return [Vector3(0.022, 0.002, 0.03), 0.24, Vector3(0.008, 0.016, 0.022), 0.04, 0, 0.0]
func mood() -> Array: return [Vector3(0.85, 0.15, 0.85), 9.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.0

func begin() -> void: machine = null; coins.clear(); screen = 0.0; sevens = false; cards.clear(); next_card = 0.0

func _symbols(p: Vector3, id: int, n: int) -> void:
	for i in n:
		var an := PI / 2.0 + (i - (n - 1) * 0.5) * 0.8
		var k := shot(Kit.SYMBOL, p + kit.screen_dir(an) * 0.3, 0.42); k.vel = kit.screen_dir(an) * 2.6; k.drag = 5.0; k.size(0.04, 0.07 + randf() * 0.14); k.p0 = id; k.pull = 0.6

func _keys(p: Vector3, n: int) -> void:
	for i in n: props.key(p + Vector3(Kit.rnd(0.25), Kit.rnd(0.12), Kit.rnd(0.15)), Vector3(Kit.rnd(4.0), 2.0 + randf() * 4.0, Kit.rnd(2.0)))

## A new chat line pops up beside him.
func _chat() -> void:
	var side := -1.0
	cards.append([Vector3(side * d * (0.55 + randf() * 0.35), Kit.rnd(0.35) + 0.15, Kit.rnd(0.55)), age, randf()])

func _chips(p: Vector3, n: int, speed := 3.0) -> void:
	for i in n: props.chip(p + Vector3(Kit.rnd(0.2), Kit.rnd(0.1), Kit.rnd(0.2)), Vector3(Kit.rnd(speed), 2.0 + randf() * speed, Kit.rnd(speed * 0.6)))

func hit(e: Dictionary) -> void:
	_chat()
	_chips(e.pos, 1, 2.5)
	screen = maxf(screen, 0.55 + e.power * 0.45)
	var pos: Vector3 = e.pos; var p: float = e.power
	var s := shot(Kit.STAR, pos, 0.14); s.size(0.3, 0.55 + p * 0.55); s.p0 = 7; s.ang = randf(); s.pull = 0.5
	match part:
		"ult2":
			_keys(pos, 6)
			screen = 0.6
		"ult1", "ultIn":
			emit("coin", { pos = pos, count = 3, speed = 4.0 })
		"ult3":
			screen = 1.0
			_sweat(8)
			kit.decals.add(0, ground(pos), 2.6, 0.35, f, 1.0, 1.2, 0.3)
			_keys(pos, 2)
		_:
			emit("coin", { pos = pos, count = 4, speed = 5.0 })
	flash(pos + Vector3(0, 0, 0.7), col().main if part != "ult2" else col().accent, 45.0 + p * 90.0, 6.0, 0.18)
	if p >= 0.99: _crash()

func _sweat(n: int) -> void:
	var head := ap("head")
	for i in n:
		var an := PI / 2.0 + Kit.rnd(1.5)
		var k := shot(Kit.CRYSTAL, head + kit.screen_dir(an) * 0.22, 0.42, 1 - f); k.face = Kit.AXIS
		k.vel = kit.screen_dir(an) * (1.2 + randf()); k.dir = kit.screen_dir(an); k.grav = 6.0; k.box(0.05, 0.028, 0.06, 0.032); k.pull = 0.7

func _crash() -> void:
	var g := ground(Vector3(v().global_position.x, 0, 0), 0.05)
	emit("dustRing", { pos = g, radius = 0.7, speed = 12.0, size = 0.55, count = 50 })
	emit("coin", { pos = g + Vector3(0, 0.5, 0.2), count = 68, speed = 10.0, spread = 1.0 })
	chips(g, 40.0, 8.0)
	_keys(g + Vector3(0, 0.6, 0), 6)
	_chips(g + Vector3(0, 0.7, 0.2), 6, 6.0)
	for i in 4: _chat()
	kit.decals.add(0, g, 6.0, 0.55, f, 1.0, 1.2, 0.4)
	kit.decals.add(1, g, 2.8, 4.0, f, 1.0, 1.4)
	for i in 9:
		var an := PI * randf()
		coins.append([take("coin"), g + Vector3(Kit.rnd(0.5), 0.6, Kit.rnd(0.4)), Vector3(cos(an) * (2.0 + randf() * 4.0), 3.0 + randf() * 5.0, Kit.rnd(2.0)), randf() * TAU])
	_symbols(g + Vector3(0, 2.3, -0.4), 0, 2)
	flash(g + Vector3(0, 1.2, 1.0), col().hot, 340.0, 14.0, 0.45)

func beat(name: String) -> void:
	if name == "ultEnd":
		if machine:
			# what is left of it stays, tipped over behind the lane
			place(machine, Vector3(clampf(vfoot().x + d * 0.6, -12.0, 12.0), -0.15, -2.0), Basis(Vector3.BACK, d * -0.34) * Basis(Vector3.UP, -d * 0.3) * Basis.from_scale(Vector3(1.6, 1.4, 1.6)))
			leave(machine); machine = null

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"slot_machine":
			machine = take("slot_machine")
			machine_at = Vector3(v().global_position.x, 0, -0.1)
		"desk_slam":
			screen = 1.0
			_sweat(6)
		"keys": _keys(ap("weaponTip"), 10)
		"coins": emit("coin", { pos = machine_at + Vector3(0, 1.6, 0.4), count = 36, speed = 7.0, spread = 1.0 })
		"chair_roll":
			for i in 12: kit.needle(ap("pelvis") - Vector3(d * 0.4, Kit.rnd(0.3), Kit.rnd(0.3)), Vector3(-d * 7.0, 0, 0), 0.8, 0.02, 0.18, f, 5.0)

func tick(dt: float) -> void:
	screen = maxf(0.0, screen - dt * 3.5)
	if part in ["ultIn", "ult1", "ult2", "ult3"] and age >= next_card:
		next_card = age + 0.35
		_chat()
	for i in range(cards.size() - 1, -1, -1):
		var c: Array = cards[i]
		var u: float = (age - c[1]) / 1.5
		if u >= 1.0: cards.remove_at(i); continue
		var s := live(Kit.CARD, ap("head") + c[0] + Vector3(0, u * 0.45, 0), -1, c[2])
		var pop := 1.0 + 0.3 * maxf(0.0, 1.0 - u * 9.0)
		s.age = u; s.box(0.21 * pop, 0.075 * pop, 0.21 * pop, 0.075 * pop); s.pull = 0.0
	# the monitor's light on him, from in front
	var head := ap("head")
	var face: float = a().facing
	var flick := 0.8 + 0.2 * sin(age * 47.0) * sin(age * 13.0)
	glow("screen", head + Vector3(face * 0.55, -0.15, 0.45), Vector3(0.45, 0.75, 1.0), (6.0 + 34.0 * screen) * flick, 2.6, 0.25)
	glow("hands", ap("handR") + Vector3(face * 0.3, 0.1, 0.35), Vector3(0.5, 0.8, 1.0), (2.0 + 9.0 * screen) * flick, 1.6, 0.25)
	match part:
		"ult1":
			# the spin: a ring of coins and dizzy stars round him
			for i in 8:
				var an := age * 9.0 + i * TAU / 8.0
				var k := live(Kit.COIN, ap("pelvis") + Vector3(cos(an) * 0.75, sin(an * 2.0) * 0.1, sin(an) * 0.75), -1, i * 0.13); k.size(0.09)
			if t > 50.0:
				for i in 4:
					var an := age * 7.0 + i * TAU / 4.0
					var s := live(Kit.SYMBOL, head + Vector3(cos(an) * 0.35, 0.28, sin(an) * 0.35)); s.size(0.08); s.p0 = 3
		"ult3":
			if t > 38.0 and beat_every(4.0): _sweat(2)
		"ultEnd":
			if beat_every(4.0): emit("coin", { pos = ap("head") + Vector3(Kit.rnd(1.5), 1.6, Kit.rnd(0.6)), count = 1, speed = 1.0 })
	if machine and part == "ult4":
		var u := clampf((t - 8.0) / 8.0, 0.0, 1.0)
		var fall := clampf((t - 30.0) / 12.0, 0.0, 1.0)
		var y := lerpf(lerpf(6.0, 3.1, u), 0.0, fall * fall)
		var tilt := Basis(Vector3.BACK, sin(age * 5.0) * 0.06 * (1.0 - fall))
		var squash := 1.0 - 0.3 * maxf(0.0, 1.0 - absf(t - 43.0) / 4.0)
		place(machine, Vector3(machine_at.x, y, machine_at.z), tilt * Basis.from_scale(Vector3(1.6 * (2.0 - squash), 1.6 * squash, 1.6)))
		var reels := ["reel_1", "reel_2", "reel_3"]
		for k in 3:
			var reel: Node3D = machine.parts.get(reels[k])
			var stopped := t > 16.0 + k * 6.0
			if reel: reel.rotation.x = 0.0 if stopped else age * (19.0 + k * 2.0)
			if stopped:
				var s := live(Kit.SYMBOL, Vector3(machine_at.x + (k - 1) * 0.55, y + 2.55, 0.1)); s.size(0.23); s.p0 = 0; s.pull = 0.8
		if at(29.0):
			flash(Vector3(machine_at.x, y + 1.5, 1.0), col().hot, 200.0, 9.0, 0.3)
			kit.ring(Vector3(machine_at.x, y + 1.2, 0.2), 2.6, 0.35, f, 0.07, 0.4)
		if fall > 0.0 and fall < 1.0:
			for i in 4: kit.needle(Vector3(machine_at.x + Kit.rnd(0.8), y + 2.2, 0.2), Vector3(0, 9.0, 0), 1.1, 0.035, 0.12, f, 2.0, 0.0)
		glow("slot", Vector3(machine_at.x, y + 1.0, 1.0), col().main, 16.0, 6.0, 0.5)
	for c: Array in coins:
		c[2].y -= 14.0 * dt
		c[1] += c[2] * dt
		var floor_y := Core.ground(c[1].x, c[1].z) + 0.03
		if c[1].y < floor_y:
			c[1].y = floor_y
			c[2] = Vector3(c[2].x * 0.5, -c[2].y * 0.3 if c[2].y < -2.0 else 0.0, c[2].z * 0.5)
		var flat: bool = c[1].y <= floor_y + 0.01 and absf(c[2].y) < 0.1
		if c[0]:
			# at rest they lie flat, part of the drift
			var basis := Basis(Vector3.BACK, PI / 2.0) if flat else Basis(Vector3(0.4, 1.0, 0.3).normalized(), age * 11.0 + c[3])
			place(c[0], c[1], basis * Basis(Vector3.UP, c[3]) * Basis.from_scale(Vector3.ONE * 1.8))

func end() -> void:
	for c: Array in coins:
		if c[0]: leave(c[0])
	coins.clear()
