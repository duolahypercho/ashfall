extends RefCounted
## Camera director: a spring-framed fight camera with look-ahead, trauma shake and zoom punch, and hard-cut shots for supers,
## ultimates, intro, KO and victory. Presentation only: the simulation never looks at it.

const K := preload("consts.gd")
const U := preload("ultdata.gd")

# offsets from the point between the fighters: position, target, fov
const PRESETS := {
	side = [Vector3(0, 1.7, 7.6), Vector3(0, 1.15, 0), 34.0], close = [Vector3(0.4, 1.35, 3.6), Vector3(0.1, 1.2, 0), 34.0], low = [Vector3(-2.6, 0.35, 4.6), Vector3(0.4, 0.8, 0), 40.0], top = [Vector3(0, 9, 8), Vector3.ZERO, 36.0],
	wide = [Vector3(0, 3.2, 17), Vector3(0, 2.2, 0), 36.0], ground = [Vector3(0.6, 0.42, 2.2), Vector3.ZERO, 36.0], face = [Vector3.ZERO, Vector3.ZERO, 28.0]
}
const MIN_CLEAR := 0.25       # the lens stays this far above the ground and out of rocks

## Exact critically damped step: never overshoots and is stable for any dt.
class Spring:
	var w := 8.0; var x := 0.0; var v := 0.0
	func _init(rate: float) -> void: w = rate
	func snap(to: float) -> void: x = to; v = 0.0
	func step(goal: float, dt: float) -> float:
		var e := exp(-w * dt); var d := x - goal; var k := (v + w * d) * dt
		x = goal + (d + k) * e
		v = (v - w * k) * e
		return x

var sim: RefCounted
var cam: Camera3D
var sx := Spring.new(9.0); var sy := Spring.new(7.0); var st := Spring.new(8.0); var sd := Spring.new(5.5); var sl := Spring.new(3.0)
var pos := Vector3(0, 1.6, 7.5)
var tgt := Vector3(0, 1.1, 0)
var fov := 34.0
var roll := 0.0
var trauma := 0.0
var punch := 0.0
var time := 0.0
var title := false
var aside := 0.0
var shot: Variant = null          # { kind, dur, at: Callable, t, f }
var shot_id := ""
var fresh := true
var in_cine := false

func _init(s: RefCounted) -> void: sim = s

func subscribe() -> void:
	var ev: EventBus = Core.events
	ev.on("shake", func(e): trauma = minf(1.0, maxf(trauma, e.amp * 0.7) + e.amp * 0.12))
	ev.on("hit", func(e):
		if e.power >= 0.55: punch = maxf(punch, (e.power - 0.4) * 1.3))
	ev.on("super:start", func(e):
		if e.tier == 1: _super_charge(e.f)
		else: stop_shot())
	ev.on("super:beat", func(e):
		if e.beat != "charge" and shot != null and shot.kind == "charge": _super_fire(e.f))
	ev.on("super:end", func(e):
		if shot != null and shot.kind in ["charge", "fire"] and shot.f == e.f: stop_shot())

func _cut() -> void: Core.events.emit("camera:cut", {})

## at(t) fills pos, tgt, fov and roll.
func play(kind: String, dur: float, at: Callable, f := -1) -> void:
	shot = { kind = kind, dur = dur, at = at, t = 0.0, f = f }
	_cut()

func stop_shot() -> void:
	if shot == null: return
	shot = null; fresh = true
	_cut()

static func _out3(t: float) -> float: return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3)

func head_of(f: RefCounted) -> Vector3:
	var v: Variant = sim.view(f.i)
	return v.get_point("head") if v else f.pos(f.c.height * 0.88)

func _super_charge(i: int) -> void:
	play("charge", 3.0, func(t: float):
		# aim below the real head: someone standing in a crater would otherwise sink behind the banner
		var f: RefCounted = sim.fighters[i]; var k := _out3(t / 1.1); var aim := head_of(f).y - 0.2; var y: float = aim - f.c.height * 0.74
		pos = Vector3(f.x + f.facing * lerpf(2.0, 1.25, k), maxf(0.3, y + lerpf(0.75, 1.15, k)), lerpf(2.7, 1.9, k))
		tgt = Vector3(f.x + f.facing * 0.22, aim, 0)
		fov = lerpf(34.0, 29.0, k); roll = -f.facing * 0.07, i)

func _super_fire(i: int) -> void:
	play("fire", 0.8, func(t: float):
		var f: RefCounted = sim.fighters[i]; var k := _out3(t / 0.8)
		pos = Vector3(f.x - f.facing * lerpf(2.4, 3.1, k), f.y + lerpf(1.5, 1.75, k), lerpf(3.4, 4.3, k))
		tgt = Vector3(f.x + f.facing * 2.6, f.y + 1.1, 0)
		fov = 40.0; roll = f.facing * 0.05, i)

func intro() -> void:
	shot_id = ""
	play("intro", 3.4, func(t: float):
		if t < 1.5:
			var k := smoothstep(0.0, 1.0, t / 1.5); var a := lerpf(-0.95, -0.12, k); var r := lerpf(17.0, 6.2, k)
			pos = Vector3(sin(a) * r, lerpf(6.5, 1.3, k), cos(a) * r)
			tgt = Vector3(0, lerpf(0.6, 1.1, k), 0)
			fov = lerpf(42.0, 34.0, k); roll = 0.0
		else:
			var i := 0 if t < 2.45 else 1
			var f: RefCounted = sim.fighters[i]; var k := (t - (2.45 if i else 1.5)) / 0.95
			pos = Vector3(f.x + f.facing * lerpf(1.7, 1.45, k), f.c.height * lerpf(0.7, 0.78, k), lerpf(2.1, 1.85, k) * f.c.height / 1.8)
			tgt = Vector3(f.x, f.c.height * 0.77, 0)
			fov = 31.0; roll = (1.0 if i else -1.0) * 0.04
			if shot_id != str(i):
				shot_id = str(i); _cut())

func ko(victim: int) -> void:
	var side: float = sim.fighters[victim].facing
	play("ko", 2.6, func(t: float):
		var f: RefCounted = sim.fighters[victim]; var k := _out3(t / 2.6)
		# low, from the side the blow came from, so the victim flies toward the lens and past it
		pos = Vector3(f.x + side * lerpf(2.6, 1.2, k) - side * 0.6, lerpf(0.42, 0.9, k), lerpf(3.4, 4.0, k) + f.y * 0.7)
		tgt = Vector3(f.x, f.y * 0.95 + lerpf(1.0, 0.65, k), 0)
		fov = lerpf(30.0, 36.0, k); roll = side * lerpf(0.14, 0.05, k))

func win(i: int) -> void:
	play("win", 1e9, func(t: float):
		var f: RefCounted = sim.fighters[i]; var k := _out3(t / 3.0); var s: float = f.c.height / 1.8
		pos = Vector3(f.x + f.facing * lerpf(2.3, 1.4, k), lerpf(0.65, 1.05, k) * s, lerpf(3.8, 3.1, k) * maxf(0.9, s))
		tgt = Vector3(f.x - f.facing * 0.12, f.c.height * 0.66, 0)
		fov = 31.0; roll = -f.facing * 0.04)

## The ultimate is cut like a short film: one set-up per part, chosen by the part's place in the scene, framed from where the
## two actually are. It follows the choreography's own clock, so hitstop holds it too.
func _cine_shot(c: RefCounted) -> void:
	var a: RefCounted = c.a; var v: RefCounted = c.v; var d: float = c.dir
	var name: String = c.part_name()
	var u := _out3(float(c.pt) / 30.0)
	var m: float = (a.x + v.x) / 2.0
	var span := absf(a.x - v.x)
	var top: float = maxf(a.y + a.c.height, v.y + v.c.height); var low: float = minf(a.y, v.y); var cy := (top + low) / 2.0
	# far enough that both fit, sideways and upward
	var fit := maxf(3.6, maxf((span / 2.0 + 1.1) / (tan(deg_to_rad(18.0)) * aspect()), (top - low + 0.5) / 0.64))
	var P := pos; var G := Vector3(m, cy, 0); var f := 36.0; var r := 0.0
	if c.dual:
		match name:
			"dualCharge": P = Vector3(m, lerpf(1.6, 1.0, u), maxf(fit, lerpf(8.5, 6.8, u))); G = Vector3(m, 1.2, 0)
			"dualMeet": P = Vector3(m - d * 0.6, 0.7, fit); f = 40.0; r = d * 0.06
			"dualLock":
				var k: float = float(c.pt) / c.part_ticks()
				P = Vector3(c.lock.pos.x + sin(k * PI) * 0.7, lerpf(0.8, 1.25, k), lerpf(5.4, 3.9, k)); G = Vector3(c.lock.pos.x, 1.2, 0); f = 38.0; r = sin(k * 7.0) * 0.03
			"dualBreak": P = Vector3(m, 1.3, lerpf(5.5, 8.5, u)); G = Vector3(m, 1.3, 0); f = 44.0
			"dualFall": P = Vector3(m, cy - 1.0, 8.0); G = Vector3(m, cy, 0); f = 44.0; r = float(c.pt) / c.part_ticks() * 0.35 - 0.15
			_: P = Vector3(m + 1.2, lerpf(0.5, 1.4, u), lerpf(7.6, 6.4, u)); G = Vector3(m, maxf(1.0, cy), 0)
	elif name == "charge":
		if c.pt < U.CHARGE / 2:
			var an := lerpf(1.15, 0.45, u); var rad := lerpf(4.6, 3.4, u)
			P = Vector3(a.x + d * sin(an) * rad, lerpf(0.35, 0.8, u), cos(an) * rad); G = Vector3(a.x, a.c.height * 0.6, 0); f = 34.0; r = -d * 0.06
		else:
			name = "eyes"
			var h := head_of(a)
			P = Vector3(h.x + d * 1.15, h.y - 0.08, 1.3); G = Vector3(h.x + d * 0.02, h.y - 0.04, 0); f = 30.0; r = d * 0.1
	elif name == "ultIn":
		P = Vector3(a.x - d * 2.0, 1.45, maxf(2.9, fit * 0.75)); G = Vector3(lerpf(a.x, v.x, 0.65), 1.05, 0); f = 44.0; r = -d * 0.08
	elif name == "ultEnd":
		P = Vector3(m - d * lerpf(0.4, 1.4, u), lerpf(0.55, 1.5, u), maxf(fit, lerpf(4.6, 6.4, u))); G = Vector3(m, maxf(0.95, cy * 0.8), 0); f = 34.0
	else:
		# the middle parts take turns: low from behind the victim, side on, high from behind the attacker, wide from below
		match (c.i + a.i) % 4:
			0: P = Vector3(v.x + d * 1.8, 0.45 + low * 0.5, fit * 0.85); f = 40.0; r = -d * 0.12
			1: P = Vector3(m - d * 0.4, cy, fit * lerpf(1.06, 0.95, u)); f = 34.0; r = d * 0.04
			2: P = Vector3(a.x - d * 1.6, cy + 0.9, fit * 0.9); f = 36.0; r = d * 0.09
			_: P = Vector3(m - d * 1.4, maxf(0.3, low + 0.25), fit * 0.92); f = 42.0; r = -d * 0.07
	pos = P; tgt = G; fov = f; roll = r
	var id := "%s%d" % [name, c.i]
	if id != shot_id:
		shot_id = id; _cut()

func aspect() -> float: return Core.out_size.x / float(Core.out_size.y) if Core.out_size.y > 0 else 16.0 / 9.0

## metres that a broad body or a long weapon reaches past an ordinary fighter
const BROAD := { gozan = 0.55, enma = 0.45, hisame = 0.15, wukong = 0.15 }
func _broad(f: RefCounted) -> float: return BROAD.get(f.id, 0.0)

## The fight framing: both fighters in view, low and close when they are, leading movement and tilting up after anyone airborne.
func framing(dt: float, A: Vector3, B: Vector3) -> void:
	var fa: RefCounted = sim.fighters[0]; var fb: RefCounted = sim.fighters[1]
	var gap := absf(A.x - B.x); var lo := minf(A.y, B.y)
	# lead a rising fighter a little, so that the spring is not left behind by a launch
	var hi := maxf(A.y + maxf(0.0, fa.vy) * 0.12, B.y + maxf(0.0, fb.vy) * 0.12)
	# look-ahead: lean toward where the pair is heading
	var lead := sl.step(clampf((fa.vx + fb.vx) * 0.045, -0.55, 0.55), dt)
	var ba := _broad(fa); var bb := _broad(fb); var left_a := A.x <= B.x
	var x0 := minf(A.x, B.x) - (ba if left_a else bb); var x1 := maxf(A.x, B.x) + (bb if left_a else ba)          # outer edges, less the usual margin
	var cx := (x0 + x1) / 2.0 + lead
	if sim.clash != null: cx = lerpf(cx, sim.clash.pos.x, 0.6)
	var top: float = maxf(A.y + maxf(0.0, fa.vy) * 0.12 + maxf(1.95, fa.c.height + 0.15), B.y + maxf(0.0, fb.vy) * 0.12 + maxf(1.95, fb.c.height + 0.15))
	var ty := 1.06 + maxf(0.0, hi - 0.35) * 0.52 + lo * 0.2
	var wide := tan(deg_to_rad(17.0)) * aspect() * (1.0 - 0.3 * aside)          # half width of the picture per metre of distance
	var dist := maxf(5.1 + maxf(0.0, gap - 2.0) * 0.34, maxf(((x1 - x0) / 2.0 + 0.95) / wide, maxf((top + 0.2 - ty) / 0.3, (ty + 0.12) / 0.3 if lo < 0.3 else 0.0)))
	if sim.supers[0] != null or sim.supers[1] != null: dist *= 1.07
	var cy := 0.98 + minf(0.45, gap * 0.05) + hi * 0.14 + lo * 0.3
	if fresh:
		sx.snap(cx); sy.snap(cy); st.snap(ty); sd.snap(dist)
	# the pull-back must not lag behind a fast separation, the push-in may take its time
	sd.w = 12.0 if dist > sd.x else 3.6
	st.w = 12.0 if ty > st.x else 7.0
	var x := sx.step(cx, dt); var y := sy.step(cy, dt); var t := st.step(ty, dt); var d := sd.step(dist, dt)
	# the springs lag behind a body thrown across the stage, but nobody leaves the picture
	var need := (maxf(x - x0, x1 - x) + 0.8) / wide
	if d < need:
		d += (need - d) * (1.0 - exp(-dt * 20.0)); sd.x = d
	pos = Vector3(x + sin(time * 0.23) * 0.12, y, d)
	tgt = Vector3(x, t, 0)
	fov = 34.0; roll = 0.0

static func _inside(q: Dictionary, p: Vector3) -> bool:
	var xf: Transform3D = q.xform
	var s := xf.basis.get_scale()
	if maxf(s.x, maxf(s.y, s.z)) > 20.0: return false          # that is the ground itself, handled by its height
	var l := xf.affine_inverse() * p
	var m := Vector3(MIN_CLEAR / maxf(0.05, s.x), MIN_CLEAR / maxf(0.05, s.y), MIN_CLEAR / maxf(0.05, s.z))
	if q.get("shape", "box") == "box": return absf(l.x) < 1.0 + m.x and absf(l.y) < 1.0 + m.y and absf(l.z) < 1.0 + m.z
	return (l / (Vector3.ONE + m)).length_squared() < 1.0

## Keeps the lens above the ground and in front of any rock between it and what it looks at.
func clear_of_world(from: Vector3, at: Vector3) -> Vector3:
	var out := from
	for q: Dictionary in Core.proxies.list:
		for k in 12:
			var p := at.lerp(out, (k + 1) / 12.0)
			if _inside(q, p):
				out = at.lerp(out, maxf(0.15, k / 12.0)); break
	out.y = maxf(out.y, Core.ground(out.x, out.z) + MIN_CLEAR)
	return out

## A, B: interpolated display positions of the fighters.
func update(real_dt: float, A: Vector3, B: Vector3, preset: Variant, frozen: bool) -> void:
	if not frozen:
		time += real_dt
		trauma = maxf(0.0, trauma - real_dt * 1.9)
		punch *= exp(-real_dt * 7.0)
	if preset != null:
		var mid := (A.x + B.x) / 2.0
		var pr: Array = preset if preset is Array else ([preset.pos, preset.target, preset.get("fov", 34.0)] if preset is Dictionary else PRESETS.get(preset, PRESETS.side))
		if preset is String and preset == "face":
			var f: RefCounted = sim.fighters[0]
			cam.look_at_from_position(Vector3(A.x + f.facing * 1.55, A.y + f.c.height * 0.88, 1.3), Vector3(A.x, A.y + f.c.height * 0.84, 0))
		else:
			var off := Vector3(mid, 0, 0)
			cam.look_at_from_position(off + pr[0], off + pr[1])
		cam.fov = pr[2]
		fresh = true
		return
	if frozen and not fresh: return
	# a clash belongs to both fighters: leave the first one's shot on the flash
	if sim.clash != null and shot != null and shot.kind in ["charge", "fire"]: stop_shot()
	if sim.cine != null:
		shot = null; _cine_shot(sim.cine); fresh = true; in_cine = true
	else:
		if in_cine:
			in_cine = false; shot_id = ""; fresh = true
			if shot == null: _cut()
		if shot != null:
			var s: Dictionary = shot
			s.t += real_dt
			s.at.call(s.t)
			if shot != null and is_same(shot, s) and s.t >= s.dur:
				shot = null; fresh = true; _cut()
			else: fresh = true
		if shot == null:
			framing(real_dt, A, B)
			fresh = false
	# shake: smooth noise on translation and rotation, strength = trauma squared-ish
	var k := pow(trauma, 1.6); var s := time
	var n := func(a: float, b: float, p: float) -> float: return sin(s * a + p) * 0.62 + sin(s * b + p * 2.7) * 0.38
	var near := clampf(pos.distance_to(tgt) / 6.0, 0.3, 1.4)
	var at := pos
	at.x += n.call(47.0, 83.0, 1.0) * k * 0.16 * near
	at.y += n.call(53.0, 71.0, 4.0) * k * 0.14 * near
	at.z = maxf(0.9, at.z - punch * 0.22 * near)
	at = clear_of_world(at, tgt)
	cam.look_at_from_position(at, tgt)
	cam.rotate_object_local(Vector3(0, 0, 1), roll + n.call(37.0, 61.0, 2.0) * k * 0.035)
	cam.rotate_object_local(Vector3(1, 0, 0), n.call(43.0, 67.0, 3.0) * k * 0.016)
	cam.rotate_object_local(Vector3(0, 1, 0), n.call(41.0, 59.0, 5.0) * k * 0.016)
	cam.fov = fov - punch * 2.6
	aside += ((1.0 if title else 0.0) - aside) * (1.0 if fresh else 1.0 - exp(-real_dt * 4.0))
	if aside > 0.001: cam.position -= cam.basis.x * (0.104 * aspect() * pos.distance_to(tgt) * aside)          # the logo owns the left third
