extends Control
## The answer window: while one fighter charges an ultimate, the other can press theirs and start the double ultimate.
## It lasts 36 ticks, so it is one word, one key and one shrinking bar.

const K := preload("kit.gd")
const U := preload("res://game/ultdata.gd")

var who := -1                        # the player asked, -1 = nobody
var left := 0.0                      # 0..1 of the window

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

## The player who may answer right now, or -1. Only people are asked: the computer presses for itself.
static func asked(game: Node) -> int:
	if game.get("sim") == null: return -1
	var cine: Variant = game.sim.cine
	if cine == null or cine.dual or cine.i >= 0: return -1
	var v: RefCounted = cine.v
	var free: Array = game.sim.get_script().get_script_constant_map().get("ANSWERING", [])
	if v.meter < v.opp().c.get("max_meter", 3.0) - 1e-4 or v.hp <= 0.0 or v.y > 0.01 or not free.has(v.state): return -1
	var mode: String = game.state.mode
	if game.state.phase == "title" or mode == "demo" or (mode == "cpu" and v.i != 0): return -1
	return v.i

func update(game: Node, _dt: float) -> void:
	var now := asked(game)
	if now < 0:
		if who >= 0: who = -1; queue_redraw()
		return
	who = now
	left = K.clamp01(1.0 - float(game.sim.cine.pt) / U.CHARGE)
	queue_redraw()

func _keys() -> Array:
	var out: Array = []
	for row: Dictionary in Core.mod.game.get("controls"):
		if row.action != "ultimate": continue
		out.append(str(row.p1 if who == 0 else row.p2))
		if Input.get_connected_joypads().size() > who: out.append(str(row.pad))
	return out

func _draw() -> void:
	if who < 0: return
	var center := Vector2(size.x * 0.5, size.y * 0.28)
	var keys := _keys()
	var key_font := K.font("active")
	var widths: Array[float] = []
	var heading := K.font("sport", 2)
	var caption := K.font("menu", 3)
	var label := "P%d   /   DOUBLE ULTIMATE" % (who + 1)
	var keys_x := maxf(42.0 + K.width(heading, "ANSWER!", 69), 66.0 + K.width(caption, label, 18)) + 43.0
	var width := keys_x + 57.0
	for key: String in keys:
		var w := maxf(88.0, K.width(key_font, key, 48) + 38.0)
		widths.append(w)
		width += w
	if keys.size() > 1: width += 48.0
	var r := Rect2(center.x - width * 0.5, center.y - 76, width, 152)
	K.plate(self, r.grow(2.0), K.SNOW)
	K.plate(self, r, Color(K.COAL, 0.96))
	K.plate(self, Rect2(r.position, Vector2(11, 152)), K.CINNABAR)
	K.text(self, caption, r.position + Vector2(66, 44), label, 18, K.SNOW)
	K.text(self, heading, r.position + Vector2(42, 111), "ANSWER!", 69, K.SNOW)
	var x := r.position.x + keys_x
	for i in keys.size():
		var tile := Rect2(x, center.y - 45, widths[i], 82)
		K.plate(self, tile, K.SNOW)
		K.text(self, key_font, tile.get_center() + Vector2(0, 17), keys[i], 48, K.COAL, 0, 0)
		x += widths[i]
		if i + 1 < keys.size():
			K.text(self, K.font("menu"), Vector2(x + 24, center.y + 11), "/", 35, K.SNOW, 0, 0)
			x += 48.0
	var bar := Rect2(r.position.x + 29, r.end.y - 17, width - 92, 10)
	K.plate(self, bar, K.SNOW)
	if left > 0.0: K.plate(self, Rect2(bar.position, Vector2(bar.size.x * left, 10)), K.CINNABAR)
