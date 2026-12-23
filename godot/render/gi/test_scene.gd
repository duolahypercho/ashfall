extends Node3D
## GI test scene (port of testScene.js): a red/green wall corner on the left, an alcove on the right, a white slab and
## pebbles for contact occlusion, a sweeping line light and a glowing capsule (no light: only probes and SSGI carry it).
## Add it to Core.world. `frozen` pins the line light at an x, `light_on` and `cap_on` switch the two emitters.

var frozen: Variant = null
var light_on := true
var cap_on := true
var _t := 0.0
var _light: Registries.Light
var _caps: Registries.CapGroup
var _tube: MeshInstance3D
var _cap_mesh: MeshInstance3D
var _shader: Shader

const CAP_A := Vector3(1.9, 0.25, -1.5)
const CAP_B := Vector3(2.6, 0.9, -1.7)
const EMIT := 9.0

func _mat(albedo: Vector3, emissive := Vector3.ZERO) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo", Color(albedo.x, albedo.y, albedo.z).linear_to_srgb())
	m.set_shader_parameter("roughness", 0.9)
	m.set_shader_parameter("emission", emissive)
	return m

func _add(mesh: Mesh, albedo: Vector3, pos: Vector3, scale_: Vector3, shape := "box", rot := 0.0) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = _mat(albedo)
	m.transform = Transform3D(Basis(Vector3.UP, rot) * Basis.from_scale(scale_), pos)
	add_child(m)
	if shape != "":
		Core.proxies.add({ shape = shape, xform = m.transform, albedo = albedo })
	Core.casters.add({ name = "gitest", mesh = mesh, xform = m.transform, center = pos, radius = scale_.length() * 1.2, dynamic = false, visible = true })

func _ready() -> void:
	_shader = load("res://core/shading/world.gdshader")
	var box := BoxMesh.new(); box.size = Vector3(2, 2, 2)
	var ball := SphereMesh.new(); ball.radius = 1.0; ball.height = 2.0
	var white := Vector3(0.75, 0.73, 0.7); var red := Vector3(0.7, 0.05, 0.03); var green := Vector3(0.06, 0.55, 0.09)
	# wall corner on the left: red back wall, green side wall
	_add(box, red, Vector3(-4.6, 1.2, -2.6), Vector3(1.6, 1.2, 0.18))
	_add(box, green, Vector3(-6.35, 1.2, -1.4), Vector3(0.18, 1.2, 1.35))
	_add(box, white, Vector3(-4.9, 0.3, -1.6), Vector3(0.3, 0.3, 0.3), "box", 0.6)
	# alcove on the right: three walls and a roof
	_add(box, white, Vector3(4.6, 1.0, -3.1), Vector3(1.4, 1.0, 0.18))
	_add(box, white, Vector3(3.35, 1.0, -2.1), Vector3(0.18, 1.0, 1.0))
	_add(box, white, Vector3(5.85, 1.0, -2.1), Vector3(0.18, 1.0, 1.0))
	_add(box, white, Vector3(4.6, 2.15, -2.1), Vector3(1.43, 0.18, 1.0))
	_add(ball, white, Vector3(4.6, 0.42, -2.3), Vector3.ONE * 0.42, "ellipsoid")
	# white slab behind the fighters to catch bounce, and pebbles for contact occlusion
	_add(box, white, Vector3(0, 0.55, -3.2), Vector3(1.3, 0.55, 0.25))
	for i in 26:
		var r := 0.035 + ((i * 37) % 11) * 0.012
		var x := -2.6 + ((i * 53) % 101) / 101.0 * 5.2
		var z := -0.5 + ((i * 29) % 41) / 41.0 * 1.9
		_add(ball, white, Vector3(x, r * 0.7, z), Vector3.ONE * r, "")
	# glowing capsule
	_caps = Core.capsules.group("gitest", 1)
	var colour: Vector3 = Palette.ENERGY.enma.main
	_cap_mesh = MeshInstance3D.new()
	var cm := CapsuleMesh.new(); cm.radius = 0.14; cm.height = CAP_A.distance_to(CAP_B) + 0.28
	_cap_mesh.mesh = cm
	_cap_mesh.material_override = _mat(Vector3.ZERO, colour * EMIT)
	_cap_mesh.transform = Transform3D(Basis(Quaternion(Vector3.UP, (CAP_B - CAP_A).normalized())), (CAP_A + CAP_B) * 0.5)
	add_child(_cap_mesh)
	# sweeping line light with a visible tube
	var line: Vector3 = Palette.ENERGY.raiken.main
	_tube = MeshInstance3D.new()
	var tm := CapsuleMesh.new(); tm.radius = 0.04; tm.height = 1.68
	_tube.mesh = tm
	_tube.material_override = _mat(Vector3.ZERO, line * 8.0)
	_tube.rotation.x = PI / 2.0
	add_child(_tube)
	_light = Core.lights.add({ pos = Vector3.ZERO, pos2 = Vector3.ZERO, color = line, intensity = 14.0, reach = 7.0, size = 0.06 })

func _process(_delta: float) -> void:
	_t += Core.time.dt
	var x: float = frozen if frozen != null else -1.5 + sin(_t * 0.9) * 4.0
	_light.pos = Vector3(x, 0.9, -2.3)
	_light.pos2 = Vector3(x, 0.9, -0.7)
	_light.intensity = 14.0 if light_on else 0.0
	_tube.position = Vector3(x, 0.9, -1.5)
	_tube.visible = light_on
	_cap_mesh.visible = cap_on
	if cap_on:
		_caps.put(0, CAP_A, CAP_B, 0.14, { owner = 2, emit = EMIT, color = Palette.ENERGY.enma.main })
	else:
		_caps.count = 0
