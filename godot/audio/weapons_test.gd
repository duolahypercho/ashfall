extends RefCounted
## Every fighter's normals in the running rules: which weapon sounds start, close and far, and that nothing is doubled.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=audio,game size=640x360" @audio/weapons_test.gd

## what must be heard from each fighter somewhere among the normals
const WANT := { raiken = ["vajra"], enma = ["club"], gozan = ["maul", "stone"], kuroha = ["blade"], seiran = ["fan"], hisame = ["shaft", "naginata"], wukong = ["staff"], lingyu = ["jian"], hitman = ["knife", "butt", "pistol"], jackpot = ["keyboard", "chair"] }

func run(lab: Node) -> Variant:
	var audio: Node = Core.mod.audio; var game: Node = Core.mod.game
	Engine.max_fps = 60
	var report := {}
	var ids := Core.fighter_ids.duplicate()
	for id: String in WANT:
		audio.trace = []
		for gap in [1.1, 1.9]:
			for move in [["light"], ["medium"], ["heavy"], ["down", "medium"], ["down", "heavy"], ["up", "heavy"]]:
				game.set_mode("training"); game.select(0, id); game.select(1, "enma" if id != "enma" else "raiken")
				game.skip_intro({ gap = gap, meter = 0.0 }); await lab.step(8)
				if move[0] == "up":
					game.input.press(0, "up"); await lab.step(16); game.input.press(0, "heavy")
				else:
					if move.size() > 1: game.input.hold(0, move[0])
					game.input.press(0, move[-1])
				await lab.step(8)
				if move == ["light"]: game.input.press(0, "light")
				await lab.step(40)
				game.input.release(0, "down")
		var heard := {}
		var last := {}
		for t: Array in audio.trace:
			var n: String = t[1]
			if n.begins_with("hit_") or n.begins_with("swing_"): heard[n] = heard.get(n, 0) + 1
			lab.check(not (last.has(n) and t[0] - last[n] < 0.02 and not n.begins_with("brk_")), "%s: %s doubled" % [id, n])
			last[n] = t[0]
		for w: String in WANT[id]: lab.check(heard.has("hit_" + w), "%s: no %s hit (%s)" % [id, w, heard.keys()])
		report[id] = heard
	Core.fighter_ids = ids
	lab.check(audio.stats.missing.is_empty(), "missing: %s" % [audio.stats.missing])
	return report
