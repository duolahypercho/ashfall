extends RefCounted
## Faces of all fighters in the game, one row each: rest, blink, strike, hit, super, knocked out.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=800x800 off=motion_blur,taa" @fighters/anim/faces.gd
## Writes .snaps/fighters-faces-1.png and -2.png (five fighters each). FACE_IDS: comma list.

const Roster := preload("res://game/roster.gd")
const MOMENTS := [["idle", 30], ["idle", 30], ["jab", 7], ["hitHeavy", 6], ["beamFire", 24], ["knockdown", 70]]

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	var ids: Array = Array(OS.get_environment("FACE_IDS").split(",")) if OS.has_environment("FACE_IDS") else Roster.IDS.duplicate()
	var size := 300
	var sheet := 1
	for start in range(0, ids.size(), 5):
		var part := ids.slice(start, start + 5)
		var out := Image.create(size * MOMENTS.size(), size * part.size(), false, Image.FORMAT_RGB8)
		for row in part.size():
			var id: String = part[row]
			f.rebuild(0, id)
			for k in MOMENTS.size():
				var m: Array = MOMENTS[k]
				v.position = Vector3.ZERO; v.look_at_point(null)
				v.play("idle", { fade = 0.0, restart = true }); await lab.step(12)
				v._face._next = 30.0; v._face._blink = 0.0
				var args := { restart = true, fade = 0.04 }
				if m[0] == "jab": args.merge({ startup = 0.09, active = 0.08, recovery = 0.2 })
				v.play(m[0], args)
				await lab.step(m[1])
				if k == 1: v._face._blink = 0.033
				var head: int = v._bone.head
				var fwd: Vector3 = (v._body.global_transform.basis * (v._d[head] * Vector3(0, 0, 1))).normalized()
				var at: Vector3 = v.get_point("face")
				var tall: float = v.HEIGHTS[id] / 1.8
				var from := (fwd + Vector3(0, 0.02, 0.55)).normalized() * 0.95 * tall
				lab.cam([at + from, at, 24.0])
				var img: Image = await lab.image()
				img.resize(size, size, Image.INTERPOLATE_LANCZOS)
				out.blit_rect(img, Rect2i(0, 0, size, size), Vector2i(k * size, row * size))
		out.save_png("res://.snaps/fighters-faces-%d.png" % sheet)
		print("wrote .snaps/fighters-faces-%d.png: %s" % [sheet, ", ".join(part)])
		sheet += 1
