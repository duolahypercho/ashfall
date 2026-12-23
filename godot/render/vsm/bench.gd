extends RefCounted
## python3 tools/lab.py "only=vsm,arena,dirt,fighters size=2560x1440" @render/vsm/bench.gd
## Places, pages and time of the shadow map: whole arena, thirty pieces flying, wrecked at rest, the second arena. Two fighters.

var lab

func places() -> Dictionary:
	var v = Core.mod.vsm
	if v.stats.has("places"): return { places = v.stats.places, dropped = v.stats.dropped }
	var cap := 0
	for e in v._entries: cap += e.cap
	return { places_reserved = cap, skipped = v.stats.skipped }

## lowest and median over the frames: GPU ms of the shadow passes (and of the light pass, which samples them), CPU ms of the pass
func sample(name: String, frames := 90) -> void:
	Core.gpu.timing = true
	await lab.step(6)
	var own: Array[float] = []; var light: Array[float] = []; var cpu: Array[float] = []; var drawn: Array[int] = []; var by := {}
	for i in frames:
		await lab.step()
		var sum := 0.0
		for n: String in Core.timings:
			if n.begins_with("vsm"): sum += Core.timings[n]; (by.get_or_add(n.trim_prefix("vsm."), []) as Array).append(Core.timings[n])
		if sum <= 0.0: continue
		own.append(sum); light.append(Core.timings.get("core.light", 0.0)); cpu.append(Core.mod.vsm.stats.cpu_ms); drawn.append(Core.mod.vsm.stats.rendered)
	Core.gpu.timing = false
	own.sort(); light.sort(); cpu.sort()
	var total := 0
	var most := 0
	for d in drawn: total += d; most = maxi(most, d)
	var parts := {}
	for n in by: by[n].sort(); parts[n] = "%.3f/%.3f" % [by[n][0], by[n][by[n].size() / 2]]
	var s: Dictionary = Core.mod.vsm.stats
	print("%-14s vsm low %.3f med %.3f | light low %.3f med %.3f | cpu %.3f | redrawn/frame %.1f max %d | dyn pages %d over %d | casters %d skipped %d | %s" % [name, own[0], own[own.size() / 2], light[0], light[light.size() / 2],
		cpu[cpu.size() / 2], total / float(drawn.size()), most, s.dynamic, s.dynamic_overflow, s.casters, s.skipped, JSON.stringify(places())])
	print("               ", JSON.stringify(parts))

func stage(to: int) -> void:
	Core.events.emit("stage:break", { pos = Vector3(0, 1.3, 0), from = 1 - to, to = to, dur = 50.0 / 60.0 })
	await lab.step(50)
	Core.events.emit("stage:enter", { stage = to })
	await lab.step(150)

func run(l) -> Variant:
	lab = l
	var A = Core.mod.arena
	lab.cam("side")
	await lab.step(90)
	Core.mod.game.hitstop = 1e9
	await lab.step(40)
	await sample("whole")
	await lab.snap("vsm-b-whole")
	# thirty pieces in the air
	var spots := [Vector3(-8.3, 0.9, -3.1), Vector3(8.6, 0.9, -3.4), Vector3(-10, 1.0, -5), Vector3(10, 1.0, -6), Vector3(-5, 1.0, -7), Vector3(5, 1.0, -7), Vector3(-13, 1, -4), Vector3(13, 1, -4)]
	var k := 0
	while A.breakables[0].awake < 30 and k < 24:
		A.damage(spots[k % spots.size()], 2.2, 1.0, Vector3(signf(spots[k % spots.size()].x), 0.1, -0.4)); k += 1
	await lab.step(4)
	print("flying pieces: ", A.breakables[0].awake)
	await sample("flying", 45)
	await lab.snap("vsm-b-flying")
	# everything broken, then at rest
	A.damage(Vector3(0, 1.0, -4), 30.0, 1.0, Vector3(0, 0, -1))
	A.damage(Vector3(0, 1.0, -4), 30.0, 0.4, Vector3(0, 0, -1))
	await lab.step(600)
	print("still moving: ", A.breakables[0].awake, "  broken: ", A.breakables[0].count_broken())
	await sample("wrecked")
	await lab.snap("vsm-b-wrecked")
	await stage(1)
	await sample("second")
	await lab.snap("vsm-b-second")
	for i in 3: A.damage(Vector3(-9 + i * 9, 1.0, -4), 8.0, 1.0, Vector3(i - 1, 0.1, -0.5))
	await lab.step(400)
	await sample("second-broken")
	await lab.snap("vsm-b-second-broken")
	return "done"
