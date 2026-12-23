extends "base.gd"
## KUROHA, YAMIYO: the light goes out. What is left: two violet eyes, thin violet cuts that hang in the dark, black feathers,
## feather clones. The blades that miss stay stuck in the ground.

var cuts: Array = []          # [centre, dir, born]
var stuck := false
var last_hit: Array = []
var frames := 0

func sky() -> Array: return [Vector3(0.0015, 0.001, 0.006), 0.78, Vector3(0.004, 0.002, 0.01), 0.28, 3, 1.0]
func mood() -> Array: return [Vector3(0.45, 0.14, 0.95), 16.0]     # the ultimate's colour as a light in the scene

func begin() -> void: cuts.clear(); stuck = false; last_hit = []

func _cut(c: Vector3, angle: float, big := false) -> void:
	var dir := kit.screen_dir(angle)
	cuts.append([c, dir, age, frames if big else -1])
	if big: return          # the finisher's six are ribbons only: the sprites would fill the middle
	var s := shot(Kit.SLASH, c, 0.22); s.ang = angle; s.box(1.7, 0.24, 1.9, 0.28); s.p0 = 0.1 * (1 if cuts.size() % 2 else -1); s.pull = 0.6

func _feathers(at_: Vector3, n: int, speed := 2.5, hole := 0.0) -> void:
	n = maxi(2, int(n * 0.4))          # few, of different sizes, or they read as confetti
	if hole <= 0.0: hole = 0.45        # and never born on a body
	if n >= 8:
		for i in 8: emit("feather", { pos = at_ + kit.screen_dir(i * TAU / 8.0) * (hole * 1.25), count = n / 16, speed = speed * 0.4, spread = 0.4, dir = kit.screen_dir(i * TAU / 8.0) })
	for i in n / 3:
		var from := at_ + Vector3(Kit.rnd(0.3), Kit.rnd(0.5), Kit.rnd(0.2))
		var vel := Vector3(Kit.rnd(speed), Kit.rnd(speed), Kit.rnd(1.0))
		if hole > 0.0:
			var out := kit.screen_dir(randf() * TAU)
			from = at_ + out * (hole + randf() * 0.5); vel = out * (speed * (0.4 + randf() * 0.6))
		var k := kit.piece(Kit.FEATHER, from, vel, 0.07 + randf() * randf() * 0.22, 0.8, f, 1.5, 3.0)
		k.sy0 *= 0.5; k.sy1 *= 0.5

## A second KUROHA made of nothing but feathers: they hang in the shape of her body where `off` puts it, then scatter.
func _clone(off: Vector3, life: float) -> void:
	for g: Registries.CapGroup in Core.capsules.groups.values():
		for i in g.count:
			var c := g.items[i]
			if c.owner != f: continue
			var n := 2 + int(c.a.distance_to(c.b) * 9.0)
			for j in n:
				var p := c.a.lerp(c.b, (j + randf()) / n) + off + Vector3(Kit.rnd(c.r), Kit.rnd(c.r), Kit.rnd(c.r * 0.5))
				var s := shot(Kit.FEATHER, p, life * (0.7 + randf() * 0.5))
				var down := (c.b - c.a).normalized() + Vector3(Kit.rnd(0.5), Kit.rnd(0.5), 0.0)
				s.ang = kit.angle(down); s.vel = Vector3(Kit.rnd(0.25), Kit.rnd(0.25) - 0.1, 0.0); s.box(c.r * 1.5, c.r * 0.6, c.r * 1.2, c.r * 0.45); s.pull = 0.15

func hit(e: Dictionary) -> void:
	var pos: Vector3 = e.pos
	last_hit = mark()
	var an: Array = [0.5, 2.5, -0.9, 1.6, -2.4, 0.1]
	if e.power < 0.99:
		_cut(pos, float(an[cuts.size() % 6]) * d)
		_feathers(pos, 12, 3.5)
	flash(pos + Vector3(0, 0, 0.7), col().main, 45.0 + e.power * 60.0, 5.0, 0.18)
	if e.power >= 0.99:
		cuts.clear()          # whatever still hangs from the blows before would lie across the star as one long spike
		for i in 6: _cut(pos, i * PI / 6.0, true)
		_feathers(pos + Vector3(0, 0.2, 0), 64, 7.0, 0.75)
		kit.ring(pos, 1.45, 0.3, f, 0.035, -0.4)
		kit.decals.add(0, ground(pos), 4.5, 0.5, f, 1.0, 1.2, 0.3)
		flash(pos + Vector3(0, 0.6, 1.0), col().accent, 260.0, 9.0, 0.35)

func fx(name: String, _e: Dictionary) -> void:
	match name:
		"clone":
			# where the next cut comes from, a shape made of feathers was standing
			var c := vp("pelvis")
			var side := 1.0 if cuts.size() % 2 == 0 else -1.0
			var off := Vector3(side * d * (1.1 + randf() * 0.5), (randf() - 0.2) * 1.1, 0.15) + c - ap("pelvis")
			_clone(off, 0.55)
			_feathers(ap("pelvis") + off, 6)
		"wings":
			_feathers(ap("chest"), 30, 4.0)
		"feathers":
			_feathers(ap("chest") + Vector3(0, 1.0, 0), 40, 1.2)
			if not stuck:
				stuck = true
				for i in 7:
					var p := take("feather_blade")
					var x := vfoot().x + (i - 3) * 0.5 + Kit.rnd(0.2)
					var z := -0.5 + Kit.rnd(0.7)
					place(p, ground(Vector3(x, 0, z), 0.12), aim(Vector3(Kit.rnd(0.35), -1.0, Kit.rnd(0.25))) * Basis.from_scale(Vector3.ONE * 1.5))
					leave(p)

func tick(_dt: float) -> void:
	frames += 1
	# her eyes: the one thing that never goes out
	var head := ap("head")
	for side in [-1.0, 1.0]:
		var c := head + Vector3(d * 0.14, 0.04, 0.07 * side + 0.05)
		var e := live(Kit.CORE, c); e.size(0.13); e.pull = 0.6
		var flare := live(Kit.NEEDLE, c + Vector3(-d * 0.16, 0.012, 0)); flare.face = Kit.AXIS; flare.dir = Vector3(-d, 0.12, 0); flare.box(0.2, 0.012, 0.2, 0.012); flare.pull = 0.6
		if beat_every(2.0): kit.needle(c, Vector3(-d * 0.3, 0.02, 0), 0.14, 0.014, 0.22, f, 1.0, 0.6)
	glow("eyes", head + Vector3(d * 0.4, 0, 0.3), col().main, 3.0, 1.8)
	glow("rim", vp("chest") + Vector3(d * 1.2, 1.0, -1.2), col().main, 9.0, 5.0, 0.0)
	for i in range(cuts.size() - 1, -1, -1):
		var c: Array = cuts[i]
		# nothing of the cuts outlives the last blow by more than twelve ticks: only feathers and dust stay
		var k: float = minf(1.0 - (age - c[2]) / 0.95, 1.0 - since(last_hit) / 12.0)
		if k <= 0.0: cuts.remove_at(i); continue
		var big: bool = c[3] >= 0
		var side: Vector3 = (c[1] as Vector3).cross(kit.fwd).normalized()
		# the finisher's star is 40 % smaller and, after its first two ticks, open in the middle: two halves with them inside
		var spans := [[-0.5, 0.5]] if not big or frames - int(c[3]) <= 2 else [[-0.5, -0.2], [0.2, 0.5]]
		for span: Array in spans:
			var pts := PackedVector3Array(); pts.resize(9)
			for j in 9:
				var u := lerpf(span[0], span[1], j / 8.0)
				pts[j] = c[0] + c[1] * u * (1.8 if big else 3.0) + side * (0.25 - u * u) * 0.35 + Vector3(0, 0, 0.25)
			if not big: ribbon(Kit.R_BOLT, pts, 0.0, 0.0, k)
			kit.ribbons.begin(Kit.R_STREAK, f, 1.0, i * 0.3)
			kit.ribbons.line(kit.eye, pts, 9, 0.045 * k, 0.01, k, 1.0)
	if beat_every(9.0): _feathers(ground(vp("pelvis")) + Vector3(Kit.rnd(2.5), 2.8, Kit.rnd(1.0)), 3, 0.4)
	match part:
		"ult2":
			if beat_every(9.0, 10.0):
				# a wing beat: two fans of long feathers behind her
				for side in [-1.0, 1.0]:
					for i in 8:
						var an: float = PI * 0.5 - float(side) * (0.45 + i * 0.16)
						var s := shot(Kit.FEATHER, ap("chest") + kit.screen_dir(an) * (0.55 + i * 0.05) - kit.fwd * -0.35, 0.22)
						s.face = Kit.CAM; s.ang = an; s.box(0.45, 0.13, 0.62, 0.15); s.pull = -0.45
		"ult3":
			if t < 30.0:
				for k in 2:
					var pts := PackedVector3Array(); pts.resize(14)
					for j in 14:
						var u := j / 13.0
						var an := u * 8.0 - age * 24.0 + k * PI
						pts[j] = vp("chest") + Vector3(cos(an) * (0.25 + u * 0.5), u * 1.8, sin(an) * (0.25 + u * 0.5))
					ribbon(Kit.R_ENERGY, pts, 0.09, 0.01, 0.9, k * 0.4)
