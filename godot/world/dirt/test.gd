extends RefCounted
## Numerical checks: material conservation, depth limits, stability across time steps, the toggle, healing, reset.
##   python3 tools/lab.py "only=dirt size=640x360" @world/dirt/test.gd

func _steps(lab, n: int, dt := 1.0 / 60.0) -> void:
	Core.fixed_dt = dt
	await lab.step(n)
	Core.fixed_dt = 1.0 / 60.0

func run(lab) -> Dictionary:
	var dirt = Core.mod.dirt; var sim = dirt.sim
	var out := {}
	Core.mod.game.t = -1e9                        # no script: only the events fired here

	sim.heal = 0.0                                # healing deliberately creates and destroys material, so it is off for the balance
	dirt.reset()
	await _steps(lab, 30)
	var rest: Dictionary = dirt.stats()
	out.rest = { total = rest.total, clods = rest.clod.n, rocks = rest.rock.n, clodSpeed = rest.clod.maxSpeed, rockSpeed = rest.rock.maxSpeed }
	lab.check(rest.clod.maxSpeed < 0.05 and rest.rock.maxSpeed < 0.2, "seeded pebbles are at rest")

	lab.fire("knockdown", { f = 0, pos = Vector3(-2, 0, 0), speed = 14.0 })
	await _steps(lab, 40)
	lab.fire("dash", { f = 0, pos = Vector3(2, 0, 0.4), dir = Vector3.RIGHT })
	await _steps(lab, 40)
	lab.fire("super:beat", { f = 1, beat = "slam", pos = Vector3(4, 0, 0) })
	await _steps(lab, 30)
	for i in 60:
		dirt.impulse({ type = "trench", pos = Vector3(-6, 0, 0.5), pos2 = Vector3(6, 0, 0.5), radius = 0.5, depth = 0.4, duration = 1.0 / 60.0 })
		await _steps(lab, 1)
	var mid: Dictionary = dirt.stats()
	await _steps(lab, 600)
	var end: Dictionary = dirt.stats()
	for pair in [["mid", mid], ["end", end]]:
		var k: String = pair[0]; var s: Dictionary = pair[1]
		out[k] = { dug = s.dug, total = s.total, errorPct = 100.0 * absf(s.total) / maxf(0.01, s.dug), nan = s.nan, minLoose = s.minLoose, laneDepth = s.laneDepth, grit = s.grit, clod = s.clod, rock = s.rock }
		lab.check(s.nan == 0, k + ": no NaN")
		lab.check(s.minLoose >= 0.0, k + ": loose never negative")
		lab.check(s.laneDepth <= 0.46, k + ": lane depth within the super limit")
		lab.check(s.grit.below + s.clod.below + s.rock.below == 0, k + ": nothing fell through")
		lab.check(absf(s.total) < 0.06 * s.dug, k + ": volume balance within 6 %")
		lab.check(s.dug > 1.0, k + ": the ground was dug")

	# stability: zero, huge and slow-motion steps with everything in the air
	lab.fire("super:beat", { f = 1, beat = "slam", pos = Vector3.ZERO })
	await _steps(lab, 5)
	await _steps(lab, 10, 1e-9)
	await _steps(lab, 30, 1.0 / 30.0)
	await _steps(lab, 30, 0.1 / 60.0)
	lab.fire("charge:start", { f = 0 })
	await _steps(lab, 90)
	lab.fire("powerup", { f = 0, pos = Vector3.ZERO })
	await _steps(lab, 20, 1.0 / 15.0)
	await _steps(lab, 240)
	var s: Dictionary = dirt.stats()
	out.stress = { nan = s.nan, grit = s.grit, clod = s.clod, rock = s.rock, minH = s.minH, maxH = s.maxH }
	lab.check(s.nan == 0, "stress: no NaN")
	lab.check(s.clod.maxSpeed <= 14.5 and s.rock.maxSpeed <= 14.5, "stress: speeds bounded")
	lab.check(s.grit.below + s.clod.below + s.rock.below == 0, "stress: nothing fell through")

	# a crack opens the ground but the feet stand on its lips, and reset closes it
	lab.fire("match:reset")
	await _steps(lab, 3)
	dirt.fissure(Vector3(-1, 0, -4), Vector3(1, 0, 4), { width = 0.2, depth = 0.5, heat = 1.0, open = 0.0, branches = 0 })
	await _steps(lab, 30)
	var cracked := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, Core.gpu.rd.texture_get_data(Core.tex.height, 0))
	var deepest := 0.0
	for y in range(430, 600):
		for x in range(480, 545): deepest = minf(deepest, cracked.get_pixel(x, y).r - Terrain.base_height((x + 0.5) * 48.0 / 1024.0 - 24.0, (y + 0.5) * 48.0 / 1024.0 - 24.0))
	lab.check(deepest < -0.3, "the fissure opens")
	lab.check(absf(dirt.ground_height(0, 0) - Terrain.base_height(0, 0)) < 0.02, "feet do not drop into a fissure")
	lab.check(dirt.stats().dug < 0.05, "a fissure moves no material")
	dirt.impulse({ type = "crater", pos = Vector3(-2, 0, 0), radius = 1.4, strength = 1.0 })
	await _steps(lab, 40)

	# the toggle: a flat correct ground while off, the dug ground back when on, a flat height query while off
	var lowest := func() -> float:
		var d := Core.gpu.rd.texture_get_data(Core.tex.height, 0)
		var img := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, d)
		var low := 0.0
		for y in range(400, 620, 2):
			for x in range(300, 720, 2): low = minf(low, img.get_pixel(x, y).r - Terrain.base_height((x + 0.5) * 48.0 / 1024.0 - 24.0, (y + 0.5) * 48.0 / 1024.0 - 24.0))
		return low
	var dug_low: float = lowest.call()
	Core.toggles.dirt = false
	await _steps(lab, 6)
	var off_low: float = lowest.call()
	lab.check(dug_low < -0.1 and off_low > -0.002, "toggle off publishes the rest shape")
	lab.check(absf(dirt.ground_height(0, 0) - Terrain.base_height(0, 0)) < 1e-6, "toggle off: flat height query")
	Core.toggles.dirt = true
	await _steps(lab, 6)
	var on_low: float = lowest.call()
	lab.check(on_low < -0.1, "toggle on brings the holes back")
	out.toggle = { dug = dug_low, off = off_low, on = on_low }

	# healing and reset
	sim.heal = 1.0
	for i in 60: await _steps(lab, 30, 1.0 / 30.0)
	var healed: Dictionary = dirt.stats()
	out.healed = { minH = healed.minH, maxH = healed.maxH, laneDepth = healed.laneDepth }
	lab.check(healed.minH < -0.08 and healed.minH > -0.5 and healed.laneDepth < 0.2, "craters soften, never vanish, and the lane stays shallow")
	lab.fire("match:reset")
	await _steps(lab, 5)
	var clean: Dictionary = dirt.stats()
	out.reset = { total = clean.total, grit = clean.grit.n, clods = clean.clod.n, rocks = clean.rock.n, minH = clean.minH }
	lab.check(absf(clean.minH) < 0.001 and clean.grit.n == 0 and clean.clod.n == 3072, "reset gives clean ground")
	# fighters must not sink into flat ground because an old height arrives after the reset
	for i in 30:
		dirt.impulse({ type = "trench", pos = Vector3(-3, 0, 0), pos2 = Vector3(3, 0, 0), radius = 0.5, depth = 0.4, duration = 1.0 / 60.0 })
		await _steps(lab, 1)
	await _steps(lab, 8)
	var before: float = dirt.ground_height(0, 0)
	lab.fire("match:reset")
	await _steps(lab, 12)
	var after: float = dirt.ground_height(0, 0)
	out.groundHeight = [before, after]
	lab.check(before < -0.1 and absf(after) < 0.03, "the height query is clean after a reset")
	return out
