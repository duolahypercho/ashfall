extends RefCounted
## One ultimate as a row of pictures:  WHO=hisame VS=raiken EVERY=14 LONG=1 python3 tools/lab.py "size=960x540" @lab/ult_seq.gd
func run(lab: Node) -> void:
	var g: Node = Core.mod.game
	var id := OS.get_environment("WHO"); var every := maxi(1, int(OS.get_environment("EVERY")))
	Core.events.emit("match:reset", {})
	g.select(0, id); g.select(1, OS.get_environment("VS")); g.set_mode("versus")
	await lab.step(3)
	g.skip_intro({ gap = 3.0, meter = 3.0 })
	await lab.step(60)
	if OS.get_environment("LONG") == "1": g.sim.fighters[1].hp = 100.0
	if not g.sim.start_ultimate(g.sim.fighters[0]): print("did not start"); return
	var n := 0
	while g.sim.cine != null and n < 900:
		await lab.step(1)
		if n % every == 0: await lab.snap("seq-%s-%02d" % [id, n / every], 0.5)
		n += 1
	print("ticks ", n)
