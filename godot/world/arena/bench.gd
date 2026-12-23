extends RefCounted
## python3 tools/lab.py "only=arena size=2560x1440" @world/arena/bench.gd        add stub=arena for the plain-ground baseline
## GPU ms with parallax on and off at the side and ground cameras. Other programs share the GPU, so each number is the
## lowest of many samples, and on and off are sampled in alternating blocks so both see the same quiet moments.

func run(lab):
	var out := {}
	Core.gpu.timing = true
	for c in ["side", "ground"]:
		lab.cam(c)
		var best := [{}, {}]
		var counts := {}
		for block in 10:
			var pom := block % 2
			Core.toggles.pom = pom == 1
			await lab.step(12)
			for i in 40:
				await lab.step()
				var total := 0.0
				for n in Core.timings:
					if n != "godot.window": total += Core.timings[n]
					best[pom][n] = minf(best[pom].get(n, 1e9), Core.timings[n])
				if total > 0.0: best[pom]["= frame"] = minf(best[pom].get("= frame", 1e9), total)
		for pom in 2:
			var k := {}
			for n in best[pom]:
				if best[pom][n] > 0.03: k[n] = snappedf(best[pom][n], 0.001)
			out["%s pom=%d" % [c, pom]] = k
	Core.gpu.timing = false
	return JSON.stringify(out)
