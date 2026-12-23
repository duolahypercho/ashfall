extends RefCounted
## Common palette, fonts, fighter metadata and drawing helpers.

const COAL := Color("151518")
const GRAPHITE := Color("2c2b30")
const SNOW := Color("f7f4ee")
const CINNABAR := Color("b70e0a")
const SANS := ["Avenir Next", "Montserrat", "Helvetica Neue", "Segoe UI", "DejaVu Sans"]
const INK := Color("0b0810")
const PAPER := Color("fff6e8")
const GOLD := Color("ffc23d")
const RED := Color("e0151f")
const EMBER := Color("ff7a2a")
const SKEW := 0.364              # tan 20 degrees, the one slant of the whole interface

const IDS: Array[String] = ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const FIGHTERS := {
	raiken = { name = "RAIKEN", title = "STORM FIST", kanji = "雷", main = Color("2fa8ff"), deep = Color("0a3fae"), pale = Color("c9f1ff"), style = "Rushdown", line = "Fast fists and a straight orb. Cancels a blocked string into a dash." },
	enma = { name = "ENMA", title = "CRIMSON ONI", kanji = "鬼", main = Color("ff3a2a"), deep = Color("8e0c16"), pale = Color("ffd98a"), style = "Slow and heavy", line = "The heavy blow swallows one hit. The spear leaves burning ground." },
	gozan = { name = "GOZAN", title = "IRON MOUNTAIN", kanji = "岳", main = Color("a4c43a"), deep = Color("43561a"), pale = Color("eaf5b0"), style = "Grappler", line = "A command throw from 1.6 m and a stone wall that stops shots." },
	kuroha = { name = "KUROHA", title = "BLACK FEATHER", kanji = "鴉", main = Color("9a5cff"), deep = Color("351478"), pale = Color("e2d0ff"), style = "Tricks", line = "Teleports leave a feather clone. One substitution escape a round." },
	seiran = { name = "SEIRAN", title = "GALE FANS", kanji = "嵐", main = Color("35d07a"), deep = Color("0d5c36"), pale = Color("d2ffd8"), style = "Air mobility", line = "A tornado that lifts. The fans send shots back." },
	hisame = { name = "HISAME", title = "WINTER EDGE", kanji = "氷", main = Color("9fd6ff"), deep = Color("2b5c94"), pale = Color("eef9ff"), style = "Longest reach", line = "Naginata, an ice field that slows dashes, a counter stance." },
	wukong = { name = "WUKONG", title = "STAFF KING", kanji = "猿", main = Color("ffbf2e"), deep = Color("9a3a0c"), pale = Color("fff0b8"), style = "Mixups", line = "The staff reaches 3 m. A hair clone repeats the last blow." },
	lingyu = { name = "LINGYU", title = "JADE RIBBON", kanji = "玉", main = Color("3fe0c4"), deep = Color("0f6a62"), pale = Color("e0fff6"), style = "Control", line = "Two qi orbs hang in the air and return on command." },
	hitman = { name = "HITMAN", title = "THE CONTRACT", kanji = "殺", main = Color("d9a45f"), deep = Color("6a3418"), pale = Color("ffe9c9"), style = "Zoner", line = "Rifle and bazooka. Six rounds, then a reload you can punish." },
	jackpot = { name = "JACKPOT", title = "HIGH ROLLER", kanji = "賭", main = Color("ff3fb4"), deep = Color("7c0f62"), pale = Color("ffd0f0"), style = "Gambler", line = "Pays 60 health for three reels: coins, desk, heal or nothing." }
}

static var _fonts := {}
static var _brushes := {}

static func fighter(id: String) -> Dictionary: return FIGHTERS.get(id, FIGHTERS.raiken)

static func _system(names: Array, weight: int, italic: bool) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(names); f.font_weight = weight; f.font_italic = italic
	f.multichannel_signed_distance_field = false
	f.generate_mipmaps = true
	return f

## kind: cond (heavy condensed italic), body (upright condensed), jp (mincho), mono. spacing adds tracking in pixels.
static func font(kind := "cond", spacing := 0) -> Font:
	var key := "%s%d" % [kind, spacing]
	if _fonts.has(key): return _fonts[key]
	var f: Font
	if spacing != 0:
		var v := FontVariation.new(); v.base_font = font(kind); v.spacing_glyph = spacing; f = v
	else:
		match kind:
			"menu": f = _system(SANS, 600, false)
			"plain": f = _system(SANS, 500, false)
			"active": f = _system(SANS, 800, false)
			"sport": f = _system(SANS, 700, true)
			"cond": f = _system(["Avenir Next Condensed", "DIN Condensed", "Arial Narrow", "Helvetica Neue"], 800, true)
			"body": f = _system(["Avenir Next Condensed", "Arial Narrow", "Helvetica Neue"], 600, false)
			"jp": f = _system(["Hiragino Mincho ProN", "Yu Mincho", "Noto Serif CJK JP"], 700, false)
			_: f = _system(["SF Mono", "Menlo", "Monaco"], 500, false)
	_fonts[key] = f
	return f

## Imported once with the UI. Both the close-ups and the grid use these same mipmapped textures.
const PORTRAITS := {
	raiken = preload("white_ash/portraits/raiken.png"),
	enma = preload("white_ash/portraits/enma.png"),
	gozan = preload("white_ash/portraits/gozan.png"),
	kuroha = preload("white_ash/portraits/kuroha.png"),
	seiran = preload("white_ash/portraits/seiran.png"),
	hisame = preload("white_ash/portraits/hisame.png"),
	wukong = preload("white_ash/portraits/wukong.png"),
	lingyu = preload("white_ash/portraits/lingyu.png"),
	hitman = preload("white_ash/portraits/hitman.png"),
	jackpot = preload("white_ash/portraits/jackpot.png"),
}

## Center of each fighter's eyes in their square original. Use this when cropping
## for both aspect ratios, keeping the whole face inside the diagonal edge.
const EYES := {
	raiken = Vector2(0.71, 0.40), enma = Vector2(0.68, 0.45),
	gozan = Vector2(0.73, 0.33), kuroha = Vector2(0.69, 0.42),
	seiran = Vector2(0.70, 0.43), hisame = Vector2(0.68, 0.38),
	wukong = Vector2(0.71, 0.39), lingyu = Vector2(0.68, 0.44),
	hitman = Vector2(0.71, 0.34), jackpot = Vector2(0.69, 0.32)
}

static func portrait_region(id: String, dest: Vector2, coverage: float, thumb := false) -> Rect2:
	var eyes: Vector2 = EYES[id]
	var extent := dest * (coverage / maxf(dest.x, dest.y))
	var origin := eyes - extent * (Vector2(0.56, 0.43) if thumb else Vector2(0.56, 0.44))
	return Rect2(origin.clamp(Vector2.ZERO, Vector2.ONE - extent), extent)

static func width(f: Font, text: String, size: int) -> float: return f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

## Text with an ink outline. pos is the baseline; align -1 left, 0 centred, 1 right.
static func text(ci: CanvasItem, f: Font, pos: Vector2, s: String, size: int, color := PAPER, outline := 0, align := -1, ink := INK) -> float:
	var w := width(f, s, size)
	if align >= 0: pos.x -= w * (0.5 if align == 0 else 1.0)
	if outline > 0: ci.draw_string_outline(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, Color(ink, ink.a * color.a))
	ci.draw_string(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
	return w

## Splits text into lines no wider than max_width.
static func wrap(f: Font, s: String, size: int, max_width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in s.split(" "):
		var t := word if line == "" else line + " " + word
		if line != "" and width(f, t, size) > max_width:
			out.append(line); line = word
		else: line = t
	if line != "": out.append(line)
	return out

## Parallelogram leaning by the common slant. dir +1 leans like "/", -1 like "\".
static func slant(r: Rect2, dir := 1.0) -> PackedVector2Array:
	var k := r.size.y * SKEW * 0.5 * dir
	return PackedVector2Array([r.position + Vector2(k, 0), Vector2(r.end.x + k, r.position.y), r.end - Vector2(k, 0), Vector2(r.position.x - k, r.end.y)])

static func plate(ci: CanvasItem, r: Rect2, color: Color, dir := 1.0) -> void:
	ci.draw_colored_polygon(slant(r, dir), color)

static func edge(ci: CanvasItem, r: Rect2, color: Color, w: float, dir := 1.0) -> void:
	var p := slant(r, dir); p.append(p[0])
	ci.draw_polyline(p, color, w, true)

## Vertex-coloured slanted quad: top colour, bottom colour.
static func shade(ci: CanvasItem, r: Rect2, top: Color, bottom: Color, dir := 1.0) -> void:
	ci.draw_polygon(slant(r, dir), PackedColorArray([top, top, bottom, bottom]))

## A ragged ink brush stroke inside `r`, the same shape for the same seed.
static func brush(ci: CanvasItem, r: Rect2, color: Color, seed_ := 3, streaks := 7) -> void:
	if r.size.x < 2.0 or absf(r.size.y) < 1.0: return
	var b: Dictionary = _brushes.get(seed_ * 100 + streaks, {})
	if b.is_empty():
		var rng := RandomNumberGenerator.new(); rng.seed = seed_ * 7919
		var pts := PackedVector2Array()
		var n := 34
		for i in n + 1:
			var t := i / float(n); var x := 40.0 + t * 920.0
			var swell := minf(1.0, t * 7.0) * (1.0 - maxf(0.0, t - 0.72) * 2.2)
			pts.append(Vector2(x + 26.0, 100.0 - 62.0 * swell - rng.randf() * 17.0))
			pts.append(Vector2(x - 26.0, 100.0 + 58.0 * swell + rng.randf() * 19.0))
		var idx := PackedInt32Array()
		for i in n:
			var a := i * 2
			idx.append_array([a, a + 2, a + 3, a, a + 3, a + 1])
		for i in streaks:
			# dry bristle trails off both ends
			var right := i % 3 != 0; var y := 30.0 + rng.randf() * 140.0; var length := 90.0 + rng.randf() * 260.0
			var x := 1000.0 - length - rng.randf() * 30.0 if right else rng.randf() * 40.0
			var h := 2.0 + rng.randf() * 8.0
			var o := pts.size()
			pts.append_array([Vector2(x, y), Vector2(x + length, y - h), Vector2(x + length * 0.8, y + h * 0.7)])
			idx.append_array([o, o + 1, o + 2])
		b = { pts = pts, idx = idx }
		_brushes[seed_ * 100 + streaks] = b
	var xf := Transform2D(Vector2(r.size.x / 1000.0, 0), Vector2(0, r.size.y / 200.0), r.position)
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), b.idx, xf * (b.pts as PackedVector2Array), PackedColorArray([color]))

## A picture mirrored inside `r`.
static func mirrored(ci: CanvasItem, tex: Texture2D, r: Rect2) -> void:
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), PackedColorArray([Color.WHITE]), PackedVector2Array([Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]), tex)

## Tapered speed lines inside `r`; shift moves them (0..1 wraps).
static func speed_lines(ci: CanvasItem, r: Rect2, color: Color, seed_: int, count: int, shift: float) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = seed_ * 31337
	for i in count:
		var y := r.position.y + rng.randf() * r.size.y; var length := r.size.x * (0.08 + rng.randf() * 0.35)
		var x := r.position.x + fposmod(rng.randf() + shift, 1.0) * (r.size.x + length) - length
		var h := 1.0 + rng.randf() * rng.randf() * 9.0
		ci.draw_colored_polygon(PackedVector2Array([Vector2(x, y), Vector2(x + length, y - h * 0.5), Vector2(x + length, y + h * 0.5)]), color)

static func clamp01(x: float) -> float: return clampf(x, 0.0, 1.0)
static func ease_out(t: float) -> float: return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)
static func ease_in(t: float) -> float: return pow(clampf(t, 0.0, 1.0), 3.0)

## Overshooting pop: from -> 0.9 -> 1.
static func pop(t: float, from := 1.6) -> float:
	if t < 0.07: return from + (0.9 - from) * ease_out(t / 0.07)
	if t < 0.16: return 0.9 + 0.1 * ((t - 0.07) / 0.09)
	return 1.0
