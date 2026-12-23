extends RefCounted
## Deterministic capture of the actual game viewport. Godot Movie Maker
## provides the mix. Stream the root pixels separately to avoid JPEG loss.
const ROUTE := { 84: "down", 138: "down", 192: "down", 270: "up", 324: "up", 378: "up" }

const ROSTER := { 78: "down", 150: "right", 222: "right", 294: "right", 366: "right", 444: "confirm",
	522: "right", 594: "right", 666: "right", 738: "right" }
const SHOWCASE := { 66: "down", 100: "down", 135: "down", 189: "confirm", 258: "confirm", 325: "confirm" }

func run(lab: Node) -> void:
	var game: Node = Core.mod.game
	var ui: Node = Core.mod.ui
	var win := Core.get_window()
	# This take follows scripted menu commands, even when the pointer crosses the lab window.
	win.gui_disable_input = true
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_size = Core.out_size
	var shot: String = lab._opts.get("shot", "menu")
	var path := "res://.snaps/white-ash/"
	if lab._opts.has("take"): path = path.path_join(str(lab._opts.take).get_file()) + "/"
	DirAccess.make_dir_recursive_absolute(path)
	var stream := FileAccess.open(path + shot + ".rgb", FileAccess.WRITE)
	if stream == null:
		lab.check(false, "Unable to open capture stream")
		return
	var fight := shot == "hud"
	var routes := {"showcase": SHOWCASE, "menu": ROUTE, "heroes": ROSTER}
	var route: Dictionary = routes.get(shot, {})
	game.title()
	await lab.step(3)
	if shot == "heroes":
		ui.menus.command("down")
		ui.menus.command("confirm")
	ui.menus.set_device(true)
	await lab.step(25)
	ui.backdrop.phase = 0.0
	var count: int = {"showcase": 1410, "hud": 2400, "heroes": 840}.get(shot, 480)
	if fight:
		# A reproducible close round played by both AIs, including the intro and KO.
		game.set_mode("demo")
		game.select(0, "raiken"); game.select(1, "enma")
		game.sim.rng.state = 163
		for j in 2: game.ai[j].rng.state = 163 * 7919 + 101 * (j + 1)
		game.start()
	var seen := {}
	for i in count:
		if route.has(i): ui.menus.command(route[i])
		if shot == "heroes" and (i == 0 or route.has(i)):
			var id: String = ui.menus.items[ui.menus.focus].id
			print("Portrait ", i, "  ", id)
			seen[id] = true
		if shot == "showcase" and i in [190, 259, 333, 640]: print("Frame ", i, "  ", ui.menus.screen, " / ", game.state.phase, "  ", Core.fighter_ids)
		await lab.step()
		if fight and i % 60 == 0:
			print("Fight ", i, "   ", game.state.phase, "  hp ", game.state.players[0].hp, "/", game.state.players[1].hp, "   score ", Core.mod.audio.score.intensity)
		var image := win.get_texture().get_image()
		if win.use_hdr_2d:
			image.convert(Image.FORMAT_RGBAH)
			image.linear_to_srgb()
		image.convert(Image.FORMAT_RGB8)
		if i == 0:
			print("Capture ", shot, " ", image.get_size(), " / ", count, " frames")
			lab.check(image.get_size() == Core.out_size, "wrong viewport size")
			image.save_png(path + shot + ".png")
		stream.store_buffer(image.get_data())
	stream.close()
	if fight: lab.check(game.state.phase == "ko" and game.state.players[0].wins == 1, "expected a full round ending in a Raiken knockout win")
	if shot == "heroes": lab.check(seen.size() == 10, "did not preview all fighters")
	if shot == "showcase":
		lab.check(game.state.mode == "demo" and game.state.phase == "fight", "menu did not start the match")
		lab.check(Core.fighter_ids[0] == "raiken" and Core.fighter_ids[1] == "enma", "unexpected fighters")
	# The lab drains three Movie Maker frames on quit.
