// The sea of magma far below the slab: dark drifting crust, bright seams, swallowed by its own glow toward the horizon.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled, cull_disabled;
#include "res://core/shading/surface.gdshaderinc"
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float dist = distance(wpos, CAMERA_POSITION_WORLD);
	vec2 p = wpos.xz * 0.045 + vec2(g_time.x * 0.012, g_time.x * 0.004);
	vec2 w = vec2(vnoise2(p * 1.7), vnoise2(p * 1.7 + 9.0)) * 0.9;
	vec3 v = voronoi2(p + w);
	float seam = 1.0 - smoothstep(0.02, 0.22, v.y);
	float hot = vnoise2(p * 0.35 + 3.0) * 0.7 + vnoise2(p * 2.6 - g_time.x * 0.05) * 0.3;
	vec3 col = vec3(0.020, 0.004, 0.004) + vec3(1.0, 0.16, 0.012) * seam * (0.6 + 3.6 * smoothstep(0.35, 0.8, hot)) + vec3(1.0, 0.45, 0.08) * pow(seam, 4.0) * smoothstep(0.5, 0.85, hot) * 4.0;
	col += vec3(0.7, 0.09, 0.006) * smoothstep(0.62, 0.85, hot) * 1.4;
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	col = mix(col, sky_at(normalize(vec3(d.x, -0.02, d.z)), 2.0), smoothstep(150.0, 620.0, dist));
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz; ROUGHNESS = 1.0; ALBEDO = vec3(0.0);
	EMISSION = col;
}
void light() { }
