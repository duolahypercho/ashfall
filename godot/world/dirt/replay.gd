extends RefCounted
## Replays lab/final_shots.gd up to its picture 11 (WUKONG against HISAME, the same fight every time), then shows the same frozen
## moment as it is, without the ground marks, and without the dirt's draws: what colours the floor.
##   python3 tools/lab.py "size=1920x1080" @world/dirt/replay.gd

func run(lab: Node) -> String:
	var g: Node = Core.mod.game
	var n := 0
	for p in [["raiken", "enma"], ["wukong", "hisame"]]:
		g.select(0, p[0]); g.select(1, p[1]); g.set_mode("demo"); Core.events.emit("match:reset", {}); g.skip_intro({ meter = 2.0 })
		for w in [["", 150], ["hit", 2], ["", 90], ["knockdown", 20], ["projectile:spawn", 14], ["block", 3], ["", 200]]:
			if w[0] != "": await lab.until(w[0], w[1], 12.0)
			else: await lab.step(w[1])
			if n == 11: break
			n += 1
		if n == 11: break
	g.state.paused = true
	await lab.step(20)
	await lab.snap("dirt-replay-as-is")
	var marks = Core.mod.dirt.sim.gpu.marks
	Core.gpu.rd.buffer_clear(marks.state, 0, 1024 * 1024 * 16)
	Core.gpu.rd.texture_clear(Core.tex.mark, Color(0, 0, 0, 0), 0, 1, 0, 1)
	await lab.step(20)
	await lab.snap("dirt-replay-no-marks")
	Core.toggles.energy = false
	await lab.step(20)
	await lab.snap("dirt-replay-no-marks-no-energy")
	Core.toggles.gi = false
	Core.toggles.ssgi = false
	await lab.step(20)
	await lab.snap("dirt-replay-no-gi")
	return "ok"
