# python3 tools/lab.py "size=900x900 off=energy,particles,ui who=enma,gozan" @lab/lineup.gd    Whole figure of several fighters, standing calmly, from the fight camera side.
extends RefCounted
func run(lab: Node) -> void:
	var g: Node = Core.mod.game
	for id: String in str(lab._opts.who).split(","):
		g.select(0, id); g.skip_intro(); g._ai_on = [false, false]; g._ai_pads[0] = g._ai_pads[0].get_script().new(); g._ai_pads[1] = g._ai_pads[1].get_script().new()
		await lab.step(100)
		var v: Node3D = Core.mod.fighters.views[0]; var p: Vector3 = v.get_point("pelvis"); var h: float = maxf(v.get_point("head").y + 0.35, 1.5)
		p = Vector3(p.x, h * 0.5, p.z); lab.cam([p + Vector3(1.1 * v.facing, 0.15, 2.6).normalized() * h * 2.1, p, 34.0]); await lab.step(24)
		await lab.snap("line-" + id)
