extends Control
## Fight HUD: health with delayed damage, guard, names, round pips, timer, meter, ammunition, reels, combo, call-outs
## and the beam clash. Reads game.state, redraws only when something on it changes. Sizes are pixels of the 1080p design.

const K := preload("kit.gd")

class PlayerHud:
	var shown := 1.0; var v := 1.0; var hold := 0.0; var hot := 0.0; var shake := 0.0; var amp := 0.0; var flash := 0.0
	var hits := 0; var damage := 0.0; var hits_t := 9.0; var idle := 9.0
	var call := ""; var call_t := 9.0; var tag: Variant = null
	var reels: Array = []; var reels_stopped := 0; var reels_t := 0.0; var result := ""; var result_t := 9.0
	var reload := 0.0; var reload_dur := 1.0

var reduced := false
var cine := false                    # ultimates are staged like a cutscene: the bars step back
var cutting := false
var _letterbox := false
var _release := 0.0
var dual := false                    # the lock under way is the double ultimate's
var draw_ms := 0.0                    # cost of the parts drawn in the last frame
var _spent := 0.0
var sides := [PlayerHud.new(), PlayerHud.new()]
var _state := {}
var _clash := { show = 0.0, p = 0.5, flip = false, pos = Vector3.ZERO, beat = 9.0, left = 1.0, total = 95 }
var _t := 0.0
var _keys := {}
var _parts := {}
var _ink := ShaderMaterial.new()
var cv: CanvasItem                    # the part being drawn

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_ink.shader = preload("white_ash/grain.gdshader")
	# one canvas item per block of the screen, redrawn only when what it shows changes
	for i in 2:
		_part("top%d" % i, _top.bind(i))
		_part("name%d" % i, _nameplate.bind(i))
		_part("guard%d" % i, _guard.bind(i))
	_part("timer", _timer)
	for i in 2: _part("meter%d" % i, _meter.bind(i))
	for i in 2: _part("extras%d" % i, _extras.bind(i))
	for i in 2: _part("combo%d" % i, _combo.bind(i)); _part("call%d" % i, _call.bind(i))
	_part("clash", _draw_clash)
	var ev := Core.events
	ev.on("signature", _signature)
	ev.on("super:start", func(_e): _letterbox = true; _release = 0.0)
	# Give the black bars a few frames to recede before returning to dark ink.
	ev.on("super:end", func(_e): _release = 0.12)
	ev.on("round:end", func(_e): _release = 0.12)
	ev.on("clash", func(e: Dictionary): if e.get("hold", false): _clash.beat = 0.0)
	ev.on("round:start", func(_e): reset())
	ev.on("match:reset", func(_e): reset())

## Instant refill without a damage trail (new round, mode change).
func reset() -> void:
	sides = [PlayerHud.new(), PlayerHud.new()]
	_clash.show = 0.0
	_letterbox = false
	_release = 0.0
	refresh()

func _part(name: String, paint: Callable) -> void:
	var p := Control.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if name.begins_with("top") or name.begins_with("meter"): p.material = _ink
	p.draw.connect(func():
		if _state.is_empty(): return
		var t0 := Time.get_ticks_usec()
		cv = p; paint.call(); p.draw_set_transform(Vector2.ZERO)
		_spent += (Time.get_ticks_usec() - t0) / 1000.0)
	add_child(p); _parts[name] = p

## Redraws everything.
func refresh() -> void:
	_keys.clear()
	for p: Control in _parts.values(): p.queue_redraw()

func _show(name: String, key: Array) -> void:
	if _keys.get(name) == key: return
	_keys[name] = key; _parts[name].queue_redraw()

func callout(i: int, text: String) -> void:
	sides[i].call = text; sides[i].call_t = 0.0

func _signature(e: Dictionary) -> void:
	var s: PlayerHud = sides[e.f]
	match "%s/%s" % [e.id, e.phase]:
		"reels/start": s.reels = e.get("symbols", []); s.reels_stopped = 0; s.reels_t = 0.0; s.result = ""
		"reels/stop1": s.reels_stopped = 1
		"reels/stop2": s.reels_stopped = 2
		"reels/stop3": s.reels_stopped = 3
		"reels/result":
			s.result = { "coins": "COIN RAIN", "slam": "DESK SLAM", "heal": "HEAL", "dud": "DUD" }.get(e.get("result", ""), "")
			s.result_t = 0.0
		"reload/start": s.reload_dur = e.get("dur", 1.6); s.reload = s.reload_dur
		"reload/done": s.reload = 0.0
		"escape/burst", "escape/substitute": callout(e.f, "ESCAPE")

func update(state: Dictionary, dt: float) -> void:
	_state = state
	if state.is_empty(): return
	_t += dt
	if _release > 0.0:
		_release -= dt
		if _release <= 0.0: _letterbox = false
	draw_ms = _spent; _spent = 0.0
	var tick := int(_t * 12.0)
	_show("timer", [ceili(state.timer), state.round, state.mode, cine, _letterbox, size])
	for i in 2:
		var s: PlayerHud = sides[i]; var p: Dictionary = state.players[i]
		var v: float = K.clamp01(p.hp / maxf(1.0, p.max_hp))
		if v < s.v - 0.0005:
			var loss := s.v - v
			s.hold = 0.55; s.hot = 1.0; s.shake = 0.26; s.flash = 0.14; s.amp = minf(1.0, 0.35 + loss * 7.0)
		if v > s.shown: s.shown = v
		s.v = v
		if s.hold > 0.0: s.hold -= dt
		elif s.shown > v: s.shown = maxf(v, s.shown - dt * (0.22 + (s.shown - v) * 2.2))
		s.hot = maxf(0.0, s.hot - dt * 4.0); s.shake = maxf(0.0, s.shake - dt); s.flash = maxf(0.0, s.flash - dt)
		s.reload = maxf(0.0, s.reload - dt)
		var tag: Variant = p.get("tag")
		if tag != null and tag != s.tag: callout(i, tag.text)
		s.tag = tag
		if s.call_t < 1.2: s.call_t += dt
		if p.combo >= 2:
			if p.combo != s.hits or s.idle > 0.0:
				s.hits = p.combo; s.hits_t = 0.0
			s.damage = p.combo_damage
			s.idle = 0.0
		elif s.idle < 9.0:
			s.idle += dt
			if s.idle >= 1.4: s.hits = 0
		if s.idle < 1.4:
			s.hits_t += dt
		if not s.reels.is_empty():
			s.reels_t += dt; s.result_t += dt
			if s.result != "" and s.result_t > 1.4: s.reels = []
			elif s.reels_t > 3.0 and s.result == "": s.reels = []
		var low: bool = v > 0.0 and v <= 0.25 and not reduced
		_show("name%d" % i, [p.name, p.wins, cine, _letterbox, size])
		_show("guard%d" % i, [roundi(p.get("guard", 100.0) * 8), cine, _letterbox, size])
		_show("top%d" % i, [snappedf(p.hp, 1.0), snappedf(p.get("recover", p.hp), 1.0), snappedf(s.shown, 0.001), s.hot, s.shake, s.flash, p.max_hp, p.get("escape", true), tick if low else 0, cine, size, reduced])
		_show("meter%d" % i, [snappedf(p.meter, 0.005), floori(p.meter + 1e-4), cine or cutting, _letterbox, size])
		var rolling: bool = not s.reels.is_empty() and (s.reels_stopped < 3 or s.result_t < 0.2)
		_show("extras%d" % i, [p.get("ammo", -1), s.reload, s.reels_t if rolling else -1.0, s.reels.is_empty(), s.reels_stopped, s.result, cine, size])
		var showing: bool = s.idle < 1.4 and s.hits >= 2
		_show("combo%d" % i, [showing, s.hits, roundi(s.damage), maxf(0.0, minf(s.idle, 1.3) - 0.9), minf(s.hits_t, 0.2), state.mode, cine, reduced, size])
		var calling: bool = s.call_t < 1.15 and s.call != ""
		_show("call%d" % i, [calling, s.call, s.call_t if calling and (s.call_t < 0.2 or s.call_t > 0.95) else 0.0, state.mode, cine, reduced, size])
	var clash: Variant = state.get("clash")
	if clash != null:
		_clash.show = 1.0; _clash.p = clash.p; _clash.flip = clash.flip; _clash.pos = clash.pos; _clash.total = clash.get("dur", 95)
		_clash.left = K.clamp01(1.0 - clash.t / float(_clash.total)); _clash.beat += dt
	elif _clash.show > 0.0: _clash.show = maxf(0.0, _clash.show - dt * 2.5)
	_show("clash", [_clash.show, _t if _clash.show > 0.0 else 0.0, size])

## Everything is drawn for the left side; the right side is mirrored by position, not by scale, so that text reads.
func _x(i: int, x: float, w := 0.0) -> float: return x if i == 0 else size.x - x - w
func _rect(i: int, x: float, y: float, w: float, h: float) -> Rect2: return Rect2(_x(i, x, w), y, w, h)

# Clip both parallel edges at the same fraction so even a pixel of life
# fits the bezel, and a full bar always reaches both inner corners.
func _life(i: int, edge: float, portion: float, color: Color) -> void:
	var f := K.clamp01(portion)
	if f < 0.0001: return
	var a := _x(i, 52)
	var b := _x(i, 72)
	cv.draw_colored_polygon(PackedVector2Array([
		Vector2(a, 61), Vector2(lerpf(a, _x(i, edge - 12), f), 61),
		Vector2(lerpf(b, _x(i, edge - 32), f), 81), Vector2(b, 81)]), color)

func _top(i: int) -> void:
	if cine: return
	var s: PlayerHud = sides[i]
	var p: Dictionary = _state.players[i]
	var end := size.x * 0.5 - 110.0
	var low := s.v > 0.0 and s.v <= 0.25
	var shake := Vector2.ZERO
	if s.shake > 0.0 and not reduced:
		var n := int(s.shake * 60.0)
		shake = Vector2(3 if n % 2 else -3, 2 * (n % 3 - 1)) * (s.shake / 0.26) * s.amp
	cv.draw_set_transform(shake)
	var shell := PackedVector2Array([Vector2(_x(i, 46), 59), Vector2(_x(i, end), 59),
		Vector2(_x(i, end - 24), 83), Vector2(_x(i, 70), 83)])
	cv.draw_colored_polygon(shell, K.COAL)
	shell.append(shell[0])
	cv.draw_polyline(shell, Color(K.SNOW, 0.62), 1.2, true)
	_life(i, end, 1.0, Color("29282b"))
	var recover: float = p.get("recover", p.hp) / maxf(1.0, p.max_hp)
	if recover > s.v: _life(i, end, recover, Color("957c78"))
	if s.shown > s.v:
		_life(i, end, s.shown, K.CINNABAR.lerp(K.SNOW, 0.50 * s.hot if not reduced else 0.0))
	var paper := Color("f7efe3")
	if low: paper = Color("eeab98") if reduced else paper.lerp(Color("ee8878"), 0.5 + 0.25 * sin(_t * 5.0))
	if not reduced and s.flash > 0.0: paper = paper.lerp(Color.WHITE, s.flash / 0.14)
	_life(i, end, s.v, paper)
	# The red tip is the once-per-round escape. It goes dark when spent.
	var tip := PackedVector2Array([Vector2(_x(i, end - 2), 60), Vector2(_x(i, end - 24), 82),
		Vector2(_x(i, end - 31), 82), Vector2(_x(i, end - 9), 60)])
	cv.draw_colored_polygon(tip, K.CINNABAR if p.get("escape", true) else Color("646165"))
	cv.draw_set_transform(Vector2.ZERO)

func _nameplate(i: int) -> void:
	if cine: return
	var p: Dictionary = _state.players[i]
	var ink := K.SNOW if _letterbox else K.COAL
	var al := -1 if i == 0 else 1
	var w := K.text(cv, K.font("sport", 9), Vector2(_x(i, 64), 43), p.name.to_upper(), 30, ink, 2, al, K.COAL if _letterbox else Color(K.SNOW, 0.72))
	for k in 2:
		var at := Vector2(_x(i, 64 + w + 32 + k * 32), 33)
		var diamond := PackedVector2Array([at + Vector2.UP * 8, at + Vector2.RIGHT * 8,
			at + Vector2.DOWN * 8, at + Vector2.LEFT * 8, at + Vector2.UP * 8])
		var won: bool = p.wins > k
		if won: cv.draw_colored_polygon(diamond.slice(0, 4), K.CINNABAR)
		cv.draw_polyline(diamond, Color(K.SNOW, 0.55), 4, true)
		cv.draw_polyline(diamond, K.CINNABAR if won else ink, 2, true)

func _guard(i: int) -> void:
	if cine: return
	var p: Dictionary = _state.players[i]
	var ink := K.SNOW if _letterbox else K.COAL
	var dir := 1.0 if i == 0 else -1.0
	var guard := K.clamp01(p.get("guard", 100.0) / 100.0)
	var length := size.x * 0.5 - 320.0
	var line := Vector2(_x(i, 168), 94)
	var at_end := line + Vector2(length * dir, 0)
	if not _letterbox: cv.draw_line(line, at_end, Color(K.SNOW, 0.46), 5)
	cv.draw_line(line, at_end, Color(ink, 0.42), 3)
	if guard > 0.0: cv.draw_line(line, line.lerp(at_end, guard), K.CINNABAR if guard < 0.35 else ink, 3.0)
	for k in 5:
		var at := line.lerp(at_end, (k + 1) / 6.0)
		cv.draw_line(at, at + Vector2(-2 * dir, 7), ink, 3.0, true)

func _timer() -> void:
	if cine: return
	var cx := size.x * 0.5
	var training: bool = _state.mode == "training"
	var time := "∞" if training else "%02d" % maxi(0, ceili(_state.timer))
	var urgent: bool = not training and _state.timer <= 10
	var ink := K.SNOW if _letterbox else K.COAL
	if _letterbox: cv.draw_set_transform(Vector2(cx, 0), 0.0, Vector2.ONE * 0.84); cx = 0
	K.text(cv, K.font("sport"), Vector2(cx - 3, 81), time, 91, K.CINNABAR if urgent else ink, 2, 0, K.COAL if _letterbox else Color(K.SNOW, 0.82))
	K.plate(cv, Rect2(cx - 30, 91, 60, 5), K.CINNABAR)
	var tag := "TRAINING" if training else "ROUND %d" % _state.round
	K.text(cv, K.font("sport", 6), Vector2(cx + 3, 124), tag, 18, ink, 2, 0, K.COAL if _letterbox else Color(K.SNOW, 0.87))

func _meter(i: int) -> void:
	if cine or cutting: return
	var dir := 1.0 if i == 0 else -1.0
	var y := size.y - 64.0
	var m: float = clampf(_state.players[i].meter, 0.0, 3.0)
	var full := floori(m + 1e-4)
	K.text(cv, K.font("sport"), Vector2(_x(i, 76), y + 27), str(full), 70, K.SNOW, 4, 0, K.COAL)
	var base := _rect(i, 116, y, 258, 27)
	K.plate(cv, base, K.COAL, dir)
	K.edge(cv, base, Color(K.SNOW, 0.8), 1.5, dir)
	for k in 3:
		var seg := _rect(i, 120 + k * 84, y + 3, 80, 21)
		K.plate(cv, seg, Color("2c2b2e"), dir)
		var part := K.clamp01(m - k)
		if part < 0.001: continue
		var fill := _rect(i, 120 + k * 84, y + 3, 80 * part, 21)
		K.shade(cv, fill, K.SNOW, Color("f1e5d5") if part >= 1.0 else Color("c2afa1"), dir)
	K.plate(cv, _rect(i, 370, y + 1, 5, 25), K.CINNABAR, dir)

# The special counters have their own space above the stock meter.
func _extras(i: int) -> void:
	if cine: return
	var s: PlayerHud = sides[i]; var p: Dictionary = _state.players[i]
	var dir := 1.0 if i == 0 else -1.0
	var y := size.y - 174.0
	var ammo: int = p.get("ammo", -1)
	if ammo >= 0:
		K.plate(cv, _rect(i, 160, y, 250, 40), Color(K.INK, 0.96), dir)
		if ammo == 0 or s.reload > 0.0:
			var done := K.clamp01(1.0 - s.reload / s.reload_dur)
			var bar := _rect(i, 176, y + 26, 218, 7)
			cv.draw_rect(bar, Color("3b2a22"))
			cv.draw_rect(Rect2(bar.position, Vector2(bar.size.x * done, bar.size.y)), K.EMBER)
			K.text(cv, K.font("cond", 4), Vector2(bar.get_center().x, y + 22), "RELOADING", 22, K.PAPER, 0, 0)
		else:
			for k in 6:
				var r := _rect(i, 182 + k * 36, y + 7, 14, 27)
				var on := k < ammo
				var c := Color("f0c27a") if on else Color("3a2f38")
				cv.draw_rect(Rect2(r.position + Vector2(0, 10), Vector2(14, 17)), c)
				cv.draw_colored_polygon(PackedVector2Array([r.position + Vector2(1, 10), r.position + Vector2(7, 0), r.position + Vector2(13, 10)]), Color("d9d2c8") if on else c)
				cv.draw_rect(Rect2(r.position + Vector2(-1, 24), Vector2(16, 3)), c.darkened(0.35))
	if not s.reels.is_empty():
		var box := _rect(i, 160, y, 246, 84)
		K.plate(cv, box.grow(4), K.INK, dir)
		K.plate(cv, box, K.CINNABAR, dir)
		for k in 3:
			var cell := _rect(i, 176 + k * 74 if i == 0 else 176 + (2 - k) * 74, y + 8, 68, 68)
			var stopped: bool = s.reels_stopped > k
			cv.draw_rect(cell, K.PAPER if stopped else Color("cfc8c2"))
			if stopped: _symbol(s.reels[k], cell.get_center(), 1.0)
			else:
				var all := ["coin", "desk", "heart", "skull"]
				var roll := fmod(s.reels_t * 11.0 + k * 1.3, 4.0)
				_symbol(all[int(roll) % 4], cell.get_center() + Vector2(0, fmod(roll, 1.0) * 30.0 - 15.0), 0.75)
			cv.draw_rect(cell, K.INK, false, 3.0)
		if s.result != "":
			var k := K.pop(s.result_t, 1.5)
			var col: Color = Color("9b92a0") if s.result == "DUD" else (Color("7fe39a") if s.result == "HEAL" else K.GOLD)
			cv.draw_set_transform(Vector2(_x(i, 430), y + 42), 0.0, Vector2(k, k))
			K.text(cv, K.font("sport", 3), Vector2(0, 11), s.result, 30, col, 6, -1 if i == 0 else 1)
			cv.draw_set_transform(Vector2.ZERO)

func _symbol(name: String, c: Vector2, k: float) -> void:
	match name:
		"coin":
			cv.draw_circle(c, 23 * k, K.INK); cv.draw_circle(c, 20 * k, K.GOLD); cv.draw_circle(c, 13 * k, Color("ffe58a"))
			cv.draw_rect(Rect2(c - Vector2(3, 10) * k, Vector2(6, 20) * k), Color("c9801a"))
		"desk":
			for r: Rect2 in [Rect2(-25, -14, 50, 10), Rect2(-21, -4, 7, 24), Rect2(14, -4, 7, 24), Rect2(-4, -4, 17, 14)]:
				cv.draw_rect(Rect2(c + r.position * k, r.size * k).grow(2), K.INK); cv.draw_rect(Rect2(c + r.position * k, r.size * k), Color("b4642a"))
		"heart":
			var pts := PackedVector2Array()
			for n in 32:
				var a := n / 32.0 * TAU
				pts.append(c + Vector2(16.0 * pow(sin(a), 3.0), -(13.0 * cos(a) - 5.0 * cos(2 * a) - 2.0 * cos(3 * a) - cos(4 * a))) * 1.45 * k)
			cv.draw_colored_polygon(pts, Color("e0153f")); pts.append(pts[0]); cv.draw_polyline(pts, K.INK, 3.0, true)
		_:
			cv.draw_circle(c + Vector2(0, -4) * k, 19 * k, K.INK)
			cv.draw_rect(Rect2(c + Vector2(-11, 6) * k, Vector2(22, 17) * k), K.INK)
			for x in [-8.0, 8.0]: cv.draw_circle(c + Vector2(x, -4) * k, 5.5 * k, K.PAPER)
			for x in [-5.0, 2.0]: cv.draw_rect(Rect2(c + Vector2(x, 14) * k, Vector2(3, 9) * k), K.PAPER)

func _combo(i: int) -> void:
	var s: PlayerHud = sides[i]
	if cine or s.idle >= 1.25 or s.hits < 2: return
	var opacity := 1.0 - smoothstep(0.9, 1.25, s.idle)
	var dir := 1.0 if i == 0 else -1.0
	var al := -1 if i == 0 else 1
	var x := _x(i, 55) - dir * (1.0 - opacity) * 24.0
	var f := K.font("sport")
	var scale_ := 1.0 if reduced else K.pop(s.hits_t, 1.16)
	cv.draw_rect(Rect2(x - 1.5, 124, 3, 74), Color(K.CINNABAR, opacity))
	cv.draw_set_transform(Vector2(x + dir * 15, 157), 0.0, Vector2.ONE * scale_)
	var w := K.text(cv, f, Vector2(0, 29), str(s.hits), 79, Color(K.CINNABAR, opacity), 2, al, K.SNOW)
	cv.draw_set_transform(Vector2.ZERO)
	K.text(cv, K.font("sport", 8), Vector2(x + dir * (32 + w), 176), "HITS", 25, Color(K.COAL, opacity), 2, al, K.SNOW)
	if _state.mode == "training":
		var details := "%d DAMAGE" % roundi(s.damage)
		K.text(cv, K.font("sport", 3), Vector2(x + dir * 15, 221), details, 18, Color(K.COAL, opacity), 3, al, K.SNOW)

func _call(i: int) -> void:
	var s: PlayerHud = sides[i]
	if cine or s.call_t >= 1.15 or s.call == "": return
	var out := smoothstep(0.95, 1.15, s.call_t)
	var opacity := smoothstep(0.0, 0.09, s.call_t) * (1.0 - out)
	var dir := 1.0 if i == 0 else -1.0
	var f := K.font("sport", 4)
	var w := K.width(f, s.call, 23) + 46.0
	var r := _rect(i, 55, 247 if _state.mode == "training" else 217, w, 38)
	if not reduced: r.position.x -= dir * (1.0 - opacity) * 26.0
	K.plate(cv, r, Color(K.COAL, opacity * 0.91), dir)
	K.plate(cv, Rect2(r.position.x if i == 0 else r.end.x - 6, r.position.y, 6, r.size.y), Color(K.CINNABAR, opacity), dir)
	K.text(cv, f, r.get_center() + Vector2(2, 8), s.call, 23, Color(K.SNOW, opacity), 0, 0)

# a bar split where the beams meet, and the beat at the meeting point itself
func _draw_clash() -> void:
	if _clash.show <= 0.0: return
	var a: float = _clash.show
	var F0 := K.fighter(_state.players[0].id); var F1 := K.fighter(_state.players[1].id)
	var left: Color = F1.main if _clash.flip else F0.main
	var right: Color = F0.main if _clash.flip else F1.main
	var split: float = (1.0 - _clash.p) if _clash.flip else _clash.p

	var cam := Core.camera
	if cam and not cam.is_position_behind(_clash.pos):
		var at: Vector2 = cam.unproject_position(_clash.pos) / Vector2(Core.size) * size
		var beat: float = _clash.beat
		var kick := 1.0 - K.clamp01(beat / 0.12)
		# the ring that closes is the time left; the flash is the beat
		cv.draw_arc(at, 72.0, 0, TAU, 64, Color(K.INK, 0.6 * a), 14.0, true)
		cv.draw_arc(at, 72.0, -PI / 2, -PI / 2 + TAU * _clash.left, 64, Color(K.SNOW, a), 8.0, true)
		cv.draw_arc(at, 72.0 + 40.0 * K.clamp01(beat / 0.12), 0, TAU, 64, Color(K.PAPER, a * kick * (0.5 if reduced else 1.0)), 6.0, true)
		cv.draw_line(at + Vector2(0, -96), at + Vector2(0, -74), Color(K.PAPER, a), 5.0)
		cv.draw_set_transform(at + Vector2(0, -120), 0.0, Vector2.ONE * (1.0 + 0.3 * kick))
		K.text(cv, K.font("jp"), Vector2(0, 12), "激突", 34, Color(K.SNOW, a), 5, 0, K.COAL)
		cv.draw_set_transform(Vector2.ZERO)

	var w := 700.0
	var x := size.x * 0.5 - w * 0.5
	var y := size.y - 190.0
	var bar := Rect2(x, y, w, 28)
	K.plate(cv, bar.grow(5), Color(K.COAL, a))
	K.plate(cv, bar.grow(2), Color(K.SNOW, a))
	K.plate(cv, bar, Color(right, a))
	K.plate(cv, Rect2(x, y, w * split, 28), Color(left, a))
	K.plate(cv, Rect2(x + w * split - 5, y - 6, 10, 40), Color(K.PAPER, a))
	cv.draw_line(Vector2(size.x * 0.5, y - 2), Vector2(size.x * 0.5, y + 30), Color(K.INK, 0.55 * a), 3.0)
	var demo: bool = _state.mode == "demo"
	K.text(cv, K.font("sport", 3), Vector2(size.x * 0.5, y - 22), ("DOUBLE ULTIMATE" if dual else "BEAM CLASH") if demo else "MASH ATTACK!", 43, Color(K.SNOW, a), 6, 0, K.COAL)
	if demo: return
	for i in 2:
		if i == 1 and _state.mode != "versus": continue
		var right_side: bool = (i == 1) != _clash.flip
		var keys: Array = ["J", "K", "L"] if i == 0 else ["1", "2", "3"]
		for k in 3:
			var cx := (x + w - 100 + k * 36) if right_side else (x + 6 + k * 36)
			cv.draw_rect(Rect2(cx - 3, y - 61, 34, 38), Color(K.INK, a))
			cv.draw_rect(Rect2(cx, y - 58, 28, 30), Color(K.PAPER, a))
			K.text(cv, K.font("active"), Vector2(cx + 14, y - 34), keys[k], 24, Color(K.COAL, a), 0, 0)
