extends "base.gd"
## GOZAN, DAISANGO: the mountain. No glow at all except the two eyes. Real stone: hands that grip the ankles, two walls that
## clap, a pillar torn out and swung once, a slab dropped from above; dust, chips and moss. The big leftovers stay.

const SEAT := 0.31             # middle of the fallen slab, 0.375 m thick: its top is at 0.5 m, the height of gozan's sit (moves/gozan.py ultEnd)

var hands: Array = []          # [prop, offset, size]
var walls: Array = []
var pillar: Props.Prop
var slab: Props.Prop
var slab_x := 0.0
var laid: Props.Prop            # the slab after the ultimate, until it has sunk
var sink := 0.0
var moss: Array = []

func sky() -> Array: return [Vector3(0.06, 0.045, 0.03), 0.2, Vector3(0.08, 0.055, 0.03), 0.0, 0, 0.0]

func begin() -> void:
	hands.clear(); walls.clear(); pillar = null; slab = null; moss.clear(); laid = null

func end() -> void:
	if slab and part == "ultEnd":
		leave(slab); laid = slab; sink = 0.0
	slab = null

## The slab stays on the map, but sinks into the ground once gozan has stood up: at the height of the seat it would hide the
## legs of the next exchange.
func rest(dt: float) -> void:
	if laid == null: return
	if not props._kept.has(laid): laid = null; return          # taken for something else, or the match was reset
	var game: Variant = Core.mod.get("game")
	if game and game.get("sim") != null and game.sim.fighters[f].clip == "ultEnd": return
	sink = minf(1.0, sink + dt * 1.4)
	var k := sink * sink
	place(laid, Vector3(slab_x + 1.0, lerpf(SEAT, -0.08, k), 0.0), Basis(Vector3.BACK, PI / 2.0) * Basis.from_scale(Vector3(lerpf(0.75, 0.36, k), 1.0, 1.05)))
	if sink >= 1.0: laid = null

func _boom(p: Vector3, size := 1.0) -> void:
	chips(p, 26.0 * size, 7.0 * size)
	emit("dustRing", { pos = ground(p, 0.05), radius = 0.5 * size, speed = 6.0 * size, size = 0.26 * size, count = 16 })
	dust(p, 3.0 * size, 0.35 * size, 2.5, 0.9)
	rubble(ground(p, 0.15), int(5 * size), 0.16 * size, 3.5)

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var p: float = e.power
	chips(pos, 20.0 + p * 40.0, 6.0 + p * 5.0, e.dir)
	dust(pos, 2.0 + p * 4.0, 0.25 + p * 0.2, 3.0, 0.8)
	rubble(pos, int(2 + p * 5), 0.08 + p * 0.06, 4.0, Vector3(0.1, 0.1, 0.1))
	# a flat matte crack of impact: drawn stone, no light in it
	for i in int(5 + p * 6): kit.piece(Kit.ROCK, pos, kit.screen_dir(randf() * TAU) * (3.0 + randf() * 5.0), 0.04 + randf() * 0.05, 0.25, f, 9.0, 3.0).k = 0.0

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"stone_hands":
			var at := vfoot()
			for side in [-1.0, 1.0]:
				var base := at + Vector3(side * 0.34, 0.0, 0.05)
				# a palm and four fingers curled inward over the foot
				var shape := [[Vector3(side * 0.05, 0.1, 0.0), 0.36], [Vector3(-side * 0.06, 0.27, 0.19), 0.17], [Vector3(-side * 0.09, 0.3, 0.05), 0.18], [Vector3(-side * 0.08, 0.29, -0.1), 0.17], [Vector3(side * 0.08, 0.2, 0.22), 0.16], [Vector3(-side * 0.17, 0.3, 0.06), 0.11]]
				for s: Array in shape: hands.append([take("boulder"), base + s[0], s[1]])
				_boom(base, 0.6)
		"walls_rise":
			var x := v().global_position.x
			for side in [-1.0, 1.0]:
				walls.append([take("stone_wall"), x, side, age])
				_boom(Vector3(x + side * 1.7, 0.1, 0), 0.8)
		"walls_clap":
			var c := Vector3(v().global_position.x, 1.0, 0.2)
			_boom(c, 1.6)
			for i in 3: rubble(c + Vector3(0, i * 0.4, 0), 6, 0.18, 6.0)
		"pillar_rise":
			pillar = take("stone_wall")
			_boom(afoot() + Vector3(d * 0.7, 0, 0.2), 1.0)
		"pillar_swing":
			_boom(vp("pelvis"), 1.2)
		"slab":
			slab = take("stone_wall")
			slab_x = v().global_position.x
		"slab_land":
			var g := Vector3(slab_x, 0.1, 0)
			_boom(g, 2.0)
			kit.decals.add(1, g, 3.0, 0.4, Kit.NEUTRAL, 0.0, 0.0)
			for side in [-1.0, 1.0]: _boom(g + Vector3(side * 1.2, 0, 0.4), 0.9)
		"moss":
			for i in 34:
				moss.append([Vector3(Kit.rnd(1.1), 0.5 + randf() * 0.06, Kit.rnd(0.4) + 0.2), age + randf() * 0.6, 0.04 + randf() * 0.07, randf()])
			emit("leaf", { pos = Vector3(slab_x, 0.6, 0.2), count = 26, speed = 1.0, color = Vector3(0.09, 0.22, 0.03) })

func tick(_dt: float) -> void:
	# the only light of this ultimate: two amber eyes
	var head := ap("head")
	for side in [-1.0, 1.0]:
		var e := live(Kit.CORE, head + Vector3(d * 0.16, 0.03, 0.06 * side + 0.03)); e.size(0.055); e.pull = 0.5; e.k = 0.8
	var grow := clampf(t / 6.0, 0.0, 1.0)
	for h: Array in hands:
		var up := 1.0 if part == "ultIn" else clampf(1.0 - t / 20.0, 0.0, 1.0) if part == "ult2" else 1.0
		var p: Vector3 = h[1]
		if part in ["ultIn", "ult1"]: place(h[0], p - Vector3(0, (1.0 - (grow if part == "ultIn" else 1.0)) * 0.5, 0), Basis(Vector3(0.3, 1, 0.2).normalized(), p.x * 7.0) * Basis.from_scale(Vector3.ONE * float(h[2])))
		elif h[0]: props._show(h[0], Transform3D(Basis.from_scale(Vector3.ONE * 0.001), p - Vector3(0, 2, 0)))
	for w: Array in walls:
		var up: float = clampf((age - w[3]) * 5.0, 0.0, 1.0)
		var close := 0.0 if part != "ult1" else clampf((t - 30.0) / 10.0, 0.0, 1.0)
		var gone := part != "ult1"
		var x: float = w[1] + w[2] * lerpf(1.7, 0.42, close * close)
		if gone: place(w[0], Vector3(x, -6.0, 0))
		else: place(w[0], Vector3(x, -2.1 * (1.0 - up), -0.05), Basis(Vector3.UP, -w[2] * (0.95 - 0.95 * close)) * Basis.from_scale(Vector3(1.0, 1.05, 1.1)))
	if pillar:
		var up := clampf((t - 6.0) / 24.0, 0.0, 1.0) if part == "ult2" else 1.0
		var base := Vector3(a().global_position.x + d * 0.8, 0, 0.25)
		if part == "ult2":
			# held by gozan and turned once round them
			var turn := clampf((t - 30.0) / 16.0, 0.0, 1.0)
			var an := turn * TAU + (0.0 if d > 0 else PI)
			base = a().global_position + Vector3(cos(an) * 1.0, 0, -sin(an) * 1.0)
			base.y = -3.1 * (1.0 - up) + clampf((t - 30.0) / 6.0, 0.0, 1.0) * 0.35
			var lean := Basis(Vector3(sin(an), 0, cos(an)), -turn * (1.0 - turn) * 4.0)
			place(pillar, base, lean * Basis(Vector3.UP, an) * Basis.from_scale(Vector3(1.0, 1.55, 0.4)))
		else:
			# left standing behind the lane
			place(pillar, Vector3(clampf(afoot().x - d * 2.2, -12.0, 12.0), -0.5, -2.4), Basis(Vector3.BACK, 0.12) * Basis(Vector3.UP, 0.6) * Basis.from_scale(Vector3(1.0, 1.4, 0.4)))
			leave(pillar); pillar = null
	if slab:
		var y := 6.5
		if part == "ult3":
			var fall := clampf((t - 22.0) / 18.0, 0.0, 1.0)
			y = lerpf(5.2, SEAT, fall * fall)
			var flat := Basis(Vector3.BACK, PI / 2.0 + Kit.rnd(0.004) + (1.0 - fall) * 0.12)
			# laid flat: its 2 m height now runs along the lane
			place(slab, Vector3(slab_x + 1.0, y, 0.0), flat * Basis.from_scale(Vector3(0.75, 1.0, 1.05)))
			if beat_every(3.0, 14.0, 39.0): dust(Vector3(slab_x + Kit.rnd(0.9), y - 0.2, 0.3), 2.0, 0.25, 0.6, 0.8)
		else: place(slab, Vector3(slab_x + 1.0, SEAT, 0.0), Basis(Vector3.BACK, PI / 2.0) * Basis.from_scale(Vector3(0.75, 1.0, 1.05)))
	for m: Array in moss:
		var k := clampf((age - m[1]) * 2.0, 0.0, 1.0)
		if k <= 0.0: continue
		var s := live(Kit.SMOKE, Vector3(slab_x, 0, 0) + m[0], Kit.NEUTRAL, m[3]); s.age = 0.25; s.size(m[2] * k); s.k = 0.0; s.p0 = 2.0; s.pull = 0.4
	if part == "ult2" and beat_every(3.0, 6.0, 30.0): dust(afoot() + Vector3(d * 0.8 + Kit.rnd(0.3), 0.1, 0.3), 3.0, 0.35, 1.5)
