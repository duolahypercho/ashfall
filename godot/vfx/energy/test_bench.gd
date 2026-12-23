extends RefCounted
## GPU and CPU cost over the heaviest stretches of the stand-in's script.
##   python3 tools/lab.py "only=energy size=2560x1440" @vfx/energy/test_bench.gd

func _cpu(n: int) -> float:
	var best := 1e9
	for i in n:
		var t := Time.get_ticks_usec()
		Core.mod.energy.update(0.0, 0.0)
		best = minf(best, (Time.get_ticks_usec() - t) / 1000.0)
	return best

func run(lab) -> void:
	for scene in [["beam", "beam:start", 70], ["ultimate slam", "super:beat", 50], ["powerup + auras", "powerup", 40], ["neutral hits", "hit", 40]]:
		if scene[0] == "ultimate slam": await lab.until("super:start", 0); await lab.until("super:start", 0)
		await lab.until(scene[1], 2)
		if scene[0] == "ultimate slam": await lab.until("super:beat", 0); await lab.until("super:beat", 6)
		var r: Dictionary = await lab.bench(scene[2])
		print("== ", scene[0], "  cpu energy.update min ms ", "%.2f" % _cpu(3), "  ", Core.mod.energy.stats)
		for k in r:
			if k in ["transparent", "distortion", "energy.snap", "core.light", "= gpu frame"]: print("   ", k, "  ", r[k])
	# the same frozen picture, off and on
	Core.mod.game._script = []
	Core.mod.game.pause(true)
	await lab.until("hit", 0, 0.5) if false else await lab.step(1)
	for on in [true, false]:
		Core.toggles.energy = on
		await lab.step(10)
		var r: Dictionary = await lab.bench(80)
		print("== energy ", "on" if on else "off", "  cpu ", "%.3f" % _cpu(3))
		for k in r:
			if k in ["transparent", "distortion", "energy.snap", "core.light", "= gpu frame"]: print("   ", k, "  ", r[k])
