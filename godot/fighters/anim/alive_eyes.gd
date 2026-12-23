extends RefCounted
## Every fighter's eyes close up: ahead, its own left, its own right, up, down, blink. One row per fighter.
## ALIVE_LIDS=1: open, half shut, shut (.snaps/alive-lids-1.png and -2.png).
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=900x450 off=motion_blur,taa" @fighters/anim/alive_eyes.gd
## Writes .snaps/alive-eyes-1.png and -2.png (five fighters each). ALIVE_IDS: comma list. ALIVE_FOV: tighter or wider.

const Roster := preload("res://game/roster.gd")
const LOOKS := [Vector2(0, 0), Vector2(28, 0), Vector2(-28, 0), Vector2(0, 18), Vector2(0, -15), Vector2(0, 0)]

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	var ids: Array = Array(OS.get_environment("ALIVE_IDS").split(",")) if OS.has_environment("ALIVE_IDS") else Roster.IDS.duplicate()
	var w := 450
	var h := 225
	var sheet := 1
	for start in range(0, ids.size(), 5):
		var part := ids.slice(start, start + 5)
		var lids := OS.get_environment("ALIVE_LIDS") == "1"
		var out := Image.create(w * (3 if lids else LOOKS.size()), h * part.size(), false, Image.FORMAT_RGB8)
		for row in part.size():
			var id: String = part[row]
			f.rebuild(0, id)
			v.position = Vector3.ZERO; v.look_at_point(null)
			v.play("idle", { fade = 0.0, restart = true }); await lab.step(12)
			for k in (3 if lids else LOOKS.size()):
				v._face.force = Vector2.ZERO if lids else LOOKS[k]
				v._face._next = 30.0; v._face._blink = 0.0
				await lab.step(2)
				if lids and k > 0:        # hold the lids where they are wanted
					v._face.hold_lids = 0.5 if k == 1 else 1.0
					await lab.step(2)
				elif k == 5: v._face._blink = 0.033
				var head: int = v._bone.head
				var fwd: Vector3 = (v._body.global_transform.basis * (v._d[head] * Vector3(0, 0, 1))).normalized()
				var at: Vector3 = v.get_point("face") - Vector3(0, 0.022, 0) * v.HEIGHTS[id] / 1.8
				var tall: float = v.HEIGHTS[id] / 1.8
				lab.cam([at + fwd * 0.6 * tall, at, float(OS.get_environment("ALIVE_FOV")) if OS.has_environment("ALIVE_FOV") else 13.0])
				var img: Image = await lab.image()
				img.resize(w, h, Image.INTERPOLATE_LANCZOS)
				out.blit_rect(img, Rect2i(0, 0, w, h), Vector2i(k * w, row * h))
		var name := "alive-%s-%d" % ["lids" if lids else "eyes", sheet]
		out.save_png("res://.snaps/%s.png" % name)
		print("wrote .snaps/%s.png: %s" % [name, ", ".join(part)])
		sheet += 1
