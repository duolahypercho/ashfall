extends RefCounted
## The computer opponent. It plays through a Pad like a person does, sees the opponent a reaction time late, runs combo routes
## off real contact, follows its fighter's plan and punishes what the other one leaves open.

const K := preload("consts.gd")
const R := preload("roster.gd")
const Rng := preload("rng.gd")

const LEVELS := [
	{ name = "easy", delay = 26, block = 0.22, combo = 0.3, aggr = 0.4, anti_air = 0.15, punish = 0.2, think = 24 },
	{ name = "normal", delay = 19, block = 0.45, combo = 0.65, aggr = 0.55, anti_air = 0.4, punish = 0.45, think = 17 },
	{ name = "hard", delay = 14, block = 0.7, combo = 0.9, aggr = 0.68, anti_air = 0.65, punish = 0.75, think = 12 },
	{ name = "brutal", delay = 10, block = 0.85, combo = 0.97, aggr = 0.78, anti_air = 0.85, punish = 0.9, think = 8 }
]
# attract mode: a lot of offence and just enough defence
const SHOW := { name = "show", delay = 16, block = 0.34, combo = 0.98, aggr = 0.85, anti_air = 0.55, punish = 0.75, think = 10 }

# route steps: button[:direction]. "up" jumps, "pursue" is the paid air follow-up.
const FAST := [[3, "light light medium heavy projectile"], [5, "light light medium heavy:down up light light medium heavy"], [3, "medium heavy:down up light medium heavy"], [2, "light light medium heavy super"],
	[2, "light light heavy:down up light light heavy"], [1, "medium:down projectile"], [1, "medium:fwd"], [1, "light medium heavy:down pursue light medium heavy"], [2, "light light medium ultimate"]]
const HEAVY := [[3, "light medium heavy"], [4, "light medium heavy:down up light medium heavy"], [3, "heavy projectile"], [2, "light light medium heavy super"], [2, "medium heavy:down up medium heavy"],
	[2, "medium:down"], [2, "medium:fwd"], [1, "light medium heavy:down pursue medium heavy"], [2, "light medium heavy ultimate"]]
const HEAVY_STYLE := ["enma", "gozan", "hisame", "jackpot"]
const AIR_ROUTE := "light medium heavy"
const ULT := preload("ultdata.gd")
const ANSWER := { easy = 0.15, normal = 0.4, hard = 0.7, brutal = 0.95, show = 0.7 }          # how often a double ultimate is taken up

var sim: RefCounted
var i := 0
var level: Dictionary = SHOW
var rng: Rng
var hist: Array = []
var route: Variant = null
var intent := "approach"
var intent_t := 0
var guard_t := 0
var guard_low := false
var seen := -999
var seen_shot := -1
var seen_beam: Variant = null
var seen_clone := -999
var fooled := 0.0
var quiet := 0
var mood := "rush"
var mood_t := 0
var meter_t := 0
var sig_t := 0
var plan: Variant = null
var wake := 1.0
var guard_ult := false
var step_ult := false
var answer_at := -1

func _init(s: RefCounted, index: int, seed_value := 0) -> void:
	sim = s; i = index; rng = Rng.new(seed_value * 7919 + 101 * (index + 1))
	for k in 64: hist.append({ state = "idle", x = 0.0, y = 0.0, move = "", mf = 0, id = -999, startup = 0, recovery = 0, active = 0, height = "mid" })
	reset()

func reset() -> void:
	route = null; intent = "approach"; intent_t = 0; guard_t = 0; guard_low = false
	seen = -999; seen_shot = -1; seen_beam = null; quiet = 0; mood = "rush"; mood_t = 0; meter_t = 0; sig_t = 0; plan = null; fooled = 0.0
	for h in hist: h.state = "idle"

func me() -> RefCounted: return sim.fighters[i]
func chance(p: float) -> bool: return rng.next() < p

func observe() -> Dictionary:
	var o: RefCounted = me().opp()
	var h: Dictionary = hist[sim.tick % 64]
	var mv: Variant = o.move
	h.state = o.state; h.x = o.x; h.y = o.y; h.mf = o.mf
	if mv != null:
		h.move = mv.id; h.id = sim.tick - o.mf; h.startup = mv.startup; h.recovery = mv.recovery; h.active = mv.active; h.height = mv.get("height", "mid")
	else:
		h.move = ""; h.id = -999; h.startup = 0; h.recovery = 0; h.active = 0; h.height = "mid"
	return hist[(sim.tick - int(level.delay) + 640) % 64]

func _hold(pad: RefCounted, on: Array = []) -> void:
	for a in ["left", "right", "up", "down", "guard", "charge"]:
		if a in on: pad.held[a] = true
		else: pad.held.erase(a)

func _sig(pad: RefCounted, down: bool, back_dir: String) -> void:
	_hold(pad, ["down"] if down else [back_dir])
	pad.press("projectile")
	sig_t = 100
	intent = "wait"; intent_t = 12

func update() -> void:
	var f: RefCounted = me(); var o: RefCounted = f.opp(); var pad: RefCounted = sim.pads[i]; var L := level
	var P: Dictionary = R.PLANS[f.id]
	var past := observe()
	var tx: float = o.x
	# a feather decoy draws the eye, more so for a slow reader
	for c in sim.clones:
		if c.f != i and c.kind == "feather":
			var key: int = sim.tick - c.t
			if key != seen_clone:
				seen_clone = key; fooled = 1.0 if chance(0.75 - L.block * 0.6) else 0.0
			if fooled > 0.0: tx = c.x
	var dx: float = tx - f.x; var dist := absf(dx)
	var fwd := "right" if dx >= 0.0 else "left"; var back := "left" if dx >= 0.0 else "right"
	quiet += 1
	if o.reeling() or f.reeling() or not sim.projectiles.is_empty() or not sim.beams.is_empty() or sim.cine != null: quiet = 0
	if meter_t > 0: meter_t -= 1
	if sig_t > 0: sig_t -= 1
	if sim.cine != null:
		_in_cine(pad, f)
		return
	if o.state == "ko" or f.state == "ko" or f.hp <= 0.0 or o.hp <= 0.0:
		_hold(pad); return

	# ---- forced situations
	if sim.clash != null and sim.supers[i] != null:
		if chance(0.1 + L.aggr * 0.1): pad.press("light")
		return
	if f.state == "thrown":
		_hold(pad)
		if f.opp().thrown != null and f.opp().thrown.t == 4 and chance(L.block * 0.6):
			pad.press("light"); pad.press("medium")
		return
	if f.state == "hitstun" or f.state == "launched":
		_hold(pad); route = null
		# the one escape, once the combo is worth its price
		if not f.escaped and o.combo >= 3 and chance(L.block * 0.05): pad.press("teleport")
		if f.state == "launched" and f.stun == 0 and chance(L.block * 0.06): pad.press("up")
		return
	if f.state == "knockdown" or f.state == "getup":
		route = null
		if f.state == "knockdown" and f.t == 28: wake = rng.next()
		if wake < 0.2: _hold(pad, [back])
		elif wake < 0.3: _hold(pad, [fwd])
		elif wake < 0.3 + L.aggr * 0.25 and f.state == "getup" and f.t == 14:
			_hold(pad, ["down"]); pad.press("heavy")
		elif wake > 0.75: _hold(pad, ["guard"])
		else: _hold(pad)
		return
	if f.state == "guardbreak" or f.state == "reload" or f.state == "stance":
		route = null; _hold(pad); return

	# ---- the ground: things that are coming down or burning under the feet
	if f.can_act() and _hazards(pad, f, L): return

	# ---- running a combo
	if route != null and _run_route(pad, fwd, dist): return

	# ---- defence, on information that is `delay` frames old
	if past.state == "attack" and past.id != seen and not (past.move in ["fireball", "reels", "wall", "icefield", "hairclone", "recall"]) and absf(past.x - f.x) < 2.6 * o.c.reach + (0.8 if past.move == "extend" else 0.0):
		seen = past.id
		var already: bool = guard_t > 0 or f.state == "blockstun"
		if past.move == "throw" and o.moves["throw"].get("command", false):
			if chance(L.block * 0.8):
				pad.press("up"); _hold(pad, [back]); return
		elif f.id == "hisame" and f.can_act() and not f.airborne() and past.startup > 8 and sig_t == 0 and chance(L.punish * 0.22):
			_sig(pad, false, back); return
		elif chance(minf(0.95, L.block * 1.5) if already else L.block):
			guard_t = maxi(16, past.startup + past.active + 14 - int(L.delay))
			var right := chance(0.35 + L.block * 0.6)
			guard_low = right if past.height == "low" else (not right if past.height == "overhead" else chance(0.25))
		elif chance(0.12) and dist < 1.8:
			var r := rng.next()
			if r < 0.4: pad.press("dash")
			elif r < 0.7: pad.press("teleport")
			else: pad.press("sidestep")

	if f.state == "blockstun":
		if guard_t < 4 and chance(L.block): guard_t = 10
		# a blocked string that holds on: cancel out with half a bar
	if guard_t > 0:
		guard_t -= 1
		_hold(pad, ["guard", "down"] if guard_low else ["guard"]); return

	if _shots(pad, f, o, L, fwd): return

	# an incoming super: answer it, get behind it, jump it, or hold on
	var sup: Variant = sim.supers[1 - i]
	if sup != null and seen_beam != sup and sup.t >= int(sup.d.charge) - 20:
		seen_beam = sup
		var r := rng.next()
		if f.meter >= 1.0 and f.c.sup.type == "beam" and sup.beam != null and r < (0.6 if L.name == "show" else L.punish * 0.45):
			_hold(pad); pad.press("super"); return
		if r < 0.6 and f.meter >= 0.5: plan = { t = sim.tick + 22, a = "teleport" }
		elif sup.d.type != "wave":
			guard_t = 90; guard_low = false

	if plan != null and sim.tick >= plan.t:
		pad.press(plan.a); plan = null; intent = "poke"; intent_t = 30
		return
	if sup != null and plan != null:
		_hold(pad); return

	if not f.can_act() and f.state != "charge": return

	# teleported in: strike at once
	if f.state == "teleport":
		if f.t >= K.TELEPORT_AT + 1: _start_route(pad, fwd, dist)
		return

	# ---- in the air
	if f.airborne():
		if dist < 1.9 and absf(o.y - f.y) < 1.5 and chance(0.3):
			route = { s = AIR_ROUTE.split(" "), i = 0, wait = 0, pressed = false, from = null }
			_run_route(pad, fwd, dist)
		elif dist > 3.0 and f.vy < 2.0 and chance(0.015 * L.aggr): pad.press("dash" if chance(0.5) else "projectile")
		return

	# ---- anti-air
	if past.y > 0.45 and dist < 2.1 * f.c.reach and o.y > 0.3 and o.y < 2.4 and not o.reeling() and chance(L.anti_air * 0.22):
		_hold(pad, ["down"]); pad.press("heavy"); route = null
		return
	# ---- punish: recovery, a whiff, a reload, a spinning reel
	var open: bool = (past.state == "attack" and past.mf > past.startup + past.active and o.state == "attack" and o.contact != "hit" and o.mf > o.move.startup) or o.state == "reload" or (o.state == "recoil" and o.stun > 8) or (o.state == "attack" and o.move.id == "reels" and past.move == "reels")
	if open and dist < (3.2 if o.state == "attack" else 6.0) and chance(L.punish * 0.3):
		if dist > 1.6 * f.c.reach:
			pad.press("dash"); _hold(pad, [fwd]); intent = "poke"; intent_t = 25
		else: _start_route(pad, fwd, dist)
		return
	# a counter stance is beaten by a throw, or by waiting
	if o.state == "stance" and past.state == "stance" and dist < 3.0:
		if chance(L.punish * 0.5):
			if dist > 1.0: _hold(pad, [fwd])
			else:
				_hold(pad); pad.press("light"); pad.press("medium")
		else: _hold(pad)
		return

	# ---- meter
	var free: bool = not o.reeling() and o.state != "knockdown" and o.state != "getup" and o.y < 1.0
	var eager: float = 1.0 if L.name == "show" else L.aggr * 0.5
	if f.meter >= 3.0 and free and dist < 6.0 and o.state != "block" and meter_t == 0 and chance(0.03 * eager):
		_hold(pad); pad.press("ultimate"); meter_t = 90; return
	var super_range := 9.0 if f.id != "wukong" else 6.0
	if f.meter >= 1.0 and f.meter < 3.0 and free and dist > 2.0 and dist < super_range and meter_t == 0 and chance((0.03 if o.state == "attack" else 0.0045) * eager * (2.0 if mood == "zone" else 1.0)):
		_hold(pad); pad.press("super"); meter_t = 260; return

	# ---- the fighter's own tools
	if sig_t == 0 and _signature(pad, f, o, dist, back, L): return

	# ---- director: keep the fight moving
	if (L.name == "show" or quiet > 240) and quiet > 75 and chance(0.08):
		quiet = 0
		var r := rng.next()
		if r < 0.3 and f.meter >= 0.5: pad.press("teleport")
		elif r < 0.65:
			pad.press("dash"); _hold(pad, [fwd]); intent = "poke"; intent_t = 40
		elif r < 0.8:
			_hold(pad, [fwd]); pad.press("up"); intent = "jumpin"; intent_t = 40
		else:
			_hold(pad); pad.press("projectile")
		return

	mood_t -= 1
	if mood_t <= 0:
		var r := rng.next()
		mood = "zone" if r < P.zone else ("rush" if r < P.zone + L.aggr * P.aggr * 0.85 else "patient")
		mood_t = int(rng.range_f(240, 560))
	intent_t -= 1
	if intent_t <= 0: _think(dist, o, P)
	_act(pad, fwd, back, dist, o)

## The choices during an ultimate: answer it, guard the entry, step off its line, or mash the lock of a double one.
func _in_cine(pad: RefCounted, f: RefCounted) -> void:
	var c: RefCounted = sim.cine; var L := level
	_hold(pad)
	if c.dual:
		if c.part_name() == "dualLock" and chance(0.1 + L.aggr * 0.1): pad.press("light")
		return
	if c.v != f: return
	if c.i < 0:
		if c.pt == 1:
			# decided once: whether to answer (with 3 bars), and how to defend otherwise
			answer_at = 6 + int(rng.next() * (8 + L.delay)) if f.meter >= K.MAX_METER and chance(ANSWER.get(L.name, 0.5)) else -1
			guard_ult = chance(L.block * 0.65); step_ult = not guard_ult and chance(L.block * 0.2)
		if c.pt == answer_at: pad.press("ultimate")
	if c.i >= 0 or c.pt > ULT.CHARGE - 8:
		if guard_ult: _hold(pad, ["guard"])
		elif step_ult and c.i == 0 and c.pt == 4: pad.press("sidestep")

func _hazards(pad: RefCounted, f: RefCounted, L: Dictionary) -> bool:
	if f.airborne(): return false
	for z in sim.zones:
		if z.f != i and z.kind == "burn" and absf(f.x - z.x) < z.r + 0.3 and chance(L.block * 0.25):
			var out := "right" if f.x >= z.x else "left"
			_hold(pad, [out]); pad.press("dash" if chance(0.5) else "up"); return true
	for e in sim.timers:
		if e.f == i: continue
		if absf(f.x - e.x) < 1.6 and e.t < 30 and chance(L.block * 0.2):
			var out := "right" if f.x >= e.x else "left"
			if absf(f.x) > K.STAGE_X - 2.0: out = "left" if f.x > 0.0 else "right"
			_hold(pad, [out]); pad.press("dash"); intent = "wait"; intent_t = 20
			return true
	return false

## Shots on their way. Returns true when they decided this frame.
func _shots(pad: RefCounted, f: RefCounted, o: RefCounted, L: Dictionary, fwd: String) -> bool:
	var shot: Variant = null
	for p in sim.projectiles:
		if p.alive and p.f != i and p.mode != "hang" and (f.x - p.pos.x) * p.vel.x > 0.0:
			shot = p
			break
	if shot == null:
		# a hanging orb within reach is worth a swat
		for p in sim.projectiles:
			if p.alive and p.f != i and p.mode == "hang" and absf(p.pos.x - f.x) < 1.3 and p.pos.y < 1.8 and f.can_act() and chance(L.punish * 0.15):
				pad.press("light"); return true
		return false
	var eta: float = absf(shot.pos.x - f.x) / maxf(1.0, absf(shot.vel.x))
	# the fans want the guard to go up late
	if f.id == "seiran" and eta * 60.0 < K.RETURN_WINDOW and chance(L.block * 0.5):
		guard_t = 10; guard_low = false; seen_shot = shot.id
		_hold(pad, ["guard"]); return true
	if shot.data.get("wave", false):
		if eta < 0.22 and f.can_act() and shot.id != seen_shot:
			seen_shot = shot.id
			if chance(0.3 + L.block * 0.6):
				_hold(pad, [fwd]); pad.press("up")
			else:
				guard_t = 24; guard_low = true
			return true
		return false
	if shot.id == seen_shot or shot.age <= L.delay * K.TICK * 0.6 or eta >= 0.55: return false
	seen_shot = shot.id
	var r := rng.next()
	var overhead: bool = shot.data.get("guard_height", "mid") == "overhead"
	if r < L.block * 0.5:
		guard_t = int(ceil(eta * 60.0)) + 6; guard_low = false
	elif r < 0.56 and not overhead:
		_hold(pad, [fwd]); pad.press("up"); intent = "jumpin"; intent_t = 40; return true
	elif r < 0.68:
		_hold(pad); pad.press("sidestep"); return true
	elif r < 0.76:
		_hold(pad); pad.press("projectile"); return true
	elif r < 0.84 and f.meter >= 0.5:
		pad.press("teleport"); return true
	return false

func _signature(pad: RefCounted, f: RefCounted, o: RefCounted, dist: float, back: String, L: Dictionary) -> bool:
	if not f.can_act() or f.airborne(): return false
	var q: float = L.punish
	var safe: bool = o.state != "attack" and not o.reeling()
	match f.id:
		"gozan":
			if dist > 3.5 and f.cooldown.wall == 0 and not sim.has_wall(i) and chance(0.008 * q):
				_sig(pad, true, back); return true
			# the grip reaches further than he looks
			if dist > 1.0 and dist < 1.55 and safe and o.state != "knockdown" and o.y < 0.1 and chance(0.02 * q):
				_hold(pad); pad.press("light"); pad.press("medium"); sig_t = 90; return true
		"hisame":
			if dist > 1.8 and dist < 5.0 and f.cooldown.icefield == 0 and chance(0.012 * q):
				_sig(pad, true, back); return true
		"wukong":
			if dist > 1.7 and dist < 3.1 and o.state != "knockdown" and chance(0.05 * q):
				_sig(pad, true, back); return true
			if dist < 3.5 and f.cooldown.clone == 0 and f.last_attack != "" and chance(0.015 * q):
				_sig(pad, false, back); return true
		"lingyu":
			var behind := 0
			for p in sim.projectiles:
				if p.f == i and p.alive and p.mode == "hang" and (p.pos.x - o.x) * (o.x - f.x) > 0.0: behind += 1
			if behind > 0 and chance(0.08 * q):
				_sig(pad, true, back); return true
			if dist > 2.0 and sim.hanging_orbs(i) < 2 and chance(0.025):
				_hold(pad); pad.press("projectile"); sig_t = 30; return true
		"hitman":
			if dist > 3.0 and f.ammo > 0 and safe and chance(0.012 * q):
				_sig(pad, true, back); return true
			if dist > 2.0 and dist < 7.0 and f.ammo >= 2 and chance(0.009 * q):
				_sig(pad, false, back); return true
		"jackpot":
			if dist > 2.8 and f.hp > 180.0 and not sim.reels_pending(i) and (safe or o.state == "knockdown") and chance(0.05 if o.state == "knockdown" else 0.01):
				_sig(pad, true, back); return true
		"kuroha":
			if dist > 2.0 and f.meter >= 1.4 and chance(0.006 * q):
				pad.press("teleport"); sig_t = 120; return true
	return false

func _think(dist: float, o: RefCounted, P: Dictionary) -> void:
	var f: RefCounted = me(); var L := level; var r := rng.next()
	intent_t = int(rng.range_f(L.think, L.think * 3))
	if o.state == "knockdown" or o.state == "getup":
		# wake-up pressure, or take the time to power up
		intent = "charge" if f.meter < 2.0 and r < 0.3 else ("approach" if r < 0.78 else "retreat")
		if intent == "charge": intent_t = 50
		return
	var zone := mood == "zone"
	var want: float = P.range
	var aggr: float = minf(0.92, L.aggr * P.aggr)
	if dist > maxf(4.2, want + 1.4):
		if f.meter < (2.4 if zone else 1.4) and r < (0.28 if zone else 0.12):
			intent = "charge"; intent_t = int(rng.range_f(50, 130))
		elif r < (0.65 if zone else 0.26): intent = "shoot"
		elif r < 0.8: intent = "dashin"
		elif r < 0.9 and f.meter >= 0.5: intent = "teleport"
		else: intent = "jumpin"
	elif dist > 1.8 * f.c.reach:
		# a fighter who wants room backs off to it, one who wants in does not wait
		if want > 3.0 and dist < want - 0.4 and r < 0.45: intent = "retreat"
		elif zone and r < 0.6: intent = "shoot"
		elif r < aggr * 0.45: intent = "dashin"
		elif r < aggr * 0.68: intent = "jumpin"
		elif r < aggr * 0.68 + 0.22: intent = "approach"
		elif r < aggr * 0.68 + 0.34: intent = "poke"
		else: intent = "retreat" if (mood == "patient" or zone) and dist < 3.2 else "dashin"
	else:
		if r < aggr: intent = "attack"
		elif r < aggr + 0.08: intent = "throw"
		elif r < aggr + 0.14: intent = "retreat"
		else: intent = "wait"

func _act(pad: RefCounted, fwd: String, back: String, dist: float, o: RefCounted) -> void:
	var f: RefCounted = me()
	var cornered: bool = absf(f.x) > K.STAGE_X - 1.6 and signf(f.x) == (1.0 if back == "right" else -1.0)
	var reach: float = f.c.reach
	match intent:
		"approach":
			_hold(pad, [fwd])
			if dist < 1.6 * reach: intent_t = 0
		"dashin":
			_hold(pad, [fwd])
			if f.state != "dash" and dist > 2.2 * reach: pad.press("dash")
			if dist < 1.9 * reach:
				if chance(0.75): _start_route(pad, fwd, dist)
				intent_t = 0
		"jumpin":
			_hold(pad, [fwd, "up"])
			if not f.airborne() and f.state != "jumpsquat" and dist < 4.5:
				pad.press("up"); intent = "approach"
		"retreat":
			if cornered:
				_hold(pad, [fwd]); pad.press("teleport" if f.meter >= 0.5 and chance(0.4) else "up"); intent = "jumpin"
			else:
				_hold(pad, [back])
				if intent_t == 8 and chance(0.3): pad.press("dash")
		"charge":
			if dist < 2.8 or f.meter >= 3.0:
				intent_t = 0; _hold(pad)
			else: _hold(pad, ["charge"])
		"shoot":
			_hold(pad)
			if f.shot_cooldown == 0: pad.press("projectile")
			intent = "wait"; intent_t = 20
		"teleport":
			_hold(pad); pad.press("teleport"); intent = "wait"; intent_t = 24
		"poke":
			if dist < 2.1 * reach:
				_start_route(pad, fwd, dist); intent_t = 0
			else: _hold(pad, [fwd])
		"attack":
			if dist > 1.7 * reach: _hold(pad, [fwd])
			else:
				_start_route(pad, fwd, dist); intent_t = 0
		"throw":
			if dist > f.moves["throw"].ideal + 0.15: _hold(pad, [fwd])
			else:
				_hold(pad); pad.press("light"); pad.press("medium"); intent = "wait"; intent_t = 30
		_:
			_hold(pad, ["guard"] if chance(0.5) and o.state == "attack" else [])

func _start_route(pad: RefCounted, fwd: String, dist: float) -> void:
	var f: RefCounted = me()
	if dist > 2.0 * f.c.reach or f.airborne(): return
	var list: Array = HEAVY if f.id in HEAVY_STYLE else FAST
	var picks := []; var total := 0.0
	for e in list:
		var steps: PackedStringArray = e[1].split(" ")
		var cost := 3.0 if steps[-1] == "ultimate" else (1.0 if steps[-1] == "super" else (0.5 if e[1].contains("pursue") else 0.0))
		if f.meter + 0.2 < cost: continue
		# when the bar is full the route that spends it comes first
		var w: float = e[0] * ((3.0 if level.name == "show" else 1.4) if cost >= 1.0 else 1.0)
		total += w; picks.append([w, steps])
	total *= rng.next()
	var pick: PackedStringArray = picks[0][1]
	for p in picks:
		total -= p[0]
		if total <= 0.0:
			pick = p[1]
			break
	route = { s = pick, i = 0, wait = 0, pressed = false, from = null }
	_run_route(pad, fwd, dist)

## Presses the next button of a route when the previous one has connected. Returns true while the route owns the controls.
func _run_route(pad: RefCounted, fwd: String, dist: float) -> bool:
	var f: RefCounted = me(); var o: RefCounted = f.opp(); var r: Dictionary = route
	r.wait += 1
	if r.wait > 55:
		route = null; return false
	var step: String = r.s[r.i]
	var b := step.get_slice(":", 0); var d := step.get_slice(":", 1) if ":" in step else ""
	var dirs: Array = ["down"] if d == "down" else ([fwd] if d == "fwd" else [])
	if r.pressed:
		# keep the direction held until the move actually starts
		var started := false
		if b == "up": started = f.airborne() or f.state == "jumpsquat"
		elif b == "pursue": started = f.state == "air"
		elif b == "super": started = sim.supers[i] != null
		else: started = f.move != null and not is_same(f.move, r.from)
		if started:
			r.i += 1; r.wait = 0; r.pressed = false; r.from = null
			if r.i >= r.s.size():
				route = null; return false
			return true
		_hold(pad, dirs)
		if r.wait > 26:
			route = null; return false
		return true
	_hold(pad, dirs)
	var ready := false
	var prev: String = r.s[r.i - 1].get_slice(":", 0) if r.i > 0 else ""
	if r.i == 0: ready = f.can_act()
	elif prev == "up" or prev == "pursue": ready = f.airborne() and f.state == "air" and dist < 2.1 * f.c.reach and absf(o.y - f.y) < 1.5
	elif f.state == "attack" and f.contact != "" and f.mf > f.move.startup:
		if f.contact == "block":
			# a blocked string: cancel out with half a bar, or stop before swinging into thin air
			if f.meter >= 0.5 and chance(level.punish * (0.35 if f.id == "raiken" else 0.12)) and f.move.shot == null:
				pad.press("dash"); route = null; return true
			if b == "up" or b == "pursue" or b == "super" or b == "ultimate" or chance(0.5):
				route = null; return false
		if f.contact == "wall" or not chance(level.combo):
			route = null; return false
		ready = true
	elif f.state != "attack" and f.state != "super" and r.wait > 3:
		route = null; return false
	if ready:
		r.from = f.move; r.pressed = true; r.wait = 0
		pad.press("teleport" if b == "pursue" else b)
	return true
