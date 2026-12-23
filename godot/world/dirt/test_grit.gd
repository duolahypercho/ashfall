extends RefCounted
## Exercise sparsely filled, wrapped and full rings on the real GPU.
## python3 tools/lab.py "only=dirt size=640x360" @world/dirt/test_grit.gd
const Passes := preload("passes.gd")
const RING := Passes.GRIT_RING
const TAIL := Passes.GRIT - RING
const STEP := 1.0 / 60.0

func _emit(sim: RefCounted, count: int) -> void:
	sim.emit(sim.GRIT, {kind = 5, pos = Vector3(0, 9, 0), radius = 0.1, speed = 0.3, count = count})

func _read(sim: RefCounted) -> PackedFloat32Array:
	return Core.gpu.rd.buffer_get_data(sim.gpu.B.grit).to_float32_array()

func _check(lab: Node, data: PackedFloat32Array, start: int, count: int, ticks: int) -> void:
	for j in count:
		var idx := (start + j) % RING
		if data[idx * 16 + 3] <= 0.0 or absf(data[idx * 16 + 11] - ticks * STEP) > 0.0001:
			lab.check(false, "expected %d updates for grit slot %d, got age %f" % [ticks, idx, data[idx * 16 + 11]])
			return

func run(lab: Node) -> void:
	Core.mod.game.t = -1e9
	Core.fixed_dt = STEP
	var dirt: Node = Core.mod.dirt
	var sim: RefCounted = dirt.sim
	dirt.reset()
	await lab.step(2)
	lab.check(sim.grit_groups == 0, "stepped an empty ring")
	sim._cursor[0] = RING - 17
	_emit(sim, 65)
	await lab.step()
	var a := _read(sim)
	_check(lab, a, RING - 17, 65, 1)
	lab.check(sim.grit_groups == TAIL / 64 + 2, "ran unused grit workgroups")
	# Insert a chip at the far end of the separate clod fracture range.
	var fragment := a.slice(0, 16).to_byte_array()
	Core.gpu.rd.buffer_update(sim.gpu.B.grit, (Passes.GRIT - 1) * 64, 64, fragment)
	_emit(sim, 40)
	await lab.step()
	a = _read(sim)
	_check(lab, a, RING - 17, 65, 2)
	_check(lab, a, 48, 40, 1)
	lab.check(absf(a[(Passes.GRIT - 1) * 16 + 11] - 2.0 * STEP) < 0.0001, "missed a clod fragment")
	print("GRIT sparse workers ", sim.grit_groups * 64, " of ", Passes.GRIT, " fragments included")
	_emit(sim, RING)
	await lab.step()
	_check(lab, _read(sim), 0, RING, 1)
	lab.check(sim.grit_groups * 64 == Passes.GRIT, "full ring lost work")
	await lab.step()
	_check(lab, _read(sim), 0, RING, 2)
	dirt.reset()
	await lab.step()
	_emit(sim, 1)
	await lab.step()
	a = _read(sim)
	_check(lab, a, 88, 1, 1)
	lab.check(sim.grit_groups == TAIL / 64 + 1 and a[3] == 0.0, "reset retained old grains")
	sim.set_stage(1)
	await lab.step()
	lab.check(sim.grit_groups == 0, "carried grit across levels")
