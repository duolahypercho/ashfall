extends RefCounted
## One fighter's simulation: a small state machine stepped at 60 Hz. It tells its view which clip to start; rules never read the view.

const K := preload("consts.gd")
const R := preload("roster.gd")
const U := preload("ultdata.gd")

const NEUTRAL := ["idle", "walk", "crouch", "block"]
const REELING := ["hitstun", "launched", "thrown", "guardbreak", "blockstun"]
const WHITE := Vector3.ONE
const BLUE := Vector3(0.15, 0.55, 1.0)

var sim: RefCounted
var i := 0
var id := "raiken"
var c: Dictionary
var moves: Dictionary
var meter := 0.0
var wins := 0

var x := 0.0; var y := 0.0; var px := 0.0; var py := 0.0; var vx := 0.0; var vy := 0.0
var facing := 1.0
var state := "idle"
var t := 0
var move: Variant = null       # the move under way (Dictionary)
var mf := 0
var contact := ""              # "", hit, block, wall
var limb := "handR"
var hp := 1000.0; var max_hp := 1000.0; var recover := 1000.0; var guard := 100.0
var stun := 0; var invul := 0; var armor := 0
var crouching := false
var air_jumps := 1; var air_dashes := 1; var air_shots := 1; var air_chain := 0
var combo := 0; var combo_damage := 0.0; var combo_hold := 0; var last_combo := 0
var juggle := 0; var juggle_out := false
var wall_used := false; var bounce_used := false; var spiked := false
var clip := ""
var tag: Variant = null
var thrown: Variant = null
var step_t := 0; var sliding := false; var charge_bar := 0.0; var hop := false; var shot_cooldown := 0
var locked := 0                # ticks without control, outside ultimates
var guard_t := 0               # ticks guard has been held (the fan's return window)
var escaped := false           # the one escape of this round
var tele_x := 0.0; var tele_y := 0.0
var ammo := 6
var cooldown := { wall = 0, icefield = 0, clone = 0 }
var last_attack := ""          # for the hair clone

func _init(s: RefCounted, index: int, fighter_id: String) -> void:
	sim = s; i = index; set_id(fighter_id)
	reset(2.4 if index else -2.4)

func set_id(fighter_id: String) -> void:
	id = fighter_id; c = R.CHARACTERS[id]; moves = R.moves_of(id); max_hp = c.hp

func reset(at: float) -> void:
	if state == "charge": sim.emit("charge:stop", { f = i })      # a new round or another character may cut it short
	x = at; y = 0.0; px = at; py = 0.0; vx = 0.0; vy = 0.0; facing = -1.0 if at > 0.0 else 1.0
	state = "idle"; t = 0; move = null; mf = 0; contact = ""
	hp = max_hp; recover = max_hp; guard = K.GUARD_MAX; stun = 0; invul = 0; armor = 0; crouching = false
	air_jumps = c.air_jumps; air_dashes = c.air_dashes; air_shots = 1; air_chain = 0
	combo = 0; combo_damage = 0.0; combo_hold = 0; juggle = 0; juggle_out = false; wall_used = false; bounce_used = false; spiked = false
	clip = ""; tag = null; thrown = null; step_t = 0; sliding = false; charge_bar = 0.0; hop = false; shot_cooldown = 0
	locked = 0; guard_t = 0; escaped = false; ammo = 6; cooldown = { wall = 0, icefield = 0, clone = 0 }; last_attack = ""

func opp() -> RefCounted: return sim.fighters[1 - i]
func pad() -> RefCounted: return sim.pads[i]
func view() -> Variant: return sim.view(i)
func airborne() -> bool: return y > 0.001 or vy > 0.0
func forward() -> String: return "right" if facing > 0.0 else "left"
func backward() -> String: return "left" if facing > 0.0 else "right"
func in_neutral() -> bool: return state in NEUTRAL
func can_act() -> bool: return state in NEUTRAL or state == "air" or state == "airdash" or (state == "land" and t >= 2) or (state == "dash" and t >= 3)
func reeling() -> bool: return state in REELING
func pos(h := 0.0, dx := 0.0) -> Vector3: return Vector3(x + dx * facing, y + h, 0.0)

func face() -> void:
	var o := opp()
	if absf(o.x - x) > 0.05: facing = 1.0 if o.x > x else -1.0

func play(name: String, opts := {}) -> void:
	clip = name
	var v: Variant = view()
	if not v: return
	if U.CLIP_FALLBACK.has(name) and not sim.has_clip(v, name):
		name = U.CLIP_FALLBACK[name]
		# a stand-in is stretched or squeezed to the length the part asks for
		if opts.has("length") and "clips" in v and v.clips.has(name) and v.clips[name].get("strike", 0.0) == 0.0:
			opts = opts.duplicate(); opts.speed = v.clips[name].duration / opts.length; opts.loop = v.clips[name].loop
	v.play(name, opts)

## Locomotion clips only restart when they change.
func loop(name: String, fade := 0.1) -> void:
	if clip != name: play(name, { loop = true, fade = fade })

func expression(e: String) -> void:
	var v: Variant = view()
	if v: v.set_expression(e)

func flash(color: Vector3, amount: float) -> void:
	var v: Variant = view()
	if v: v.set_flash(color, amount)

func sig(sid: String, phase: String, p := {}) -> void: sim.signature(i, sid, phase, p, pos(1.0))

func go(s: String) -> void:
	state = s; t = 0

func end_move() -> void:
	if move != null:
		sim.emit("move:end", { f = i, move = move.id }); move = null

func neutral() -> void:
	end_move()
	go("air" if airborne() else "idle")
	if airborne(): play("fall", { fade = 0.12, loop = true })
	else:
		play("idle", { fade = 0.1, loop = true }); expression("neutral")

# ---- actions --------------------------------------------------------------------------------------

func start_move(mid: String, data: Variant = null) -> void:
	var mv: Dictionary = data if data != null else moves[mid]
	end_move()
	if not airborne():
		face(); vx *= 0.25
	move = mv; mf = 0; contact = ""; crouching = mid == "sweep"
	limb = mv.limb
	go("attack")
	armor = mv.armor
	play(mv.clip, { fade = 0.04, restart = true, loop = false, startup = mv.startup * K.TICK, active = mv.active * K.TICK, recovery = mv.recovery * K.TICK })
	expression("angry" if mv.kind == "light" else "shout")
	sim.emit("move:start", { f = i, move = mv.id, kind = mv.kind, clip = mv.clip })

## A move that is not one of the eleven normals: shots and signatures.
func _special(mid: String, clip_name: String, startup: int, active: int, recovery: int, extra := {}) -> void:
	var m := { id = mid, clip = clip_name, kind = "special", startup = startup, active = active, recovery = recovery, level = 6, air = airborne(), box = null, limb = "handR", armor = 0, lunge = 0.0, drop = false, shot = null, sig = "" }
	m.merge(extra, true)
	start_move(mid, m)

func shoot() -> bool:
	var s: Dictionary = c.shot
	var air := airborne()
	if shot_cooldown > 0 or (air and air_shots <= 0): return false
	if id == "hitman" and ammo <= 0: return false
	var mine := 0
	for p in sim.projectiles:
		if p.f == i and p.alive and p.get("own", false): mine += 1
	if mine >= (2 if id == "lingyu" else (3 if id == "hitman" else 1)): return false
	if air:
		air_shots -= 1; vy = 3.0; vx *= 0.3
	if id == "hitman": ammo -= 1
	_special("fireball", "fireball", s.startup, s.active, s.recovery, { shot = s })
	return true

## down+U and back+U. Returns false when the fighter has no such move or cannot pay for it, so the plain shot comes out.
func signature_move(down: bool, back: bool) -> bool:
	if airborne() or not (down or back): return false
	match id:
		"gozan":
			if down and cooldown.wall <= 0 and not sim.has_wall(i):
				_special("wall", "sig2", 18, 2, 22, { sig = "wall" }); return true
		"hisame":
			if back:
				end_move(); face(); go("stance"); vx = 0.0; play("sig1", { fade = 0.04, restart = true }); expression("angry")
				sig("stance", "start", { dur = K.STANCE_END * K.TICK }); sim.emit("move:start", { f = i, move = "stance", kind = "special" })
				return true
			if down and cooldown.icefield <= 0:
				_special("icefield", "sig2", 20, 2, 20, { sig = "icefield" }); return true
		"wukong":
			if back and cooldown.clone <= 0 and last_attack != "":
				_special("hairclone", "sig2", 10, 2, 16, { sig = "clone" }); return true
			if down:
				_special("extend", "sig1", 14, 4, 24, { sig = "extend", box = [3.0, 0.7, 1.45], limb = "weaponTip", damage = 82.0, hitstun = 28, blockstun = 16, push = 5.5, power = 0.55, height = "mid", launch = null, knockdown = false, spike = false, hitstop = 90, meter = 0.11, juggle = 2, guard = 14, chip = 0.0, ideal = 3.0, linear = true })
				sig("extend", "start", { reach = 3.0 })
				return true
		"lingyu":
			if down and sim.hanging_orbs(i) > 0:
				_special("recall", "sig1", 10, 2, 14, { sig = "recall" }); return true
		"hitman":
			if down and ammo > 0:
				_special("burst", "sig1", 42, 14, 24, { sig = "laser" }); return true
			if back and ammo >= 2 and shot_cooldown <= 0:
				ammo -= 2
				var s: Dictionary = c.rocket
				_special("bazooka", "sig2", s.startup, s.active, s.recovery, { shot = s })
				return true
		"jackpot":
			if down and hp > 60.0 and not sim.reels_pending(i):
				hp -= 60.0; recover = minf(recover, hp)
				_special("reels", "sig1", 55, 1, 8, { sig = "reels" })
				sim.start_reels(self)
				return true
	return false

func teleport() -> bool:
	if meter < 0.5: return false
	meter -= 0.5
	end_move()
	go("teleport"); vx = 0.0; vy = 0.0
	play("teleport", { fade = 0.03, restart = true })
	# the real destination is fixed now and shown before arrival
	var o := opp()
	var behind: float = 1.0 if o.x >= x else -1.0
	tele_x = o.x + behind * 1.15
	if absf(tele_x) > K.STAGE_X - 0.1: tele_x = o.x - behind * 1.15          # no room behind: come out in front
	tele_y = maxf(0.0, o.y - 0.2) if o.airborne() else 0.0
	sim.emit("teleport:mark", { f = i, from = pos(), to = Vector3(tele_x, tele_y, 0.0), dur = K.TELEPORT_AT * K.TICK })
	return true

func jump(short := false) -> void:
	end_move()
	go("jumpsquat"); hop = short
	play("jump", { fade = 0.05, restart = true })

func lift_off(up: float, side: float) -> void:
	vy = up; vx = side; y = maxf(y, 0.002)
	go("air")
	sim.emit("jump", { f = i, pos = pos() })

func dash(dir: float) -> void:
	var fwd := dir == facing
	end_move()
	sim.emit("airdash" if airborne() else ("dash" if fwd else "backdash"), { f = i, pos = pos(1.0 if airborne() else 0.0), dir = Vector3(dir, 0, 0) })
	if airborne():
		air_dashes -= 1; go("airdash"); vx = dir * 11.5; vy = 0.6
		play("airdash", { fade = 0.05, restart = true })
	elif fwd:
		go("dash"); vx = dir * c.dash * sim.slow_factor(self)
		play("run", { fade = 0.05, loop = true })
	else:
		go("backdash"); vx = dir * c.back * sim.slow_factor(self); invul = 8
		play("backdash", { fade = 0.03, restart = true })

func sidestep() -> void:
	end_move(); face(); go("sidestep"); vx = 0.0
	play("sidestep", { fade = 0.03, restart = true })
	sig("sidestep", "start")

## Buffered buttons to actions, in priority order. `from` is the move being cancelled, or null.
func buttons(from: Variant = null) -> bool:
	var p := pad(); var air := airborne(); var down: bool = p.is_down("down"); var fwd: bool = p.is_down(forward())
	var level: int = -1 if from == null else from.level
	if not air and 8 > level and meter >= 3.0 and p.peek("ultimate") and sim.start_ultimate(self):
		p.take("ultimate"); return true
	if not air and 7 > level and meter >= 1.0 and p.peek("super") and sim.start_super(self):
		p.take("super"); return true
	if from == null and p.peek("teleport") and teleport():
		p.take("teleport"); return true
	if from == null and not air and p.peek("light") and p.peek("medium"):
		p.take("light"); p.take("medium"); start_move("throw"); return true
	for b in ["heavy", "medium", "light"]:
		if not p.peek(b): continue
		var mid: String
		if air: mid = "airPunch" if b == "light" else ("airKick" if b == "medium" else "airSpike")
		elif b == "light": mid = "cross" if from != null and from.id == "jab" else "jab"
		elif b == "medium": mid = "sweep" if down else ("axekick" if fwd else "roundhouse")
		else: mid = "uppercut" if down else "heavy"
		var mv: Dictionary = moves[mid]
		# close and far lights: decided by the gap alone, never by which clips exist
		if not air and (mid == "jab" or mid == "cross") and absf(opp().x - x) < R.CLOSE_GAPS.get(id, R.CLOSE_GAP): mv = moves[mid + "C"]
		# the rushdown fighter may tap the air punch twice, which is what makes the air strings long
		var chain: bool = from != null and mid == "airPunch" and from.id == "airPunch" and id == "raiken" and air_chain < 2
		if not (mv.level > level or chain): continue
		p.take(b)
		if chain: air_chain += 1
		start_move(mid, mv)
		return true
	if 6 > level and p.peek("projectile"):
		if from == null and signature_move(down, p.is_down(backward())):
			p.take("projectile"); return true
		if shoot():
			p.take("projectile"); return true
	return false

func movement() -> bool:
	var p := pad()
	if not airborne() and (p.take("sidestep") or (p.is_down("guard") and p.take("dash"))):
		sidestep(); return true
	var dir := 0.0
	if p.take("dashLeft"): dir = -1.0
	if p.take("dashRight"): dir = 1.0
	if dir == 0.0 and p.peek("dash"):
		p.take("dash"); dir = -1.0 if p.is_down("left") else (1.0 if p.is_down("right") else facing)
	if dir != 0.0:
		if not airborne():
			face(); dash(dir); return true
		if air_dashes > 0 and y > 0.35:
			dash(dir); return true
	if p.peek("up"):
		if not airborne():
			p.take("up"); jump(); return true
		if air_jumps > 0 and y > 0.3:
			p.take("up"); air_jumps -= 1; end_move()
			lift_off(c.jump * 0.86, ((1.0 if p.is_down("right") else 0.0) - (1.0 if p.is_down("left") else 0.0)) * c.walk_f * 1.3)
			play("jump", { fade = 0.05, restart = true })
			return true
	return false

# ---- per tick -------------------------------------------------------------------------------------

func update() -> void:
	var p := pad(); var o := opp()
	t += 1
	if invul > 0: invul -= 1
	if shot_cooldown > 0: shot_cooldown -= 1
	for k in cooldown:
		if cooldown[k] > 0: cooldown[k] -= 1
	guard_t = guard_t + 1 if (p.is_down("guard") or p.is_down(backward())) else 0
	if not reeling() and guard < K.GUARD_MAX: guard = minf(K.GUARD_MAX, guard + 0.22)
	if recover > hp and not reeling(): recover = maxf(hp, recover - 3.0)
	if (state == "hitstun" or state == "launched") and p.peek("teleport") and try_escape():
		p.take("teleport"); return

	match state:
		"idle", "walk", "crouch", "block": update_neutral()
		"dash":
			face()
			# ease out, but keep running while forward stays held
			if t > 9 and p.is_down(forward()) and absf(o.x - x) > 1.3:
				var run: float = c.run * sim.slow_factor(self)
				vx = facing * run; footsteps(9, run)
			else: vx *= 0.86
			if t >= 3 and (buttons() or movement()): return
			if absf(o.x - x) < 0.95: vx *= 0.5
			if t > 14 and absf(vx) < 3.0: neutral()
			elif t > 9 and (p.is_down(backward()) or p.is_down("down") or p.is_down("guard")): neutral()
		"backdash":
			vx *= 0.88
			if t >= 18: neutral()
		"sidestep":
			vx = 0.0
			if t >= K.SIDESTEP_END: neutral()
		"jumpsquat":
			vx *= 0.7
			if t >= 3:
				var dir := (1.0 if p.is_down("right") else 0.0) - (1.0 if p.is_down("left") else 0.0)
				var short: bool = hop or not p.is_down("up")
				air_jumps = c.air_jumps; air_dashes = c.air_dashes; air_shots = 1
				lift_off(c.hop if short else c.jump, dir * c.walk_f * 1.35)
		"air":
			if vy < 0.0 and clip == "jump": loop("fall", 0.15)
			if not buttons(): movement()
		"airdash":
			vy = 0.3; vx *= 0.955
			if t >= 4 and buttons(): return
			if t >= 13:
				vx *= 0.55; go("air"); play("fall", { fade = 0.1, loop = true })
		"land":
			vx *= 0.6
			if t >= 2 and (buttons() or movement()): return
			if t >= 4: neutral()
		"attack": update_attack()
		"charge":
			face()
			var before := meter
			meter = minf(K.MAX_METER, meter + K.TICK * 0.62 * sim.meter_rate)
			charge_bar += K.TICK * 0.62
			if floorf(meter) > floorf(before) or charge_bar >= 1.0:
				charge_bar = 0.0
				sim.emit("powerup", { f = i, pos = pos() }); sim.shake(0.35, 0.3)
			if not p.is_down("charge") or meter >= K.MAX_METER or p.peek("light") or p.peek("super") or p.peek("projectile") or p.is_down("guard"): stop_charge()
		"teleport":
			if t == K.TELEPORT_AT:
				var from := pos()
				x = tele_x; px = x; y = tele_y; py = y
				face()
				sim.emit("teleport", { f = i, from = from, to = pos() })
				if id == "kuroha": sim.add_clone(self, "feather", from.x, K.CLONE_LIFE)
			if t >= K.TELEPORT_AT + 3 and buttons(): return
			if t >= K.TELEPORT_AT + 10: neutral()
		"blockstun":
			vx *= 0.84; stun -= 1
			if stun <= 0: neutral()
		"hitstun":
			vx *= 0.855; stun -= 1
			if stun <= 0:
				sim.combo_end(self); neutral()
		"launched":
			if stun > 0: stun -= 1
			# air recovery: any button once the stun has run out
			elif y > 0.6 and not spiked and hp > 0.0 and (p.take("up") or p.take("light") or p.take("medium") or p.take("dash")):
				sim.combo_end(self)
				invul = 18; juggle = 0; vy = 5.5; vx = -facing * 3.0
				air_jumps = 0; go("air")
				play("jump", { fade = 0.08, restart = true }); expression("angry")
		"knockdown":
			vx *= 0.82
			if sliding and absf(vx) < 2.0: sliding = false
			if hp <= 0.0: return
			if t >= 30:
				go("getup"); invul = 22
				play("getup", { fade = 0.08, restart = true })
				# wakeup: hold back or forward to roll
				vx = ((1.0 if p.is_down("right") else 0.0) - (1.0 if p.is_down("left") else 0.0)) * 5.5
		"getup":
			vx *= 0.9
			if t >= 18:
				face()
				# reversal: a buffered attack comes out on the first free frame, the launcher with a few invulnerable frames
				if p.peek("heavy") and p.is_down("down"): invul = 8
				if not buttons(): neutral()
		"guardbreak":
			vx *= 0.85
			if t >= 70:
				guard = K.GUARD_MAX; neutral()
		"thrown":
			vx = 0.0; vy = 0.0
		"recoil":
			vx *= 0.86; stun -= 1
			if stun <= 0: neutral()
		"stance":
			vx = 0.0
			if t >= K.STANCE_END:
				sig("stance", "end"); neutral()
		"reload":
			vx = 0.0
			if t >= K.RELOAD:
				ammo = 6; sig("reload", "done", { ammo = ammo }); neutral()

func stop_charge() -> void:
	sim.emit("charge:stop", { f = i })
	neutral()

func footsteps(every: int, speed: float) -> void:
	step_t += 1
	if step_t >= every:
		step_t = 0; sim.emit("footstep", { f = i, pos = pos(0.0, 0.15), speed = speed })

func start_reload() -> void:
	end_move(); go("reload"); vx = 0.0
	play("sig2", { fade = 0.1, restart = true })
	sig("reload", "start", { dur = K.RELOAD * K.TICK })

## The one escape of a round, with a price. Kuroha substitutes: cheaper, and always lands behind.
func try_escape() -> bool:
	var cost := 0.5 if id == "kuroha" else 1.0
	if escaped or meter < cost or hp <= 0.0 or sim.cine != null or juggle_out: return false
	escaped = true; meter -= cost
	var o := opp()
	var from := pos()
	sim.combo_end(self)
	invul = 24; juggle = 0; spiked = false; vx = 0.0; vy = 0.0; stun = 0
	flash(WHITE, 1.0); expression("angry")
	if id == "kuroha":
		var lim: float = K.STAGE_X - 0.1
		var want: float = o.x - o.facing * 1.15
		if absf(want) > lim:
			o.x = clampf(want, -lim, lim) + o.facing * 1.15; o.px = o.x; want = clampf(want, -lim, lim)
		x = want; px = x; y = 0.0; py = 0.0
		face(); go("recoil"); stun = 6
		play("teleport", { fade = 0.02, restart = true })
		sig("escape", "substitute", { from = from, to = pos() })
		sim.emit("teleport", { f = i, from = from, to = pos() })
	else:
		face()
		go("air" if airborne() else "idle")
		if airborne():
			vy = 5.0; play("jump", { fade = 0.05, restart = true })
		else: play("powerup", { fade = 0.02, restart = true })
		if absf(o.x - x) < 2.6 and not (o.state in ["cine", "super", "thrown"]):
			o.end_move(); o.go("recoil"); o.stun = 20; o.vx = (1.0 if o.x >= x else -1.0) * 8.0
			o.play("blockHit", { fade = 0.02, restart = true })
		sig("escape", "burst")
		sim.shake(0.4, 0.2); sim.impact(70)
	return true

func update_neutral() -> void:
	var p := pad(); var o := opp()
	face()
	if id == "hitman" and ammo <= 0:
		start_reload(); return
	if buttons() or movement(): return
	var guard_button: bool = p.is_down("guard"); var down: bool = p.is_down("down")
	var back: bool = p.is_down(backward()); var fwd: bool = p.is_down(forward())
	crouching = down
	if p.is_down("charge") and meter < K.MAX_METER and not guard_button:
		go("charge"); vx = 0.0; charge_bar = 0.0
		play("charge", { loop = true, fade = 0.1 }); expression("shout")
		sim.emit("charge:start", { f = i })
		return
	# holding back walks away until something is actually coming, then it guards
	var threat: bool = (o.state == "attack" and absf(o.x - x) < 2.4 * o.c.reach) or o.state == "super" or sim.shot_near(self, 3.0)
	var walk: float = sim.slow_factor(self, true)
	if guard_button or (back and threat):
		state = "block"; vx *= 0.6
		loop("crouchBlock" if down else "block", 0.05)
	elif down:
		state = "crouch"; vx *= 0.5
		loop("crouch", 0.08)
	elif fwd or back:
		state = "walk"
		var s: float = (c.walk_f if fwd else c.walk_b) * walk
		vx = (1.0 if fwd else -1.0) * facing * s
		loop("walkF" if fwd else "walkB", 0.1)
		footsteps(19, s)
	else:
		state = "idle"; vx *= 0.55; step_t = 10
		loop("idle", 0.12)

func update_attack() -> void:
	var mv: Dictionary = move; var o := opp(); var p := pad()
	mf += 1
	var startup: int = mv.startup; var active: int = mv.active; var recovery: int = mv.recovery
	# close the last few centimetres so the limb really arrives
	if mf < startup and mv.box != null and mv.id != "extend" and o.invul <= 0:
		var dx: float = (o.x - x) * facing; var left: float = (startup - mf) * K.TICK
		if dx > mv.ideal and dx < mv.box[0] + o.c.half + 0.55 and absf(o.y - y) < 2.0: vx = facing * minf(10.0, (dx - mv.ideal) / left)
		elif mv.lunge > 0.0 and mf > startup * 0.4 and dx > mv.ideal: vx = facing * mv.lunge
		elif not airborne(): vx *= 0.7
		if airborne() and o.airborne() and dx > -0.4 and dx < 2.0: vy = clampf((o.y - y) * 7.0, -6.0, 7.0)

	var special: String = mv.get("sig", "")
	if special == "laser": _burst(mf)
	if special == "reels": sim.reel_tick(self, mf)
	if mf == startup:
		if not airborne(): vx *= 0.25
		sim.emit("move:active", { f = i, move = mv.id, limb = limb })
		if mv.shot != null:
			sim.fire(self, mv.shot)
			if mv.shot.has("recoil"):
				vx = -facing * mv.shot.recoil; sim.shake(0.45, 0.25)
		match special:
			"wall": sim.raise_wall(self)
			"icefield": sim.add_zone(self, "ice", x + facing * 2.4, 2.1, K.ICE_LIFE); cooldown.icefield = 420
			"clone":
				sim.add_clone(self, "hair", o.x - facing * 1.35, 90); cooldown.clone = 360
			"recall": sim.recall_orbs(self)
		if mv.drop and not airborne(): sim.shake(0.12, 0.15)
	if mf > startup and not airborne(): vx *= 0.8
	if mf == startup + active and contact == "" and mv.box != null:
		sim.emit("whiff", { f = i, move = mv.id, pos = sim.contact_guess(self) })
		for e in p.buffer:
			if e[1] < p.tick - 4: e[2] = true

	if contact == "hit" or contact == "block":
		if mf >= startup and mf <= startup + active + 16:
			if contact == "hit" and mv.id == "uppercut":
				if p.take("up"):
					end_move()
					air_jumps = c.air_jumps; air_dashes = c.air_dashes; air_shots = 1; air_chain = 0
					lift_off(11.2, facing * 1.8)
					play("jump", { fade = 0.04, restart = true })
					return
				# the second route: pay half a bar and appear above the launched body
				if meter >= 0.5 and o.state == "launched" and p.take("teleport"):
					_pursue(); return
			# half a bar cancels a blow that connected
			if not airborne() and mv.id != "throw" and mv.shot == null and meter >= 0.5 and p.peek("dash"):
				p.take("dash"); _cancel(); return
		if mf >= startup + 1 and mf <= startup + active + 16:
			if airborne() and contact == "hit" and mf >= startup + 3 and movement(): return
			if mv.box != null and buttons(mv): return

	if mf >= startup + active + recovery:
		neutral()
		if id == "hitman" and ammo <= 0 and state == "idle": start_reload()

func _cancel() -> void:
	meter -= 0.5
	end_move()
	flash(BLUE, 1.0)
	sig("cancel", "flash")
	sim.impact(60)
	if id == "raiken":
		var dir := facing
		face()
		go("dash"); t = 0; vx = dir * c.dash * 0.9
		play("run", { fade = 0.02, loop = true })
		sim.emit("dash", { f = i, pos = pos(), dir = Vector3(dir, 0, 0) })
		sig("cancel", "dash")
	else:
		neutral()

func _pursue() -> void:
	var o := opp()
	meter -= 0.5
	end_move()
	var from := pos()
	var to := Vector3(clampf(o.x - facing * 0.75, -K.STAGE_X + 0.4, K.STAGE_X - 0.4), o.y + 0.7, 0.0)
	sim.emit("teleport:mark", { f = i, from = from, to = to, dur = 0.0 })
	x = to.x; px = x; y = to.y; py = y; vx = 0.0; vy = 4.0
	air_jumps = 0; air_dashes = c.air_dashes; air_shots = 1; air_chain = 0
	face(); go("air"); flash(BLUE, 1.0)
	play("airdash", { fade = 0.02, restart = true })
	sim.emit("teleport", { f = i, from = from, to = to })
	sig("cancel", "pursuit")

## The aimed burst: a laser line for 40 frames, then three rounds down it.
func _burst(frame: int) -> void:
	var from := pos(1.3, 0.7); var to := from + Vector3(facing * 14.0, 0, 0)
	if frame == 2: sig("laser", "aim", { from = from, to = to, dur = 40 * K.TICK })
	if frame == 42 or frame == 47 or frame == 52:
		if ammo > 0:
			ammo -= 1
			sig("laser", "fire", { from = from, to = to })
			sim.fire(self, c.shot, { damage = 36.0, hitstun = 24, push = 3.5, burst = true })
	if frame == 56: sig("laser", "end")

# ---- physics --------------------------------------------------------------------------------------

func integrate() -> void:
	var was_air := airborne()
	if state == "cine" or state == "thrown": return
	x += vx * K.TICK
	if was_air:
		var g: float = K.GRAVITY
		if state == "launched": g = K.GRAVITY * 1.4 if spiked else 19.0 + minf(10.0, juggle * 0.9)
		elif state == "attack" and contact != "": g = 16.0          # air stall on contact
		y += vy * K.TICK - g * K.TICK * K.TICK * 0.5
		vy -= g * K.TICK
	# stage walls, with one bounce per combo for a hard-flying victim
	var lim: float = K.STAGE_X - c.half
	if absf(x) > lim:
		var side := signf(x)
		x = side * lim
		if (state == "launched" or state == "hitstun") and vx * side > 3.5 and not wall_used:
			wall_used = true
			sim.emit("wallbounce", { f = i, pos = pos(1.0), dir = Vector3(-side, 0, 0), speed = absf(vx) })
			sim.shake(0.6, 0.3); sim.impact(70)
			vx = -side * 2.6; vy = 7.0; y = maxf(y, 0.05); stun = 34
			go("launched"); play("wallSplat", { fade = 0.03, restart = true })
		else: vx = 0.0
	if y <= 0.0 and vy <= 0.0 and was_air: touch_ground()
	if y < 0.0: y = 0.0

func touch_ground() -> void:
	var speed := -vy
	y = 0.0; vy = 0.0
	if state == "launched" or (state == "hitstun" and speed > 3.0) or state == "ko":
		if spiked and not bounce_used and state != "ko":
			bounce_used = true; spiked = false
			sim.emit("groundbounce", { f = i, pos = pos(), speed = speed })
			sim.shake(0.75, 0.35); sim.impact(80)
			vy = 8.2; y = 0.01; vx *= 0.4; stun = 36
			play("launch", { fade = 0.04, restart = true })
			return
		spiked = false
		sim.emit("knockdown", { f = i, pos = pos(), speed = speed })
		sim.shake(clampf(speed / 30.0, 0.15, 0.6), 0.25)
		if absf(vx) > 3.0:
			sliding = true; sim.emit("slide", { f = i, pos = pos(), dir = Vector3(signf(vx), 0, 0), speed = absf(vx) })
		sim.combo_end(self)
		if state != "ko": go("knockdown")
		play("knockdown", { fade = 0.05, restart = true })
		return
	vx *= 0.35
	air_jumps = c.air_jumps; air_dashes = c.air_dashes; air_shots = 1; air_chain = 0
	sim.emit("land", { f = i, pos = pos(), speed = speed })
	if state == "air" or state == "airdash" or state == "attack":
		end_move(); go("land")
		play("land", { fade = 0.04, restart = true })
		face()

## Body used for being hit: [x0, x1, y0, y1].
func hurtbox() -> Array[float]:
	var h: float = c.half; var y0 := y; var y1: float = y + c.height
	if crouching and not airborne() and state in ["crouch", "block", "blockstun", "attack"]: y1 = y + c.height * 0.62
	elif airborne():
		y0 = y - 0.15; y1 = y + c.height * 0.85
	return [x - h, x + h, y0, y1]
