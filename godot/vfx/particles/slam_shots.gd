extends RefCounted
## A slam in the real game, watched from the side: a heavy landing with the victim left lying in it.
## python3 tools/lab.py "size=1280x720 tag=before" @vfx/particles/slam_shots.gd
## Writes .snaps/particles-slam-<tag>.png: 8, 20, 40, 80 ticks after the blow. who=1: the same instant as it is, without particles, without dirt.

func run(lab) -> void:
	var g: Node = Core.mod.game
	var p = Core.mod.particles
	seed(5)
	g.select(0, str(lab._opts.get("a", "gozan"))); g.select(1, str(lab._opts.get("b", "hitman")))
	g.set_mode("versus"); Core.events.emit("match:reset", {})
	g.skip_intro({ gap = 2.0 })
	g._ai_on = [false, false]
	for i in 2: g.sim.pads[i] = g._ai_pads[i]; g._ai_pads[i].clear()
	await lab.step(50)
	g.sim.fighters[1].hp = 1000.0
	var v: Node3D = Core.mod.fighters.views[1]
	var at: Vector3 = v.global_position
	# knock the victim over for real, then add the slam's events where they lie
	g.sim.hit(g.sim.fighters[0], g.sim.fighters[1], { damage = 10.0, hitstun = 40, push = 2.0, power = 0.95, kind = "special", move = "slam", pos = g.sim.fighters[1].pos(1.2), limb = "body", knockdown = true, launch = { vx = 0.5, vy = 2.0 }, hitstop = 10, meter = 0.0, no_counter = true })
	lab.fire("groundbounce", { f = 1, pos = at, speed = 22.0 })
	var shots: Array[Image] = []
	var done := 0
	var who: bool = lab._opts.has("who")
	for t in ([30] if who else [8, 20, 40, 80]):
		await lab.step(t - done); done = t
		if who:
			g.state.paused = true
			await lab.step(2)
			shots.append(await lab.image())
			p.hidden = true
			await lab.step(3)
			shots.append(await lab.image())
			p.hidden = false; Core.toggles.dirt = false
			await lab.step(3)
			shots.append(await lab.image())
			Core.toggles.dirt = true
		else: shots.append(await lab.image())
	var w := 960; var h := 540
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGB8)
	for k in shots.size():
		shots[k].resize(w, h, Image.INTERPOLATE_LANCZOS)
		out.blit_rect(shots[k], Rect2i(0, 0, w, h), Vector2i(k % 2 * w, k / 2 * h))
	var path := "res://.snaps/particles-slam-%s.png" % ("who" if who else str(lab._opts.get("tag", "after")))
	out.save_png(path)
	print("wrote ", path)
