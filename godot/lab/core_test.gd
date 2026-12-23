extends RefCounted
## Checks the shared screen textures against values that are known exactly.

func _read(tex: RID, uv: Vector2, floats: int, half: bool) -> Array:
	var d := Core.gpu.rd.texture_get_data(tex, 0); var p := Vector2i(uv * Vector2(Core.size)); var b := (2 if half else 4) * floats; var o := (p.y * Core.size.x + p.x) * b; var r := []
	for i in floats: r.append(d.decode_half(o + i * 2) if half else d.decode_float(o + i * 4))
	return r

func _uv(p: Vector3, vp: Projection) -> Vector2:
	var h := vp * Vector4(p.x, p.y, p.z, 1.0)
	return Vector2(h.x / h.w * 0.5 + 0.5, 0.5 - h.y / h.w * 0.5)

func run(lab: Node) -> Variant:
	Core.mod.game.process_mode = Node.PROCESS_MODE_DISABLED
	var box := MeshInstance3D.new(); var m := BoxMesh.new(); m.size = Vector3(1, 1, 1); box.mesh = m; box.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	var mat := ShaderMaterial.new(); mat.shader = load("res://core/shading/hero.gdshader"); mat.set_shader_parameter("roughness", 0.4); box.material_override = mat; Core.world.add_child(box)
	var out := {}
	for moving_cam in [false, true]:
		var c := Vector3(0, 2.2, 1.0)
		for i in 12:
			c += Vector3(0.05, 0.02, 0.0); box.position = c
			lab.cam([Vector3(0.1 * i if moving_cam else 0.0, 1.6, 7.5), Vector3(0.1 * i if moving_cam else 0.0, 1.1, 0), 34.0])
			await lab.step()
		var front := c + Vector3(0.1, 0.1, 0.5); var uv := _uv(front, Core._next_vp); var old := _uv(front - Vector3(0.05, 0.02, 0), Core._prev_vp)
		var mo := _read(Core.tex.motion, uv, 4, true); var want := uv - old
		var got := Vector2(mo[0], mo[1])
		lab.check(got.distance_to(want) < 0.0006, "motion of a moving box, camera moving %s: got %s want %s" % [moving_cam, got, want])
		var lin: float = _read(Core.tex.lin_depth, uv, 1, false)[0]; var true_lin := -(Core.camera.global_transform.affine_inverse() * front).z
		lab.check(absf(lin - true_lin) < 0.01, "linear depth: got %f want %f" % [lin, true_lin])
		var n := _read(Core.tex.normal, uv, 4, true); var nv := Vector3(n[0], n[1], 1.0 - absf(n[0]) - absf(n[1])).normalized()
		lab.check(nv.dot(Vector3(0, 0, 1)) > 0.999 and absf(n[2] - 0.4) < 0.02 and n[3] > 0.5, "normal, roughness, character flag: %s" % [n])
		var g := Vector3(3.0, 0, 3.0); g.y = Terrain.base_height(g.x, g.z); var guv := _uv(g, Core._next_vp)
		var gm := _read(Core.tex.motion, guv, 4, true); var gw := guv - _uv(g, Core._prev_vp); var gn := _read(Core.tex.normal, guv, 4, true)
		lab.check(Vector2(gm[0], gm[1]).distance_to(gw) < 0.0006, "motion of the ground: got %s want %s" % [gm, gw])
		lab.check(gn[3] < 0.5 and absf(gn[2] - 0.92) < 0.02, "ground flag and roughness: %s" % [gn])
		out["camera moving %s" % moving_cam] = { box_motion = str(got), wanted = str(want), depth = lin, ground = str(gn) }
	return out
