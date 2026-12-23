extends RefCounted
## Cost of the dirt: quiet field, right after a ground slam, and switched off.
##   python3 tools/lab.py "only=dirt size=2560x1440" @world/dirt/bench.gd

func _pick(r: Dictionary) -> String:
	var s := ""
	for k: String in r:
		if k.begins_with("dirt") or k.begins_with("d.") or k == "opaque" or k == "= gpu frame" or k == "= cpu update": s += "\n    %-14s %s" % [k, r[k]]
	return s

func run(lab) -> String:
	Core.mod.game.t = -1e9
	await lab.step(30)
	var out := "quiet:" + _pick(await lab.bench(90))
	for n in 2:
		lab.fire("super:beat", { f = 1, beat = "slam", pos = Vector3(n * 2.0, 0, 0) })
		await lab.step(20)
		out += "\nslam %d:" % n + _pick(await lab.bench(60))
	# CPU: the reactions run inside the event, the queues are written in the frame. The first time of each is the hitch that counts
	var sim = Core.mod.dirt.sim
	var cpu := ""
	var events := [["heavy hit", "hit", { attacker = 0, victim = 1, pos = Vector3(1.4, 1, 0), dir = Vector3.RIGHT, power = 0.8, kind = "heavy", move = "heavy" }],
		["ult map (enma)", "ult:fx", { f = 0, ult = "jigoku", name = "map", pos = Vector3(1, 0, 0), from = Vector3(-1, 0, 0) }],
		["coin drift", "ult:fx", { f = 0, ult = "allin", name = "coins", pos = Vector3(-1, 0, 0), from = Vector3(1, 0, 0) }],
		["stage enter 1", "stage:enter", { stage = 1 }], ["stage back", "stage:enter", { stage = 0 }]]
	for ev: Array in events:
		await lab.step(30)
		sim.peak_cpu_ms = 0.0
		var t0 := Time.get_ticks_usec()
		lab.fire(ev[1], ev[2])
		var emit := (Time.get_ticks_usec() - t0) / 1000.0
		await lab.step(40)
		cpu += "\n    %-16s event %.2f ms (all modules), worst dirt frame %.2f ms" % [ev[0], emit, sim.peak_cpu_ms]
	out += "\ncpu:" + cpu + "\n    of the last stage switch the dirt took %.3f ms" % Core.mod.dirt._reactions.stage_cpu_ms

	# everything broken and lying around
	await lab.step(120)
	out += "\nafter the lot:" + _pick(await lab.bench(90))

	Core.toggles.dirt = false
	await lab.step(10)
	out += "\noff:" + _pick(await lab.bench(60))
	Core.toggles.dirt = true
	return out
