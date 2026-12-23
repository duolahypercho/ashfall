// Physically based lighting for the world. In fragment():
//   vec3 N = world normal; NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz; ROUGHNESS = rough; ALBEDO = vec3(0.0);
//   EMISSION = lit_world(albedo, rough, metal, ao, relief, N, view_dir_world(INV_VIEW_MATRIX, VIEW), FRAGCOORD.xy);
#include "res://core/shading/common.gdshaderinc"

vec3 view_dir_world(mat4 inv_view, vec3 view) { return (inv_view * vec4(view, 0.0)).xyz; }

// ao: baked or relief occlusion of the material. relief: 0 lit, 1 shadowed by its own parallax relief.
vec3 lit_world(vec3 albedo, float rough, float metal, float ao, float relief, vec3 N, vec3 V, vec2 pix) {
	vec4 l0 = texelFetch(g_light0, ivec2(pix), 0); vec4 l1 = texelFetch(g_light1, ivec2(pix), 0);
	float nov = max(dot(N, V), 0.02); float a = rough * rough;
	vec3 f0 = mix(vec3(0.04), albedo, metal); vec3 diff = albedo * (1.0 - metal);
	vec3 L = g_sun_dir.xyz; float nol = sat(dot(N, L)); vec3 H = normalize(L + V);
	vec3 spec = d_ggx(sat(dot(N, H)), max(a, 0.02)) * v_smith(nov, nol, a) * f_schlick(f0, sat(dot(V, H)));
	vec3 col = (diff * INV_PI + spec) * g_sun_color.rgb * nol * l1.a * (1.0 - relief);
	col += diff * INV_PI * l0.rgb * ao;
	return col + l1.rgb * env_brdf(f0, rough, nov) * mix(1.0, ao, 0.7);
}
