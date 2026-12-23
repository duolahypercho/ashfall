extends RefCounted
## What the armed fighters hold. A file fighters/weapons/<name>.glb is attached to the hand's weapon bone when it exists:
## origin at the grip, the shaft / barrel / blade along +Z (Godot), metres. A node `grip2` marks where the other hand holds,
## a node `tip` the point. Without the file the mannequin holds a stick stand-in.

## id -> [bone, file name, butt, tip, radius]. The first is what the fighter's reach is measured with.
const SETS := {
	raiken = [["weaponR", "vajra", -0.21, 0.21, 0.016]],
	enma = [["weaponR", "kanabo", -0.45, 1.31, 0.07], ["weaponR", "spear", -1.10, 1.24, 0.03]],
	gozan = [["weaponR", "stone_maul", -0.56, 1.48, 0.09]],
	kuroha = [["weaponR", "feather_blade", -0.09, 0.36, 0.015], ["weaponL", "feather_blade", -0.09, 0.36, 0.015]],
	hisame = [["weaponR", "naginata", -0.85, 1.35, 0.016]],
	wukong = [["weaponR", "staff", -0.85, 0.95, 0.020]],
	seiran = [["weaponR", "fan", -0.04, 0.34, 0.012], ["weaponL", "fan", -0.04, 0.34, 0.012]],
	lingyu = [["weaponR", "jian", -0.15, 0.80, 0.013]],
	hitman = [["weaponR", "rifle", -0.30, 0.62, 0.028], ["weaponR", "bazooka", -0.45, 0.75, 0.065], ["weaponR", "knife", -0.068, 0.235, 0.012], ["weaponR", "pistol", -0.035, 0.15, 0.016]],
	jackpot = [["weaponR", "keyboard", -0.045, 0.395, 0.03], ["weaponR", "chair", -0.05, 1.0, 0.22], ["weaponR", "coin", -0.07, 0.07, 0.02]]
}
## In the hands when a clip says nothing about it.
const USUAL := {
	enma = { weaponR = "kanabo" }, hisame = { weaponR = "naginata" }, wukong = { weaponR = "staff" }, seiran = { weaponR = "fan", weaponL = "fan" },
	kuroha = { weaponR = "feather_blade", weaponL = "feather_blade" }, hitman = { weaponR = "rifle" }
}
## Where a thing is when no hand has it: [bone, place from the joint (x left, y up, z forward, 1.80 m), where the point looks].
## z is measured from the front (+) or back (-) of the trunk, x from its side.
const STOW := {
	raiken = { vajra = ["hips", Vector3(1.0, -0.02, 0.0), Vector3(0.05, -1.0, 0.1)] },
	hitman = {
		knife = ["chest", Vector3(0.45, 0.10, 1.0), Vector3(0.0, -1.0, 0.05)],
		pistol = ["hips", Vector3(1.05, 0.0, 0.1), Vector3(0.05, -1.0, 0.1)],
		rifle = ["hips", Vector3(-1.2, 0.16, -0.2), Vector3(-0.1, -1.0, 0.35)],
		bazooka = ["chest", Vector3(0.2, 0.0, -1.6), Vector3(0.55, 0.83, -0.05)]
	},
	lingyu = { jian = ["chest", Vector3(-2.2, 0.05, -0.3), Vector3(0.05, -1.0, 0.05)] }
}

## Worn things that must also roll about their own long axis: the look direction alone leaves a flat thing edge on.
const WORN_ROLL := { knife = PI / 2.0, knife_sheath = PI / 2.0 }

static func tip(id: String) -> float:
	return SETS[id][0][3] if SETS.has(id) else 0.1

## The model file of a weapon or prop, or a stick (a box for big things) until the file exists.
static func make(w: Array) -> Array:
	var path := "res://fighters/weapons/%s.glb" % w[1]
	if ResourceLoader.exists(path): return [(load(path) as PackedScene).instantiate(), true]
	return [_stick(w), false]

## [right, left] openness the clip asks of the fans at this moment, or [] to leave it to the usual rule.
static func fans(clip, ct: float) -> Array:
	if clip.fan.is_empty(): return []
	var out: Array = clip.fan[0]
	for e: Array in clip.fan:
		if ct >= float(e[0]) - 0.001: out = e
	return [float(out[1]), float(out[2])]

## Which item each hand has at this moment of the clip.
static func held(id: String, clip, ct: float) -> Dictionary:
	var out: Dictionary = (USUAL.get(id, {}) as Dictionary).duplicate()
	if not clip.hold.is_empty():
		var now: Dictionary = clip.hold[0][1]
		for e: Array in clip.hold:
			if ct >= float(e[0]) - 0.001: now = e[1]
		out.merge(now, true)
	elif id == "hitman" and clip.name == "hitman/sig2": out.weaponR = "bazooka"
	elif id == "enma" and clip.name == "enma/fireball":
		if ct < clip.strike + 0.02: out.weaponR = "spear"
		elif ct < clip.strike + 0.3: out.weaponR = ""
	return out

static func attach(id: String, skel: Skeleton3D) -> Array:
	var out := []
	for w: Array in SETS.get(id, []):
		if skel.find_bone(w[0]) < 0: continue
		var made := make(w)
		var node: Node3D = made[0]
		var att := BoneAttachment3D.new(); att.name = "%s_%s" % [w[1], w[0]]; att.bone_name = w[0]
		skel.add_child(att)
		# the bone's rest may be turned: undo it, so the file's axes are the grip's axes
		var fix := Node3D.new(); fix.transform.basis = Basis(skel.get_bone_global_rest(skel.find_bone(w[0])).basis.get_rotation_quaternion().inverse())
		att.add_child(fix); fix.add_child(node)
		# a thing swung by a grip that is not its origin (the chair: its origin is on the floor) hangs from the fist along +Z
		var grip: Variant = _point(node, "grip") if made[1] and w[1] == "chair" else null          # other weapons have a part of that name
		if grip != null: node.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -(grip as Vector3))
		var entry := entry_for(node, att, w, made[1])
		entry.bone = w[0]
		out.append(entry)
	return out

static func entry_for(node: Node3D, holder: Node3D, w: Array, file: bool) -> Dictionary:
	if holder.name.begins_with("worn_"): node.rotate_z(float(WORN_ROLL.get(w[1], 0.0)))
	var meshes: Array = node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D: meshes.append(node)
	var moved: bool = w[1] == "chair"          # its own nodes are not along the shaft
	var tip_at: Variant = _point(node, "tip") if file and not moved else null
	var butt_at: Variant = _point(node, "butt") if file and not moved else null
	return { node = holder, inner = node, meshes = meshes, name = w[1], file = file, grip2 = _point(node, "grip2") if w[0] == "weaponR" else null,
		tip = tip_at, butt = (butt_at as Vector3).z if butt_at != null else w[2], point = (tip_at as Vector3).z if tip_at != null else w[3], radius = w[4] }

## Position of a named node in the weapon's own space, or null.
static func _point(root: Node3D, name: String) -> Variant:
	var n := root.find_child(name, true, false) as Node3D
	if n == null: return null
	var t := Transform3D.IDENTITY
	var at: Node = n
	while at != root: t = (at as Node3D).transform * t; at = at.get_parent()
	return (root.transform * t).origin

static func _stick(w: Array) -> MeshInstance3D:
	var length: float = w[3] - w[2]
	var mesh := CylinderMesh.new()
	mesh.top_radius = w[4]; mesh.bottom_radius = w[4]; mesh.height = length; mesh.radial_segments = 10; mesh.rings = 1
	var st := ArrayMesh.new()
	var arrays := mesh.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var turn := Basis(Vector3.RIGHT, PI / 2.0)
	for i in v.size(): v[i] = turn * v[i] + Vector3(0, 0, w[2] + length * 0.5); n[i] = turn * n[i]
	arrays[Mesh.ARRAY_VERTEX] = v; arrays[Mesh.ARRAY_NORMAL] = n; arrays[Mesh.ARRAY_TANGENT] = null
	st.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if w[1] == "naginata":          # the blade, so the edge end reads
		var blade := BoxMesh.new(); blade.size = Vector3(0.012, 0.09, 0.42)
		var ba := blade.get_mesh_arrays(); var bv: PackedVector3Array = ba[Mesh.ARRAY_VERTEX]
		for i in bv.size(): bv[i] += Vector3(0, 0.02, w[3] - 0.2)
		ba[Mesh.ARRAY_VERTEX] = bv; ba[Mesh.ARRAY_TANGENT] = null
		st.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ba)
	if w[1] == "fan":
		var fan := PackedVector3Array(); var fn := PackedVector3Array()
		for i in 8:
			var a := -1.0 + i * 0.25; var b := a + 0.25
			var pa := Vector3(0, sin(a) * 0.32, cos(a) * 0.32); var pb := Vector3(0, sin(b) * 0.32, cos(b) * 0.32)
			for tri: Array in [[Vector3.ZERO, pa, pb, Vector3.RIGHT], [Vector3.ZERO, pb, pa, Vector3.LEFT]]:
				for k in 3: fan.append(tri[k]); fn.append(tri[3])
		var fa := []; fa.resize(Mesh.ARRAY_MAX); fa[Mesh.ARRAY_VERTEX] = fan; fa[Mesh.ARRAY_NORMAL] = fn
		st.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fa)
	var mi := MeshInstance3D.new(); mi.mesh = st
	var m := ShaderMaterial.new(); m.shader = load("res://core/shading/hero.gdshader")
	var colors := { staff = Color(0.45, 0.30, 0.16), naginata = Color(0.45, 0.30, 0.16), fan = Color(0.5, 0.75, 0.6), jian = Color(0.3, 0.8, 0.6), vajra = Color(0.8, 0.65, 0.2), stone_maul = Color(0.35, 0.34, 0.3), chair = Color(0.5, 0.1, 0.45), coin = Color(0.85, 0.65, 0.15), knife = Color(0.6, 0.62, 0.66) }
	m.set_shader_parameter("albedo", colors.get(w[1], Color(0.12, 0.13, 0.15)))
	mi.material_override = m
	return mi

## One frame: what shows in the hands, and the parts that move. ct, strike: seconds into the running clip.
static func update(attached: Array, id: String, clip: String, length: float, ct: float, strike: float, hands: Dictionary, fan := []) -> void:
	for e: Dictionary in attached:
		var node := e.node as Node3D
		node.visible = hands.get(e.bone, "") == e.name
		if not e.file:
			if id == "wukong": (e.inner as Node3D).scale.z = maxf(1.0, length / SETS.wukong[0][3])
			continue
		var inner := e.inner as Node3D
		match e.name:
			"staff":       # the middle grows, the gold ends keep their shape
				var mid := _part(e, "shaft_mid"); var cap := _part(e, "cap_tip")
				var more := maxf(0.0, length - SETS.wukong[0][3])
				if mid: mid.scale.z = (1.38 + more) / 1.38
				if cap: cap.position.z = 0.74 + more
			"fan":         # snaps open to strike, half folded while running
				var want := 0.2 if clip.ends_with("run") or clip.ends_with("airdash") or clip.ends_with("backdash") else 1.0
				var open: float = e.get("open", 1.0)
				var speed := 0.5 if want > open else 0.18
				if not fan.is_empty():          # the clip drives its own fans: they snap
					want = fan[1] if e.bone == "weaponL" else fan[0]
					speed = 0.75
				open += (want - open) * speed
				e.open = open
				for i in 13:
					var rib := _part(e, "rib_%02d" % i)
					if rib == null: break
					rib.rotation.x = (1.0 - i / 6.0) * open
					var silk := _part(e, "silk_%02d" % i)
					if silk: silk.scale.y = lerpf(0.12, 1.0, open)
			"rifle":
				var bolt := _part(e, "bolt"); var mag := _part(e, "magazine")
				if bolt:
					var rest: float = e.get_or_add("bolt_z", bolt.position.z)
					var kick := 0.0
					if clip == "hitman/fireball" or clip == "hitman/sig1":
						var t := ct - strike
						if t > 0.0 and t < 0.25: kick = 0.05 * maxf(0.0, sin(t * TAU / 0.056))
					bolt.position.z = rest - kick
				if mag:
					var rest: float = e.get_or_add("mag_y", mag.position.y)
					# out of the gun while the hand fetches the next one
					var out := clip == "hitman/sig2Reload" and ct > 0.4 and ct < 0.88
					mag.position.y = rest - (0.4 if out else 0.0); mag.visible = not out
			"bazooka":
				var rocket := _part(e, "rocket")
				if rocket: rocket.visible = not (clip == "hitman/sig2" and ct > strike)

static func _part(e: Dictionary, name: String) -> Node3D:
	var cache: Dictionary = e.get_or_add("parts", {})
	if not cache.has(name): cache[name] = (e.inner as Node3D).find_child(name, true, false)
	return cache[name]
