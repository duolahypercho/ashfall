extends RefCounted
## Exercise both slots, including mirrors. Track old meshes and textures
## through actual fighter rebuilds, with enough frames for shadow retirement.
## python3 tools/lab.py "only=fighters,game,vsm size=640x360" @lab/roster_memory.gd
const Roster := preload("res://game/roster.gd")
const View := preload("res://fighters/anim/view.gd")

func _assets(v: Node) -> Array[WeakRef]:
	var refs: Array[WeakRef] = []
	for mi: MeshInstance3D in v.posed.meshes:
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s) as ShaderMaterial
			if mat == null or not mat.shader.resource_path.ends_with("model.gdshader"): continue
			var mask: Texture2D = mat.get_shader_parameter("mask_tex")
			if mask != null:
				refs.append(weakref(mask))
				refs.append(weakref(mi.mesh))
				var color: Texture2D = mat.get_shader_parameter("albedo_tex")
				if color != null: refs.append(weakref(color))
				return refs
	return refs

func _levels(lab: Node, view: Node) -> int:
	if not view._model_scene: return 0
	var original: Node3D = view._model_scene.instantiate()
	var root: Node = view._body.get_child(0)
	var tested := 0
	for mi: MeshInstance3D in view.posed.meshes:
		var ref := original.get_node_or_null(root.get_path_to(mi)) as MeshInstance3D
		if ref == null or ref.mesh == null: continue
		for s in ref.mesh.get_surface_count():
			var before := RenderingServer.mesh_get_surface(ref.mesh.get_rid(), s)
			var after := RenderingServer.mesh_get_surface(mi.mesh.get_rid(), s)
			var label := "%s %s:%d" % [view.id, mi.name, s]
			lab.check(before.get("index_data") == after.get("index_data"), "changed original indices for " + label)
			lab.check(before.get("lods", []) == after.get("lods", []), "changed detail levels for " + label)
			tested += before.get("lods", []).size()
	original.free()
	return tested

func run(lab: Node) -> void:
	var game: Node = Core.mod.game
	game.set_mode("versus")
	var prior: Array[WeakRef] = []
	var previous := ""
	var retained := 0
	var tested := 0
	var levels := 0
	for i in range(Roster.IDS.size() + 1):
		var id: String = Roster.IDS[i % Roster.IDS.size()]
		var start := Time.get_ticks_usec()
		game.select(0, id)
		game.select(1, id)
		var elapsed := (Time.get_ticks_usec() - start) / 1000.0
		Core.events.emit("match:reset", {})
		game.skip_intro({ gap = 2.5 })
		await lab.step(20)
		if i < Roster.IDS.size(): levels += _levels(lab, Core.mod.fighters.views[0])
		var held := 0
		for ref in prior:
			if ref.get_ref() != null: held += 1
		retained += held
		tested += prior.size()
		print("SWAP %-8s %5.0f ms   video %6.1f MiB   cache %d   held from %s %d/%d" % [id, elapsed, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, View._twisted.size(), previous, held, prior.size()])
		prior = _assets(Core.mod.fighters.views[0])
		previous = id
		var second := _assets(Core.mod.fighters.views[1])
		if not prior.is_empty() and not second.is_empty():
			lab.check(prior[0].get_ref() == second[0].get_ref(), id + " mirror uses duplicate masks")
	print("DETAIL levels checked ", levels)
	lab.check(levels > 0, "no model detail levels tested")
	print("ROSTER held %d of %d" % [retained, tested])
	lab.check(tested > 0, "no fighter assets to check")
	lab.check(retained == 0, "old fighter resources retained after swaps")
