// The fight floor: displaced by the heightfield, parallax occlusion mapped, crust breaking into fresh soil.
// Included twice: ground_pom.gdshader defines POM, ground.gdshader does not (the switch `pom` swaps the material).
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://world/arena/arena.gdshaderinc"

uniform sampler2D mark_map : filter_linear, repeat_disable, hint_default_transparent;     // r char, g frost, b glass or wet, a gold or jade dust
uniform vec4 mark_dust = vec4(0.80, 0.62, 0.20, 0.8);     // colour and metalness of that dust: gold, or jade after LINGYU (arena.gd)
uniform vec3 soil_dry; uniform vec3 soil_light; uniform vec3 soil_damp; uniform vec3 soil_dust; uniform vec3 soil_rockdark;

#ifdef HOLLOW
const float CRUST_TILE = 4.6;
#else
const float CRUST_TILE = 3.2;
#endif
// the outline of the floating slab, the same function as in hollow.gd
float slab_edge(vec2 p) {
	float n = 0.16 * sin(p.x * 0.7 + p.y * 0.3) + 0.10 * sin(p.y * 1.3 - p.x * 0.45) + 0.06 * sin(p.x * 2.1 + p.y * 1.7);
	return pow(abs(p.x) / 21.0, 4.0) + pow(abs(p.y + 1.5) / 13.0, 4.0) + n;
}
const float SOIL_TILE = 2.0;
const float DEPTH_M = 0.048;          // metres of relief the parallax march digs below the mesh
const mat2 ROT_B = mat2(vec2(-0.5048, 0.8632), vec2(-0.8632, -0.5048));

varying vec3 wpos;
varying vec3 vnrm;
varying vec4 vmacro;     // uv warp xy, plate variant noise, dust drift
varying vec3 vtone;      // height below the rest ground, two broad colour noises

float far_land(vec2 p) {              // the land climbs toward the caldera wall, only outside the simulated square
	float m = max(abs(p.x), abs(p.y));
	if (m <= 24.0) { return 0.0; }
	float k = smoothstep(24.0, 55.0, m);
	return k * ((vnoise2(p * 0.085) - 0.45) * 2.4 + (vnoise2(p * 0.23 + 7.0) - 0.5) * 0.8) + smoothstep(48.0, 125.0, length(p)) * 5.0;
}
float ground_h(vec2 p) {
	if (max(abs(p.x), abs(p.y)) < 23.97) { return field_at(p).r; }
	return base_height(p) + far_land(p);
}

// Everything that varies slower than the mesh is worked out per vertex: the fragment stage runs twice (depth prepass and colour).
void vertex() {
	vec2 p = VERTEX.xz;
	VERTEX.y = ground_h(p);
	wpos = VERTEX;
	float e = 0.047;
	vnrm = vec3(ground_h(p - vec2(e, 0.0)) - ground_h(p + vec2(e, 0.0)), 2.0 * e, ground_h(p - vec2(0.0, e)) - ground_h(p + vec2(0.0, e)));
	vmacro = vec4((vec2(vnoise2(p * 0.42), vnoise2(p * 0.42 + 17.3)) - 0.5) * 0.11,
		vnoise2(p * 0.47 + 3.1) * 0.75 + vnoise2(p * 1.9) * 0.25,
		vnoise2(p * vec2(0.33, 0.55) + 41.0) * 0.7 + vnoise2(p * 1.7 + 5.0) * 0.3);
	vtone = vec3(base_height(p) - VERTEX.y, vnoise2(p * 0.23 + 11.0), vnoise2(p * 0.83 + 29.0));
}

struct Ctx { vec2 p; vec2 warp; float mixB; float soilW; float dustFill; float lod; };
vec2 uv_a(Ctx c, vec2 o) { return (c.p + o) / CRUST_TILE + c.warp; }
vec2 uv_b(Ctx c, vec2 o) { return ROT_B * ((c.p + o) / CRUST_TILE * 1.13) + vec2(0.37, 0.61) + c.warp; }
vec2 uv_s(Ctx c, vec2 o) { return (c.p + o) / SOIL_TILE + c.warp * 1.3; }
float soil_level(float hs, float w) { return hs * 0.65 + w * 0.95 - 0.52; }

#ifdef POM
// surface height 0..1 at a horizontal offset (m) from the shaded point
float surf(Ctx c, vec2 o) {
	float h = 0.0;
	if (c.mixB < 0.999) { h = textureLod(set_a, vec3(uv_a(c, o), 0.0), c.lod).r * (1.0 - c.mixB); }
	if (c.mixB > 0.001) { h += textureLod(set_a, vec3(uv_b(c, o), 0.0), c.lod).r * c.mixB; }
	h = max(h, c.dustFill);
	if (c.soilW > 0.002) {
		float hs = textureLod(set_a, vec3(uv_s(c, o), 1.0), c.lod).r;
		h = h * (1.0 - 0.45 * sat(c.soilW * 2.2 - 0.25));
		h = max(h, min(soil_level(hs, c.soilW), 1.0));
	}
	return h;
}
#endif

void fragment() {
	vec2 p = wpos.xz;
#ifdef HOLLOW
	float edge = slab_edge(p);
	if (edge > 1.0) { discard; }
#endif
	vec2 dxp = dFdx(p); vec2 dyp = dFdy(p);
	vec3 toCam = CAMERA_POSITION_WORLD - wpos; float dist = length(toCam); vec3 V = toCam / dist;

	vec3 Ng = normalize(vnrm);
	vec4 field = vec4(0.0);
	if (max(abs(p.x), abs(p.y)) < 23.97) { field = field_at(p); }

	Ctx c;
	c.p = p;
	c.warp = vmacro.xy;
	c.mixB = smoothstep(0.45, 0.55, vmacro.z);
	c.soilW = smoothstep(0.03, 1.0, max(field.g * 0.9, field.b));
	// drifts of fine dust fill the cracks in low places and in broad wind-blown patches
	float drift = vmacro.w;
	float low = sat(vtone.x * 8.0);
	float dust = max(smoothstep(0.47, 0.70, drift), low) * (1.0 - sat(c.soilW * 4.0));
#ifdef HOLLOW
	dust = 0.0;
#endif
	c.dustFill = dust * 0.56;

	float lx = length(dxp); float ly = length(dyp);
	float footprint = max(min(lx, ly), max(lx, ly) / 8.0);
	c.lod = max(log2(footprint * 2048.0 / CRUST_TILE), 0.0);

	// ---- parallax occlusion march: linear search then secant refinement
	vec2 off = vec2(0.0); float t = 0.0;
	float shadow = 0.16;               // average relief shadow, kept where the march has faded out
	float fade = 1.0 - smoothstep(12.0, 22.0, dist);
#ifdef POM
	if (fade > 0.01) {
		float depth = DEPTH_M * fade;
		vec2 dirM = -V.xz / max(V.y, 0.16) * depth;      // metres moved sideways per unit of normalized depth
		// one step per few millimetres of sideways travel (or per pixel, farther out): fewer would cut thin crack walls into combs
		int n = int(clamp(length(dirM) / max(0.0058, footprint * 3.4), 4.0, 30.0));
		float dt = 1.0 / float(n);
		float prevT = 0.0; float prevD = 1.0 - surf(c, vec2(0.0));
		float curT = 0.0; float curD = prevD;
		if (prevD > 0.001) {
			prevD = -prevD;
			for (int k = 1; k <= n; k++) {
				curT = float(k) * dt;
				curD = curT - (1.0 - surf(c, dirM * curT));
				if (curD >= 0.0) { break; }
				prevT = curT; prevD = curD;
			}
			for (int k = 0; k < 3; k++) {
				float mid = 0.5 * (prevT + curT);
				float midD = mid - (1.0 - surf(c, dirM * mid));
				if (midD >= 0.0) { curT = mid; curD = midD; } else { prevT = mid; prevD = midD; }
			}
			t = mix(prevT, curT, sat(-prevD / max(curD - prevD, 1e-4)));
		}
		off = dirM * t;
		// self shadow: walk from the hit point toward the sun and keep the worst occlusion
		vec3 L = g_sun_dir.xyz;
		if (L.y > 0.0 && dist < 20.0) {
			vec2 toSun = L.xz / max(L.y, 0.2) * depth;
			float occ = 0.0;
			for (int k = 1; k <= 4; k++) {
				float s = (float(k) - 0.3) / 3.7;
				float rayDepth = t * (1.0 - s);
				float over = rayDepth - (1.0 - surf(c, off + toSun * (t * s)));
				occ = max(occ, over * (1.0 - s * 0.6));
			}
			shadow = mix(shadow, sat(occ * 5.5), fade);
		}
	}
#endif

	// ---- material at the displaced point
	vec2 ga = dxp / CRUST_TILE; vec2 gb = dyp / CRUST_TILE;
	vec4 a = vec4(0.0); vec2 slope = vec2(0.0); float crack = 0.0; float svar = 0.0;
	if (c.mixB < 0.999) {
		vec3 uv = vec3(uv_a(c, off), 0.0);
		vec4 ta = textureGrad(set_a, uv, ga, gb); vec4 tb = textureGrad(set_b, uv, ga, gb);
		float w = 1.0 - c.mixB;
		a = ta * w; slope = (tb.rg - 0.5) * 4.0 * w; crack = tb.b * w; svar = tb.a * w;
	}
	if (c.mixB > 0.001) {
		vec3 uv = vec3(uv_b(c, off), 0.0);
		vec2 bx = ROT_B * ga * 1.13; vec2 by = ROT_B * gb * 1.13;
		vec4 ta = textureGrad(set_a, uv, bx, by); vec4 tb = textureGrad(set_b, uv, bx, by);
		a += ta * c.mixB; slope += transpose(ROT_B) * ((tb.rg - 0.5) * 4.0) * c.mixB; crack += tb.b * c.mixB; svar += tb.a * c.mixB;
	}
	float hgt = a.r;

	// crust color: pale curled edges, warm and cool patches, dark in the cracks
	float v = a.g;
	vec3 col = mix(soil_dry * 0.64, soil_light * 0.92, smoothstep(0.16, 0.90, v));
	float m1 = vtone.y; float m2 = vtone.z; float m3 = vnoise2(p * 3.1 + 7.0);
	col *= mix(0.64, 1.12, m1) * mix(0.90, 1.10, m3);
	col = mix(col, col * vec3(1.10, 0.92, 0.80), smoothstep(0.35, 0.75, m2));
	float pebble = 1.0 - smoothstep(0.79, 0.835, a.b);
	col = mix(col, mix(soil_rockdark, soil_light * 0.9, v), pebble);
	col = mix(col, soil_damp * 0.8, crack * 0.55);
	col *= 0.80;
	float rough = a.b;
	float ao = a.a;
	float metal = 0.0;

	float dustHere = dust * sat((c.dustFill + 0.14 - hgt) * 4.0);
	col = mix(col, soil_dust * mix(0.66, 0.86, m3), dustHere * 0.85);
	slope *= 1.0 - dustHere * 0.85;
	ao = mix(ao, 1.0, dustHere * 0.8);
	crack *= 1.0 - dustHere;
	col = mix(col, soil_dust * 0.8, dust * 0.22);
	hgt = max(hgt, c.dustFill);

	float soilK = 0.0;
	if (c.soilW > 0.002) {
		vec3 uv = vec3(uv_s(c, off), 1.0); vec2 sx = dxp / SOIL_TILE; vec2 sy = dyp / SOIL_TILE;
		vec4 s = textureGrad(set_a, uv, sx, sy); vec4 sn = textureGrad(set_b, uv, sx, sy);
		float sunk = hgt * (1.0 - 0.45 * sat(c.soilW * 2.2 - 0.25));
		soilK = smoothstep(-0.05, 0.05, soil_level(s.r, c.soilW) - sunk) * smoothstep(0.0, 0.08, c.soilW);
		float damp = sat(field.b * 1.35);
		vec3 loose = mix(soil_dry * 0.30, soil_dry * 0.92, s.g);
		vec3 wet = mix(soil_damp * 0.5, soil_damp * 1.9, s.g);
		vec3 sc = mix(loose, wet, damp);
		sc = mix(sc, soil_dust * 0.85, sn.b * 0.7 * (1.0 - damp * 0.6));     // grit catches the light
		col = mix(col, sc, soilK);
		// broken plate edges around the crater lip read as separate slabs
		col *= 1.0 - 0.35 * sat(c.soilW * 2.0) * (1.0 - soilK) * sat((0.6 - hgt) * 3.0);
		slope = mix(slope, (sn.rg - 0.5) * 4.0, soilK);
		svar = mix(svar, sn.a, soilK);
		rough = mix(rough, mix(s.b, 0.72, damp * 0.6), soilK);
		ao = mix(ao, s.a, soilK);
		crack *= 1.0 - soilK;
		hgt = mix(hgt, s.r, soilK);
	}

#ifdef HOLLOW
	// black volcanic glass and basalt, lit from inside: magma in the cracks, held back under the fighters so they read
	col = mix(vec3(0.011, 0.010, 0.015), vec3(0.062, 0.052, 0.064), smoothstep(0.2, 0.85, v)) * mix(0.6, 1.3, m1);
	col = mix(col, vec3(0.05, 0.028, 0.022), smoothstep(0.45, 0.75, m2) * 0.6);
	float glass = smoothstep(0.54, 0.62, vmacro.w) * (1.0 - sat(c.soilW * 3.0));
	col = mix(col, vec3(0.006, 0.006, 0.012), glass);
	slope *= 1.0 - glass * 0.85;
	rough = mix(0.80 + (rough - 0.9) * 0.8, 0.07, glass);
	col = mix(col, vec3(0.008, 0.006, 0.008), soilK);       // dug ground is black glass grit
	metal = 0.0;
#endif
	// marks the fight leaves: char, frost, glass, dust
	vec4 mk = textureLod(mark_map, p / FIELD + 0.5, 0.0) * field_inside(p);
	if (dot(mk, mk) > 1e-5) {
		float grain = vnoise2(p * 23.0);
		float ch = sat(mk.r * 1.4 - grain * 0.25);
		col = mix(col, vec3(0.011, 0.009, 0.008), ch * 0.9); rough = mix(rough, 0.93, ch);
		float fr = sat(mk.g * 1.5 - (1.0 - crack) * 0.1 - grain * 0.3);
		col = mix(col, vec3(0.52, 0.64, 0.80) * (0.75 + 0.5 * grain), fr * 0.9); rough = mix(rough, 0.14 + grain * 0.2, fr); slope *= 1.0 - fr * 0.55;
		float gl = sat(mk.b * 1.35 - grain * 0.15);
		col *= 1.0 - gl * 0.72; rough = mix(rough, 0.05, gl); slope *= 1.0 - gl * 0.75;
		float sp = sat(mk.a * 1.6) * smoothstep(0.55, 0.75, vnoise2(p * 37.0) * 0.6 + grain * 0.4 + mk.a * 0.2);
		col = mix(col, mark_dust.rgb, sp); rough = mix(rough, 0.28, sp); metal = max(metal, sp * mark_dust.a);
	}

	// heat from the dirt sim lives in the cracks
	float heat = field.a;
	vec3 emissive = vec3(0.0);
	if (heat > 0.002) {
		// only the deepest fissures glow; the rest of the hot patch stays dark crumbs with a dull red cast
		float veins = sat(max(crack * 1.4, (0.30 - hgt) * 4.0)) * smoothstep(0.45, 0.75, vnoise2(p * 7.0) * 0.6 + vnoise2(p * 2.3) * 0.4 + heat * 0.15);
		emissive = mix(vec3(1.0, 0.17, 0.015), vec3(1.0, 0.45, 0.10), sat(heat * veins)) * (veins * veins * heat * 9.0 + heat * heat * 0.06);
	}

	slope *= mix(1.0, 0.6, sat((dist - 7.0) / 14.0));      // far lips would sparkle against the low sun
	// past the arena the crust plates give way to ash and rubble: at grazing angles their cracks would only read as stripes
#ifdef HOLLOW
	float ash = 0.0;
#else
	float ash = smoothstep(13.0, 30.0, max(abs(p.x) - 8.0, -p.y));
#endif
	slope *= 1.0 - ash * 0.8;
	col = mix(col, soil_dry * 0.42 * mix(0.7, 1.15, m1), ash * 0.7);
	// basalt scree and ash beyond the arena floor, so the middle distance is not one pale sheet
#ifdef HOLLOW
	float wild = 0.0;
#else
	float wild = smoothstep(13.0, 30.0, max(abs(p.x) - 8.0, -p.y));
#endif
	if (wild > 0.01) {
		float scree = smoothstep(0.34, 0.56, vnoise2(p * 0.11 + 63.0) * 0.65 + vnoise2(p * 0.47) * 0.35);
		// old lava flows: big dark tongues that give the middle distance value structure
		float flow = smoothstep(0.46, 0.60, vnoise2(p * vec2(0.035, 0.06) + 7.0) * 0.7 + vnoise2(p * 0.19 + 3.0) * 0.3);
		col *= 1.0 - wild * 0.24;
		col = mix(col, soil_rockdark * (0.45 + 0.7 * m3), wild * max(scree * 0.85, flow * 0.6));
		// rubble field: the clod set laid out at boulder scale
		vec3 uv = vec3(ROT_B * p / 13.0, 1.0); vec2 rx = ROT_B * dxp / 13.0; vec2 ry = ROT_B * dyp / 13.0;
		vec4 ra = textureGrad(set_a, uv, rx, ry); vec4 rb = textureGrad(set_b, uv, rx, ry);
		float k = wild * mix(0.35, 1.0, max(scree, flow));
		col *= mix(1.0, 0.6 + 0.8 * ra.g, k) * mix(1.0, 0.6 + 0.8 * smoothstep(0.25, 0.75, ra.r), k);
		slope += transpose(ROT_B) * ((rb.rg - 0.5) * 3.0) * k;
		svar += rb.a * k;
		rough = mix(rough, 0.97, wild);
		// rubble shades itself toward the low sun behind it; without this the grazing highlight turns the flats into a pale sheet
		shadow = mix(shadow, mix(0.74, 0.52, smoothstep(0.30, 0.72, ra.r)), wild);
		ao *= 1.0 - wild * 0.3;
		ao *= mix(1.0, ra.a, k * 0.8);
	}
	vec3 N = normalize(Ng + vec3(slope.x, 0.0, slope.y) * Ng.y);
#ifdef HOLLOW
	float lane = (1.0 - smoothstep(1.4, 3.2, abs(p.y))) * (1.0 - smoothstep(10.0, 14.0, abs(p.x)));
	float seam = sat(crack * 1.7 + (0.24 - hgt) * 3.5) * (1.0 - glass);
	float flow = vnoise2(p * 0.21 + 3.0) * 0.7 + vnoise2(p * 0.9 + vec2(g_time.x * 0.05, 0.0)) * 0.3;
	float hotv = smoothstep(0.40, 0.72, flow + smoothstep(0.55, 0.98, edge) * 0.35);
	float pulse = 0.8 + 0.2 * sin(g_time.x * 1.7 + flow * 25.0);
	emissive += mix(vec3(1.0, 0.13, 0.012), vec3(1.0, 0.46, 0.06), sat(seam * hotv * 1.3 - 0.3)) * seam * seam * hotv * pulse * 5.5 * (1.0 - 0.72 * lane);
	// the broken lip of the slab glows where the sea below lights it
	emissive += vec3(1.0, 0.22, 0.03) * smoothstep(0.90, 1.0, edge) * 0.55;
#endif

#ifdef HOLLOW
	float h = 0.0;
#else
	float h = haze_amount(wpos, CAMERA_POSITION_WORLD);
#endif
	rough = mix(clamp(aa_rough(rough, svar), 0.03, 1.0), 1.0, h);
	NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz;
	ROUGHNESS = rough;
	ALBEDO = vec3(0.0);
	EMISSION = lit_world(col * (1.0 - h), rough, metal, mix(1.0, ao, 0.92), shadow, N, V, FRAGCOORD.xy) + emissive * (1.0 - h) + haze_color(wpos, CAMERA_POSITION_WORLD) * h;
}
void light() { }
