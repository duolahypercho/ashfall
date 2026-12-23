extends RefCounted
## A ground slam between the fighters, seen from the fight camera: pictures at 0.1, 0.25, 0.5, 0.9 and 1.6 s, and how many pieces
## of the dirt are still above 1.2 m (the upper half of that picture).
##   python3 tools/lab.py "only=dirt,arena,vsm,gi,post size=1280x720" @world/dirt/flakes.gd      .snaps/dirt-slam-flakes.png

func _above(limit: float) -> int:
	var rd := Core.gpu.rd; var B: Dictionary = Core.mod.dirt.sim.gpu.B
	var n := 0
	for pair: Array in [[B.grit, 16], [B.clod, 28], [B.rock, 28]]:
		var d: PackedFloat32Array = rd.buffer_get_data(pair[0]).to_float32_array()
		for o in range(0, d.size(), pair[1]):
			if d[o + 3] > 0.0 and d[o + 1] > limit: n += 1
	return n

func run(lab) -> String:
	Core.mod.game.t = -1e9
	Core.mod.game._pos = [Vector3(-1.5, 0, 0), Vector3(1.3, 0, 0)]
	lab.cam([Vector3(0, 1.45, 6.6), Vector3(0, 1.15, 0), 34.0])
	await lab.step(20)
	lab.fire("super:beat", { f = 1, beat = "slam", pos = Vector3(0, 0, 0) })
	lab.fire("groundbounce", { f = 0, pos = Vector3(-0.2, 0, 0), speed = 26.0 })
	var sheet := Image.create(1280, 1080, false, Image.FORMAT_RGB8)
	var at := [6, 15, 30, 54, 96]; var done := 0; var out := "pieces above 1.2 m:"
	for k in at.size():
		await lab.step(at[k] - done); done = at[k]
		var img: Image = await lab.image(); done += 1
		img.resize(640, 360, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, 640, 360), Vector2i(k % 2 * 640, k / 2 * 360))
		out += "  %.2f s %d" % [at[k] / 60.0, _above(1.2)]
	sheet.save_png("res://.snaps/dirt-slam-flakes.png")
	return out
