// Shared by every spatial shader of the project. The GPU passes have the same functions in core/shaders/common.wgsl.
// Spatial shaders do their own lighting: write the lit color to EMISSION, ALBEDO = vec3(0.0), an empty light(), NORMAL and ROUGHNESS
// as usual (Godot's prepass hands both to the shadow, GI and light passes). Characters and what they carry: GI_MODE_DYNAMIC on the node.
global uniform sampler2D g_light0 : filter_nearest, repeat_disable;      // rgb irradiance E (outgoing diffuse = albedo * E / PI), a ambient occlusion
global uniform sampler2D g_light1 : filter_nearest, repeat_disable;      // rgb specular radiance (multiply with env_brdf), a sun visibility
global uniform sampler2D g_height : filter_linear, repeat_disable;       // ground: r height (m), g loose, b damp fresh soil, a heat
global uniform sampler2D g_sky : filter_linear_mipmap, repeat_enable;
global uniform sampler2D g_blue_noise : filter_nearest, repeat_enable;
global uniform sampler2D g_lights : filter_nearest, repeat_disable;      // texel (0..2, i): posA range | posB size | color kind
global uniform int g_light_count;
global uniform vec4 g_sun_dir;                                           // xyz toward the sun
global uniform vec4 g_sun_color;                                         // rgb irradiance on a facing surface, w exposure
global uniform vec4 g_sky_ambient;
global uniform vec4 g_time;                                              // game seconds, scaled dt, frame index, real seconds

const float FIELD = 48.0;
const float INV_PI = 0.31830988618;

float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat3(vec3 x) { return clamp(x, vec3(0.0), vec3(1.0)); }
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float max3(vec3 v) { return max(v.x, max(v.y, v.z)); }

// ---- ground ----
vec4 field_at(vec2 xz) { return textureLod(g_height, xz / FIELD + 0.5, 0.0); }
float field_inside(vec2 xz) { vec2 d = abs(xz / FIELD * 2.0); return 1.0 - smoothstep(0.90, 1.0, max(d.x, d.y)); }
vec3 height_normal(vec2 xz) {
	float e = FIELD / 1024.0;
	return normalize(vec3(field_at(xz - vec2(e, 0.0)).r - field_at(xz + vec2(e, 0.0)).r, 2.0 * e, field_at(xz - vec2(0.0, e)).r - field_at(xz + vec2(0.0, e)).r));
}
float terrain_ramp(float a, float b, float x) { float t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
float base_height(vec2 p) {
	float x = p.x; float z = p.y;
	float lane = 0.016 * sin(x * 0.9 + 1.3) * sin(z * 1.1 + 0.4) + 0.009 * sin(x * 2.3 + z * 1.7);
	float mounds = 0.42 + 0.30 * sin(x * 0.37 + 0.7) + 0.17 * sin(x * 0.83 + z * 0.41 + 2.1) + 0.10 * sin(z * 0.9 + x * 0.21);
	return lane + terrain_ramp(-5.5, -15.0, z) * mounds - 0.25 * terrain_ramp(8.0, 20.0, z);
}

// ---- hashes and noise ----
uvec3 pcg3(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}
vec3 hash33(ivec3 p) { return vec3(pcg3(uvec3(p))) / 4294967295.0; }
vec2 hash22(ivec2 p) { return hash33(ivec3(p, 17)).xy; }
float hash21(ivec2 p) { return hash33(ivec3(p, 29)).x; }
float vnoise2(vec2 p) {
	ivec2 i = ivec2(floor(p)); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + ivec2(1, 0)), u.x), mix(hash21(i + ivec2(0, 1)), hash21(i + ivec2(1, 1)), u.x), u.y);
}
float gnoise3(vec3 p) {
	ivec3 i = ivec3(floor(p)); vec3 f = fract(p); vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float r[8];
	for (int k = 0; k < 8; k++) { ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1); r[k] = dot(hash33(i + o) * 2.0 - 1.0, f - vec3(o)); }
	return mix(mix(mix(r[0], r[1], u.x), mix(r[2], r[3], u.x), u.y), mix(mix(r[4], r[5], u.x), mix(r[6], r[7], u.x), u.y), u.z) * 1.15;
}
float fbm2(vec2 p, int oct) { float a = 0.5; float s = 0.0; for (int i = 0; i < oct; i++) { s += a * vnoise2(p); p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 11.7; a *= 0.5; } return s; }
float fbm3(vec3 p, int oct) { float a = 0.5; float s = 0.0; for (int i = 0; i < oct; i++) { s += a * gnoise3(p); p = p * 2.03 + vec3(3.1, 7.3, 1.7); a *= 0.5; } return s; }
vec3 voronoi2(vec2 p) {                                                  // x F1, y F2 - F1 (edge distance), z cell id 0..1
	ivec2 n = ivec2(floor(p)); vec2 f = fract(p); float f1 = 8.0; float f2 = 8.0; float id = 0.0;
	for (int j = -1; j <= 1; j++) { for (int i = -1; i <= 1; i++) {
		ivec2 g = ivec2(i, j); float d = length(vec2(g) + hash22(n + g) - f);
		if (d < f1) { f2 = f1; f1 = d; id = hash21(n + g + 91); } else if (d < f2) { f2 = d; }
	} }
	return vec3(f1, f2 - f1, id);
}
vec4 blue_noise(vec2 pix, int k) {
	vec4 t = texelFetch(g_blue_noise, (ivec2(pix) + ivec2(k * 37, k * 71)) & ivec2(127), 0);
	return fract(t + float(int(g_time.z) & 63) * vec4(0.61803399, 0.75487767, 0.56984029, 0.81917251));
}

// ---- BRDF ----
float d_ggx(float noh, float a) { float a2 = a * a; float d = (noh * a2 - noh) * noh + 1.0; return a2 / (PI * d * d + 1e-7); }
float v_smith(float nov, float nol, float a) { float a2 = a * a; return 0.5 / (nol * sqrt(nov * nov * (1.0 - a2) + a2) + nov * sqrt(nol * nol * (1.0 - a2) + a2) + 1e-5); }
vec3 f_schlick(vec3 f0, float u) { float f = pow(1.0 - u, 5.0); return f + f0 * (1.0 - f); }
vec3 env_brdf(vec3 f0, float rough, float nov) {
	vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	vec2 ab = vec2(-1.04, 1.04) * (min(r.x * r.x, exp2(-9.28 * nov)) * r.x + r.y) + r.zw;
	return f0 * ab.x + ab.y;
}

// ---- sky and energy lights ----
vec3 sky_at(vec3 d, float lod) { return textureLod(g_sky, vec2(atan(d.z, d.x) * 0.15915494309 + 0.5, acos(clamp(d.y, -1.0, 1.0)) * INV_PI), lod).rgb; }
struct Energy { vec3 color; float kind; vec3 l; float atten; };
Energy energy_light(int i, vec3 p) {                                     // for (int i = 0; i < g_light_count; i++) ...  skip kind 1 on the world, kind 2 on characters
	vec4 a = texelFetch(g_lights, ivec2(0, i), 0); vec4 b = texelFetch(g_lights, ivec2(1, i), 0); vec4 c = texelFetch(g_lights, ivec2(2, i), 0);
	vec3 ab = b.xyz - a.xyz; vec3 q = a.xyz + ab * sat(dot(p - a.xyz, ab) / max(dot(ab, ab), 1e-6));
	vec3 d = q - p; float d2 = dot(d, d); float r2 = a.w * a.w; float w = sat(1.0 - (d2 * d2) / (r2 * r2));
	return Energy(c.rgb, c.w, d / sqrt(max(d2, 1e-6)), w * w / (d2 + max(b.w * b.w, 0.01)));
}
