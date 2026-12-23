extends RefCounted
## The screen language over real ultimates and over both changes of place.
## python3 tools/lab.py "size=1280x720 off=ui" @render/post/ult_test.gd

var lab: Node
var game: Node
var post: Node

func stand(a: String, b: String) -> void:
	Core.events.emit("match:reset", {})
	game.select(0, a); game.select(1, b); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.4, meter = 3.0 })
	await lab.step(90)

# mean display brightness and share of pixels over 80 % (encoded), every 8th pixel
func brightness() -> Vector2:
	var d := Core.gpu.rd.texture_get_data(Core.tex.out, 0)
	var sum := 0.0; var white := 0; var n := 0
	for y in range(0, Core.out_size.y, 8):
		for x in range(0, Core.out_size.x, 8):
			var o := (y * Core.out_size.x + x) * 8
			var c := Color(d.decode_half(o), d.decode_half(o + 2), d.decode_half(o + 4)).linear_to_srgb()
			var l := c.get_luminance(); sum += l; n += 1
			if l > 0.8: white += 1
	return Vector2(sum / n, 100.0 * white / n)

func run(l: Node) -> Variant:
	lab = l; game = Core.mod.game; post = Core.mod.post
	var report := {}
	await lab.step(30)

	# ---- one drawn frame per ultimate, three drawings long, on the last strike
	for id: String in ["gozan", "raiken", "kuroha"]:
		await stand(id, "enma")
		game.sim.fighters[1].hp = 1000.0
		var sim: Variant = game.sim
		var powers: Array = []
		var rec := func(h: Dictionary): powers.append(snappedf(h.power, 0.01))
		Core.events.on("hit", rec)
		lab.check(sim.start_ultimate(sim.fighters[0]), id + ": the ultimate did not start")
		var frames := 0; var drawings := 0; var run_len := 0; var most := 0; var at := -1; var hit_count := 0
		var guard := 0
		while sim.cine != null and guard < 1200:
			guard += 1
			await lab.step()
			if post.fx.impact_drawing() >= 0:
				if run_len == 0: frames += 1; at = powers.size()
				run_len += 1; drawings = maxi(drawings, run_len)
			else: run_len = 0
			most = maxi(most, post.fx.flashes.size())
		hit_count = powers.size()
		for i in 60:
			await lab.step()
			if post.fx.impact_drawing() >= 0:
				if run_len == 0: frames += 1
				run_len += 1
			else: run_len = 0
		Core.events.off("hit", rec)
		report[id] = { strikes = hit_count, drawn_frames = frames, frames_long = drawings, on_strike = at, powers = str(powers), flashes_in_a_second = most }
		lab.check(frames == 1 and drawings == 3 and at == hit_count and most <= 3, "%s: %d drawn frames (%d long) on strike %d of %d" % [id, frames, drawings, at, hit_count])

	# ---- the double ultimate, there and back: nothing from post while the glass owns the picture
	await stand("raiken", "enma")
	for trip in 2:
		var sim: Variant = game.sim
		var from: int = sim.stage
		if trip == 1:
			await lab.step(90)
			for f in sim.fighters: f.meter = 3.0; f.hp = 1000.0
		var seen := { brk = -1, ent = -1 }
		var now := [0]
		var b := func(_e): seen.brk = now[0]
		var e := func(_e): seen.ent = now[0]
		Core.events.on("stage:break", b); Core.events.on("stage:enter", e)
		lab.check(sim.start_ultimate(sim.fighters[0]), "the first ultimate did not start (trip %d)" % trip)
		await lab.step(4); game.input.press(1, "ultimate"); await lab.step(4)
		lab.check(sim.cine != null and sim.cine.dual, "no double ultimate (trip %d)" % trip)
		var guard := 0; var added := 0.0; var line: Array = []; var shots: Array[Image] = []
		while guard < 900 and (sim.cine != null or (seen.ent >= 0 and now[0] < seen.ent + 90)):
			guard += 1; now[0] += 1
			if sim.cine != null and sim.cine.dual and sim.cine.part_name() == "dualLock" and sim.cine.pt % 5 == 0: game.input.press(0, "light")
			await lab.step()
			var inside: bool = seen.brk >= 0 and now[0] > seen.brk and (seen.ent < 0 or now[0] < seen.ent + 60)
			if not inside and not (seen.ent >= 0 and now[0] < seen.ent + 90): continue
			var f: PackedFloat32Array = post._f
			# flash rgb, drawn frame, radial zoom, exposure above 1 or below
			if inside: added = maxf(added, maxf(maxf(f[12] + f[13] + f[14], f[20]), maxf(f[9], absf(f[0] - 1.0))))
			if (now[0] - seen.brk) % 6 != 0: continue
			var br := brightness()
			if br.x < 0.16:
				await lab.snap("post-stage-dark-%d-%d" % [trip, now[0] - seen.brk], 0.5); now[0] += 1
				print("dark frame %d: kick %.2f vignette %.2f drawn %.2f desat %.2f part %s" % [now[0] - seen.brk, f[0], f[31], f[20], f[15], sim.cine.part_name() if sim.cine else "-"])
			line.append([now[0] - seen.brk, snappedf(br.x, 0.01), snappedf(br.y, 0.1), sim.stage])
			if (now[0] - seen.brk) % 12 == 0:
				var i: Image = await lab.image(); now[0] += 1
				i.resize(320, 180, Image.INTERPOLATE_BILINEAR); shots.append(i)
		Core.events.off("stage:break", b); Core.events.off("stage:enter", e)
		var out := Image.create(320 * 4, 180 * ceili(shots.size() / 4.0), false, Image.FORMAT_RGB8)
		for k in shots.size(): out.blit_rect(shots[k], Rect2i(0, 0, 320, 180), Vector2i(k % 4 * 320, k / 4 * 180))
		out.save_png("res://.snaps/post-stage-%d.png" % trip)
		var timeline := ""
		for k in line.size(): timeline += "%d:%.2f/%.0f%% " % [line[k][0], line[k][1], line[k][2]]
		report["trip%d" % trip] = { from = from, to = sim.stage, break_to_enter = seen.ent - seen.brk, post_added = added, mean_and_white_over_80 = timeline }
		lab.check(seen.brk >= 0 and seen.ent > seen.brk and sim.stage == 1 - from, "no change of place (trip %d)" % trip)
		lab.check(added < 0.001, "post added light or zoom during the change of place: %.3f" % added)
	return report
