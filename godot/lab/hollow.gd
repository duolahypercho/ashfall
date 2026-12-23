# python3 tools/lab.py "size=1920x1080 off=ui who=raiken vs=hitman" @lab/hollow.gd     two fighters in the second arena, from the fight camera and from near
extends RefCounted
func run(lab: Node) -> void:
	var g: Node = Core.mod.game; g.select(0, str(lab._opts.get("who", "raiken"))); g.select(1, str(lab._opts.get("vs", "hitman")))
	g.skip_intro(); g._ai_on = [false, false]
	for i in 2: g._ai_pads[i] = g._ai_pads[i].get_script().new()
	await lab.step(60); Core.events.emit("stage:enter", { stage = 1 }); await lab.step(120)
	await lab.snap("hollow-fight")
	var p: Vector3 = Core.mod.fighters.views[0].get_point("chest")
	lab.cam([p + Vector3(1.6, 0.05, 1.9), p + Vector3(0.25, 0.1, 0), 40.0]); await lab.step(30); await lab.snap("hollow-near")
	p = Core.mod.fighters.views[1].get_point("chest"); lab.cam([p + Vector3(-1.6, 0.05, 1.9), p + Vector3(-0.25, 0.1, 0), 40.0]); await lab.step(30); await lab.snap("hollow-near2")
