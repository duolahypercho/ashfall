extends RefCounted
## One ultimate, a picture every 8 frames (0.13 s), to see that smoke never hides a fighter.
## python3 tools/lab.py "size=1280x720 who=gozan vs=hitman" @vfx/particles/ult_shots.gd
## Writes .snaps/particles-ult-<who>-N.png, 20 pictures a sheet. part=particles-off the same fight without this module's smoke.

func run(lab: Node) -> void:
	var g: Node = Core.mod.game
	var who := str(lab._opts.get("who", "gozan"))
	g.select(0, who); g.select(1, str(lab._opts.get("vs", "hitman")))
	g.skip_intro({ meter = 3.0, gap = 2.2 })
	g._ai_on = [false, false]
	for i in 2: g.sim.pads[i] = g._ai_pads[i]; g._ai_pads[i].clear()
	await lab.step(40)
	lab.check(g.sim.start_ultimate(g.sim.fighters[0]), "the ultimate starts")
	var shots: Array[Image] = []
	var sheet := 0
	var after := 0
	for n in 130:
		await lab.step(7)
		var i: Image = await lab.image()
		i.resize(384, 216, Image.INTERPOLATE_BILINEAR)
		shots.append(i)
		if g.sim.cine == null: after += 1
		if shots.size() == 20 or after > 14:
			var out := Image.create(384 * 4, 216 * 5, false, Image.FORMAT_RGB8)
			for k in shots.size(): out.blit_rect(shots[k], Rect2i(0, 0, 384, 216), Vector2i(k % 4 * 384, k / 4 * 216))
			out.save_png("res://.snaps/particles-ult-%s-%d.png" % [who, sheet])
			print("wrote .snaps/particles-ult-%s-%d.png (ticks %d..)" % [who, sheet, sheet * 160])
			shots.clear(); sheet += 1
			if after > 14: return
