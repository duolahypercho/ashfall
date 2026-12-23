extends RefCounted
## RAIKEN lands a straight punch on ENMA, seen as close as in the reference picture.   python3 tools/lab.py "size=1920x1080" @lab/like_ref.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	g.select(0, "raiken"); g.select(1, "enma"); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = 1.35, meter = 1.0 })
	g._ai_on = [false, false]
	for k in 2: g.input.pads[k].clear()
	await lab.step(60)
	g.input.press(0, "light"); await lab.step(12); g.input.press(0, "light")
	await lab.until("hit", 1, 3.0)
	var x: float = (g.sim.fighters[0].x + g.sim.fighters[1].x) * 0.5
	lab.cam([Vector3(x + 0.15, 1.0, 4.0), Vector3(x + 0.15, 1.18, 0.0), 40.0])
	await lab.step(2)
	await lab.snap("like-ref-hit")
	await lab.step(5)
	await lab.snap("like-ref-after")
