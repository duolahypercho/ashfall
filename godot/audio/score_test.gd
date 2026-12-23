extends RefCounted
## Verify the adaptive mix in a real match with real round events.
## python3 tools/lab.py "only=game,audio size=960x540" @audio/score_test.gd
const Score := preload("score.gd")

func _curves(lab: Node) -> void:
	var s := { phase = "fight", mode = "versus", round = 1, timer = 99, paused = false,
		players = [{hp = 1200.0, max_hp = 1200.0}, {hp = 750.0, max_hp = 750.0}] }
	for rate in [30, 60, 120]:
		var curve := Score.new()
		var step: float = 1.0 / rate
		var count := 0
		s.players[1].hp = 750.0
		for i in rate * 7: curve.advance(s, step)
		lab.check(curve.intensity < 1.0 and curve.intensity > 0.7, "full health mix")
		for ratio in [0.68, 0.38, 0.25, 0.12, 0.06]:
			s.players[1].hp = 750.0 * ratio
			for i in rate * 2:
				var before := curve.intensity
				if curve.advance(s, step): count += 1
				lab.check(curve.intensity >= before and curve.intensity - before < 0.09, "gradual rise at %d Hz" % rate)
		lab.check(curve.intensity > 2.95, "finish missing")
		s.paused = true
		var frozen := curve.intensity
		s.players[1].hp = 555.0
		for i in rate: curve.advance(s, step)
		lab.check(curve.intensity == frozen, "paused score changed")
		s.paused = false
		for i in rate * 2: curve.advance(s, step)
		lab.check(curve.intensity < frozen and curve.intensity > 1.2, "healing should release gradually")
		s.players[1].hp = 42.0
		if curve.advance(s, step): count += 1
		lab.check(count == 1, "danger repeated after healing")
		s.phase = "intro"
		for i in rate * 3: curve.advance(s, step)
		lab.check(curve.intensity < 0.005 and not curve.critical, "round not reset")
		s.phase = "fight"

## A 16-bar audition. At full health for two bars, then one fighter loses
## health over ten bars. The last four bars are played at five percent.
## Record with --write-movie and reel=1. The Render audio is the game mix.
func _reel(lab: Node) -> Dictionary:
	var g: Node = Core.mod.game
	var a: Node = Core.mod.audio
	a.set_volume("sfx", 0.0)
	a.set_volume("announcer", 0.0)
	g.set_mode("versus")
	g.skip_intro()
	await lab.step(144)
	a.music.play()
	var fighter: RefCounted = g.sim.fighters[1]
	var levels := []
	for i in 1440:
		fighter.hp = fighter.max_hp * (1.0 - 0.95 * clampf((i - 180.0) / 900.0, 0.0, 1.0))
		await lab.step()
		if i % 90 == 0: levels.append(snappedf(a.score.intensity, 0.001))
	lab.check(levels[0] < 0.5 and levels[-1] > 2.98, "score did not build")
	await lab.step(3)
	return { levels = levels, frames = 1440 }

# Repeated beams, their decaying tails, a new attack and a round reset.
func _loop_reuse(lab: Node, a: Node) -> void:
	var count: int = a.get_child_count()
	var free: int = a._spare_loops.size()
	for i in free:
		a.loop("beam_test%d" % i, "beamLoop0", { gain = 0.01 })
		a.stop_loop("beam_test%d" % i, 0.12)
	a.loop("beam_next", "beamLoop1", { gain = 0.01 })
	lab.check(a.has_loop("beam_next") and a._dying.size() == free - 1, "a fading tail blocked the next beam")
	a.stop_world()
	await lab.step(12)
	lab.check(a.get_child_count() == count and a._spare_loops.size() == free, "reset lost a loop player")
	lab.check(a._dying.is_empty() and not a.has_loop("beam_next"), "beam tail survived a reset")
	lab.check(a.has_loop("wind") and a.has_loop("rumble"), "ambient sound was dropped")

func run(lab: Node) -> Dictionary:
	if lab._opts.has("reel"): return await _reel(lab)
	_curves(lab)
	var g: Node = Core.mod.game
	var a: Node = Core.mod.audio
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://audio/bank/manifest.json"))
	var expected := 0
	for name: String in manifest.sounds:
		var spec: Dictionary = manifest.sounds[name]
		for i in spec.files.size():
			if spec.loop or not spec.files[i].ends_with(".ogg"): continue
			expected += 1
			var sample: AudioStream = a.sounds[name].streams[i]
			var original := AudioStreamOggVorbis.load_from_file("res://audio/bank/" + spec.files[i])
			lab.check(sample is AudioStreamWAV and absf(sample.get_length() - original.get_length()) < 1.0 / sample.mix_rate, "decoded effect " + spec.files[i])
	lab.check(a.prepared_effects == expected, "missing predecoded audio")
	print("Prepared %d / %d compressed combat effects" % [a.prepared_effects, expected])
	g.title()
	await lab.step(5)
	a.trace = []
	g.set_mode("versus"); g.start()
	await lab.step(216)
	g.pause(true)
	await lab.step(65)
	lab.check(g.state.announce.text == "3", "countdown advanced on pause")
	g.pause(false)
	await lab.step(135)
	var cues := []
	var voice := []
	for row in a.trace:
		if row[1].begins_with("vo_"): voice.append(row[1])
		if row[1].begins_with("count") or row[1] in ["fight","taiko"]: cues.append(row[1])
	lab.check(voice == ["vo_three", "vo_two", "vo_one", "vo_fight"], "voice sequence %s" % [voice])
	lab.check(cues == ["count3", "count2", "count1", "fight", "taiko"], "round cues %s" % [cues])
	lab.check(g.state.phase == "fight", "did not enter fight")
	lab.check(a.music.playing and a._sync.stream_count == 14, "missing live music")
	var gains := []
	var fighter: RefCounted = g.sim.fighters[0]
	for ratio in [1.0, 0.56, 0.24, 0.05]:
		fighter.hp = fighter.max_hp * ratio
		await lab.step(150)
		gains.append(snappedf(a.score.intensity, 0.001))
	lab.check(gains[0] < gains[1] and gains[1] < gains[2] and gains[2] < gains[3] and gains[3] > 2.9, "intensity %s" % [gains])
	lab.check(a._gains[a._stems.find("rush")] > 0.80, "no low-health layer")
	for n in [2, 3, 5, 8, 12]:
		Core.events.emit("hit", { attacker = 1, victim = 0, pos = Vector3.ZERO, dir = Vector3.LEFT, power = 0.2, counter = false, move = "jab", kind = "light", combo = n })
		await lab.step(14)
	var rewards := []
	for row in a.trace:
		if row[1] == "danger" or row[1].begins_with("chain"): rewards.append(row[1])
	lab.check(rewards == ["danger", "chain1", "chain2", "chain3", "chain4"], "reward cues %s" % [rewards])
	a.trace.clear()
	Core.events.emit("round:end", { winner = 1, ko = true, perfect = true })
	await lab.step(18)
	lab.check(a.count("vo_ko") == 1, "missing knockout call")
	lab.check(a.trace.any(func(row): return row[1] == "bronze"), "missing gong")
	g.pause(true)
	await lab.step(170)
	lab.check(a.count("vo_perfect") == 0, "victory voice played while paused")
	g.pause(false)
	await lab.step(155)
	lab.check(a.trace.any(func(row): return row[1] == "vo_perfect"), "perfect call missing")
	g.title()
	await lab.step(160)
	lab.check(a.score.intensity < 0.01 and not a.score.critical, "mix didn't settle on the menu")
	a.trace = []
	g.set_mode("training"); g.start()
	await lab.step(20)
	lab.check(g.state.phase == "fight" and a.count("count") == 0 and a.count("vo_") == 0 and a.count("taiko") == 0, "training should start directly")
	a.trace = null
	g.title()
	await lab.step(4)
	await _loop_reuse(lab, a)
	return { cues = cues, voice = voice, intensity = gains, rewards = rewards, cpu_ms = snappedf(a.cpu_ms, 0.001) }
