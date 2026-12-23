extends RefCounted
## The one-bar super of the four that bury their victim, from both sides, in the middle of it.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_supers.gd

const IDS := ["hisame", "hitman", "kuroha", "enma"]
const CELL := Vector2i(640, 360)

func run(lab) -> void:
	var game = Core.mod.game
	await lab.step(30)
	var sheet := Image.create(4 * CELL.x, IDS.size() * CELL.y, false, Image.FORMAT_RGB8)
	var notes: Array = []
	for r in IDS.size():
		var id: String = IDS[r]
		for c in 4:
			var who := 0 if c < 2 else 1
			Core.events.emit("match:reset", {})
			game.select(who, id); game.select(1 - who, "raiken"); game.set_mode("versus")
			await lab.step(3)
			game.skip_intro({ gap = 3.0, meter = 1.5 })
			await lab.step(70)
			var hits := [0]
			var fn := func(e: Dictionary):
				if e.attacker == who: hits[0] += 1
			Core.events.on("hit", fn)
			game.sim.start_super(game.sim.fighters[who])
			var want := 1 if c % 2 == 0 else 3
			var guard := 0
			while hits[0] < want and guard < 200: guard += 1; await lab.step(1)
			if hits[0] < want: notes.append("%s %d: %d hits" % [id, c, hits[0]])
			await lab.step(6)
			var i: Image = await lab.image()
			i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i(c * CELL.x, r * CELL.y))
			await lab.step(120)
	sheet.save_png("res://.snaps/energy-supers.png")
	print("wrote .snaps/energy-supers.png   ", ", ".join(notes))
