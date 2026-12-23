extends RefCounted
## A gust of the world wind (world/wind.gd) crossing the arena and taking dust, leaves and hair as it goes.
## python3 tools/lab.py "size=960x540 only=particles,fighters,arena,game,post,vsm,gi" @vfx/particles/gust_shots.gd
## Writes .snaps/particles-gust.png (a picture every 20 frames) and prints the gust speed at x = 3, 0, -3 for each.

const Wind := preload("res://world/wind.gd")
const CELL := Vector2i(640, 360)

func run(lab) -> Variant:
	var g: Node = Core.mod.game
	var p = Core.mod.particles
	Core.events.emit("match:reset", {})
	g.select(0, str(lab._opts.get("who", "raiken"))); g.select(1, str(lab._opts.get("vs", "hisame")))
	g.set_mode("versus")
	await lab.step(3)
	g.skip_intro({ gap = 4.0 })
	g._ai_on = [false, false]
	for i in 2: g.sim.pads[i] = g._ai_pads[i]; g._ai_pads[i].clear()
	lab.cam([Vector3(0, 1.7, 8.2), Vector3(0, 1.0, 0), 34.0])
	await lab.step(20)
	# wait for a front to reach the upwind end of the fight
	var guard := 0
	while Wind.gusts(Vector3(4.5, 1, 0)).length() < 1.1 and guard < 3600:
		guard += 1
		await lab.step(1)
	var sheet := Image.create(2 * CELL.x, 4 * CELL.y, false, Image.FORMAT_RGB8)
	var log: Array = []
	for x in [-3.0, 0.0, 3.0]:
		p.emit("dust", { pos = Vector3(x, 0.25, 0.4), count = 9, radius = 0.3, speed = 0.5, life = 3.2 })
		p.emit("leaf", { pos = Vector3(x, 1.7, 0.5), count = 16, speed = 0.8, color = Vector3(0.10, 0.34, 0.06) })
	for k in 8:
		await lab.step(8 if k == 0 else 20)
		var i: Image = await lab.image()
		i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i(k % 2 * CELL.x, k / 2 * CELL.y))
		log.append("%.2f  %.2f %.2f %.2f" % [k * 20.0 / 60.0, Wind.gusts(Vector3(3, 1, 0)).length(), Wind.gusts(Vector3(0, 1, 0)).length(), Wind.gusts(Vector3(-3, 1, 0)).length()])
	sheet.save_png("res://.snaps/particles-gust.png")
	print("wrote .snaps/particles-gust.png after %d frames of waiting" % guard)
	return log
