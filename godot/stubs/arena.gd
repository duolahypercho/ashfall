extends GameModule
## Stand-in arena: soil that follows the published heightfield, a few rocks, a plain sky.

const GROUND := """
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/surface.gdshaderinc"
varying vec3 wpos;
void vertex() { VERTEX.y = field_at(VERTEX.xz).r; wpos = VERTEX; }
void fragment() {
	vec3 N = height_normal(wpos.xz); vec4 f = field_at(wpos.xz);
	NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz; ROUGHNESS = 0.92; ALBEDO = vec3(0.0);
	float n = vnoise2(wpos.xz * 1.7) + 0.4 * vnoise2(wpos.xz * 9.0);
	vec3 soil = mix(mix(vec3(0.23, 0.14, 0.085), vec3(0.36, 0.23, 0.14), smoothstep(0.2, 1.1, n)), vec3(0.09, 0.055, 0.035), f.b * 0.8 + f.g * 0.25);
	EMISSION = lit_world(soil, 0.92, 0.0, 1.0, 0.0, N, view_dir_world(INV_VIEW_MATRIX, VIEW), FRAGCOORD.xy) + vec3(1.0, 0.28, 0.06) * f.a * f.a * 6.0;
}
void light() { }
"""
const SKY := """
#include <frame>
#include <common>
#include <sky>
@group(1) @binding(0) var skyTex : texture_2d<f32>;
struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.p.z = 0.0; o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }
@fragment fn fs(i : O) -> @location(0) vec4f { return vec4f(skySample(skyTex, normalize(worldFromDepth(i.uv, 0.001) - frame.camPos.xyz), 0.0), 1.0); }
"""

func setup() -> void:
	var plane := PlaneMesh.new(); plane.size = Vector2(48, 48); plane.subdivide_width = 383; plane.subdivide_depth = 383; plane.custom_aabb = AABB(Vector3(-24, -2, -24), Vector3(48, 6, 48))
	var sh := Shader.new(); sh.code = GROUND; var m := ShaderMaterial.new(); m.shader = sh
	var g := MeshInstance3D.new(); g.mesh = plane; g.material_override = m; Core.world.add_child(g)
	var rock := ShaderMaterial.new(); rock.shader = load("res://core/shading/world.gdshader"); rock.set_shader_parameter("albedo", Color(0.3, 0.24, 0.2).linear_to_srgb())
	for r in [[-7, -5, 1.6], [-4, -8, 2.4], [5, -7, 2.0], [9, -4, 1.4], [1, -11, 3.2], [12, -9, 3], [-12, -9, 3.4]]:
		var s: float = r[2]; var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = Vector3(1.7, 1.7, 1.7); mi.mesh = b; mi.material_override = rock
		mi.transform = Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), r[0] * 3.1) * Basis.from_scale(Vector3(s, s * 0.85, s * 0.9)), Vector3(r[0], s * 0.35, r[1])); Core.world.add_child(mi)
		Core.proxies.add({ shape = "box", xform = mi.transform * Transform3D(Basis.from_scale(Vector3.ONE * 0.85), Vector3.ZERO), albedo = Vector3(0.3, 0.24, 0.2) })
		Core.casters.add({ name = "rock", mesh = b, xform = mi.transform, center = mi.position, radius = s * 1.5, dynamic = false, visible = true })
	var p := Core.gpu.render(SKY, "vs", "fs", { depth = "test" }); var set1 := Core.gpu.bind(p, 1, [Core.tex.sky])
	Core.add_pass("backdrop", "sky", func(l: int, fb: RID): Core.gpu.draw(l, p, fb, [set1]), 0)
