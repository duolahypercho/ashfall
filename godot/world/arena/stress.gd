extends RefCounted
## python3 tools/lab.py "only=arena,vsm,gi,post size=2560x1440" @world/arena/stress.gd
## Costs and safety: CPU time of blows and of changes of stage, twenty changes with a count of everything that could leak,
## the torii's three stages, and GPU passes with everything broken and in the Hollow.

func gpu(lab, frames := 90) -> Dictionary:
	Core.gpu.timing = true
	await lab.step(10)
	var best := {}
	for i in frames:
		await lab.step()
		var total := 0.0
		for n in Core.timings:
			if n != "godot.window": total += Core.timings[n]
			best[n] = minf(best.get(n, 1e9), Core.timings[n])
		if total > 0.0: best["= frame"] = minf(best.get("= frame", 1e9), total)
	Core.gpu.timing = false
	var out := {}
	for n in best:
		if best[n] > 0.02 and (n.begins_with("=") or n.begins_with("godot") or n.begins_with("backdrop") or n.begins_with("gi") or n.begins_with("vsm") or n.begins_with("core") or n.begins_with("transparent")): out[n] = snappedf(best[n], 0.001)
	return out

func counts() -> Dictionary:
	return { objects = Performance.get_monitor(Performance.OBJECT_COUNT), nodes = Performance.get_monitor(Performance.OBJECT_NODE_COUNT), resources = Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		video_mb = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1), casters = Core.casters.list.size(), proxies = Core.proxies.list.size(), lights = Core.lights.list.size() }

func change(lab, to: int) -> Array:
	var A = Core.mod.arena
	Core.events.emit("stage:break", { pos = Vector3(0, 1.3, 0), from = 1 - to, to = to, dur = 50.0 / 60.0 })
	await lab.step(50)
	A.cpu.worst = 0.0
	Core.events.emit("stage:enter", { stage = to })
	var ms := []
	for i in 4:
		await lab.step()
		ms.append(snappedf(A.cpu.ms, 0.01))
	await lab.step(72)
	return ms

func run(lab):
	var part: String = OS.get_environment("ARENA_PART")
	var A = Core.mod.arena
	var r := {}
	lab.cam("side"); await lab.step(40)
	if part != "leaks": print("gpu_whole ", JSON.stringify(await gpu(lab)))
	# one thing breaking
	A.cpu.worst = 0.0
	A.damage(Vector3(-8.3, 0.9, -3.1), 0.8, 1.0, Vector3(-1, 0, -0.5))
	await lab.step(60)
	r.cpu_one_break_worst_ms = snappedf(A.cpu.worst, 0.01)
	A.cpu.worst = 0.0
	Core.gpu.timing = true
	A.damage(Vector3(0, 1.0, -4), 30.0, 1.0, Vector3(0, 0, -1), true)
	var bake := 0.0
	for i in 200:
		await lab.step()
		bake = maxf(bake, Core.timings.get("gi.bake", 0.0))
	r.cpu_break_all_worst_ms = snappedf(A.cpu.worst, 0.01)
	r.gi_bake_ms_max = snappedf(bake, 0.001)
	var bakes := []
	for i in 30:
		Core.proxies.version += 1
		await lab.step()
		if Core.timings.has("gi.bake"): bakes.append(Core.timings["gi.bake"])
	bakes.sort()
	if not bakes.is_empty(): r.gi_bake_ms = [snappedf(bakes[0], 0.001), snappedf(bakes[bakes.size() / 2], 0.001)]
	await lab.step(300)
	r.awake_after = A.breakables[0].awake
	r.broken = A.breakables[0].count_broken()
	if part != "leaks": print("gpu_broken ", JSON.stringify(await gpu(lab)))
	print(JSON.stringify(r))
	r.vsm = Core.mod.vsm.stats.duplicate()
	if part == "cost":
		await change(lab, 1)
		print("gpu_hollow ", JSON.stringify(await gpu(lab)))
		return "done"
	# change once each way first so that everything has been seen, then count over twenty more
	await change(lab, 1); await change(lab, 0)
	var before := counts()
	var worst := [0.0, 0.0, 0.0, 0.0]
	for k in 20:
		var ms: Array = await change(lab, 1 - A.stage)
		for i in 4: worst[i] = maxf(worst[i], ms[i])
	r.cpu_change_frames_worst_ms = worst
	r.counts_before = before; r.counts_after_20 = counts()
	await change(lab, 1)
	print("changes ", JSON.stringify([r.cpu_change_frames_worst_ms, r.counts_before, r.counts_after_20]))
	Core.events.emit("match:reset", {})
	await lab.step(30)
	r.after_reset = { stage = A.stage, broken = A.breakables[0].count_broken(), awake = A.breakables[0].awake, counts = counts() }
	# the torii, one ultimate at a time
	for i in 3:
		A.ultimate("enma" if i else "raiken", Vector3(2, 1, 0))
		await lab.step(150)
		lab.cam([Vector3(-5, 3.0, -14), Vector3(-6.5, 5.0, -31), 40.0]); await lab.step(10)
		await lab.snap("arena-torii-%d" % (i + 1), 0.6)
	lab.cam("side"); await lab.step(5)
	return JSON.stringify(r)
