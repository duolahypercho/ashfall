extends RefCounted
## Cost inside each ultimate. The game is stopped at its heaviest moment and the same frozen picture is measured with the
## energy module off and on (best of three), and the energy CPU worst is printed for the first and the second use.
##   python3 tools/lab.py "size=2560x1440" @vfx/energy/test_ult_cost.gd          ENERGY_IDS=raiken,hitman (default all)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
## [part, tick] just after the biggest blow
const AT := { raiken = ["ult3", 46], enma = ["ult4", 40], gozan = ["ult1", 46], kuroha = ["ult3", 36], seiran = ["ult2", 40], hisame = ["ult3", 8], wukong = ["ult3", 44], lingyu = ["ult2", 40], hitman = ["ult4", 40], jackpot = ["ult4", 48] }

var lab
var game

func _low(r: Dictionary, key: String) -> float:
	return float(str(r.get(key, "low 0")).get_slice(" ", 1))

func play(id: String, stop_at: Array) -> bool:
	Core.events.emit("match:reset", {})
	game.select(0, id); game.select(1, "raiken" if id != "raiken" else "enma"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.4, meter = 3.0 })
	await lab.step(60)
	var sim = game.sim
	sim.fighters[1].hp = 100.0
	Core.mod.energy.worst_ms = 0.0
	sim.start_ultimate(sim.fighters[0])
	var guard := 0
	while sim.cine != null and guard < 900:
		guard += 1
		if not stop_at.is_empty() and sim.cine.part_name() == stop_at[0] and sim.cine.pt >= stop_at[1]: return true
		await lab.step(1)
	return false

## Plays the ultimate again and samples the GPU time of the passes the energy module draws in, frame by frame.
func sample(id: String) -> Array:
	var vals: Array[float] = []
	var by := {}
	Core.events.emit("match:reset", {})
	game.select(0, id); game.select(1, "raiken" if id != "raiken" else "enma"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.4, meter = 3.0 })
	await lab.step(60)
	game.sim.fighters[1].hp = 100.0
	Core.mod.energy.worst_ms = 0.0
	game.sim.start_ultimate(game.sim.fighters[0])
	var guard := 0
	while game.sim.cine != null and guard < 900:
		guard += 1
		await lab.step(1)
		var sum := 0.0
		for k in ["transparent", "distortion", "energy.snap"]: sum += Core.timings.get(k, 0.0)
		vals.append(sum)
		if game.sim.cine != null:
			var n: String = game.sim.cine.part_name()
			if not by.has(n): by[n] = []
			by[n].append(sum)
	vals.sort()
	await lab.step(20)
	var med := {}
	for n: String in by:
		var a: Array = by[n]; a.sort(); med[n] = a[a.size() / 2]
	return [vals[vals.size() / 2], vals[int(vals.size() * 0.95)], Core.mod.energy.worst_ms, vals.size(), med]

func run(l) -> void:
	lab = l; game = Core.mod.game
	Core.gpu.timing = true
	Core.toggles.particles = OS.get_environment("ENERGY_PARTICLES") == "1"      # the dust is measured apart: it shares the pass
	await lab.step(30)
	var ids: Array = IDS
	if OS.get_environment("ENERGY_IDS") != "": ids = Array(OS.get_environment("ENERGY_IDS").split(","))
	for id: String in ids:
		# the same ultimate several times each way; each part's median of each play, then the lowest play: load only ever adds
		var best := { true: {}, false: {} }
		var worst := []
		for k in 3:
			for on in [true, false]:
				Core.toggles.energy = on
				var r := await sample(id)
				if on: worst.append(r[2])
				for n: String in r[4]: best[on][n] = minf(best[on].get(n, 1e9), r[4][n])
		var line := "%-8s at ult, energy share of the pass per part (ms): " % id
		for n: String in best[true]: line += "%s %+.2f  " % [n, best[true][n] - best[false].get(n, 0.0)]
		print(line, "  cpu worst per play ", worst.map(func(x): return snappedf(x, 0.01)))
