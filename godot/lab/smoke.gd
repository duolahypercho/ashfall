# python3 tools/lab.py "size=1280x720 who=enma vs=lingyu" @lab/smoke.gd     15 s of computer against computer with everything on, a picture every 2.5 s
extends RefCounted
func run(lab: Node) -> void:
	var g: Node = Core.mod.game; g.select(0, str(lab._opts.get("who", "enma"))); g.select(1, str(lab._opts.get("vs", "lingyu")))
	g.skip_intro(); g._ai_on = [true, true]
	for i in 900:
		await lab.step(1)
		if i % 150 == 149: await lab.snap("smoke-%d" % (i / 150))
