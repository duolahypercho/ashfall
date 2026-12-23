extends RefCounted
## The wall, raised, hit and broken by the rules alone: GOZAN presses down+projectile, RAIKEN shoots it twice.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_wall.gd

var lab
var game
var sheet: Image
var cells := 0

func cell() -> void:
	var i: Image = await lab.image()
	i.resize(640, 360, Image.INTERPOLATE_LANCZOS)
	if cells < 12: sheet.blit_rect(i, Rect2i(0, 0, 640, 360), Vector2i(cells % 4 * 640, cells / 4 * 360))
	cells += 1

func run(l) -> void:
	lab = l; game = Core.mod.game
	sheet = Image.create(4 * 640, 3 * 360, false, Image.FORMAT_RGB8)
	var seen: Array = []
	Core.events.on("signature", func(e): if e.id == "wall": seen.append(e.phase))
	await lab.step(30)
	game.select(0, "gozan"); game.select(1, "raiken"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 6.0, meter = 0.0 })
	await lab.step(70)
	game.input.hold(0, "down"); await lab.step(2); game.input.press(0, "projectile"); await lab.step(4); game.input.release(0, "down")
	await lab.step(24); await cell()
	await lab.step(30); await cell()
	for shot in 3:
		if seen.has("break"): break
		game.input.press(1, "projectile")
		var before := seen.size()
		for i in 90:
			await lab.step(1)
			if seen.size() > before: break
		await lab.step(2); await cell()
		await lab.step(8); await cell()
		await lab.step(14); await cell()
		if seen.has("break"): await lab.step(20); await cell()
		await lab.step(30)
	await lab.step(40); await cell()
	sheet.save_png("res://.snaps/energy-wall-rules.png")
	print("wrote .snaps/energy-wall-rules.png  wall events from the rules: ", seen)
	lab.check(seen.has("hit") and seen.has("break"), "the rules never hit and broke the wall")
