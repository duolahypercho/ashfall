extends Control
## Performance overlay (F1) and debug view switcher (F2 / F3). Costs nothing while hidden.

const K := preload("kit.gd")
const BUDGET := 10.0
const VIEWS := 13
const SAMPLES := 120

var shown := false
var _history: Array[float] = []
var _holds: Array[bool] = []
var _intervals: Array[float] = []
var _sample_time := 0
var _timer := 0.0
var _frames := 0
var _last := 0
var _fps := 0.0
var _rows: Array = []
var _gpu := 0.0
var _own_timing := false
var _view := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func set_shown(on: bool) -> void:
	if on == shown: return
	shown = on
	RenderingServer.viewport_set_measure_render_time(get_window().get_viewport_rid(), on)
	if on:
		_own_timing = not Core.gpu.timing
		Core.gpu.timing = true
		_frames = 0; _timer = 0.0; _sample_time = 0; _fps = 0.0
		_history.clear(); _holds.clear(); _intervals.clear()
	elif _own_timing: Core.gpu.timing = false
	queue_redraw()

func step_view(d: int) -> void:
	Core.debug_view = posmod(Core.debug_view + d, VIEWS)

func update(dt: float) -> void:
	if Core.debug_view != _view: _view = Core.debug_view; queue_redraw()
	if not shown: return
	# Engine delta is smoothed and the game clock can pause. Measure the
	# time between updates directly to retain real stalls in the display.
	var now := Time.get_ticks_usec()
	if _sample_time:
		_intervals.append((now - _sample_time) / 1000.0)
		if _intervals.size() > SAMPLES: _intervals.pop_front()
		_frames += 1
	else: _last = now
	_sample_time = now
	var canvas := RenderingServer.viewport_get_measured_render_time_gpu(get_window().get_viewport_rid())
	canvas = Core.timings.get("canvas", canvas)
	var gpu := canvas
	for n: String in Core.timings:
		if n != "godot.window" and n != "canvas": gpu += Core.timings[n]
	_history.append(gpu)
	_holds.append(Core.mod.game.hitstop > 0.0)
	if _history.size() > SAMPLES:
		_history.pop_front(); _holds.pop_front()
	_timer -= dt
	if _timer > 0.0: return
	_timer = 0.25
	_fps = _frames * 1e6 / maxf(1.0, now - _last); _frames = 0; _last = now
	_gpu = gpu
	var groups := {canvas = canvas}
	for n: String in Core.timings:
		if n == "godot.window" or n == "canvas": continue
		var g: String = n.get_slice(".", 0).get_slice(" ", 0)
		groups[g] = groups.get(g, 0.0) + Core.timings[n]
	_rows = []
	for g: String in groups: _rows.append([g, groups[g]])
	_rows.sort_custom(func(a, b): return a[1] > b[1])
	_rows.resize(mini(_rows.size(), 12))
	queue_redraw()

func _draw() -> void:
	var f := K.font("mono")
	if _view != 0:
		K.text(self, f, Vector2(size.x * 0.5, size.y - 140), "DEBUG VIEW %d   [F2] / [F3]" % _view, 22, K.PAPER, 10, 0)
	if not shown: return
	var box := Rect2(size.x * 0.5 - 260, 156, 520, 252 + ceilf(_rows.size() / 2.0) * 22)
	draw_rect(box, Color(0.03, 0.024, 0.047, 0.9))
	draw_rect(Rect2(box.position, Vector2(box.size.x, 3)), Color("54d6ff"))
	var x := box.position.x + 16; var y := box.position.y + 30
	var gpu := "%.2f ms GPU / %d" % [_gpu, BUDGET] if _gpu > 0.0 else "GPU time n/a"
	K.text(self, f, Vector2(x, y), "%.0f fps" % _fps if _fps > 0.0 else "— fps", 22)
	K.text(self, f, Vector2(x + 110, y), gpu, 20, Color("ff5a48") if _gpu > BUDGET else Color("7fe39a"))
	K.text(self, f, Vector2(x + 340, y), "%.2f ms CPU" % Core.perf.cpu, 20)
	var graph := Rect2(x, y + 12, box.size.x - 32, 72)
	draw_rect(graph, Color(1, 1, 1, 0.05))
	# Use p95 to keep variation visible during sustained load. A single
	# outlier can clip at the top, but its actual value remains below.
	var sorted := _history.duplicate()
	sorted.sort()
	var p95: float = sorted[int(sorted.size() * 0.95)] if not sorted.is_empty() else 0.0
	var top := maxf(BUDGET * 1.5, p95 * 1.15)
	for i in _history.size():
		var h := minf(graph.size.y, _history[i] / top * graph.size.y)
		var at := graph.position.x + i * graph.size.x / SAMPLES
		draw_rect(Rect2(at, graph.end.y - h, 3, h), Color("ff4a3a") if _history[i] > BUDGET else Color("54d6ff"))
		if _holds[i]: draw_rect(Rect2(at, graph.end.y + 3, 4, 5), Color("ffc24a"))
	draw_line(Vector2(graph.position.x, graph.end.y - graph.size.y * BUDGET / top), Vector2(graph.end.x, graph.end.y - graph.size.y * BUDGET / top), Color("ffc24a"), 1.0)
	y = graph.end.y + 30
	# Summarize just the visible window, and only on an overlay redraw.
	if not _history.is_empty():
		var over := 0
		for sample: float in sorted:
			if sample > BUDGET: over += 1
		K.text(self, f, Vector2(x, y), "GPU p95 %.1f ms   peak %.1f ms   over %d/%d" % [
			p95, sorted[-1], over, sorted.size()], 16, K.PAPER)
		y += 22
		if not _intervals.is_empty():
			var intervals := _intervals.duplicate()
			intervals.sort()
			K.text(self, f, Vector2(x, y), "Frame p95 %.1f ms   peak %.1f ms" % [
				intervals[int(intervals.size() * 0.95)], intervals[-1]], 16, K.PAPER)
		y += 23
		draw_rect(Rect2(x, y - 8, 14, 5), Color("ffc24a"))
		K.text(self, f, Vector2(x + 24, y), "Hit pause", 15, K.PAPER)
		draw_rect(Rect2(x + 166, y - 11, 8, 11), Color("ff4a3a"))
		K.text(self, f, Vector2(x + 184, y), "GPU over 10 ms", 15, K.PAPER)
		y += 24
	var post: Variant = Core.mod.get("post")
	var hdr := "HDR" if post != null and post.get("hdr") == true else "SDR"
	var auto := "  auto %d%%" % roundi(Core.quality.auto_scale * 100.0) if Core.quality.auto_scale < 1.0 else ""
	K.text(self, f, Vector2(x, y), "%d×%d → %d×%d  %s%s" % [Core.size.x, Core.size.y, Core.out_size.x, Core.out_size.y, hdr, auto], 17, Color(K.PAPER, 0.75))
	y += 30
	for i in _rows.size():
		var cx := x + (i % 2) * 250
		K.text(self, f, Vector2(cx, y + (i / 2) * 22), str(_rows[i][0]), 17)
		K.text(self, f, Vector2(cx + 220, y + (i / 2) * 22), "%.2f" % _rows[i][1], 17, K.PAPER, 0, 1)
