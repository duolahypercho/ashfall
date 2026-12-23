extends RefCounted
## A guard that breaks, then gozan sitting down at the end of the long ultimate.   python3 tools/lab.py "size=1600x900" @lab/guardbreak.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	g.select(0, "gozan"); g.select(1, "hisame"); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = 1.6, meter = 3.0 })
	g._ai_on = [false, false]
	for k in 2: g._ai_pads[k] = g._ai_pads[k].get_script().new()
	await lab.step(90)
	var a = g.sim.fighters[0]; var v = g.sim.fighters[1]
	var at: Vector3 = v.pos(1.25); at.x -= 0.3
	v.go("guardbreak"); v.play("guardBreak", { fade = 0.03, restart = true })
	lab.fire("guardbreak", { attacker = 0, victim = 1, pos = at, dir = Vector3(1, 0, 0) })
	for k in 6:
		await lab.step(1 if k == 0 else 3)
		await lab.snap("guardbreak-%d" % k, 0.5)
	await lab.step(120)
	v.hp = 100.0 if OS.get_environment("KO") != "0" else 1000.0
	lab.check(g.sim.start_ultimate(a), "the ultimate did not start")
	var n := 0; var shots := 0
	while g.sim.cine != null and n < 900:
		await lab.step(); n += 1
		if g.sim.cine != null and a.clip == "ultEnd" and n % 8 == 0 and shots < 8:
			await lab.snap("seat-%d" % shots, 0.5); shots += 1
	for k in 6: await lab.step(24); await lab.snap("seat-after-%d" % k, 0.5)
	return "ultimate frames %d, seat pictures %d" % [n, shots]
