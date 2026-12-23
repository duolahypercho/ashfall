extends RefCounted
## Rules, frame data, clash fairness, every signature and its counterplay, determinism, match flow. No window needed:
##   ../godot-engine/Godot.app/Contents/MacOS/Godot --headless --path . -s game/headless.gd -- test

const R := preload("res://game/roster.gd")
const K := preload("res://game/consts.gd")
const Sim := preload("res://game/sim.gd")
const AI := preload("res://game/ai.gd")
const Game := preload("res://game/game.gd")
const U := preload("res://game/ultdata.gd")

const BUTTONS := { "jab": ["light"], "roundhouse": ["medium"], "heavy": ["heavy"], "sweep": ["medium", "down"], "uppercut": ["heavy", "down"], "axekick": ["medium", "fwd"],
	"throw": ["light", "medium"], "airPunch": ["light", "air"], "airKick": ["medium", "air"], "airSpike": ["heavy", "air"] }

var lab
var sim: Sim
var A; var B
var seen: Array = []
var checks := 0
var notes := {}

func check(ok: bool, what: String) -> void:
	checks += 1
	lab.check(ok, what)

func arena(ids: Array = ["raiken", "enma"], gap := 1.15, side := 1, x := 0.0, meter := 3.0, seed_value := 1) -> void:
	if sim: sim.dispose()
	sim = Sim.new(seed_value, ids)
	sim.sink = func(type: String, p: Dictionary): seen.append({ type = type, p = p.duplicate(), tick = sim.tick })
	A = sim.fighters[0]; B = sim.fighters[1]
	sim.reset(gap, x)
	if side < 0:
		var t: float = A.x; A.x = B.x; A.px = B.x; B.x = t; B.px = t; A.face(); B.face()
	A.meter = meter; B.meter = meter
	step(2)
	for p in sim.pads: p.clear()
	seen = []

func step(n := 1) -> void:
	for i in n: sim.step()

func until(fn: Callable, limit := 400) -> bool:
	for i in limit:
		if fn.call(): return true
		step()
	return false

func first(type: String, pred := Callable()) -> Variant:
	for e in seen:
		if e.type == type and (not pred.is_valid() or pred.call(e.p)): return e
	return null

func all(type: String) -> Array: return seen.filter(func(e): return e.type == type)
func sig(id: String, phase: String) -> Variant: return first("signature", func(p): return p.id == id and p.phase == phase)

func press(i: int, actions: Array) -> void:
	for a in actions: sim.pads[i].press(a)
func hold(i: int, a: String, on := true) -> void: sim.pads[i].hold(a, on)

func perform(i: int, id: String) -> void:
	var f = sim.fighters[i]; var spec: Array = BUTTONS[id]
	if "air" in spec:
		f.y = 0.9; f.py = 0.9; f.vy = 3.0; f.go("air")
	if "down" in spec: hold(i, "down")
	if "fwd" in spec: hold(i, f.forward())
	press(i, spec.filter(func(s): return not (s in ["air", "down", "fwd"])))

## down+U (down true) or back+U.
func special(i: int, down: bool) -> void:
	var f = sim.fighters[i]
	var dir: String = "down" if down else f.backward()
	hold(i, dir); press(i, ["projectile"]); step(1); hold(i, dir, false)

func run(l) -> void:
	lab = l
	frame_data()
	guard_rules()
	shots()
	movement_and_corner()
	combos()
	supers()
	ultimates()
	duals()
	normals()
	beam_clash()
	shared_rules()
	signatures()
	determinism()
	match_flow()
	impact_timing()
	if sim: sim.dispose()
	print("checks: %d" % checks)
	print(JSON.stringify(notes))

# ---- frame data: the hit lands exactly `startup` ticks after the move starts, a whiff lasts startup + active + recovery
func frame_data() -> void:
	var n := 0
	for id in R.IDS:
		for i in 2:
			var ids := [id, "raiken"] if i == 0 else ["raiken", id]
			for mid in BUTTONS:
				var mv: Dictionary = R.moves_of(id)[mid]
				arena(ids, 0.95 if mid == "throw" else 1.15, -1 if i else 1)
				perform(i, mid)
				until(func(): return first("hit") != null, 90)
				var s: Variant = first("move:start", func(p): return p.f == i)
				var h: Variant = first("hit"); var act: Variant = first("move:active", func(p): return p.f == i)
				var want: int = mv.startup + (20 if mid == "throw" else 0)
				check(s != null and s.p.move == mid, "%s %s did not start (%s)" % [id, mid, s.p.move if s else "nothing"])
				check(h != null and s != null and h.tick - s.tick == want, "%s %s hit after %s ticks, expected %d" % [id, mid, str(h.tick - s.tick) if h and s else "never", want])
				check(act != null and s != null and act.tick - s.tick == mv.startup, "%s %s move:active late" % [id, mid])
				check(first("hitstop") != null and first("shake") != null, "%s %s no hitstop or shake" % [id, mid])
				n += 1
				if not mv.air:
					arena(ids, 6.0, -1 if i else 1)
					perform(i, mid)
					step()
					var t0: Variant = first("move:start")
					hold(i, "down", false); hold(i, "left", false); hold(i, "right", false)
					until(func(): return first("move:end") != null, 140)
					var e: Variant = first("move:end")
					var total: int = mv.startup + mv.active + mv.recovery
					check(e != null and t0 != null and e.tick - t0.tick == total, "%s %s whiff lasted %s, expected %d" % [id, mid, str(e.tick - t0.tick) if e and t0 else "?", total])
					check(first("whiff") != null, "%s %s no whiff event" % [id, mid])
	notes.frame_cases = n

# ---- guard: mid with either, low crouching, overhead standing, throw never; both directions
func guard_rules() -> void:
	for i in 2:
		for side in [1, -1]:
			for mid in BUTTONS:
				for how in ["stand", "crouch", "button"]:
					var mv: Dictionary = R.moves_of("enma" if i else "raiken")[mid]
					var v := 1 - i
					arena(["raiken", "enma"], 0.95 if mid == "throw" else 1.15, -side if i else side)
					var d = sim.fighters[v]
					hold(v, "guard" if how == "button" else d.backward())
					if how == "crouch": hold(v, "down")
					step(1)
					perform(i, mid)
					until(func(): return first("hit") != null or first("block") != null, 90)
					var low: bool = how == "crouch"
					var expect := "hit" if mv.height == "throw" else (("block" if low else "hit") if mv.height == "low" else (("hit" if low else "block") if mv.height == "overhead" else "block"))
					var got := "hit" if first("hit") != null else ("block" if first("block") != null else "nothing")
					# a high attack may simply miss a croucher, which is also correct
					check(got == expect or (got == "nothing" and low and mv.box[1] > 0.9), "guard %d:%s side %d %s: %s, expected %s" % [i, mid, side, how, got, expect])

# ---- every fighter's shot: hits, is blocked, clashes
func shots() -> void:
	for id in R.IDS:
		var target := "enma"
		arena([id, target], 4.0 if id == "wukong" else (7.0 if id == "lingyu" else 4.5))
		press(0, ["projectile"])
		until(func(): return first("hit") != null, 260)
		if id == "lingyu":
			check(sig("orbs", "hang") != null, "lingyu orb did not hang")
		else:
			check(first("projectile:spawn") != null and first("projectile:hit", func(p): return p.victim == 1) != null, "%s shot did not hit" % id)
			arena([id, target], 4.0 if id == "wukong" else 4.5)
			hold(1, "guard"); press(0, ["projectile"])
			until(func(): return first("projectile:hit") != null, 260)
			check(first("projectile:hit", func(p): return p.blocked) != null and first("block") != null, "%s shot not blocked" % id)
	arena(["raiken", "enma"], 6.0)
	press(0, ["projectile"]); step(8); press(1, ["projectile"])
	until(func(): return first("clash") != null or first("hit") != null, 200)
	check(first("clash") != null and first("hit") == null, "projectiles did not clash")

func movement_and_corner() -> void:
	for correct in [true, false]:
		arena(["raiken", "enma"], 1.6)
		press(0, ["teleport"])
		until(func(): return first("teleport") != null, 40)
		var mark: Variant = first("teleport:mark"); var tp: Variant = first("teleport")
		check(mark != null and tp != null and tp.tick - mark.tick >= K.TELEPORT_AT - 1, "teleport did not show its destination first")
		check(mark != null and tp != null and mark.p.to.distance_to(tp.p.to) < 0.001, "teleport arrived elsewhere than shown")
		check(A.x > B.x, "teleport did not get behind")
		step(4)
		hold(1, "right" if correct else "left")
		press(0, ["light"])
		until(func(): return first("hit") != null or first("block") != null, 60)
		var got := "block" if first("block") != null else ("hit" if first("hit") != null else "nothing")
		check(got == ("hit" if correct else "block"), "cross-up holding %s back: %s" % ["old" if correct else "new", got])
	# near a wall it lands in front
	arena(["raiken", "enma"], 2.0, 1, 10.9)
	press(0, ["teleport"]); step(20)
	check(A.x < B.x, "teleport at the wall should come out in front, a %f b %f" % [A.x, B.x])
	arena(["raiken", "enma"], 1.5)
	hold(0, "right"); hold(0, "up")
	step(6); hold(0, "up", false)
	until(func(): return A.x > B.x + 0.2, 80)
	check(A.x > B.x, "full jump does not cross up")
	arena(["raiken", "enma"], 1.1, 1, 10.9)
	var out := 0; var ax0: float = A.x
	for b in ["light", "light", "medium", "heavy"]:
		press(0, [b])
		for k in 16:
			step()
			for f in sim.fighters:
				if absf(f.x) > 12.001 or f.y < 0.0: out += 1
	step(60)
	check(out == 0, "left the stage in the corner")
	check(A.x < ax0, "attacker not pushed out of the corner")
	check(all("wallbounce").size() == 1, "wall bounces in one corner combo: %d" % all("wallbounce").size())
	# dashes, jumps, buffer, charge, teleport cost
	arena(["raiken", "enma"], 6.0); press(0, ["right"]); step(4); press(0, ["right"]); step(3); check(first("dash") != null, "double tap does not dash")
	arena(["raiken", "enma"], 3.0); press(0, ["left"]); step(4); press(0, ["left"]); step(3); check(first("backdash") != null and A.invul > 0, "backdash has no invulnerability")
	var peaks := []
	for high in [false, true]:
		arena(["raiken", "enma"], 3.0)
		if high: hold(0, "up")
		else: press(0, ["up"])
		var peak := 0.0
		for k in 60:
			step(); peak = maxf(peak, A.y)
		peaks.append(peak)
	check(peaks[1] > peaks[0] * 1.5, "short and high jump")
	arena(["raiken", "enma"], 3.0); hold(0, "up"); step(14); hold(0, "up", false); step(1); press(0, ["up"]); step(2); check(all("jump").size() == 2, "double jump")
	press(0, ["dash"]); step(2); check(first("airdash") != null, "air dash")
	arena(["raiken", "enma"], 6.0); press(0, ["light"]); step(12); press(0, ["medium"]); step(20)
	var names := all("move:start").map(func(e): return e.p.move)
	check(names == ["jab", "roundhouse"], "input buffer: %s" % str(names))
	arena(["raiken", "enma"], 3.0, 1, 0.0, 1.0); press(0, ["teleport"]); step(3); check(absf(A.meter - 0.5) < 0.01, "teleport cost")
	arena(["raiken", "enma"], 3.0, 1, 0.0, 0.0); hold(0, "charge"); step(120); hold(0, "charge", false); step(3)
	check(A.meter > 1.0 and first("charge:start") != null and first("charge:stop") != null and first("powerup") != null, "charge: meter %.2f" % A.meter)

func route(ids: Array, i: int, seq: Array) -> Dictionary:
	arena(ids, 1.15, -1 if i else 1, 0.0, 0.0)
	var f = sim.fighters[i]
	for step_def in seq:
		var b: String = step_def.get_slice(":", 0); var down: bool = step_def.ends_with(":down")
		if b == "up":
			hold(i, "down", false); press(i, ["up"]); until(func(): return f.airborne() and f.state == "air", 40)
			continue
		hold(i, "down", down)
		press(i, [b])
		var n := all("hit").size()
		until(func(): return all("hit").size() > n, 60)
		step(1)
	hold(i, "down", false)
	var list := all("hit").map(func(e): return e.p)
	step(150)
	return { moves = ">".join(list.map(func(p): return p.move)), combo = list[-1].combo if list else 0, scaled = list.map(func(p): return p.damage), bounce = first("groundbounce") != null }

func combos() -> void:
	for i in 2:
		var g1 := route(["raiken", "enma"], i, ["light", "light", "medium", "heavy", "projectile"])
		var g2 := route(["raiken", "enma"], i, ["light", "medium", "heavy:down", "up", "light", "medium", "heavy"])
		notes["route%d" % i] = { ground = g1.moves, air = g2.moves }
		check(g1.combo >= 4, "ground route %d: %s combo %d" % [i, g1.moves, g1.combo])
		check(g2.combo >= 6 and g2.bounce, "air route %d: %s combo %d bounce %s" % [i, g2.moves, g2.combo, g2.bounce])
		check(g2.scaled.size() > 0 and g2.scaled[-1] < R.moves_of("enma" if i else "raiken").airSpike.damage * 0.85, "no damage scaling %d" % i)

func supers() -> void:
	var damage := {}
	for id in R.IDS:
		var target := "raiken" if id != "raiken" else "enma"
		arena([id, target], 4.0, 1, 0.0, 1.2)
		var hp: float = B.hp
		press(0, ["super"])
		until(func(): return first("super:end") != null, 400)
		step(120)
		check(first("super:start") != null and first("super:end") != null, "%s super events" % id)
		damage[id] = roundi(hp - B.hp)
		check(hp - B.hp > 120.0, "%s super dealt only %.0f" % [id, hp - B.hp])
		check(A.meter < 0.6, "%s super meter not spent" % id)
		# the answer: guard it (a wave is blocked crouching)
		arena([id, target], 4.0, 1, 0.0, 1.2)
		hold(1, "guard")
		if R.CHARACTERS[id].sup.type == "wave": hold(1, "down")
		hp = B.hp
		press(0, ["super"])
		until(func(): return first("super:end") != null, 400)
		step(90)
		check(first("block", func(p): return p.kind == "super") != null and hp - B.hp < damage[id] * 0.6, "%s super not blockable (%.0f)" % [id, hp - B.hp])
	notes.super_damage = damage
	# the wave is jumped
	arena(["gozan", "raiken"], 6.0, 1, 0.0, 1.2)
	press(0, ["super"])
	until(func(): return first("projectile:spawn") != null, 200)
	step(6); hold(1, "up"); step(70)
	check(B.hp == B.max_hp, "a jump does not clear the wave (hp %.0f)" % B.hp)

## An ultimate from a given start. Returns the ticks it ran; every tick is checked for stage and overlap.
func play_ultimate(limit := 900) -> int:
	var n := 0
	while sim.cine != null and n < limit:
		step(); n += 1
		for f in sim.fighters:
			if absf(f.x) > 12.001 or f.y < -0.000001 or f.y > 9.0 or not is_finite(f.x + f.y): bad_positions += 1
		var c = sim.cine
		if c != null and not c.dual and c.i > 0 and c.pt > 0 and not c.part().has("hold") and absf(c.z[0] - c.z[1]) <= 0.6 and absf(A.y - B.y) < 1.25 and absf(A.x - B.x) < c.contact - 0.01:
			overlaps += 1
			if overlaps < 4: print("overlap ", A.id, " ", c.part_name(), " ", c.pt, " ", A.x, " ", B.x)
	return n

var bad_positions := 0
var overlaps := 0

func ultimates() -> void:
	var table := {}
	for id in R.IDS:
		var target := "raiken" if id != "raiken" else "enma"
		var dealt := {}
		for ko in [false, true]:
			# every start: mid stage and both corners, both facings, the victim standing or in the air
			for x in [0.0, 10.4, -10.4]:
				for side in [1, -1]:
					for air in [false, true]:
						arena([id, target], 2.4, side, x)
						if ko: B.hp = 200.0
						var hp: float = B.hp
						if air:
							B.y = 1.0; B.py = 1.0; B.vy = 0.0; B.go("air")
						press(0, ["ultimate"])
						step(1)
						var long_cut: bool = sim.cine != null and sim.cine.long
						var ticks := play_ultimate() + 1
						var what := "%s %s x %.0f side %d air %s" % [id, "long" if ko else "short", x, side, air]
						check(sim.cine == null and long_cut == ko, what + ": did not end or wrong cut")
						check(ticks == U.ticks_of(id, ko) + 1 or ticks == U.ticks_of(id, ko), what + ": %d ticks, table %d" % [ticks, U.ticks_of(id, ko)])
						var got: float = hp - B.hp
						if ko: check(B.hp <= 0.0, what + ": did not finish (%.0f left)" % B.hp)
						else: check(got > 250.0, what + ": dealt %.0f" % got)
						if not ko:
							if not dealt.has("short"): dealt.short = got
							check(absf(got - dealt.short) <= dealt.short * 0.02, what + ": damage depends on the start")
						step(120)
						check(A.state in ["idle", "crouch", "walk"] and (B.hp <= 0.0 or B.state in ["idle", "knockdown", "getup", "walk"]), what + ": stuck %s %s" % [A.state, B.state])
			# the beats name the parts in order
			arena([id, target], 2.4)
			if ko: B.hp = 200.0
			press(0, ["ultimate"]); step(1); play_ultimate()
			var beats := all("super:beat").map(func(e): return e.p.beat)
			var want := ["charge"] + U.parts_of(id, ko).map(func(p): return p.n)
			check(beats == want, "%s beats %s, expected %s" % [id, str(beats), str(want)])
		# the same total in both cuts, measured on a victim that survives the long one
		var totals := []
		for long in [false, true]:
			arena([id, target], 2.4)
			B.max_hp = 2000.0; B.hp = 2000.0
			press(0, ["ultimate"]); step(1)
			if long:
				sim.cine.long = true; sim.cine.parts = U.parts_of(id, true)
				sim.cine.weight_all = 0.0
				for p in sim.cine.parts:
					for k in p.get("hits", []).size(): sim.cine.weight_all += sim.cine._weight(p, k)
			play_ultimate()
			totals.append(2000.0 - B.hp)
		check(absf(totals[0] - totals[1]) <= totals[0] * 0.02, "%s short %.0f and long %.0f damage differ" % [id, totals[0], totals[1]])
		table[id] = { short_s = snappedf(U.ticks_of(id, false) / 60.0, 0.01), long_s = snappedf(U.ticks_of(id, true) / 60.0, 0.01), damage = roundi(totals[0]) }
		# the entry: guard it, or step off its line
		arena([id, target], 3.5)
		hold(1, "guard"); var hp2: float = B.hp
		press(0, ["ultimate"]); step(200)
		check(hp2 - B.hp < 80.0 and sim.cine == null, "%s ultimate entry not guardable" % id)
		arena([id, target], 3.5)
		press(0, ["ultimate"])
		until(func(): return sim.cine != null and sim.cine.i == 0 and sim.cine.pt >= 3, 200)
		press(1, ["sidestep"]); step(120)
		check(B.hp == B.max_hp and sim.cine == null, "%s ultimate entry not sidesteppable (%.0f)" % [id, B.hp])
		# cancelled from a combo it cannot be guarded
		arena([id, target], 1.0)
		press(0, ["light"]); until(func(): return B.state == "hitstun", 30)
		hold(1, "guard"); press(0, ["ultimate"]); step(3)
		check(sim.cine != null and sim.cine.guaranteed, "%s ultimate did not cancel from a combo" % id)
		var hp3: float = B.hp
		play_ultimate()
		check(hp3 - B.hp > 200.0, "%s cancelled ultimate was guarded" % id)
	check(bad_positions == 0, "left the stage during ultimates %d times" % bad_positions)
	check(overlaps == 0, "inside each other during ultimates for %d frames" % overlaps)
	notes.ultimates = table

## Both have three bars: presses by pa and pb during the lock.
func dual_case(ids: Array, answer_tick: int, pa: Callable, pb: Callable, x := 0.0, side := 1) -> void:
	arena(ids, 3.0, side, x)
	press(0, ["ultimate"]); step(1)
	step(answer_tick)
	press(1, ["ultimate"]); step(1)
	var k := 0
	while sim.cine != null and k < 900:
		if sim.clash != null:
			if pa.call(k): press(0, ["light"])
			if pb.call(k): press(1, ["light"])
		step(); k += 1
		for f in sim.fighters:
			if absf(f.x) > 12.001 or f.y < -0.000001 or f.y > 9.0: bad_positions += 1
	notes.dual_ticks = k

func duals() -> void:
	var every4 := func(k: int) -> bool: return k % 4 == 0
	var every9 := func(k: int) -> bool: return k % 9 == 0
	# the window to answer is at least 24 ticks
	for tick in [1, 12, 24, U.CHARGE - 3]:
		arena(["raiken", "enma"], 3.0)
		press(0, ["ultimate"]); step(1); step(tick); press(1, ["ultimate"]); step(1)
		check(sim.cine != null and sim.cine.dual, "no double ultimate when answered after %d ticks" % tick)
	arena(["raiken", "enma"], 3.0)
	press(0, ["ultimate"]); step(1); step(U.CHARGE + 2); press(1, ["ultimate"]); step(1)
	check(sim.cine != null and not sim.cine.dual, "answered after the rush began")
	for why in ["meter", "air", "busy"]:
		arena(["raiken", "enma"], 3.0)
		if why == "meter": B.meter = 2.9
		if why == "air":
			B.y = 1.0; B.py = 1.0; B.go("air")
		if why == "busy":
			B.go("recoil"); B.stun = 100
		press(0, ["ultimate"]); step(2); press(1, ["ultimate"]); step(2)
		check(sim.cine != null and not sim.cine.dual, "answered although %s" % why)
	arena(["raiken", "enma"], 3.0)
	press(0, ["ultimate"]); press(1, ["ultimate"]); step(3)
	check(sim.cine != null and sim.cine.dual, "both pressing on the same frame")
	var full := {}
	for case in [["win", every4, every9], ["loss", every9, every4], ["tie", every4, every4]]:
		for ids in [["raiken", "enma"], ["enma", "raiken"], ["hitman", "jackpot"]]:
			for x in [0.0, 11.0, -11.0]:
				dual_case(ids, 10, case[1], case[2], x, -1 if x > 0.0 else 1)
				var what := "dual %s %s x %.0f" % [case[0], str(ids), x]
				check(sim.cine == null and A.state == "idle" and B.state == "idle" and A.y == 0.0 and B.y == 0.0, what + ": did not end clean (%s %s)" % [A.state, B.state])
				check(sim.stage == 1 and first("stage:break") != null and first("stage:enter").p.stage == 1, what + ": no new arena")
				var res: Variant = first("dual:result")
				var expect: int = 0 if case[0] == "win" else (1 if case[0] == "loss" else -1)
				check(res != null and res.p.winner == expect, what + ": winner %s" % str(res.p if res else null))
				var lost := [A.max_hp - A.hp, B.max_hp - B.hp]
				check(lost[0] > 0.0 and lost[1] > 0.0, what + ": no damage")
				if ids == ["raiken", "enma"] and x == 0.0: full[case[0]] = [roundi(lost[0]), roundi(lost[1])]
				var beats := all("super:beat").filter(func(e): return e.p.ult == "dual").map(func(e): return e.p.beat)
				check(beats == U.DUAL.map(func(p): return p[0]), what + ": beats %s" % str(beats))
				check(all("super:start").size() == 2 and all("super:end").size() == 2, what + ": super events")
	check(full.win[1] > full.tie[1] and full.tie[1] > full.win[0], "loser 35%%, tie 22%%, winner 12%%: %s" % str(full))
	notes.dual_damage = full
	# nobody is knocked out by it; the next one leads back; a new match starts in the first arena
	arena(["raiken", "enma"], 3.0)
	A.hp = 20.0; B.hp = 20.0
	press(0, ["ultimate"]); press(1, ["ultimate"]); step(3)
	play_ultimate()
	check(A.hp >= 1.0 and B.hp >= 1.0 and sim.stage == 1, "knocked out by the double ultimate")
	A.meter = 3.0; B.meter = 3.0; A.hp = 500.0; B.hp = 500.0; step(30)
	press(0, ["ultimate"]); press(1, ["ultimate"]); step(3); play_ultimate()
	check(sim.stage == 0, "the second double ultimate does not lead back")
	sim.stage = 1; sim.reset()
	check(sim.stage == 1, "a new round changes the arena")
	seen = []; sim.reset_stage()
	check(sim.stage == 0 and first("stage:enter") != null, "a new match starts in the first arena")
	check(bad_positions == 0, "left the stage during a double ultimate")
	# the computer against itself: it starts, it answers by difficulty, it mashes, and the fight goes on
	var answered := {}
	for level in [0, 3]:
		var n := 0
		for seed_value in range(1, 21):
			var s := Sim.new(seed_value, ["raiken", "enma"])
			var ais := [AI.new(s, 0, seed_value), AI.new(s, 1, seed_value)]
			for a in ais: a.level = AI.LEVELS[level]
			s.reset(4.0)
			s.fighters[0].meter = 3.0; s.fighters[1].meter = 3.0
			for k in 1400:
				# the first one is told to start; the other decides by itself
				if k == 5: s.pads[0].press("ultimate")
				if k != 5 and s.cine == null and k < 5: continue
				ais[0].update(); ais[1].update(); s.step()
				if s.cine != null and s.cine.dual:
					n += 1
					break
			var j := 0
			while s.cine != null and j < 900:
				ais[0].update(); ais[1].update(); s.step(); j += 1
			check(s.cine == null, "AI vs AI double ultimate did not end")
			s.dispose()
		answered[AI.LEVELS[level].name] = n
	check(answered.brutal > answered.easy and answered.brutal >= 14 and answered.easy <= 8, "the computer answers by difficulty: %s" % str(answered))
	notes.ai_answers_of_20 = answered

## Close and far lights go by the gap alone.
func normals() -> void:
	for id in R.IDS:
		for case in [[1.15, "jabC"], [maxf(1.6, R.CLOSE_GAPS.get(id, 0.0) + 0.15), "jab"]]:
			arena([id, "raiken"], case[0])
			press(0, ["light"]); step(2)
			var e: Variant = first("move:start")
			check(e != null and e.p.move == "jab" and e.p.clip == case[1], "%s at %.2f m plays %s" % [id, case[0], e.p.clip if e else "nothing"])
		var list := R.move_list(id)
		check(list.any(func(r): return r.kind == "ultimate" and r.name.begins_with(R.ULT_NAMES[id])), "%s move list" % id)
	# a view without the clips gets the shared one, and nothing breaks
	arena(["raiken", "enma"], 1.15)
	var view := FakeView.new()
	sim.views = [view, view]
	press(0, ["light"]); step(12)
	check("jab" in view.played and not ("jabC" in view.played), "missing jabC must fall back to jab: %s" % str(view.played))
	view.played.clear(); step(30); A.meter = 3.0; press(0, ["ultimate"]); step(1); play_ultimate()
	check("rushDash" in view.played and not view.played.any(func(c): return c.begins_with("ult") and c != "ultCharge" and c != "ultSlam"), "ultimate fallbacks: %s" % str(view.played))
	view.clips["ult2"] = { duration = 1.0, strike = 0.0, loop = false }
	view.played.clear(); step(60); A.meter = 3.0; A.x = -2.0; B.x = 2.0; press(0, ["ultimate"]); step(1); play_ultimate()
	check("ult2" in view.played, "a delivered clip is used")
	sim.views = []

class FakeView:
	var played: Array = []
	var clips := { "jab": {}, "idle": {}, "rushDash": { duration = 0.5, strike = 0.0, loop = true } }
	func play(clip: String, _o := {}) -> void: played.append(clip)
	func set_flash(_a, _b) -> void: pass
	func set_expression(_a) -> void: pass
	func set_damage(_a) -> void: pass
	func set_aura(_a) -> void: pass

## Both fire a beam, then `presses` decides who taps on which clash tick. Returns [winner or -1, a presses, b presses].
func clash_case(ids: Array, side: int, seed_value: int, pa: Callable, pb: Callable) -> Array:
	arena(ids, 5.0, side, 0.0, 1.2, seed_value)
	press(0, ["super"]); press(1, ["super"])
	until(func(): return sim.clash != null, 300)
	var counted := [0, 0]; var k := 0; var ended: Array = []
	while sim.clash != null and k < 400:
		if pa.call(k): press(0, ["light"])
		if pb.call(k): press(1, ["light"])
		counted = [sim.clash.a, sim.clash.b]
		step(); k += 1
		if OS.get_environment("CLASHDEBUG") != "" and (sim.clash == null or k % 20 == 0): print(k, " ", counted, " ", [sim.supers[0] != null, sim.supers[1] != null], " ", A.state, " ", B.state, " ", A.hp, " ", B.hp, " ", sim.counts.keys().filter(func(q): return q.begins_with("clash")))
	ended = [sim.supers[0] != null, sim.supers[1] != null]
	var winner := -1
	if ended[0] and not ended[1]: winner = 0
	if ended[1] and not ended[0]: winner = 1
	return [winner, counted[0], counted[1]]

func beam_clash() -> void:
	var every4 := func(k: int) -> bool: return k % 4 == 0
	var every7 := func(k: int) -> bool: return k % 7 == 0
	var never := func(_k: int) -> bool: return false
	for seed_value in [1, 7, 99, 12345]:
		for side in [1, -1]:
			for ids in [["raiken", "enma"], ["enma", "raiken"], ["raiken", "raiken"]]:
				var tie := clash_case(ids, side, seed_value, every4, every4)
				check(tie[0] == -1 and tie[1] == tie[2] and sim.counts.get("clash/tie", 0) == 1, "mirrored inputs must cancel: %s %s" % [ids, tie])
				var first_wins := clash_case(ids, side, seed_value, every4, every7)
				var second_wins := clash_case(ids, side, seed_value, every7, every4)
				check(first_wins[0] == 0 and second_wins[0] == 1, "the faster side must win: %s %s %s" % [ids, first_wins, second_wins])
				check(first_wins[1] == second_wins[2] and first_wins[2] == second_wins[1], "the score differs by side: %s %s" % [first_wins, second_wins])
	var idle := clash_case(["raiken", "enma"], 1, 3, never, never)
	check(idle[0] == -1, "no inputs must cancel")
	var one := clash_case(["raiken", "enma"], 1, 3, never, func(k): return k == 40)
	check(one[0] == 1, "one press against none wins")
	arena(["raiken", "enma"], 5.0, 1, 0.0, 1.2)
	press(0, ["super"]); press(1, ["super"])
	until(func(): return sim.clash != null, 300); step(2)
	check(sim.clash != null and sim.clash.pos.x > minf(A.x, B.x) and sim.clash.pos.x < maxf(A.x, B.x) and first("clash") != null, "the clash shows its beat at the meeting point")

func shared_rules() -> void:
	# sidestep leaves straight blows and shots behind, arcs and throws catch it
	for case in [["jab", "light", false, false], ["roundhouse", "medium", false, true], ["throw", "", false, true]]:
		arena(["raiken", "enma"], 1.0)
		press(1, ["sidestep"]); step(2)
		if case[0] == "throw": press(0, ["light", "medium"])
		else: press(0, [case[1]])
		step(40)
		check((first("hit") != null) == case[3] or (case[0] == "throw" and first("hitstop") != null), "sidestep against %s" % case[0])
	arena(["raiken", "enma"], 4.0)
	press(0, ["projectile"])
	until(func(): return first("projectile:spawn") != null, 30)
	until(func(): return sim.projectiles.size() > 0 and absf(sim.projectiles[0].pos.x - B.x) < 1.6, 60)
	press(1, ["sidestep"]); step(40)
	check(B.hp == B.max_hp and first("signature", func(p): return p.id == "sidestep") != null, "sidestep does not evade a shot")
	arena(["raiken", "enma"], 3.0); press(0, ["down"]); step(3); press(0, ["down"]); step(3); check(A.state == "sidestep", "double down sidesteps")
	# throw escape
	arena(["raiken", "enma"], 0.95)
	press(0, ["light", "medium"])
	until(func(): return B.state == "thrown", 30)
	step(2); press(1, ["light", "medium"]); step(3)
	check(B.state == "recoil" and B.hp == B.max_hp and first("clash") != null, "throw escape")
	# one escape a round, with a price
	for id in ["raiken", "kuroha"]:
		arena(["raiken", id], 1.15, 1, 0.0, 3.0)
		press(0, ["light"]); until(func(): return B.state == "hitstun", 30)
		press(1, ["teleport"]); step(12)
		var cost := 0.5 if id == "kuroha" else 1.0
		check(sig("escape", "substitute" if id == "kuroha" else "burst") != null and absf(B.meter - (3.0 - cost)) < 0.05, "%s escape (meter %.2f)" % [id, B.meter])
		if id == "kuroha": check((B.x - A.x) * A.facing < 0.0 or (A.x - B.x) * signf(B.x - A.x) < 0.0, "kuroha does not land behind")
		step(60); seen = []
		A.x = -0.55; B.x = 0.55; A.face(); B.face(); B.go("idle"); A.go("idle"); A.move = null
		press(0, ["light"]); until(func(): return B.state == "hitstun", 30)
		press(1, ["teleport"]); step(8)
		check(sig("escape", "substitute") == null and sig("escape", "burst") == null, "%s escaped twice in one round" % id)
	arena(["raiken", "kuroha"], 1.15, 1, 0.0, 3.0)
	var behind_before: float = signf(A.x - B.x)
	press(0, ["light"]); until(func(): return B.state == "hitstun", 30)
	press(1, ["teleport"]); step(2)
	check(signf(A.x - B.x) == -behind_before, "the substitution lands behind the attacker")
	arena(["raiken", "kuroha"], 1.15, -1, 11.2, 3.0)
	press(0, ["light"]); until(func(): return B.state == "hitstun", 30)
	var side0: float = signf(B.x - A.x)
	press(1, ["teleport"]); step(2)
	check(signf(B.x - A.x) == -side0 and absf(B.x) <= 12.0 and absf(A.x) <= 12.0, "behind even against the wall: a %.2f b %.2f" % [A.x, B.x])
	# the half-bar cancel of a blocked string
	arena(["raiken", "enma"], 1.15, 1, 0.0, 1.0)
	hold(1, "guard"); step(1); press(0, ["heavy"])
	until(func(): return first("block") != null, 40)
	var meter0: float = A.meter
	press(0, ["dash"]); step(4)
	check(sig("cancel", "flash") != null and sig("cancel", "dash") != null and A.state == "dash" and absf(meter0 - A.meter - 0.5) < 0.02, "raiken's cancel (%s, %.2f)" % [A.state, meter0 - A.meter])
	# its answer: throw or uppercut it
	hold(1, "guard", false)
	until(func(): return B.state != "blockstun", 40)
	A.x = B.x - 0.95; press(1, ["light", "medium"]); step(40)
	check(first("hit", func(p): return p.attacker == 1 and p.kind == "throw") != null or A.state == "thrown", "a throw does not catch the cancel")
	arena(["enma", "raiken"], 1.15, 1, 0.0, 1.0)
	hold(1, "guard"); step(1); press(0, ["light"]); until(func(): return first("block") != null, 40)
	press(0, ["dash"]); step(2)
	check(sig("cancel", "flash") != null and sig("cancel", "dash") == null, "everyone else cancels without the dash")
	# the two follow-ups after the uppercut
	arena(["raiken", "enma"], 1.15, 1, 0.0, 1.0)
	perform(0, "uppercut"); until(func(): return first("hit") != null, 40); hold(0, "down", false)
	press(0, ["teleport"]); step(3)
	check(sig("cancel", "pursuit") != null and A.airborne() and absf(A.meter - 0.5) < 0.2, "air pursuit costs energy (%.2f)" % A.meter)
	press(0, ["heavy"]); until(func(): return all("hit").size() >= 2, 40)
	check(all("hit").size() >= 2, "the pursuit does not connect")
	# the defender never waits longer than 2.5 s outside an ultimate
	arena(["raiken", "enma"], 1.0, 1, 0.0, 0.0)
	var free_at := []
	for k in 600:
		if k % 6 == 0: press(0, ["light"])
		if B.locked == 0: free_at.append(k)
		step()
		B.hp = B.max_hp
	check(sim.max_locked <= K.MAX_LOCK, "locked for %d ticks" % sim.max_locked)
	notes.spam_max_lock = sim.max_locked

func signatures() -> void:
	# enma: the heavy swallows one hit; multi-hit strings break it
	arena(["enma", "raiken"], 1.15)
	press(0, ["heavy"]); step(3); press(1, ["light"]); step(12)
	check(sig("armor", "absorb") != null and A.state == "attack", "armour did not absorb")
	arena(["enma", "raiken"], 1.15)
	press(0, ["heavy"]); step(2); press(1, ["light"]); step(9); press(1, ["light"]); step(16)
	check(A.state == "hitstun" or A.state == "launched", "two hits did not break the armour (%s)" % A.state)
	# enma: burning ground for 2 s
	arena(["enma", "raiken"], 5.0)
	press(0, ["projectile"]); until(func(): return sig("burn", "start") != null, 200)
	check(sig("burn", "start") != null, "no burning ground")
	step(40); B.x = sim.zones[0].x if sim.zones else B.x
	var hp: float = B.hp
	step(60)
	check(B.hp < hp and sig("burn", "tick") != null, "burning ground does not burn")
	B.x = A.x + 7.0; hp = B.hp; step(60)
	check(B.hp == hp and sim.zones.is_empty(), "burn does not end after 2 s or burns at range")
	# gozan: the grip from 1.6 m; jump it
	arena(["gozan", "raiken"], 1.55)
	press(0, ["light", "medium"]); step(45)
	check(sig("slam", "grab") != null and B.hp < B.max_hp, "command throw from 1.55 m")
	arena(["gozan", "raiken"], 1.55)
	press(0, ["light", "medium"]); step(3); hold(1, "up"); step(40)
	check(B.hp == B.max_hp, "a jump does not beat the command throw")
	arena(["gozan", "raiken"], 1.4)
	press(0, ["light", "medium"]); until(func(): return B.state == "thrown", 40); press(1, ["light", "medium"]); step(30)
	check(B.hp < B.max_hp, "the command throw was escaped with J+K")
	# gozan: the wall blocks shots and breaks after two
	arena(["gozan", "raiken"], 6.0)
	special(0, true); step(30)
	check(sig("wall", "raise") != null and sim.walls.size() == 1, "no wall")
	press(1, ["projectile"]); step(70)
	check(sig("wall", "hit") != null and A.hp == A.max_hp, "the wall did not block")
	press(1, ["projectile"]); step(70)
	check(sig("wall", "break") != null and sim.walls.is_empty() and A.hp == A.max_hp, "the wall did not break after two hits")
	arena(["gozan", "raiken"], 3.0)
	special(0, true); step(45); B.x = sim.walls[0].x + 1.0; B.face()
	press(1, ["light"]); step(30); press(1, ["light"]); step(30)
	check(sim.walls.is_empty(), "two blows do not break the wall")
	# kuroha: the teleport leaves a feather clone, which vanishes when hit
	arena(["kuroha", "raiken"], 3.0)
	var from: float = A.x
	press(0, ["teleport"]); step(20)
	check(sig("clone", "spawn") != null and sim.clones.size() == 1 and absf(sim.clones[0].x - from) < 0.01, "no feather clone")
	B.x = from - 1.0; step(1); press(1, ["light"]); step(20)
	check(sig("clone", "pop") != null, "the clone does not vanish when hit")
	# seiran: the tornado lifts; the fans send a shot back inside a fixed window
	arena(["seiran", "raiken"], 4.0)
	press(0, ["projectile"]); until(func(): return first("hit") != null, 120); step(8)
	check(sig("tornado", "lift") != null and B.y > 0.5, "the tornado does not lift (y %.2f)" % B.y)
	for late in [true, false]:
		arena(["raiken", "seiran"], 6.0)
		press(0, ["projectile"])
		until(func(): return sim.projectiles.size() > 0 and absf(sim.projectiles[0].pos.x - B.x) < (1.8 if late else 4.8), 60)
		hold(1, "guard"); step(50)
		check((sig("tornado", "return") != null) == late, "fan return %s" % ("missing in the window" if late else "after the window"))
		if late: check(A.hp < A.max_hp or first("block", func(p): return p.victim == 0) != null, "the returned shot did nothing")
	# hisame: the ice slows dashes and melts after 4 s
	arena(["hisame", "raiken"], 4.0)
	special(0, true); step(30)
	check(sig("icefield", "start") != null and sim.zones.size() == 1, "no ice field")
	B.x = sim.zones[0].x + 0.5
	press(1, ["dash"]); step(2)
	check(absf(B.vx) < B.c.dash * 0.6, "ice does not slow a dash (%.1f)" % B.vx)
	step(250)
	check(sim.zones.is_empty() and sig("icefield", "end") != null, "ice did not melt")
	# hisame: the counter stance; a throw beats it
	arena(["hisame", "raiken"], 1.3)
	special(0, false); step(6); press(1, ["light"]); step(30)
	check(sig("stance", "catch") != null and B.hp < B.max_hp and A.hp == A.max_hp, "the stance did not counter")
	arena(["hisame", "raiken"], 0.95)
	special(0, false); step(6); press(1, ["light", "medium"]); step(40)
	check(A.hp < A.max_hp and sig("stance", "catch") == null, "a throw does not beat the stance")
	# wukong: the staff reaches 3 m
	arena(["wukong", "raiken"], 3.0)
	special(0, true); step(30)
	check(first("hit", func(p): return p.move == "extend") != null and sig("extend", "start") != null, "the staff does not reach 3 m")
	arena(["wukong", "raiken"], 3.8)
	special(0, true); step(30)
	check(first("hit") == null, "the staff reaches too far")
	# wukong: the hair clone repeats the last blow once; it vanishes when hit
	for struck in [false, true]:
		arena(["wukong", "raiken"], 1.2)
		press(0, ["medium"]); step(50); B.x = A.x + 2.6; B.face(); seen = []
		special(0, false); step(14)
		check(sig("clone", "spawn") != null, "no hair clone")
		if struck:
			press(1, ["light"]); step(40)
			check(sig("clone", "pop") != null and sig("clone", "strike") == null, "a struck clone must vanish before it swings")
		else:
			var h: float = B.hp
			step(100)
			check(sig("clone", "strike") != null and sig("clone", "strike").p.move == "roundhouse" and B.hp < h and sim.clones.is_empty() and all("signature").filter(func(e): return e.p.phase == "strike").size() == 1, "the clone does not repeat the move once")
	# lingyu: two orbs hang, return on command, can be hit away
	arena(["lingyu", "raiken"], 7.0)
	press(0, ["projectile"]); step(65); press(0, ["projectile"]); step(65); press(0, ["projectile"]); step(50)
	check(sim.hanging_orbs(0) == 2 and all("projectile:spawn").size() == 2, "at most two orbs (%d)" % all("projectile:spawn").size())
	check(sig("orbs", "hang") != null, "orbs do not hang")
	var ox: float = sim.projectiles[0].pos.x
	B.x = ox - 0.3; step(2)
	check(B.hp == B.max_hp, "a hanging orb must not hurt before it is called")
	B.x = (A.x + ox) / 2.0; B.face(); seen = []
	special(0, true); step(60)
	check(sig("orbs", "return") != null and B.hp < B.max_hp, "recalled orbs do not hit")
	arena(["lingyu", "raiken"], 7.0)
	press(0, ["projectile"]); step(45)
	B.x = sim.projectiles[0].pos.x + 1.0; B.face()
	press(1, ["light"]); step(20)
	check(sig("orbs", "broken") != null and sim.hanging_orbs(0) == 0, "an orb cannot be hit away")
	# hitman: six rounds, then a reload that can be punished
	arena(["hitman", "raiken"], 8.0)
	for k in 6:
		press(0, ["projectile"]); step(55); B.hp = B.max_hp
	step(10)
	check(sig("reload", "start") != null and A.state == "reload", "no reload after six rounds (%d left, %s)" % [A.ammo, A.state])
	B.x = A.x + 1.1; B.face(); var h0: float = A.hp
	press(1, ["light"]); step(20)
	check(A.hp < h0, "the reload cannot be punished")
	step(200)
	check(A.ammo == 6 and sig("reload", "done") != null, "reload never finishes")
	arena(["hitman", "raiken"], 6.0)
	special(0, true); step(70)
	var aim: Variant = sig("laser", "aim"); var shot: Variant = sig("laser", "fire")
	check(aim != null and shot != null and shot.tick - aim.tick >= 30 and A.ammo == 3, "the burst must show its line first")
	arena(["hitman", "raiken"], 4.0)
	var ax: float = A.x
	special(0, false); step(60)
	check(first("projectile:spawn", func(p): return p.p.kind == "rocket") != null and A.x < ax - 0.5 and A.ammo == 4, "bazooka knockback (%.2f)" % (ax - A.x))
	# jackpot: 60 health for three reels, readable before it acts
	var results := {}
	for seed_value in range(1, 40):
		arena(["jackpot", "raiken"], 5.0, 1, 0.0, 0.0, seed_value)
		special(0, true)
		check(is_equal_approx(A.hp, A.max_hp - 60.0), "the reels cost 60 health")
		step(130)
		var res: Variant = sig("reels", "result")
		check(res != null and sig("reels", "stop1").tick < sig("reels", "stop2").tick and sig("reels", "stop2").tick < sig("reels", "stop3").tick and sig("reels", "stop3").tick < res.tick, "reels do not stop one after the other")
		if res == null: continue
		var r: String = res.p.result
		results[r] = results.get(r, 0) + 1
		if r == "coins": check(B.hp < B.max_hp and sig("slam", "coins_mark") != null, "coin rain does nothing")
		if r == "slam": check(sig("slam", "hit") != null and B.hp < B.max_hp and sig("slam", "hit").tick - res.tick >= 30, "desk slam")
		if r == "heal": check(A.hp > A.max_hp - 60.0, "heal")
		if r == "dud": check(B.hp == B.max_hp and sig("reels", "dud") != null, "a dud does something")
	check(results.size() == 4, "not every reel result appears: %s" % str(results))
	notes.reels = results
	# its answers: move out of the marked spot, or hit him while they spin
	for seed_value in range(1, 30):
		arena(["jackpot", "raiken"], 5.0, 1, 0.0, 0.0, seed_value)
		special(0, true); step(56)
		var res: Variant = sig("reels", "result")
		if res != null and res.p.result in ["slam", "coins"]:
			B.x += 2.6; step(100)
			check(B.hp == B.max_hp, "leaving the mark does not avoid %s" % res.p.result)
	arena(["jackpot", "raiken"], 1.15)
	special(0, true); step(5); press(1, ["light"]); step(120)
	check(sig("reels", "result") == null and B.hp == B.max_hp, "an interrupted spin must give nothing")

func play_digest(ids: Array, seed_value: int, ticks: int) -> String:
	var s := Sim.new(seed_value, ids)
	var ais := [AI.new(s, 0, seed_value), AI.new(s, 1, seed_value)]
	for a in ais: a.level = AI.LEVELS[3]
	s.reset(); s.fighters[0].meter = 1.5; s.fighters[1].meter = 1.5
	var out := ""
	for k in ticks:
		ais[0].update(); ais[1].update(); s.step()
		if k % 200 == 0: out += s.digest() + "\n"
		if s.fighters[0].hp <= 0.0 or s.fighters[1].hp <= 0.0: s.reset()
	out += s.digest()
	s.dispose()
	return out

func determinism() -> void:
	for ids in [["raiken", "enma"], ["jackpot", "lingyu"], ["hitman", "wukong"], ["gozan", "kuroha"], ["seiran", "hisame"]]:
		var a := play_digest(ids, 42, 2400)
		check(a == play_digest(ids, 42, 2400), "same seed, different result: %s" % str(ids))
		check(a != play_digest(ids, 43, 2400), "the seed does nothing: %s" % str(ids))

## Drive the real game clock. A button pressed during the hit pause must
## still chain at the same simulation tick with either timing preference.
func impact_timing() -> void:
	var g := Game.new()
	g.setup(); g.ready_late()
	g.select(0, "raiken"); g.select(1, "enma")
	g.set_mode("versus")
	for hz in [30, 60, 120]:
		var dt := 1.0 / float(hz)
		var reference := []
		var pauses := []
		for short in [false, true]:
			g.sim.short_impacts = short
			g.skip_intro({gap = 1.08})
			var victim: RefCounted = g.sim.fighters[1]
			var tick := g.sim.tick
			var frames := 0
			g.input.press(0, "light")
			while victim.hp == victim.max_hp and frames < hz:
				g.update(0.0, dt); frames += 1
			check(g.hitstop > 0.0, "no contact pause at %d Hz" % hz)
			var first_hp: float = victim.hp
			var result := [g.sim.tick - tick, first_hp]
			g.input.press(0, "medium")
			while victim.hp == first_hp and frames < hz:
				g.update(0.0, dt); frames += 1
			check(victim.hp < first_hp, "buffered follow-up lost at %d Hz" % hz)
			result.append(victim.hp)
			pauses.append(frames)
			if short: check(result == reference, "hit timing changed startup or damage at %d Hz" % hz)
			else: reference = result
		check(pauses[1] < pauses[0], "no improvement in contact delay at %d Hz" % hz)
	g.sim.dispose(); g.free()

func match_flow() -> void:
	var g := Game.new()
	g.setup(); g.ready_late()
	var log: Array = []
	var fn := func(type: String, p: Dictionary): log.append([type, p])
	Core.events.on("*", fn)
	var run_for := func(n: int) -> void:
		for i in n: g.update(0.0, 1.0 / 60.0)
	var wait := func(cond: Callable, limit: int) -> bool:
		for i in limit:
			if cond.call(): return true
			g.update(0.0, 1.0 / 60.0)
		return false
	var got := func(type: String) -> Variant:
		for e in log:
			if e[0] == type: return e[1]
		return null
	g.set_mode("versus"); g.skip_intro({ gap = 1.1 })
	for r in 2:
		wait.call(func(): return g.state.phase == "fight", 600)
		run_for.call(2); log.clear()
		var a = g.sim.fighters[0]; var b = g.sim.fighters[1]
		b.hp = 5.0; a.x = -0.55; b.x = 0.55; a.face(); b.face(); g.input.press(0, "light")
		wait.call(func(): return got.call("round:end") != null, 60)
		var e: Variant = got.call("round:end")
		check(e != null and e.winner == 0 and e.ko and e.perfect, "round %d: bad round:end %s" % [r, str(e)])
		check(g.state.phase == "ko" and got.call("slowmo") != null, "no KO phase")
		if r == 0:
			check(not g.state.rematch, "rematch offered after one round")
			wait.call(func(): return g.state.phase != "ko", 900)
	check(g.state.rematch and g.state.players[0].wins == 2, "the rematch must be offered with the deciding K.O.")
	run_for.call(70); log.clear()
	g.input.press(0, "light"); run_for.call(3)
	check(g.state.phase == "intro" and got.call("match:intro") != null and g.state.players[0].wins == 0, "rematch from the K.O. (%s)" % g.state.phase)
	wait.call(func(): return got.call("round:start") != null, 300)
	for n in [3, 2, 1]:
		check(g.state.phase == "intro" and g.state.announce.text == str(n), "count-in %d" % n)
		if n == 2:
			g.pause(true); run_for.call(60)
			check(g.state.announce.text == "2" and g.state.paused, "pause holds the countdown")
			g.pause(false)
		run_for.call(45)
	check(g.state.phase == "fight" and g.state.announce.text == "FIGHT", "fight starts on the fourth beat")
	var counts := log.filter(func(e): return e[0] == "round:count").map(func(e): return e[1].remaining)
	check(counts == [3, 2, 1], "one count-in per match %s" % [counts])
	check(got.call("round:start") != null and got.call("round:fight") != null, "intro to fight")
	run_for.call(5); g.sim.fighters[1].hp = 500.0; g.state.timer = 1; log.clear(); run_for.call(70)
	var e2: Variant = got.call("round:end")
	check(e2 != null and e2.winner == 0 and not e2.ko, "time over")
	g.skip_intro(); g.pause(true); var at: int = g.sim.tick; run_for.call(30)
	check(g.sim.tick == at and Core.time.scale == 0.0, "pause")
	g.pause(false); run_for.call(3); check(g.sim.tick > at, "unpause")
	g.select(0, "jackpot"); g.select(1, "gozan")
	check(Core.fighter_ids[0] == "jackpot" and g.state.players[1].name == "GOZAN" and g.sim.fighters[1].hp == g.sim.fighters[1].max_hp and g.moves[0].size() > 10, "select")
	g.set_mode("versus"); g.skip_intro({ gap = 3.0, meter = 3.0 }); run_for.call(3); log.clear()
	g.input.press(0, "ultimate"); run_for.call(10); g.input.press(1, "ultimate")
	wait.call(func(): return g.state.clash != null, 300)
	check(g.state.clash != null and g.state.clash.dur == 130, "the lock shows on the HUD meter")
	wait.call(func(): return g.sim.cine == null, 900)
	check(g.sim.stage == 1 and got.call("stage:enter") != null, "no stage change in the game")
	log.clear(); g.start(); run_for.call(40)
	check(g.sim.stage == 0 and got.call("stage:enter") != null and got.call("stage:enter").stage == 0, "a new match does not reset the arena")
	g.set_mode("training"); g.start(); run_for.call(30)
	check(g.state.phase == "fight" and g.sim.fighters[0].meter == 3.0, "training")
	g.set_mode("demo"); g.start(); run_for.call(1500)
	check(got.call("hit") != null, "the demo does not fight")
	g.title(); run_for.call(60)
	# physical key codes reach the right pad
	g.set_mode("versus"); g.skip_intro()
	for e in [[KEY_D, 0, "right"], [KEY_J, 0, "light"], [KEY_SHIFT, 0, "dash"], [KEY_KP_5, 1, "super"], [KEY_LEFT, 1, "left"]]:
		var k := InputEventKey.new(); k.physical_keycode = e[0]; k.pressed = true; k.location = KEY_LOCATION_LEFT if e[0] == KEY_SHIFT else KEY_LOCATION_UNSPECIFIED
		g._input(k)
		check(g.input.pads[e[1]].is_down(e[2]), "key %s does not reach player %d %s" % [OS.get_keycode_string(e[0]), e[1] + 1, e[2]])
		k.pressed = false; g._input(k)
		check(not g.input.pads[e[1]].is_down(e[2]), "release of %s" % e[2])
	Core.events.off("*", fn)
	g.sim.dispose(); g.free()
