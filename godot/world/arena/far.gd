extends RefCounted
## Jagged caldera rim: three rings of ridge geometry, lowered behind the middle of the fight to leave the sky open there.

const G := preload("geom.gd")
# radius, crest height, how much the height varies, depth of the slope toward the camera, seed
const LAYERS := [[112.0, 7.0, 6.0, 20.0, 3], [225.0, 19.0, 14.0, 50.0, 19], [455.0, 48.0, 30.0, 110.0, 47]]
const SEG := 900
const ROWS := 14

static func _ridged(x: float, y: float, z: float) -> float: return 1.0 - absf(G.noise(x, y, z)) * 2.6

static func _mesh(p: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array) -> ArrayMesh:
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = p; a[Mesh.ARRAY_NORMAL] = n; a[Mesh.ARRAY_TEX_UV] = uv; a[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

static func _ring(k: int) -> Array:
	var L: Array = LAYERS[k]; var r0: float = L[0]; var H: float = L[1]; var vary: float = L[2]; var depth: float = L[3]; var seed: float = L[4]
	var grid := []
	for i in SEG:
		var a := i / float(SEG) * TAU; var s := sin(a); var c := -cos(a)
		var az := atan2(s, -c)
		var gap := 1.0 - exp(-pow((az - 0.07) / 0.3, 2.0)) * (0.72 - k * 0.14)
		var u := s * 7.0 + seed; var w := c * 7.0
		# broad mesas and saddles first, then broken teeth along the lip
		var broad := G.fbm(u * 0.55, w * 0.55, k, 3)
		var mesa := tanh(broad * 5.0) * 0.55 + broad * 0.5
		var crest := H + mesa * vary + (_ridged(u * 1.9, w * 1.9, k) - 0.55) * vary * 0.34 + (_ridged(u * 7.0, w * 7.0, k) - 0.5) * vary * 0.30 + G.noise(u * 23.0, w * 23.0, k) * vary * 0.20 + G.noise(u * 55.0, w * 55.0, k) * vary * 0.09
		crest = maxf(crest * gap, H * 0.12)
		var line := PackedVector3Array()
		for j in ROWS + 1:
			var t := j / float(ROWS)                       # 0 at the foot, 1 on the crest
			var q := t * 4.0; var step := (floorf(q) + minf(1.0, fmod(q, 1.0) * 2.2)) / 4.0     # cliff bands
			var prof := pow(t * 0.35 + step * 0.65, 1.25) if j < ROWS else 1.0
			var spur := G.fbm(u * 3.2, w * 3.2, t * 3.0 + k, 3)
			var r := r0 - depth * (1.0 - t) + spur * depth * 0.55 * (1.0 - t * t)
			var y := -2.0 + (crest + 2.0) * prof + G.fbm(u * 9.0, w * 9.0, t * 6.0, 3) * vary * 0.16 * t * (1.0 - t) * 3.0
			line.append(Vector3(s * r, y, c * r))
		grid.append(line)
	var p := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array(); var idx := PackedInt32Array()
	for i in SEG + 1:
		for j in ROWS + 1:
			var v: Vector3 = grid[i % SEG][j]
			var du: Vector3 = grid[(i + 1) % SEG][j] - grid[(i - 1 + SEG) % SEG][j]
			var dv: Vector3 = grid[i % SEG][mini(ROWS, j + 1)] - grid[i % SEG][maxi(0, j - 1)]
			var nn := du.cross(dv)
			if nn.x * v.x + nn.z * v.z > 0.0: nn = -nn          # face the arena
			p.append(v); n.append(nn.normalized()); uv.append(Vector2(j / float(ROWS), k))
	for i in SEG:
		for j in ROWS:
			var a := i * (ROWS + 1) + j; var b := a + ROWS + 1
			idx.append_array([a, a + 1, b, b, a + 1, b + 1])
	return [p, n, uv, idx]

# the smoking vent: a truncated cone with gullies, standing between the second and third rim
static func _vent() -> Array:
	const S := 96; const R := 12
	var p := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array(); var idx := PackedInt32Array()
	for j in R + 1:
		for i in S + 1:
			var a := (i % S) / float(S) * TAU; var t := j / float(R)
			var rough := 1.0 + G.fbm(cos(a) * 5.0, sin(a) * 5.0, t * 3.0, 3) * 0.5
			var r := (8.0 + pow(1.0 - t, 1.7) * 66.0) * rough
			p.append(Vector3(62.0 + cos(a) * r, -2.0 + t * 34.0 + G.fbm(cos(a) * 11.0, sin(a) * 11.0, t * 5.0, 2) * 4.0 * t, -300.0 + sin(a) * r))
			n.append(Vector3(cos(a), 0.75, sin(a)).normalized()); uv.append(Vector2(t, 1.0))
	for j in R:
		for i in S:
			var a := j * (S + 1) + i; var b := a + S + 1
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])
	return [p, n, uv, idx]

static func build(mat: ShaderMaterial, parent: Node3D) -> int:
	var tris := 0
	for part: Array in [_ring(0), _ring(1), _vent(), _ring(2)]:
		var mi := MeshInstance3D.new(); mi.mesh = _mesh(part[0], part[1], part[2], part[3]); mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		parent.add_child(mi)
		tris += part[3].size() / 3
	return tris
