extends RefCounted
## The same slam twice, without and with the dirt's motion vectors, then the vectors themselves. Ends with the cost of the pass.
##   python3 tools/lab.py "only=dirt,arena,vsm,gi,post size=1600x900" @world/dirt/motion_shots.gd      .snaps/dirt-mv-{off,on,vectors}.png

func _slam(lab) -> void:
	Core.mod.dirt.reset()
	await lab.step(20)
	lab.fire("super:beat", { f = 1, beat = "slam", pos = Vector3(0, 0, -0.3) })
	await lab.step(9)

func run(lab) -> String:
	Core.mod.game.t = -1e9
	for v in Core.mod.fighters.views: v.position.x *= 3.0
	lab.cam([Vector3(0.3, 1.6, 5.6), Vector3(0, 0.9, 0), 36.0])
	await lab.step(5)
	Core.mod.dirt.motion_vectors = false
	await _slam(lab)
	await lab.snap("dirt-mv-off")
	Core.mod.dirt.motion_vectors = true
	await _slam(lab)
	await lab.snap("dirt-mv-on")
	lab.view(8)
	await lab.step(1)
	await lab.snap("dirt-mv-vectors")
	lab.view(0)
	await _slam(lab)
	var on: Dictionary = await lab.bench(40)
	var out := "motion pass in flight: %s" % on.get("motion", on.get("dirt.motion", "not timed"))
	Core.mod.dirt.reset()
	await lab.step(60 * 12)
	out += "\nquiet again, pass enabled: %s" % Core.mod.dirt._motion_pass.enabled
	return out
