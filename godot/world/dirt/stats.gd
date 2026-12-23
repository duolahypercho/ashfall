extends RefCounted
## Read-back checks used by test.gd: where is all the material, and is anything broken.

const Sim := preload("sim.gd")
const Passes := preload("passes.gd")

static func read(sim: Sim) -> Dictionary:
	var rd := Core.gpu.rd; var B: Dictionary = sim.gpu.B
	var state := rd.buffer_get_data(B.state).to_float32_array()
	var dep := rd.buffer_get_data(B.dep).to_int32_array()
	var area := Passes.CELL * Passes.CELL
	var ground := 0.0; var dug := 0.0; var loose := 0.0; var pending := 0.0; var nan := 0; var min_h := 0.0; var max_h := 0.0; var min_loose := 0.0; var lane := 0.0
	for y in Passes.RES:
		var z := (y + 0.5) * Passes.CELL - 24.0
		for x in Passes.RES:
			var i := y * Passes.RES + x
			var s := state[i * 4]; var l := state[i * 4 + 1]
			if not is_finite(s + l): nan += 1; continue
			var d := s + l - Terrain.base_height((x + 0.5) * Passes.CELL - 24.0, z)
			# the rest shape is evaluated here in double precision and on the GPU in single: ignore that noise
			if absf(d) < 2e-5: d = 0.0
			ground += d * area; loose += l * area
			if d < 0.0: dug -= d * area
			min_h = minf(min_h, d); max_h = maxf(max_h, d); min_loose = minf(min_loose, l)
			if absf(z) < 1.2: lane = maxf(lane, -d)
			pending += dep[i] * 1e-8
	var grit := _grains(rd.buffer_get_data(B.grit).to_float32_array(), 16)
	var clod := _grains(rd.buffer_get_data(B.clod).to_float32_array(), 28)
	var rock := _grains(rd.buffer_get_data(B.rock).to_float32_array(), 28)
	return { ground = ground, dug = dug, loose = loose, pending = pending, grit = grit, clod = clod, rock = rock,
		total = ground + pending + grit.vol + clod.vol + rock.vol, nan = nan + grit.nan + clod.nan + rock.nan, minH = min_h, maxH = max_h, minLoose = min_loose, laneDepth = lane }

static func _grains(data: PackedFloat32Array, stride: int) -> Dictionary:
	var n := 0; var vol := 0.0; var max_speed := 0.0; var max_y := 0.0; var below := 0; var nan := 0
	for o in range(0, data.size(), stride):
		if not data[o + 3] > 0.0:
			if is_nan(data[o + 3]): nan += 1
			continue
		var x := data[o]; var y := data[o + 1]; var z := data[o + 2]
		if not is_finite(x + y + z + data[o + 4] + data[o + 5] + data[o + 6]): nan += 1; continue
		n += 1; vol += data[o + 7]
		# a sleeping body keeps its resting height where the velocity was (and sleep = 1 for rocks)
		if stride == 16 or data[o + 15] <= 0.45: max_speed = maxf(max_speed, Vector3(data[o + 4], data[o + 5], data[o + 6]).length())
		max_y = maxf(max_y, y)
		if y < Terrain.base_height(x, z) - 0.7: below += 1
	return { n = n, vol = vol, maxSpeed = max_speed, maxY = max_y, below = below, nan = nan }
