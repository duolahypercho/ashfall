extends "res://world/arena/shots.gd"
## Matched parallax on/off pictures on a frozen frame, and sheets of a slowly moving camera (look for crawl and sparkle).

func run(lab):
	for c in ["side", "low", "ground"]:
		lab.cam(c); await lab.step(20)
		Core.fixed_dt = 0.000001
		for pom in [true, false]:
			Core.toggles.pom = pom; await lab.step(6)
			await web_snap(lab, "arena-pom-%s-%s" % [c, "on" if pom else "off"])
		Core.toggles.pom = true
		Core.fixed_dt = 1.0 / 60.0
	Core.toggles.taa = false
	for shot in [["arena-move-mid", Vector3(0, 1.7, 7.6), Vector3(0, 1.15, 0), 34.0, [0.3, 0.45, 0.3, 0.3]],
			["arena-move-far", Vector3(0, 3.2, 17), Vector3(0, 2.2, 0), 36.0, [0.55, 0.22, 0.3, 0.3]],
			["arena-move-graze", Vector3(0.6, 0.42, 1.9), Vector3.ZERO, 36.0, [0.3, 0.25, 0.3, 0.3]]]:
		var frames: Array[Image] = []
		for k in 6:
			var off := Vector3(k * 0.004, 0, -k * 0.002)
			lab.cam([shot[1] + off, shot[2] + off, shot[3]]); await lab.step(2 if k else 20)
			var i: Image = await lab.image()
			var c: Array = shot[4]
			frames.append(i.get_region(Rect2i(int(c[0] * i.get_width()), int(c[1] * i.get_height()), int(c[2] * i.get_width()), int(c[3] * i.get_height()))))
		var w := frames[0].get_width(); var h := frames[0].get_height()
		var out := Image.create(w * 3, h * 2, false, Image.FORMAT_RGB8)
		for k in 6: out.blit_rect(frames[k], Rect2i(0, 0, w, h), Vector2i(k % 3 * w, k / 3 * h))
		out.save_png(lab.DIR + shot[0] + ".png")
		# share of pixels that jump strongly while the camera moves by a fraction of a pixel to a few pixels
		var a := frames[0].get_data(); var b := frames[1].get_data(); var jumps := 0
		for p in range(0, a.size(), 3):
			if absi(a[p + 1] - b[p + 1]) > 40: jumps += 1
		print(shot[0], " strong jumps between two frames: %.2f %%" % (300.0 * jumps / a.size()))
