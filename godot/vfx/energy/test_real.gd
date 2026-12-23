extends RefCounted
## The props driven by the real rules (button presses, the game's camera), pictures over time, then their GPU cost.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_real.gd          sheets
##   python3 tools/lab.py "size=2560x1440" @vfx/energy/test_real.gd          with ENERGY_BENCH=1: cost only

var lab
var game

func stand(a: String, b: String, meter := 0.0) -> void:
	game.select(0, a); game.select(1, b)
	game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 4.6, meter = meter })
	Core.mod.energy.clear(); Core.mod.energy.props.clear()
	await lab.step(70)

func press(action: String, down := false) -> void:
	if down: game.input.hold(0, "down")
	await lab.step(2)
	game.input.press(0, action)
	await lab.step(3)
	if down: game.input.release(0, "down")

func row(sheet: Image, r: int, steps: Array) -> void:
	for k in steps.size():
		await lab.step(steps[k])
		var i: Image = await lab.image()
		i.resize(640, 360, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(i, Rect2i(0, 0, 640, 360), Vector2i(k * 640, r * 360))

func run(l) -> void:
	lab = l; game = Core.mod.game
	await lab.step(30)
	if OS.get_environment("ENERGY_BENCH") == "1": await bench(); return
	var seen := {}
	Core.events.on("signature", func(e): seen[str(e.id) + " " + str(e.phase)] = true)
	Core.events.on("projectile:spawn", func(e): seen["shot " + str(e.p.kind)] = true)
	var plan := [
		["gozan", "raiken", "projectile", true, [8, 14, 20, 90]],        # stone wall
		["gozan", "raiken", "projectile", false, [28, 10, 8, 14]],       # boulder
		["jackpot", "raiken", "projectile", true, [8, 20, 34, 40]],      # reels and what they roll
		["jackpot", "enma", "projectile", true, [56, 18, 12, 30]],
		["enma", "raiken", "projectile", false, [24, 8, 10, 12]],        # spear
		["kuroha", "lingyu", "projectile", false, [14, 5, 5, 10]],       # feather
		["lingyu", "seiran", "projectile", false, [18, 14, 30, 60]],     # jade orb
		["jackpot", "wukong", "projectile", false, [13, 5, 5, 12]],      # coin
		["hisame", "hitman", "projectile", false, [20, 6, 8, 20]],
	]
	var sheet := Image.create(4 * 640, plan.size() * 360, false, Image.FORMAT_RGB8)
	for r in plan.size():
		var c: Array = plan[r]
		await stand(c[0], c[1])
		await press(c[2], c[3])
		await row(sheet, r, c[4])
	sheet.save_png("res://.snaps/energy-prop-real.png")
	print("wrote .snaps/energy-prop-real.png")
	print("from the rules: ", seen.keys())

func _low(r: Dictionary, key: String) -> float:
	return float(str(r.get(key, "low 0")).get_slice(" ", 1))

## Wall, machine, desk, spear, boulder, orbs and coins on screen together against the same frozen picture without them.
func bench() -> void:
	await stand("gozan", "jackpot")
	lab.cam([Vector3(0, 1.6, 7.0), Vector3(0, 1.1, 0), 34.0])
	game.pause(true)
	var props = Core.mod.energy.props
	var best := { on = {}, off = {} }
	for pass_ in 3:
		for on in [false, true]:
			props.clear()
			if on:
				lab.fire("signature", { f = 0, id = "wall", phase = "raise", pos = Vector3(-0.3, 0, 0), x = -0.3 })
				lab.fire("signature", { f = 1, id = "reels", phase = "start", pos = Vector3(2.3, 2, 0), dur = 99.0 })
				lab.fire("signature", { f = 1, id = "slam", phase = "mark", pos = Vector3(1.0, 0, 0), dur = 0.0 })
				var id := 900
				for k in ["spear", "boulder", "coin", "coin", "coin", "jade", "feather"]:
					id += 1
					lab.fire("projectile:spawn", { p = { id = id, f = 0, kind = k, pos = Vector3(-2.0 + (id - 900) * 0.6, 1.8, 0), vel = Vector3(1, 0, 0), radius = 0.24, power = 0.5, alive = true } })
			await lab.step(12)
			var r: Dictionary = await lab.bench(90)
			var d: Dictionary = best.on if on else best.off
			for key in r:
				if key.begins_with("="):
					if key != "= gpu frame": continue
				d[key] = minf(d.get(key, 1e9), _low(r, key))
	for key in best.on:
		var delta: float = best.on[key] - best.off.get(key, 0.0)
		if absf(delta) > 0.03 or key in ["transparent", "distortion", "= gpu frame"]: print("   %-22s without %.3f  with %.3f  delta %+.3f" % [key, best.off.get(key, 0.0), best.on[key], delta])
