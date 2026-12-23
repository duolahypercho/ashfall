extends RefCounted
## One frame at the biggest blow of each ultimate, in the cases test_ult.gd does not show. Columns:
##   short cut vs gozan | short cut vs jackpot | attacker on the right (long) vs gozan | attacker on the right (long) vs jackpot
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_sides.gd          ENERGY_IDS=raiken,enma (a sheet per call)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const CELL := Vector2i(480, 270)

func run(lab) -> void:
	var game = Core.mod.game
	await lab.step(30)
	var ids: Array = IDS
	if OS.get_environment("ENERGY_IDS") != "": ids = Array(OS.get_environment("ENERGY_IDS").split(","))
	var sheet := Image.create(4 * CELL.x, ids.size() * CELL.y, false, Image.FORMAT_RGB8)
	var notes: Array = []
	for r in ids.size():
		var id: String = ids[r]
		for c in 4:
			var right := c >= 2
			var victim: String = "gozan" if c % 2 == 0 else "jackpot"
			var who := 1 if right else 0
			Core.events.emit("match:reset", {})
			game.select(who, id); game.select(1 - who, victim); game.set_mode("versus")
			await lab.step(3)
			game.skip_intro({ gap = 3.4, meter = 3.0 })
			await lab.step(60)
			var sim = game.sim
			if right: sim.fighters[1 - who].hp = 100.0
			var hit := [0.0, -1]
			var fn := func(e: Dictionary):
				if str(e.get("kind", "")) == "super" and e.attacker == who and float(e.power) >= hit[0] - 0.001: hit[0] = float(e.power); hit[1] = 4
			Core.events.on("hit", fn)
			if not sim.start_ultimate(sim.fighters[who]): notes.append("%s %d did not start" % [id, c]); continue
			var img: Image = null
			var guard := 0
			while sim.cine != null and guard < 900:
				guard += 1
				await lab.step(1)
				if hit[1] > 0:
					hit[1] -= 1
					if hit[1] == 0: img = await lab.image()
			if img == null: notes.append("%s %d: no blow seen" % [id, c]); continue
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(c * CELL.x, r * CELL.y))
			hit[0] = 99.0          # this handler stays connected: keep it quiet from now on
			await lab.step(20)
	var name := "energy-ult-sides-%s" % ids[0]
	sheet.save_png("res://.snaps/%s.png" % name)
	print("wrote .snaps/%s.png   %s" % [name, ", ".join(notes)])
