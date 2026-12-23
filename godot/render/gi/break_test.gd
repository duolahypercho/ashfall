extends "res://render/gi/test.gd"
## GI while the arena breaks and changes. Run:
##   python3 tools/lab.py "only=gi,arena,dirt size=2560x1440" @render/gi/break_test.gd
## Costs: CPU ms of the GI pass and GPU ms of all gi.* passes per frame, quiet, over ten breaks, over two changes of stage.
## Change of stage: irradiance in the frames right after stage:enter against the settled value.
## Pictures: whole and wrecked, with GI on and off.

var _frames: Array = []

func _sample(lab: Node, n: int) -> void:
	for i in n:
		await lab.step()
		var gpu := 0.0
		for k in Core.timings:
			if k.begins_with("gi."): gpu += Core.timings[k]
		var s: Dictionary = Core.mod.gi.stats
		_frames.append({ cpu = s.cpu_ms, rebake = s.rebake_ms, gpu = gpu, bake = Core.timings.get("gi.bake", 0.0) + Core.timings.get("gi.relocate", 0.0), busy = s.rebaking })

func _summary() -> String:
	var out := []
	for key in ["cpu", "rebake", "gpu", "bake"]:
		var v: Array = _frames.map(func(f): return f[key])
		if key in ["rebake", "bake"]: v = v.filter(func(x): return x > 0.002)
		if v.is_empty(): continue
		v.sort()
		out.append("%s low %.3f med %.3f max %.3f" % [key, v[v.size() / 10], v[v.size() / 2], v[-1]])
	var busy := _frames.filter(func(f): return f.busy).size()
	_frames = []
	return "; ".join(out) + "; rebaking %d frames" % busy

## mean E / PI of the half resolution result over everything that is not sky
func _mean_irradiance() -> float:
	var S: RefCounted = Core.mod.gi.screen
	var out := _halves(S.out)
	var geom := Core.gpu.rd.texture_get_data(S.geom[S.current()], 0)
	var sum := 0.0
	var n := 0
	for p in range(0, S.w * S.h, 97):
		if geom.decode_float(p * 16) <= 0.0: continue
		sum += (out.decode_half(p * 8) + out.decode_half(p * 8 + 2) + out.decode_half(p * 8 + 4)) / 3.0 / PI
		n += 1
	return sum / maxi(1, n)

func _change(lab: Node, to: int) -> Dictionary:
	Core.events.emit("stage:break", { pos = Vector3(0, 1.3, 0), from = 1 - to, to = to, dur = 50.0 / 60.0 })
	await _sample(lab, 50)
	Core.events.emit("stage:enter", { stage = to })
	var seen := {}
	var at := 0
	for f in [1, 2, 3, 4, 6, 10, 20, 40, 90, 180]:
		await _sample(lab, f - at - 1)
		await _sample(lab, 1)
		at = f
		seen["f%d" % f] = snappedf(_mean_irradiance(), 0.0001)
		if f in [1, 4, 180]: await lab.snap("gi-stage%d-f%d" % [to, f], 0.4)
	return seen

func _pair(lab: Node, name: String) -> void:
	Core.toggles.gi = true
	await lab.step(90)
	await lab.snap("gi-break-%s-on" % name)
	lab.view(6)
	await lab.snap("gi-break-%s-irr" % name)
	lab.view(0)
	Core.toggles.gi = false
	await lab.step(40)
	await lab.snap("gi-break-%s-gioff" % name)
	Core.toggles.gi = true
	await lab.step(90)

func run(lab: Node) -> Variant:
	var game := Still.new()
	game.name = "Still"
	game.cam_preset = [Vector3(0, 3.0, 9.0), Vector3(0, 1.0, -4.0), 44.0]
	await lab.step(10)
	Core.add_child(game)
	Core.mod.game = game
	var A: Node = Core.mod.arena
	var out := {}
	out.sets = Core.mod.gi.sets.size()
	await lab.step(120)
	out.proxies = Core.proxies.list.size()
	await _pair(lab, "whole")

	Core.gpu.timing = true
	await lab.step(10)
	await _sample(lab, 180)
	out.quiet = _summary()
	var things: Array = A.breakables[0].things.duplicate()
	things = things.filter(func(t): return not t.proxies.is_empty() and t.level == 0)
	var mid := func(t) -> Vector3: return (t.lo + t.hi) / 2.0
	things.sort_custom(func(a, b): return mid.call(a).distance_squared_to(Vector3(0, 1, -5)) < mid.call(b).distance_squared_to(Vector3(0, 1, -5)))
	for i in 10:
		var c: Vector3 = mid.call(things[i])
		A.damage(c, 0.6, 1.0, Vector3(signf(c.x), 0, -1))
		await _sample(lab, 9)
	await _sample(lab, 90)
	out.ten_breaks = _summary()
	out.bakes = Core.mod.gi.stats.bakes

	out.to_hollow = await _change(lab, 1)
	out.change1 = _summary()
	out.back = await _change(lab, 0)
	out.change2 = _summary()
	Core.gpu.timing = false

	# wreck what stands around the lane and dig two craters
	Core.events.emit("match:reset", {})
	A.reset()
	await lab.step(200)
	A.damage(Vector3(0, 1.0, -5), 16.0, 1.0, Vector3(0, 0, -1))
	for x in [-3.0, 2.5]:
		Core.mod.dirt.impulse({ type = "crater", pos = Vector3(x, 0, -0.5), radius = 1.6, depth = 0.45, strength = 1.0 })
	await lab.step(600)
	out.broken = A.breakables[0].count_broken()
	await _pair(lab, "wrecked")
	return out
