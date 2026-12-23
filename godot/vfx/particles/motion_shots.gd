extends RefCounted
## Matched pictures of fast solid particles without and with their motion vectors, under slow motion and under hit stop.
## python3 tools/lab.py "only=particles,post size=1600x900" @vfx/particles/motion_shots.gd
## Writes .snaps/particles-motion.png. Rows: slow motion, hit stop. Columns: before, after, motion vectors (after).

func run(lab) -> Variant:
	var g: Node = Core.mod.game
	var p = Core.mod.particles
	g.t = -1.0e9
	g._pos = [Vector3(-2.2, 0, 0), Vector3(2.2, 0, 0)]
	lab.cam([Vector3(0, 1.35, 3.6), Vector3(0, 1.15, 0), 34.0])
	await lab.step(30)
	var shots: Array[Image] = []
	var info := {}
	for mode in ["slow", "hitstop"]:
		for pass_on in [false, true]:
			g.slow = 1.0e9 if mode == "slow" else 0.0
			g.hitstop = 1.0e9 if mode == "hitstop" else 0.0
			p.motion_vectors = pass_on
			p.reset(); p._seed = 1
			await lab.step(20)
			seed(7)
			for k in [["coin", -0.45], ["chips", 0.0], ["casing", 0.45]]:
				p.emit(k[0], { pos = Vector3(k[1], 1.15, 0.3), dir = Vector3(1, 0.3, 0).normalized(), spread = 0.35, speed = 16.0, count = 14 })
			await lab.step(7 if mode == "slow" else 4)
			shots.append(_crop(await lab.image()))
			if pass_on:
				lab.view(8)
				shots.append(_crop(await lab.image()))
				lab.view(0)
				info[mode] = { moving_in_flight = p._moving }
				# a gentle handful lands and lies: nothing moves, the pass switches itself off while they are still there
				p.reset(); g.slow = 0.0
				await lab.step(3)
				p.emit("coin", { pos = Vector3(0, 0.5, 0), speed = 1.5, count = 10 })
				await lab.step(125)
				info[mode].alive_at_rest = Core.gpu.rd.buffer_get_data(p._b.args).decode_u32(36)
				info[mode].moving_at_rest = p._moving
				info[mode].pass_on_at_rest = p._passes[5].enabled
				lab.check(p._moving == 0 and not p._passes[5].enabled, "%s: nothing moves, no motion pass" % mode)
	var w := shots[0].get_width(); var h := shots[0].get_height()
	var out := Image.create(w * 3, h * 2, false, Image.FORMAT_RGB8)
	# order per row: before, after, vectors
	for k in shots.size(): out.blit_rect(shots[k], Rect2i(0, 0, w, h), Vector2i((k % 3) * w, k / 3 * h))
	out.save_png("res://.snaps/particles-motion.png")
	print("wrote .snaps/particles-motion.png")
	return info

func _crop(i: Image) -> Image:
	var c := i.get_region(Rect2i(int(0.3 * i.get_width()), int(0.2 * i.get_height()), int(0.55 * i.get_width()), int(0.55 * i.get_height())))
	c.resize(640, int(640.0 * c.get_height() / c.get_width()), Image.INTERPOLATE_LANCZOS)
	return c
