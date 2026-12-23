extends RefCounted
## The shadow mesh table must not fill up when fighters are chosen one after another; pictures of long weapons at the end.
## python3 tools/lab.py "size=960x540" @lab/shadow_table.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	var vsm: Node = Core.mod.get("vsm")
	var c = vsm._casters
	var ids := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
	var worst := 0
	for round in 4:
		for i in 10:
			g.select(0, ids[i]); g.select(1, ids[(i + 3) % 10]); g.skip_intro()
			await lab.step(10)
			if vsm.stats.skipped > 0: print("TABLE skipped ", vsm.stats.skipped, " at ", ids[i])
			worst = maxi(worst, c.meshes.count)
		print("TABLE round=", round, " meshes=", c.meshes.count, " md=", c.meshes.draws.size(), " verts=", c.meshes.verts.size(), " worst=", worst)
	for pair in [["wukong", "hisame"], ["enma", "lingyu"]]:
		g.select(0, pair[0]); g.select(1, pair[1]); g.skip_intro()
		g._ai_on = [false, false]
		await lab.step(100)
		var a: Vector3 = Core.mod.fighters.views[0].global_position; var b: Vector3 = Core.mod.fighters.views[1].global_position
		var m := (a + b) * 0.5
		lab.cam([m + Vector3(0.0, 3.4, 6.5), m + Vector3(0, 0.6, 0), 40.0])
		await lab.step(4)
		await lab.snap("table-%s-%s" % pair)
	print("TABLE end skipped=", vsm.stats.skipped, " casters=", vsm.stats.casters)
