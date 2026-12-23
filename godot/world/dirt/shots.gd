extends RefCounted
## Pictures of everything the ground keeps. The mark field is also written out flat (char red-brown, frost blue-white, glass green-black, dust yellow).
##   python3 tools/lab.py "only=dirt,arena,vsm,gi size=1600x900" @world/dirt/shots.gd

func _field(name: String, rect := Rect2(-9, -5, 18, 10)) -> void:
	var img := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBA8, Core.gpu.rd.texture_get_data(Core.tex.mark, 0))
	var k := 1024.0 / 48.0
	var part := img.get_region(Rect2i(int((rect.position.x + 24.0) * k), int((rect.position.y + 24.0) * k), int(rect.size.x * k), int(rect.size.y * k)))
	var out := Image.create(part.get_width(), part.get_height(), false, Image.FORMAT_RGB8)
	for y in part.get_height():
		for x in part.get_width():
			var m := part.get_pixel(x, y)
			var c := Color(0.55, 0.45, 0.34)
			c = c.lerp(Color(0.04, 0.02, 0.02), m.r)
			c = c.lerp(Color(0.8, 0.92, 1.0), m.g)
			c = c.lerp(Color(0.05, 0.35, 0.3), m.b)
			c = c.lerp(Color(1.0, 0.82, 0.1), m.a)
			out.set_pixel(x, y, c)
	out.resize(out.get_width() * 3, out.get_height() * 3, Image.INTERPOLATE_BILINEAR)
	out.save_png("res://.snaps/%s.png" % name)

func _quiet(lab) -> void:
	Core.mod.game.t = -1e9
	for v in Core.mod.fighters.views: v.position.x = signf(v.position.x) * 11.0
	await lab.step(3)

## In case the ground material has not been given the mark field yet (it reads black with alpha 1 then).
func _bind_marks(n: Node) -> void:
	if n is GeometryInstance3D:
		var mats: Array = [n.material_override]
		if n is MeshInstance3D and n.mesh: for i in n.mesh.get_surface_count(): mats.append(n.get_active_material(i))
		for m in mats:
			if m is ShaderMaterial and m.shader and "mark_map" in m.shader.code + str(m.shader.get_shader_uniform_list()): m.set_shader_parameter("mark_map", Core.shared("mark"))
	for c in n.get_children(): _bind_marks(c)

func run(lab) -> String:
	_bind_marks(Core.world)
	await _quiet(lab)
	var dirt = Core.mod.dirt
	# ---- every brush
	var shapes := [["char", "disc"], ["frost", "disc"], ["glass", "disc"], ["gold", "disc"], ["char", "ring"], ["glass", "branches"], ["char", "spiral"], ["jade", "lotus"]]
	for i in shapes.size():
		dirt.mark({ kind = shapes[i][0], shape = shapes[i][1], pos = Vector3(-6.0 + (i % 4) * 4.0, 0, -2.2 + (i / 4) * 4.4), radius = 1.6 })
	dirt.mark({ kind = "ice", pos = Vector3(-8, 0, 0), pos2 = Vector3(8, 0, 0), radius = 0.35 })
	await lab.step(10)
	_field("dirt-mark-brushes")
	lab.cam([Vector3(0, 6.5, 6.0), Vector3(0, 0, -0.3), 40.0])
	await lab.step(5)
	await lab.snap("dirt-mark-scene")
	# ---- fissure, hot and cold
	dirt.reset()
	await _quiet(lab)
	lab.cam([Vector3(0.6, 2.2, 5.2), Vector3(0, 0, -0.6), 40.0])
	dirt.fissure(Vector3(-2.6, 0, -4.0), Vector3(1.6, 0, 3.0), { heat = 1.0, width = 0.22, depth = 0.55, branches = 4 })
	await lab.step(45)
	await lab.snap("dirt-fissure-hot")
	await lab.step(60 * 14)
	await lab.snap("dirt-fissure-cooling")
	await lab.step(60 * 26)
	await lab.snap("dirt-fissure-cold")
	# ---- broken plates, then knocked again
	dirt.reset()
	await _quiet(lab)
	lab.cam([Vector3(0.3, 1.5, 4.0), Vector3(0, 0.1, -0.4), 38.0])
	dirt.impulse({ type = "crater", pos = Vector3(0, 0, -0.3), radius = 1.5, strength = 1.0, depth = 0.22 })
	await lab.step(420)
	await lab.snap("dirt-plates")
	dirt.impulse({ type = "crater", pos = Vector3(0.9, 0, -0.9), radius = 0.9, strength = 1.2 })
	await lab.step(14)
	await lab.snap("dirt-plates-knocked")
	var tall := 0.0
	for k in 3:
		for it: Dictionary in dirt.sim.pieces.items[k]:
			if it.pos.z > -1.6: tall = maxf(tall, sin(it.tilt) * it.size * 2.3)
	lab.check(tall <= 0.25, "a slab stands higher than 25 cm in the lane: %f" % tall)
	return "tallest slab in the lane %.3f m, pieces %s" % [tall, str(dirt.sim.pieces.count())]
