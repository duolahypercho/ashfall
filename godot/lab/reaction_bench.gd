extends "res://lab/attack_bench.gd"
## Same moves as the attack benchmark, with optional per-listener timings.
## Times include calls made by that listener. They must not be summed.
## python3 tools/lab.py "size=1280x720 ids=raiken,enma,gozan,hitman,jackpot runs=1" @lab/reaction_bench.gd

var _measure := {}

func _timer(fn: Callable, label: String) -> Callable:
	var obj := fn.get_object()
	var script: String = obj.get_script().resource_path if obj and obj.get_script() else ""
	var key := "%s  %s %s" % [label, script, fn.get_method()]
	var values := []
	_measure[key] = values
	return func(e):
		var t := Time.get_ticks_usec()
		fn.call(e)
		values.append(Time.get_ticks_usec() - t)

func run(l: Node) -> void:
	var original := {}
	for key: String in Core.events._map:
		if key.begins_with("match") or key.begins_with("round"): continue
		var listeners: Array = Core.events._map[key]
		original[key] = listeners.duplicate()
		for i in listeners.size():
			listeners[i] = _timer(listeners[i], key + " " + str(i))
	await super.run(l)
	for key in original: Core.events._map[key] = original[key]
	print("Listener times in microseconds, max / p95 / median")
	for key in _measure:
		var a: Array = _measure[key]
		if a.is_empty(): continue
		a.sort()
		if a[-1] >= 15:
			print("US %5d %5d %5d n=%d %s" % [a[-1], a[int(a.size() * 0.95)], a[int(a.size() * 0.5)], a.size(), key])
