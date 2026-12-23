extends RefCounted
## The frame the hit freeze holds: above without the view running on, below with it. .snaps/fighters-freeze.png
## python3 tools/lab.py "only=fighters size=640x640" @fighters/anim/freeze_test.gd
const DT := 1.0 / 60.0
const CASES := [["raiken", "cross"], ["hitman", "jab"], ["enma", "heavy"], ["seiran", "uppercut"]]

func run(lab) -> void:
	var fighters = Core.mod.fighters
	var views: Array = fighters.views
	for v in views: v.threaded = false
	var game = Core.mod.get("game")
	if game and "_script" in game: game._script = []
	views[1].position = Vector3(40, 0, 0)
	var v = views[0]
	var size := 420
	var out := Image.create(size * CASES.size(), size * 2, false, Image.FORMAT_RGB8)
	for i in CASES.size():
		fighters.rebuild(0, CASES[i][0])
		for row in 2:
			v.position = Vector3.ZERO; v._started = false; v._last_facing = 0.0
			v.play("idle", { fade = 0.0, restart = true }); v.step(DT, DT)
			v.play(CASES[i][1], { restart = true })
			var strike: float = v._phase.x
			while v._t + DT < strike - DT: v.step(DT, DT)          # the tick of the hit, one to two ticks short
			v.time_scale = 0.0
			if row == 1: v.landed()
			for k in 6: v.step(DT, DT)
			var ahead: float = v._ahead
			var reach := 0.0
			for part in ["handL", "handR", "footL", "footR", "weaponTip"]:
				reach = maxf(reach, (v.get_point(part).x - v.position.x) * v.facing)
			print("%-7s %-9s %s: clip time %.3f of strike %.3f, furthest point %.3f m ahead" % [CASES[i][0], CASES[i][1], "run on" if row == 1 else "frozen", v._t, strike, reach])
			var at: Vector3 = v.position + Vector3(0.2, v.HEIGHTS[CASES[i][0]] * 0.55, 0)
			if game and "_pos" in game: game._pos[0] = v.position; game._vel[0] = Vector3.ZERO
			var keep: Vector3 = v.position
			lab.cam([at + Vector3(0.12, 0.08, 1.0).normalized() * v.HEIGHTS[CASES[i][0]] * 2.5, at, 30.0])
			if game: game.hitstop = 10.0          # the stand-in match keeps the views stopped
			var img: Image = await lab.image()
			v.position = keep
			if game: game.hitstop = 0.0
			img = img.get_region(Rect2i((img.get_width() - img.get_height()) / 2, 0, img.get_height(), img.get_height()))
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
			img.convert(Image.FORMAT_RGB8)
			out.blit_rect(img, Rect2i(0, 0, size, size), Vector2i(i * size, row * size))
			v.time_scale = 1.0
			if row == 1:
				for k in 4: v.step(DT, DT)
				print("        ran ahead %.1f ticks, left after 4 ticks: %.1f" % [ahead / DT, v._ahead / DT])
	out.save_png("res://.snaps/fighters-freeze.png")
	print("wrote .snaps/fighters-freeze.png")
