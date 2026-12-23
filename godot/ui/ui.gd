extends GameModule
## The interface: a canvas layer above the picture with the HUD, the announcer, the menus and the performance overlay.
## It is designed at 1920x1080 and scaled to the window. It reads game.state and listens to Core.events.

const Backdrop := preload("white_ash/backdrop.gd")
const K := preload("kit.gd")
const Hud := preload("hud.gd")
const Show := preload("show.gd")
const Menus := preload("menus.gd")
const Perf := preload("perf.gd")
const Settings := preload("settings.gd")
const Answer := preload("answer.gd")

const DESIGN := Vector2(1920, 1080)
const NAV := { KEY_UP: "up", KEY_W: "up", KEY_DOWN: "down", KEY_S: "down", KEY_LEFT: "left", KEY_A: "left", KEY_RIGHT: "right", KEY_D: "right",
	KEY_ENTER: "confirm", KEY_KP_ENTER: "confirm", KEY_SPACE: "confirm", KEY_J: "confirm", KEY_KP_1: "confirm", KEY_ESCAPE: "back", KEY_BACKSPACE: "back", KEY_K: "back" }
const PAD := { JOY_BUTTON_A: "confirm", JOY_BUTTON_B: "back", JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down", JOY_BUTTON_DPAD_LEFT: "left", JOY_BUTTON_DPAD_RIGHT: "right" }

var layer: CanvasLayer
var stage: Control
var backdrop: Backdrop
var hud: Control
var show_: Control
var menus: Control
var answer: Control
var perf: Control
var hint: Control
var settings := Settings.new()
var jump_to_select := false
var cpu_ms := 0.0
var _phase := ""
var _paused := false
var _announced: Variant = null
var _result_t := 0.0
var _hint_t := 0.0
var _applied := false
var _stick := ""                     # direction the left stick is held in
var _repeat := 0.0

## Catches input before the game's own handlers: nodes under the main scene hear it first.
class Stage extends Control:
	var owner_: Object
	func _input(event: InputEvent) -> void: owner_.handle(event, self)

func setup() -> void:
	var testing := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("run=") or a.begins_with("script="): testing = true
	settings.load_file(testing)
	layer = CanvasLayer.new(); layer.layer = 10; layer.name = "Ui"
	Core.screen.get_parent().add_child(layer)
	stage = Stage.new(); stage.owner_ = self; stage.mouse_filter = Control.MOUSE_FILTER_IGNORE; stage.name = "Stage"
	layer.add_child(stage)
	backdrop = Backdrop.new(); backdrop.visible = false; stage.add_child(backdrop)
	hud = Hud.new(); stage.add_child(hud)
	show_ = Show.new(); stage.add_child(show_)
	hint = Control.new(); hint.mouse_filter = Control.MOUSE_FILTER_IGNORE; hint.set_anchors_preset(Control.PRESET_FULL_RECT); stage.add_child(hint)
	hint.draw.connect(func():
		var label := "DEMO     /     START   Menu" if menus.pad_hints else "DEMO     /     Esc   Menu     F1   Performance"
		K.text(hint, K.font("menu", 2), Vector2(hint.size.x * 0.5, hint.size.y - 36), label, 18, K.SNOW, 4, 0, K.COAL))
	answer = Answer.new(); stage.add_child(answer)
	perf = Perf.new(); stage.add_child(perf)
	menus = Menus.new(); menus.settings = settings; menus.ui = self; stage.add_child(menus)
	menus.pad_hints = not Input.get_connected_joypads().is_empty()
	perf.move_to_front()
	_layout()
	get_window().size_changed.connect(_layout)
	settings.listeners.append(func(key: String):
		if key == "perf": perf.set_shown(settings.get_value("perf", false))
		elif key == "reduced": _calm())

func ready_late() -> void:
	var ev := Core.events
	ev.on("super:start", func(e: Dictionary):
		if not _live(): return
		if e.get("dual", false): show_.dual(e.f)
		else: show_.cutin(e.f, e.get("name", ""), e.get("title", ""), e.get("tier", 1)))
	ev.on("clash", func(e: Dictionary): if e.get("power", 0.0) >= 1.0 and not e.get("hold", false): show_.hurry())
	ev.on("match:reset", func(_e): show_.clear())
	# the stand-in game never sets state.announce, so letter the match events here
	ev.on("round:start", func(e: Dictionary): if _scripted(): show_.announce("ROUND %d" % e.round))
	ev.on("round:fight", func(_e): if _scripted(): show_.announce("FIGHT"))
	ev.on("round:end", func(e: Dictionary):
		if not _live(): return
		if _scripted(): show_.announce("K.O." if e.get("ko", true) else "TIME")
		if e.get("perfect", false) and e.get("winner", -1) >= 0: hud.callout(e.winner, "PERFECT"))

func _scripted() -> bool: return _live() and not Core.mod.game.has_method("title")

# Only play match callouts over live gameplay.
func _live() -> bool: return Core.mod.game.state.get("phase", "") != "title"

func _layout() -> void:
	if stage == null or not is_inside_tree(): return
	var vis := get_viewport().get_visible_rect().size
	var s := minf(vis.x / DESIGN.x, vis.y / DESIGN.y)
	stage.scale = Vector2(s, s)
	stage.size = vis / s

func _calm() -> void:
	var on: bool = settings.get_value("reduced", false)
	hud.reduced = on; show_.reduced = on

func update(_dt: float, real_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	if not _applied:
		# now every module is listening
		_applied = true
		settings.apply_all(); _calm(); perf.set_shown(settings.get_value("perf", false))
	if not (stage.size * stage.scale.x).is_equal_approx(get_viewport().get_visible_rect().size): _layout()
	var game: Node = Core.mod.game
	var state: Dictionary = game.state
	perf.update(real_dt)
	if state.is_empty(): return

	if state.phase != _phase:
		var was := _phase
		_phase = state.phase; _result_t = 0.0
		if _phase == "title":
			show_.clear(); _announced = state.get("announce")
			if jump_to_select: jump_to_select = false; menus.open_select_from_title()
			else: menus.root("modes")
		elif was == "title" or was == "result": menus.close()
		if _phase == "intro" and was != "fight": hud.reset()
		if _phase == "fight":
			_hint_t = 0.0
			hint.queue_redraw()
		if _phase == "result": show_.clear()

	backdrop.visible = _phase == "title"
	if backdrop.visible:
		backdrop.paper = menus.screen in ["select", "moves", "settings"]
		backdrop.advance(real_dt, hud.reduced)
	Core.menu_only = backdrop.visible

	# a gamepad Start on a title or result screen must not freeze the scene behind it
	if state.paused and (_phase == "title" or _phase == "result"): game.pause(false)
	elif bool(state.paused) != _paused:
		_paused = state.paused
		if _paused: menus.root("pause")
		elif menus.screen != "" and _phase != "title" and _phase != "result": menus.close()

	if _phase == "result" and menus.screen == "":
		_result_t += real_dt
		if _result_t > 0.7: menus.root("result")

	var a: Variant = state.get("announce")
	if not is_same(a, _announced):
		_announced = a
		if a != null and _phase != "title" and _phase != "result": show_.announce(a.text, a.sub)

	var dt := 0.0 if _paused else real_dt
	var in_match := _phase != "title" and _phase != "result"
	hud.visible = in_match and not _paused
	show_.visible = not _paused
	var cine: bool = game.get("sim") != null and game.sim.cine != null
	if hud.cine != cine or hud.cutting != (not show_.card.is_empty()):
		hud.cine = cine; hud.cutting = not show_.card.is_empty(); hud.refresh()
	var want_hint: bool = _phase == "fight" and not _paused and state.mode == "demo" and not cine and show_.card.is_empty() and _hint_t < 3.0
	if want_hint:
		_hint_t += dt
		hint.modulate.a = 1.0 - smoothstep(2.45, 3.0, _hint_t)
	if hint.visible != want_hint: hint.visible = want_hint
	hud.dual = game.get("sim") != null and game.sim.cine != null and game.sim.cine.dual
	if _phase != "title": hud.update(state, dt)
	answer.visible = not _paused
	answer.update(game, dt)
	show_.update(dt)
	menus.update(real_dt)
	_hold_stick(real_dt)
	cpu_ms = lerpf(cpu_ms, (Time.get_ticks_usec() - t0) / 1000.0, 0.08)

# ---- input ------------------------------------------------------------------------------------------------

func handle(event: InputEvent, node: Control) -> void:
	if event is InputEventKey:
		if event.pressed and menus.screen != "": menus.set_device(false)
		if not event.pressed or event.meta_pressed or event.ctrl_pressed or event.alt_pressed: return
		var code: int = event.physical_keycode
		if code == KEY_F1:
			if not event.echo: settings.set_value("perf", not settings.get_value("perf", false))
			node.get_viewport().set_input_as_handled(); return
		if code == KEY_F2 or code == KEY_F3:
			perf.step_view(-1 if code == KEY_F2 else 1)
			node.get_viewport().set_input_as_handled(); return
		# M belongs to the sound, the function and modifier keys to the system
		if menus.screen == "" or code == KEY_M or code in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK] or (code >= KEY_F1 and code <= KEY_F12): return
		node.get_viewport().set_input_as_handled()
		var c: String = NAV.get(code, "")
		if code == KEY_TAB: c = "up" if event.shift_pressed else "down"
		if menus.screen == "title":
			if not event.echo: menus.command("confirm")
			return
		if c == "" or (event.echo and c in ["confirm", "back"]): return
		menus.command(c)
	elif event is InputEventJoypadButton:
		if menus.screen == "" or not event.pressed: return
		menus.set_device(true)
		if menus.screen == "title": menus.command("confirm")
		elif PAD.has(event.button_index): menus.command(PAD[event.button_index])
	elif event is InputEventJoypadMotion and (event.axis == JOY_AXIS_LEFT_X or event.axis == JOY_AXIS_LEFT_Y):
		if menus.screen == "": _stick = ""; return
		var horizontal: bool = event.axis == JOY_AXIS_LEFT_X
		var dir := ""
		if absf(event.axis_value) > 0.6: dir = ("left" if event.axis_value < 0 else "right") if horizontal else ("up" if event.axis_value < 0 else "down")
		if dir == "":
			if _stick in (["left", "right"] if horizontal else ["up", "down"]): _stick = ""
		elif dir != _stick:
			menus.set_device(true)
			_stick = dir; _repeat = 0.35; menus.command(dir)

func _hold_stick(dt: float) -> void:
	if _stick == "" or menus.screen == "": return
	_repeat -= dt
	if _repeat <= 0.0: _repeat = 0.11; menus.command(_stick)

func _exit_tree() -> void:
	settings.cleanup()
	if is_instance_valid(layer): layer.queue_free()
