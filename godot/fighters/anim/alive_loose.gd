extends RefCounted
## Pictures of everything that swings: one sheet per case, one row per fighter, frames left to right.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=600x600 off=motion_blur,taa" @fighters/anim/alive_loose.gd
## Writes .snaps/alive-loose-<case>-<n>.png (five fighters each). ALIVE_IDS, ALIVE_CASES (heavy,stop,land,blast,lie,back,wind).
## ALIVE_OFF=1: the same with the anim_alive switch off.

const Roster := preload("res://game/roster.gd")
const Wind := preload("res://world/wind.gd")
const DT := 1.0 / 60.0
const CELL := 300
## case -> frames (counted from the moment in question) to keep
const CASES := {
	heavy = [4, 9, 14, 19, 27, 40], stop = [1, 7, 13, 21, 33, 54], land = [1, 5, 10, 16, 26, 44],
	blast = [2, 8, 14, 22, 34, 56], lie = [8, 22, 36, 56, 90, 160], back = [2, 8, 14, 20, 30, 50],
	wind = [1, 45, 90, 135, 180, 240]
}

var lab: Node
var v

func run(l) -> void:
	lab = l
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	v.other = null
	if OS.get_environment("ALIVE_OFF") == "1": Core.toggles.anim_alive = false
	var ids: Array = Array(OS.get_environment("ALIVE_IDS").split(",")) if OS.has_environment("ALIVE_IDS") else Roster.IDS.duplicate()
	var cases: Array = Array(OS.get_environment("ALIVE_CASES").split(",")) if OS.has_environment("ALIVE_CASES") else CASES.keys()
	for case: String in cases:
		var sheet := 1
		for start in range(0, ids.size(), 5):
			var part := ids.slice(start, start + 5)
			var frames: Array = CASES[case]
			var out := Image.create(CELL * frames.size(), CELL * part.size(), false, Image.FORMAT_RGB8)
			for row in part.size():
				f.rebuild(0, part[row])
				v.other = null
				await _case(case, part[row], out, row)
			var name := "alive-loose-%s-%d%s" % [case, sheet, "-off" if OS.get_environment("ALIVE_OFF") == "1" else ""]
			out.save_png("res://.snaps/%s.png" % name)
			print("wrote .snaps/%s.png: %s" % [name, ", ".join(part)])
			sheet += 1

func _move(vx: float, y := 0.0, vy := 0.0) -> void:
	v.position.x += vx * DT
	v.position.y = y
	v.set_locomotion({ vx = vx * v.facing, vy = vy, grounded = y <= 0.0, crouch = false })

func _case(case: String, id: String, out: Image, row: int) -> void:
	v.position = Vector3.ZERO; v.facing = 1.0; v.look_at_point(null)
	v.set_locomotion({ vx = 0.0, vy = 0.0, grounded = true, crouch = false })
	v.play("idle", { fade = 0.0, restart = true })
	await lab.step(50)
	var y := 0.0
	var vy := 0.0
	var vx := 0.0
	match case:
		"heavy": v.play("heavy", { restart = true, fade = 0.05 })
		"stop":
			v.play("run", { fade = 0.1, restart = true })
			for i in 50: _move(5.0); await lab.step(1)
			v.play("idle", { fade = 0.12, restart = true })
		"land":
			y = 1.3
			v.play("fall", { fade = 0.0, restart = true })
			while y > 0.0:
				vy -= 22.0 * DT; y = maxf(0.0, y + vy * DT)
				_move(0.0, y, vy); await lab.step(1)
			v.play("land", { restart = true, fade = 0.04 })
		"blast": Wind.blast(v.position + Vector3(1.6, 0.6, 0.5), 7.0, 6.0)
		"wind": pass
		"lie": v.play("knockdown", { restart = true, fade = 0.1 })
		"back":
			v.play("run", { fade = 0.1, restart = true })
			for i in 36: _move(5.0); await lab.step(1)
			v.play("backdash", { restart = true, fade = 0.05 })
			vx = -6.0
	var frames: Array = CASES[case]
	var tall: float = v.HEIGHTS[id]
	var at := 0
	for k in frames.size():
		while at < int(frames[k]) - 1:
			_move(vx); vx = move_toward(vx, 0.0, 16.0 * DT); at += 1
			await lab.step(1)
		var mid := Vector3(v.position.x, v._base_y + tall * (0.3 if case == "lie" else 0.55), 0.0)
		var far := tall * (2.1 if case == "lie" else 2.25) / (float(OS.get_environment("ALIVE_ZOOM")) if OS.has_environment("ALIVE_ZOOM") else 1.0)
		lab.cam([mid + Vector3(0.25, 0.22 if case == "lie" else 0.05, 1.0).normalized() * far, mid, 30.0])
		_move(vx); at += 1
		var img: Image = await lab.image()
		img.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
		out.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(k * CELL, row * CELL))
