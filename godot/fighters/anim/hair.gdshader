// Ribbons of fine hair over the sculpted locks (fighters/models/source/haircards.py). Hairs are cut out with noise that changes every frame; the anti-aliasing makes soft hair of it.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled, cull_disabled;
#include "res://core/shading/hero.gdshaderinc"
uniform sampler2D strands : filter_linear_mipmap_anisotropic, repeat_disable;      // R coverage, G random per hair, B depth in the ribbon
uniform vec4 flash = vec4(1.0, 1.0, 1.0, 0.0);
varying vec3 wpos; varying vec3 wn; varying vec3 wt;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = mat3(MODEL_MATRIX) * NORMAL; wt = mat3(MODEL_MATRIX) * TANGENT; }
void fragment() {
	vec3 s = texture(strands, UV).rgb; vec3 V = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz; vec3 T = normalize(wt); vec3 G = normalize(wn);
	float h = clamp(fwidth(s.r) * 0.9, 0.16, 0.5); float a = smoothstep(0.42 - h, 0.42 + h, s.r) * smoothstep(0.0, 0.05, UV.x);      // clean edges close up, soft ones far away
	if (a < 0.02 + 0.96 * blue_noise(FRAGCOORD.xy, 5).x) { discard; }
	float rnd = fract(s.g + UV2.x * 7.0); vec3 base = pow(COLOR.rgb, vec3(2.2)) * (0.90 + 0.42 * rnd);      // stored as sRGB, so dark hair keeps its steps
	NORMAL = normalize((VIEW_MATRIX * vec4(G, 0.0)).xyz); ROUGHNESS = 0.6; ALBEDO = vec3(0.0);
	EMISSION = flashed(lit_hair(base, T, G, V, wpos, INV_VIEW_MATRIX, FRAGCOORD.xy, rnd, mix(0.10, 1.0, s.b) * mix(0.45, 1.0, UV2.y) * mix(0.55, 1.0, smoothstep(0.0, 0.45, UV.x)), 1.0), flash, 0.75);
}
void light() { }
