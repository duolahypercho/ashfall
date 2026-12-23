extends GameModule
## Stand-in fighters: capsule mannequins with a tiny pose system. Same interface as the real module (DESIGN.md, "fighters").

const LIMBS := [["head", "head2", 0.13], ["neck", "chest", 0.07], ["chest", "pelvis", 0.17], ["shoulderL", "elbowL", 0.055], ["elbowL", "handL", 0.05], ["shoulderR", "elbowR", 0.055], ["elbowR", "handR", 0.05],
	["hipL", "kneeL", 0.085], ["kneeL", "footL", 0.06], ["hipR", "kneeR", 0.085], ["kneeR", "footR", 0.06], ["footL", "toeL", 0.05], ["footR", "toeR", 0.05]]
# fighter space: +x toward the opponent, +y up, +z toward the camera: pelvis, chest, handL, handR, footL, footR
const P := {
	idle = [Vector3(0, 0.92, 0), Vector3(0.05, 1.34, 0), Vector3(0.38, 1.28, -0.18), Vector3(0.26, 1.18, 0.22), Vector3(0.26, 0.05, -0.16), Vector3(-0.28, 0.05, 0.18)],
	punch = [Vector3(0.12, 0.88, 0), Vector3(0.26, 1.3, 0), Vector3(0.12, 1.24, -0.2), Vector3(0.98, 1.36, 0.04), Vector3(0.42, 0.05, -0.14), Vector3(-0.42, 0.05, 0.2)],
	kick = [Vector3(0, 0.95, 0), Vector3(-0.22, 1.36, 0), Vector3(0.1, 1.4, -0.3), Vector3(-0.5, 1.2, 0.3), Vector3(-0.05, 0.05, -0.1), Vector3(0.95, 1.3, 0.08)],
	guard = [Vector3(-0.05, 0.86, 0), Vector3(-0.02, 1.26, 0), Vector3(0.24, 1.42, -0.1), Vector3(0.24, 1.32, 0.12), Vector3(0.2, 0.05, -0.18), Vector3(-0.34, 0.05, 0.2)],
	hurt = [Vector3(-0.12, 0.9, 0), Vector3(-0.3, 1.28, 0), Vector3(0.12, 1.1, -0.4), Vector3(-0.1, 1.0, 0.42), Vector3(0.24, 0.05, -0.16), Vector3(-0.3, 0.05, 0.18)],
	air = [Vector3(0, 1.0, 0), Vector3(0.05, 1.42, 0), Vector3(0.3, 1.3, -0.3), Vector3(-0.2, 1.4, 0.35), Vector3(0.2, 0.42, -0.14), Vector3(-0.16, 0.3, 0.16)],
	charge = [Vector3(0, 0.8, 0), Vector3(0.02, 1.22, 0), Vector3(0.22, 0.95, -0.38), Vector3(0.22, 0.95, 0.38), Vector3(0.3, 0.05, -0.34), Vector3(-0.3, 0.05, 0.36)],
	beam = [Vector3(-0.05, 0.84, 0), Vector3(0.12, 1.24, 0), Vector3(0.72, 1.22, -0.06), Vector3(0.72, 1.18, 0.08), Vector3(0.4, 0.05, -0.2), Vector3(-0.5, 0.05, 0.22)],
	down = [Vector3(0, 0.16, 0), Vector3(-0.44, 0.16, 0), Vector3(-0.6, 0.08, -0.5), Vector3(-0.6, 0.08, 0.5), Vector3(0.8, 0.08, -0.16), Vector3(0.8, 0.08, 0.2)]
}
const MAP := { run = "air", jab = "punch", cross = "punch", heavy = "punch", uppercut = "punch", roundhouse = "kick", block = "guard", blockHit = "guard", hitHigh = "hurt", hitLow = "hurt", hitHeavy = "hurt", launch = "air", jump = "air", fall = "air", charge = "charge", beamCharge = "charge", beamFire = "beam", fireball = "beam", knockdown = "down" }

class View extends Node3D:
	var index := 0
	var id := "raiken"
	var facing := 1.0                       # set by the game, like position
	var time_scale := 1.0                   # 0 during hitstop
	var clips := {}
	var root: Node3D:
		get: return self
	var _clip := "idle"; var _pose: Array = []; var _pts := {}; var _prev := {}; var _t := randf() * 10.0
	var _meshes: Array[MeshInstance3D] = []; var _mats: Array[ShaderMaterial] = []; var _flash := 0.0; var _flash_color := Vector3.ONE; var _aura := 0.0
	var _caps: Registries.CapGroup

	func build(i: int) -> void:
		index = i; facing = -1.0 if i else 1.0; _pose = P.idle.duplicate(); _caps = Core.capsules.group("fighter%d" % i, LIMBS.size())
		for c in ([Vector3(0.55, 0.07, 0.06), Vector3(0.75, 0.55, 0.42), Vector3(0.08, 0.07, 0.08)] if i else [Vector3(0.05, 0.12, 0.42), Vector3(0.8, 0.6, 0.47), Vector3(0.75, 0.76, 0.8)]):
			var m := ShaderMaterial.new(); m.shader = load("res://core/shading/hero.gdshader"); m.set_shader_parameter("albedo", Color(c.x, c.y, c.z).linear_to_srgb()); m.set_shader_parameter("skin", 1.0 if _mats.size() == 1 else 0.0); _mats.append(m)
		for k in LIMBS.size():
			var mesh := CapsuleMesh.new(); mesh.radius = 1.0; mesh.height = 3.0; mesh.radial_segments = 24; mesh.rings = 6
			var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.top_level = true; mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
			mi.material_override = _mats[1 if k in [0, 4, 6] else 2 if k > 6 else 0]; add_child(mi); _meshes.append(mi)
			Core.casters.add({ name = "limb", mesh = mesh, node = mi, center = Vector3.ZERO, radius = 0.6, dynamic = true, visible = true })

	func play(clip: String, _o := {}) -> void: _clip = clip
	func set_flash(color: Vector3, amount: float) -> void: _flash = amount; _flash_color = color
	func set_aura(level: float) -> void: _aura = level
	func set_damage(_x: float) -> void: pass
	func set_expression(_name: String) -> void: pass
	func set_locomotion(_o: Dictionary) -> void: pass
	func look_at_point(_p: Variant) -> void: pass
	func get_point(name: String) -> Vector3: return _pts.get(name, global_position)
	func get_prev_point(name: String) -> Vector3: return _prev.get(name, get_point(name))

	static func _ik(a: Vector3, c: Vector3, la: float, lb: float, pole: Vector3) -> Vector3:
		var d := c - a; var l := minf(d.length(), la + lb - 0.001); var n := d.normalized(); var x := (la * la - lb * lb + l * l) / (2.0 * l)
		return a + n * x + (pole - n * pole.dot(n)).normalized() * sqrt(maxf(0.0, la * la - x * x))

	func step(dt: float) -> void:
		_t += dt * time_scale
		var target: Array = P[MAP.get(_clip, "idle")]; var k := 1.0 - exp(-dt * time_scale * 28.0); var bob := sin(_t * 5.0) * 0.015; var w: Array[Vector3] = []
		for i in 6:
			_pose[i] = _pose[i].lerp(target[i], k); var p: Vector3 = _pose[i]
			w.append(Vector3(p.x * facing, p.y + (bob if p.y > 0.3 else 0.0), p.z) + global_position)
		var pel := w[0]; var che := w[1]; var up := (che - pel).normalized(); var q := { pelvis = pel, chest = che, handL = w[2], handR = w[3], footL = w[4], footR = w[5] }
		q.neck = che + up * 0.16; q.head = che + up * 0.27; q.head2 = q.head + up * 0.1; q.face = q.head + Vector3(0.12 * facing, 0, 0)
		q.shoulderL = che + Vector3(0.04 * facing, 0.1, -0.19); q.shoulderR = che + Vector3(0, 0.1, 0.19); q.hipL = pel + Vector3(0, -0.04, -0.1); q.hipR = pel + Vector3(0, -0.04, 0.1)
		q.elbowL = _ik(q.shoulderL, w[2], 0.29, 0.29, Vector3(-0.35 * facing, -1, 0)); q.elbowR = _ik(q.shoulderR, w[3], 0.29, 0.29, Vector3(-0.35 * facing, -1, 0))
		q.kneeL = _ik(q.hipL, w[4], 0.45, 0.45, Vector3(facing, 0.1, 0)); q.kneeR = _ik(q.hipR, w[5], 0.45, 0.45, Vector3(facing, 0.1, 0))
		q.toeL = w[4] + Vector3(0.15 * facing, -0.02, 0); q.toeR = w[5] + Vector3(0.15 * facing, -0.02, 0); q.weapon = w[3]; q.weaponTip = w[3] + Vector3(0.6 * facing, 0, 0)
		_prev = _pts; _pts = q
		for i in LIMBS.size():
			var a: Vector3 = q[LIMBS[i][0]]; var b: Vector3 = q[LIMBS[i][1]]; var r: float = LIMBS[i][2]; var l := maxf(a.distance_to(b), 0.001)
			_meshes[i].global_transform = Transform3D(Basis(Quaternion(Vector3.UP, (b - a) / l)) * Basis.from_scale(Vector3(r, (l + 2.0 * r) / 3.0, r)), (a + b) * 0.5)
			_caps.put(i, a, b, r, { owner = index, color = Vector3(0.5, 0.1, 0.08) if index else Vector3(0.15, 0.2, 0.45) })
		_flash *= exp(-dt * 14.0)
		for m in _mats: m.set_shader_parameter("flash", Vector4(_flash_color.x, _flash_color.y, _flash_color.z, clampf(_flash, 0.0, 1.0)))
		Core.fighter_aura[index] = Vector4(pel.x, pel.y, pel.z, _aura)

var views: Array = []

func setup() -> void:
	for i in 2:
		var v := View.new(); v.id = Core.fighter_ids[i]; Core.world.add_child(v); v.build(i); v.position.x = 1.4 if i else -1.4; views.append(v)

func update(dt: float, _real_dt: float) -> void:
	for v in views: v.step(dt)
	for c in Core.casters.list:
		if c.name == "limb": c.center = c.node.global_position
