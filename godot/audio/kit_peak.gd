extends RefCounted
## Test helper: the peak of everything on the Mix bus between start() and stop(), read every frame.

var _capture := AudioEffectCapture.new()
var _peak := 0.0
var _over := 0
var _frames := 0

func start() -> void:
	_capture.buffer_length = 2.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(&"Mix"), _capture)
	RenderingServer.frame_post_draw.connect(_read)

func _read() -> void:
	for v: Vector2 in _capture.get_buffer(_capture.get_frames_available()):
		var a := maxf(absf(v.x), absf(v.y))
		_peak = maxf(_peak, a); _frames += 1
		if a >= 0.999: _over += 1

func stop() -> Dictionary:
	_read()
	RenderingServer.frame_post_draw.disconnect(_read)
	var mix := AudioServer.get_bus_index(&"Mix")
	AudioServer.remove_bus_effect(mix, AudioServer.get_bus_effect_count(mix) - 1)
	return { peak_db = snappedf(linear_to_db(maxf(_peak, 1e-6)), 0.1), clipped = _over, seconds = _frames / int(AudioServer.get_mix_rate()) }
