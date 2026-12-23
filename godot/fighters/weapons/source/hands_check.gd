extends RefCounted
## Weapons as they are seen: in the fighter's hand (near) and from the fight camera, in both arenas.
##   TAG=after python3 tools/lab.py "only=fighters,arena,gi,vsm,post size=1920x1080" @fighters/weapons/source/hands_check.gd
## Columns: caldera near, caldera fight, Hollow near, Hollow fight. SET=1 or 2; ITEMS=knife,maul picks rows.
## With tmp/hands_before_<set>.png present, also writes tmp/compare_<set>.png (before | after).

const CELL := 400
const ROWS := {
	"1": ["knife", "knife_sheath", "pistol", "stone_maul", "stone_maul_swing", "chair"],
	"2": ["rifle", "bazooka", "naginata", "staff", "kanabo", "spear"],
	"3": ["desk", "knife_sheath", "knife", "pistol", "kanabo", "spear"]
}
const WHO := { knife = "hitman", knife_sheath = "hitman", pistol = "hitman", rifle = "hitman", bazooka = "hitman", stone_maul = "gozan", naginata = "hisame", staff = "wukong", kanabo = "enma", spear = "enma", chair = "jackpot", desk = "jackpot" }

func run(lab) -> void:
	var tag := OS.get_environment("TAG") if OS.has_environment("TAG") else "now"
	var set_ := OS.get_environment("SET") if OS.has_environment("SET") else "1"
	var rows: Array = ROWS[set_]
	if OS.has_environment("ITEMS"): rows = Array(OS.get_environment("ITEMS").split(","))
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3(-1.2, 0, 0), Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	f.views[1].visible = false
	var v = f.views[0]
	v.threaded = false
	var sheet := Image.create(CELL * 4, CELL * rows.size(), false, Image.FORMAT_RGB8)
	for stage in 2:
		Core.mod.arena.set_stage(stage)
		await lab.step(90)
		for r in rows.size():
			var row: String = rows[r]
			var item := row.trim_suffix("_swing")
			f.rebuild(0, WHO[item])
			v.position = Vector3(-1.2, 0, 0); v.facing = 1.0
			v.look_at_point(null)
			v.play("idle", { fade = 0.0, restart = true })
			var clip = v._clip
			var old_hold: Array = clip.hold
			var held := "" if item in ["knife_sheath", "chair", "desk"] else item
			if item == "chair": held = "chair"
			clip.hold = [[0.0, { weaponR = held, weaponL = "" }]]
			Core.reset_history = true
			await lab.step(45)
			if row.ends_with("_swing"):          # the heavy blow, stopped where it lands
				clip.hold = old_hold
				v.play("heavy", { restart = true, fade = 0.04, startup = 0.35, active = 0.3, recovery = 0.4 })
				clip = v._clip
				old_hold = clip.hold
				clip.hold = [[0.0, { weaponR = held, weaponL = "" }]]
				await lab.step(24)
				v.time_scale = 0.0
			if item == "desk":          # JACKPOT's third ultimate part, at the first slam
				clip.hold = old_hold
				v.play("ult3", { restart = true, fade = 0.04 })
				clip = v._clip
				old_hold = clip.hold
				await lab.step(13)
				v.time_scale = 0.0
				lab.check(v._props.has("desk") and (v._props.desk.node as Node3D).visible, "no desk in ult3")
			var centre := Vector3.ZERO
			var length := 0.4
			var list: Array = v._stowed if item == "knife_sheath" else v._attach
			for e: Dictionary in list:
				if e.name != item: continue
				var inner := e.inner as Node3D
				var box := AABB(); var first := true
				for m: MeshInstance3D in e.meshes:
					var b: AABB = m.global_transform * m.mesh.get_aabb()
					box = b if first else box.merge(b)
					first = false
				centre = box.get_center(); length = box.get_longest_axis_size()
			if item == "desk" and v._props.has("desk"):
				centre = (v._props.desk.node as Node3D).global_transform * Vector3(0, 0.6, 0); length = 1.5
			# near: from the camera side, a little to the front
			var dist := clampf(length * 2.2, 0.62, 5.6)
			var from := Vector3(0.45, 0.2, 1.0).normalized() if not item in ["knife_sheath", "desk"] else Vector3(0.15, 0.1, 1.0).normalized()
			lab.cam([centre + from * dist, centre, 30.0])
			await lab.step(20)
			var img: Image = await lab.image()
			var h := img.get_height()
			var near := img.get_region(Rect2i((img.get_width() - h) / 2, 0, h, h))
			near.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(near, Rect2i(0, 0, CELL, CELL), Vector2i(stage * 2 * CELL, r * CELL))
			# the fight camera: cut out around the fighter at the picture's own pixels
			lab.cam([Vector3(0, 1.7, 7.6), Vector3(0, 1.15, 0), 34.0])
			await lab.step(20)
			img = await lab.image()
			var at: Vector2 = Core.camera.unproject_position(Vector3(-1.2, 1.2, 0)) * (float(img.get_width()) / float(Core.view.size.x))
			var side := int(img.get_height() * 0.58)
			var far := img.get_region(Rect2i(clampi(int(at.x) - side / 2, 0, img.get_width() - side), clampi(int(at.y) - side / 2, 0, img.get_height() - side), side, side))
			far.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(far, Rect2i(0, 0, CELL, CELL), Vector2i((stage * 2 + 1) * CELL, r * CELL))
			clip.hold = old_hold
			v.time_scale = 1.0
	var path := "res://fighters/weapons/source/tmp/hands_%s_%s.png" % [tag, set_]
	sheet.save_png(path)
	print("wrote " + path)
	var before := "res://fighters/weapons/source/tmp/hands_before_%s.png" % set_
	if tag != "before" and FileAccess.file_exists(before) and not OS.has_environment("ITEMS"):
		var old := Image.load_from_file(before)
		old.convert(Image.FORMAT_RGB8)
		var both := Image.create(sheet.get_width() * 2 + 24, sheet.get_height(), false, Image.FORMAT_RGB8)
		both.fill(Color.WHITE)
		both.blit_rect(old, Rect2i(Vector2i.ZERO, old.get_size()), Vector2i.ZERO)
		both.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i(sheet.get_width() + 24, 0))
		both.save_png("res://fighters/weapons/source/tmp/compare_%s.png" % set_)
		print("wrote compare_%s" % set_)
