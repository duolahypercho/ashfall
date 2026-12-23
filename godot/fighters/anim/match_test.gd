extends RefCounted
## All ten fighters through real matches, computer against computer:
##   python3 tools/lab.py "only=energy,game,fighters size=640x360" @fighters/anim/match_test.gd
## Any script error fails the run. It also checks that every point stays finite and near its fighter.

const PAIRS := [["raiken", "enma"], ["gozan", "kuroha"], ["seiran", "hisame"], ["wukong", "lingyu"], ["hitman", "jackpot"], ["hisame", "hitman"], ["jackpot", "raiken"]]

func run(lab) -> void:
	var game = Core.mod.game
	var f = Core.mod.fighters
	var seen := {}
	var secs := float(OS.get_environment("MATCH_SECONDS")) if OS.has_environment("MATCH_SECONDS") else 14.0
	game.set_mode("demo")
	for pair: Array in PAIRS:
		game.select(0, pair[0]); game.select(1, pair[1])
		game.start()
		for v in f.views: v.set_aura(0.0)
		var clips := {}
		for i in int(secs * 60.0):
			# meters filled now and then, so supers, ultimates and signatures happen
			if i % 240 == 60:
				for s in game.sim.fighters: s.meter = 3.0
			await lab.step(1)
			for v in f.views:
				clips[v.id + " " + v.clip_state().key] = true
				for n: String in v._points:
					var p: Vector3 = v._points[n]
					if not p.is_finite() or p.distance_to(v.global_position) > 8.0: lab.check(false, "%s: point %s at %s" % [v.id, n, p]); break
		lab.check(f.views[0].id == pair[0] and f.views[1].id == pair[1], "pair %s: views show %s and %s" % [pair, f.views[0].id, f.views[1].id])
		seen[pair[0]] = true; seen[pair[1]] = true
		var names := clips.keys(); names.sort()
		print("%s v %s: %d different clips played" % [pair[0], pair[1], names.size()])
	lab.check(seen.size() == 10, "only %d fighters played" % seen.size())
