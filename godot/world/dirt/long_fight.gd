extends RefCounted
## A 60 s computer-against-computer fight, then the two stages: what one keeps, the other must not touch, and match:reset clears both.
##   python3 tools/lab.py "only=dirt,game,arena,vsm,gi size=1600x900" @world/dirt/long_fight.gd

const Shots := preload("shots.gd")

func _data() -> Array:
	return [Core.gpu.rd.texture_get_data(Core.tex.height, 0), Core.gpu.rd.texture_get_data(Core.tex.mark, 0)]

## Deepest cut and highest heap in the lane, metres against the rest shape, and how much of it is marked.
func _lane() -> Dictionary:
	var h := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, _data()[0])
	var low := 0.0; var high := 0.0; var deep := 0; var n := 0
	for y in range(486, 538):
		for x in range(235, 789):
			var d: float = h.get_pixel(x, y).r - Terrain.base_height((x + 0.5) * 48.0 / 1024.0 - 24.0, (y + 0.5) * 48.0 / 1024.0 - 24.0)
			low = minf(low, d); high = maxf(high, d); n += 1
			if d < -0.12: deep += 1
	return { lowest = low, highest = high, deeper_than_12cm = float(deep) / n }

func run(lab) -> Dictionary:
	var out := {}
	var shots := Shots.new()
	shots._bind_marks(Core.world)
	var dirt = Core.mod.dirt
	Core.mod.game.set_mode("demo"); Core.mod.game.start()
	for t in 6:
		await lab.step(600)
	out.lane = _lane()
	out.pieces = dirt.sim.pieces.count()
	await lab.snap("dirt-fight60")
	Core.mod.game.pause(true)
	lab.cam([Vector3(0, 9.0, 9.0), Vector3(0, 0, -0.5), 44.0])
	await lab.step(30)
	await lab.snap("dirt-fight60-top")
	shots._field("dirt-fight60-marks", Rect2(-14, -7, 28, 12))

	# ---- stages
	print("stages: settling")
	lab.fire("round:start", { round = 2 })
	await lab.step(60 * 25)                  # loose soil and lumps come to rest before the comparison
	var first := _data()
	var g0: float = dirt.ground_height(0.0, 0.0)
	print("stages: entering the second")
	lab.fire("stage:enter", { stage = 1 })
	await lab.step(10)
	var clean := _lane()
	lab.check(clean.lowest > -0.01, "the second stage does not start clean: %f" % clean.lowest)
	lab.cam([Vector3(0.4, 1.7, 4.6), Vector3(0, 0.1, -0.4), 40.0])
	dirt.impulse({ type = "crater", pos = Vector3(0, 0, -0.4), radius = 1.5, strength = 1.0, depth = 0.22 })
	await lab.step(12)
	await lab.snap("dirt-stage2-flying")
	await lab.step(200)
	await lab.snap("dirt-stage2")
	var second := _data()
	lab.fire("stage:enter", { stage = 0 })
	await lab.step(12)
	var back := _data()
	var h0 := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, first[0]); var h1 := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, back[0])
	var diff := 0.0
	for y in range(300, 724, 3):
		for x in range(200, 824, 3): diff = maxf(diff, absf(h0.get_pixel(x, y).r - h1.get_pixel(x, y).r))
	out.stage = { restored_max_difference_m = diff, ground_height = [g0, dirt.ground_height(0.0, 0.0)] }
	lab.check(diff < 0.03, "the first stage did not come back: %f" % diff)
	lab.check(absf(dirt.ground_height(0.0, 0.0) - g0) < 0.02, "the height query did not come back with its stage")
	lab.fire("stage:enter", { stage = 1 })
	await lab.step(10)
	lab.check(_lane().lowest < -0.08, "the second stage lost its crater")
	lab.fire("match:reset")
	await lab.step(10)
	var r := _lane()
	lab.check(r.lowest > -0.001 and dirt.sim.stage == 0, "match:reset did not clear the ground")
	var mark: PackedByteArray = _data()[1]
	var any := 0
	for i in range(0, mark.size(), 4097): any = maxi(any, mark[i])
	lab.check(any == 0, "match:reset left marks")
	lab.fire("stage:enter", { stage = 1 })
	await lab.step(10)
	lab.check(_lane().lowest > -0.01, "match:reset did not clear the second stage")
	return out
