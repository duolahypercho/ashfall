extends RefCounted
## What the alive layer costs, and what the wind does. CPU: both fighters stepped by hand, the switch flipped every 20 frames so
## that a loaded machine slows both sides alike; the difference is breath, eyes, wind and the loose things together.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=1600x900" @fighters/anim/alive_cost.gd
## ALIVE_PAIRS: "raiken:enma,lingyu:hisame" (default).

const DT := 1.0 / 60.0
const Wind := preload("res://world/wind.gd")

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3(-1.4, 0, 0), Vector3(1.4, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var pairs := (OS.get_environment("ALIVE_PAIRS") if OS.has_environment("ALIVE_PAIRS") else "raiken:enma,lingyu:hisame").split(",")
	for pair: String in pairs:
		var ids := pair.split(":")
		for i in 2:
			f.rebuild(i, ids[i])
			f.views[i].position = Vector3(-1.4 + 2.8 * i, 0, 0)
		await lab.step(30)
		for i in 2:
			f.views[i].threaded = false
			f.views[i].join()
		var times := [[], []]
		for n in 2400:
			var on := int(n / 20) % 2
			Core.toggles.anim_alive = on == 1
			if n % 90 == 0:
				for i in 2: f.views[i].play("heavy" if (n / 90) % 3 == 0 else "idle", { restart = true, fade = 0.08 })
			if on and n % 300 == 40: Wind.blast(Vector3(0, 0.5, 0.5), 5.0, 6.0)
			Wind._frame = -1
			var t := Time.get_ticks_usec()
			for i in 2:
				var v = f.views[i]
				v.look_at_point(f.views[1 - i].get_point("face"))
				v.step(DT, DT)
			if n % 20 >= 3: (times[on] as Array).append((Time.get_ticks_usec() - t) / 1000.0)
		Core.toggles.anim_alive = true
		var low := []; var mid := []
		for k in 2:
			var a: Array = times[k]; a.sort()
			low.append(a[a.size() / 10]); mid.append(a[a.size() / 2])
		print("%s: CPU of both fighters, ms: off low %.3f mid %.3f | on low %.3f mid %.3f | added low %.3f mid %.3f" % [pair, low[0], mid[0], low[1], mid[1], low[1] - low[0], mid[1] - mid[0]])
		# the GPU, switch off and on in turns
		for i in 2:
			f.views[i].threaded = true
			f.views[i].play("idle", { restart = true, fade = 0.1 })
		var gpu := [[], []]
		for turn in 4:
			Core.toggles.anim_alive = turn % 2 == 1
			await lab.step(30)
			var r: Dictionary = await lab.bench(120)
			gpu[turn % 2].append(r["= gpu frame"])
		Core.toggles.anim_alive = true
		print("%s: GPU frame, ms: off %s | on %s" % [pair, " / ".join(PackedStringArray(gpu[0])), " / ".join(PackedStringArray(gpu[1]))])
	# the wind itself
	var t0 := Time.get_ticks_usec()
	var sum := Vector3.ZERO
	for i in 6000: sum += Wind.at(Vector3(i % 13 - 6, 1.0 + i % 3, 0.0))
	print("Wind.at: %.2f microseconds a call, with no blast in the air" % [(Time.get_ticks_usec() - t0) / 6000.0])
	for i in 6: Wind.blast(Vector3(i, 1, 0), 3.0, 8.0)
	t0 = Time.get_ticks_usec()
	for i in 6000: sum += Wind.at(Vector3(i % 13 - 6, 1.0 + i % 3, 0.0))
	print("Wind.at: %.2f microseconds with six blasts" % [(Time.get_ticks_usec() - t0) / 6000.0])
	for stage in 2:
		Core.mod.arena.stage = stage
		var line := []
		var most := 0.0; var all := 0.0
		for s in 3600:                  # a minute of wind, sampled at one spot
			Wind._t += DT; Wind._frame = Core.time.frame - 1
			var w := Wind.at(Vector3(0, 1.4, 0))
			all += w.length(); most = maxf(most, w.length())
			if s % 240 == 0: line.append("%.1f" % w.length())
		print("stage %d wind at one spot over a minute: mean %.2f, most %.2f m/s, every 4 s: %s" % [stage, all / 3600.0, most, " ".join(PackedStringArray(line))])
	Core.mod.arena.stage = 0
