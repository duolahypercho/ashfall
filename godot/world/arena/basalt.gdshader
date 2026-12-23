// Basalt of the Hollow: the slab's ragged underside, its column clusters and the far floating rocks. Lit by the moon through
// the ordinary light pass; magma from below is painted on (the sea is far outside the light volume).
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/surface.gdshaderinc"
uniform float under = 1.0;      // how strongly the sea lights faces that look down
uniform float veins = 0.0;      // glowing fissures (underside of the slab)
uniform float far_haze = 0.0;   // 1: melt into the sky with distance
varying vec3 wpos;
varying vec3 wnrm;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = MODEL_NORMAL_MATRIX * NORMAL; }
void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 F = normalize(cross(dFdx(wpos), dFdy(wpos)));
	if (dot(F, V) < 0.0) { F = -F; }
	vec3 N = normalize(mix(normalize(wnrm), F, 0.45));
	float g = gnoise3(wpos * vec3(3.1, 0.8, 3.1)); float fine = gnoise3(wpos * 11.0);
	N = normalize(N + vec3(g, fine * 0.4, gnoise3(wpos * vec3(3.1, 0.8, 3.1) + 9.0)) * 0.6);
	float band = gnoise3(vec3(wpos.x * 0.3, wpos.y * 2.3, wpos.z * 0.3));
	vec3 albedo = mix(vec3(0.012, 0.012, 0.017), vec3(0.085, 0.072, 0.082), sat(0.45 + band * 1.3 + fine * 0.5));
	float rough = 0.55 + fine * 0.2;
	vec3 em = vec3(0.0);
	float below = sat(0.35 - N.y * 0.9) * sat(0.75 - wpos.y * 0.12);
	em += vec3(0.62, 0.10, 0.012) * below * under * (0.35 + albedo.r * 5.0);
	if (veins > 0.0) {
		float crack = abs(gnoise3(wpos * vec3(0.85, 0.5, 0.85) + gnoise3(wpos * 2.0) * 0.5));
		em += vec3(1.0, 0.24, 0.02) * (1.0 - smoothstep(0.0, 0.06, crack)) * veins * sat(-wpos.y * 0.5) * 3.5;
	}
	float rim = pow(1.0 - sat(dot(N, V)), 4.0);
	em += vec3(0.05, 0.07, 0.16) * rim * sat(N.y + 0.6);
	ALBEDO = vec3(0.0); ROUGHNESS = sat(rough); NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz;
	vec3 col = lit_world(albedo, sat(rough), 0.0, 0.85, 0.0, N, V, FRAGCOORD.xy) + em;
	if (far_haze > 0.0) {
		float h = (1.0 - exp(-distance(wpos, CAMERA_POSITION_WORLD) / 210.0)) * far_haze;
		col = mix(col, sky_at(normalize(vec3(-V.x, max(-V.y, -0.03), -V.z)), 3.0), h);
	}
	EMISSION = col;
}
void light() { }
