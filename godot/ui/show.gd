extends Control
## The big set pieces: announcer lettering and the super name cards. Both run on a clock fed by update(), so they freeze
## with the pause menu and can be stepped frame by frame in tests.

const K := preload("kit.gd")
const R := preload("res://game/roster.gd")
var _shadow := GradientTexture2D.new()
const ENGLISH := { "raikouha": "RAIKOUHA", "gouen": "GOUEN CANNON", "tenrai": "TENRAI SHINMETSU", "jigoku": "JIGOKU OTOSHI", "allin": "ALL IN", "daikin": "DAI ATARI", "kaisho": "LAST MOVEMENT", "shuen": "FINAL CONTRACT" }
const NUMERALS := ["一", "二", "三", "四", "五"]

var reduced := false
var card := {}                       # the running super card, empty when none
var _ann := {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.68), Color(1,1,1,0)])
	ramp.offsets = PackedFloat32Array([0, 0.48, 1])
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	_shadow.gradient = ramp
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.width = 256
	_shadow.height = 128
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(0.5, 0)

## How each line from the game is lettered.
func announce(text: String, sub := "") -> void:
	var a := {t = 0.0, main = text, sub = sub, kanji = "", dur = 1.15, size = 112, y = 0.30}
	if text in ["3", "2", "1"]:
		a.count = int(text); a.dur = 0.75; a.size = 184; a.y = 0.385
	elif text.begins_with("ROUND"):
		a.kanji = "第%s戦" % NUMERALS[clampi(int(text.get_slice(" ", 1)) - 1, 0, 4)]
	elif text == "FIGHT":
		a.kanji = "勝負"; a.dur = 0.85; a.size = 146
	elif text.ends_with("K.O."):
		a.kanji = "一本"; a.dur = 1.9; a.size = 182; a.y = 0.42
	elif text == "TIME" or text == "TIME UP":
		a.main = "TIME UP"; a.kanji = "時間切れ"; a.dur = 1.9
	elif text.contains(" VS "):
		a.kanji = "対決"; a.dur = 2.9; a.size = 91; a.y = 0.77
	elif text.contains("WINS") or text == "DRAW":
		a.kanji = "引分" if text == "DRAW" else "勝者"; a.dur = 2.2; a.y = 0.74
	if sub == "PERFECT": a.sub = "完勝  PERFECT"
	_ann = a
	queue_redraw()

func clear_announce() -> void:
	_ann = {}; queue_redraw()

func clear() -> void:
	_ann = {}; card = {}; queue_redraw()

## Plays only the way out of a card that is still on screen.
func hurry() -> void:
	if not card.is_empty(): card.t = maxf(card.t, card.dur - 0.14)

func cutin(f: int, name: String, title: String, tier: int) -> void:
	var id: String = Core.fighter_ids[f]
	card = { t = 0.0, f = f, id = id, tier = tier, dur = 1.35 if tier >= 2 else 0.95, title = title, english = name.to_upper() if tier >= 2 else ENGLISH.get(name, name.capitalize().to_upper()) }
	queue_redraw()

## Both ultimates at once: one card for the two of them. `f` is the one who answered.
func dual(f: int) -> void:
	_ann = {}
	var sides: Array = []
	for i in 2:
		var id: String = Core.fighter_ids[i]
		sides.append({ id = id, name = K.fighter(id).name, english = R.ULT_NAMES[id], title = R.CHARACTERS[id].ultimate.title })
	card = { t = 0.0, f = f, tier = 2, dur = 1.25, dual = sides }
	queue_redraw()

func update(dt: float) -> void:
	if not _ann.is_empty():
		_ann.t += dt
		if _ann.t >= _ann.dur: _ann = {}
		queue_redraw()
	if not card.is_empty():
		card.t += dt
		if card.t >= card.dur: card = {}
		queue_redraw()

func _draw() -> void:
	if not card.is_empty():
		if card.has("dual"): _draw_dual()
		else: _draw_card()
	if not _ann.is_empty(): _draw_announce()
	draw_set_transform(Vector2.ZERO)

# A soft ink wash stays local to the lettering, leaving the fighters visible.
func _veil(at: Vector2, extent: Vector2, strength: float) -> void:
	draw_texture_rect(_shadow, Rect2(at - extent, extent * 2.0), false, Color(K.COAL, strength))

func _draw_announce() -> void:
	var t: float = _ann.t
	var reveal := smoothstep(0.0, 0.075 if _ann.has("count") else 0.13, t)
	var exit := smoothstep(0.0, 0.17, _ann.dur - t)
	var alpha := minf(reveal, exit)
	var f := K.font("sport", 9)
	var fs: int = _ann.size
	var main: String = _ann.main
	var width := K.width(f, main, fs)
	var zoom := minf(1.0, size.x * 0.80 / width)
	if not reduced: zoom *= 1.0 + 0.10 * (1.0 - reveal) + t * 0.012
	var centre := Vector2(size.x * 0.5, size.y * _ann.y)
	draw_set_transform(centre, 0, Vector2.ONE * zoom)
	_veil(Vector2.ZERO, Vector2(width * 0.82 + 180, fs * 1.12 + 108), 0.79 * alpha)
	if _ann.has("count"):
		_draw_count(main, f, fs, alpha, t)
		return
	var edge := fs * 0.55
	if _ann.kanji != "":
		var jp := K.font("jp", 10)
		var w := K.width(jp, _ann.kanji, 26)
		draw_rect(Rect2(-w * 0.5 - 13, -edge - 42, w + 26, 39), Color(K.CINNABAR, alpha))
		K.text(self, jp, Vector2(5, -edge - 13), _ann.kanji, 26, Color(K.SNOW, alpha), 0, 0)
	var base := Vector2(4, fs * 0.36)
	K.text(self, f, base + Vector2(0, 3), main, fs, Color(K.COAL, 0.58 * alpha), 0, 0)
	K.text(self, f, base, main, fs, Color(K.SNOW, alpha), 0, 0)
	var line := minf(270, width * 0.44) * (1.0 if reduced else smoothstep(0.0, 0.24, t))
	if line > 1: K.plate(self, Rect2(-line * 0.5, edge, line, 5), Color(K.CINNABAR, alpha))
	if _ann.sub != "":
		K.text(self, K.font("menu", 5), Vector2(2, edge + 47), _ann.sub, 30, Color(K.SNOW, alpha), 3, 0, K.COAL)
	draw_set_transform(Vector2.ZERO)

func _draw_count(main: String, f: Font, fs: int, alpha: float, t: float) -> void:
	var ink := Color(K.COAL, alpha)
	var red := Color(K.CINNABAR, alpha)
	var white := Color(K.SNOW, alpha)
	var label := K.font("sport", 5)
	var at := Vector2(0, fs * 0.36)
	var reach := 116.0 * (1.0 if reduced else smoothstep(0.0, 0.12, t))
	K.plate(self, Rect2(-reach, -126, reach * 2.0, 37), ink)
	K.text(self, label, Vector2(3, -99), _ann.sub, 23, white, 0, 0)
	K.text(self, f, at + Vector2(4, 5), main, fs, ink, 4, 0, K.COAL)
	K.text(self, f, at + Vector2(-5, 2), main, fs, red, 0, 0)
	K.text(self, f, at, main, fs, white, 0, 0)
	for i in 3:
		var x := (i - 1) * 58.0
		K.plate(self, Rect2(x - 26, 98, 52, 9), ink)
		if i < _ann.count:
			K.plate(self, Rect2(x - 24, 100, 48, 5), red if i == _ann.count - 1 else white)
	draw_set_transform(Vector2.ZERO)

# Normal and simultaneous supers share the same mirrored title treatment.
func _art(i: int, fighter: String, title: String, english: String, y: float, big: bool) -> void:
	var t: float = card.t
	var a := minf(smoothstep(0.0, 0.12, t), smoothstep(0.0, 0.16, card.dur - t))
	var dir := 1.0 if i == 0 else -1.0
	var al := -1 if i == 0 else 1
	var width := minf(840.0, size.x * 0.45)
	var edge := 61.0 - (0.0 if reduced else (1.0 - a) * 65.0)
	var at := Vector2(edge if i == 0 else size.x - edge, size.y * y)
	draw_set_transform(at)
	_veil(Vector2(dir * width * 0.24, 0), Vector2(width, 235), 0.84 * a)
	var ink := Color(K.SNOW, a)
	var label := fighter + ("   /   ULTIMATE ART" if big else "   /   SUPER ART")
	draw_rect(Rect2(-2, -92, 5, 183), Color(K.CINNABAR, a))
	K.text(self, K.font("menu", 4), Vector2(dir * 27, -66), label, 22, ink, 2, al, K.COAL)
	var jp := K.font("jp", 5)
	var fs := 88 if big else 72
	var fit := minf(1.0, width / maxf(1.0, K.width(jp, title, fs)))
	draw_set_transform(at + Vector2(dir * 24, 0), 0.0, Vector2.ONE * fit)
	K.text(self, jp, Vector2(0, 31), title, fs, ink, 3, al, K.COAL)
	var f := K.font("sport", 5)
	fit = minf(1.0, width / maxf(1.0, K.width(f, english, 35)))
	draw_set_transform(at + Vector2(dir * 27, 87), 0.0, Vector2.ONE * fit)
	K.text(self, f, Vector2.ZERO, english, 35, ink, 2, al, K.COAL)
	draw_set_transform(Vector2.ZERO)

func _draw_dual() -> void:
	for i in 2:
		var side: Dictionary = card.dual[i]
		_art(i, side.name, side.title, side.english, 0.26 if i == 0 else 0.76, true)
	var a := minf(smoothstep(0.0, 0.12, card.t), smoothstep(0.0, 0.14, card.dur - card.t))
	_veil(size * 0.5, Vector2(740, 125), 0.67 * a)
	K.text(self, K.font("sport", 8), size * 0.5 + Vector2(4, 20), "DOUBLE ULTIMATE", 60, Color(K.SNOW, a), 3, 0, K.COAL)

func _draw_card() -> void:
	_art(card.f, K.fighter(card.id).name, card.title, card.english, 0.80, card.tier >= 2)
