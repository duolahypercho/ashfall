extends SceneTree
## Loads each imported GLB in Godot, prints size, axes, nodes and triangles, and renders four views per file.
## Run by check.sh from a throwaway project in tmp/gd, so the game's own project and import cache are not touched.

var cam: Camera3D
var vp: SubViewport
var label: Label

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var names := Array(OS.get_cmdline_user_args())
	vp = SubViewport.new(); vp.size = Vector2i(800, 600); vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X; vp.own_world_3d = true
	root.add_child(vp)
	var env := Environment.new()
	var sky := Sky.new(); var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.55, 0.62, 0.78); sm.sky_horizon_color = Color(0.95, 0.9, 0.84); sm.ground_horizon_color = Color(0.5, 0.45, 0.4); sm.ground_bottom_color = Color(0.16, 0.14, 0.13)
	sky.sky_material = sm
	env.sky = sky; env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.17, 0.175, 0.19)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.7
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.ssao_enabled = true; env.ssao_radius = 0.05
	var we := WorldEnvironment.new(); we.environment = env; vp.add_child(we)
	for l: Array in [[Vector3(-35, -120, 0), Color(1.0, 0.92, 0.82), 1.7, true], [Vector3(-20, 60, 0), Color(0.6, 0.7, 1.0), 0.7, false], [Vector3(-55, -20, 0), Color(1, 1, 1), 0.7, false]]:
		var d := DirectionalLight3D.new(); d.rotation_degrees = l[0]; d.light_color = l[1]; d.light_energy = l[2]; d.shadow_enabled = l[3]
		d.directional_shadow_max_distance = 12.0
		vp.add_child(d)
	cam = Camera3D.new(); cam.fov = 24.0; vp.add_child(cam); cam.current = true
	for n: String in names:
		await _one(n)
	quit()

func _walk(node: Node, depth: int, xf: Transform3D, out: Dictionary) -> void:
	if node is Node3D: xf = xf * (node as Node3D).transform
	if depth > 0:
		var p := xf.origin
		out.tree.append("%s%s %s (%.3f, %.3f, %.3f)" % ["  ".repeat(depth - 1), node.name, "mesh" if node is MeshInstance3D else "node", p.x, p.y, p.z])
	if node is MeshInstance3D:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		var box := xf * mesh.get_aabb()
		out.box = box if out.box == null else (out.box as AABB).merge(box)
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			out.tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var m := mesh.surface_get_material(s) as BaseMaterial3D
			if m: out.mats[m.resource_name] = "albedo %s normal %s rough %s metal %s ao %s emission %s" % [_sz(m.albedo_texture), _sz(m.normal_texture), _sz(m.roughness_texture), _sz(m.metallic_texture), _sz(m.ao_texture), _sz(m.emission_texture)]
	for c in node.get_children():
		_walk(c, depth + 1, xf, out)

func _sz(t: Texture2D) -> String:
	return "-" if t == null else str(t.get_width())

func _one(n: String) -> void:
	var scene := load("res://%s.glb" % n) as PackedScene
	if scene == null:
		print("CHECK FAILED cannot load ", n); return
	var inst := scene.instantiate() as Node3D
	vp.add_child(inst)
	var out := { tree = [], box = null, tris = 0, mats = {} }
	_walk(inst, 0, Transform3D.IDENTITY, out)
	var box: AABB = out.box
	print("== %s  tris %d  materials %d  size x %.3f y %.3f z %.3f  from %s to %s" % [n, out.tris, out.mats.size(), box.size.x, box.size.y, box.size.z, str(box.position.snappedf(0.001)), str(box.end.snappedf(0.001))])
	for m: String in out.mats: print("   material ", m, ": ", out.mats[m])
	for t: String in out.tree: print("   ", t)
	if OS.get_environment("NO_PICTURES") == "":
		await _pictures(n, box, inst)
	inst.queue_free()
	await process_frame

func _shot(centre: Vector3, dir: Vector3, size: Vector3, fill: float) -> Image:
	dir = dir.normalized()
	var right := (-dir).cross(Vector3.UP).normalized(); var up := right.cross(-dir).normalized()
	var w := 0.0; var h := 0.0
	for i in 8:
		var c := Vector3(size.x * (i & 1), size.y * ((i >> 1) & 1), size.z * ((i >> 2) & 1)) - size * 0.5
		w = maxf(w, absf(c.dot(right))); h = maxf(h, absf(c.dot(up)))
	var half := tan(deg_to_rad(cam.fov * 0.5))
	var dist := maxf(h / half, w / (half * float(vp.size.x) / vp.size.y)) * fill + size.length() * 0.5
	cam.near = maxf(0.005, dist * 0.05); cam.far = dist + 20.0
	cam.look_at_from_position(centre + dir * dist, centre, Vector3.UP)
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()

func _pictures(n: String, box: AABB, _inst: Node3D) -> void:
	var long := box.size.z > 2.4 * maxf(box.size.y, box.size.x)
	var c := box.get_center()
	var sheet: Image
	var shots: Array = []
	if long:          # full side view across the sheet, then two close details and a quarter view
		vp.size = Vector2i(1600, 420)
		shots.append([await _shot(c, Vector3(-1, 0.02, 0.0), box.size, 0.95), Vector2i(0, 0)])
		vp.size = Vector2i(800, 560)
		var third := box.size.z * 0.30
		var head := Vector3(c.x, c.y, box.end.z - third * 0.5); var mid := Vector3(c.x, c.y, clampf(0.0, box.position.z + third * 0.5, box.end.z))
		shots.append([await _shot(head, Vector3(-1, 0.25, 0.45), Vector3(box.size.x, box.size.y, third), 0.9), Vector2i(0, 420)])
		shots.append([await _shot(mid, Vector3(-1, 0.3, -0.5), Vector3(box.size.x, box.size.y, third), 0.9), Vector2i(800, 420)])
		sheet = Image.create(1600, 980, false, Image.FORMAT_RGBA8)
	else:
		vp.size = Vector2i(800, 640)
		var views := [Vector3(-1, 0.05, 0.0), Vector3(-0.7, 0.45, 0.75), Vector3(0.0, 0.05, 1.0), Vector3(0.75, 0.5, -0.65)]
		for i in 4:
			shots.append([await _shot(c, views[i], box.size, 1.04), Vector2i((i % 2) * 800, (i / 2) * 640)])
		sheet = Image.create(1600, 1280, false, Image.FORMAT_RGBA8)
	for s: Array in shots:
		var img: Image = s[0]; img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), s[1])
	sheet.save_png("res://../%s_views.png" % n)
