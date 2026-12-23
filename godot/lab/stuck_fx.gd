extends RefCounted
## Nothing may keep blowing after quick character changes.  CHANGES=20 STEP=6 python3 tools/lab.py "size=960x540" @lab/stuck_fx.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	var ids := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
	var step := maxi(1, int(OS.get_environment("STEP")))
	for i in int(OS.get_environment("CHANGES")):
		g.select(0, ids[i % 10]); g.select(1, ids[(i + 3) % 10]); g.skip_intro()
		await lab.step(step)
	g.select(0, "wukong"); g.select(1, "hisame"); g.skip_intro({ gap = 4.5 })
	g._ai_on = [false, false]
	for k in 2: g._ai_pads[k] = g._ai_pads[k].get_script().new()
	await lab.step(420)
	await lab.snap("stuck")
