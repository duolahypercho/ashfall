extends RefCounted
## Close pictures of faces and grips:  python3 tools/lab.py "only=fighters size=900x900" @fighters/anim/closeups.gd
## .snaps/fighters-face.png: neutral, blink, jab, hit, super, knocked out (RAIKEN, or FACE_ID).
## .snaps/fighters-grips.png: per armed fighter both hands in the stance and at the hit of two weapon moves.

const DT := 1.0 / 60.0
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
	var face_id := OS.get_environment("FACE_ID") if OS.has_environment("FACE_ID") else "raiken"
	f.rebuild(0, face_id)
	var cells := []
	for c: Array in [["idle", 30, false], ["idle", 30, true], ["jab", 0, false], ["hitHeavy", 6, false], ["beamFire", 24, false], ["knockdown", 70, false]]:
		v.position = Vector3.ZERO
		v.look_at_point(null)
		v.play("idle", { fade = 0.0, restart = true }); await lab.step(20)
		v._face._next = 9.0; v._face._blink = 0.0
		var args := { restart = true, fade = 0.04 }
		if c[0] == "jab": args.merge({ startup = 0.09, active = 0.08, recovery = 0.2 })
		v.play(c[0], args)
		await lab.step(int(c[1]) if c[0] != "jab" else 7)
		if c[2]:
			v._face._blink = 0.033            # the middle of a blink
			v._face._next = 9.0
		var head: Vector3 = v.get_point("face")
		var from := Vector3(0.42, 0.02, 0.36) if c[0] != "knockdown" else Vector3(0.1, 0.8, 0.45)
		lab.cam([head + from, head, 20.0])
		var img: Image = await lab.image()
		img.resize(450, 450, Image.INTERPOLATE_LANCZOS)
		cells.append(img)
	_save(cells, 3, "fighters-face")
	cells = []
	var armed := { enma = ["idle", "heavy", "uppercut"], hisame = ["idle", "jab", "heavy"], wukong = ["idle", "jab", "heavy"], seiran = ["idle", "jab", "heavy"], hitman = ["idle", "fireball", "sig2"] }
	for id: String in armed:
		f.rebuild(0, id)
		for clip: String in armed[id]:
			v.position = Vector3.ZERO
			v.play("idle", { fade = 0.0, restart = true }); await lab.step(20)
			var c = v._lib.find(id, clip)
			var args := { restart = true, fade = 0.04 }
			if c.strike > 0.0: args.merge({ startup = c.strike, active = c.recover - c.strike, recovery = c.dur - c.recover })
			v.play(clip, args)
			await lab.step(int(c.strike * 60.0) + 2 if c.strike > 0.0 else 20)
			var at: Vector3 = (v.get_point("handR") + v.get_point("handL")) * 0.5
			var far: float = 1.5 + v.get_point("handR").distance_to(v.get_point("handL")) * 1.6
			lab.cam([at + Vector3(0.45, 0.25, 1.0).normalized() * far, at, 30.0])
			var img: Image = await lab.image()
			img.resize(450, 450, Image.INTERPOLATE_LANCZOS)
			cells.append(img)
	_save(cells, 3, "fighters-grips")

func _save(cells: Array, cols: int, name: String) -> void:
	var out := Image.create(450 * cols, 450 * ceili(cells.size() / float(cols)), false, Image.FORMAT_RGB8)
	for i in cells.size(): out.blit_rect(cells[i], Rect2i(0, 0, 450, 450), Vector2i(i % cols * 450, i / cols * 450))
	out.save_png("res://.snaps/%s.png" % name)
	print("wrote .snaps/%s.png" % name)
