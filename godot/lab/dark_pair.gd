extends RefCounted
## Dark fighters in front of dark ruins: do they stand out?   WHO=kuroha VS=hitman TAG=a python3 tools/lab.py "size=1600x900" @lab/dark_pair.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	var tag := OS.get_environment("TAG")
	for p in [["kuroha", "hitman"], ["enma", "gozan"], ["jackpot", "wukong"]]:
		g.select(0, p[0]); g.select(1, p[1]); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = 2.8 })
		g._ai_on = [false, false]
		for k in 2: g._ai_pads[k] = g._ai_pads[k].get_script().new()
		await lab.step(130)
		await lab.snap("dark-%s-%s" % [tag, p[0]], 0.6)
