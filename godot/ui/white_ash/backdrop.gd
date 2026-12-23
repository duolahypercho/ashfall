extends Control
## White Ash key art. The 8 s clock is shared by the atmosphere and the two moving
## lights. The flake mesh is immutable. Only two shader parameters change each frame.
const PERIOD := 8.0
const DESIGN := Vector2(1920, 1080)
const ART := preload("faceoff.png")
const LIGHT := preload("light.gdshader")
const ASH := preload("ash.gdshader")

var phase := 0.0
var paper := false:
	set(value):
		if paper == value: return
		paper = value
		_photo.set_shader_parameter("paper", value)
var _photo := ShaderMaterial.new()
var _dust := ShaderMaterial.new()
var _flakes := MeshInstance2D.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_photo.shader = LIGHT
	_dust.shader = ASH
	material = _photo
	_flakes.mesh = _ash_mesh()
	_flakes.material = _dust
	add_child(_flakes)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	# Keep the faces and logo in the same 16:9 framing on all displays.
	_photo.set_shader_parameter("extent", size / DESIGN)
	_dust.set_shader_parameter("extent", size / DESIGN)
	_flakes.position = size * 0.5
	_flakes.scale = size
	queue_redraw()

func _draw() -> void:
	draw_texture_rect(ART, Rect2(Vector2.ZERO, size), false)

func advance(dt: float, reduced: bool) -> void:
	phase = fposmod(phase + dt / PERIOD, 1.0)
	if not paper: _photo.set_shader_parameter("cycle", phase)
	if not reduced: _dust.set_shader_parameter("cycle", phase)
	if _flakes.visible == reduced:
		_flakes.visible = not reduced
		_photo.set_shader_parameter("strength", 0.22 if reduced else 1.0)

func _ash_mesh() -> ArrayMesh:
	# All four corners share a trajectory. Their seeds are the centre of
	# each quad, so an angled flake can turn in depth without a CPU update.
	var rng := RandomNumberGenerator.new()
	rng.seed = 8732
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in 410:
		var at := Vector2(rng.randf(), rng.randf()) - Vector2(0.5, 0.5)
		var j := vertices.size()
		for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			vertices.append(at)
			uvs.append(uv)
		indices.append_array([j, j+1, j+2, j, j+2, j+3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
