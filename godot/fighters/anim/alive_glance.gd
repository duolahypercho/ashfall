extends RefCounted
## A blast beside a standing fighter: the eyes go first, the head after them. Prints eye and head angles per frame and writes
## .snaps/alive-glance-<id>.png (frames left to right, then the next row).
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=600x600 off=motion_blur,taa" @fighters/anim/alive_glance.gd
## ALIVE_IDS: comma list (default raiken,jackpot,hisame).

const FRAMES := [0, 3, 5, 7, 9, 12, 16, 22, 30, 42, 56, 70]
const CELL := 300

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	var ids: Array = Array(OS.get_environment("ALIVE_IDS").split(",")) if OS.has_environment("ALIVE_IDS") else ["raiken", "jackpot", "hisame"]
	for id: String in ids:
		f.rebuild(0, id)
		v.other = null
		v.position = Vector3.ZERO; v.facing = 1.0
		var tall: float = v.HEIGHTS[id]
		v.look_at_point(Vector3(3.0, tall * 0.88, 0.0))
		v.play("idle", { fade = 0.0, restart = true }); await lab.step(60)
		var head: Vector3 = v.get_point("face")
		var cam := [head + Vector3(1.0, 0.0, 0.7).normalized() * 1.05 * tall / 1.8, head + Vector3(0, -0.02, 0), 20.0]
		lab.cam(cam)
		await lab.step(2)
		var out := Image.create(CELL * 6, CELL * 2, false, Image.FORMAT_RGB8)
		var blast := head + Vector3(2.4, 0.5, 4.0)
		var at := -1
		var log := PackedStringArray()
		v._face._next = 30.0; v._face._blink = 0.0
		for k in FRAMES.size():
			while at < int(FRAMES[k]):
				if at == 0: lab.fire("world:break", { kind = "stone", pos = blast, size = 2.0, dir = Vector3.RIGHT, power = 1.0 })
				at += 1
				var img: Image = await lab.image()
				log.append("%d: eye %.0f/%.0f head %.0f" % [at, v._face.gaze.x, v._face.gaze.y, v._look_yaw])
				if at == int(FRAMES[k]):
					img.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
					out.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(k % 6 * CELL, k / 6 * CELL))
		out.save_png("res://.snaps/alive-glance-%s.png" % id)
		print("wrote .snaps/alive-glance-%s.png  (blast at frame 1)\n%s" % [id, " | ".join(log.slice(0, 30))])
