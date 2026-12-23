extends Control
## Title, modes, difficulty, character select, pause, move list, settings, result. One navigation model for keyboard,
## mouse and gamepad: a list of items, up and down move, left and right adjust, confirm, back.

const K := preload("kit.gd")
const Item := preload("item.gd")

const DIFFICULTIES := ["EASY", "NORMAL", "HARD", "ONI"]
const NOTES := ["Slow to react, rarely guards", "A fair fight", "Punishes mistakes", "No mercy"]
const TOGGLES := {
	gi = "Global illumination", ssgi = "Screen-space GI", vsm = "Virtual shadow maps", contact = "Contact shadows", fog = "Volumetric light", pom = "Parallax ground",
	dirt = "Dirt physics", particles = "Smoke and particles", energy = "Energy effects", bloom = "Bloom", motion_blur = "Motion blur", taa = "Temporal AA", screen_fx = "Screen effects"
}
const GRID := 5

var screen := ""
var pad_hints := false
var items: Array = []
var focus := 0
var settings: RefCounted
var ui: GameModule
var _stack: Array = []
var _back_item: Control
# character select
var _mode := "cpu"
var _picks := ["", ""]
var _step := 0
var _tab := 0
var _age := 0.0
var _cards := 0
var _arrival := 1.0
var _prefetch_delay := 0.0
var _loading := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(_on_resize)

func _on_resize() -> void:
	if screen == "": return
	var current := focus
	_rebuild()
	if screen == "select":
		_set_focus(current, false)
		_arrival = 1.0

func game() -> Node: return Core.mod.game

# ---- framework ------------------------------------------------------------------------------------------

func _prepare(first := "", second := "") -> bool:
	var fighters: Node = Core.mod.fighters
	return not fighters.has_method("prepare_selection") or fighters.prepare_selection(first, second)

func _leave_select() -> void:
	if screen != "select": return
	_loading = false
	_prefetch_delay = 0.0
	_prepare()

func open(name: String, push := true, keep := 0) -> void:
	if name != "select": _leave_select()
	if push and screen != "" and screen != name: _stack.append([screen, focus])
	screen = name
	for c in get_children(): remove_child(c); c.queue_free()
	items = []; focus = 0; _back_item = null; _age = 0.0; _cards = 0
	mouse_filter = Control.MOUSE_FILTER_STOP if name in ["title", "modes", "difficulty"] else Control.MOUSE_FILTER_IGNORE
	call("_screen_" + name)
	if name == "difficulty": keep = settings.get_value("difficulty", 1)
	elif name == "select": keep = maxi(0, K.IDS.find(_picks[_step] if _picks[_step] != "" else Core.fighter_ids[_step]))
	_set_focus(clampi(keep, 0, maxi(0, items.size() - 1)), false)
	queue_redraw()

func _rebuild() -> void: open(screen, false, focus)

## Root screens are entered fresh, without a way back to whatever was shown before.
func root(name: String) -> void:
	_leave_select()
	_stack = []; screen = ""
	open(name, false)

func close() -> void:
	if screen == "": return
	_leave_select()
	screen = ""; _stack = []; items = []
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in get_children(): remove_child(c); c.queue_free()
	queue_redraw()

func back() -> void:
	if _loading:
		_sound(true)
		_loading = false
		_picks[1] = ""
		_prepare(_picks[0])
		queue_redraw()
		return
	if screen == "select" and _step == 1:
		_prepare(_picks[0])
		_sound(true); _picks[1] = ""; _step = 0; _rebuild(); return
	if not _stack.is_empty():
		var prev: Array = _stack.pop_back()
		_sound(true); open(prev[0], false, prev[1])
	elif screen == "pause": Core.events.emit("ui:confirm", {}); resume()
	elif screen == "modes": _sound(true); open("title", false)

func _sound(is_back := false) -> void: Core.events.emit("ui:move", { back = is_back })

func _set_focus(i: int, sound := true) -> void:
	if items.is_empty() or (_loading and sound): return
	i = posmod(i, items.size())
	if screen == "select" and (i != focus or _age == 0.0):
		_arrival = 1.0 if ui.hud.reduced else 0.0
		_prefetch_delay = 0.2
	if sound and i != focus: _sound()
	if focus < items.size(): items[focus].set_focused(false)
	focus = i
	items[i].set_focused(true)
	if screen == "select": queue_redraw()
	if screen in ["modes", "difficulty"]:
		if _age == 0.0: items[i].animate_focus(1.0)
		if screen == "difficulty": queue_redraw()

func _add(label: String, rect: Rect2, o := {}) -> Control:
	var it: Control = Item.new()
	it.label = label
	for k in o: it.set(k, o[k])
	add_child(it)
	it.position = rect.position; it.size = rect.size
	var index := items.size()
	items.append(it)
	it.wants_focus.connect(func(): _set_focus(index))
	it.pressed.connect(func():
		if _loading: return
		_set_focus(index, false); confirm())
	return it

func confirm() -> void:
	if _loading: return
	if screen == "title": _title_start(); return
	if focus >= items.size(): return
	var it: Control = items[focus]
	if it.kind in ["toggle", "choice"]:
		Core.events.emit("ui:confirm", {}); it.adjust(1)
	elif it.kind == "slider": return
	else:
		Core.events.emit("ui:confirm", {}); it.activate()
	queue_redraw()

## up, down, left, right, confirm, back
func command(c: String) -> void:
	if screen == "": return
	if screen == "title": _title_start(); return
	match c:
		"confirm": confirm()
		"back": back()
		"up", "down":
			var d := -1 if c == "up" else 1
			if screen == "select": _set_focus(focus + d * GRID)
			else: _set_focus(focus + d)
		"left", "right":
			var d := -1 if c == "left" else 1
			if screen == "select": _set_focus(focus - focus % GRID + posmod(focus % GRID + d, GRID))
			elif screen == "moves": _set_tab(_tab + d)
			elif focus < items.size() and items[focus].adjust(d): _sound()

# ---- what the items do ----------------------------------------------------------------------------------

func _title_start() -> void:
	Core.events.emit("ui:confirm", {}); open("modes", false)

func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return
	if screen == "title":
		accept_event()
		_title_start()
		return
	if screen not in ["modes", "difficulty"]: return
	var pos: Vector2 = event.position - _origin()
	if Rect2(1390, 935, 216, 80).has_point(pos): accept_event(); confirm()
	elif Rect2(1620, 935, 213, 80).has_point(pos): accept_event(); back()

func resume() -> void:
	if game().has_method("pause"): game().pause(false)
	close()

func quit_to_title() -> void:
	var g := game()
	close()
	g.pause(false)
	if g.has_method("title"): g.title()
	else: g.set_mode("demo"); g.start()

func _choose(mode: String) -> void:
	_mode = mode; _picks = ["", ""]; _step = 0
	open("difficulty" if mode == "cpu" else "select")

func _pick(id: String) -> void:
	_picks[_step] = id
	if _step == 0:
		_prepare(id)
		_step = 1; _rebuild()
	elif _prepare(_picks[0], _picks[1]):
		start_match()
	else:
		_prefetch_delay = 0.0
		_loading = true
		queue_redraw()

func start_match() -> void:
	var g := game()
	g.set_mode(_mode); g.set_difficulty(settings.get_value("difficulty", 1))
	# start() already resets both fighters. Preserve models in unchanged slots.
	if g.has_method("select"):
		for i in 2:
			if Core.fighter_ids[i] != _picks[i]: g.select(i, _picks[i])
	close()
	g.start()

func _rematch() -> void:
	close()
	game().start()

func _to_select() -> void:
	var g := game()
	_mode = g.state.mode; _picks = ["", ""]; _step = 0
	g.pause(false)
	if g.has_method("title"): g.title()
	# title() is noticed by the interface next frame and opens the title screen: go on from there
	ui.jump_to_select = true
	close()

func open_select_from_title() -> void:
	root("modes"); open("select")

# ---- screens --------------------------------------------------------------------------------------------

func _list(rows: Array, at: Vector2, w := 610.0, h := 72.0) -> void:
	var y := at.y
	for i in rows.size():
		var row: Array = rows[i]
		var small: bool = row.size() > 3 and row[3]
		var rh := h * 0.72 if small else h
		var it := _add(row[0], Rect2(at.x, y, w * (0.72 if small else 1.0), rh), { note = row[1], big = true })
		it.action = row[2]
		y += rh + 12.0

func _screen_title() -> void: pass

func _origin() -> Vector2:
	return (size - Vector2(1920, 1080)) * 0.5

func _option(label: String, cy: float, action: Callable) -> void:
	var it := _add(label, Rect2(_origin() + Vector2(1355, cy - 30), Vector2(540, 60)), { kind = "mode" })
	it.action = action

func _screen_modes() -> void:
	_option("VS CPU", 368, _choose.bind("cpu"))
	_option("2P VERSUS", 442, _choose.bind("versus"))
	_option("TRAINING", 503, _choose.bind("training"))
	_option("WATCH DEMO", 564, _choose.bind("demo"))
	_option("MOVE LIST", 673, open.bind("moves"))
	_option("SETTINGS", 737, open.bind("settings"))
	_option("QUIT GAME", 798, func(): Core.quit_game())

func _screen_difficulty() -> void:
	for i in DIFFICULTIES.size():
		_option(DIFFICULTIES[i], 445 + 74 * i, func(): settings.set_value("difficulty", i); open("select"))

func _screen_select() -> void:
	var w := 166.0; var h := 152.0; var gap := 14.0
	var x0 := size.x * 0.5 - (GRID * w + (GRID - 1) * gap) * 0.5
	var y0 := size.y - 2 * h - gap - 106.0
	for i in K.IDS.size():
		var id: String = K.IDS[i]
		var tags: Array[String] = []
		if _picks[0] == id: tags.append("P1")
		if _picks[1] == id: tags.append("P2")
		var it := _add(K.fighter(id).name, Rect2(x0 + (i % GRID) * (w + gap), y0 + (i / GRID) * (h + gap), w, h), { kind = "card", id = id, tags = tags })
		it.action = _pick.bind(id)
	_cards = items.size()

func _screen_pause() -> void:
	_list([
		["RESUME", "", resume], ["MOVE LIST", "", open.bind("moves")], ["SETTINGS", "", open.bind("settings")],
		["CHARACTER SELECT", "", _to_select], ["QUIT TO TITLE", "", quit_to_title]
	], Vector2(120, 330), 620, 78)

func _screen_result() -> void:
	_list([["REMATCH", "", _rematch], ["CHARACTER SELECT", "", _to_select], ["TITLE", "", quit_to_title]], Vector2(120, 690), 560, 76)

func _set_tab(i: int) -> void:
	_tab = posmod(i, 3); _sound()
	for k in 3: items[k].selected = k == _tab; items[k].queue_redraw()
	_set_focus(_tab, false)
	queue_redraw()

func _panel() -> Rect2: return Rect2(size.x * 0.5 - 720, size.y * 0.5 - 516, 1440, 976)

func _screen_moves() -> void:
	var p := _panel()
	var x := p.position.x + 70
	for i in 3:
		var id: String = Core.fighter_ids[i] if i < 2 else ""
		var it := _add(("P%d  %s" % [i + 1, K.fighter(id).name]) if i < 2 else "CONTROLS", Rect2(x + i * 300, p.position.y + 150, 280, 54), { kind = "tab", id = id, selected = i == _tab })
		it.action = _set_tab.bind(i)
	_back_item = _add("BACK", Rect2(p.end.x - 320, p.end.y - 82, 240, 56), { big = true })
	_back_item.action = back

func _screen_settings() -> void:
	var p := _panel()
	var left := p.position.x + 66; var right := p.position.x + 748
	var y := p.position.y + 196.0
	var S := settings
	var pitch := minf(46.0, 661.0 / (Core.toggles.size() + 1))
	var toggle := func(label: String, at: Vector2, get_: Callable, set_: Callable) -> void:
		_add(label, Rect2(at, Vector2(624, pitch - 3.0 if at.x == left else 42.0)), { kind = "toggle", getter = get_, setter = set_ })
	var slider := func(label: String, at: Vector2, key: String, bounds: Vector3, fallback: float, fmt := Callable()) -> void:
		_add(label, Rect2(at, Vector2(624, 42)), { kind = "slider", bounds = bounds, suffix = fmt, getter = func(): return S.get_value(key, fallback), setter = func(v): S.set_value(key, v) })
	for key: String in Core.toggles:
		toggle.call(TOGGLES.get(key, key.capitalize()), Vector2(left, y), func(): return Core.toggles[key], func(v): S.set_toggle(key, v))
		y += pitch
	toggle.call("HDR output", Vector2(left, y), func(): return S.hdr_on(), func(v): S.set_value("hdr", v))
	y = p.position.y + 196.0
	slider.call("Volume  (M mutes)", Vector2(right, y), "volume", Vector3(0, 1, 0.05), 0.9); y += 46
	slider.call("Music", Vector2(right, y), "music", Vector3(0, 1, 0.05), 1.0); y += 46
	slider.call("Sound effects", Vector2(right, y), "sfx", Vector3(0, 1, 0.05), 1.0); y += 46
	slider.call("Announcer", Vector2(right, y), "announcer", Vector3(0, 1, 0.05), 1.0); y += 100
	slider.call("Render resolution", Vector2(right, y), "scale", Vector3(0.5, 1, 0.05), Core.quality.render_scale); y += 46
	toggle.call("Auto resolution (10 ms target)", Vector2(right, y), func(): return Core.quality.auto, func(v): S.set_value("auto", v)); y += 46
	toggle.call("Full screen", Vector2(right, y), func(): return S.get_value("fullscreen", false), func(v): S.set_value("fullscreen", v)); y += 100
	slider.call("Effect intensity", Vector2(right, y), "fx", Vector3(0, 1, 0.05), 1.0, func(v: float): return "40% cap" if S.get_value("reduced", false) and v > 0.4 else "%d%%" % roundi(v * 100.0)); y += 46
	toggle.call("Reduced flashing", Vector2(right, y), func(): return S.get_value("reduced", false), func(v): S.set_value("reduced", v)); y += 46
	toggle.call("Short hit pauses", Vector2(right, y), func(): return S.get_value("short_impacts", true), func(v): S.set_value("short_impacts", v)); y += 46
	_add("CPU strength", Rect2(right, y, 624, 42), { kind = "choice", options = DIFFICULTIES, getter = func(): return S.get_value("difficulty", 1), setter = func(v): S.set_value("difficulty", v) }); y += 46
	toggle.call("Performance overlay  (F1)", Vector2(right, y), func(): return S.get_value("perf", false), func(v): S.set_value("perf", v))
	_back_item = _add("BACK", Rect2(p.end.x - 320, p.end.y - 82, 240, 56), { big = true })
	_back_item.action = back

# ---- painting -------------------------------------------------------------------------------------------

func _shade_left(width: float) -> void:
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(width * 0.87, 0), Vector2(width * 0.69, size.y), Vector2(0, size.y)]), Color("e8e6e1"))
	draw_line(Vector2(width * 0.87, 0), Vector2(width * 0.69, size.y), K.CINNABAR, 4.0, true)

func set_device(pad: bool) -> void:
	if pad_hints == pad: return
	pad_hints = pad
	queue_redraw()

func _prompt(at: Vector2, button: String, label: String) -> void:
	var f := K.font("menu", 1)
	if pad_hints:
		draw_arc(at, 21, 0, TAU, 48, K.GRAPHITE, 2.5, true)
		K.text(self, K.font("active"), at + Vector2(0, 10), button, 28, K.GRAPHITE, 0, 0)
	else:
		var w := K.width(f, button, 21) + 18
		draw_rect(Rect2(at + Vector2(-22,-19), Vector2(w, 38)), K.GRAPHITE, false, 2.0, true)
		K.text(self, f, at + Vector2(-12, 8), button, 21, K.GRAPHITE)
		at.x += w - 44
	K.text(self, f, at + Vector2(43, 10), label, 28, K.GRAPHITE)

func _main_hints() -> void:
	var home := _origin()
	_prompt(home + Vector2(1428, 976), "A" if pad_hints else "Enter", "Select")
	_prompt(home + Vector2(1654 if pad_hints else 1684, 976), "B" if pad_hints else "Esc", "Back")

func _header(title: String, kanji: String, at: Vector2, fs := 82) -> void:
	draw_rect(Rect2(at.x - 24, at.y - fs * 0.76, 5, fs * 0.79), K.CINNABAR)
	var w := K.text(self, K.font("sport", 4), at, title, fs, K.COAL)
	K.text(self, K.font("jp", 6), at + Vector2(w + 29, -3), kanji, int(fs * 0.38), K.CINNABAR)

func _hints(extra := "") -> void:
	var parts := [["D-pad" if pad_hints else "↑ ↓", "Select"]]
	if extra != "": parts.append(["← →", extra])
	parts.append_array([["A" if pad_hints else "Enter", "Confirm"], ["B" if pad_hints else "Esc", "Back"]])
	if _loading: parts = [["B" if pad_hints else "Esc", "Cancel"]]
	var x := 70.0
	var y := size.y - 23.0
	if screen in ["moves", "settings"] and game().state.phase != "title": draw_rect(Rect2(52, y - 33, 822, 47), Color("edece9"))
	var f := K.font("menu")
	for p: Array in parts:
		var w := K.width(f, p[0], 18) + 22.0
		draw_rect(Rect2(x, y - 22, w, 29), K.COAL, false, 1.5, true)
		K.text(self, f, Vector2(x + 11, y), p[0], 18, K.COAL)
		x += w + 11
		x += K.text(self, f, Vector2(x, y), p[1], 19, K.COAL) + 33

func _draw() -> void:
	match screen:
		"title":
			_prompt(_origin() + Vector2(1430, 952), "A" if pad_hints else "Enter", "Start")
		"modes": _main_hints()
		"difficulty":
			var home := _origin()
			K.text(self, K.font("menu", 5), home + Vector2(1400, 368), "CPU STRENGTH", 26, K.CINNABAR)
			K.text(self, K.font("menu"), home + Vector2(1400, 765), NOTES[focus], 25, K.GRAPHITE)
			_main_hints()
		"select": _paint_select()
		"pause":
			draw_rect(Rect2(Vector2.ZERO, size), Color(K.INK, 0.6))
			_shade_left(1150)
			_header("PAUSE", "一時停止", Vector2(120, 240))
			_hints()
		"moves": _paint_moves()
		"settings": _paint_settings()
		"result": _paint_result()

## Cut the inner edges of the two portraits in opposite directions.
## The right fighter looks left. Names and the controls stay unmirrored.
func _paint_rival(id: String, side: int, height: float, tint: Color, pending: bool) -> void:
	var width := size.x * 0.5 - 176.0
	var edge := 102.0
	var bound := PackedVector2Array([Vector2.ZERO, Vector2(width - edge, 0), Vector2(width, height), Vector2(0, height)])
	var enter := pow(1.0 - _arrival, 3.0) if _step == side else 0.0
	var dims := Vector2(width, height)
	var region := K.portrait_region(id, dims, 0.93 - 0.035 * enter)
	var uv := PackedVector2Array()
	for k in bound.size():
		uv.append(region.position + bound[k] / dims * region.size)
		if side == 1: bound[k].x = size.x - bound[k].x
	var shade := Color("d5d3d2") if pending else Color.WHITE
	draw_polygon(bound, PackedColorArray([shade]), uv, K.PORTRAITS[id])
	draw_line(bound[1], bound[2], tint, 3.0, true)
	draw_line(bound[3], bound[2], tint, 5.0)
	var inset := Vector2(9.0 if side == 0 else -9.0, 0)
	draw_line(bound[1] + inset, bound[2] + inset, Color(tint, 0.48), 1.0, true)

func _paint_select() -> void:
	var mid := size.x * 0.5
	var height := size.y - 458.0
	var hovered: String = K.IDS[focus] if focus < _cards else K.IDS[0]
	var ids := [_picks[0], _picks[1]]
	ids[_step] = hovered
	if ids[1] == "": ids[1] = Core.fighter_ids[1]
	var mode := {"cpu": "VS CPU   /   " + DIFFICULTIES[settings.get_value("difficulty", 1)], "versus": "2P VERSUS", "training": "TRAINING", "demo": "WATCH DEMO"}
	var who := "PLAYER 1" if _step == 0 else ("PLAYER 2" if _mode == "versus" else "OPPONENT")
	if _mode == "demo": who = "FIRST FIGHTER" if _step == 0 else "SECOND FIGHTER"
	if _loading: who = "LOADING" if ui.hud.reduced else "LOADING" + ".".repeat(1 + int(_age * 4.0) % 3)
	K.text(self, K.font("menu", 5), Vector2(mid, 63), mode.get(_mode, ""), 23, K.CINNABAR, 0, 0)
	K.text(self, K.font("sport", 4), Vector2(mid, 141), "FIGHTER SELECT", 48, K.COAL, 0, 0)
	K.plate(self, Rect2(mid - 49, 167, 98, 4), K.CINNABAR)
	K.text(self, K.font("jp", 12), Vector2(mid + 6, 211), "闘士選択", 24, K.GRAPHITE, 0, 0)
	for i in 2:
		var p := K.fighter(ids[i])
		var al := -1 if i == 0 else 1
		var x := 54.0 if i == 0 else size.x - 54.0
		var picking: bool = _step == i
		var pending: bool = i > _step
		var tint := K.CINNABAR if picking else K.GRAPHITE
		_paint_rival(ids[i], i, height, tint, pending)
		var slot := "P1" if i == 0 else ("CPU" if _mode == "cpu" else "P2")
		K.text(self, K.font("menu", 4), Vector2(x, height + 66), slot + "   /   " + p.title, 20, tint, 0, al)
		var f := K.font("sport", 3)
		var fs := mini(74, int(412 * 74 / K.width(f, p.name, 74)))
		K.text(self, f, Vector2(x, height + 158), p.name, fs, K.COAL, 0, al)
		K.text(self, K.font("menu", 4), Vector2(x, height + 212), p.style.to_upper(), 22, K.CINNABAR, 0, al)
		var y := height + 260.0
		for line in K.wrap(K.font("plain"), p.line, 23, 406):
			K.text(self, K.font("plain"), Vector2(x, y), line, 23, K.COAL, 0, al)
			y += 32.0
	K.text(self, K.font("sport"), Vector2(mid - 5, height * 0.56 + 89), "VS", 133, K.COAL, 0, 0)
	K.text(self, K.font("menu", 4), Vector2(mid + 2, height - 16), who, 23, K.CINNABAR, 0, 0)
	_hints()

func _paper_panel() -> Rect2:
	# Away from the title the paused arena stays behind the paper.
	if game().state.phase != "title": draw_rect(Rect2(Vector2.ZERO, size), Color(K.COAL, 0.80))
	var p := _panel()
	draw_rect(p, Color("edece9"))
	draw_rect(Rect2(p.position, Vector2(p.size.x, 4)), K.CINNABAR)
	return p

func _paint_moves() -> void:
	var p := _paper_panel()
	_header("MOVE LIST", "技表", p.position + Vector2(76, 104), 72)
	var g := game()
	var x := p.position.x + 76
	var y := p.position.y + 254.0
	var f := K.font("plain"); var bold := K.font("menu")
	var controls := _tab == 2
	var rows: Array = []
	if controls: rows = g.get("controls") if g.get("controls") != null else []
	elif g.get("moves") != null: rows = g.get("moves")[_tab]
	var cols := [0.0, 560.0, 750.0, 940.0] if controls else [0.0, 330.0, 570.0, 720.0]
	var heads := ["Action", "Player 1", "Player 2", "Gamepad"] if controls else ["Move", "Input (P1)", "Type", "Notes"]
	for i in 4: K.text(self, K.font("menu", 3), Vector2(x + cols[i], y), heads[i].to_upper(), 20, K.CINNABAR)
	draw_line(Vector2(x, y + 10), Vector2(p.end.x - 76, y + 10), K.COAL, 2.0)
	y += 36.0
	if rows.is_empty(): K.text(self, f, Vector2(x, y + 20), "No move list available.", 26, K.COAL)
	if not controls: rows = _close_and_far(rows)
	var rh := minf(31.0, (p.end.y - 100 - y) / maxf(1.0, rows.size()))
	for m: Dictionary in rows:
		var by := y + rh * 0.45
		if controls:
			K.text(self, bold, Vector2(x, by), m.label, 21, K.COAL)
			var k := 1
			for key in ["p1", "p2", "pad"]: _keycap(Vector2(x + cols[k], by), m.get(key, "")); k += 1
		else:
			var c: Color = K.CINNABAR if m.kind in ["ultimate", "super", "signature"] else K.COAL
			var fs := mini(21, int(306 * 21 / maxf(1, K.width(bold, m.name, 21))))
			K.text(self, bold, Vector2(x, by), m.name, fs, c)
			_keycap(Vector2(x + cols[1], by), m.input)
			K.text(self, K.font("menu", 1), Vector2(x + cols[2], by), str(m.kind).to_upper(), 16, Color(K.COAL, 0.82))
			var note: String = m.get("note", "")
			var fs_note := mini(20, int(556 * 20 / maxf(1, K.width(f, note, 20))))
			K.text(self, f, Vector2(x + cols[3], by), note, fs_note, K.COAL)
		draw_line(Vector2(x, y + rh * 0.68), Vector2(p.end.x - 76, y + rh * 0.68), Color(K.COAL, 0.18), 1.0)
		y += rh
	_hints("Tab")

# "close move / far move" in the roster's name of the lights becomes a row each, with the distance that chooses
func _close_and_far(rows: Array) -> Array:
	var out: Array = []
	for m: Dictionary in rows:
		var names: PackedStringArray = str(m.name).split(" / ")
		if m.kind == "light" and names.size() == 2:
			out.append({ name = names[0], input = m.input, kind = m.kind, note = "close: the opponent within 1.25 m" })
			out.append({ name = names[1], input = m.input, kind = m.kind, note = "far: beyond 1.25 m" })
		else: out.append(m)
	return out

func _keycap(at: Vector2, s: String) -> void:
	if s == "": return
	var f := K.font("menu")
	var fs := mini(17, int(156 * 17 / maxf(1, K.width(f, s, 17))))
	var w := K.width(f, s, fs) + 16.0
	draw_rect(Rect2(at.x, at.y - 19, w, 24), Color(K.COAL, 0.085))
	K.text(self, f, Vector2(at.x + 8, at.y - 1), s, fs, K.COAL)

func _paint_settings() -> void:
	var p := _paper_panel()
	_header("SETTINGS", "設定", p.position + Vector2(76, 104), 72)
	var head := func(s: String, x: float, y: float) -> void:
		K.text(self, K.font("menu", 4), Vector2(x, y), s, 23, K.CINNABAR)
		draw_line(Vector2(x, y + 8), Vector2(x + 624, y + 8), Color(K.COAL, 0.63), 2.0)
	var y := p.position.y + 180.0
	head.call("GRAPHICS", p.position.x + 66, y)
	head.call("SOUND", p.position.x + 748, y)
	head.call("DISPLAY", p.position.x + 748, y + 46 * 4 + 54)
	head.call("COMFORT AND PLAY", p.position.x + 748, y + 46 * 7 + 108)
	var post: Variant = Core.mod.get("post")
	var able := DisplayServer.window_is_hdr_output_supported()
	var on: bool = post != null and post.get("hdr") == true
	var status := "HDR enabled" if on else ("HDR available   /   SDR selected" if able else "Standard dynamic range (SDR)")
	K.text(self, K.font("menu"), Vector2(p.position.x + 70, p.end.y - 40), status, 20, K.GRAPHITE)
	K.text(self, K.font("menu"), Vector2(p.position.x + 748, p.end.y - 40), "%d × %d" % [Core.size.x, Core.size.y], 20, K.GRAPHITE)
	_hints("Change")

func _paint_result() -> void:
	_shade_left(1190)
	var g := game()
	var a: Dictionary = g.state.players[0]; var b: Dictionary = g.state.players[1]
	var win := -1 if a.wins == b.wins else (0 if a.wins > b.wins else 1)
	_header("DRAW" if win < 0 else "VICTORY", "引分" if win < 0 else "勝", Vector2(132, 205), 73)
	var victor := K.fighter(g.state.players[maxi(win, 0)].id)
	if win >= 0:
		K.text(self, K.font("jp"), Vector2(532, 566), victor.kanji, 335, Color(K.COAL, 0.085))
		K.text(self, K.font("menu", 6), Vector2(130, 325), victor.title, 22, K.CINNABAR)
		K.text(self, K.font("sport"), Vector2(119, 462), victor.name, 122, K.COAL)
	var x := 132.0
	x += K.text(self, K.font("menu", 3), Vector2(x, 563), a.name, 28, K.COAL) + 26
	x += K.text(self, K.font("sport"), Vector2(x, 571), "%d   –   %d" % [a.wins, b.wins], 52, K.CINNABAR) + 26
	K.text(self, K.font("menu", 3), Vector2(x, 563), b.name, 28, K.COAL)
	_hints()

func update(dt: float) -> void:
	if screen == "": return
	_age += dt
	if _loading:
		if Core.mod.fighters.selection_ready():
			start_match()
			return
		if not ui.hud.reduced and int(_age * 4.0) != int((_age - dt) * 4.0): queue_redraw()
	elif screen == "select" and _prefetch_delay > 0.0:
		_prefetch_delay = maxf(0.0, _prefetch_delay - dt)
		if _prefetch_delay == 0.0 and focus < _cards:
			if _step == 0: _prepare(K.IDS[focus])
			else: _prepare(_picks[0], K.IDS[focus])
	if screen == "select" and _arrival < 1.0:
		_arrival = 1.0 if ui.hud.reduced else minf(1.0, _arrival + dt / 0.24)
		queue_redraw()
	if screen in ["modes", "difficulty"]:
		for it: Control in items: it.animate_focus(1.0 if ui.hud.reduced else dt)
