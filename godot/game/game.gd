extends GameModule
## ASHFALL game module: match flow, the fixed 60 Hz loop, and the glue between simulation, computer player, camera and fighter views.
## The fighter data is in roster.gd, the rules in sim.gd and fighter.gd.

const K := preload("consts.gd")
const R := preload("roster.gd")
const Sim := preload("sim.gd")
const Pad := preload("pad.gd")
const AI := preload("ai.gd")
const Director := preload("camera.gd")
const Inputs := preload("input.gd")

# Two beats of the 160 BPM score per call. Use the same clock as the intro
# so pausing or resetting never leaves a detached countdown running.
const COUNT_BEAT := 0.75
const INTRO := 3.4; const KO_POSE := 2.7; const KO_END := 5.4; const RESULT_DEMO := 6.0
const REMATCH_AFTER := 0.7          # a deciding KO offers the rematch at once; presses before this are still part of the fight
const MODES := {
	cpu = { ai = [false, true], damage = 0.85, meter = 1.0, comeback = 0.0 },
	versus = { ai = [false, false], damage = 0.85, meter = 1.0, comeback = 0.0 },
	demo = { ai = [true, true], damage = 0.68, meter = 1.3, comeback = 0.6 },
	training = { ai = [false, false], damage = 0.85, meter = 1.0, comeback = 0.0 }
}

var state := {}
var projectiles: Array[Dictionary]
var beams: Array[Dictionary]
var moves: Array = [[], []]
var controls: Array = []
var cam_preset: Variant = null
var sim: Sim
var input := Inputs.new()
var director: Director
var ai: Array = []
var hitstop: float:
	get: return sim.hitstop
var stats: Dictionary:
	get: return sim.counts

var _ai_pads := [Pad.new(), Pad.new()]
var _ai_on := [true, true]
var _acc := K.TICK * 0.5
var _esc_at := -100000
var _difficulty := 1
var _flow := { step = "none", t = 0.0 }
var _ticks := 0
var _push := { p = 0.5, flip = false, pos = Vector3.ZERO, t = 0, dur = 95 }

func setup() -> void:
	sim = Sim.new(0x5eed, Core.fighter_ids)
	sim.sink = _on_sim
	for i in 2: ai.append(AI.new(sim, i, 0x5eed))
	director = Director.new(sim)
	director.cam = Core.camera
	projectiles = sim.projectiles; beams = sim.beams
	controls = Inputs.controls_list()
	var player := func(i: int) -> Dictionary: return { id = "", name = "", title = "", hp = 1000.0, max_hp = 1000.0, recover = 1000.0, meter = 0.0, max_meter = K.MAX_METER, combo = 0, combo_damage = 0.0, wins = 0, state = "idle", move = null, guard = K.GUARD_MAX, tag = null, ammo = -1, escape = true, locked = 0 }
	state = { phase = "title", mode = "demo", round = 1, timer = K.ROUND_TIME, paused = false, players = [player.call(0), player.call(1)], announce = null, clash = null, rematch = false }
	for i in 2: _names(i)

func ready_late() -> void:
	director.cam = Core.camera
	director.subscribe()
	_bind_views()
	if Array(OS.get_cmdline_user_args()).any(func(a: String): return a.begins_with("only=") or a.begins_with("run=") or a.begins_with("script=")):
		state.mode = "demo"; skip_intro({ gap = 4.2 })
	else: title()

func _bind_views() -> void:
	sim.views = Core.mod.fighters.views if Core.mod.has("fighters") else []

func _names(i: int) -> void:
	var f: RefCounted = sim.fighters[i]; var p: Dictionary = state.players[i]
	p.id = f.id; p.name = f.c.name; p.title = f.c.title; p.max_hp = f.max_hp
	moves[i] = R.move_list(f.id)

## Puts fighter `id` on side f (0 or 1). The match has to be started again afterwards.
func select(f: int, id: String) -> void:
	if not R.CHARACTERS.has(id): return
	var ids := Core.fighter_ids.duplicate(); ids[f] = id; Core.fighter_ids = ids
	sim.clear_actions()
	sim.fighters[f].set_id(id)
	sim.fighters[f].reset(2.4 if f else -2.4)
	_names(f)
	if Core.mod.has("fighters") and Core.mod.fighters.has_method("rebuild"): Core.mod.fighters.rebuild(f, id)
	_bind_views()
	for a in ai: a.reset()

# ---- what the simulation says ---------------------------------------------------------------------

func _on_sim(type: String, p: Dictionary) -> void:
	# the rules place a blow from frame data; where a picture of the limb exists, put the sparks on it
	if (type == "hit" or type == "block") and p.get("limb", "body") != "body":
		var v: Variant = sim.view(p.attacker)
		if v: p.pos = sim.contact_point(sim.fighters[p.victim], v.get_point(p.limb))
	Core.events.emit(type, p)
	match type:
		"hit":
			input.rumble(p.victim, 0.3 + p.power * 0.7, p.power, 0.08 + p.power * 0.2)
			input.rumble(p.attacker, p.power * 0.4, p.power * 0.2, 0.06)
		"block":
			input.rumble(p.victim, 0.35, 0.0, 0.08)

# ---- flow -----------------------------------------------------------------------------------------

func _announce(text: String, sub := "", dur := 1.4) -> void: state.announce = { text = text, sub = sub, t = 0.0, dur = dur }

func _apply_mode() -> void:
	var m: Dictionary = MODES[state.mode]
	for i in 2:
		_ai_on[i] = true if state.phase == "title" else m.ai[i]
		ai[i].level = AI.SHOW if state.mode == "demo" or state.phase == "title" else AI.LEVELS[_difficulty]
		ai[i].reset(); _ai_pads[i].clear()
		sim.pads[i] = _ai_pads[i] if _ai_on[i] else input.pads[i]
	var t: Dictionary = MODES.demo if state.phase == "title" else m
	sim.damage_rate = t.damage; sim.meter_rate = t.meter; sim.comeback = t.comeback
	sim.training = state.mode == "training" and state.phase != "title"

func _place(meter: Variant = null) -> void:
	sim.reset()
	director.stop_shot(); director.fresh = true; director.in_cine = false
	if meter != null:
		for f in sim.fighters: f.meter = meter
	for a in ai: a.reset()
	for p in _ai_pads: p.clear()
	for p in input.pads: p.clear()
	state.timer = K.ROUND_TIME; _ticks = 0; state.rematch = false
	_acc = K.TICK * 0.5

func _count_in(n: int) -> void:
	_flow.count = n
	_announce(str(n), "ROUND %d" % state.round, COUNT_BEAT)
	Core.events.emit("round:count", { remaining = n, round = state.round })

func _fight() -> void:
	var counted: bool = _flow.step == "call" and state.mode != "training"
	state.phase = "fight"; _flow = { step = "fight", t = 0.0 }
	for f in sim.fighters:
		if f.state in ["intro", "win", "lose"]: f.neutral()
	_announce("FIGHT", "", 0.9)
	Core.events.emit("round:fight", { round = state.round, countdown = counted })

func _new_round(round: int) -> void:
	var meters := []
	for f in sim.fighters: meters.append((1.5 if state.mode == "demo" else 0.0) if round == 1 else f.meter)
	state.round = round; state.phase = "intro"; _flow = { step = "call", t = 0.0 }
	_apply_mode()
	_place()
	for i in 2:
		sim.fighters[i].meter = meters[i]; sim.fighters[i].go("intro")
	Core.events.emit("round:start", { round = round, countdown = true })
	_count_in(3)

func _intro() -> void:
	state.phase = "intro"; _flow = { step = "intro", t = 0.0 }
	state.round = 1
	_apply_mode()
	_place(0.0)
	for f in sim.fighters:
		f.go("intro"); f.play("intro", { fade = 0.0, restart = true })
	Core.events.emit("match:intro", {})
	director.intro()
	var a: Dictionary = sim.fighters[0].c; var b: Dictionary = sim.fighters[1].c
	_announce("%s  VS  %s" % [a.name, b.name], "%s  —  %s" % [a.title, b.title], INTRO - 0.3)

func _match_over() -> bool: return sim.fighters[0].wins >= 2 or sim.fighters[1].wins >= 2 or state.round >= 5

func _knock_out(time_up: bool) -> void:
	var a: RefCounted = sim.fighters[0]; var b: RefCounted = sim.fighters[1]
	var ra: float = a.hp / a.max_hp; var rb: float = b.hp / b.max_hp
	var winner := -1 if is_equal_approx(ra, rb) else (0 if ra > rb else 1)
	var ko := not time_up
	if ko and a.hp <= 0.0 and b.hp <= 0.0: winner = -1
	var perfect: bool = winner >= 0 and sim.fighters[winner].hp >= sim.fighters[winner].max_hp
	var on_title: bool = state.phase == "title"
	_flow = { step = "ko", t = 0.0, winner = winner, perfect = perfect, title = on_title, posed = false }
	if not on_title: state.phase = "ko"
	for s in sim.supers:
		if s != null and s.f.hp <= 0.0: s.end(true)
	if ko:
		var loser: RefCounted = sim.fighters[1 - winner] if winner >= 0 else a
		for f in sim.fighters:
			if f.hp > 0.0: continue
			if f.state != "launched" and f.state != "knockdown":
				f.end_move(); f.go("launched"); f.y = maxf(f.y, 0.02); f.vx = -f.facing * 6.0; f.vy = 6.0
				f.play("launch", { fade = 0.03, restart = true })
			f.juggle_out = true; f.stun = 999
		director.ko(loser.i)
		sim.slowmo(0.3, 1300); sim.stop(200); sim.shake(1.0, 0.6)
		sim.count("ko", loser.id)
	else: sim.count("timeup", "time")
	if not on_title:
		if winner >= 0:
			sim.fighters[winner].wins += 1; state.players[winner].wins = sim.fighters[winner].wins
		_announce(("DOUBLE K.O." if winner < 0 else "K.O.") if ko else "TIME", "", 2.2)
		state.rematch = _match_over() and state.mode != "demo"
		Core.events.emit("round:end", { winner = winner, perfect = perfect, ko = ko })
	for f in sim.fighters: sim.flush_combo(f)

func _pose_winner() -> void:
	var w: RefCounted = sim.fighters[_flow.winner]
	# turn away from the body, so the victory shot is not taken across it
	var l: RefCounted = w.opp()
	w.end_move(); w.facing = 1.0 if w.x >= l.x else -1.0; w.go("win"); w.vx = 0.0
	w.play("win", { fade = 0.2, restart = true }); w.expression("smirk")
	if l.hp > 0.0:
		l.go("lose"); l.play("lose", { fade = 0.2, restart = true })
	director.win(w.i)
	_announce("%s WINS" % w.c.name, "PERFECT" if _flow.perfect else "", 2.4)

func _update_flow(real_dt: float) -> void:
	_flow.t += real_dt
	var t: float = _flow.t
	if _flow.step == "intro" and t >= INTRO: _new_round(1)
	elif _flow.step == "call":
		var remaining := 3 - floori((t + 0.000001) / COUNT_BEAT)
		if remaining <= 0: _fight()
		elif remaining != _flow.count: _count_in(remaining)
	elif _flow.step == "ko":
		var winner: int = _flow.winner
		if state.rematch and t > REMATCH_AFTER and _wants_rematch():
			rematch(); return
		if not _flow.posed and t >= KO_POSE and sim.cine == null and (winner < 0 or not sim.fighters[winner].airborne()):
			_flow.posed = true
			if winner >= 0 and not _flow.title: _pose_winner()
		# the deciding round goes to the result screen as soon as the winner has struck the pose
		if t >= (KO_POSE + 0.8 if _match_over() and not _flow.title else KO_END):
			if _flow.title:
				_flow = { step = "fight", t = 0.0 }; _place(1.5); sim.reset_stage(); Core.events.emit("match:reset", {})
			elif _match_over():
				var a: int = sim.fighters[0].wins; var b: int = sim.fighters[1].wins
				var w := -1 if a == b else (0 if a > b else 1)
				state.phase = "result"; _flow = { step = "result", t = 0.0, winner = w }
				_announce("DRAW" if w < 0 else "%s WINS THE MATCH" % sim.fighters[w].c.name, "Press J to rematch" if state.rematch else "", 1e9)
				Core.events.emit("match:end", { winner = w })
			else:
				director.stop_shot(); _new_round(state.round + 1)
	elif _flow.step == "result":
		if state.mode == "demo" and t >= RESULT_DEMO: start()
		elif state.rematch and t > REMATCH_AFTER and _wants_rematch(): rematch()

## A fresh press of J (or gamepad X) by a human.
func _wants_rematch() -> bool:
	for i in 2:
		if not _ai_on[i] and "light" in input.pads[i].pending: return true
	return false

func rematch() -> void:
	state.rematch = false
	start()

func _tick() -> void:
	var live: bool = _flow.step == "fight"
	if not live:
		for p in _ai_pads: p.clear()
		# presses outside the fight are dropped, but the rematch check has to see them first
		if _flow.step != "ko" and _flow.step != "result":
			for p in input.pads: p.clear()
	if live:
		for i in 2:
			if _ai_on[i]: ai[i].update()
	sim.step()
	if not live or sim.cine != null: return
	if state.phase == "fight" and state.mode != "training" and sim.freeze_t == 0:
		_ticks += 1
		if _ticks >= 60:
			_ticks = 0; state.timer = maxi(0, state.timer - 1)
	if sim.fighters.any(func(f): return f.hp <= 0.0): _knock_out(false)
	elif state.timer <= 0 and state.phase == "fight": _knock_out(true)

func _toggle_pause(on: bool) -> void:
	state.paused = on
	if not on:
		for p in input.pads: p.clear()

func _sync(real_dt: float) -> void:
	for i in 2:
		var f: RefCounted = sim.fighters[i]; var p: Dictionary = state.players[i]
		p.hp = f.hp; p.recover = f.recover; p.meter = f.meter; p.combo = f.combo; p.combo_damage = f.combo_damage; p.wins = f.wins
		p.state = f.state; p.move = f.move.id if f.move != null else null; p.guard = f.guard; p.tag = f.tag
		p.ammo = f.ammo if f.id == "hitman" else -1; p.escape = not f.escaped; p.locked = f.locked
	if sim.clash != null:
		_push.p = sim.clash.p; _push.flip = sim.fighters[0].x > sim.fighters[1].x; _push.pos = sim.clash.pos; _push.t = sim.clash.t; _push.dur = sim.clash.dur
		state.clash = _push
	else: state.clash = null
	var a: Variant = state.announce
	if a != null:
		a.t += real_dt
		if a.t > a.dur: state.announce = null

func _present(alpha: float, real_dt: float) -> void:
	var frozen: bool = sim.hitstop > 0.0 and not sim.just_stopped
	sim.just_stopped = false
	var disp := [Vector3.ZERO, Vector3.ZERO]
	for i in 2:
		var f: RefCounted = sim.fighters[i]
		var d := Vector3(lerpf(f.px, f.x, alpha), lerpf(f.py, f.y, alpha), 0.0)
		disp[i] = d
		var v: Variant = sim.view(i)
		if not v: continue
		# the sidestep leaves the fight line into the picture
		var z := -0.65 * sin(PI * clampf(float(f.t) / K.SIDESTEP_END, 0.0, 1.0)) if f.state == "sidestep" else 0.0
		if sim.cine != null: z = sim.cine.z[i]
		v.position = d + Vector3(0, 0, z)
		v.facing = f.facing
		v.time_scale = 0.0 if state.paused or frozen or (sim.freeze_t > 0 and sim.freeze_owner != i and sim.cine == null) else 1.0
		v.set_locomotion({ vx = f.vx * f.facing, vy = f.vy, grounded = not f.airborne(), crouch = f.crouching and not f.airborne() and f.state != "attack" })
		var o: RefCounted = f.opp()
		v.look_at_point(null if f.state == "ko" or f.hp <= 0.0 else Vector3(o.x, o.y + o.c.height * 0.86, 0))
		var charging: bool = f.state == "charge" or f.state == "super" or (sim.cine != null and (sim.cine.a == f or sim.cine.dual))
		v.set_aura(1.0 if charging else (0.45 if f.meter >= 3.0 else (0.22 if f.meter >= 2.0 else (0.12 if f.meter >= 1.0 else 0.0))))
	director.title = state.phase == "title"
	if director.cam: director.update(real_dt, disp[0], disp[1], cam_preset, state.paused)

# ---- the public face ------------------------------------------------------------------------------

func set_mode(mode: String) -> void:
	if not MODES.has(mode): return
	state.mode = mode
	if state.phase != "title": _apply_mode()

func set_difficulty(n: int) -> void:
	_difficulty = clampi(n, 0, AI.LEVELS.size() - 1)
	if state.mode != "demo" and state.phase != "title":
		for a in ai: a.level = AI.LEVELS[_difficulty]

## Starts (or restarts) a match in the current mode.
func start() -> void:
	if _flow.step == "intro" and _flow.t < 0.5: return
	state.paused = false
	for f in sim.fighters: f.wins = 0
	sim.clear_actions()
	sim.reset_stage()
	director.stop_shot()
	Core.events.emit("match:reset", {})
	if state.mode == "training":
		state.phase = "fight"; _apply_mode(); _place(K.MAX_METER); _fight()
	else: _intro()

## Back to the title screen with a demo fight behind it.
func title() -> void:
	state.paused = false; state.phase = "title"; state.announce = null; state.round = 1
	_flow = { step = "fight", t = 0.0 }
	_apply_mode()
	for f in sim.fighters: f.wins = 0
	sim.reset_stage()
	_place(1.5)
	Core.events.emit("match:reset", {})

## Jumps straight to the fight (tests). o: { gap, x, meter: float or [a, b] }
func skip_intro(o := {}) -> void:
	state.paused = false; state.phase = "fight"; state.round = 1; _flow = { step = "fight", t = 0.0 }
	for f in sim.fighters: f.wins = 0
	sim.reset_stage()
	director.stop_shot()
	_apply_mode()
	_place()
	sim.reset(o.get("gap", 4.8), o.get("x", 0.0))
	var meter: Variant = o.get("meter", 1.5 if state.mode == "demo" else 0.0)
	for i in 2: sim.fighters[i].meter = meter[i] if meter is Array else meter
	state.announce = null
	Core.events.emit("round:start", { round = 1 })
	Core.events.emit("round:fight", { round = 1 })

func pause(on: Variant = null) -> void:
	# an Escape already handled here must not be undone by a menu reacting to the same key
	if Time.get_ticks_msec() - _esc_at < 60: return
	_toggle_pause(not state.paused if on == null else bool(on))

func _input(event: InputEvent) -> void:
	if not event is InputEventKey: return
	if event.physical_keycode == KEY_ESCAPE:
		if event.pressed and not event.echo and state.phase != "title" and state.phase != "result":
			_esc_at = Time.get_ticks_msec()
			_toggle_pause(not state.paused)
		return
	if state.paused: return
	input.key(event)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: input.release_all()

func update(_dt: float, real_dt: float) -> void:
	if input.poll_gamepads(): _toggle_pause(not state.paused)
	if state.paused:
		Core.time.scale = 0.0; _present(1.0, 0.0)
		return
	Core.time.scale = sim.slow_scale if sim.slow_t > 0.0 else 1.0
	sim.slow_t -= real_dt
	_update_flow(real_dt)
	if sim.hitstop > 0.001 and not sim.just_stopped: sim.hitstop -= real_dt
	if sim.hitstop <= 0.001:
		sim.hitstop = 0.0
		_acc += real_dt * Core.time.scale
		var n := 0
		while _acc >= K.TICK - 1e-6 and n < 5:
			_acc -= K.TICK; n += 1
			_tick()
			if sim.just_stopped: break
		_acc = minf(_acc, K.TICK)
	else: sim.just_stopped = false
	_sync(real_dt)
	_present(clampf(_acc / K.TICK + 0.5, 0.0, 1.0), real_dt)
