extends RefCounted
## Close pictures of clips:  WHO=gozan CLIPS=hitHigh,hitMid AT=0.1,0.25 python3 tools/lab.py "size=700x700 only=game,fighters,arena,vsm,gi,post" @lab/clips.gd
func run(lab: Node):
	var id: String = OS.get_environment("WHO"); var g: Node = Core.mod.game
	g.select(0, id); g.skip_intro(); g._ai_on = [false, false]; g._ai_pads[0] = g._ai_pads[0].get_script().new(); g._ai_pads[1] = g._ai_pads[1].get_script().new()
	await lab.step(110)
	var v = Core.mod.fighters.views[0]
	var n := 0
	for c in OS.get_environment("CLIPS").split(","):
		for a in OS.get_environment("AT").split(","):
			v.play(c, { fade = 0.0, restart = true })
			await lab.step(maxi(1, int(float(a) * 60.0)))
			var p: Vector3 = v.get_point("chest")
			lab.cam([p + Vector3(0.0, 0.3, 6.0), p + Vector3(0, 0.05, 0), 36.0])
			await lab.step(1)
			await lab.snap("clip-%s-%02d" % [id, n]); n += 1
