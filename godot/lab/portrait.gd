# python3 tools/lab.py "size=1200x1200 off=energy,particles,ui tag=before who=raiken" @lab/portrait.gd
# Close-ups of one fighter standing calmly in the arena: face, half figure, back, whole figure.
extends RefCounted
func run(lab: Node) -> void:
	var tag: String = str(lab._opts.get("tag", "now")); var g: Node = Core.mod.game
	if lab._opts.has("who"): g.select(0, str(lab._opts.who))
	g.skip_intro(); g._ai_on = [false, false]; g._ai_pads[0] = g._ai_pads[0].get_script().new(); g._ai_pads[1] = g._ai_pads[1].get_script().new()
	await lab.step(110)
	var v: Node3D = Core.mod.fighters.views[0]; var s: float = v.facing; var h: float = v.get_point("head").y / 1.62
	for c in [["face", "head", Vector3(0.95 * s, 0.0, 0.85), Vector3(0, 0.02, 0), 20.0], ["half", "chest", Vector3(1.2 * s, 0.1, 2.0), Vector3(0, 0.10, 0), 32.0], ["back", "chest", Vector3(-1.6 * s, 0.3, -1.9), Vector3(0, -0.2, 0), 42.0], ["full", "pelvis", Vector3(0.9 * s, 0.1, 3.4), Vector3(0, -0.05, 0), 38.0]]:
		var p: Vector3 = v.get_point(c[1]) + c[3] * h
		lab.cam([p + c[2] * h, p, c[4]]); await lab.step(24)
		await lab.snap("pt-%s-%s" % [tag, c[0]])
