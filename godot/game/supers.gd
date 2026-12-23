extends RefCounted
## The 1-bar super. It runs beside the fighters' own state machines, so two beams can meet and clash.
## type beam: a charged beam. volley: a stream of shots. wave: the ground splits toward the opponent (jump it or block low).

const K := preload("consts.gd")

const FREEZE := 24; const EVERY := 8; const RECOVER := 26; const GROW := 55.0
const CLASH_TICKS := 95

var sim: RefCounted
var f: RefCounted
var d: Dictionary
var t := 0
var hits := 0
var fire_t := 0
var clashing := false
var landed := false
var beam: Variant = null

func _init(s: RefCounted, fighter: RefCounted) -> void:
	sim = s; f = fighter; d = f.c.sup
	f.face()
	f.go("super"); f.vx = 0.0
	f.invul = FREEZE + 6
	f.play("beamCharge", { fade = 0.05, restart = true, startup = d.charge * K.TICK, active = d.get("fire", 40) * K.TICK, recovery = RECOVER * K.TICK })
	f.expression("shout")
	var other: Variant = sim.supers[1 - f.i]
	if d.type == "beam":
		beam = { id = sim.next_id, f = f.i, kind = "super", origin = muzzle(), dir = Vector3(f.facing, 0, 0), length = 0.0, radius = d.radius, power = 0.8, phase = "charge", time = 0.0, clash = false }
		sim.next_id += 1
		sim.beams.append(beam)
	sim.emit("super:start", { f = f.i, name = d.name, title = d.title, tier = 1 })
	sim.emit("super:beat", { f = f.i, beat = "charge", pos = f.pos(1.2) })
	if beam != null: sim.emit("beam:charge", { b = beam })
	# an answering beam gets no freeze of its own: the other one is already on its way
	if other == null:
		sim.freeze_owner = f.i; sim.freeze_t = FREEZE
		if sim.short_impacts: sim.slowmo(0.8, 140)
		else: sim.slowmo(0.45, 420)
	else:
		# catch up so both fire together, and stay safe until then
		var left := 8 if other.beam != null and other.beam.phase == "fire" else clampi(int(d.charge) - other.t, 8, 30)
		t = int(d.charge) - left; f.invul = left + 4
	sim.shake(0.25, 0.3)

func muzzle() -> Vector3:
	var h: float = 1.28 if f.id == "enma" else 1.2 * f.c.yscale
	return Vector3(f.x + f.facing * 0.85, f.y + h, 0)

func end(abort := false) -> void:
	if sim.supers[f.i] != self: return
	sim.supers[f.i] = null
	if beam != null:
		beam.phase = "end"; beam.time = 0.0
		sim.emit("beam:end", { b = beam })
	sim.emit("super:end", { f = f.i })
	if sim.freeze_owner == f.i: sim.freeze_t = 0
	if f.state == "super":
		if abort: f.neutral()
		else:
			f.go("recoil"); f.stun = RECOVER; f.play("idle", { fade = 0.3, loop = true })

func update() -> void:
	if f.state != "super" or f.hp <= 0.0:
		end(true); return
	t += 1
	if beam != null: beam.origin = muzzle()
	var charge: int = d.charge
	if t == charge:
		f.play("beamFire", { fade = 0.04, restart = true, loop = true })
		sim.emit("super:beat", { f = f.i, beat = "beam" if beam != null else d.type, pos = muzzle() })
		if beam != null:
			beam.phase = "fire"; beam.time = 0.0
			sim.emit("beam:start", { b = beam })
		sim.shake(0.85, 0.5); sim.impact(90)
	if t < charge: return
	fire_t += 1
	match d.type:
		"beam":
			if not clashing: beam.length = minf(d.reach, beam.length + GROW * K.TICK)
			if fire_t % 6 == 0: sim.shake(0.3, 0.12)
			if fire_t >= int(d.fire): end()
		"volley":
			var n: int = d.count
			if (fire_t - 1) % int(d.every) == 0 and hits < n: _shot(hits, n)
			if fire_t >= n * int(d.every) + 10: end()
		"wave":
			if fire_t == 1: _wave()
			if fire_t >= 24: end()

func _shot(k: int, n: int) -> void:
	hits += 1
	var last := k == n - 1
	var kind: String = "rocket" if f.id == "hitman" else ("coin" if f.id == "jackpot" else "feather")
	var data := { damage = d.damage / n * 1.3, hitstun = 24, blockstun = 12, push = 6.0 if last else 1.2, power = 0.9 if last else 0.4, hitstop = 90 if last else 18, is_super = true, guard = 5, life = 1.4, lethal = last }
	if last: data.launch = { vx = 6.0, vy = 6.0 }
	var h: float = 1.2 * f.c.yscale + [0.0, 0.22, -0.3, 0.1, -0.15, 0.3][k % 6]
	sim.spawn({ f = f.i, kind = kind, pos = f.pos(h, 0.85), vel = Vector3(f.facing * 17.0, 0, 0), radius = 0.24, power = data.power, data = data, heavy = true })
	sim.shake(0.15, 0.1)

func _wave() -> void:
	var data := { damage = d.damage, hitstun = 40, blockstun = 24, push = 6.0, power = 1.0, hitstop = 170, is_super = true, wave = true, guard_height = "low", guard = 30, life = 1.8, launch = { vx = 4.0, vy = 9.0 }, lethal = true }
	sim.spawn({ f = f.i, kind = "wave", pos = Vector3(f.x + f.facing * 1.0, 0.32, 0), vel = Vector3(f.facing * d.speed, 0, 0), radius = 0.55, radius_y = 0.38, power = 1.0, data = data, heavy = true })
	sim.shake(1.0, 0.5)

func strike() -> void:
	if sim.supers[f.i] != self or beam == null or beam.phase != "fire": return
	var b: Dictionary = beam
	var v: RefCounted = f.opp()
	var dir: float = b.dir.x
	var ahead: float = (v.x - b.origin.x) * dir
	# the beam eats projectiles and breaks walls and clones
	for p in sim.projectiles:
		var along: float = (p.pos.x - b.origin.x) * dir
		if p.f != f.i and p.alive and along > 0.0 and along < b.length and absf(p.pos.y - b.origin.y) < b.radius + p.radius: sim.kill_projectile(p, -1, false)
	for w in sim.walls.duplicate():
		var along: float = (w.x - b.origin.x) * dir
		if w.f != f.i and along > 0.0 and along < b.length:
			w.hp = 1; sim.wall_hit(w)
	for c in sim.clones.duplicate():
		var along: float = (c.x - b.origin.x) * dir
		if c.f != f.i and along > 0.0 and along < b.length: sim.pop_clone(c)
	var n: int = d.hits
	if clashing or fire_t % EVERY != 1 or hits >= n: return
	if ahead < -1.0 or ahead > b.length + v.c.half: return
	if v.y > b.origin.y + b.radius or v.y + (v.c.height * 0.62 if v.crouching else v.c.height) < b.origin.y - b.radius: return
	# while being hit by the beam the victim cannot slip out of it
	if not landed and not sim.can_hit(v): return
	if v.state == "cine" or v.state == "ko" or (v.state == "knockdown" and not landed): return
	if landed and v.invul > 0: return
	var last: bool = hits == n - 1 or fire_t + EVERY >= int(d.fire)
	var at := Vector3(v.x - dir * v.c.half * 0.6, clampf(b.origin.y, v.y + 0.3, v.y + v.c.height - 0.2), 0)
	var launch: Variant = { vx = 7.5, vy = 6.5 } if last else ({ vx = 1.6, vy = 2.6 } if v.airborne() else null)
	var o := { damage = d.damage / n * 1.3, hitstun = 26, blockstun = 16, push = 8.0 if last else 2.4, power = 1.0 if last else 0.55, kind = "super", move = d.name, pos = at, limb = "body", hitstop = 170 if last else 35, juggle = 1, from_x = b.origin.x - dir, no_counter = hits > 0, ranged = true, height = "mid", min_scale = 0.5, launch = launch, guard = 9, lethal_chip = last }
	hits += 1
	if not landed and (sim.blocks(v, o.from_x, "mid") or v.state == "blockstun"): sim.block(f, v, o)
	else:
		landed = true; v.juggle_out = false; sim.hit(f, v, o)
	sim.emit("beam:hit", { b = b, pos = at, victim = v.i })

## One side's presses, for a beam clash and for the lock of a double ultimate. c = {t, a, b, last, p}; a is player 0.
static func count_presses(sim: RefCounted, c: Dictionary) -> void:
	for k in 2:
		var pad: RefCounted = sim.fighters[k].pad()
		var pressed := false
		for name in ["light", "medium", "heavy", "super"]:
			if pad.take(name): pressed = true
		# one count per press, and no faster than a hand can go
		if pressed and c.t - c.last[k] >= 3:
			c.last[k] = c.t
			if k == 0: c.a += 1
			else: c.b += 1
	c.p = clampf(0.5 + 0.025 * (c.a - c.b), 0.14, 0.86)

## Two opposing beams meet. The score is the players' presses and nothing else; an exact tie cancels both.
static func clash(sim: RefCounted) -> void:
	var A: Variant = sim.supers[0]; var B: Variant = sim.supers[1]
	if A == null or B == null or A.beam == null or B.beam == null:
		sim.clash = null
		return
	var a: Dictionary = A.beam; var b: Dictionary = B.beam
	if a.phase != "fire" or b.phase != "fire":
		# keep the first beam from finishing before the answer arrives
		for s in [A, B]:
			var o: Variant = B if s == A else A
			if s.beam.phase == "fire" and o.beam.phase == "charge": s.fire_t = mini(s.fire_t, 30)
		return
	var gap: float = (b.origin.x - a.origin.x) * a.dir.x
	var c: Variant = sim.clash
	# once locked together they stay locked, whatever rounding says about the lengths
	if c == null and (a.dir.x == b.dir.x or gap <= 0.2 or a.length + b.length < gap): return
	if c == null:
		c = { t = 0, a = 0, b = 0, last = [-9, -9], p = 0.5, pos = Vector3.ZERO, size = 1.0, dur = CLASH_TICKS }
		sim.clash = c
		A.clashing = true; B.clashing = true; a.clash = true; b.clash = true
		sim.slowmo(0.4, 600); sim.stop(120)
		sim.count("clash", "beam")
	c.t += 1
	A.fire_t = 20; B.fire_t = 20
	count_presses(sim, c)
	# the sway is only for show and never enters the score
	var shown: float = c.p + sin(c.t * 0.11) * 0.036 * maxf(0.0, 1.0 - c.t / 95.0)
	a.length = gap * shown; b.length = gap * (1.0 - shown)
	var at := Vector3(a.origin.x + a.dir.x * a.length, (a.origin.y + b.origin.y) / 2.0, 0)
	var size := clampf(gap / 5.0, 0.5, 1.0)
	c.pos = at; c.size = size
	if c.t % 7 == 1:
		sim.emit("clash", { pos = at, power = 1.0, size = size, hold = c.t > 1 }); sim.shake(0.6, 0.2)
	if c.t < CLASH_TICKS: return
	a.clash = false; b.clash = false; A.clashing = false; B.clashing = false
	sim.clash = null
	sim.emit("clash", { pos = at, power = 1.0, size = size, hold = false }); sim.shake(1.0, 0.4); sim.stop(140)
	if c.a == c.b:
		sim.count("clash", "tie")
		A.end(true); B.end(true)
		return
	var win: Variant = A if c.a > c.b else B
	var lose: Variant = B if c.a > c.b else A
	win.fire_t = int(win.d.fire) - 42; win.beam.length = absf(gap); win.hits = mini(win.hits, int(win.d.hits) - 4)
	lose.end(true)
