extends "base.gd"
## RAIKEN, TENRAI: storm. Straight hard lines of light that stay a moment and cross each other, afterimages where he was,
## and one bolt out of the sky that dwarfs everything. Cold blue strobes on every contact.

var streaks: Array = []          # [a, b, born]
var strobe := 0.0
var struck: Array = []
var hushed := false
var frames_struck := 0       # frames since the strike: its ticks stand still during the hitstop

func sky() -> Array: return [Vector3(0.006, 0.008, 0.045), 0.55, Vector3(0.02, 0.03, 0.11), 0.1, 1, 0.8]
func mood() -> Array: return [Vector3(0.25, 0.45, 1.0), 30.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.6

func begin() -> void: streaks.clear(); strobe = 0.0; struck = []; hushed = false; frames_struck = 0

## At the strike the fighters turn into dark shapes against the bolt.
func figure_dim() -> float:
	return 0.72 * clampf(1.6 - since(struck) / 14.0, 0.0, 1.0) if not struck.is_empty() else -1.0

func _streak(a0: Vector3, a1: Vector3) -> void:
	streaks.append([a0, a1, age])
	arcs.bolt(a0, a1, f, 0.075, 0.22, 1, 0.07)
	arcs.bolt(a0 + Vector3(0, 0.12, 0), a1 + Vector3(0, -0.1, 0), f, 0.03, 0.3, 2, 0.16)

func _flicker(pos: Vector3, k: float) -> void:
	strobe = k
	flash(pos + Vector3(0, 0.4, 1.0), col().hot, 140.0 * k, 11.0, 0.14)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"vanish":
			ghosts.snapshot(f)
			var p := ap("pelvis")
			kit.ring(p, 1.5, 0.18, f, 0.07, 0.4)
			for i in 14: kit.needle(p + Vector3(Kit.rnd(0.2), Kit.rnd(0.7), 0), Vector3(0, (randf() - 0.3) * 8.0, 0), 0.6, 0.014, 0.16, f, 6.0)
			_streak(p, vp("chest") + Vector3(-d * 0.4, 0, 0.1))
			_flicker(p, 1.0)
		"dash":
			# the crossing lines: each dash runs from one side of them to the other, at a different slant
			var c := vp("chest")
			var side := -d if int(index + streaks.size()) % 2 == 0 else d
			var slant := [-0.75, 0.55, -0.2, 0.9, -0.95, 0.3, 0.05]
			var s: float = slant[streaks.size() % 7]
			var from := c + Vector3(side * 2.6, s * 1.5, 0.25)
			from.y = maxf(0.1, from.y)
			var to := c + Vector3(-side * 2.4, -s * 1.3, 0.25)
			to.y = maxf(0.1, to.y)
			_streak(from, to)
			ghosts.snapshot(f, from - ap("pelvis"), 0.2)
			_flicker(c, 0.8)

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos
	if e.power >= 0.99:
		_strike(pos)
		return
	kit.core(pos, 0.42, 0.05, f, randf() * PI, 0.3)
	kit.star(pos, 0.55 + e.power * 0.5, 0.13, f, kit.angle(e.dir), 6, 1.0)
	for i in 4:
		var q := pos + kit.screen_dir(randf() * TAU) * (0.5 + randf() * 0.7)
		arcs.bolt(pos, q, f, 0.03, 0.09, 0, 0.3)
	sparks(pos, e.dir, 40.0 + e.power * 80.0, 9.0)
	_flicker(pos, 0.5 + e.power * 0.5)

## The sky answers: the bolt itself is the beam (beams.gd); here only what it does to the ground, all of it behind them.
func _strike(pos: Vector3) -> void:
	struck = mark(); strobe = 0.0; frames_struck = 0
	var back := minf(a().global_position.z, v().global_position.z) - 0.9
	var g := ground(Vector3(pos.x, 0, back), 0.05)
	for i in 8:
		var an := i * TAU / 8.0
		var out := Vector3(cos(an) * (1.6 + randf() * 2.2), 0.0, -absf(sin(an)) * 1.6)
		arcs.bolt(g, ground(g + out, 0.05), f, 0.05, 0.25 + randf() * 0.4, 2, 0.16)
	kit.decals.add(0, Vector3(g.x, g.y, 0), 6.5, 0.55, f, 0.7, 0.8, 0.4)
	kit.decals.add(1, Vector3(g.x, g.y, 0), 3.2, 4.0, f, 1.3, 2.4)
	flash(Vector3(pos.x, pos.y + 0.5, back - 0.8), col().main, 260.0, 14.0, 0.4)
	chips(g, 40.0, 9.0)
	dust(g + Vector3(0, 0, -0.5), 10.0, 0.6, 5.0, 1.4)

func tick(dt: float) -> void:
	strobe = maxf(0.0, strobe - dt * 6.0)
	if not struck.is_empty(): frames_struck += 1
	# the dashes stay as thin after-lines until the next part
	for i in range(streaks.size() - 1, -1, -1):
		var s: Array = streaks[i]
		var k: float = 1.0 - (age - s[2]) / 1.1
		if k <= 0.0: streaks.remove_at(i); continue
		var pts := PackedVector3Array(); pts.resize(8)
		for j in 8: pts[j] = (s[0] as Vector3).lerp(s[1], j / 7.0)
		ribbon(Kit.R_ENERGY, pts, 0.055 * k, 0.055 * k, k, i * 0.21)
	match part:
		"ultIn":
			var p := ap("pelvis")
			if beat_every(3.0): ghosts.snapshot(f, Vector3(-d * 0.45, 0, 0), 0.18)
			arcs.bolt(p + Vector3(-d * 1.4, Kit.rnd(0.5), 0.1), p, f, 0.035, 0.07, 1, 0.14)
		"ult2":
			if t < 26.0:      # the vajra's rise leaves a helix
				var base := afoot()
				var h := vp("chest").y
				for k in 2:
					var pts := PackedVector3Array(); pts.resize(16)
					for j in 16:
						var u := j / 15.0
						var an := u * 9.0 + k * PI + age * 9.0
						pts[j] = Vector3(lerpf(a().global_position.x + d * 0.5, v().global_position.x, u) + cos(an) * 0.28, base.y + u * h, sin(an) * 0.28)
					ribbon(Kit.R_ENERGY, pts, 0.02, 0.07, minf(1.0, t / 6.0), k * 0.5)
				if beat_every(3.0, 8.0): arcs.bolt(ap("weaponTip"), vp("chest"), f, 0.05, 0.1, 2)
		"ult3":
			var tip := ap("weaponTip")
			if t < 38.0:
				var k := t / 38.0
				glow("tip", tip + Vector3(0, 0, 0.5), col().hot, 8.0 + 24.0 * k, 6.0, 0.6)
				if beat_every(4.0): arcs.bolt(Vector3(tip.x + Kit.rnd(3.0), 10.0 + Kit.rnd(1.0), Kit.rnd(1.0)), tip + Vector3(0, 0.1, 0), f, 0.025 + 0.05 * k, 0.09, 2, 0.14)
				var s := live(Kit.CONVERGE, tip); s.age = k * 0.99; s.size(1.0); s.p0 = 0.8
			else:
				glow("tip", tip, col().hot, 0.0)
				# the zoom blur of the beam would wipe the two shapes out: stop it once the drawn frame has passed
				if not hushed and frames_struck >= 4:
					hushed = true
					var post: Variant = Core.mod.get("post")
					if post and post.get("fx") != null and post.fx.has_method("hush"): post.fx.hush(0.7)
		"ultEnd":
			if beat_every(5.0):
				var tip := ap("weaponTip")
				arcs.bolt(tip, tip + Vector3(Kit.rnd(0.5), Kit.rnd(0.5), 0.1), f, 0.018, 0.09, 0, 0.3)
