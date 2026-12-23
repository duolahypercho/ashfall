extends RefCounted
## The ruins breaking: real `world:break` from the arena (objects hit in place), seen from the fight camera.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_break.gd

const CELL := Vector2i(640, 360)

func run(lab) -> void:
	var game = Core.mod.game
	await lab.step(30)
	Core.events.emit("match:reset", {})
	game.select(0, "gozan"); game.select(1, "raiken"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.0, meter = 0.0 })
	await lab.step(60)
	var seen := [0, 0]
	var where := [Vector3.ZERO]
	Core.events.on("world:break", func(e): seen[0] += 1; where[0] = e.pos)
	Core.events.on("world:land", func(_e): seen[1] += 1)
	var sheet := Image.create(4 * CELL.x, CELL.y, false, Image.FORMAT_RGB8)
	lab.cam([Vector3(0, 2.6, 11.0), Vector3(0, 1.6, -1.0), 40.0])
	var arena = Core.mod.arena
	if arena.has_method("damage"):
		for x in [-7.0, -3.5, 3.5, 7.0]: arena.damage(Vector3(x, 1.0, -3.5), 2.6, 1.0, Vector3(0.3, 0.2, -1))
	else:
		for kind in ["lantern", "torii", "pillar"]:
			Core.events.emit("world:break", { kind = kind, pos = Vector3(-3.0 if kind == "lantern" else 0.0 if kind == "torii" else 3.0, 1.4, -1.5), size = 0.9, dir = Vector3(0.4, 0.3, 0), power = 0.8 })
	var k := 0
	for n in [3, 10, 20, 50]:
		await lab.step(n)
		var i: Image = await lab.image()
		i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i(k * CELL.x, 0)); k += 1
	sheet.save_png("res://.snaps/energy-break.png")
	print("wrote .snaps/energy-break.png   world:break ", seen[0], "  world:land ", seen[1], "   arena blast: ", arena.has_method("damage"))
