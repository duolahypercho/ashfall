extends RefCounted
## A heavy slam, an ultimate's final strike and a slam in THE HOLLOW between real fighters, from the fight camera, at ticks 4, 10, 20, 35.
## Counts the dirt above 1.2 m and whatever is in front of a body (camera side, above the ankles).
##   python3 tools/lab.py "only=dirt,arena,vsm,gi,post,fighters size=1280x720" @world/dirt/splash.gd      .snaps/dirt-splash.png

func _count() -> Array:
	var rd := Core.gpu.rd; var B: Dictionary = Core.mod.dirt.sim.gpu.B
	var high := 0; var front := 0
	var views: Array = Core.mod.fighters.views
	for pair: Array in [[B.grit, 16], [B.clod, 28], [B.rock, 28]]:
		var d: PackedFloat32Array = rd.buffer_get_data(pair[0]).to_float32_array()
		for o in range(0, d.size(), pair[1]):
			if not d[o + 3] > 0.0: continue
			var y := d[o + 1]
			if y > 1.2: high += 1
			if y > 0.15 and d[o + 2] > 0.15:
				for v in views:
					if absf(d[o] - v.global_position.x) < 0.45: front += 1; break
	return [high, front]

func run(lab) -> String:
	Core.mod.game.t = -1e9
	var out := ""
	var cases := [["slam", 0], ["ultimate", 0], ["hollow", 1]]
	var sheet := Image.create(1920, 810, false, Image.FORMAT_RGB8)
	for row in cases.size():
		Core.mod.dirt.reset()
		if cases[row][1]: lab.fire("stage:enter", { stage = 1 })
		Core.mod.game._pos = [Vector3(-1.3, 0, 0), Vector3(1.1, 0, 0)]
		lab.cam([Vector3(0, 1.4, 6.6), Vector3(0, 1.15, 0), 34.0])
		await lab.step(40)
		if row == 1:
			lab.fire("ult:fx", { f = 0, ult = "jigoku", name = "map", pos = Vector3(1.1, 0, 0), from = Vector3(-1.3, 1, 0), long = true })
		else: lab.fire("groundbounce", { f = 1, pos = Vector3(1.1, 0, 0), speed = 28.0 })
		out += "%s: (above 1.2 m, in front of a body)" % cases[row][0]
		var done := 0
		var ticks := [4, 10, 20, 35]
		for k in ticks.size():
			await lab.step(ticks[k] - done - 1); done = ticks[k]
			var img: Image = await lab.image()
			img.resize(480, 270, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(0, 0, 480, 270), Vector2i(k * 480, row * 270))
			var n := _count()
			out += "  t%d %d/%d" % [ticks[k], n[0], n[1]]
			if ticks[k] == 10: (await lab.image()).save_png("res://.snaps/dirt-splash-%s.png" % cases[row][0]); done += 1
		out += "\n"
	sheet.save_png("res://.snaps/dirt-splash.png")
	return out
