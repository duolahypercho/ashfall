extends RefCounted
## Load-time GPU bakes: the four tileable material sets and the sunset sky. Spread over several frames (await) so no single
## submission runs long enough to trip the GPU watchdog.

const DIR := "res://world/arena/"
const TEX_SIZE := 2048
const MIPS := 12
# tile size and relief depth in metres, in layer order: crust, soil, strata, masonry
const SETS := [[3.2, 0.048], [2.0, 0.05], [3.0, 0.09], [2.0, 0.03]]
const SKY_W := 4096
const SKY_H := 2048
const TILE := 512
const NOISE := 128

var set_a: RID
var set_b: RID
var sky_noise: RID
var sky_hi: RID
var hollow_hi: RID
var stage_sky: Array[RID] = []

func bake_materials(node: Node) -> void:
	var g := Core.gpu
	var desc := { size = [TEX_SIZE, TEX_SIZE], format = "rgba8unorm", mips = MIPS, layers = SETS.size(), usage = "sampled+storage" }
	set_a = g.texture("arena set a", desc)
	set_b = g.texture("arena set b", desc)
	var tmp := g.texture("arena shape", { size = [TEX_SIZE, TEX_SIZE], format = "rgba16float" })
	var shape := g.compute(DIR + "bake.wgsl", "shape")
	var finish := g.compute(DIR + "bake_finish.wgsl")
	var mip := g.compute(DIR + "bake_mip.wgsl")
	var used: Array[RID] = []
	for layer in SETS.size():
		var info := PackedByteArray(); info.resize(16)
		info.encode_u32(0, layer); info.encode_float(4, SETS[layer][1]); info.encode_float(8, SETS[layer][0])
		var ubo := g.buffer("arena bake info", info, "uniform")
		g.dispatch_size(shape, [g.bind(shape, 1, [ubo, tmp])], TEX_SIZE, TEX_SIZE)
		var a := g.mip(set_a, 0, layer); var b := g.mip(set_b, 0, layer)
		g.dispatch_size(finish, [g.bind(finish, 1, [ubo, tmp, a, b])], TEX_SIZE, TEX_SIZE)
		for m in range(1, MIPS):
			var a2 := g.mip(set_a, m, layer); var b2 := g.mip(set_b, m, layer)
			var n := maxi(1, TEX_SIZE >> m)
			g.dispatch_size(mip, [g.bind(mip, 1, [a, b, a2, b2])], n, n)
			used.append(a); used.append(b)
			a = a2; b = b2
		used.append(a); used.append(b); used.append(ubo)
		await node.get_tree().process_frame
	for r in used: g.free_rid(r)
	g.free_rid(tmp)

## A filtered copy of one stage's sky, kept so a change of stage is eight texture copies.
func _sky_texture(name: String) -> RID:
	return Core.gpu.texture(name, { size = [1024, 512], format = "rgba16float", mips = 8 })

## Raymarches the sunset equirect once, filters it into stage_sky[0] and returns the ambient colour of the upper half.
func bake_sunset(node: Node) -> Vector3:
	var g := Core.gpu
	sky_noise = g.texture("arena noise3d", { size = [NOISE, NOISE, NOISE], dim = 3, format = "rgba8unorm" })
	sky_hi = g.texture("arena sky hi", { size = [SKY_W, SKY_H], format = "rgba16float" })
	var noise := g.compute(DIR + "sky_noise.wgsl")
	g.dispatch(noise, [g.bind(noise, 1, [sky_noise])], NOISE / 4, NOISE / 4, NOISE / 4)
	var bake := g.compute(DIR + "sky_bake.wgsl")
	var used: Array[RID] = []
	var k := 0
	for y in range(0, SKY_H, TILE):
		for x in range(0, SKY_W, TILE):
			var tile := g.buffer("arena sky tile", PackedInt32Array([x, y, 0, 0]), "uniform")
			g.dispatch_size(bake, [g.bind(bake, 1, [tile, sky_noise, sky_hi])], TILE, TILE)
			used.append(tile)
			k += 1
			if k % 4 == 0: await node.get_tree().process_frame
	stage_sky.append(_sky_texture("arena sky sunset"))
	await _filter(node, sky_hi, stage_sky[0], 1.0)
	for r in used: g.free_rid(r)
	return _ambient(stage_sky[0])

## The same for the Hollow's sky (no sun disc in it).
func bake_hollow(node: Node) -> Vector3:
	var g := Core.gpu
	hollow_hi = g.texture("arena hollow sky hi", { size = [2048, 1024], format = "rgba16float" })
	var bake := g.compute(DIR + "hollow_sky.wgsl")
	g.dispatch_size(bake, [g.bind(bake, 1, [hollow_hi])], 2048, 1024)
	await node.get_tree().process_frame
	stage_sky.append(_sky_texture("arena sky hollow"))
	await _filter(node, hollow_hi, stage_sky[1], 0.0)
	return _ambient(stage_sky[1])

func _filter(node: Node, hi: RID, into: RID, sun_disc: float) -> void:
	var g := Core.gpu
	var filter := g.compute(DIR + "sky_filter.wgsl")
	var sigmas := [0.0, 0.014, 0.032, 0.065, 0.13, 0.24, 0.42, 0.68]
	var src := hi
	var used: Array[RID] = []
	for m in sigmas.size():
		var u := g.buffer("arena sky filter", PackedFloat32Array([sigmas[m], 0.0 if m == 0 else 1.0, sun_disc, 0.0]), "uniform")
		var dst := g.mip(into, m)
		g.dispatch_size(filter, [g.bind(filter, 1, [u, src, dst])], 1024 >> m, 512 >> m)
		used.append(u); used.append(dst)
		src = dst
	await node.get_tree().process_frame
	for r in used: g.free_rid(r)

## Makes one stage's sky the one everything reads.
func use_sky(stage: int) -> void:
	for m in 8:
		Core.gpu.rd.texture_copy(stage_sky[stage], Core.tex.sky, Vector3.ZERO, Vector3.ZERO, Vector3(1024 >> m, 512 >> m, 1), m, m, 0, 0)

## Solid-angle weighted average of the upper hemisphere, read from mip 4 (64 x 32).
func _ambient(tex: RID) -> Vector3:
	var bytes := Core.gpu.rd.texture_get_data(tex, 0)
	var off := 0
	for m in 4: off += (1024 >> m) * (512 >> m) * 8
	var img := Image.create_from_data(64, 32, false, Image.FORMAT_RGBAH, bytes.slice(off, off + 64 * 32 * 8))
	var sum := Vector3.ZERO; var total := 0.0
	for y in 16:
		var w := sin((y + 0.5) / 32.0 * PI)
		for x in 64:
			var c := img.get_pixel(x, y)
			sum += Vector3(c.r, c.g, c.b) * w; total += w
	return sum / total
