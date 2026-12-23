extends RefCounted
## Energy's share of its passes, frame by frame, the lowest of three plays with the module on minus off (particles off: they
## share the pass). Two stretches: ENMA's beam super, and a heavy blow with its after-effects.
##   python3 tools/lab.py "size=2560x1440" @vfx/energy/test_cost2.gd

var lab
var game

func play(super_: bool, out: Array) -> void:
	Core.events.emit("match:reset", {})
	game.select(0, "enma"); game.select(1, "raiken"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.0 if super_ else 1.3, meter = 1.5 })
	await lab.step(70)
	if super_: game.sim.start_super(game.sim.fighters[0])
	else: game.input.press(0, "heavy")
	var n := 0
	for i in (90 if super_ else 40):
		await lab.step(1)
		var v := 0.0
		for key in ["transparent", "distortion", "energy.snap"]: v += Core.timings.get(key, 0.0)
		if out.size() <= n: out.append(v)
		else: out[n] = minf(out[n], v)
		n += 1
	await lab.step(60)

func run(l) -> void:
	lab = l; game = Core.mod.game
	Core.gpu.timing = true
	Core.toggles.particles = false
	await lab.step(30)
	for super_ in [true, false]:
		var on: Array = []; var off: Array = []
		for k in 3:
			Core.toggles.energy = true; await play(super_, on)
			Core.toggles.energy = false; await play(super_, off)
		var d: Array = []
		for i in mini(on.size(), off.size()): d.append(on[i] - off[i])
		d.sort()
		print("COST %s at %s: energy share median %.3f ms, 90th %.3f ms" % ["beam super" if super_ else "heavy blow", str(Core.size), d[d.size() / 2], d[d.size() * 9 / 10]])
