// A character model's imported textures under the fighters' own lighting (the core runs without Godot lights).
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://core/shading/hero.gdshaderinc"
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D metal_tex : hint_default_white, filter_linear_mipmap;
uniform vec4 rough_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform vec4 metal_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float normal_amount = 0.0;
uniform float roughness = 0.7;
uniform float metallic = 0.0;
uniform float skin = 0.0;
uniform float hair = 0.0;
uniform sampler2D mask_tex : hint_default_black, filter_linear_mipmap;      // R skin, G hair, B eyes
uniform float mask_on = 0.0;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap;
uniform float ao_on = 0.0;
uniform sampler2D glow_tex : source_color, hint_default_black, filter_linear_mipmap;      // emission picture of the model
uniform float glow = 0.0;                 // 1 = as painted; the game may raise it when the fighter powers up
uniform float hair_flow = 0.0;           // 1 = the tangents of hair point along the hair
uniform vec4 flash = vec4(1.0, 1.0, 1.0, 0.0);
// The painted eyes move inside their lids (face.gd, fighters/anim/source/eyes.py). eye_map is in UV space, so it follows the head
// and never paints a lid: R eyeball, GB place on the flat picture of that eye, A which eye. eye_iris: per eye side by side, the
// iris alone on top, the eye without it under that (alpha there = paint that is always covered), then the shut lid (colour; alpha
// = how far down the opening a pixel is). The lids are drawn here too where the head's own lid bones tear the face (eye_shut).
uniform sampler2D eye_map : hint_default_transparent, filter_linear, repeat_disable;
uniform sampler2D eye_iris : source_color, hint_default_transparent, filter_linear_mipmap, repeat_disable;
uniform sampler2D eye_glow : source_color, hint_default_black, filter_linear_mipmap, repeat_disable;
uniform float eye_on = 0.0;
uniform float eye_lit = 0.0;              // 1 = the eyes shine (eye_glow goes with them)
uniform vec4 eye_gaze = vec4(0.0);        // shift of the iris on the flat picture: xy the fighter's right eye, zw the left
uniform float eye_shut = 0.0;             // 0 open .. 1 shut, drawn over the eyeball
uniform float eye_lash = 0.0;             // a dark line along the edge of the upper lid (people)
// Breathing: the ribcage and belly swell along the surface around one point (body.gd). World space, metres.
uniform vec4 breath_at = vec4(0.0);       // centre, swell in metres (0 = off)
uniform vec3 breath_size = vec3(0.2);     // how far it reaches: sideways, up and down, front to back
// A baggy top that is part of the body mesh: its hem lags, flaps and swings (face.gd works out how). Never the skin, and only
// ever away from the body or along it, so nothing goes through.
uniform vec4 loose_at = vec4(0.0);        // a point over the hem in the middle of the body, how far it reaches (0 = off)
uniform vec3 loose_move = vec3(0.0);      // where it is now, world metres
varying vec3 wpos;
varying flat float mirrored;       // the right-hand fighter is a mirrored body: its visible faces count as back faces

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; mirrored = determinant(mat3(MODEL_MATRIX)) < 0.0 ? 1.0 : 0.0;
	if (breath_at.w != 0.0) {
		vec3 d = (wpos - breath_at.xyz) / breath_size;
		float k = 1.0 - dot(d, d);
		if (k > 0.0) {
			mat3 m = mat3(MODEL_MATRIX);
			float per_metre = 1.0 / length(m[0]);          // the body is scaled and, for one of them, mirrored: same length on every axis
			vec3 n = NORMAL; n.y *= 0.35;                  // out, hardly up
			VERTEX += n * (breath_at.w * k * k * per_metre);
		}
	}
	if (loose_at.w > 0.0) {
		vec3 d = (wpos - loose_at.xyz) / loose_at.w;
		float k = 1.0 - dot(d, d);
		if (k > 0.0) {
			mat3 m = mat3(MODEL_MATRIX);
			k *= 1.0 - textureLod(mask_tex, UV, 0.0).r * mask_on;
			// the hem and up to the ribs: not the trousers under it, not the arms beside it
			k = min(k * 2.2, 1.0) * smoothstep(-0.34, -0.22, d.y) * (1.0 - smoothstep(0.62, 0.8, length(d.xz)));
			vec3 n = normalize(m * NORMAL);
			vec3 to = loose_move - n * min(dot(loose_move, n), 0.0);
			VERTEX += (to * m) * (k / dot(m[0], m[0]));      // world to model: the same scale on every axis
		}
	}
}
/// The colour of the painted eye at e (the map) with the iris moved: base where nothing moved.
vec3 eyed(vec3 base, sampler2D pic, vec4 e, vec2 shift, float eye, float cover) {
	float moving = smoothstep(0.001, 0.006, length(shift));
	vec2 at = e.gb;
	vec2 here = vec2((at.x + eye) * 0.5, at.y / 3.0);
	vec4 was = texture(pic, here);                                             // the iris where it was painted
	vec4 bare = texture(pic, here + vec2(0.0, 1.0 / 3.0));
	vec4 now = texture(pic, vec2((clamp(at.x - shift.x, 0.0, 1.0) + eye) * 0.5, clamp(at.y - shift.y, 0.0, 1.0) / 3.0));
	vec3 c = mix(base, bare.rgb * cover, max(was.a * moving, bare.a));
	c = mix(c, now.rgb * cover, now.a * moving);
	return mix(base, c, e.r);
}
void fragment() {
	vec3 G = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz) * (FRONT_FACING != (mirrored > 0.5) ? 1.0 : -1.0);
	vec3 N = G;
	if (normal_amount > 0.0) {
		// tangent frame from screen derivatives, so models without tangents work and mirrored bodies stay right
		vec3 dp1 = dFdx(wpos); vec3 dp2 = dFdy(wpos); vec2 du1 = dFdx(UV); vec2 du2 = dFdy(UV);
		vec3 p2 = cross(dp2, G); vec3 p1 = cross(G, dp1);
		vec3 T = p2 * du1.x + p1 * du2.x; vec3 B = p2 * du1.y + p1 * du2.y;
		float inv = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
		vec2 n = (texture(normal_tex, UV).rg * 2.0 - 1.0) * normal_amount;
		N = normalize(T * inv * n.x - B * inv * n.y + G * sqrt(max(0.0, 1.0 - dot(n, n))));
	}
	vec3 base = texture(albedo_tex, UV).rgb * albedo_color.rgb;
	vec4 e = eye_on > 0.0 ? textureLod(eye_map, UV, 0.0) : vec4(0.0);
	float eye = step(0.75, e.a);
	vec2 shift = mix(eye_gaze.xy, eye_gaze.zw, eye);
	if (e.r > 0.004) base = eyed(base, eye_iris, e, shift, eye, albedo_color.r);
	float cover = 0.0;                 // how much of this pixel is shut lid
	if (eye_shut > 0.01 && e.r > 0.004) {
		vec4 lid = textureLod(eye_iris, vec2((e.g + eye) * 0.5, (e.b + 2.0) / 3.0), 0.0);
		float t = lid.a;
		float upper = eye_shut * 0.74; float lower = 1.0 - eye_shut * 0.3;     // the lid comes down, the lower one a little up
		float soft = fwidth(t) * 0.7 + 0.025;
		cover = max(1.0 - smoothstep(upper - soft, upper + soft, t), smoothstep(lower - soft, lower + soft, t));
		cover *= smoothstep(0.01, 0.1, eye_shut) * smoothstep(0.01, 0.3, e.r);     // to the very rim, or the white shows round it
		// (lids are a shade pinker than the white of an eye, or a shut eye reads as a blank one)
		vec3 flesh = lid.rgb * albedo_color.rgb * mix(0.72, 0.86, smoothstep(0.1, 0.55, t)) * mix(vec3(1.0), vec3(0.95, 0.77, 0.7), eye_lash) * (1.0 - 0.34 * smoothstep(upper - 0.3, upper, t) * step(t, upper));      // the fold's shadow at its edge
		flesh *= 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.16, abs(t - upper - 0.1))) * (1.0 - step(lower, t));                  // and what it throws on the eye
		float lash = eye_lash * (1.0 - smoothstep(0.08, 0.17 + soft, abs(t - upper + 0.02)));
		base = mix(base, mix(flesh, vec3(0.022, 0.012, 0.009), lash), cover);
		base *= 1.0 - 0.25 * (1.0 - cover) * (1.0 - smoothstep(upper, upper + 0.2, t)) * eye_shut;
		N = normalize(mix(N, G, cover));
	}
	float rough = clamp(dot(texture(rough_tex, UV), rough_channel) * roughness, 0.05, 1.0);
	float metal = dot(texture(metal_tex, UV), metal_channel) * metallic;
	ROUGHNESS = rough; ALBEDO = vec3(0.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	vec3 mask = texture(mask_tex, UV).rgb * mask_on; float ao = mix(1.0, texture(ao_tex, UV).r, ao_on);
	rough = mix(rough, 0.12, mask.b);                                          // wet eyes catch the light
	rough = mix(rough, 0.6, cover); mask.b *= 1.0 - cover;
	ROUGHNESS = rough;
	vec3 c = lit_hero(base, rough, metal, ao, max(max(skin, mask.r), cover), max(hair, mask.g), N, G, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, wpos, INV_VIEW_MATRIX, FRAGCOORD.xy, -VERTEX.z);
	float hs = max(hair, mask.g);
	if (hair_flow > 0.5 && hs > 0.02) {      // the lock under the ribbons: calm colour, no carved relief, light that follows the hair
		vec3 calm = textureLod(albedo_tex, UV, max(textureQueryLod(albedo_tex, UV).x, 0.0) + 3.5).rgb * albedo_color.rgb; vec3 Th = normalize((INV_VIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
		c = mix(c, lit_hair(mix(base, calm, 0.75) * 0.85, normalize(Th + (N - G) * 0.4), G, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, wpos, INV_VIEW_MATRIX, FRAGCOORD.xy, 0.5, 0.45, ao), smoothstep(0.02, 0.6, hs));
	}
	if (glow > 0.0) {
		vec3 g = texture(glow_tex, UV).rgb;
		if (eye_lit > 0.0 && e.r > 0.004) g = eyed(g, eye_glow, e, shift, eye, 1.0);
		c += g * glow * 2.5 * (1.0 - cover);
	}
	EMISSION = flashed(c, flash, max(dot(G, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), 0.0));
}
void light() { }
