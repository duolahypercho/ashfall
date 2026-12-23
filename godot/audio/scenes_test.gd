extends RefCounted
## The ultimates, the double ultimate and the breaking map in the running game: which sounds really start, part by part,
## that nothing is doubled, what the summed mix peaks at and what is left afterwards.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "size=640x360" @audio/scenes_test.gd

const Scenes := preload("scenes.gd")
const U := preload("res://game/ultdata.gd")
const K := preload("kit_peak.gd")

var lab: Node
var audio: Node
var game: Node
var meter: RefCounted

func run(l: Node) -> Variant:
	lab = l; audio = Core.mod.audio; game = Core.mod.game
	Engine.max_fps = 60
	Core.view.render_target_update_mode = SubViewport.UPDATE_DISABLED          # sound only: leave the GPU to others
	lab.check(AudioServer.is_bus_mute(0) and AudioServer.get_driver_name() == "Dummy", "not muted")
	meter = K.new(); meter.start()
	var report := { short = {}, long = {} }
	var ids: Array = Scenes.ULT_OF.keys()
	var ids_before := Core.fighter_ids.duplicate()
	for long in [false, true]:
		for id: String in ids:
			report["long" if long else "short"][id] = await _ultimate(id, "enma" if id != "enma" else "raiken", long)
	report.dual = await _dual()
	report.map = await _map()
	report.mix = meter.stop()
	lab.check(report.mix.clipped == 0 and report.mix.peak_db <= -0.9, "the mix clips: %s" % [report.mix])
	Core.events.emit("match:reset", {}); await lab.step(5)
	Core.fighter_ids = ids_before
	lab.check(audio.stats.missing.is_empty(), "missing sounds: %s" % [audio.stats.missing])
	return report

func _setup(a: String, b: String) -> void:
	game.set_mode("training"); game.select(0, a); game.select(1, b)
	game.skip_intro({ gap = 2.4, meter = 3.0 })

# the same sound twice within 30 ms is a doubled trigger (debris is allowed to pile up)
func _doubles(trace: Array) -> Array:
	var last := {}; var out := []
	for t: Array in trace:
		var n: String = t[1]
		if n.begins_with("brk_") or n.begins_with("lnd_"): continue
		if last.has(n) and t[0] - last[n] < 0.03 and not out.has(n): out.append(n)
		last[n] = t[0]
	return out

func _ultimate(a: String, b: String, long: bool) -> Dictionary:
	var ult: String = Scenes.ULT_OF[a]
	_setup(a, b); await lab.step(20)
	if long: game.sim.fighters[1].hp = 40.0
	audio.trace = []
	var parts := {}
	var heard := {}
	game.input.press(0, "ultimate")
	var started := false
	for k in 900:
		var before: int = audio.trace.size()
		await lab.step(1)
		var cine: Variant = game.sim.cine
		if cine != null:
			started = true
			var part: String = cine.part_name()
			parts[part] = parts.get(part, 0) + audio.trace.size() - before
		elif started: break
	await lab.step(30)
	for t: Array in audio.trace: heard[t[1]] = heard.get(t[1], 0) + 1
	lab.check(started, "%s: the ultimate did not start" % a)
	var want: Array = []
	for p: Dictionary in U.parts_of(a, long):
		for row: Array in Scenes.CUES[ult].get(p.n, []): want.append(row[1])
		for row: Array in p.get("fx", []):
			var s: Array = Scenes.FX[ult].get(row[1], [])
			lab.check(not s.is_empty(), "%s: ult:fx %s has no entry" % [ult, row[1]])
			if not s.is_empty() and s[0] != "": want.append(s[0])
	for row: Array in Scenes.CUES[ult].get("charge", []): want.append(row[1])
	for n: String in want: lab.check(heard.has(n), "%s %s: %s never sounded" % [ult, "long" if long else "short", n])
	# hisame's walk past is the one part that is meant to be all but empty
	for part: String in parts:
		if parts[part] == 0 and not (ult == "zettai" and part == "ultEnd"): lab.check(false, "%s %s: nothing sounded in %s" % [ult, "long" if long else "short", part])
	var doubled := _doubles(audio.trace)
	lab.check(doubled.is_empty(), "%s: doubled %s" % [ult, doubled])
	Core.events.emit("match:reset", {}); await lab.step(3)
	var left: int = audio.voices_busy() + audio.loop_keys().filter(func(x): return not audio.AMBIENT.has(x)).size()
	lab.check(game.state.phase != "title" and left <= 3, "%s: %d left after the reset (%s)" % [ult, left, audio.loop_keys()])
	return parts

func _dual() -> Dictionary:
	var out := {}
	for round in 2:
		_setup("raiken", "gozan"); game.sim.stage = round; audio.set_stage_sound(round); await lab.step(20)
		audio.trace = []
		var parts := {}
		game.input.press(0, "ultimate"); await lab.step(8); game.input.press(1, "ultimate")
		var started := false
		for k in 900:
			if game.sim.clash != null and k % 6 == 0: game.input.press(k / 6 % 2, "light")
			var before: int = audio.trace.size()
			await lab.step(1)
			var cine: Variant = game.sim.cine
			if cine != null and cine.dual:
				started = true
				parts[cine.part_name()] = parts.get(cine.part_name(), 0) + audio.trace.size() - before
			elif started: break
		await lab.step(60)
		var heard := {}
		for t: Array in audio.trace: heard[t[1]] = heard.get(t[1], 0) + 1
		lab.check(started, "the double ultimate did not start")
		for n in ["dual_start", "dual_meet", "dual_press", "dual_result", "glass_sky", "fall_wind", "dual_land"]: lab.check(heard.get(n, 0) == 1, "double: %s sounded %d times" % [n, heard.get(n, 0)])
		var doubled := _doubles(audio.trace)
		lab.check(doubled.is_empty(), "double: doubled %s" % [doubled])
		var keys: Array = audio.loop_keys()
		lab.check(keys.has("amb_hollow" if round == 0 else "wind") and not keys.has("wind" if round == 0 else "amb_hollow"), "the arena's sound after the double: %s" % [keys])
		lab.check(not keys.has("fall") and not keys.has("press"), "a loop of the double is left: %s" % [keys])
		out["to stage %d" % (1 - round)] = parts
	game.sim.reset_stage(); await lab.step(60)
	return out

func _map() -> Dictionary:
	_setup("raiken", "enma"); await lab.step(20)
	audio.trace = []
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	var most := 0
	for k in 30:
		var kind: String = ["rock", "block", "pillar", "lantern", "torii", "crystal"][k % 6]
		Core.events.emit("world:break", { kind = kind, pos = Vector3(rng.randf_range(-6, 6), 1, -3), size = rng.randf_range(0.2, 1.6), dir = Vector3.RIGHT, power = 1.0 })
		for j in 3: Core.events.emit("world:land", { kind = kind, pos = Vector3(rng.randf_range(-6, 6), 0, -3), size = 0.3, speed = rng.randf_range(2, 10) })
		most = maxi(most, audio.count("brk_") + audio.count("lnd_"))
		if k % 3 == 2: await lab.step(1)
	await lab.step(90)
	var n: int = audio.trace.filter(func(t): return t[1].begins_with("brk_") or t[1].begins_with("lnd_")).size()
	lab.check(most <= 9 and n >= 3 and n <= 40, "debris: %d sounds, %d at once" % [n, most])
	# a real blow on the ruins, so that the arena's own events are heard
	audio.trace = []
	if Core.mod.arena.has_method("damage"):
		for x in [-8.0, 8.0, -12.0, 12.0]: Core.mod.arena.damage(Vector3(x, 1.0, -3.0), 8.0, 1.0, Vector3(signf(x), 0, -0.5))
		await lab.step(150)
	var real: int = audio.trace.filter(func(t): return t[1].begins_with("brk_") or t[1].begins_with("lnd_")).size()
	lab.check(real > 0, "the arena's ruins made no sound")
	return { from_120_events = n, at_once = most, from_the_arena = real }
