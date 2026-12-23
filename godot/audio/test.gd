extends RefCounted
## Sound checks in the running game, with numbers since nothing is played out loud.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=audio,game" @audio/test.gd
## Baked file levels are measured by  node audio/tools/levels.mjs.

const Reactions := preload("reactions.gd")

var lab: Node
var audio: Node
var capture: AudioEffectCapture

func run(l: Node) -> Variant:
	lab = l
	audio = Core.mod.audio
	var report := {}
	lab.check(AudioServer.get_driver_name() == "Dummy", "run this with GODOT=audio/tools/godot-muted.sh (driver is %s)" % AudioServer.get_driver_name())
	lab.check(AudioServer.is_bus_mute(0), "a test run must mute Master")
	Engine.max_fps = 60                  # the audio clock is wall time

	report.sounds = audio.sounds.size()
	for name: String in audio.sounds:
		for s: AudioStream in audio.sounds[name].streams: lab.check(s != null and s.get_length() > 0.02, "empty stream in " + name)
	_coverage(report)

	capture = AudioEffectCapture.new(); capture.buffer_length = 4.0
	var mix := AudioServer.get_bus_index(&"Mix")
	AudioServer.add_bus_effect(mix, capture)

	var game: Node = Core.mod.game
	var ids := Core.fighter_ids.duplicate()
	game.title(); await lab.step(20)
	_freeze(true)
	await _every_event(report)
	await _levels(report)
	_freeze(false)
	await _soak(report)
	await _controls(report)
	AudioServer.remove_bus_effect(mix, AudioServer.get_bus_effect_count(mix) - 1)
	Core.fighter_ids = ids
	lab.check(audio.stats.missing.is_empty(), "sounds that were asked for and do not exist: " + str(audio.stats.missing))
	lab.check(audio.stats.loop_rejected == 0, "audio ran out of loop voices during a fight")
	lab.check(audio._spare_loops.size() + audio._loops.size() + audio._dying.size() == audio.LOOP_VOICES, "loop voice leak")
	report.stats = audio.stats
	report.cpu_ms = snappedf(audio.cpu_ms, 0.001)
	lab.check(audio.cpu_ms < 0.3, "audio CPU %.3f ms" % audio.cpu_ms)
	return report

# every event of core/events.gd and every signature phase of the game is handled or has a reason to be silent
func _coverage(report: Dictionary) -> void:
	var doc := FileAccess.get_file_as_string("res://core/events.gd")
	doc = doc.substr(doc.find("## MATCH"), doc.find("var _map") - doc.find("## MATCH"))
	var re := RegEx.create_from_string("([a-z]+(?::[a-z]+)?) *\\{")
	var seen := {}
	for m in re.search_all(doc):
		var n := m.get_string(1)
		if n == "p" or n == "b": continue
		seen[n] = true
		lab.check(Reactions.EVENTS.has(n) or Reactions.SILENT.has(n), "event %s has neither a sound nor a reason" % n)
	report.events_documented = seen.size()
	lab.check(seen.size() > 35, "the event list was not read (%d names)" % seen.size())
	var phases := {}
	var call := RegEx.create_from_string("(?:sig\\(|signature\\([\\w\\.]+, )\"(\\w+)\", \"(\\w+)\"")
	for f in DirAccess.get_files_at("res://game"):
		if not f.ends_with(".gd") or f == "test.gd": continue
		for m in call.search_all(FileAccess.get_file_as_string("res://game/" + f)): phases["%s/%s" % [m.get_string(1), m.get_string(2)]] = true
	# phases built from a variable in sim.gd
	for k in ["burn/start", "burn/end", "icefield/start", "icefield/end", "reels/stop1", "reels/stop2", "reels/stop3"]: phases[k] = true
	for k: String in phases:
		lab.check(Reactions.SIGNATURE.has(k) or Reactions.SIGNATURE_SPECIAL.has(k) or Reactions.SIGNATURE_SILENT.has(k), "signature %s has neither a sound nor a reason" % k)
	report.signature_phases = phases.size()

# holds the rules still, so that only what this test fires is heard
func _freeze(on: bool) -> void: Core.mod.game.sim.hitstop = 1e6 if on else 0.0

func _sounding() -> int: return audio.voices_busy() + audio.loop_keys().filter(func(k): return not audio.AMBIENT.has(k)).size() + audio._pending.size()

func _quiet() -> void:
	Core.events.emit("match:reset", {})
	await lab.step(3)

# fire everything by hand, once for every fighter, and see that something starts
func _every_event(report: Dictionary) -> void:
	var p := Vector3(0.5, 1.2, 0)
	var silent_by_design := ["move:start", "charge:stop", "projectile:end", "super:end", "hitstop", "setting", "match:reset", "beam:end"]
	var fired := 0
	for i in Reactions.BEAM.size():
		var id: String = Reactions.BEAM.keys()[i]
		Core.fighter_ids = [id, "enma" if id != "enma" else "raiken"] as Array[String]
		var shot := { id = 900 + i, f = 0, kind = ["orb", "spear", "boulder", "feather", "tornado", "ice", "staff", "jade", "bullet", "rocket", "coin", "wave"][i % 10], pos = p, alive = true }
		var beam := { id = 800 + i, f = 0, kind = "super", origin = p, phase = "charge", time = 0.0 }
		var events := [
			["match:intro", {}], ["round:start", { round = 1 }], ["round:count", { round = 1, remaining = 3 }], ["round:fight", { round = 1, countdown = true }], ["move:start", { f = 0, move = "heavy", kind = "heavy" }], ["move:active", { f = 0, move = "heavy", limb = "weapon" }],
			["hit", { attacker = 0, victim = 1, pos = p, power = 0.65, kind = "heavy", counter = true }], ["block", { pos = p, power = 0.6 }], ["whiff", { f = 0, move = "jab", pos = p }], ["clash", { pos = p, power = 0.8 }],
			["footstep", { f = 0, pos = p, speed = 6.0 }], ["jump", { f = 0, pos = p }], ["land", { f = 0, pos = p, speed = 12.0 }], ["dash", { f = 0, pos = p }], ["backdash", { f = 0, pos = p }], ["airdash", { f = 0, pos = p }],
			["teleport", { f = 0, from = p, to = -p }], ["teleport:mark", { f = 0, to = p }], ["knockdown", { f = 0, pos = p, speed = 14.0 }], ["groundbounce", { f = 0, pos = p, speed = 20.0 }], ["wallbounce", { f = 0, pos = p, speed = 14.0 }], ["slide", { f = 0, pos = p, speed = 8.0 }],
			["charge:start", { f = 0 }], ["charge:stop", { f = 0 }], ["powerup", { f = 0, pos = p }], ["projectile:spawn", { p = shot }], ["projectile:hit", { p = shot, pos = p, victim = 1, blocked = false }], ["projectile:end", { p = shot }],
			["beam:charge", { b = beam }], ["beam:start", { b = beam }], ["beam:hit", { b = beam, pos = p, victim = 1 }], ["beam:end", { b = beam }],
			["super:start", { f = 0, tier = 1 }], ["super:beat", { f = 0, ult = "tenrai", beat = "charge", pos = p }], ["super:end", { f = 0 }], ["hitstop", { ms = 80.0 }],
			["guardbreak", { attacker = 0, victim = 1, pos = p }], ["ult:fx", { f = 0, ult = "shuen", name = "shot", pos = p, from = p }],
			["world:break", { kind = ["rock", "lantern", "torii", "crystal"][i % 4], pos = p, size = 1.0, dir = p, power = 1.0 }], ["world:land", { kind = ["rock", "lantern", "torii", "crystal"][i % 4], pos = p, size = 0.4, speed = 6.0 }],
			["dual:start", { f = 0, other = 1 }], ["dual:result", { winner = 0, a = 3, b = 1 }], ["stage:break", { pos = p, from = 0, to = 1, dur = 0.8 }], ["stage:enter", { stage = 1 }], ["stage:enter", { stage = 0 }],
			["round:end", { winner = 0, ko = true }], ["match:end", { winner = 0 }], ["ui:move", {}], ["ui:confirm", {}], ["setting", { key = "sfx", value = 1.0 }], ["match:reset", {}]
		]
		for e: Array in events:
			var started: int = audio.stats.started
			var loops: Array = audio.loop_keys()
			var waiting: int = audio._pending.size()
			Core.events.emit(e[0], e[1])
			fired += 1
			var new_loop: bool = audio.loop_keys().any(func(k): return not loops.has(k))
			if i == 0 and not silent_by_design.has(e[0]): lab.check(audio.stats.started > started or audio._pending.size() > waiting or new_loop, "%s made no sound" % e[0])
			# two frames: the same sound again within 20 ms is dropped on purpose
			await lab.step(2)
		for k: String in Reactions.SIGNATURE.keys() + Reactions.SIGNATURE_SPECIAL:
			Core.events.emit("signature", { f = 0, id = k.get_slice("/", 0), phase = k.get_slice("/", 1), pos = p, dur = 1.0, result = "slam" })
			await lab.step(2)
		await _quiet()
		lab.check(_sounding() == 0, "%s: %d still sounding after match:reset (%s)" % [id, _sounding(), audio.loop_keys()])
	report.events_fired = fired

func _listen(seconds: float, script := Callable()) -> Dictionary:
	capture.clear_buffer()
	var peak := 0.0; var sum := 0.0; var n := 0; var over := 0
	for k in roundi(seconds * 60.0):
		if script.is_valid(): script.call(k)
		await lab.step(1)
		var frames := capture.get_buffer(capture.get_frames_available())
		for v: Vector2 in frames:
			var a := maxf(absf(v.x), absf(v.y))
			peak = maxf(peak, a); sum += v.x * v.x + v.y * v.y; n += 2
			if a >= 0.999: over += 1
	return { peak_db = snappedf(linear_to_db(maxf(peak, 1e-6)), 0.1), rms_db = snappedf(linear_to_db(maxf(sqrt(sum / maxi(n, 1)), 1e-6)), 0.1), clipped = over, samples = n / 2 }

# the summed mix as it would leave the machine
func _levels(report: Dictionary) -> void:
	await _quiet()
	var p := Vector3(0, 1.2, 0)
	var hit := func(power: float, kind: String) -> Callable: return func(k: int): if k == 2: Core.events.emit("hit", { attacker = 0, victim = 1, pos = p, power = power, kind = kind })
	await lab.step(90)
	report.music_only = await _listen(3.0)
	for row in [["light", 0.2], ["medium", 0.4], ["heavy", 0.65], ["super", 1.0]]:
		await lab.step(60)
		report["hit_" + row[0]] = await _listen(0.6, hit.call(row[1], row[0]))
	await lab.step(60)
	report.block = await _listen(0.6, func(k: int): if k == 2: Core.events.emit("block", { pos = p, power = 0.6 }))
	await lab.step(60)
	report.miss = await _listen(0.6, func(k: int): if k == 2: Core.events.emit("whiff", { f = 0, pos = p }))
	Core.fighter_ids = ["raiken", "enma"] as Array[String]
	report.everything_at_once = await _listen(4.0, func(k: int):
		if k < 90 and k % 3 == 0:
			Core.events.emit("hit", { attacker = k % 2, victim = 1 - k % 2, pos = p, power = 1.0, kind = "super", counter = true })
			Core.events.emit("clash", { pos = p, power = 1.0, hold = false })
			Core.events.emit("groundbounce", { f = 0, pos = p })
		if k == 5 or k == 8:
			Core.events.emit("super:start", { f = k % 2, tier = 2 })
			Core.events.emit("beam:start", { b = { id = 700 + k, f = k % 2, kind = "ultimate", origin = p, phase = "fire" } })
		if k == 100: Core.events.emit("round:end", { ko = true, winner = 0 }))
	for key: String in ["music_only", "hit_light", "hit_medium", "hit_heavy", "hit_super", "block", "miss", "everything_at_once"]:
		var r: Dictionary = report[key]
		lab.check(r.samples > 10000, key + ": nothing was captured")
		lab.check(r.clipped == 0 and r.peak_db <= -0.9, "%s clips (%.1f dBFS)" % [key, r.peak_db])
	lab.check(report.hit_heavy.peak_db > report.miss.peak_db + 4.0, "a miss is as loud as a heavy hit")
	lab.check(report.hit_super.rms_db > report.hit_light.rms_db, "a super hit is not louder than a jab")
	await _quiet()

# real fights with all ten, then a reset: nothing may be left
func _soak(report: Dictionary) -> void:
	var game: Node = Core.mod.game
	var ids: Array[String] = ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
	var seen := {}
	var listen := func(type: String, _p: Variant): seen[type] = true
	Core.events.on("*", listen)
	var peak := -100.0; var clipped := 0
	for k in 5:
		if not game.has_method("select"): break
		game.set_mode("demo"); game.select(0, ids[k * 2]); game.select(1, ids[k * 2 + 1])
		game.skip_intro({ gap = 3.0, meter = 3.0 })
		var r := await _listen(9.0)
		peak = maxf(peak, r.peak_db); clipped += r.clipped
		await _quiet()
		_freeze(true); await _quiet()
		lab.check(_sounding() == 0, "sound left after a match reset: %d (%s)" % [_sounding(), audio.loop_keys()])
		_freeze(false)
	Core.events.off("*", listen)
	report.soak = { events_seen = seen.size(), peak_db = peak, clipped = clipped, peak_voices = audio.stats.peak, stolen = audio.stats.stolen, rejected = audio.stats.rejected }
	lab.check(clipped == 0, "the fights clipped")
	game.title(); await lab.step(2)
	game.pause(true)
	Core.events.emit("match:reset", {})
	await lab.step(30)
	lab.check(_sounding() == 0, "%d still sounding after the last reset (%s)" % [_sounding(), audio.loop_keys()])
	game.pause(false)

func _controls(report: Dictionary) -> void:
	var game: Node = Core.mod.game
	game.set_mode("demo"); game.skip_intro({ gap = 4.0 })
	Core.events.emit("slowmo", { scale = 0.3, ms = 900.0 })
	game.sim.slow_scale = 0.3; game.sim.slow_t = 0.9
	await lab.step(10)
	var slow_hz: float = audio._cutoff(&"World").cutoff_hz
	await lab.step(80)
	var full_hz: float = audio._cutoff(&"World").cutoff_hz
	game.pause(true); await lab.step(20)
	var world := db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"World")))
	var music_hz: float = audio._cutoff(&"Music").cutoff_hz
	game.pause(false); await lab.step(20)
	Core.events.emit("setting", { key = "announcer", value = 0.35 })
	Core.events.emit("setting", { key = "music", value = 0.5 }); Core.events.emit("setting", { key = "sfx", value = 0.25 }); Core.events.emit("setting", { key = "volume", value = 0.5 })
	await lab.step(20)
	var bus := func(n: StringName) -> float: return snappedf(db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(n))), 0.001)
	var set_to := { announcer = bus.call(&"Announcer"), music = bus.call(&"Music"), sfx = bus.call(&"SFX"), mix = bus.call(&"Mix") }
	audio.mute(true); await lab.step(3)
	var muted: float = bus.call(&"Mix")
	audio.mute(false)
	for k in ["music", "sfx", "announcer"]: Core.events.emit("setting", { key = k, value = 1.0 })
	Core.events.emit("setting", { key = "volume", value = 0.9 })
	report.controls = { slow_hz = roundi(slow_hz), full_hz = roundi(full_hz), paused_world = snappedf(world, 0.01), paused_music_hz = roundi(music_hz), set_to = set_to, muted = muted }
	lab.check(slow_hz < 5000.0 and full_hz > 15000.0, "slow motion filter %d / %d" % [slow_hz, full_hz])
	lab.check(world < 0.05 and music_hz < 700.0, "pause does not quiet the world")
	lab.check(absf(set_to.announcer - 0.35) < 0.01, "announcer level")
	lab.check(absf(set_to.sfx - 0.25) < 0.01 and set_to.music < 0.4 and absf(set_to.mix - 0.5) < 0.01 and muted < 0.001, "volume settings")
	await _quiet()
