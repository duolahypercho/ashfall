extends RefCounted
## One weapon blow per fighter from the real rules: two pictures each (contact and after).
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_normals.gd

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const CELL := Vector2i(640, 360)

func run(lab) -> void:
	var game = Core.mod.game
	await lab.step(30)
	var sheet := Image.create(4 * CELL.x, 5 * CELL.y, false, Image.FORMAT_RGB8)
	var missed: Array = []
	for n in IDS.size():
		var id: String = IDS[n]
		Core.events.emit("match:reset", {})
		game.select(0, id); game.select(1, "raiken" if id != "raiken" else "enma"); game.set_mode("versus")
		await lab.step(3)
		game.skip_intro({ gap = 1.3, meter = 0.0 })
		await lab.step(60)
		var got := [false]
		var fn := func(e): if e.attacker == 0 and str(e.get("limb", "")) == "weapon": got[0] = true
		Core.events.on("hit", fn)
		var button := "light" if id in ["enma", "kuroha", "seiran", "hisame", "wukong", "jackpot"] else "heavy"
		if id == "hitman": button = "light"; game.skip_intro({ gap = 0.9, meter = 0.0 }); await lab.step(20)
		game.input.press(0, button)
		var guard := 0
		while not got[0] and guard < 80: guard += 1; await lab.step(1)
		if not got[0]: missed.append(id)
		for k in 2:
			await lab.step(2 if k == 0 else 5)
			var i: Image = await lab.image()
			i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i((n % 2 * 2 + k) * CELL.x, n / 2 * CELL.y))
		await lab.step(50)
	sheet.save_png("res://.snaps/energy-normals.png")
	print("wrote .snaps/energy-normals.png   no weapon hit for: ", missed, "   energy cpu worst %.2f ms" % Core.mod.energy.worst_ms)
