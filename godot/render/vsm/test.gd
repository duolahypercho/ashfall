extends RefCounted
## python3 tools/lab.py "only=vsm" @render/vsm/test.gd
## Casters built here (a static box, a skinned mesh, instances) and sunShadow() read back at points whose answer is known
## from the sun direction: the box's shadow is where the box is, projected along the sun onto the ground.

const PROBE := """
#include <frame>
#include <common>
#include <vsm 1>
@group(2) @binding(0) var<storage, read> points : array<vec4f>;
@group(2) @binding(1) var<storage, read_write> lit : array<f32>;
@compute @workgroup_size(1) fn main(@builtin(global_invocation_id) id : vec3u) {
  let P = points[id.x].xyz;
  lit[id.x] = sunShadow(P, vec3f(0.0, 1.0, 0.0), vec2f(f32(id.x) + 0.5, 0.5), distance(P, frame.camPos.xyz));
}
"""
const N := 32

var lab
var _p: Gpu.Program
var _in: RID
var _out: RID
var _set: RID

## Where the shadow of a point lands on the ground.
func drop(q: Vector3) -> Vector3:
	var S := Core.sun.dir.normalized()
	var h := 0.0
	var at := q
	for i in 4:
		at = q - S * ((q.y - h) / S.y)
		h = Terrain.base_height(at.x, at.z)
	return Vector3(at.x, h, at.z)

func probe(points: Array) -> PackedFloat32Array:
	var f := PackedFloat32Array(); f.resize(N * 4)
	for i in points.size():
		f[i * 4] = points[i].x; f[i * 4 + 1] = points[i].y; f[i * 4 + 2] = points[i].z
	Core.gpu.write(_in, f)
	await lab.step(2)
	return Core.gpu.rd.buffer_get_data(_out).to_float32_array().slice(0, points.size())

## Every point of `dark` is in shadow, every point of `bright` is lit.
func expect(what: String, dark: Array, bright: Array) -> void:
	var v: PackedFloat32Array = await probe(dark + bright)
	var ok := true
	for i in v.size():
		if (v[i] > 0.05) if i < dark.size() else (v[i] < 0.95): ok = false
	print("%s  %s  shadowed %s  lit %s" % ["ok  " if ok else "FAIL", what, str(v.slice(0, dark.size())), str(v.slice(dark.size()))])
	lab.check(ok, what)

static func rows(t: Transform3D) -> PackedFloat32Array:
	var b := t.basis
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, t.origin.x, b.x.y, b.y.y, b.z.y, t.origin.y, b.x.z, b.y.z, b.z.z, t.origin.z])

## Two separate blocks, one per bone: bone 0 around y = 0, bone 1 around y = 0.6.
static func skinned_mesh() -> ArrayMesh:
	var verts := PackedVector3Array(); var normals := PackedVector3Array(); var idx := PackedInt32Array()
	var bones := PackedInt32Array(); var weights := PackedFloat32Array()
	for bone in 2:
		var box := BoxMesh.new(); box.size = Vector3(0.4, 0.4, 0.4)
		var a := box.get_mesh_arrays()
		var base := verts.size()
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:
			verts.append(v + Vector3(0, 0.6 * bone, 0))
			bones.append_array([bone, 0, 0, 0]); weights.append_array([1.0, 0.0, 0.0, 0.0])
		normals.append_array(a[Mesh.ARRAY_NORMAL])
		for i: int in a[Mesh.ARRAY_INDEX]: idx.append(base + i)
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts; arrays[Mesh.ARRAY_NORMAL] = normals; arrays[Mesh.ARRAY_INDEX] = idx
	arrays[Mesh.ARRAY_BONES] = bones; arrays[Mesh.ARRAY_WEIGHTS] = weights
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m

func show_mesh(mesh: Mesh, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.transform = xf
	var m := ShaderMaterial.new(); m.shader = load("res://core/shading/world.gdshader"); m.set_shader_parameter("albedo", Color(0.55, 0.2, 0.15))
	mi.material_override = m
	Core.world.add_child(mi)
	return mi

func run(l) -> Variant:
	lab = l
	var G := Core.gpu
	var vsm = Core.mod.vsm
	_p = G.compute(PROBE)
	_in = G.buffer("vsm.test.in", N * 16); _out = G.buffer("vsm.test.out", N * 4)
	_set = G.bind(_p, 2, [_in, _out])
	Core.add_pass("shadow", "vsm.test", func(): G.dispatch(_p, [vsm.bind(_p, 1), _set], N), 20)
	Core.mod.game.hitstop = 1e9                       # the stand-in fight stands still
	Core.toggles.fog = false
	lab.cam([Vector3(0.0, 7.0, 11.0), Vector3(0.0, 0.0, 3.0), 46.0])
	await lab.step(30)

	# ---- a static box -----------------------------------------------------------------------------
	var box := BoxMesh.new(); box.size = Vector3(0.5, 0.5, 0.5)
	var at := Vector3(1.2, 1.2, 1.0)
	var mi := show_mesh(box, Transform3D(Basis.IDENTITY, at))
	var side := Vector3(0.9, 0, 0)
	await expect("open ground before there is a box", [], [drop(at), drop(at) + side])
	var caster := Core.casters.add({ name = "test box", mesh = box, xform = mi.transform, center = at, radius = 0.45, dynamic = false, visible = true })
	await lab.step(20)
	var below := Vector3(at.x, Terrain.base_height(at.x, at.z), at.z)
	await expect("static box: shadow where the sun puts it", [drop(at)], [drop(at) + side, drop(at) - side, below])
	await lab.step(30)
	print("     cached: ", vsm.stats)
	lab.check(vsm.stats.rendered == 0 and vsm.stats.requested > 0, "static pages are cached (rendered 0)")
	lab.check(vsm.stats.failed == 0, "no page allocation failed")

	Core.casters.invalidate(at, 0.6)
	var redrawn := 0
	for i in 8: await lab.step(1); redrawn = maxi(redrawn, vsm.stats.rendered)
	print("     redrawn after invalidate: ", redrawn)
	lab.check(redrawn > 0 and redrawn < vsm.stats.requested, "invalidate redraws the pages there, and only those")

	var was := drop(at)
	at = Vector3(2.4, 1.2, 1.0); mi.position = at
	caster.xform = mi.transform; caster.center = at
	await lab.step(10)
	await expect("static box moved: the cached pages follow", [drop(at)], [was])

	# ---- a skinned mesh ---------------------------------------------------------------------------
	var mesh := skinned_mesh()
	var root := Vector3(1.0, 0.9, 0.4)
	var bone1 := Vector3.ZERO
	var bones := G.buffer("vsm.test.bones", rows(Transform3D(Basis.IDENTITY, root)) + rows(Transform3D(Basis.IDENTITY, root + bone1)))
	var skin := Core.casters.add({ name = "test skin", mesh = mesh, skin = { bones = bones, base = 0 }, center = root + Vector3(0.4, 0.3, 0), radius = 1.2, dynamic = true, visible = true })
	await lab.step(10)
	var low := root
	var high := root + Vector3(0, 0.6, 0)
	await expect("skinned mesh in rest pose", [drop(low), drop(high)], [drop(high + Vector3(0.9, 0, 0))])
	bone1 = Vector3(0.9, 0, 0)
	G.write(bones, rows(Transform3D(Basis.IDENTITY, root + bone1)), 48)
	await lab.step(10)
	await expect("skinned mesh, bone 1 moved", [drop(low), drop(high + bone1)], [drop(high)])
	# show the same pose with plain meshes so the picture can be judged
	var cube := BoxMesh.new(); cube.size = Vector3(0.4, 0.4, 0.4)
	var shown := [show_mesh(cube, Transform3D(Basis.IDENTITY, low)), show_mesh(cube, Transform3D(Basis.IDENTITY, high + bone1))]
	await lab.step(10)
	await lab.snap("vsm-test")
	lab.view(9); await lab.step(3); await lab.snap("vsm-test-pages"); lab.view(0)

	# ---- instances --------------------------------------------------------------------------------
	var spots := [Vector3(-1.4, 0.6, 2.6), Vector3(-0.6, 0.6, 2.6), Vector3(0.2, 0.6, 2.6)]
	var data := PackedFloat32Array()
	for p in spots: data.append_array(rows(Transform3D(Basis.from_scale(Vector3.ONE * 0.6), p)))
	var inst := G.buffer("vsm.test.inst", data)
	var many := Core.casters.add({ name = "test instances", mesh = box, instances = inst, count = 2, instance_radius = 0.45, center = spots[1], radius = 1.4, dynamic = false, visible = true })
	await lab.step(10)
	await expect("instances: two of three", [drop(spots[0]), drop(spots[1])], [drop(spots[2])])
	many.count = 3
	many.indirect = G.buffer("vsm.test.count", PackedInt32Array([1, 0, 0, 0]))      # a count only the GPU knows
	Core.casters.invalidate(spots[1], 1.4)
	await lab.step(10)
	await expect("instances: GPU-side count of one", [drop(spots[0])], [drop(spots[1]), drop(spots[2])])

	# ---- moving, then at rest ---------------------------------------------------------------------
	# a static-declared caster that moves is drawn into the dynamic pages and goes back into the cache when it stops,
	# with no invalidate from its owner: its shadow must be there, and only there, at every step on the way
	var before: int = vsm.stats.dynamic
	var from := at
	for k in 6:
		at = from + Vector3(0.12 * (k + 1), 0.0, 0.0)
		mi.position = at; caster.xform = mi.transform; caster.center = at
		var v: PackedFloat32Array = await probe([drop(at)])
		lab.check(v[0] < 0.05, "moving caster has no shadow at step %d (%f)" % [k, v[0]])
	var worst := 0.0
	var most := 0
	for k in 30:
		var v: PackedFloat32Array = await probe([drop(at)])
		worst = maxf(worst, v[0]); most = maxi(most, vsm.stats.dynamic)
	print("     dynamic pages before %d, during %d, after %d; most light in the shadow while settling %f" % [before, most, vsm.stats.dynamic, worst])
	lab.check(worst < 0.05, "the shadow flickered when the caster went back into the cache")
	lab.check(most > before and vsm.stats.dynamic <= before, "the resting caster left the dynamic pages")
	await expect("came to rest: old place lit", [drop(at)], [drop(from)])
	lab.check(vsm.stats.rendered == 0, "nothing is redrawn once it rests")
	lab.check(vsm.stats.dropped == 0, "no places dropped")

	# ---- switches ---------------------------------------------------------------------------------
	Core.toggles.vsm = false
	await lab.step(5)
	await expect("vsm off: everything lit", [], [drop(at), drop(low), drop(spots[0])])
	Core.toggles.vsm = true
	await lab.step(10)
	await expect("vsm on again", [drop(at), drop(low), drop(spots[0])], [was])

	for c in [caster, skin, many]: Core.casters.remove(c)
	await lab.step(10)
	await expect("casters removed: no shadow left in the cache", [], [drop(at), drop(low), drop(spots[0])])
	for m in shown + [mi]: m.queue_free()
	return vsm.stats
