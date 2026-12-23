extends RefCounted
## One continuous performance to judge the cloth: run, stop, jump, land, spin kick. Rows: side and back, cloth on and off.
##   python3 tools/lab.py "only=fighters size=1280x960" @fighters/anim/cloth_sheet.gd
## Writes .snaps/fighters-cloth.png. Environment: SHEET_ID (fighter, default raiken).

const DT := 1.0 / 60.0
## [clip, frames, ground speed at start, at end, moments to take (frames into the part)]
const PARTS := [["run", 54, 7.2, 7.2, [30, 40, 50]], ["idle", 34, 5.0, 0.0, [4, 12, 30]], ["jump", 40, 0.0, 0.0, [8, 18, 32]], ["land", 22, 0.0, 0.0, [3, 12]], ["roundhouse", 36, 0.0, 0.0, [6, 12, 17, 26]]]

func run(lab) -> void:
	var f = Core.mod.fighters
	var game = Core.mod.game
	if "_script" in game: game._script = []
	var id := OS.get_environment("SHEET_ID") if OS.has_environment("SHEET_ID") else "raiken"
	Core.fighter_ids[0] = id
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	if "_pos" in game: game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var cw := 220; var ch := 300
	var rows := []
	for view in ["side", "back"]:
		for cloth in [true, false]:
			Core.toggles.cloth = cloth
			f.rebuild(0, id)
			v.facing = 1.0
			var x := -3.0
			var cells: Array = []
			var place := func(px: float, py: float):
				if "_pos" in game: game._pos[0] = Vector3(px, py, 0); game._vel[0] = Vector3(0, 0.001 if py > 0.0 else 0.0, 0)
				v.position = Vector3(px, py, 0)
				var mid := Vector3(px, 1.0 + py * 0.6, 0)
				var from := Vector3(0, 0.25, 7.6) if view == "side" else Vector3(-6.8, 0.9, 2.2)
				lab.cam([mid + from, mid, 21.0])
			place.call(x, 0.0)
			v.play("idle", { fade = 0.0 }); await lab.step(40)
			for part: Array in PARTS:
				var clip: String = part[0]
				var args := { restart = true }
				if clip == "roundhouse": args.merge({ startup = 0.17, active = 0.09, recovery = 0.34 })
				v.play(clip, args)
				for i in part[1]:
					var speed := lerpf(part[2], part[3], minf(1.0, float(i) / (part[1] * 0.45)))
					x += speed * DT
					var y := 0.0
					if clip == "jump":
						var t: float = i * DT
						y = maxf(0.0, 6.0 * t - 0.5 * 18.5 * t * t)
					v.set_locomotion({ vx = speed, vy = 0.0, grounded = y <= 0.0 })
					place.call(x, y)
					if (part[4] as Array).has(i):
						var img: Image = await lab.image()
						img = img.get_region(Rect2i((img.get_width() - img.get_height() * cw / ch) / 2, 0, img.get_height() * cw / ch, img.get_height()))
						img.resize(cw, ch, Image.INTERPOLATE_LANCZOS)
						cells.append(img)
					else: await lab.step(1)
			rows.append(cells)
	Core.toggles.cloth = true
	var cols: int = rows[0].size()
	var out := Image.create(cw * cols, ch * rows.size() + 12, false, Image.FORMAT_RGB8)
	out.fill(Color(0.08, 0.08, 0.08))
	for r in rows.size():
		for i in cols: out.blit_rect(rows[r][i], Rect2i(0, 0, cw, ch), Vector2i(i * cw, r * ch + (12 if r >= 2 else 0)))
		for px in cw * cols: out.set_pixel(px, r * ch + (12 if r >= 2 else 0), Color(1, 0.8, 0.2) if r % 2 == 0 else Color(0.9, 0.2, 0.2))
	out.save_png("res://.snaps/fighters-cloth.png")
	print("wrote .snaps/fighters-cloth.png  (%d chains)" % v._cloth.count())
