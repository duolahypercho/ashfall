# LAB_TIMEOUT=300 python3 tools/lab.py "size=2560x1440 only=game,fighters,arena,vsm,gi,post" @lab/hair_cost.gd
# What the hair ribbons cost: the two hairiest fighters, ribbons on and off in turns, from the fight camera and from very near.
extends RefCounted
func run(lab: Node) -> void:
	var g: Node = Core.mod.game; g.select(0, "enma"); g.select(1, "wukong"); g.skip_intro(); g._ai_on = [false, false]
	for i in 2: g._ai_pads[i] = g._ai_pads[i].get_script().new()
	await lab.step(110)
	var hair := []
	for v: Node3D in Core.mod.fighters.views: hair.append_array(v.find_children("haircards*", "MeshInstance3D", true, false))
	var p: Vector3 = Core.mod.fighters.views[0].get_point("head")
	for c in [["fight", null], ["near", [p + Vector3(1.0, 0.1, 1.1), p, 30.0]]]:
		lab.cam(c[1]); await lab.step(30); var best := [{}, {}]
		for r in 14:
			for on in 2:
				for h in hair: h.visible = on == 1
				await lab.step(6); var b: Dictionary = await lab.bench(20)
				for k: String in b:
					if not String(b[k]).begins_with("low"): continue
					var x := String(b[k]).get_slice("low ", 1).to_float(); best[on][k] = minf(best[on].get(k, 1e9), x)
		print("HAIR %s: whole frame off %.2f ms, on %.2f ms" % [c[0], best[0]["= gpu frame"], best[1]["= gpu frame"]])
		var line := ""
		for k in best[1]:
			var d: float = best[1][k] - best[0].get(k, 0.0)
			if absf(d) > 0.03: line += "  %s %+.2f" % [k, d]
		print("  differences above 0.03 ms:", line)
