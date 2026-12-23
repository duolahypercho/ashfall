extends GameModule
## Stand-in post: a filmic curve, no temporal passes. Keeps the scene-linear picture for the screen-space GI.
const CODE := """
#include <frame>
#include <common>
@group(1) @binding(0) var src  : texture_2d<f32>;
@group(1) @binding(1) var prev : texture_storage_2d<rgba16float, write>;
@group(1) @binding(2) var dst  : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn keep(@builtin(global_invocation_id) id : vec3u) {
  if (all(id.xy < vec2u(frame.res.xy))) { textureStore(prev, id.xy, vec4f(textureLoad(src, id.xy, 0).rgb, 1.0)); }
}
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let uv = (vec2f(id.xy) + 0.5) * frame.outRes.zw;
  if (any(uv >= vec2f(1.0))) { return; }
  let c = textureSampleLevel(src, sLinear, uv, 0.0).rgb * frame.sunColor.a;
  textureStore(dst, id.xy, vec4f((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14), 1.0));
}
"""
var hdr := false
var fx := Fx.new()
var _keep: Gpu.Program; var _main: Gpu.Program; var _color: RID; var _set_keep: RID; var _set_main: RID

class Fx extends RefCounted:
	func impact_frame(_o: Dictionary) -> void: pass
	func speed_lines(_amount: float, _seconds: float, _center: Variant = null) -> void: pass
	func radial_blur(_amount: float, _seconds: float, _center: Variant = null) -> void: pass
	func chroma(_amount: float, _seconds: float) -> void: pass
	func flash(_rgb: Vector3, _amount: float, _seconds: float) -> void: pass
	func letterbox(_on: bool) -> void: pass
	func desaturate(_amount: float, _seconds: float) -> void: pass
	func exposure_kick(_ev: float, _seconds: float) -> void: pass
	func focus(_pos: Vector3, _amount: float) -> void: pass

func setup() -> void: _keep = Core.gpu.compute(CODE, "keep"); _main = Core.gpu.compute(CODE)
func choose_scale() -> void: pass
func set_hdr(on: bool) -> void: hdr = on

func encode() -> void:
	var g := Core.gpu
	if _color != Core.tex.color or not _set_main.is_valid() or not g.rd.uniform_set_is_valid(_set_main):
		_color = Core.tex.color; _set_keep = g.bind(_keep, 1, [_color, Core.tex.prev_color]); _set_main = g.bind(_main, 1, [_color, null, Core.tex.out])
	g.mark("post.stub")
	g.dispatch_size(_keep, [_set_keep], Core.size.x, Core.size.y); g.dispatch_size(_main, [_set_main], Core.out_size.x, Core.out_size.y)
