extends Control
## One line of a menu: a button, a switch, a slider or a choice. The menu owns the focus; the mouse only asks for it.

const K := preload("kit.gd")

signal wants_focus
signal pressed

var label := ""
var note := ""
var kind := "button"                 # button, toggle, slider, choice, card, tab
var big := false
var focused := false
var _weight := 0.0
var selected := false                # tabs and cards: the chosen one
var id := ""                         # cards: the fighter
var tags: Array[String] = []         # cards: who picked it
var getter := Callable()
var setter := Callable()
var options: Array = []
var bounds := Vector3(0, 1, 0.05)    # slider: min, max, step
var suffix := Callable()             # slider: value -> text
var action := Callable()
var _drag := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _ready() -> void:
	if kind != "card": texture_filter = TEXTURE_FILTER_LINEAR

func set_focused(on: bool) -> void:
	if focused == on: return
	focused = on; queue_redraw()

func animate_focus(dt: float) -> void:
	var goal := 1.0 if focused else 0.0
	if _weight == goal: return
	_weight = move_toward(_weight, goal, dt * 7.5)
	queue_redraw()

## Left and right on a switch, slider or choice. Returns true when something changed.
func adjust(d: int) -> bool:
	match kind:
		"toggle": setter.call(not getter.call())
		"choice": setter.call(posmod(int(getter.call()) + d, options.size()))
		"slider":
			var v: float = getter.call()
			var n := snappedf(clampf(v + d * bounds.z, bounds.x, bounds.y), bounds.z)
			if is_equal_approx(n, v): return false
			setter.call(n)
		_: return false
	queue_redraw()
	return true

func activate() -> void:
	if kind in ["toggle", "choice"]: adjust(1)
	elif action.is_valid(): action.call()

func _track() -> Rect2: return Rect2(size.x - 300, size.y * 0.5 - 7, 180, 14)

func _set_from(x: float) -> void:
	var t := _track()
	setter.call(snappedf(clampf(bounds.x + (x - t.position.x) / t.size.x * (bounds.y - bounds.x), bounds.x, bounds.y), bounds.z))
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed: _drag = false; return
		accept_event()
		wants_focus.emit()
		if kind == "slider":
			if _track().grow(14).has_point(event.position): _drag = true; _set_from(event.position.x)
		elif kind == "choice" and event.position.x < size.x - 110: adjust(-1); Core.events.emit("ui:move", { back = false })
		else: pressed.emit()
	elif event is InputEventMouseMotion:
		if _drag: _set_from(event.position.x)
		elif not focused and not event.relative.is_zero_approx(): wants_focus.emit()

func _draw() -> void:
	match kind:
		"mode": _mode()
		"card": _card()
		"tab": _tab()
		_: _line()

func _mode() -> void:
	# The focus mark and the label grow about a fixed baseline. Hit targets
	# never move, so a stationary pointer cannot select the neighbouring row.
	var h := size.y * 0.5
	var a := smoothstep(0.0, 1.0, _weight)
	if a > 0.0:
		draw_rect(Rect2(22, h - 37 * a, 3, 74 * a), Color(K.CINNABAR, a))
		draw_rect(Rect2(14 * a - 14, h - 7, 14, 14), Color(K.CINNABAR, a))
	var active := a > 0.5
	var f := K.font("active", 8) if active else K.font("menu", 8)
	var fs := 54 if active else 33
	var magnify := minf(lerpf(33, 54, a), (size.x - 52) * fs / K.width(f, label, fs)) / fs
	draw_set_transform(Vector2(45, h), 0.0, Vector2.ONE * magnify)
	K.text(self, f, Vector2(0, fs * 0.36), label, fs, K.GRAPHITE.lerp(Color("08080a"), a))
	draw_set_transform(Vector2.ZERO)

func _line() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if focused:
		draw_rect(r, Color(K.COAL, 0.91))
		draw_rect(Rect2(-8, 0, 5, size.y), K.CINNABAR)
	else: draw_line(Vector2(0, size.y), size, Color(K.COAL, 0.20), 1)
	var fg := K.SNOW if focused else K.COAL
	var f := K.font("menu", 3 if big else 0)
	var fs := mini(35, int(size.y * (0.52 if big else 0.60)))
	var base := size.y * 0.5 + fs * 0.36
	K.text(self, f, Vector2(20, base), label, fs, fg)
	if note != "": K.text(self, K.font("plain"), Vector2(size.x - 24, size.y * 0.5 + 8), note, 21, Color(fg, 0.85), 0, 1)
	var right := size.x - 24.0
	match kind:
		"toggle":
			var on: bool = getter.call()
			var box := Rect2(right - 67, size.y * 0.5 - 11, 67, 22)
			K.text(self, K.font("menu", 2), Vector2(right, box.end.y - 4), "ON" if on else "OFF", 18, fg, 0, 1)
			draw_rect(Rect2(box.position + Vector2(-4, 6), Vector2(10, 10)), K.CINNABAR if on else Color(fg, 0.28))
		"choice":
			var s: String = str(options[clampi(int(getter.call()), 0, options.size() - 1)])
			K.text(self, f, Vector2(right - 90, base), s, fs, fg, 0, 0)
			K.text(self, f, Vector2(right - 180, base), "‹", fs + 6, fg, 0, 0)
			K.text(self, f, Vector2(right - 8, base), "›", fs + 6, fg, 0, 0)
		"slider":
			var t := _track()
			var v: float = getter.call()
			t.position.y += 4
			t.size.y -= 8
			K.plate(self, t, Color(fg, 0.22))
			var w := t.size.x * K.clamp01((v - bounds.x) / (bounds.y - bounds.x))
			if w > 0.1: K.plate(self, Rect2(t.position, Vector2(w, t.size.y)), K.CINNABAR)
			K.text(self, f, Vector2(right, base), str(suffix.call(v)) if suffix.is_valid() else "%d%%" % roundi(v * 100.0), fs - 2, fg, 0, 1)

func _tab() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), K.COAL if selected else Color(K.COAL, 0.08))
	if focused: draw_rect(Rect2(0, size.y, size.x, 4), K.CINNABAR)
	K.text(self, K.font("menu", 2), Vector2(size.x * 0.5, size.y * 0.5 + 9), label, 23, K.SNOW if selected else K.COAL, 0, 0)

func _card() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if focused: r = r.grow(4)
	draw_rect(r, Color("f1f0ed") if focused else Color("bfbec1"))
	var tex: Texture2D = K.PORTRAITS[id]
	var dest := Rect2(r.position, Vector2(r.size.x, r.size.y - 32))
	var crop := K.portrait_region(id, dest.size, 0.78, true)
	var src := Rect2(crop.position * tex.get_size(), crop.size * tex.get_size())
	draw_texture_rect_region(tex, dest, src, Color.WHITE if focused or not tags.is_empty() else Color("ecebeb"))
	var band := Rect2(r.position.x, r.end.y - 32, r.size.x, 32)
	draw_rect(band, K.CINNABAR if focused else K.COAL)
	K.text(self, K.font("sport", 3), Vector2(band.get_center().x + 1, band.end.y - 9), K.fighter(id).name, 19, K.SNOW, 0, 0)
	for i in tags.size():
		var tag := Rect2(r.position.x + 3 + i * 43, r.position.y + 3, 40, 28)
		draw_rect(tag, K.COAL)
		K.text(self, K.font("menu"), Vector2(tag.get_center().x, tag.end.y - 7), tags[i], 18, K.SNOW, 0, 0)
	if focused: draw_rect(r.grow(1), K.CINNABAR, false, 4.0)
