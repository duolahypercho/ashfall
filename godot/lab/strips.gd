extends RefCounted
## Movement strips for looking and for critics: each fighter does the same short programme against an opponent who only stands (or guards), effects off,
## one row per action, eight pictures a row.    WHO=raiken,enma python3 tools/lab.py "size=1280x720" @lab/strips.gd   -> .snaps/strip-<id>.png
const ALL := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
## name, distance, ticks between pictures, [tick, player, action, hold ticks]
const ROWS := [
	["walk", 2.3, 6, [[0, 0, "right", 26], [30, 0, "left", 26]]],
	["light x3", 1.25, 5, [[0, 0, "light", 0], [11, 0, "light", 0], [22, 0, "light", 0]]],
	["heavy", 1.4, 6, [[0, 0, "heavy", 0]]],
	["jump kick", 2.0, 6, [[0, 0, "up", 6], [3, 0, "right", 20], [20, 0, "medium", 0]]],
	["is launched, falls, rises", 1.2, 15, [[0, 1, "down", 12], [3, 1, "heavy", 0]]],
]
const N := 8
const CELL := Vector2i(320, 250)

func run(lab: Node):
	var g: Node = Core.mod.game
	for t in ["energy", "particles", "screen_fx", "motion_blur"]: Core.toggles[t] = false
	var ids: Array = Array(OS.get_environment("WHO").split(",")) if OS.get_environment("WHO") != "" else ALL
	for id: String in ids:
		var sheet := Image.create(CELL.x * N, CELL.y * ROWS.size(), false, Image.FORMAT_RGB8)
		for r in ROWS.size():
			var row: Array = ROWS[r]
			g.select(0, id); g.select(1, "raiken" if id != "raiken" else "hitman"); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = row[1], meter = 1.0 })
			g._ai_on = [false, false]
			for k in 2: g.input.pads[k].clear()
			await lab.step(24)
			var start: int = g.sim.tick; var k := 0; var guard := 0
			var todo: Array = row[3].duplicate(true)
			while k < N and guard < 900:
				var now: int = g.sim.tick - start
				for a: Array in todo:
					if a[0] >= 0 and now >= a[0]:
						if a[3] > 0: g.input.hold(a[1], a[2], true)
						else: g.input.press(a[1], a[2])
						if a[3] > 0: todo.append([-(a[0] + a[3]) - 1, a[1], a[2], 0])
						a[0] = 1 << 20
					elif a[0] < 0 and now >= -(a[0] + 1):
						g.input.release(a[1], a[2]); a[0] = 1 << 20
				if now >= 2 + k * int(row[2]):
					var fa = g.sim.fighters[0]; var fb = g.sim.fighters[1]
					var i: Image = await lab.image()
					# crop round both fighters
					var cam: Camera3D = Core.camera
					var c := cam.unproject_position(Vector3((fa.x + fb.x) * 0.5, maxf(1.0, (fa.y + fb.y) * 0.5 + 0.95), 0.0)) * Vector2(i.get_size()) / Vector2(cam.get_viewport().get_visible_rect().size)
					var h := int(i.get_height() * 0.86); var w := h * CELL.x / CELL.y
					var at := Vector2i(clampi(int(c.x) - w / 2, 0, maxi(0, i.get_width() - w)), clampi(int(c.y) - int(h * 0.56), 0, i.get_height() - h))
					var cut := i.get_region(Rect2i(at, Vector2i(w, h))); cut.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
					sheet.blit_rect(cut, Rect2i(Vector2i.ZERO, CELL), Vector2i(k * CELL.x, r * CELL.y)); k += 1
				else: await lab.step()
				guard += 1
		sheet.save_png("res://.snaps/strip-%s.png" % id); print("wrote strip-", id)
