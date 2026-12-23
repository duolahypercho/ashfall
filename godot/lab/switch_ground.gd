extends RefCounted
## Does the ground change together with the place? A big crater, then the double ultimate: the deepest cut in the lane, frame by frame.
func run(lab: Node) -> void:
	var g: Node = Core.mod.game
	g.select(0, "raiken"); g.select(1, "enma"); g.set_mode("versus")
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	Core.mod.dirt.impulse({ type = "crater", pos = Vector3(0, 0, 0), radius = 1.8, strength = 1.0, depth = 0.25 })
	await lab.step(60)
	print("before: ground at the middle ", snappedf(Core.ground(0.0, 0.0), 0.001))
	g.input.press(0, "ultimate"); await lab.step(12); g.input.press(1, "ultimate")
	var log := []
	for e: String in ["stage:break", "stage:switch", "stage:enter"]:
		Core.events.on(e, func(_p): log.append([e, Engine.get_process_frames()]))
	await lab.until("stage:switch")
	await lab.step(4)
	print("4 frames after the switch: ", snappedf(Core.ground(0.0, 0.0), 0.001), "  dirt stage ", Core.mod.dirt.sim.stage)
	await lab.step(24); await lab.snap("switch-ground", 0.7)
	await lab.step(120)
	print("later: ", snappedf(Core.ground(0.0, 0.0), 0.001), "  ", log)
