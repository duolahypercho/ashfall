extends RefCounted
## Close pictures of the cloth on a real model in the hard moments, from side, back and three quarters:
##   python3 tools/lab.py "only=fighters size=1100x1100" @fighters/anim/cloth_close.gd
## Writes .snaps/fighters-close-{side,back,q}.png. Cells: spin kick (3), knockdown on the back (3), landing (2).

const AIR_V := 6.0
const PARTS := [["roundhouse", [9, 13, 24]], ["knockdown", [6, 20, 80]], ["jump", [46, 62]]]

func run(lab) -> void:
	var f = Core.mod.fighters
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var id := OS.get_environment("SHEET_ID") if OS.has_environment("SHEET_ID") else "raiken"
	Core.fighter_ids[0] = id
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	for view: Array in [["side", Vector3(0, 0.35, 5.2)], ["back", Vector3(-4.8, 1.0, 0.6)], ["q", Vector3(3.3, 1.3, 3.8)]]:
		var cells: Array = []
		for part: Array in PARTS:
			f.rebuild(0, id)
			v.facing = 1.0
			var py := 0.0
			var place := func(y: float):
				if "_pos" in game: game._pos[0] = Vector3(0, y, 0); game._vel[0] = Vector3(0, 0.001 if y > 0.0 else 0.0, 0)
				v.position = Vector3(0, y, 0)
				var mid := Vector3(0, 0.95 + y * 0.6, 0)
				lab.cam([mid + view[1], mid, 24.0])
			place.call(0.0)
			v.play("idle", { fade = 0.0 }); await lab.step(40)
			var args := { restart = true }
			if part[0] == "roundhouse": args.merge({ startup = 0.17, active = 0.09, recovery = 0.34 })
			v.play(part[0], args)
			var last: int = part[1][part[1].size() - 1]
			var i := 0
			while i <= last:
				var clip_now: String = part[0]
				if clip_now == "jump":
					var t := i / 60.0
					py = maxf(0.0, AIR_V * t - 0.5 * 18.5 * t * t)
					if i == 40: v.play("land", { restart = true })
					v.set_locomotion({ vx = 0.0, grounded = py <= 0.0 })
				place.call(py)
				if (part[1] as Array).has(i):
					var img: Image = await lab.image()
					img.resize(550, 550, Image.INTERPOLATE_LANCZOS)
					cells.append(img)
				else: await lab.step(1)
				i += 1
		var out := Image.create(2200, 1100, false, Image.FORMAT_RGB8)
		for k in cells.size(): out.blit_rect(cells[k], Rect2i(0, 0, 550, 550), Vector2i(k % 4 * 550, k / 4 * 550))
		out.save_png("res://.snaps/fighters-close-%s.png" % view[0])
		print("wrote .snaps/fighters-close-%s.png" % view[0])
