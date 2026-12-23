extends RefCounted
## GI acceptance tests (ports of test/furnace.js and test/noise.js). Run:
##   python3 tools/lab.py "only=gi" @render/gi/test.gd
## Furnace: uniform sky radiance 1, every surface albedo 1, no sun or lights: everything must read about 1.
## Noise: in a still scene the half-resolution result and the probe atlas must hardly change from frame to frame.

const TestScene := preload("res://render/gi/test_scene.gd")
## the stand-in game with its script stopped: fighters hold still, only the camera is placed
class Still extends "res://stubs/game.gd":
	func update(_dt: float, _real_dt: float) -> void:
		Core.time.scale = 1.0
		for v in Core.mod.fighters.views: v.time_scale = 0.0
		var pr: Array = PRESETS[cam_preset] if cam_preset is String else cam_preset
		Core.camera.look_at_from_position(pr[0], pr[1])
		Core.camera.fov = pr[2]

func _halves(tex: RID) -> PackedByteArray: return Core.gpu.rd.texture_get_data(tex, 0)

func _stats(v: Array[float]) -> Dictionary:
	v.sort()
	var sum := 0.0
	for x in v: sum += x
	var at := func(p: float) -> float: return snappedf(v[int((v.size() - 1) * p)], 0.001)
	return { n = v.size(), mean = snappedf(sum / v.size(), 0.0001), p01 = at.call(0.01), p10 = at.call(0.1), p50 = at.call(0.5), p90 = at.call(0.9), p99 = at.call(0.99) }

func _furnace(lab: Node) -> Dictionary:
	var gi: Node = Core.mod.gi
	gi.state.furnace = true
	gi.state.force_hysteresis = 0.9
	await lab.step(500)
	# probe atlas, interior texels of active probes (value is E / PI)
	var P: RefCounted = gi.probes
	var data := Core.gpu.rd.buffer_get_data(P.probe_data).to_float32_array()
	var irr := _halves(P.irr[P.front])
	var width: int = P.IRR_SIZE.x
	var all: Array[float] = []
	var open: Array[float] = []
	var active := 0
	for p in P.PROBES:
		if data[p * 4 + 3] < 0.5: continue
		active += 1
		var x: int = p % P.NX; var y: int = (p / P.NX) % P.NY; var z: int = p / (P.NX * P.NY)
		for j in range(1, 7):
			for i in range(1, 7):
				var val := irr.decode_half(((z * 8 + j) * width + (x + y * P.NX) * 8 + i) * 8)
				all.append(val)
				if y >= 4: open.append(val)
	var result := { activeProbes = active, atlasAll = _stats(all), atlasUpperLayers = _stats(open) }
	# final half-resolution irradiance on visible surfaces, both layer combinations
	for ssgi in [true, false]:
		Core.toggles.ssgi = ssgi
		await lab.step(40)
		var S: RefCounted = gi.screen
		var out := _halves(S.out)
		var geom := Core.gpu.rd.texture_get_data(S.geom[S.current()], 0)
		var vis: Array[float] = []
		var ground: Array[float] = []
		for y in range(0, S.h, 3):
			for x in range(0, S.w, 3):
				var o: int = (y * S.w + x)
				var z := geom.decode_float(o * 16)
				if z <= 0.0 or z > 14.0: continue
				var val := out.decode_half(o * 8) / PI
				vis.append(val)
				var n := Vector2(geom.decode_float(o * 16 + 4), geom.decode_float(o * 16 + 8))
				if 1.0 - absf(n.x) - absf(n.y) >= -1.0 and Vector3(n.x, n.y, 1.0 - absf(n.x) - absf(n.y)).normalized().y > 0.98: ground.append(val)
		result["probes+ssgi" if ssgi else "probes only"] = { visible = _stats(vis), upFacing = _stats(ground) }
	Core.toggles.ssgi = true
	# giProbe(), the three-fetch lookup of smoke, particles and raw draws: open air must read E = PI
	result.giProbe = _probe_lookup([Vector3(0, 1.5, 0), Vector3(-6, 3, 2), Vector3(7, 4, -3)])
	for v in result.giProbe: lab.check(absf(v - 1.0) < 0.06, "furnace: giProbe reads %s, want 1" % v)
	gi.state.furnace = false
	gi.state.force_hysteresis = -1.0
	# the probes must neither lose nor create light
	lab.check(absf(result.atlasUpperLayers.p50 - 1.0) < 0.05, "furnace: open probes read %s, want 1" % result.atlasUpperLayers.p50)
	lab.check(result.atlasAll.mean > 0.85 and result.atlasAll.p99 < 1.08, "furnace: all probes mean %s p99 %s" % [result.atlasAll.mean, result.atlasAll.p99])
	for k in ["probes+ssgi", "probes only"]:
		lab.check(result[k].upFacing.p50 > 0.85 and result[k].upFacing.p50 < 1.08, "furnace %s: ground reads %s" % [k, result[k].upFacing.p50])
		lab.check(result[k].visible.p99 < 1.12, "furnace %s: surfaces gain energy, p99 %s" % [k, result[k].visible.p99])
	return result

const PROBE_CODE := """
#include <frame>
#include <common>
#include <gi 1>
@group(2) @binding(0) var<storage, read_write> io : array<vec4f>;
@compute @workgroup_size(1) fn main(@builtin(global_invocation_id) id : vec3u) {
  io[id.x] = vec4f(giProbe(io[id.x].xyz, vec3f(0.0, 1.0, 0.0)) / PI, 0.0);
}
"""

func _probe_lookup(points: Array) -> Array:
	var G := Core.gpu
	var data := PackedFloat32Array()
	for p: Vector3 in points: data.append_array([p.x, p.y, p.z, 0.0])
	var buf := G.buffer("gi.testPoints", data)
	var prog := G.compute(PROBE_CODE)
	G.dispatch(prog, [Core.mod.gi.bind(prog, 1), G.bind(prog, 2, [buf])], points.size())
	var out := G.rd.buffer_get_data(buf).to_float32_array()
	G.free_rid(buf)
	return range(points.size()).map(func(i): return snappedf(out[i * 4 + 1], 0.001))

func _measure(lab: Node, get_tex: Callable) -> Dictionary:
	var frames: Array[PackedByteArray] = []
	for i in 8:
		await lab.step()
		frames.append(_halves(get_tex.call()))
	var rel: Array[float] = []
	var texels := frames[0].size() / 8
	for p in range(0, texels, 3):
		var m := 0.0
		var d := 0.0
		var v := PackedFloat32Array()
		for i in 8: v.append(frames[i].decode_half(p * 8 + 2))      # green, as in the web test
		for i in 8: m += v[i] / 8.0
		if m < 0.05: continue
		for i in range(1, 8): d += absf(v[i] - v[i - 1]) / 7.0
		rel.append(d / m)
	rel.sort()
	var at := func(q: float) -> float: return snappedf(100.0 * rel[int((rel.size() - 1) * q)], 0.01)
	return { p50 = at.call(0.5), p95 = at.call(0.95), p999 = at.call(0.999) }

## E / PI of the half resolution result at a world point, or -1 when something else covers it
func _irradiance_at(p: Vector3) -> float:
	var S: RefCounted = Core.mod.gi.screen
	var cam := Core.camera
	var uv := cam.unproject_position(p) / Vector2(Core.view.size)
	var x := int(uv.x * S.w)
	var y := int(uv.y * S.h)
	var z := Core.gpu.rd.texture_get_data(S.geom[S.current()], 0).decode_float((y * S.w + x) * 16)
	if absf(z + (cam.global_transform.affine_inverse() * p).z) > 0.3: return -1.0
	var out := _halves(S.out)
	var o: int = (y * S.w + x) * 8
	return (out.decode_half(o) + out.decode_half(o + 2) + out.decode_half(o + 4)) / 3.0 / PI

## A bright light behind a wall must not reach the ground and the wall face in front of it.
func _leak(lab: Node, thickness: float) -> Dictionary:
	var wall := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(10, 4, thickness)
	wall.mesh = box
	wall.material_override = TestScene.new()._mat(Vector3(0.5, 0.45, 0.4))
	wall.material_override.shader = load("res://core/shading/world.gdshader")
	wall.position = Vector3(0, 1.8, 4.0)
	Core.world.add_child(wall)
	var proxy := Core.proxies.add({ shape = "box", xform = Transform3D(Basis.from_scale(box.size * 0.5), wall.position), albedo = Vector3(0.5, 0.45, 0.4) })
	var points := { ground_near = Vector3(0, 0.0, 4.0 + thickness * 0.5 + 0.5), ground_far = Vector3(1.5, 0.0, 6.0), face_low = Vector3(-1.0, 0.5, 4.0 + thickness * 0.5), face_high = Vector3(1.0, 2.0, 4.0 + thickness * 0.5) }
	await lab.step(150)
	var before := {}
	for k in points: before[k] = _irradiance_at(points[k])
	var light: Registries.Light = Core.lights.add({ pos = Vector3(0, 0.8, 4.0 - thickness * 0.5 - 0.8), color = Vector3.ONE, intensity = 60.0, reach = 10.0 })
	await lab.step(150)
	var result := {}
	for k in points:
		var lit := _irradiance_at(points[k])
		result[k] = { off = snappedf(before[k], 0.001), on = snappedf(lit, 0.001) }
		lab.check(before[k] >= 0.0, "leak: point %s is hidden" % k)
		lab.check(lit - before[k] < 0.08 + before[k] * 0.1, "light leaks through a %s m wall at %s: %s -> %s" % [thickness, k, before[k], lit])
	light.remove()
	Core.proxies.remove(proxy)
	wall.queue_free()
	await lab.step(30)
	return result

func run(lab: Node) -> Variant:
	var game := Still.new()
	game.name = "Still"
	game.cam_preset = [Vector3(0, 2.4, 9.5), Vector3(0, 1.0, -1.5), 40.0]
	Core.add_child(game)
	Core.mod.game = game
	var scene := TestScene.new()
	Core.world.add_child(scene)
	await lab.step(60)
	scene.frozen = -2.5
	await lab.step(200)
	var gi: Node = Core.mod.gi
	var noise := {
		screen = await _measure(lab, func(): return gi.screen.out),
		probeAtlas = await _measure(lab, func(): return gi.probes.irr[gi.probes.front]),
	}
	# percent change per frame
	lab.check(noise.screen.p50 < 1.0 and noise.screen.p95 < 4.0, "screen layer flickers: %s" % noise.screen)
	lab.check(noise.probeAtlas.p50 < 1.0 and noise.probeAtlas.p95 < 4.0, "probe atlas flickers: %s" % noise.probeAtlas)
	await lab.snap("gi-still")
	lab.view(6); await lab.snap("gi-still-irr"); lab.view(4); await lab.snap("gi-still-ao"); lab.view(0)
	for k in [["gi", "gi-test-gi-off"], ["ssgi", "gi-test-ssgi-off"]]:
		Core.toggles[k[0]] = false
		await lab.step(40); await lab.snap(k[1])
		Core.toggles[k[0]] = true
		await lab.step(40)
	var furnace := await _furnace(lab)
	scene.light_on = false
	scene.cap_on = false
	game.cam_preset = [Vector3(0, 4.5, 12.0), Vector3(0, 0.8, 3.0), 40.0]
	var leak := { thick_1m = await _leak(lab, 1.0), thin_36cm = await _leak(lab, 0.36) }
	return { percentChangePerFrame = noise, furnace = furnace, leak = leak }
