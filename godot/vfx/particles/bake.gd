extends RefCounted
## Builds the smoke flipbooks on the GPU at load: 4 variants x 64 frames x 256 px, six-way lighting + opacity + heat.

const VARIANTS := 4
const FRAMES := 64
const TILE := 256
const ATLAS := TILE * 8
const MIPS := 4
const PATH := "res://vfx/particles/bake.wgsl"

static func _res(o: Dictionary) -> Array:
	var a := []
	a.resize(16)
	for k in o: a[k] = o[k]
	return a

## Returns [atlasA, atlasB]. Spread over several frames: one huge command buffer would trip the GPU watchdog.
static func run(tree: SceneTree) -> Array[RID]:
	var g := Core.gpu
	var shape := g.texture("particles.shape", { size = [128, 128, 128], format = "rgba8unorm", dim = 3 })
	var curl := g.texture("particles.curl", { size = [64, 64, 64], format = "rgba8unorm", dim = 3 })
	var dens := g.texture("particles.dens", { size = [96, 96, 96], format = "rgba16float", dim = 3 })
	var la := g.texture("particles.la", { size = [96, 96, 96], format = "rgba8unorm", dim = 3 })
	var lb := g.texture("particles.lb", { size = [96, 96, 96], format = "rgba8unorm", dim = 3 })
	var light := g.buffer("particles.bakeLight", 96 * 96 * 96 * 6 * 4)
	var job := g.buffer("particles.job", 16)
	var atlas: Array[RID] = []
	for n in ["atlasA", "atlasB"]: atlas.append(g.texture("particles." + n, { size = [ATLAS, ATLAS], format = "rgba8unorm", layers = VARIANTS, mips = MIPS }))
	var p := {}
	for e in ["noiseShape", "noiseCurl", "density", "pack", "march", "mip"]: p[e] = g.compute(PATH, e)
	var sweeps: Array[Gpu.Program] = []
	for a in 3: sweeps.append(g.compute(PATH, "sweep", { AXIS = a }))

	g.dispatch(p.noiseShape, [g.bind(p.noiseShape, 1, _res({ 0: shape }))], 32, 32, 32)
	g.dispatch(p.noiseCurl, [g.bind(p.noiseCurl, 1, _res({ 0: curl }))], 16, 16, 16)
	var slices: Array[RID] = []
	var view := func(t: RID, layer: int, level: int) -> RID:
		var s := g.mip(t, level, layer); slices.append(s); return s
	var s_density := g.bind(p.density, 1, _res({ 1: shape, 2: curl, 3: dens, 15: job }))
	var s_sweep: Array[RID] = []
	for a in 3: s_sweep.append(g.bind(sweeps[a], 1, _res({ 4: dens, 5: light, 15: job })))
	var s_pack := g.bind(p.pack, 1, _res({ 6: light, 7: la, 8: lb }))
	for v in VARIANTS:
		var s_march := g.bind(p.march, 1, _res({ 4: dens, 9: la, 10: lb, 11: view.call(atlas[0], v, 0), 12: view.call(atlas[1], v, 0), 15: job }))
		for f in FRAMES:
			g.write(job, PackedInt32Array([v, f, 0, 0]))
			g.dispatch(p.density, [s_density], 24, 24, 24)
			for a in 3: g.dispatch(sweeps[a], [s_sweep[a]], 12, 12, 1)
			g.dispatch(p.pack, [s_pack], 24, 24, 24)
			g.dispatch(p.march, [s_march], TILE / 8, TILE / 8, 1)
			if f % 16 == 15: await tree.process_frame
		for m in range(1, MIPS):
			for t in atlas:
				var n := ceili((ATLAS >> m) / 8.0)
				g.dispatch(p.mip, [g.bind(p.mip, 1, _res({ 13: view.call(t, v, m - 1), 14: view.call(t, v, m) }))], n, n, 1)
	await tree.process_frame
	# slices die with their textures; the atlas slices are freed here, before anything could free the atlas
	for r in slices: g.free_rid(r)
	for r in [shape, curl, dens, la, lb, light, job]: g.free_rid(r)
	return atlas
