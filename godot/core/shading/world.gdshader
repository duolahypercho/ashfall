// Plain world material: the shortest complete example of the lighting contract.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/surface.gdshaderinc"
uniform vec3 albedo : source_color = vec3(0.5);
uniform float roughness = 0.85;
uniform float metallic = 0.0;
uniform vec3 emission = vec3(0.0);

void fragment() {
	vec3 N = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ROUGHNESS = roughness; ALBEDO = vec3(0.0);
	EMISSION = lit_world(albedo, roughness, metallic, 1.0, 0.0, N, view_dir_world(INV_VIEW_MATRIX, VIEW), FRAGCOORD.xy) + emission;
}
void light() { }
