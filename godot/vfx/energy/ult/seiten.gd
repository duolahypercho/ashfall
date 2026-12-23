extends "base.gd"
## WUKONG, SEITEN: monkey magic, gold and vermilion: a puff of hair becomes four gold clones that play ball, the staff grows
## into a lifting pole and then into a pillar as thick as a tree, auspicious clouds everywhere.

var clones: Array = []          # offsets from the anchor
var clone_born := 0.0
var clouds: Array = []          # [pos, size, born, seed]: never more than five, only at his feet and where the staff lands
var anchor := Vector3.ZERO
var big_at := -9.0
var pole: Props.Prop

func sky() -> Array: return [Vector3(0.05, 0.016, 0.002), 0.25, Vector3(0.1, 0.045, 0.004), 0.0, 7, 0.35]
func mood() -> Array: return [Vector3(1.0, 0.62, 0.12), 18.0]     # the ultimate's colour as a light in the scene
func aura_level() -> float: return 0.4

## The wheel of rays: when he begins, and once more at the great blow.
func pattern_scale() -> float:
	if part in ["charge", "ultIn"]: return 1.0
	if part == "ult1": return clampf(1.0 - t / 14.0, 0.0, 1.0)
	return clampf(1.6 - (age - big_at) * 1.6, 0.0, 1.0)

func begin() -> void: clones.clear(); clouds.clear(); pole = null; anchor = Vector3.ZERO; big_at = -9.0

func _cloud(p: Vector3, size: float) -> void:
	if clouds.size() >= 5: clouds.pop_front()
	clouds.append([p, size, age, randf()])

func _feet(n := 2) -> void:
	var p := afoot()
	for i in n: _cloud(p + Vector3((i - (n - 1) * 0.5) * 0.55, 0.12 + randf() * 0.08, 0.3 if i % 2 == 0 else -0.35), 0.34 + randf() * 0.1)

## A puff of hair: fine gold strands thrown out, then drifting down.
func _hairs(p: Vector3, n: int, speed := 2.2) -> void:
	for i in n:
		var dir := Vector3(Kit.rnd(), Kit.rnd(), Kit.rnd(0.6)).normalized()
		var h := kit.needle(p + dir * 0.25 + Vector3(0, Kit.rnd(0.5), 0), dir * speed * (0.4 + randf()) + Vector3(0, 0.5, 0), 0.13, 0.005, 0.5 + randf() * 0.5, f, 3.0)
		h.grav = 1.2

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var p: float = e.power
	kit.star(pos, 0.45 + p * 0.6, 0.14, f, kit.angle(e.dir), 12, 0.8)
	flash(pos + Vector3(0, 0, 0.8), col().hot, 50.0 + p * 100.0, 7.0, 0.2)
	if part == "ult1" and not clones.is_empty():
		# the clone that had the ball flashes
		var near: Vector3 = clones[0]
		for c: Vector3 in clones:
			if (anchor + c).distance_to(pos) < (anchor + near).distance_to(pos): near = c
		line(anchor + near + Vector3(0, 0.9, 0.2), pos, 0.05, 0.12)
		_hairs(anchor + near + Vector3(0, 0.9, 0.2), 8)
	if p >= 0.99:
		big_at = age
		var g := ground(pos, 0.05)
		kit.decals.add(0, g, 6.5, 0.6, f, 1.0, 1.2, 0.4)
		kit.decals.add(1, g, 3.4, 4.0, f, 1.0, 1.6)
		emit("dustRing", { pos = g, radius = 0.9, speed = 11.0, size = 0.3, count = 22 })
		chips(g, 24.0, 8.0)
		rubble(g + Vector3(0, 0.2, 0), 10, 0.2, 6.0, Vector3(1.6, 0.1, 0.5))
		for i in 3: _cloud(g + Vector3((i - 1.0) * 1.3, 0.02 + randf() * 0.08, -0.7), 0.4 + randf() * 0.15)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"clones":
			anchor = Vector3(v().global_position.x, 0, 0)
			# the hair he blows: a stream of gold strands, then four of him
			var mouth := ap("head") + Vector3(a().facing * 0.2, -0.08, 0.1)
			for i in 40:
				var s := kit.needle(mouth, Vector3(a().facing * (3.0 + randf() * 4.0), Kit.rnd(2.5), Kit.rnd(1.0)), 0.2, 0.006, 0.4, f, 4.0); s.delay = randf() * 0.1
			clones = [Vector3(-2.1, 0.0, -0.6), Vector3(2.1, 0.5, -0.6)]
			clone_born = Core.time.game
			for c: Vector3 in clones: _hairs(anchor + c + Vector3(0, 0.9, 0), 34, 3.0)
		"staff_grow", "staff_pillar":
			if pole == null: pole = take("pillar")
			if name == "staff_pillar": flash(ap("chest") + Vector3(0, 1.0, 1.0), col().hot, 160.0, 9.0, 0.35)

func beat(name: String) -> void:
	if name in ["ultIn", "ult2"]: _feet()
	if name == "ult2" and not clones.is_empty():
		# the copies go back to being hairs
		for c: Vector3 in clones: _hairs(anchor + c + Vector3(0, 0.9, 0), 30, 1.2)
		clones.clear()
	if name == "ultEnd": _feet()

## The pillar from its thin end to its great end; `girth` is the radius at the great end.
func _pole(from: Vector3, to: Vector3, girth: float) -> void:
	if pole == null: return
	var dir := to - from
	var length := dir.length()
	if length < 0.15: place(pole, Vector3(0, -5, 0)); return
	place(pole, from, aim(dir) * Basis.from_scale(Vector3(girth, girth, length)))

## True while the clip still shows his own staff.
func _holds() -> bool: return not views[f].held_weapons().is_empty()

## Where the pole sits: in his own staff's tip while he still has it, else between his two hands (the clips open them
## around the grown pole and leave the pole itself to the effects).
func _grip() -> Vector3:
	return ap("weaponTip") if _holds() else (ap("handR") + ap("handL")) * 0.5

func _axis() -> Vector3: return (ap("weaponTip") - ap("weapon")).normalized()

## The thin end stays in his hands while the rest grows away along `dir`.
func _grow(dir: Vector3, reach: float, girth: float) -> void:
	var grip := _grip()
	_pole(grip - dir * (0.05 if _holds() else 0.6), grip + dir * reach, girth)

func tick(_dt: float) -> void:
	for i in range(clouds.size() - 1, -1, -1):
		var c: Array = clouds[i]
		var u: float = (age - c[2]) / 2.2
		if u >= 1.0: clouds.remove_at(i); continue
		var s := live(Kit.CLOUD, c[0] + Vector3(0, u * 0.18, 0), -1, c[3]); s.age = u
		var sz: float = c[1] * (0.7 + 0.5 * u); var flip := 1.0 if c[3] > 0.5 else -1.0
		s.box(sz * flip, sz * 0.7, sz * flip, sz * 0.7); s.pull = 0.1
	if part == "ult1" and not clones.is_empty() and beat_every(7.0):
		# each takes his pose of this moment, so they move as he moves
		for c: Vector3 in clones: ghosts.snapshot(f, anchor + c - Vector3(a().global_position.x, 0, 0) + Vector3(0, sin(age * 4.0 + c.x) * 0.1, 0), 0.125, 1, clone_born)
	match part:
		"ult2":
			var to := vp("pelvis") - _grip()
			var dir := _axis() if _holds() else to.normalized()
			_grow(dir, maxf(0.05, (to.length() - 0.1) * clampf((t - 4.0) / 14.0, 0.0, 1.0)), 0.17)
			if beat_every(5.0, 12.0): kit.ring(vp("pelvis"), 0.9, 0.2, f, 0.08, 0.4)
			glow("tip", vp("pelvis") + Vector3(0, -0.3, 0.6), col().hot, 16.0 * clampf((t - 6.0) / 30.0, 0.0, 1.0), 5.0)
		"ult3":
			var grip := _grip()
			# held as the clip holds it, then brought down on them: the great end comes to rest on the ground past them
			var span := absf(vfoot().x - grip.x) + 1.3
			var end := ground(Vector3(grip.x + d * span, 0, grip.z * 0.4), 0.42)
			var dir := _axis().slerp((end - grip).normalized(), clampf((t - 28.0) / 12.0, 0.0, 1.0))
			var far := maxf(3.4, grip.distance_to(end))
			var reach := lerpf(0.6, far, clampf((t - 8.0) / 10.0, 0.0, 1.0)) - 0.75
			_grow(dir, maxf(0.3, reach), lerpf(0.16, 0.36, clampf((t - 10.0) / 12.0, 0.0, 1.0)))
			if t > 24.0 and t < 40.0:
				for i in 3: kit.needle(grip + dir * reach * (0.5 + i * 0.2), Vector3(d * 2.0, 7.0, 0), 1.2, 0.05, 0.14, f, 2.0, 0.0)
			glow("tip", grip + dir * reach * 0.75 + Vector3(0, 0, 0.8), col().hot, 22.0, 8.0)
		"ultEnd":
			# the pole he ends on stands right under his feet
			var feet := (ap("footR") + ap("footL")) * 0.5
			var base: Vector3; var top: Vector3
			if feet.y > 1.0:
				base = ground(Vector3(feet.x, 0, feet.z))
				top = Vector3(base.x, feet.y - 0.06, base.z)
			else:
				base = ground(Vector3(a().global_position.x - d * 0.55, 0, -0.35))
				top = base + Vector3(0, 2.6, 0)
			_pole(top, base, 0.11)
