// Character lighting: realistic materials under the arena's own light, with a light touch of anime in how the form is grouped.
// The world's sun, sky and bounce light do the work, as on the rocks. Because the sun stands behind the fighters, one large soft
// key from the camera side keeps faces and hands readable. STYLE 0 = purely physical, 1 = hard drawn steps.
#include "res://core/shading/common.gdshaderinc"
const float STYLE = 0.22;
const float EDGE_SKY = 0.85;        // edge light, 0 = off: full on dark materials, a third on light ones

float hero_step(float x, float at, float soft) { return mix(x, smoothstep(at - soft, at + soft, x), STYLE); }

// light scattered under the skin: the terminator is wide and red, narrow and blue
vec3 hero_wrap(float nl, float skin) {
	vec3 w = mix(vec3(0.10), vec3(0.48, 0.24, 0.16), skin);
	vec3 x = clamp((vec3(nl) + w) / ((1.0 + w) * (1.0 + w)), 0.0, 1.0);
	return x * mix(vec3(1.0), vec3(1.05, 0.98, 0.95), skin);
}

// two shifted strand highlights (Kajiya-Kay); T runs along the hair
vec3 hero_hair(vec3 albedo, vec3 T, vec3 N, vec3 H, float shift) {
	float a = dot(normalize(T + N * (-0.06 + shift)), H); float b = dot(normalize(T + N * (0.12 + shift)), H);
	return vec3(0.055) * pow(max(1.0 - a * a, 0.0), 90.0) + albedo * 0.30 * pow(max(1.0 - b * b, 0.0), 22.0);
}

// skin 0..1, hair 0..1, metal 0..1 per pixel. N carries the normal map, G is the smooth geometric normal.
vec3 lit_hero(vec3 albedo, float rough, float metal, float ao, float skin, float hair, vec3 N, vec3 G, vec3 V, vec3 P, mat4 inv_view, vec2 pix, float dist) {
	vec4 l0 = texelFetch(g_light0, ivec2(pix), 0); vec4 l1 = texelFetch(g_light1, ivec2(pix), 0);
	vec3 sun = g_sun_dir.xyz; float sh = l1.a * smoothstep(-0.30, 0.12, dot(G, g_sun_dir.xyz)); float nov = max(dot(N, V), 0.02); float occ = min(ao, l0.a);
	float cloth = (1.0 - skin) * (1.0 - hair) * (1.0 - metal) * smoothstep(0.45, 0.75, rough);
	rough = mix(rough, clamp(rough, 0.38, 0.55), skin); rough = mix(rough, min(rough, 0.42), hair); float a = max(rough * rough, 0.03);
	vec3 f0 = mix(vec3(mix(0.04, 0.028, skin)), albedo, metal); vec3 diff = albedo * (1.0 - metal);
	vec3 S = normalize(mix(N, G, 0.45 * skin));                      // skin blurs its small relief
	vec3 T = normalize(vec3(0.0, 1.0, 0.0) - G * G.y + vec3(1e-4)); float strand = (fract(sin(dot(floor(P * 260.0), vec3(12.99, 78.23, 37.72))) * 43758.5) - 0.5) * 0.10;

	// sky and bounce
	vec3 amb = l0.rgb * INV_PI; vec3 multi = mix(vec3(occ), pow(vec3(occ), vec3(0.55, 0.85, 1.0)), skin);      // light bleeding red into skin creases
	vec3 col = diff * amb * multi;

	// the sun
	float nl = dot(S, sun); vec3 H = normalize(sun + V);
	vec3 sc = g_sun_color.rgb * sh;
	col += diff * INV_PI * sc * hero_wrap(nl, skin) * mix(0.6, 1.0, occ);
	col += skin * albedo * vec3(0.55, 0.12, 0.05) * sc * INV_PI * pow(sat(dot(V, -normalize(sun + G * 0.35))), 4.0) * 0.8;       // thin parts glow against the sun
	float nls = sat(dot(N, sun));
	vec3 spec = d_ggx(sat(dot(N, H)), a) * v_smith(nov, max(nls, 0.02), a) * f_schlick(f0, sat(dot(V, H))) * nls;
	col += min(spec, vec3(4.0)) * sc * mix(1.0, 0.8, hair);
	col += hair * hero_hair(albedo, T, N, H, strand) * sc * sat(nl + 0.35);

	// the soft key: takes the colour of the sky light around the figure, so it never looks pasted in
	vec3 key = normalize(-inv_view[0].xyz * 0.62 + inv_view[1].xyz * 0.72 + inv_view[2].xyz * 0.60);
	float level = dot(amb, vec3(0.2126, 0.7152, 0.0722)); vec3 tint = mix(vec3(1.0, 0.94, 0.87), amb / max(level, 1e-3), 0.35);
	vec3 kc = tint * (0.40 + 0.35 * level) * mix(0.80, 1.0, sh);
	float kd = dot(S, key); float kw = hero_step(sat(kd * 0.62 + 0.38), 0.42, 0.10);
	vec3 kwrap = mix(vec3(kw), pow(vec3(kw), vec3(0.78, 1.0, 1.12)), skin);
	col += diff * kc * kwrap * mix(0.45, 1.0, occ);
	vec3 HK = normalize(key + V); float kn = sat(kd);
	vec3 ks = d_ggx(sat(dot(N, HK)), max(a, 0.09)) * v_smith(nov, max(kn, 0.02), max(a, 0.09)) * f_schlick(f0, sat(dot(V, HK))) * kn * 3.0;
	col += min(ks, vec3(2.0)) * kc * occ; col += hair * hero_hair(albedo, T, N, HK, strand) * kc * 2.2 * sat(kd + 0.3) * occ;

	// reflections, cloth fuzz
	col += l1.rgb * env_brdf(f0, rough, nov) * mix(1.0, occ, 0.8);
	col += cloth * (albedo * 0.7 + 0.03) * (amb + sc * INV_PI * sat(nl + 0.4) * 0.6) * pow(1.0 - nov, 3.5) * 0.9;

	// sky from behind and above on grazing surfaces: separates dark coats, feathers and suits from dark rocks
	vec3 back = normalize(-inv_view[2].xyz * 0.55 + inv_view[1].xyz * 0.70 + inv_view[0].xyz * 0.45 * sign(dot(G, inv_view[0].xyz)));
	float dark = mix(0.33, 1.0, 1.0 - smoothstep(0.03, 0.30, dot(albedo, vec3(0.2126, 0.7152, 0.0722))));
	col += mix(tint, normalize(g_sun_color.rgb + 1e-3) * 1.6, 0.35) * EDGE_SKY * dark * smoothstep(0.45, 0.95, 1.0 - max(dot(mix(G, N, 0.6), V), 0.0)) * smoothstep(-0.1, 0.6, dot(G, back)) * mix(0.25, 1.0, occ);

	// energy lights: soft shapes; the sum is compressed so a point-blank blast tints the figure but never bleaches it
	vec3 fill = vec3(0.0); vec3 edge_light = vec3(0.0);
	for (int i = 0; i < g_light_count; i++) {
		Energy l = energy_light(i, P);
		if (l.kind == 2.0 || l.atten <= 0.0) { continue; }
		float n = dot(S, l.l); vec3 c = l.color * min(l.atten, 2.0) * 0.22;
		fill += c * hero_step(sat(n * 0.75 + 0.25), 0.35, 0.12);
		edge_light += c * smoothstep(0.45, 0.85, 1.0 - nov) * smoothstep(-0.35, 0.3, n);
	}
	fill *= 0.95 / (0.95 + max3(fill)); edge_light *= 2.0 / (2.0 + max3(edge_light));
	return col * (1.0 - 0.38 * sat(max3(fill))) + albedo * fill + edge_light * 0.30;
}

// The flash of a blow: the outline burns, the body only brightens and keeps its drawing. Painted over whole it looks like glass and
// the player loses the fighter. a > 1: one flat colour (lab/cover.gd finds the figures by it).
vec3 flashed(vec3 c, vec4 f, float nov) {
	if (f.a > 1.0) { return f.rgb * 3.0; }
	float edge = smoothstep(0.35, 0.9, 1.0 - nov);
	return mix(c * (1.0 + 0.9 * f.a * f.rgb) + 0.05 * f.a * f.rgb, f.rgb * 3.0, f.a * edge);
}

// ---- hair ----
float hair_lobe(float b, float x) { return exp(-0.5 * x * x / (b * b)) / (2.5066283 * b); }
// One light on a hair (Marschner, in the short form of Karis 2016): r = white glint at the surface, trt = coloured glint from inside, tt = light coming through from behind.
// T runs from root to tip. shift moves the glints a little per strand. thru 0..1: how much light may pass.
vec3 hair_light(vec3 c, vec3 T, vec3 V, vec3 L, float rough, float shift, float thru) {
	float sl = clamp(dot(T, L), -1.0, 1.0); float sv = clamp(dot(T, V), -1.0, 1.0); float cd = cos(0.5 * abs(asin(sv) - asin(sl)));
	vec3 lp = L - sl * T; vec3 vp = V - sv * T; float cp = dot(lp, vp) * inversesqrt(dot(lp, lp) * dot(vp, vp) + 1e-4); float ch = sqrt(sat(0.5 + 0.5 * cp));
	float s = sl + sv + shift; float b = rough * rough;
	vec3 o = vec3(hair_lobe(b, s + 0.07) * 0.25 * ch * (0.0465 + 0.9535 * pow(1.0 - sqrt(sat(0.5 + 0.5 * dot(V, L))), 5.0)) * 1.6);
	float f = 0.0465 + 0.9535 * pow(1.0 - cd * 0.5, 5.0);
	o += hair_lobe(b * 2.0, s - 0.14) * exp(17.0 * cp - 16.78) * (1.0 - f) * (1.0 - f) * f * pow(c, vec3(0.8 / max(cd, 0.2))) * 4.0;
	o += thru * hair_lobe(b * 0.7, s - 0.035) * exp(-3.65 * cp - 3.98) * 0.8 * pow(c, vec3(0.5 / max(cd, 0.2)));
	return max(o, vec3(0.0));
}
// G: calm normal of the lock, gives the hair its volume. rnd: random per strand. top 0..1: how far out the hair lies (deep hair is darker).
vec3 lit_hair(vec3 albedo, vec3 T, vec3 G, vec3 V, vec3 P, mat4 inv_view, vec2 pix, float rnd, float top, float ao) {
	vec4 l0 = texelFetch(g_light0, ivec2(pix), 0); vec4 l1 = texelFetch(g_light1, ivec2(pix), 0); vec3 sun = g_sun_dir.xyz; float occ = min(ao, l0.a) * mix(0.45, 1.0, top);
	float sh = l1.a * smoothstep(-0.35, 0.25, dot(G, sun)) * mix(0.5, 1.0, top); float shift = (rnd - 0.5) * 0.14; float rough = 0.36 + 0.10 * rnd; vec3 c = max(albedo, vec3(0.004)); vec3 deep = pow(c, vec3(1.25)) * 1.12;
	vec3 amb = l0.rgb * INV_PI; vec3 col = c * amb * pow(vec3(occ), vec3(0.8));
	// a hair scatters around its whole circle: soft light that follows both the lock and the single hair
	float st = sqrt(max(1.0 - dot(T, sun) * dot(T, sun), 0.0)); vec3 sc = g_sun_color.rgb;
	col += mix(deep, c, sh) * INV_PI * sc * sh * sat((dot(G, sun) + 0.45) / 1.45) * mix(0.55, 1.0, st) * mix(0.6, 1.0, occ);
	col += hair_light(c, T, V, sun, rough, shift, 0.9 * top) * sc * mix(sh, l1.a, 0.4) * 0.45;
	vec3 key = normalize(-inv_view[0].xyz * 0.62 + inv_view[1].xyz * 0.72 + inv_view[2].xyz * 0.60); float level = luma(amb); vec3 tint = mix(vec3(1.0, 0.94, 0.87), amb / max(level, 1e-3), 0.35);
	vec3 kc = tint * (0.40 + 0.35 * level) * mix(0.80, 1.0, sh); float kd = dot(G, key); float kt = sqrt(max(1.0 - dot(T, key) * dot(T, key), 0.0));
	col += c * kc * 0.85 * sat(kd * 0.65 + 0.35) * mix(0.45, 1.0, kt) * mix(0.45, 1.0, occ);
	col += hair_light(c, T, V, key, rough, shift, 0.0) * kc * 3.2 * sat(kd + 0.45) * occ;
	col += l1.rgb * 0.045 * occ;
	vec3 fill = vec3(0.0); vec3 glint = vec3(0.0);
	for (int i = 0; i < g_light_count; i++) {
		Energy l = energy_light(i, P);
		if (l.kind == 2.0 || l.atten <= 0.0) { continue; }
		vec3 e = l.color * min(l.atten, 2.0) * 0.22; fill += e * sat(dot(G, l.l) * 0.6 + 0.4); glint += e * hair_light(c, T, V, l.l, rough, shift, 0.6) * 0.5;
	}
	fill *= 0.95 / (0.95 + max3(fill)); glint *= 2.0 / (2.0 + max3(glint));
	return col * (1.0 - 0.38 * sat(max3(fill))) + c * fill + glint * 0.6;
}
