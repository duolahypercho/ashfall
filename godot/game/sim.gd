extends RefCounted
## The match simulation: one step() = 1/60 s. Owns the fighters, projectiles, beams, signature objects, contact resolution and the time effects.
## Deterministic: its own generator, no engine physics, no clock, nothing read back from the picture. It talks outward only through `sink`
## (events) and `views` (write-only clip calls), so it runs without a window.

const K := preload("consts.gd")
const R := preload("roster.gd")
const Pad := preload("pad.gd")
const Rng := preload("rng.gd")
const Fighter := preload("fighter.gd")
const Super := preload("supers.gd")
const Ultimate := preload("ultimate.gd")
const Dual := preload("dual.gd")
const ULT := preload("ultdata.gd")
const ANSWERING := ["idle", "walk", "crouch", "block", "charge", "land", "dash", "backdash"]     # "stands on the ground and is free"

const UNHITTABLE := ["knockdown", "getup", "ko", "cine", "intro", "win", "lose"]
const GUARDABLE := ["idle", "walk", "crouch", "block", "blockstun", "land", "charge"]
const LOCKING := ["hitstun", "launched", "thrown", "guardbreak", "blockstun", "knockdown", "getup"]
const WHITE := Vector3.ONE
const COUNTER := Vector3(1, 0.35, 0.2)
const ARMOR := Vector3(1, 0.7, 0.2)

var rng: Rng
var tick := 0
var next_id := 1
var sink := Callable()                 # (type: String, payload: Dictionary)
var views: Array = []                  # [view, view] or empty
var pads: Array = []
var fighters: Array = []
var projectiles: Array[Dictionary] = []
var beams: Array[Dictionary] = []
var walls: Array[Dictionary] = []
var zones: Array[Dictionary] = []      # ice and burning ground
var clones: Array[Dictionary] = []
var timers: Array[Dictionary] = []     # delayed effects (jackpot)
var supers: Array = [null, null]
var cine: RefCounted = null
var freeze_owner := -1
var freeze_t := 0
var hitstop := 0.0                     # seconds, counted down by the game loop, never by the rules
var just_stopped := false
var short_impacts := true
var slow_scale := 1.0
var slow_t := 0.0
var meter_rate := 1.0
var damage_rate := 1.0
var comeback := 0.0
var training := false
var clash: Variant = null              # the beam clash under way: {t, a, b, p, pos, size}
var max_locked := 0                    # longest wait of a defender so far, outside ultimates
var counts := {}                       # "group/name" -> times, for tests and tuning
var stage := 0                         # the arena: 0 the sunset, 1 the hollow. Changes only through a double ultimate

func _init(seed_value := 1, ids: Array = ["raiken", "enma"]) -> void:
	rng = Rng.new(seed_value)
	pads = [Pad.new(), Pad.new()]
	fighters = [Fighter.new(self, 0, ids[0]), Fighter.new(self, 1, ids[1])]

## Breaks the reference cycles, so that a finished simulation is freed.
func dispose() -> void:
	for f in fighters: f.sim = null
	for s in supers:
		if s: s.sim = null; s.f = null
	if cine: cine.sim = null
	fighters.clear(); supers = [null, null]; cine = null; sink = Callable()

# ---- out ------------------------------------------------------------------------------------------

func view(i: int) -> Variant: return views[i] if i < views.size() else null

## The clip to ask the view for: the one named, or the closest shared one while an animator has not delivered it.
## Only the picture depends on this, never a rule.
static func has_clip(v: Variant, name: String) -> bool:
	if v.has_method("has_clip"): return v.has_clip(name)
	return "clips" in v and v.clips.has(name)
func emit(type: String, p := {}) -> void:
	if sink.is_valid(): sink.call(type, p)
func signature(f: int, id: String, phase: String, p := {}, at := Vector3.ZERO) -> void:
	count("signature", id + " " + phase)
	var e := { f = f, id = id, phase = phase, pos = at }
	e.merge(p, true)
	emit("signature", e)
func count(group: String, name: String) -> void:
	var k := group + "/" + name
	counts[k] = counts.get(k, 0) + 1
func stop(ms: float) -> void:
	if ms / 1000.0 > hitstop:
		hitstop = ms / 1000.0; just_stopped = true
	emit("hitstop", { ms = ms })

# Keep the contact pose readable without a long hold on each hit of a string.
# Cinematics, KOs and clashes own their timing and call stop() directly.
func impact(ms: float) -> void:
	stop(minf(48.0, ms * 0.35) if short_impacts and cine == null else ms)

func slowmo(scale: float, ms: float) -> void:
	slow_scale = scale; slow_t = ms / 1000.0
	emit("slowmo", { scale = scale, ms = ms })
func shake(amp: float, dur: float) -> void: emit("shake", { amp = amp, dur = dur })

# ---- setup ----------------------------------------------------------------------------------------

func clear_actions() -> void:
	for s in supers:
		if s: s.end(true)
	if cine: cine.abort()
	clear_field()
	clash = null; freeze_t = 0

## Projectiles and fighters' objects: they do not survive the change of arena.
func clear_field() -> void:
	for p in projectiles:
		p.alive = false; emit("projectile:end", { p = p })
	projectiles.clear()
	for w in walls: signature(w.f, "wall", "crumble", {}, Vector3(w.x, 0, 0))
	for z in zones: signature(z.f, "icefield" if z.kind == "ice" else "burn", "end", {}, Vector3(z.x, 0, 0))
	for c in clones: signature(c.f, "clone", "pop", {}, Vector3(c.x, 1, 0))
	walls.clear(); zones.clear(); clones.clear(); timers.clear()

## A new match starts in the first arena.
func reset_stage() -> void:
	if stage == 0: return
	stage = 0
	emit("stage:enter", { stage = 0 })

func reset(gap := 4.8, center := 0.0) -> void:
	for b in beams: emit("beam:end", { b = b })      # whoever draws them keeps them until told that they are over
	clear_actions()
	beams.clear()
	hitstop = 0.0; slow_t = 0.0
	for i in 2:
		var f: Fighter = fighters[i]
		f.reset(center + (gap / 2.0 if i else -gap / 2.0))
		f.face(); f.play("idle", { loop = true, fade = 0.0 })
		var v: Variant = view(i)
		if v:
			v.set_flash(Vector3.ZERO, 0.0); v.set_damage(0.0); v.set_expression("neutral"); v.set_aura(0.0)

# ---- geometry -------------------------------------------------------------------------------------

## Where the striking limb is by the frame data alone. Rules and event positions use this; the picture may refine it.
func contact_guess(a: Fighter) -> Vector3:
	var mv: Variant = a.move
	if mv == null or mv.box == null: return a.pos(a.c.height * 0.6, 0.4)
	return a.pos((mv.box[1] + mv.box[2]) * 0.5, minf(mv.box[0], mv.ideal))

## Where a blow from `from` meets the victim's body.
func contact_point(v: Fighter, from: Vector3) -> Vector3:
	var h: float = v.c.half * 0.55
	return Vector3(clampf(from.x, v.x - h, v.x + h), clampf(from.y, v.y + 0.12, v.y + v.c.height - 0.08), from.z * 0.5)

func _box_overlaps(a: Fighter, box: Array, x0: float, x1: float, y0: float, y1: float) -> bool:
	var ax0: float = a.x - 0.15 if a.facing > 0.0 else a.x - box[0]
	var ax1: float = a.x + box[0] if a.facing > 0.0 else a.x + 0.15
	return ax1 >= x0 and ax0 <= x1 and a.y + box[2] >= y0 and a.y + box[1] <= y1

func box_hits(a: Fighter, v: Fighter, box: Array) -> bool:
	var b := v.hurtbox()
	return _box_overlaps(a, box, b[0], b[1], b[2], b[3])

## linear: straight blows and shots, which a sidestep leaves behind.
func can_hit(v: Fighter, linear := false) -> bool:
	if linear and v.state == "sidestep" and v.t >= K.SIDESTEP_EVADE[0] and v.t <= K.SIDESTEP_EVADE[1]: return false
	return v.invul <= 0 and not v.juggle_out and not (v.state in UNHITTABLE) and v.state != "teleport"

func blocks(v: Fighter, from_x: float, height: String) -> bool:
	if height == "throw" or v.airborne() or not (v.state in GUARDABLE) or v.hp <= 0.0: return false
	var p: Pad = v.pad()
	var back := "left" if from_x > v.x else "right"
	if not p.is_down("guard") and not p.is_down(back) and v.state != "blockstun": return false
	var low: bool = p.is_down("down")
	return low if height == "low" else (not low if height == "overhead" else true)

func slow_factor(f: Fighter, walking := false) -> float:
	for z in zones:
		if z.kind == "ice" and z.f != f.i and not f.airborne() and absf(f.x - z.x) < z.r: return 0.75 if walking else 0.5
	return 1.0

func shot_near(f: Fighter, dist: float) -> bool:
	for p in projectiles:
		if p.alive and p.f != f.i and p.mode != "hang" and absf(p.pos.x - f.x) < dist: return true
	return false

# ---- contact --------------------------------------------------------------------------------------

# attract mode keeps rounds close: whoever is behind hits harder
func rate(a: Fighter) -> float:
	var o: Fighter = a.opp()
	return damage_rate * a.c.dmg * o.c.taken * (1.0 + comeback * maxf(0.0, o.hp / o.max_hp - a.hp / a.max_hp))

## o: damage, blockstun, push, power, kind, move, chip, guard, pos, from_x, ranged, hitstop, meter, lethal_chip
func block(a: Fighter, v: Fighter, o: Dictionary) -> void:
	var kind: String = o.kind
	var chip: float = o.get("chip", 0.0)
	if chip <= 0.0: chip = 0.12 if kind == "special" else (0.18 if kind == "super" else 0.0)
	var from_x: Variant = o.get("from_x")
	var dir: float = (1.0 if v.x >= from_x else -1.0) if from_x != null else a.facing
	if chip > 0.0: v.hp = maxf(1.0 if training or not o.get("lethal_chip", false) else 0.0, v.hp - o.damage * chip * damage_rate)
	v.guard -= o.get("guard", 10)
	v.face(); v.end_move()
	v.go("blockstun"); v.stun = o.get("blockstun", 14)
	v.vx = dir * o.get("push", 4.0)
	v.crouching = v.pad().is_down("down")
	v.play("crouchBlock" if v.crouching else "blockHit", { fade = 0.02, restart = true })
	var ranged: bool = o.get("ranged", false)
	# against the wall the pushback goes to the attacker instead
	if not ranged and absf(v.x) > K.STAGE_X - v.c.half - 0.05 and not a.airborne(): a.vx -= dir * o.get("push", 4.0) * 0.9
	v.meter = minf(K.MAX_METER, v.meter + 0.04 * meter_rate)
	a.meter = minf(K.MAX_METER, a.meter + o.get("meter", 0.08) * 0.5 * meter_rate)
	var at: Vector3 = o.get("pos", contact_point(v, v.pos(1.25)))
	at.x = v.x - dir * v.c.half * 0.8
	emit("block", { attacker = a.i, victim = v.i, pos = at, dir = Vector3(dir, 0, 0), power = o.get("power", 0.3), kind = kind })
	count("block", o.get("move", kind))
	if v.guard <= 0.0:
		v.guard = 0.0
		v.go("guardbreak"); v.vx = dir * 3.0
		emit("guardbreak", { attacker = a.i, victim = v.i, pos = at, dir = Vector3(dir, 0, 0) })
		v.play("guardBreak", { fade = 0.03, restart = true }); v.expression("hurt")
		v.tag = { text = "GUARD BREAK", t = 0 }
		impact(130); shake(0.6, 0.3)
		count("guardbreak", "guardbreak")
	else: impact(minf(90.0, o.get("hitstop", 60) * 0.75))
	shake(o.get("power", 0.3) * 0.3, 0.14)

## The counter stance catches a blow or a shot: no damage, and the attacker pays if within reach.
func _stance_catches(a: Fighter, v: Fighter, o: Dictionary) -> bool:
	if v.state != "stance" or v.t < K.STANCE_WINDOW[0] or v.t > K.STANCE_WINDOW[1]: return false
	if o.kind == "super" or o.kind == "throw": return false
	v.face()
	signature(v.i, "stance", "catch", {}, v.pos(1.2))
	v.invul = 20
	v.go("recoil"); v.stun = 22
	v.play("sig1", { fade = 0.02, restart = true }); v.flash(WHITE, 1.0)
	impact(120); shake(0.5, 0.25)
	if not o.get("ranged", false) and absf(a.x - v.x) < 3.4:
		a.invul = 0
		hit(v, a, { damage = 115.0, hitstun = 34, push = 6.0, power = 0.75, kind = "special", move = "counter", pos = contact_point(a, v.pos(1.2, 1.0)), limb = "weapon", launch = { vx = 4.0, vy = 7.0 }, no_counter = true, hitstop = 120, juggle = 3 })
	return true

## o: damage, hitstun, push, power, kind, move, pos, limb, launch {vx, vy}, knockdown, spike, hitstop, meter, juggle, min_scale, from_x, no_counter, ranged, height
func hit(a: Fighter, v: Fighter, o: Dictionary) -> void:
	if _stance_catches(a, v, o): return
	var from_x: Variant = o.get("from_x")
	var dir: float = (1.0 if v.x >= from_x else -1.0) if from_x != null else a.facing
	var attacking: bool = v.state == "attack" and v.move != null
	var no_counter: bool = o.get("no_counter", false)
	var counter: bool = not no_counter and attacking and v.mf < v.move.startup + v.move.active
	var punish: bool = not no_counter and attacking and not counter
	var kind: String = o.kind
	var power: float = o.power

	# armour: take the hit, keep swinging
	if attacking and v.armor > 0 and v.mf >= 2 and v.mf <= v.move.startup + 2 and kind != "throw" and kind != "super":
		v.armor -= 1
		v.hp = maxf(1.0, v.hp - o.damage * 0.55 * damage_rate)
		v.flash(ARMOR, 1.0)
		signature(v.i, "armor", "absorb", {}, o.pos)
		emit("hit", { attacker = a.i, victim = v.i, pos = o.pos, dir = Vector3(dir, 0.1, 0).normalized(), power = power * 0.7, kind = kind, move = o.move, launch = false, counter = false, combo = 1, damage = o.damage * 0.55, limb = o.get("limb", "body") })
		impact(o.get("hitstop", 80)); shake(power * 0.4, 0.18)
		return

	if not (v.state in ["hitstun", "launched", "thrown", "guardbreak"]):
		flush_combo(a)
		v.juggle = 0; v.wall_used = false; v.bounce_used = false; v.spiked = false

	a.combo += 1; a.combo_hold = 100
	var scale := clampf(1.0 - maxi(0, a.combo - 2) * 0.085, o.get("min_scale", 0.25), 1.0)
	var damage := roundf(o.damage * scale * (1.25 if counter else 1.0) * rate(a))
	a.combo_damage += damage
	v.hp = maxf(0.0, v.hp - damage)
	v.recover = maxf(v.hp, minf(v.recover, v.hp + damage * 0.6))
	if kind != "super": a.meter = minf(K.MAX_METER, a.meter + o.get("meter", 0.08) * meter_rate)
	v.meter = minf(K.MAX_METER, v.meter + (o.damage / 900.0) * meter_rate)

	if v.state == "charge": emit("charge:stop", { f = v.i })
	var was_air: bool = v.airborne()
	v.end_move()
	v.armor = 0; v.crouching = false
	var launch: Variant = o.get("launch")
	var knockdown: bool = o.get("knockdown", false)
	var spike: bool = o.get("spike", false)
	var air: bool = was_air or launch != null or knockdown or v.hp <= 0.0 or spike
	var push: float = o.get("push", 4.0)
	if air:
		v.juggle += o.get("juggle", 1)
		if v.juggle > K.JUGGLE_LIMIT and kind != "super": v.juggle_out = true
		v.go("launched")
		v.stun = o.hitstun + (8 if counter else 0)
		v.y = maxf(v.y, 0.02)
		v.spiked = spike and was_air
		if v.hp <= 0.0:
			v.vx = dir * 6.5; v.vy = 6.0
		elif v.spiked:
			v.vx = dir * 2.0; v.vy = -15.0
		elif launch != null:
			v.vx = dir * launch.vx; v.vy = launch.vy
		elif knockdown:
			v.vx = dir * 1.8; v.vy = 3.4
		else:
			# air hits pop the victim up a little so the string can continue
			v.vx = dir * push * (1.5 if power > 0.55 else 0.45); v.vy = maxf(4.6 - v.juggle * 0.18, 2.4)
	else:
		v.go("hitstun")
		v.stun = o.hitstun + (8 if counter else 0)
		v.vx = dir * push * (1.15 if counter else 1.0)
		if absf(v.x) > K.STAGE_X - v.c.half - 0.05 and not o.get("ranged", false) and not a.airborne(): a.vx -= dir * push * 0.85

	if a.airborne() and a.state == "attack":
		a.vy = maxf(a.vy, 3.0 if spike else 3.8); a.vx *= 0.6
	v.facing = -dir

	v.play("launch" if air else ("hitLow" if o.get("height", "mid") == "low" else ("hitHeavy" if power >= 0.55 else "hitHigh")), { fade = 0.02, restart = true })
	v.flash(COUNTER if counter else WHITE, 1.0); v.expression("hurt")
	var vw: Variant = view(v.i)
	if vw: vw.set_damage(1.0 - v.hp / v.max_hp)

	var d := Vector3(dir, -1.2 if v.spiked else (0.95 if launch != null else (0.35 if air else 0.08)), 0).normalized()
	var pw := minf(1.0, power + (0.1 if counter else 0.0))
	emit("hit", { attacker = a.i, victim = v.i, pos = o.pos, dir = d, power = pw, kind = kind, move = o.move, launch = air and (launch != null or v.spiked), counter = counter, combo = a.combo, damage = damage, limb = o.get("limb", "body") })
	count("hit", "%s %s" % [a.id, o.move])
	if counter: a.tag = { text = "COUNTER", t = 0 }
	elif punish and power > 0.3: a.tag = { text = "PUNISH", t = 0 }
	impact(o.get("hitstop", 60) + (45 if counter else 0))
	shake(pw * (0.55 if kind == "super" else 0.62), 0.12 + pw * 0.2)
	if counter and pw > 0.4:
		if short_impacts and cine == null: slowmo(0.8, 110)
		else: slowmo(0.45, 260)
	if v.hp <= 0.0 and cine == null: v.juggle_out = true

func flush_combo(a: Fighter) -> void:
	a.combo = 0; a.combo_damage = 0.0

func combo_end(v: Fighter) -> void:
	v.juggle_out = false; v.juggle = 0
	var a: Fighter = v.opp()
	if a.combo > 0:
		a.last_combo = a.combo; flush_combo(a)

# ---- moves ----------------------------------------------------------------------------------------

func resolve_attacks() -> void:
	var pending: Array = []
	for a: Fighter in fighters:
		var mv: Variant = a.move
		if a.state != "attack" or mv == null or mv.box == null or a.contact != "": continue
		if a.mf < mv.startup or a.mf >= mv.startup + mv.active: continue
		var v: Fighter = a.opp()
		if _strike_objects(a, mv): continue
		if not can_hit(v, mv.get("linear", false)) or not box_hits(a, v, mv.box): continue
		if mv.height == "throw" and (v.airborne() or v.state in ["hitstun", "launched", "thrown", "guardbreak", "blockstun", "jumpsquat"]): continue
		pending.append(a)
	# decide both before applying, so that simultaneous blows trade
	var guarded := []; var mvs := []; var points := []; var limbs := []
	for a: Fighter in pending:
		var v: Fighter = a.opp()
		mvs.append(a.move); limbs.append(a.limb)
		guarded.append(blocks(v, a.x, a.move.height))
		points.append(contact_point(v, contact_guess(a)))
	for k in pending.size():
		var a: Fighter = pending[k]
		var v: Fighter = a.opp()
		var mv: Dictionary = mvs[k]
		if mv.id != "extend": a.last_attack = mv.clip if mv.clip in ["jabC", "crossC"] else mv.id
		if mv.height == "throw":
			grab(a, v); continue
		var o := { damage = mv.damage, hitstun = mv.hitstun, blockstun = mv.blockstun, push = mv.push, power = mv.power, kind = mv.kind, move = mv.id, pos = points[k], limb = limbs[k], launch = mv.launch, knockdown = mv.knockdown, spike = mv.spike, hitstop = mv.hitstop, meter = mv.meter, juggle = mv.juggle, guard = mv.guard, chip = mv.chip, height = mv.height }
		a.contact = "block" if guarded[k] else "hit"
		if guarded[k]: block(a, v, o)
		else: hit(a, v, o)

## A blow can also land on a wall, a clone or a hanging orb. Returns true when it was spent on one.
func _strike_objects(a: Fighter, mv: Dictionary) -> bool:
	if mv.height == "throw": return false
	var box: Array = mv.box
	for w in walls:
		if w.f != a.i and _box_overlaps(a, box, w.x - 0.25, w.x + 0.25, 0.0, w.height):
			a.contact = "wall"; wall_hit(w); return true
	for c in clones:
		if c.f != a.i and _box_overlaps(a, box, c.x - 0.3, c.x + 0.3, c.y, c.y + 1.7):
			a.contact = "wall"; pop_clone(c); impact(50); return true
	for p in projectiles:
		if p.f != a.i and p.alive and p.mode == "hang" and _box_overlaps(a, box, p.pos.x - p.radius, p.pos.x + p.radius, p.pos.y - p.radius, p.pos.y + p.radius):
			signature(p.f, "orbs", "broken", { p = p }, p.pos); kill_projectile(p, -1, false)
	return false

func grab(a: Fighter, v: Fighter) -> void:
	a.contact = "hit"
	if v.state == "charge": emit("charge:stop", { f = v.i })
	if v.state == "stance": signature(v.i, "stance", "end", {}, v.pos(1.0))
	v.end_move()
	v.go("thrown"); v.vx = 0.0
	v.play("hitHeavy", { fade = 0.05, restart = true })
	a.thrown = { t = 0 }
	impact(60)
	count("grab", a.id)
	if a.moves["throw"].get("command", false): signature(a.i, "slam", "grab", {}, v.pos(1.0))

func update_throw(a: Fighter) -> void:
	if a.thrown == null: return
	var v: Fighter = a.opp()
	if v.state != "thrown" or a.state != "attack":
		a.thrown = null
		if v.state == "thrown": v.neutral()
		return
	a.thrown.t += 1
	var t: int = a.thrown.t
	var mv: Dictionary = a.moves["throw"]
	var command: bool = mv.get("command", false)
	if not command and t <= 8 and v.pad().peek("light") and v.pad().peek("medium"):
		# throw escape
		v.pad().take("light"); v.pad().take("medium")
		a.thrown = null
		emit("clash", { pos = a.pos(1.2, 0.5), power = 0.45 }); stop(90); shake(0.35, 0.2)
		for f: Fighter in [a, v]:
			f.end_move(); f.go("recoil"); f.stun = 18; f.vx = -f.facing * 5.0
			f.play("blockHit", { restart = true, fade = 0.02 })
		count("tech", "throw")
		return
	v.x += (a.x + a.facing * 0.8 - v.x) * 0.3
	if t == 20:
		a.thrown = null
		if command: signature(a.i, "slam", "hit", {}, v.pos(0.2))
		hit(a, v, { damage = mv.damage, hitstun = 30, push = 6.0, power = 0.7, kind = "throw", move = "throw", pos = v.pos(1.1), limb = "handR", launch = { vx = 5.5, vy = 6.5 }, hitstop = 110, meter = 0.2, no_counter = true, min_scale = 1.0 })

# ---- projectiles ----------------------------------------------------------------------------------

func spawn(p: Dictionary) -> Dictionary:
	var out := { id = next_id, f = 0, kind = "orb", pos = Vector3.ZERO, vel = Vector3.ZERO, radius = 0.2, radius_y = 0.0, power = 0.4, alive = true, age = 0.0, data = {}, mode = "fly", own = false, heavy = false }
	out.merge(p, true)
	if out.radius_y <= 0.0: out.radius_y = out.radius
	next_id += 1
	projectiles.append(out)
	emit("projectile:spawn", { p = out })
	count("projectile", out.kind)
	return out

## over: replaces fields of the shot data (the aimed burst).
func fire(a: Fighter, shot: Dictionary, over := {}) -> void:
	var d := shot
	if not over.is_empty():
		d = shot.duplicate(); d.merge(over, true)
	var air := a.airborne()
	var h: float = 0.9 if air else d.height - (0.15 if a.id == "enma" else 0.05)
	var at := a.pos(h, 0.85)
	var vel := Vector3(a.facing * d.speed, minf(0.0, d.up - 2.0) if air else d.up, 0.0)
	var o: Fighter = a.opp()
	if d.gravity > 0.0 and not air:
		# lob it so that it comes down on where the opponent stands
		var reach := maxf(0.3, absf(o.x - at.x))
		vel.x = a.facing * clampf(reach * 1.5 + 4.0, 7.0, 13.0)
		var time := reach / absf(vel.x)
		vel.y = clampf((o.y + 1.0 - at.y + 0.5 * d.gravity * time * time) / time, -1.5, 4.5)
	spawn({ f = a.i, kind = d.kind, pos = at, vel = vel, radius = d.radius, radius_y = d.get("radius_y", 0.0), power = d.power, data = d, own = not over.has("burst"), heavy = d.kind == "rocket" })
	a.shot_cooldown = int(d.startup) + 30

func kill_projectile(p: Dictionary, victim: int, blocked: bool) -> void:
	if not p.alive: return
	p.alive = false
	emit("projectile:hit", { p = p, pos = p.pos, victim = victim, blocked = blocked })
	emit("projectile:end", { p = p })

func hanging_orbs(f: int) -> int:
	var n := 0
	for p in projectiles:
		if p.f == f and p.alive and p.kind == "jade" and p.mode != "back": n += 1
	return n

func recall_orbs(f: Fighter) -> void:
	for p in projectiles:
		if p.f != f.i or not p.alive or p.kind != "jade" or p.mode == "back": continue
		p.mode = "back"; p.age = 0.0
		var d: Vector3 = f.pos(1.2, 0.0) - p.pos
		p.vel = d.normalized() * 13.0 if d.length() > 0.1 else Vector3(-f.facing * 13.0, 0, 0)
		signature(f.i, "orbs", "return", { p = p }, p.pos)

func _burn(x: float, owner: int) -> void:
	add_zone(fighters[owner], "burn", x, 0.9, K.BURN_LIFE)

func update_projectiles() -> void:
	for p in projectiles.duplicate():
		if not p.alive: continue
		p.age += K.TICK
		var d: Dictionary = p.data
		p.vel.y -= d.get("gravity", 0.0) * K.TICK
		p.pos += p.vel * K.TICK
		var owner: Fighter = fighters[p.f]
		var v: Fighter = owner.opp()
		if p.mode == "fly" and d.has("hang") and p.age >= d.hang:
			p.mode = "hang"; p.vel = Vector3.ZERO
			signature(p.f, "orbs", "hang", { p = p }, p.pos)
		# shots against shots
		if not d.get("wave", false):
			for q in projectiles:
				if q == p or not q.alive or q.f == p.f or q.data.get("wave", false) or q.pos.distance_to(p.pos) > p.radius + q.radius + 0.15: continue
				var at: Vector3 = p.pos.lerp(q.pos, 0.5)
				# a rocket flies on through small arms
				var p_dies: bool = not (p.heavy and not q.heavy); var q_dies: bool = not (q.heavy and not p.heavy)
				for r in [p, q]:
					if r.mode == "hang": signature(r.f, "orbs", "broken", { p = r }, r.pos)
				if p_dies: kill_projectile(p, -1, false)
				if q_dies: kill_projectile(q, -1, false)
				emit("clash", { pos = at, power = 0.75 }); stop(80); shake(0.45, 0.25)
				count("clash", "projectile")
				break
		if not p.alive: continue
		for w in walls:
			if w.f != p.f and p.alive and absf(p.pos.x - w.x) < p.radius + 0.25 and p.pos.y - p.radius_y < w.height:
				kill_projectile(p, -1, false); wall_hit(w)
		for c in clones:
			if c.f != p.f and p.alive and p.mode != "hang" and absf(p.pos.x - c.x) < p.radius + 0.3 and p.pos.y < c.y + 1.8:
				kill_projectile(p, -1, false); pop_clone(c)
		if not p.alive: continue
		var b := v.hurtbox()
		var inside: bool = p.pos.x + p.radius > b[0] and p.pos.x - p.radius < b[1] and p.pos.y + p.radius_y > b[2] and p.pos.y - p.radius_y < b[3]
		if inside and p.mode != "hang" and not p.get("spent", false) and can_hit(v, not (d.get("wave", false) or d.get("lift", false))):
			var from_x: float = p.pos.x - (p.vel.x * 0.2 if absf(p.vel.x) > 0.1 else (v.x - owner.x))
			var kind: String = "super" if d.get("is_super", false) else "special"
			var o := { damage = d.damage, hitstun = d.hitstun, blockstun = d.blockstun, push = d.push, power = d.power, kind = kind, move = p.kind, pos = p.pos, limb = "body", hitstop = d.hitstop, meter = 0.1, juggle = 2, from_x = from_x, ranged = true, height = d.get("guard_height", "mid"), guard = d.get("guard", 14), knockdown = d.get("knockdown", false), lethal_chip = d.get("lethal", false), min_scale = 0.5 if kind == "super" else 0.25 }
			if d.get("lift", false): o.launch = { vx = 0.6, vy = 10.0 }
			if d.has("launch"): o.launch = d.launch
			var guarded := blocks(v, from_x, o.height)
			# the fans send a shot back, if the guard went up late enough
			if guarded and v.id == "seiran" and v.guard_t <= K.RETURN_WINDOW and not d.get("is_super", false):
				p.f = v.i; p.own = false; p.age = 0.0
				p.vel = Vector3(-p.vel.x * 1.15 if absf(p.vel.x) > 0.5 else v.facing * 12.0, 0.0, 0.0)
				p.pos.y = clampf(p.pos.y, 0.6, 1.4)
				signature(v.i, "tornado", "return", { p = p }, p.pos)
				v.flash(WHITE, 0.6); impact(90); shake(0.25, 0.2)
				continue
			if d.get("lift", false) and not guarded and v.state != "stance": signature(p.f, "tornado", "lift", {}, v.pos(1.0))
			if p.mode == "back" or d.get("wave", false): p.spent = true
			else: kill_projectile(p, v.i, guarded)
			if guarded: block(owner, v, o)
			else: hit(owner, v, o)
			if p.kind == "spear": _burn(clampf(v.x, -K.STAGE_X, K.STAGE_X), p.f)
		elif p.pos.y < p.radius * 0.5 and (p.vel.y < 0.0):
			shake(0.2, 0.2); kill_projectile(p, -1, false)
			if p.kind == "spear": _burn(p.pos.x, p.f)
		elif p.mode == "back" and absf(p.pos.x - owner.x) < 0.5:
			p.alive = false; emit("projectile:end", { p = p })
		elif p.age > d.get("life", 2.5) or absf(p.pos.x) > K.STAGE_X + 1.5:
			p.alive = false; emit("projectile:end", { p = p })
	for k in range(projectiles.size() - 1, -1, -1):
		if not projectiles[k].alive: projectiles.remove_at(k)

# ---- signature objects ----------------------------------------------------------------------------

func has_wall(f: int) -> bool: return walls.any(func(w): return w.f == f)

func raise_wall(f: Fighter) -> void:
	var w := { id = next_id, f = f.i, x = clampf(f.x + f.facing * 1.35, -K.STAGE_X + 0.3, K.STAGE_X - 0.3), height = 2.0, hp = 2, t = 360 }
	next_id += 1; walls.append(w); f.cooldown.wall = 480
	signature(f.i, "wall", "raise", { x = w.x, height = w.height }, Vector3(w.x, 0, 0))
	shake(0.35, 0.25)

func wall_hit(w: Dictionary) -> void:
	w.hp -= 1
	impact(60); shake(0.3, 0.2)
	if w.hp > 0: signature(w.f, "wall", "hit", { hp = w.hp }, Vector3(w.x, 1.0, 0))
	else:
		signature(w.f, "wall", "break", {}, Vector3(w.x, 1.0, 0)); walls.erase(w)

func add_zone(f: Fighter, kind: String, x: float, r: float, life: int) -> void:
	var id := "icefield" if kind == "ice" else "burn"
	for z in zones.duplicate():
		if z.f == f.i and z.kind == kind:
			zones.erase(z); signature(z.f, id, "end", {}, Vector3(z.x, 0, 0))
	x = clampf(x, -K.STAGE_X, K.STAGE_X)
	zones.append({ f = f.i, kind = kind, x = x, r = r, t = life })
	signature(f.i, id, "start", { x = x, radius = r, dur = life * K.TICK }, Vector3(x, 0, 0))

func add_clone(f: Fighter, kind: String, x: float, life: int) -> void:
	for c in clones.duplicate():
		if c.f == f.i: pop_clone(c)
	x = clampf(x, -K.STAGE_X + 0.3, K.STAGE_X - 0.3)
	var o: Fighter = f.opp()
	var c := { f = f.i, kind = kind, x = x, y = 0.0, facing = (1.0 if o.x >= x else -1.0), t = 0, life = life, move = f.last_attack if kind == "hair" else "" }
	clones.append(c)
	signature(f.i, "clone", "spawn", { x = x, facing = c.facing, dur = life * K.TICK, kind = kind }, Vector3(x, 0, 0))

func pop_clone(c: Dictionary) -> void:
	clones.erase(c)
	signature(c.f, "clone", "pop", {}, Vector3(c.x, 1.0, 0))

func reels_pending(f: int) -> bool: return timers.any(func(t): return t.f == f)

func start_reels(f: Fighter) -> void:
	var r := rng.next()
	var result := "coins" if r < 0.32 else ("slam" if r < 0.62 else ("heal" if r < 0.82 else "dud"))
	var s := { coins = "coin", slam = "desk", heal = "heart" }
	var symbols: Array = [s[result], s[result], s[result]] if s.has(result) else ["coin", "desk", "skull"]
	f.cooldown.reels = 0
	f.move.reels = { result = result, symbols = symbols }

func reel_tick(f: Fighter, frame: int) -> void:
	var r: Dictionary = f.move.reels
	if frame == 1: signature(f.i, "reels", "start", { result = r.result, symbols = r.symbols }, f.pos(2.0))
	var stops := [20, 35, 50]
	if frame in stops:
		var k := stops.find(frame)
		signature(f.i, "reels", "stop%d" % (k + 1), { symbol = r.symbols[k] }, f.pos(2.0))
	if frame != f.move.startup: return
	var o: Fighter = f.opp()
	var x := o.x
	match r.result:
		"coins":
			signature(f.i, "reels", "result", { result = "coins", dur = 0.5 }, f.pos(2.0))
			signature(f.i, "slam", "coins_mark", { x = x, radius = 1.5, dur = 0.5 }, Vector3(x, 0, 0))
			for k in 8: timers.append({ t = 30 + k * 5, f = f.i, kind = "coin", x = x + [-0.9, 0.3, -0.3, 0.9, 0.0, -0.6, 0.6, 0.0][k] })
		"slam":
			signature(f.i, "reels", "result", { result = "slam", dur = 0.6 }, f.pos(2.0))
			signature(f.i, "slam", "mark", { x = x, radius = 1.1, dur = 0.6 }, Vector3(x, 0, 0))
			timers.append({ t = 36, f = f.i, kind = "desk", x = x })
		"heal":
			signature(f.i, "reels", "result", { result = "heal", dur = 0.0 }, f.pos(2.0))
			f.hp = minf(f.max_hp, f.hp + 170.0); f.recover = maxf(f.recover, f.hp)
			signature(f.i, "reels", "heal", { amount = 170 }, f.pos(1.0))
		"dud":
			signature(f.i, "reels", "result", { result = "dud", dur = 0.0 }, f.pos(2.0))
			signature(f.i, "reels", "dud", {}, f.pos(1.0))

func _timer(e: Dictionary) -> void:
	var a: Fighter = fighters[e.f]
	var v: Fighter = a.opp()
	if e.kind == "coin":
		spawn({ f = e.f, kind = "coin", pos = Vector3(e.x, 4.6, 0), vel = Vector3(0, -9.0, 0), radius = 0.22, power = 0.3,
			data = { damage = 24.0, hitstun = 20, blockstun = 12, push = 1.5, power = 0.3, hitstop = 35, life = 1.5, gravity = 6.0, guard_height = "overhead", guard = 6 } })
	elif e.kind == "desk":
		signature(e.f, "slam", "hit", {}, Vector3(e.x, 0, 0))
		shake(0.9, 0.35)
		if absf(v.x - e.x) < 1.1 + v.c.half * 0.5 and v.y < 1.6 and can_hit(v):
			var o := { damage = 165.0, hitstun = 34, blockstun = 22, push = 4.0, power = 0.9, kind = "special", move = "desk", pos = v.pos(1.2), limb = "body", knockdown = true, hitstop = 120, ranged = true, height = "overhead", from_x = e.x - 0.01, juggle = 3, guard = 30 }
			if blocks(v, v.x + v.facing, "overhead"): block(a, v, o)
			else: hit(a, v, o)

func update_objects() -> void:
	for w in walls.duplicate():
		w.t -= 1
		if w.t <= 0:
			walls.erase(w); signature(w.f, "wall", "crumble", {}, Vector3(w.x, 0, 0))
	for z in zones.duplicate():
		z.t -= 1
		if z.kind == "burn":
			var v: Fighter = fighters[1 - z.f]
			if z.t % 12 == 0 and v.y < 0.05 and absf(v.x - z.x) < z.r + v.c.half * 0.3 and v.hp > 1.0 and not (v.state in UNHITTABLE):
				v.hp = maxf(1.0, v.hp - roundf(8.0 * rate(fighters[z.f]))); v.flash(Vector3(1, 0.3, 0.05), 0.5)
				signature(z.f, "burn", "tick", {}, v.pos(0.1))
		if z.t <= 0:
			zones.erase(z); signature(z.f, "icefield" if z.kind == "ice" else "burn", "end", {}, Vector3(z.x, 0, 0))
	for c in clones.duplicate():
		c.t += 1
		var owner: Fighter = fighters[c.f]
		if c.kind == "hair" and c.move != "":
			var mv: Dictionary = owner.moves[c.move]
			if c.t == 24:
				var v: Fighter = owner.opp()
				c.facing = 1.0 if v.x >= c.x else -1.0
				signature(c.f, "clone", "strike", { move = c.move, x = c.x, facing = c.facing }, Vector3(c.x, 1.0, 0))
				var b := v.hurtbox()
				var reach: float = mv.box[0] + 0.3
				var near: bool = (v.x - c.x) * c.facing > -0.4 and (v.x - c.x) * c.facing < reach + v.c.half and b[2] <= mv.box[2] and b[3] >= mv.box[1]
				if near and mv.height != "throw" and can_hit(v, mv.get("linear", false)):
					var o := { damage = mv.damage * 0.8, hitstun = mv.hitstun, blockstun = mv.blockstun, push = mv.push, power = mv.power, kind = "special", move = c.move, pos = contact_point(v, Vector3(c.x + c.facing, 1.2, 0)), limb = "body", launch = mv.launch, knockdown = mv.knockdown, hitstop = mv.hitstop, juggle = 1, from_x = c.x, ranged = true, height = mv.height, guard = mv.guard }
					if blocks(v, c.x, mv.height): block(owner, v, o)
					else: hit(owner, v, o)
		if c.t >= c.life and c in clones: pop_clone(c)
	for e in timers.duplicate():
		e.t -= 1
		if e.t <= 0:
			timers.erase(e); _timer(e)

# ---- supers ---------------------------------------------------------------------------------------

func start_super(f: Fighter) -> bool:
	if cine != null or supers[f.i] != null or f.airborne() or f.hp <= 0.0: return false
	f.meter -= 1.0
	f.end_move()
	supers[f.i] = Super.new(self, f)
	count("super", f.c.sup.name)
	return true

func start_ultimate(f: Fighter) -> bool:
	if cine != null or supers[0] != null or supers[1] != null or f.airborne() or f.hp <= 0.0: return false
	var v: Fighter = f.opp()
	if v.hp <= 0.0 or v.state in UNHITTABLE or v.y > 2.2: return false
	f.meter -= 3.0
	f.end_move()
	cine = Ultimate.new(self, f)
	count("ultimate", f.c.ultimate.name)
	return true

## The other fighter answers with their own ultimate, any time before the entry begins.
func _answer_ultimate() -> void:
	if cine == null or cine.dual or cine.i >= 0: return
	var v: Fighter = cine.v
	if v.meter < K.MAX_METER or v.hp <= 0.0 or v.y > 0.01 or not (v.state in ANSWERING) or not v.pad().peek("ultimate"): return
	v.pad().take("ultimate")
	v.meter -= K.MAX_METER
	count("ultimate", v.c.ultimate.name)
	cine = Dual.new(self, cine.a, v)

# ---- step -----------------------------------------------------------------------------------------

func separate() -> void:
	var a: Fighter = fighters[0]; var b: Fighter = fighters[1]
	var loose := ["thrown", "teleport", "ko", "cine", "sidestep"]
	var dx := b.x - a.x
	var mn: float = a.c.half + b.c.half
	if not (a.state in loose) and not (b.state in loose) and absf(dx) < mn and absf(a.y - b.y) < 1.25:
		var sgn: float = 1.0 if dx > 0.001 else (-1.0 if dx < -0.001 else a.facing)
		var push: float = (mn - absf(dx)) * sgn
		a.x -= push * 0.5; b.x += push * 0.5
		# whoever is pinned against a wall stays there, the other one moves out
		for e in [[a, b, sgn], [b, a, -sgn]]:
			var lim: float = K.STAGE_X - e[0].c.half
			if absf(e[0].x) > lim:
				e[0].x = signf(e[0].x) * lim; e[1].x = e[0].x + e[2] * mn
	dx = b.x - a.x
	if absf(dx) > K.MAX_GAP:
		var over: float = (absf(dx) - K.MAX_GAP) * signf(dx) * 0.5
		a.x += over; b.x -= over

## Nobody is left without control for longer than 2.5 s outside an ultimate.
func _limit_wait(f: Fighter, frozen: bool) -> void:
	if cine != null: return
	var locked: bool = f.state in LOCKING or frozen
	if not locked or f.hp <= 0.0:
		f.locked = 0; return
	f.locked += 1
	max_locked = maxi(max_locked, f.locked)
	if f.locked >= K.MAX_LOCK - 40 and (f.state == "hitstun" or f.state == "launched"): f.juggle_out = true
	if f.locked >= K.MAX_LOCK and not frozen:
		combo_end(f)
		f.invul = 30; f.stun = 0; f.spiked = false; f.locked = 0
		if f.state == "guardbreak": f.guard = K.GUARD_MAX
		if f.airborne():
			f.air_jumps = 0; f.go("air"); f.play("jump", { fade = 0.08, restart = true })
		else:
			f.face(); f.neutral()
		f.flash(Vector3(0.6, 0.9, 1.0), 0.8)
		count("lock", "released")

func step() -> void:
	tick += 1
	for f: Fighter in fighters:
		f.px = f.x; f.py = f.y
		pads[f.i].sample(tick)
		if f.tag != null:
			f.tag.t += 1
			if f.tag.t > 60: f.tag = null

	if cine != null:
		_answer_ultimate()
		cine.update()
	elif freeze_t > 0:
		# super flash: only the caster moves
		freeze_t -= 1
		if supers[freeze_owner] != null: supers[freeze_owner].update()
		# what the frozen player presses during the flash is still there when it ends
		for e in pads[1 - freeze_owner].buffer:
			if not e[2]: e[1] += 1
		_limit_wait(fighters[1 - freeze_owner], true)
	else:
		for f: Fighter in fighters:
			f.update()
			if cine != null: break          # an ultimate owns both from this frame on
		for s in supers:
			if s != null: s.update()
		for f: Fighter in fighters: f.integrate()
		separate()
		for f: Fighter in fighters: update_throw(f)
		resolve_attacks()
		update_projectiles()
		update_objects()
		Super.clash(self)
		for s in supers:
			if s != null: s.strike()
		for f: Fighter in fighters: _limit_wait(f, false)

	for f: Fighter in fighters:
		pads[f.i].after()
		var o: Fighter = f.opp()
		if f.combo > 0 and not (o.state in ["hitstun", "launched", "thrown"]) and cine == null and supers[f.i] == null:
			f.combo_hold -= 1
			if f.combo_hold <= 70: flush_combo(f)
		if training:
			f.meter = K.MAX_METER
			if f.in_neutral() and o.in_neutral():
				f.hp = minf(f.max_hp, f.hp + 12.0); f.recover = f.hp
			f.hp = maxf(1.0, f.hp)

	for b in beams: b.time += K.TICK
	for k in range(beams.size() - 1, -1, -1):
		if beams[k].phase == "end" and beams[k].time > 0.4: beams.remove_at(k)

## Everything that decides the outcome, for determinism checks.
func digest() -> String:
	var s := "%d %d %d %d" % [tick, rng.state, projectiles.size(), stage]
	for f: Fighter in fighters: s += " | %.6f %.6f %.3f %.3f %s %d %d" % [f.x, f.y, f.hp, f.meter, f.state, f.t, f.ammo]
	for p in projectiles: s += " (%.4f %.4f)" % [p.pos.x, p.pos.y]
	return s
