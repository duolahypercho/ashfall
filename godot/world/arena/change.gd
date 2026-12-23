extends RefCounted
## python3 tools/lab.py "only=arena,game,dirt,fighters,energy,particles,vsm,gi,post,ui" @world/arena/change.gd
## The real double ultimate, every frame from the crack on: how much of the picture is nearly white, and a sheet to look at.
## CHANGE_TAG names the sheet.

func white(i: Image) -> float:
	var s := i.duplicate() as Image
	s.resize(320, 180, Image.INTERPOLATE_BILINEAR)
	var d := s.get_data(); var n := 0
	for p in range(0, d.size(), 3):
		if d[p] > 204 and d[p + 1] > 204 and d[p + 2] > 204: n += 1
	return n / (320.0 * 180.0)

func run(lab):
	var g = Core.mod.game
	g.select(0, "kuroha"); g.select(1, "seiran")
	g.set_mode("versus")
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	g.input.press(0, "ultimate"); await lab.step(12); g.input.press(1, "ultimate")
	await lab.until("stage:break")
	var frames: Array[Image] = []
	var shares := []
	for k in 130:
		var i: Image = await lab.image()
		shares.append(snappedf(white(i) * 100.0, 1.0))
		if k % 5 == 0 and frames.size() < 24:
			i.resize(400, 225, Image.INTERPOLATE_LANCZOS); frames.append(i)
	var out := Image.create(1600, 1350, false, Image.FORMAT_RGB8)
	for k in frames.size(): out.blit_rect(frames[k], Rect2i(0, 0, 400, 225), Vector2i(k % 4 * 400, k / 4 * 225))
	out.save_png(lab.DIR + "arena-change%s.png" % OS.get_environment("CHANGE_TAG"))
	var over := 0; var run_ := 0; var longest := 0
	for v in shares:
		if v > 50.0: over += 1
		run_ = run_ + 1 if v > 30.0 else 0
		longest = maxi(longest, run_)
	return "stage %d, worst near-white share %.0f %%, frames over half white %d, longest run over 30 %% %d\nper frame %% %s" % [Core.mod.arena.stage, shares.max(), over, longest, str(shares)]
