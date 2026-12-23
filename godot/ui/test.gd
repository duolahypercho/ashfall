extends RefCounted
## A full pass through the menus by simulated input: keyboard, gamepad and mouse, then the cost of the interface.
##   GODOT=audio/tools/godot-muted.sh python3 tools/lab.py "only=ui,game,audio size=1920x1080" @ui/test.gd

const Shot := preload("shot.gd")

var lab: Node
var ui: Node
var game: Node
var menus: Control

func _key(code: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new(); e.physical_keycode = code; e.keycode = code; e.pressed = down
		Input.parse_input_event(e)
		await lab.step(2)

func _keys(codes: Array) -> void:
	for c: int in codes: await _key(c)

func _pad(button: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new(); e.button_index = button; e.pressed = down
		Input.parse_input_event(e)
		await lab.step(2)

func _stick(axis: int, value: float) -> void:
	for v in [value, 0.0]:
		var e := InputEventJoypadMotion.new(); e.axis = axis; e.axis_value = v
		Input.parse_input_event(e)
		await lab.step(2)

func _click(at: Vector2) -> void:
	var vp := ui.get_viewport()
	var m := InputEventMouseMotion.new(); m.position = at; m.global_position = at
	vp.push_input(m, true); await lab.step(2)
	for down in [true, false]:
		var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down; e.position = at; e.global_position = at
		vp.push_input(e, true)
		await lab.step(2)

func _click_item(label: String, dx := 0.5) -> void:
	for it: Control in menus.items:
		if it.label == label:
			var r := it.get_global_rect()
			await _click(r.position + Vector2(r.size.x * dx, r.size.y * 0.5)); return
	lab.check(false, "no menu item called " + label)

func _on(screen: String, what: String) -> void:
	lab.check(menus.screen == screen, "%s: expected screen '%s', got '%s'" % [what, screen, menus.screen])

func _item() -> String: return menus.items[menus.focus].label if menus.focus < menus.items.size() else ""

func run(l: Node) -> Variant:
	lab = l; ui = Core.mod.ui; game = Core.mod.game; menus = ui.menus
	var report := {}
	Engine.max_fps = 60
	game.title(); await lab.step(30)
	_on("modes", "start on playable White Ash menu")
	lab.check(_item() == "VS CPU", "initial selection")
	var frame: int = Core.time.frame
	var phase: float = ui.backdrop.phase
	await lab.step(6)
	lab.check(ui.backdrop.visible and ui.backdrop.phase != phase, "menu animation should advance")
	lab.check(Core.time.frame == frame and not Core.screen.visible, "title should park the arena")
	lab.check(Core.view.render_target_update_mode == SubViewport.UPDATE_DISABLED, "title is still drawing the arena")
	await _key(KEY_ESCAPE); _on("title", "back to title")

	# ---- keyboard: title, modes, difficulty, two picks, a match
	await _key(KEY_X); _on("modes", "any key")
	await _keys([KEY_ENTER]); _on("difficulty", "VS CPU")
	await _keys([KEY_DOWN, KEY_ENTER]); _on("select", "difficulty")
	lab.check(ui.settings.get_value("difficulty", -1) == 2, "difficulty not saved")
	await _keys([KEY_ESCAPE]); _on("difficulty", "back from select")
	await _keys([KEY_ENTER])
	await _keys([KEY_HOME])
	menus._set_focus(0, false)
	await _keys([KEY_DOWN, KEY_RIGHT, KEY_RIGHT, KEY_RIGHT, KEY_ENTER])
	lab.check(menus._picks[0] == "hitman" and menus._step == 1, "P1 pick: %s" % [menus._picks])
	await _keys([KEY_K]); lab.check(menus._step == 0, "back to the first pick")
	await _keys([KEY_ENTER])
	menus._set_focus(0, false)
	await _keys([KEY_S, KEY_A, KEY_J])
	await lab.step(5)
	_on("", "after the second pick")
	lab.check(not ui.backdrop.visible and Core.screen.visible, "match should reveal the arena")
	lab.check(Core.time.frame > frame and Core.view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "arena should resume")
	lab.check(Core.fighter_ids[0] == "hitman" and Core.fighter_ids[1] == "jackpot", "fighters are %s" % [Core.fighter_ids])
	lab.check(game.state.phase == "intro" and game.state.mode == "cpu", "match did not start (%s %s)" % [game.state.phase, game.state.mode])
	await lab.step(207)
	for n in [3, 2, 1]:
		lab.check(game.state.phase == "intro" and ui.show_._ann.get("main") == str(n), "count-in %d" % n)
		await lab.step(45)
	lab.check(ui.show_._ann.get("main") == "FIGHT", "fight cue")
	lab.check(game.state.phase == "fight", "no fight after the intro (%s)" % game.state.phase)

	# The counter must survive the frame on which the gameplay combo ends.
	var sample: Dictionary = game.state.duplicate(true)
	sample.players[0].combo = 4
	ui.hud.update(sample, 0.016)
	sample.players[0].combo = 0
	ui.hud.update(sample, 0.5)
	lab.check(ui.hud.sides[0].hits == 4, "last combo vanished immediately")
	ui.hud.update(sample, 1.0)
	lab.check(ui.hud.sides[0].hits == 0, "expired combo still visible")
	ui.hud.reset()

	# ---- pause, move list, settings
	await _key(KEY_ESCAPE); _on("pause", "Esc in a fight")
	lab.check(game.state.paused, "Esc did not pause")
	await _keys([KEY_DOWN, KEY_ENTER]); _on("moves", "pause > move list")
	await _keys([KEY_RIGHT]); lab.check(menus._tab == 1, "tab right")
	await _keys([KEY_ESCAPE]); _on("pause", "back from move list")
	lab.check(game.state.paused, "Esc in a sub menu resumed the fight")
	await _keys([KEY_DOWN, KEY_ENTER]); _on("settings", "pause > settings")
	menus._set_focus(0, false)
	var first: String = Core.toggles.keys()[0]
	var was: bool = Core.toggles[first]
	await _key(KEY_ENTER); lab.check(Core.toggles[first] != was, "toggle %s did not flip" % first)
	await _key(KEY_LEFT); lab.check(Core.toggles[first] == was, "toggle %s did not flip back" % first)
	var checked := 0
	for it: Control in menus.items:
		if it.kind == "toggle" and it.label != "Full screen" and it.label != "HDR output":
			var before: bool = it.getter.call(); it.adjust(1); lab.check(it.getter.call() != before, "setting %s does nothing" % it.label); it.adjust(1); checked += 1
	lab.check(game.sim.short_impacts, "short hit pauses should be enabled by default")
	ui.settings.set_value("short_impacts", false)
	lab.check(not game.sim.short_impacts, "could not restore the original impact timing")
	ui.settings.set_value("short_impacts", true)
	lab.check(game.sim.short_impacts, "could not enable short hit pauses")
	report.switches_checked = checked
	lab.check(checked >= Core.toggles.size() + 3, "only %d switches" % checked)
	for label: String in ["Volume  (M mutes)", "Music", "Sound effects", "Announcer", "Render resolution", "Effect intensity"]:
		for i in menus.items.size():
			if menus.items[i].label == label: menus._set_focus(i, false)
		var before: float = menus.items[menus.focus].getter.call()
		await _key(KEY_LEFT)
		lab.check(menus.items[menus.focus].getter.call() < before, "slider %s does not move" % label)
	await lab.step(30)
	lab.check(absf(Core.quality.render_scale - 0.95) < 0.001, "render scale %.2f" % Core.quality.render_scale)
	lab.check(absf(Core.mod.audio.volume.announcer - 0.95) < 0.001, "announcer slider did not reach the mix")
	lab.check(absf(Core.mod.audio.volume.music - 0.95) < 0.001 and absf(Core.mod.audio.volume.volume - 0.85) < 0.001, "volume did not reach the sound: %s" % [Core.mod.audio.volume])
	Core.quality.render_scale = 1.0
	var saved := ConfigFile.new(); saved.load(ui.settings.path)
	lab.check(absf(saved.get_value("ui", "music", 0.0) - 0.95) < 0.001, "settings were not saved")
	await _keys([KEY_ESCAPE]); _on("pause", "back from settings")
	await _key(KEY_ESCAPE)
	_on("", "Esc on pause"); lab.check(not game.state.paused, "Esc did not resume")

	# ---- the keys that must pass: F1, and a fight that hears the keyboard again
	await _key(KEY_F1); lab.check(ui.perf.shown, "F1 did not open the overlay")
	await _key(KEY_F1); lab.check(not ui.perf.shown, "F1 did not close it")
	var e := InputEventKey.new(); e.physical_keycode = KEY_D; e.pressed = true; Input.parse_input_event(e); await lab.step(2)
	lab.check(game.input.pads[0].held.has("right"), "the fight does not get the keys")
	e = InputEventKey.new(); e.physical_keycode = KEY_D; e.pressed = false; Input.parse_input_event(e); await lab.step(2)

	# ---- result: rematch is the default, then gamepad
	game.sim.fighters[0].wins = 1; game.sim.fighters[1].hp = 0.0; game.state.round = 2
	await lab.step(60 * 9)
	lab.check(game.state.phase == "result", "no result (%s)" % game.state.phase)
	_on("result", "match end")
	lab.check(_item() == "REMATCH", "rematch is not the default: " + _item())
	await _pad(JOY_BUTTON_A); await lab.step(5)
	lab.check(game.state.phase == "intro", "gamepad A did not rematch (%s)" % game.state.phase)
	_on("", "rematch")
	await lab.step(330)

	# gamepad through a pause to the title and back into the select screen
	game.pause(true); await lab.step(5); _on("pause", "paused by the game")
	await _pad(JOY_BUTTON_DPAD_UP); lab.check(_item() == "QUIT TO TITLE", "d-pad wraps: " + _item())
	await _stick(JOY_AXIS_LEFT_Y, -1.0); lab.check(_item() == "CHARACTER SELECT", "stick up: " + _item())
	await _pad(JOY_BUTTON_A); await lab.step(8); _on("select", "pause > character select")
	await _pad(JOY_BUTTON_B); _on("modes", "B leaves the select screen")
	await _pad(JOY_BUTTON_B); _on("title", "B to the title")

	# ---- mouse
	await _click(ui.stage.size * ui.stage.scale * 0.5); _on("modes", "click on the title")
	await _click_item("MOVE LIST"); _on("moves", "click move list")
	await _click_item("CONTROLS"); lab.check(menus._tab == 2, "click on a tab")
	await _click_item("BACK"); _on("modes", "click back")
	await _click_item("SETTINGS"); _on("settings", "click settings")
	for it: Control in menus.items:
		if it.label == "Music":
			var t: Rect2 = it._track()
			await _click(it.global_position + (t.position + Vector2(t.size.x * 0.5, t.size.y * 0.5)) * ui.stage.scale.x)
			lab.check(absf(float(ui.settings.get_value("music", 0.0)) - 0.5) < 0.06, "click on the slider: %s" % ui.settings.get_value("music", 0.0))
	await _click_item("BACK")
	await _click_item("WATCH DEMO"); _on("select", "click watch demo")
	await _click_item("WUKONG"); await _click_item("LINGYU"); await lab.step(5)
	lab.check(Core.fighter_ids[0] == "wukong" and Core.fighter_ids[1] == "lingyu" and game.state.mode == "demo", "mouse picks: %s %s" % [Core.fighter_ids, game.state.mode])
	_on("", "mouse start")

	# ---- the other modes start too
	for row in [["2P VERSUS", "versus"], ["TRAINING", "training"]]:
		game.title(); await lab.step(5)
		await _click_item(row[0]); await _click_item("SEIRAN"); await _click_item("SEIRAN"); await lab.step(5)
		lab.check(game.state.mode == row[1] and game.state.phase != "title", "%s did not start" % row[0])

	# ---- other window shapes
	game.title(); await lab.step(5)
	for size: Vector2i in [Vector2i(1280, 960), Vector2i(2560, 1080)]:
		menus.open_select_from_title()
		await Shot.grab(lab, "shape-%d" % size.x, size)
		menus.root("title")

	# ---- cost: a demo fight with everything the HUD does
	game.set_mode("demo"); game.select(0, "hitman"); game.select(1, "jackpot"); game.skip_intro({ gap = 3.0, meter = 3.0 })
	var update := 0.0; var draw := 0.0; var worst := 0.0; var audio := 0.0; var n := 600
	for k in n:
		await lab.step(1)
		var c: float = ui.cpu_ms + ui.hud.draw_ms
		update += ui.cpu_ms; draw += ui.hud.draw_ms; audio += Core.mod.audio.cpu_ms; worst = maxf(worst, c)
	report.cpu_ms = { ui_update = snappedf(update / n, 0.001), hud_draw = snappedf(draw / n, 0.001), ui_worst = snappedf(worst, 0.001), audio = snappedf(audio / n, 0.001) }
	lab.check((update + draw + audio) / n < 0.3, "ui and audio over 0.3 ms: %s" % [report.cpu_ms])
	return report
