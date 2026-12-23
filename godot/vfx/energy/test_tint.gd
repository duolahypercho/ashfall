extends RefCounted
## What lights and tints each of the ten fighters while standing still, and with the energy module off for comparison.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_tint.gd          ENERGY_METER=0|3 (default 0)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]

func run(lab) -> void:
	var game = Core.mod.game
	var meter := float(OS.get_environment("ENERGY_METER"))
	var sheet := Image.create(5 * 640, 4 * 360, false, Image.FORMAT_RGB8)
	await lab.step(30)
	for i in IDS.size():
		game.select(0, IDS[i]); game.select(1, "raiken" if IDS[i] != "raiken" else "enma")
		game.set_mode("versus")
		await lab.step(3)
		game.skip_intro({ gap = 4.0, meter = meter })
		Core.mod.energy.clear(); Core.mod.energy.props.clear()
		lab.cam([Vector3(0, 1.5, 6.0), Vector3(0, 1.1, 0), 34.0])
		for k in 2:
			Core.toggles.energy = k == 0
			await lab.step(100)
			if k == 0:
				var lights := []
				for l in Core.lights.list:
					if absf(l.pos.x - game.sim.fighters[0].x) < 1.5: lights.append("kind %d  i %.1f  color %s  y %.1f" % [l.kind, l.intensity, l.color, l.pos.y])
				print(IDS[i], "  raw ", Core.fighter_aura[0].w, "  level %.2f" % Core.mod.energy.aura.level[0], "  lights ", lights)
			var img: Image = await lab.image()
			img.resize(640, 360, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(0, 0, 640, 360), Vector2i(i % 5 * 640, (i / 5 * 2 + k) * 360))
	sheet.save_png("res://.snaps/energy-tint-%d.png" % int(meter))
	print("wrote .snaps/energy-tint-%d.png (row pairs: energy on, energy off)" % int(meter))
