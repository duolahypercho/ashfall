extends "res://render/vsm/test.gd"
## A slab moved by the dirt simulation must cast at its new location, clear the old
## shadow, and go back into the cache without dirtying the whole stage.
## python3 tools/lab.py 'only=dirt,vsm size=1280x720' @world/dirt/test_shadows.gd

func run(l) -> Variant:
	lab = l
	var gpu := Core.gpu
	var vsm: Node = Core.mod.vsm
	var pieces: RefCounted = Core.mod.dirt.sim.pieces
	_p = gpu.compute(PROBE)
	_in = gpu.buffer("pieces.probe.in", N * 16)
	_out = gpu.buffer("pieces.probe.out", N * 4)
	_set = gpu.bind(_p, 2, [_in, _out])
	Core.add_pass("shadow", "pieces.probe", func(): gpu.dispatch(_p, [vsm.bind(_p, 1), _set], N), 20)
	Core.mod.game.hitstop = 1e9
	lab.cam([Vector3(0, 6, 8), Vector3(0, 0, -1), 46.0])
	await lab.step(30)

	# Hold a raised piece at each end by giving it a delayed launch. Its
	# position has to reach the GPU even though the instance count stays one.
	var at := Vector3(-1.15, 0, -1)
	var moved := Vector3(1.15, 0, -1)
	var left := drop(at + Vector3.UP * 0.75)
	var right := drop(moved + Vector3.UP * 0.75)
	await expect("before debris", [], [left, right])
	var slab := {pos = at, size = 0.56, yaw = 0.0, tilt = 0.0, roll = 0.0, target = 0.0,
		hop = 0.85, vy = 0.0, t = -2.0, moving = true, heat = 1.0, seed = 0.3}
	pieces._add(0, slab)
	await lab.step(24)
	await expect("slab in the cache", [left], [right])
	lab.check(vsm.stats.rendered < 4, "unchanged debris invalidated the arena")
	slab.pos = moved
	await lab.step(3)
	await expect("slab moved", [right], [left])
	await lab.step(24)
	await expect("slab settled", [right], [left])
	lab.check(vsm.stats.rendered < 4 and vsm.stats.pending == 0, "debris left a shadow backlog")
	pieces.reset()
	await lab.step(24)
	await expect("debris removed", [], [left, right])
	return vsm.stats
