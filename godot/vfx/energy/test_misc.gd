extends RefCounted
## Rifle, bazooka, the extending staff (by button presses) and JACKPOT with a full meter.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_misc.gd

var lab
var game
var sheet: Image

func stand(a: String, b: String, gap := 4.6, meter := 0.0) -> void:
	game.select(0, a); game.select(1, b); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = gap, meter = meter })
	Core.mod.energy.clear(); Core.mod.energy.props.clear()
	await lab.step(70)

func row(r: int, steps: Array, crop := [0.0, 0.0, 1.0, 1.0]) -> void:
	for k in steps.size():
		await lab.step(steps[k])
		var i: Image = await lab.image()
		i = i.get_region(Rect2i(int(crop[0] * i.get_width()), int(crop[1] * i.get_height()), int(crop[2] * i.get_width()), int(crop[3] * i.get_height())))
		i.resize(640, 360, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(i, Rect2i(0, 0, 640, 360), Vector2i(k * 640, r * 360))

func press(action: String, hold := "") -> void:
	if hold != "": game.input.hold(0, hold)
	await lab.step(2)
	game.input.press(0, action)
	await lab.step(3)
	if hold != "": game.input.release(0, hold)

func run(l) -> void:
	lab = l; game = Core.mod.game
	sheet = Image.create(4 * 640, 4 * 360, false, Image.FORMAT_RGB8)
	await lab.step(30)
	await stand("hitman", "raiken")
	await press("projectile")
	await row(0, [6, 2, 2, 3], [0.15, 0.25, 0.7, 0.7])
	await stand("hitman", "raiken", 6.0)
	await press("projectile", "left")
	await row(1, [22, 6, 8, 10], [0.1, 0.2, 0.8, 0.8])
	await stand("wukong", "raiken", 3.2)
	await press("projectile", "down")
	await row(2, [6, 5, 3, 12], [0.15, 0.2, 0.7, 0.7])
	await stand("jackpot", "raiken", 4.0, 3.0)
	await row(3, [10, 30, 30, 30])
	sheet.save_png("res://.snaps/energy-misc.png")
	print("wrote .snaps/energy-misc.png")
