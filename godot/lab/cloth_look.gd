# python3 tools/lab.py "size=1100x1100 off=energy,particles" @lab/cloth_look.gd   RAIKEN close up during a match, cloth on; add cloth=0 for off.
extends RefCounted
func run(lab: Node) -> void:
	var on: bool = str(lab._opts.get("cloth", "1")) != "0"
	Core.toggles["cloth"] = on
	await lab.step(30)
	for i in 6:
		for k in 22:
			var p: Vector3 = Core.mod.fighters.views[0].get_point("chest")
			lab.cam([p + Vector3(-1.3, 0.25, 2.6), p + Vector3(0, -0.3, 0), 42.0]); await lab.step(1)
		await lab.snap("cl-%s-%d" % ["on" if on else "off", i])
