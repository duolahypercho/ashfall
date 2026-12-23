extends RefCounted
## Smoke test against the real game and fighters: computer against computer over several matchups, every signature payload the
## rules really send. Fails on any script or GPU error.
##   python3 tools/lab.py "only=energy,game,fighters" @vfx/energy/test_demo.gd

const PAIRS := [["gozan", "jackpot"], ["hitman", "kuroha"], ["wukong", "lingyu"], ["seiran", "hisame"], ["enma", "raiken"]]

func run(lab) -> void:
	var game = Core.mod.game
	var seen := {}
	Core.events.on("signature", func(e): seen[str(e.id) + " " + str(e.phase)] = true)
	var shot := Image.create(4 * 480, PAIRS.size() * 270, false, Image.FORMAT_RGB8)
	for r in PAIRS.size():
		game.select(0, PAIRS[r][0]); game.select(1, PAIRS[r][1])
		game.set_mode("demo"); game.start()
		for k in 4:
			await lab.step(1)
			Core.view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			await lab.step(420)
			var i: Image = await lab.image()
			i.resize(480, 270, Image.INTERPOLATE_LANCZOS)
			shot.blit_rect(i, Rect2i(0, 0, 480, 270), Vector2i(k * 480, r * 270))
	shot.save_png("res://.snaps/energy-demo.png")
	print("signatures seen: ", seen.keys())
