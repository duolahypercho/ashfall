extends RefCounted
## The smoke fight (lab/smoke.gd) with a measure: how often does soil between the camera and a fighter hide their ankles (6 cm above the
## ground they stand on) or shins (25 cm)? Pictures every 2.5 s.
##   python3 tools/lab.py "size=1280x720 who=enma vs=lingyu" @world/dirt/sight.gd

func _height(h: Image, x: float, z: float) -> float:
	return h.get_pixel(clampi(int((x + 24.0) / 48.0 * 1024.0), 0, 1023), clampi(int((z + 24.0) / 48.0 * 1024.0), 0, 1023)).r

func run(lab: Node) -> String:
	var g: Node = Core.mod.game
	var who := str(lab._opts.get("who", "enma")); var vs := str(lab._opts.get("vs", "lingyu"))
	g.select(0, who); g.select(1, vs); g.skip_intro(); g._ai_on = [true, true]
	var checks := 0; var ankle := 0; var shin := 0; var worst := 0.0; var lip := 0.0
	for i in 900:
		await lab.step(1)
		if i % 150 == 149:
			await lab.snap("sight-%s-%d" % [who, i / 150])
			var t := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, Core.gpu.rd.texture_get_data(Core.tex.height, 0))
			for v in Core.mod.fighters.views:
				var line := "  %d x %.1f eye %s:" % [i / 150, v.global_position.x, Core.camera.global_position.snapped(Vector3.ONE * 0.1)]
				for z: float in [-0.5, 0.0, 0.3, 0.6, 1.0, 1.5, 2.0, 3.0]: line += " %.1f:%+.2f" % [z, _height(t, v.global_position.x, z) - Terrain.base_height(v.global_position.x, z)]
				print(line)
		if i % 20 != 19: continue
		var h := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, Core.gpu.rd.texture_get_data(Core.tex.height, 0))
		var eye := Core.camera.global_position
		if eye.z < 3.0 or eye.y > 2.6: continue                   # cut-ins and ultimate shots frame differently
		for v in Core.mod.fighters.views:
			var p: Vector3 = v.global_position
			if p.y > 0.2: continue
			for dx: float in [-0.25, 0.25]:
				var feet := _height(h, p.x + dx, 0.0)
				checks += 1
				for level: float in [0.06, 0.25]:
					var at := Vector3(p.x + dx, feet + level, 0.0)
					var over := 0.0
					for k in 60:
						var q := at.lerp(eye, (k + 1) / 90.0)
						if q.z < 0.12 or q.z > 3.2: continue
						over = maxf(over, _height(h, q.x, q.z) - q.y)
					if over > 0.005:
						if level < 0.1: ankle += 1; worst = maxf(worst, over)
						else: shin += 1
				for z: float in [0.2, 0.4, 0.6, 0.8, 1.0]: lip = maxf(lip, _height(h, p.x + dx, z) - feet - 0.06 - 0.1 * z)
	return "%s vs %s: ankles hidden in %d of %d looks (worst by %.3f m), shins in %d; highest near lip over the allowed line %.3f m" % [who, vs, ankle, checks, worst, shin, lip]
