extends RefCounted
## First use of every special and super in a fresh start, in the complete game: longest frame (wall clock and GPU) and how many
## render pipelines the engine or this module still had to build. Every action is done twice; the second use is the reference.
##   python3 tools/lab.py "size=2560x1440" @vfx/energy/test_hitch.gd          ENERGY_IDS=gozan,jackpot (default all)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]

var lab
var game

func compiles() -> int:
	var n := 0
	for m in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(Performance.get_monitor(m))
	for p in Core.mod.energy._p.values(): n += p.pipelines.size()
	return n

## Longest and median frame over n frames: [wall ms, gpu ms, wall median, gpu median]
func frames(n: int) -> Array:
	var wall: Array[float] = []; var gpu: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in n:
		await lab.step(1)
		var now := Time.get_ticks_usec(); wall.append((now - last) / 1000.0); last = now
		var sum := 0.0
		for k in Core.timings:
			if k != "godot.window": sum += Core.timings[k]
		gpu.append(sum)
	wall.sort(); gpu.sort()
	return [wall[n - 1], gpu[n - 1], wall[n / 2], gpu[n / 2]]

func act(action: String, hold: String) -> Array:
	for f in game.sim.fighters: f.meter = 3.0 if action in ["super", "ultimate"] else 0.0
	game.sim.fighters[0].cooldown = { wall = 0, icefield = 0, clone = 0 }; game.sim.fighters[0].shot_cooldown = 0; game.sim.fighters[0].hp = 1000.0
	var before := compiles()
	Core.mod.energy.worst_ms = 0.0
	if hold != "": game.input.hold(0, hold)
	await lab.step(2)
	game.input.press(0, action)
	var r := await frames(100 if not action in ["super", "ultimate"] else 220)
	if hold != "": game.input.release(0, hold)
	r.append(compiles() - before)
	r.append(Core.mod.energy.worst_ms)
	await lab.step(60)
	return r

func run(l) -> void:
	lab = l; game = Core.mod.game
	Core.gpu.timing = true
	await lab.step(60)
	var ids: Array = IDS
	if OS.get_environment("ENERGY_IDS") != "": ids = Array(OS.get_environment("ENERGY_IDS").split(","))
	print("action                     first: wall / gpu / built / own cpu     second: wall / gpu / built / own cpu     (normal frame wall / gpu)")
	for id: String in ids:
		var plan := [["projectile", ""], ["projectile", "down"], ["projectile", "left"], ["super", ""]]
		var row := {}
		for pass_ in 2:
			game.select(0, id); game.select(1, "raiken" if id != "raiken" else "enma")
			game.set_mode("versus")
			await lab.step(3)
			game.skip_intro({ gap = 4.6, meter = 0.0 })
			await lab.step(90)
			for k in plan.size():
				var r := await act(plan[k][0], plan[k][1])
				if pass_ == 0: row[k] = r
				else:
					var a: Array = row[k]
					print("%-10s %-15s  %7.1f / %6.2f / %d / %5.2f        %7.1f / %6.2f / %d / %5.2f        (%.1f / %.2f)" % [id, (plan[k][1] + "+" if plan[k][1] else "") + plan[k][0], a[0], a[1], a[4], a[5], r[0], r[1], r[4], r[5], r[2], r[3]])
