// Shared by the arena's spatial shaders: material maps, aerial perspective, anti-aliased roughness.
#include "res://core/shading/surface.gdshaderinc"

uniform sampler2DArray set_a : filter_linear_mipmap_anisotropic, repeat_enable;   // r height, g albedo variation, b roughness, a cavity AO
uniform sampler2DArray set_b : filter_linear_mipmap_anisotropic, repeat_enable;   // rg slope, b crack, a sqrt(slope variance)/2

// ---- aerial perspective: the in-scattered share takes the colour of the sky just above the horizon in that direction ----
vec3 haze_color(vec3 P, vec3 cam) { vec3 d = normalize(P - cam); return sky_at(normalize(vec3(d.x, 0.045, d.z)), 3.0) * 0.62; }
float haze_amount(vec3 P, vec3 cam) {
	float dist = max(distance(P, cam) - 22.0, 0.0);
	return (1.0 - exp(-dist / 380.0)) * (0.35 + 0.65 * exp(-max(P.y, 0.0) / 45.0));
}
// Normal detail that the mips averaged away comes back as roughness, so the far field does not sparkle against the low sun.
float aa_rough(float rough, float var_a) {
	float a2 = rough * rough * rough * rough + min(var_a * var_a * 4.0 * 0.5, 0.25);
	return sqrt(sqrt(a2));
}
