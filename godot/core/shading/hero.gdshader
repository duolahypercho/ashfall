// Plain character material without textures, used by the stand-in figures.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/hero.gdshaderinc"
uniform vec3 albedo : source_color = vec3(0.5);
uniform float roughness = 0.7;
uniform float metallic = 0.0;
uniform float skin = 0.0;
uniform vec4 flash = vec4(1.0, 1.0, 1.0, 0.0);
varying vec3 wpos;

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 N = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ROUGHNESS = roughness; ALBEDO = vec3(0.0);
	vec3 c = lit_hero(albedo, roughness, metallic, 1.0, skin, 0.0, N, N, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, wpos, INV_VIEW_MATRIX, FRAGCOORD.xy, -VERTEX.z);
	EMISSION = flashed(c, flash, max(dot(N, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), 0.0));
}
void light() { }
