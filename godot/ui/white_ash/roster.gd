extends RefCounted
## Checks every portrait in both the roster and a matchup, including the wide and tall layouts.
const K := preload("../kit.gd")
const Shot := preload("../shot.gd")

func run(lab: Node) -> void:
	var ui: Node = Core.mod.ui
	var menus: Control = ui.menus
	Core.mod.game.title()
	await lab.step(6)
	menus.command("down")
	menus.command("confirm")
	menus.set_device(true)
	await lab.step(20)
	lab.check(menus.screen == "select" and menus.items.size() == K.IDS.size(), "incorrect roster")
	var art := {}
	var size := Vector2i(1920, 1080)
	var win := Core.get_window()
	win.gui_disable_input = true
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_size = size
	await lab.step(18)
	for id in K.IDS:
		var tex: Texture2D = K.PORTRAITS[id]
		lab.check(tex.get_width() >= 1024 and tex.get_width() == tex.get_height(), "portrait resolution " + id)
		lab.check(not art.has(tex.get_rid()), "duplicate portrait " + id)
		art[tex.get_rid()] = true
		for dims in [Vector2(166, 120), Vector2(784, 622), Vector2(1104, 622), Vector2(784, 982)]:
			var r := K.portrait_region(id, dims, 0.78 if dims.x == 166 else 0.93, dims.x == 166)
			var eye: Vector2 = (K.EYES[id] - r.position) / r.size
			lab.check(eye.x > 0.25 and eye.x < 0.79 and eye.y > 0.24 and eye.y < 0.59, "bad crop " + id)
	await Shot.grab(lab, "roster-first", size)
	for i in range(0, K.IDS.size(), 2):
		menus._set_focus(i, false)
		menus.command("confirm")
		menus._set_focus(i + 1, false)
		await lab.step(18)
		lab.check(menus._step == 1 and menus._picks[0] == K.IDS[i] and menus.focus == i + 1, "wrong pair")
		await Shot.grab(lab, "roster-" + K.IDS[i], size)
		menus.command("back")
		await lab.step(3)
	lab.check(menus._step == 0, "return to P1")
	menus._set_focus(4, false)
	menus.command("confirm")
	menus._set_focus(7, false)
	for shape in [Vector2i(1280, 960), Vector2i(1680, 720)]:
		await Shot.grab(lab, "roster-%d" % shape.x, shape)
		lab.check(menus.focus == 7 and menus._picks[0] == "seiran", "resize lost the matchup at %s: %s and %d" % [shape, menus._picks, menus.focus])
	print("Checked ", art.size(), " portrait assets, five pairings and three aspect ratios")
