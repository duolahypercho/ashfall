extends RefCounted
## Does everything load and run: a few seconds of a real match, then one picture.
func run(lab: Node) -> void:
	lab.step(120)
	await lab.snap("resume-check")
	print("running clip: ", Core.mod.fighters.views[0].clip_state(), Core.mod.fighters.views[1].clip_state())
	print("toggles: ", Core.toggles)
