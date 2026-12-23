extends RefCounted
## The second set as the game draws it, through Core.mod.fighters.prop(), two close views each:
##   python3 tools/lab.py "only=fighters size=900x900" @fighters/weapons/source/ingame_check.gd --import
## Writes tmp/contact_game.png beside this file. PROPS=a,b picks files.

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3(40, 0, 0), Vector3(44, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	for v in f.views: v.position = Vector3(40, 0, 0); v.visible = false
	var names := ["vajra", "stone_maul", "jian", "knife", "pistol", "keyboard", "chair", "knife_sheath"]
	if OS.has_environment("PROPS"): names = Array(OS.get_environment("PROPS").split(","))
	var cells: Array[Image] = []
	for n: String in names:
		var node: Node3D = f.prop(n)
		lab.check(node != null, "no prop " + n)
		if node == null: continue
		var holder := Node3D.new(); Core.world.add_child(holder); holder.add_child(node)
		var box := AABB()
		var first := true
		var tris := 0
		for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			var t := Transform3D.IDENTITY
			var at: Node = m
			while at != node: t = (at as Node3D).transform * t; at = at.get_parent()
			var b: AABB = (node.transform * t) * m.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
			for s in m.mesh.get_surface_count(): tris += (m.mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		print("%s: %d triangles, size %s, from %s" % [n, tris, box.size.snappedf(0.001), box.position.snappedf(0.001)])
		var upright: bool = n == "chair"
		for view in 2:
			# long weapons lie along the picture; the chair stands and is turned
			var yaw: float = (0.45 if view == 0 else 2.6) if upright else (PI / 2.0 if view == 0 else PI / 2.0 + 0.75)
			var turn := Basis(Vector3.UP, yaw)
			var at := Vector3(0, 1.1, 1.0)
			holder.transform = Transform3D(turn, at - turn * box.get_center())
			var span := maxf(box.size.y, maxf(box.size.z, box.size.x) * (0.62 if upright else 1.0))
			var fov := 24.0
			var fill := 1.06
			var target := at
			if view == 1 and not upright:     # the close look: the hand end or the business end
				var end: float = box.position.z + box.size.z * (0.2 if n in ["jian", "stone_maul"] else 0.5)
				if n in ["jian", "stone_maul"]:
					target = holder.transform * Vector3(box.get_center().x, box.get_center().y, end)
					fill = 0.5
				else: fill = 0.82
			var dist := span * fill * 0.5 / tan(deg_to_rad(fov * 0.5))
			Core.reset_history = true
			lab.cam([target + Vector3(0.0, 0.16 * dist, dist), target, fov])
			await lab.step(12)
			var img: Image = await lab.image()
			img.resize(450, 450, Image.INTERPOLATE_LANCZOS)
			cells.append(img)
		holder.queue_free()
		await lab.step(2)
	var sheet := Image.create(1800, 450 * ceili(cells.size() / 4.0), false, Image.FORMAT_RGB8)
	for i in cells.size(): sheet.blit_rect(cells[i], Rect2i(0, 0, 450, 450), Vector2i(i % 4 * 450, i / 4 * 450))
	sheet.save_png("res://fighters/weapons/source/tmp/contact_game.png")
	print("wrote fighters/weapons/source/tmp/contact_game.png")
