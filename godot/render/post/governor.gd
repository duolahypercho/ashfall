extends RefCounted
## Automatic 3D resolution. Use the 60th percentile of each window, capped
## relative to the fastest frames so one hitch cannot lower picture quality.
## A trial has to save GPU time or the previous resolution is restored.

const STEPS: Array[float] = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5]
const BUDGET := 8.6              # leave 1.4 ms for the simulation passes and window
const WINDOW := 24               # two slow windows at 60 Hz take 0.8 seconds
const PATIENCE := 15             # six calm seconds at 60 Hz before raising resolution
const HOLD := 12                 # retry in about five seconds after a failed trial

var step := 0
var cost := 0.0                  # last judged ms
var _samples: Array[float] = []
var _time := 0.0; var _frames := 0
var _over := 0; var _low := 0.0; var _calm := 0; var _hold := 0; var _trial := {}; var _since_raise := 1000000; var _patience := PATIENCE
var _measuring := false
var _protected := 0

## Avoid new texture allocations alongside a launch, beam pulse or impact.
func protect(_event: Dictionary) -> void:
	_protected = 6

func _set_step(s: int) -> void:
	step = s
	Core.quality.auto_scale = STEPS[s]
	Core.quality.tier = 3 if s < 3 else (2 if s < 5 else 1)
	_over = 0; _calm = 0

func _clear() -> void:
	_samples.clear(); _time = 0.0; _frames = 0

## Once per frame, with the milliseconds since the previous one.
func tick(gap: float, impact := false) -> void:
	var rid := Core.view.get_viewport_rid()
	if not Core.quality.auto:
		if _measuring: RenderingServer.viewport_set_measure_render_time(rid, false); _measuring = false
		if step: _set_step(0)
		_protected = 0
		_trial = {}; _hold = 0; _over = 0; _calm = 0; _clear()
		return
	if not _measuring: RenderingServer.viewport_set_measure_render_time(rid, true); _measuring = true
	_sample(RenderingServer.viewport_get_measured_render_time_gpu(rid), gap, impact)

func _sample(ms: float, gap: float, impact: bool) -> void:
	var hold := impact or _protected > 0
	if _protected: _protected -= 1
	if gap > 500.0: _clear(); return
	if ms <= 0.0: return
	_samples.append(ms)
	_time += gap; _frames += 1
	if _frames < WINDOW and (_frames < 10 or _time < 500.0): return
	# Long strings can keep the guard up for many frames. Keep only recent
	# samples and wait for a gap instead of reallocating during the combo.
	if hold:
		if _frames >= WINDOW * 2:
			_samples = _samples.slice(WINDOW)
			_frames = _samples.size()
			_time = 0.0
		return
	_samples.sort()
	var low := _samples[_frames / 6]
	judge(minf(_samples[_frames * 3 / 5], low * 1.3))
	_clear()

## c: GPU milliseconds per frame. Public so the logic can be tested with made-up times.
func judge(c: float) -> void:
	cost = c
	var scale := STEPS[step]
	_since_raise += 1
	if _hold > 0: _hold -= 1; return
	if not _trial.is_empty():
		_trial.after = minf(_trial.after, c)
		_trial.windows += 1
		if _trial.windows < 2: return
		var t := _trial; _trial = {}
		# About half of the savings predicted by the change in pixel count.
		if t.after > t.before * (0.6 + 0.4 * pow(scale / STEPS[t.from], 2.0)):
			_set_step(t.from); _hold = HOLD; return
	if c > BUDGET:
		_calm = 0
		_low = minf(_low, c) if _over else c
		_over += 1
		if _over < 2 or step == STEPS.size() - 1: return
		_patience = mini(80, _patience * 2) if _since_raise < 4 else PATIENCE      # the last raise was too much: wait longer
		_trial = { from = step, before = _low, after = INF, windows = 0 }
		var max_cut := 3 if _low > 2.0 * BUDGET else 2
		_set_step(mini(_fits(_low, scale, 0.9), step + max_cut))
	else:
		_over = 0
		if step == 0 or c > BUDGET * 0.8: _calm = 0; return
		_calm += 1
		if _calm < _patience: return
		_set_step(mini(_fits(c, scale, 0.85), step - 1))
		_since_raise = 0

# cost follows the pixel count
func _fits(c: float, scale: float, share: float) -> int:
	for i in STEPS.size():
		if c * pow(STEPS[i] / scale, 2.0) <= BUDGET * share: return i
	return STEPS.size() - 1
