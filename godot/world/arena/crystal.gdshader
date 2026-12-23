// Black volcanic glass: mirrors the sky, holds a little violet fire inside and lights up along its edges.
// Used for the floating shards, the columns and (through the breakables' MultiMeshes) their broken pieces.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/surface.gdshaderinc"
varying vec3 wpos;
varying vec3 lpos;
varying vec3 wnrm;
varying flat float seed;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX;
	wnrm = MODEL_NORMAL_MATRIX * NORMAL;
	seed = INSTANCE_CUSTOM.w;
}
void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 F = normalize(cross(dFdx(wpos), dFdy(wpos)));
	if (dot(F, V) < 0.0) { F = -F; }
	vec3 N = normalize(mix(normalize(wnrm), F, 0.85));
	float nov = sat(dot(N, V));
	float streak = gnoise3(lpos * vec3(4.0, 1.3, 4.0) + seed * 17.0);
	float inner = smoothstep(0.12, 0.55, gnoise3(lpos * 2.2 + reflect(-V, N) * 0.7 + seed * 5.0));
	vec3 albedo = vec3(0.008, 0.008, 0.016);
	float rough = 0.06 + sat(streak) * 0.2;
	vec3 glow = mix(vec3(0.35, 0.16, 1.0), vec3(1.0, 0.22, 0.05), sat(0.6 - lpos.y * 0.7));
	vec3 em = glow * inner * 0.35 + vec3(0.32, 0.42, 1.0) * pow(1.0 - nov, 3.0) * 0.55 + vec3(0.5, 0.55, 1.2) * smoothstep(0.30, 0.55, streak) * 0.12;
	ALBEDO = vec3(0.0); ROUGHNESS = rough; NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz;
	EMISSION = lit_world(albedo, rough, 0.0, 1.0, 0.0, N, V, FRAGCOORD.xy) + sky_at(reflect(-V, N), 1.0) * f_schlick(vec3(0.06), nov) + em;
}
void light() { }
