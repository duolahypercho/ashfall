extends RefCounted
## The matter of a blow, fighter by fighter, in the full game.
## python3 tools/lab.py "size=960x540 part=ult tag=before" @vfx/particles/strike_shots.gd     biggest blow of each ultimate (+4 and +16 frames)
## python3 tools/lab.py "size=960x540 part=hits tag=after" @vfx/particles/strike_shots.gd      a heavy hit (+4, +16) and a light one (+4)
## ids=raiken,enma limits the fighters. Writes .snaps/particles-strike-<part>-<tag>.png, one row per fighter.

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const CELL := Vector2i(480, 270)

func run(lab) -> void:
	var ids: Array = str(lab._opts.ids).split(",") if lab._opts.has("ids") else IDS
	var part := str(lab._opts.get("part", "ult"))
	var cols := 2 if part == "ult" else 3
	var sheet := Image.create(cols * CELL.x, ids.size() * CELL.y, false, Image.FORMAT_RGB8)
	var g: Node = Core.mod.game
	await lab.step(20)
	for r in ids.size():
		var id: String = ids[r]
		var victim := "hitman" if id == "gozan" else "gozan"
		Core.events.emit("match:reset", {})
		g.select(0, id); g.select(1, victim); g.set_mode("versus")
		await lab.step(3)
		g.skip_intro({ gap = 3.4 if part == "ult" else 1.3, meter = 3.0 })
		g._ai_on = [false, false]
		for i in 2: g.sim.pads[i] = g._ai_pads[i]; g._ai_pads[i].clear()
		await lab.step(60)
		var shots: Array = []
		if part == "ult": shots = await _ult(lab, g)
		else: shots = await _hits(lab, g)
		for c in shots.size():
			var img: Image = shots[c]
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(c * CELL.x, r * CELL.y))
	var path := "res://.snaps/particles-strike-%s-%s.png" % [part, lab._opts.get("tag", "after")]
	sheet.save_png(path)
	print("wrote ", path)

func _ult(lab, g: Node) -> Array:
	var sim = g.sim
	var hit := [0.0, -1, false]
	var fn := func(e: Dictionary):
		if not hit[2] and str(e.get("kind", "")) == "super" and e.attacker == 0 and float(e.power) >= maxf(hit[0], 0.99): hit[1] = 0; hit[2] = true
	Core.events.on("hit", fn)
	if lab._opts.has("log"):
		Core.events.on("*", func(type: String, e: Dictionary):
			if type in ["shake", "hitstop", "slowmo", "footstep"] or (hit[2] and hit[1] > 6): return
			print("EV ", hit[1], " ", type, " ", e.get("name", e.get("beat", e.get("id", ""))), " ", e.get("power", "")))
	var shots: Array = []
	if sim.start_ultimate(sim.fighters[0]):
		var guard := 0
		while guard < 1200 and shots.size() < 2:
			guard += 1
			await lab.step(1)
			if hit[1] >= 0:
				hit[1] += 1
				if hit[1] == 4 or hit[1] == 16: shots.append(await lab.image())
	else: print("ultimate did not start")
	Core.events.off("hit", fn)
	return shots

func _hits(lab, g: Node) -> Array:
	var views: Array = Core.mod.fighters.views
	var shots: Array = []
	for power in [0.65, 0.2]:
		var at: Vector3 = views[1].get_point("chest").lerp(views[0].get_point("chest"), 0.25)
		lab.fire("hit", { attacker = 0, victim = 1, pos = at, dir = Vector3(views[0].facing, 0.12, 0).normalized(), power = power, kind = "heavy" if power > 0.5 else "light", move = "heavy", launch = false, counter = false, combo = 1, damage = 60.0, limb = "handR" })
		await lab.step(4)
		shots.append(_near(await lab.image(), at))
		if power > 0.5:
			await lab.step(11)
			shots.append(_near(await lab.image(), at))
		await lab.step(100)
	return shots

## Half the picture around the blow: the matter is small and the fight camera far.
func _near(i: Image, at: Vector3) -> Image:
	var p: Vector2 = Core.camera.unproject_position(at) * (i.get_width() / float(Core.size.x))
	var size := Vector2i(i.get_width() / 2, i.get_height() / 2)
	var from := Vector2i(clampi(int(p.x) - size.x / 2, 0, i.get_width() - size.x), clampi(int(p.y) - size.y / 2, 0, i.get_height() - size.y))
	return i.get_region(Rect2i(from, size))
