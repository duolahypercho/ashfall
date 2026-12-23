extends RefCounted
## Cost in a busy moment. Full game: an ultimate's impact. With only=particles: a stack of explosions, dust and solids,
## where the shared phases hold nothing but this module's draws and the stand-in sky.
## python3 tools/lab.py "size=2560x1440 who=enma vs=hitman" @vfx/particles/busy.gd
## python3 tools/lab.py "size=2560x1440 only=particles" @vfx/particles/busy.gd

func run(lab: Node) -> Variant:
	var full: bool = not lab._opts.has("only")
	var g: Node = Core.mod.game
	var p = Core.mod.particles
	if full:
		g.select(0, str(lab._opts.get("who", "enma"))); g.select(1, str(lab._opts.get("vs", "hitman")))
		g.skip_intro({ meter = 3.0, gap = 2.2 })
		g._ai_on = [false, false]
		for i in 2: g.sim.pads[i] = g._ai_pads[i]; g._ai_pads[i].clear()
		await lab.step(40)
		g.sim.start_ultimate(g.sim.fighters[0])
		await lab.step(150)
	else:
		g.t = -1.0e9
		await lab.step(20)
	Core.gpu.timing = true
	await lab.step(8)
	var all := {}; var cpu: Array[float] = []
	for k in 150:
		if not full and k % 30 == 0:
			p.emit("explosion", { pos = Vector3(-1, 1, 0), color = 0 }); p.emit("dustRing", { pos = Vector3(1, 0, 0), power = 1.0 })
			for kind in ["coin", "chips", "casing", "leaf", "feather", "ice"]: p.emit(kind, { pos = Vector3(0, 1.5, 0), count = 40 })
		if not full and k % 30 == 15:
			Core.fighter_ids[0] = ["hisame", "jackpot", "raiken", "gozan", "wukong"][k / 30]
			lab.fire("hit", { attacker = 0, victim = 1, pos = Vector3(0, 1.3, 0), dir = Vector3.RIGHT, power = 1.0, kind = "super", move = "x", launch = false, counter = false, combo = 1, damage = 100.0, limb = "handR" })
		p.cpu_usec = 0
		await lab.step(1)
		cpu.append(p.cpu_usec / 1000.0)
		for n in Core.timings: (all.get_or_add(n, []) as Array).append(Core.timings[n])
	Core.gpu.timing = false
	var line := func(a: Array) -> String: a.sort(); return "low %.3f  mid %.3f" % [a[a.size() / 10], a[a.size() / 2]]
	var r := {}
	for n in all:
		if n.begins_with("particles") or (not full and n in ["opaque", "backdrop", "motion", "transparent"]): r[n] = line.call(all[n])
	r["cpu"] = line.call(cpu)
	r["size"] = str(Core.size)
	return r
