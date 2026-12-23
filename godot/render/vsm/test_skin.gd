extends RefCounted
## Compare shadows from compact triangle runs with a deliberately full list.
## python3 tools/lab.py 'only=game,vsm,fighters,arena size=1600x900' @render/vsm/test_skin.gd
const Casters := preload("casters.gd")
const PROBE := """
#include <frame>
#include <common>
#include <vsm 1>
@group(2) @binding(0) var<storage, read_write> shade : array<f32>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let P = vec3f((f32(id.x) - 192.0) / 32.0, 0.01, (f32(id.y) - 48.0) / 32.0);
  shade[id.y * 384u + id.x] = sunShadow(P, vec3f(0.0, 1.0, 0.0), vec2f(id.xy)+0.5, distance(P, frame.camPos.xyz));
}
"""

var vsm: Node
var probe: Gpu.Program
var bin: Gpu.Program
var finish: Gpu.Program
var bin_set: RID
var finish_set: RID
var bin_mesh := {}
var normal: Dictionary
var forced: Dictionary
var requested := false

func _target() -> Dictionary:
	var g := Core.gpu
	var values := g.buffer("shadow proof", 384 * 256 * 4)
	return { result = values, set = g.bind(probe, 2, [values]), draws = g.buffer("shadow commands", Casters.MAX_SKIN * 16) }

func _sample(t: Dictionary) -> void:
	var g := Core.gpu
	g.rd.buffer_copy(vsm._casters.skin_draws, t.draws, 0, 0, Casters.MAX_SKIN * 16)
	g.dispatch(probe, [vsm.bind(probe, 1), t.set], 48, 32)

## Draw twice in the same frame. Animation, shadow pages and the 64-frame
## dither pattern must all stay unchanged for a meaningful comparison.
func _compare() -> void:
	if not requested: return
	requested = false
	var g := Core.gpu
	var c = vsm._casters
	_sample(normal)
	g.rd.buffer_clear(c.skin_draws, 0, Casters.MAX_SKIN * 16)
	for e in c.skinned:
		if e.seen > 0: g.dispatch(bin, [bin_set, bin_mesh[e.s]], ceili(e.indices / float(Casters.SKIN_RUN * 64)))
	g.dispatch(finish, [finish_set])
	var draw := g.begin(vsm._fb_d, null, 1.0)
	vsm._draw_meshes(draw, vsm._fb_d, 1)
	vsm._draw_skinned(draw, vsm._fb_d)
	g.end()
	_sample(forced)

func _read(t: Dictionary) -> Dictionary:
	var draws := Core.gpu.rd.buffer_get_data(t.draws).to_int32_array()
	var tris := 0
	var fallbacks := 0
	for e in vsm._casters.skinned:
		var i: int = e.s * 4
		if draws[i + 3] != 0: fallbacks += 1
		tris += draws[i] * draws[i + 1] / 3
	return { tris = tris, fallbacks = fallbacks, samples = Core.gpu.rd.buffer_get_data(t.result).to_float32_array() }

func _check(lab: Node) -> void:
	requested = true
	await lab.step()
	var a := _read(normal)
	var b := _read(forced)
	var worst := 0.0
	var dark := 0
	for i in a.samples.size():
		if a.samples[i] < 0.1: dark += 1
		worst = maxf(worst, absf(a.samples[i] - b.samples[i]))
	print("SKIN ", Core.fighter_ids, " compact ", a.tris, " full ", b.tris, " fallbacks ", b.fallbacks, " worst difference ", worst)
	lab.check(a.fallbacks == 0 and b.fallbacks > 0, "list capacity path was not exercised")
	lab.check(dark > 500 and worst < 0.05, "missing or changed shadow")
	lab.check(a.tris < b.tris / 2, "skin culling did not halve submitted triangles")

func run(lab: Node) -> void:
	vsm = Core.mod.vsm
	var game: Node = Core.mod.game
	var c = vsm._casters
	var g := Core.gpu
	probe = g.compute(PROBE)
	normal = _target()
	forced = _target()
	var constants := { SKIN_AT = Casters.SKIN_AT, RUN = Casters.SKIN_RUN, COPIES = 1 }
	bin = g.compute("res://render/vsm/skin_pages.wgsl", "bin", constants)
	finish = g.compute("res://render/vsm/skin_pages.wgsl", "finish", constants)
	bin_set = g.bind(bin, 1, [c.args, c.skin_draws, c.visible, vsm._page_list])
	finish_set = g.bind(finish, 1, [c.args, c.skin_draws])
	var pass_ := Core.add_pass("shadow", "probe skin", _compare, 100)
	lab.cam("side")
	for pair in [["raiken", "enma"], ["gozan", "wukong"]]:
		game.set_mode("versus")
		game.select(0, pair[0]); game.select(1, pair[1]); game.skip_intro({ gap = 2.0, meter = 3.0 })
		await lab.step(60)
		for e in c.skinned:
			bin_mesh[e.s] = g.bind(bin, 2, [e.skin_ubo, e.projected, e.index_data, e.pairs])
		game.input.press(0, "super")
		for i in 5:
			await lab.step(23)
			await _check(lab)
	pass_.enabled = false
