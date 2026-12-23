// Instanced rocks and ruins: world-space biplanar PBR from the baked sets, parallax on the dominant plane up close,
// dust on what faces the sky, damp dark feet, pale worn edges, peeling lacquer on the torii.
// MultiMesh: INSTANCE_CUSTOM = (texture layer, paint, ground height, seed), COLOR = (tint rgb, object size). UV2 = (edge wear, kind).
render_mode ambient_light_disabled, shadows_disabled, fog_disabled;
#include "res://world/arena/arena.gdshaderinc"

uniform vec3 soil_rock; uniform vec3 soil_rockdark; uniform vec3 soil_dust; uniform vec3 soil_damp;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 local_p;
varying flat vec4 inst;
varying flat vec4 tint;
varying flat float kindf;
varying float wear_v;
#ifdef LOCAL_MAP
// breakables are textured in their own space, so the stone stays with the piece that carries it
varying vec3 nlocal; varying flat vec3 rx; varying flat vec3 ry; varying flat vec3 rz;
#endif

void vertex() {
	mat3 m = mat3(MODEL_MATRIX);
	vec3 s2 = vec3(dot(m[0], m[0]), dot(m[1], m[1]), dot(m[2], m[2]));
	local_p = VERTEX * sqrt(s2);
#ifdef LOCAL_MAP
	nlocal = NORMAL / sqrt(s2);
	rx = m[0] / sqrt(s2.x); ry = m[1] / sqrt(s2.y); rz = m[2] / sqrt(s2.z);
#endif
	NORMAL /= s2;          // inverse transpose for rotation * non-uniform scale
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = m * NORMAL;
	inst = INSTANCE_CUSTOM; tint = COLOR; wear_v = UV2.x; kindf = UV2.y;
}

struct Pl { vec2 uv; vec3 T; vec3 B; vec2 dx; vec2 dy; };
Pl plane_for(int axis, vec3 p, vec3 dp, vec3 dq, vec3 n) {
	// uv.y runs down the world for the two walls, so rock strata stay level
	if (axis == 0) { float s = n.x > 0.0 ? -1.0 : 1.0; return Pl(vec2(p.z * s, -p.y), vec3(0.0, 0.0, s), vec3(0.0, -1.0, 0.0), vec2(dp.z * s, -dp.y), vec2(dq.z * s, -dq.y)); }
	if (axis == 2) { float s = n.z > 0.0 ? 1.0 : -1.0; return Pl(vec2(p.x * s, -p.y), vec3(s, 0.0, 0.0), vec3(0.0, -1.0, 0.0), vec2(dp.x * s, -dp.y), vec2(dq.x * s, -dq.y)); }
	return Pl(p.xz, vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), dp.xz, dq.xz);
}

void fragment() {
	vec3 dp = dFdx(wpos); vec3 dq = dFdy(wpos);
	vec3 toCam = CAMERA_POSITION_WORLD - wpos; float dist = length(toCam); vec3 V = toCam / dist;
	vec3 Ng = normalize(wnrm);
	int kind = int(kindf + 0.5);
	float dmg = clamp(fract(inst.x) / 0.45, 0.0, 2.0);
	float burn = step(1.5, inst.y); float paint_k = inst.y - 2.0 * burn;
	if (kind == 2 && dot(Ng, V) < 0.0) { Ng = -Ng; }
	float y = wpos.y - inst.z;               // height above the ground under this object

	vec3 base; vec3 N = Ng; float rough = 0.9; float ao = 1.0; float shadow = 0.0; vec3 em = vec3(0.0);
	if (kind != 0 && kind != 4) {
		base = vec3(0.62, 0.55, 0.44);
		if (kind == 1) {   // straw rope: fibres along the twist
			float f = gnoise3(local_p * vec3(34.0, 90.0, 34.0));
			base = mix(vec3(0.16, 0.10, 0.048), vec3(0.42, 0.30, 0.15), sat(0.5 + f * 0.9 + gnoise3(local_p * 7.0) * 0.4));
			ao = 0.7 + 0.3 * sat(Ng.y + 0.6);
		} else if (kind == 3) {
			base = vec3(0.02);
			float flick = 0.85 + (0.15 + dmg * 0.3) * sin(g_time.x * 11.0 + inst.w * 30.0) * sin(g_time.x * 7.3 + inst.w * 9.0);
			em = vec3(5.5, 2.1, 0.45) * flick * (0.6 + 0.6 * gnoise3(local_p * 14.0 + vec3(0.0, -g_time.x * 2.0, 0.0)));
		} else { base = vec3(0.66, 0.60, 0.50) * (0.85 + 0.3 * gnoise3(local_p * 23.0)); }
	} else {
		int layer = int(inst.x);
		float tile = layer == 2 ? 3.0 : 2.0;
		float depth = layer == 2 ? 0.075 : 0.028;
#ifdef LOCAL_MAP
		mat3 R = mat3(rx, ry, rz);
		vec3 p = local_p + vec3(inst.w * 7.0, inst.w * 3.0, inst.w * 11.0);
		vec3 mn = normalize(nlocal);
		vec3 mV = V * R;
		vec3 mL = g_sun_dir.xyz * R;
		vec3 mdp = dFdx(local_p); vec3 mdq = dFdy(local_p);
#else
		vec3 p = wpos + vec3(inst.w * 7.0, 0.0, inst.w * 11.0);
		vec3 mn = Ng;
		vec3 mV = V;
		vec3 mL = g_sun_dir.xyz;
		vec3 mdp = dp; vec3 mdq = dq;
#endif

		// the two planes that face the normal best
		vec3 w = pow(abs(mn), vec3(5.0));
		w = w / (w.x + w.y + w.z);
		int a0 = 0; int a1 = 1; int a2 = 2;
		if (w.y > w.x) { a0 = 1; a1 = 0; }
		if (w.z > w[a0]) { a2 = a1; a1 = a0; a0 = 2; } else if (w.z > w[a1]) { a2 = a1; a1 = 2; }
		// fading the second plane out against the third hides the switch
		float w0 = w[a0]; float w1 = max(w[a1] - w[a2], 0.0);
		float blend1 = w1 / (w0 + w1);

		Pl pl = plane_for(a0, p, mdp, mdq, mn);
		vec2 uv = pl.uv / tile; vec2 gx = pl.dx / tile; vec2 gy = pl.dy / tile;
		float t = 0.0;
#ifdef POM
		float fade = 1.0 - smoothstep(9.0, 17.0, dist);
		if (fade > 0.01 && blend1 < 0.25) {
			float Nz = max(dot(mV, mn), 0.25);
			vec2 dir = -vec2(dot(mV, pl.T), dot(mV, pl.B)) / Nz * depth * fade / tile;
			float lx = length(gx); float ly = length(gy);
			float lod = max(log2(max(min(lx, ly), max(lx, ly) / 8.0) * 2048.0), 0.0);
			int n = int(mix(14.0, 6.0, Nz));
			float prevD = 1.0 - textureLod(set_a, vec3(uv, float(layer)), lod).r;
			if (prevD > 0.004) {
				prevD = -prevD; float prevT = 0.0;
				for (int k = 1; k <= n; k++) {
					t = float(k) / float(n);
					float d = t - (1.0 - textureLod(set_a, vec3(uv + dir * t, float(layer)), lod).r);
					if (d >= 0.0) { t = mix(prevT, t, sat(-prevD / max(d - prevD, 1e-4))); break; }
					prevT = t; prevD = d;
				}
				uv += dir * t;
				vec3 L = mL;
				float lz = dot(L, mn);
				if (lz > 0.05 && t > 0.05) {
					vec2 toSun = vec2(dot(L, pl.T), dot(L, pl.B)) / max(lz, 0.3) * depth * fade / tile;
					float occ = 0.0;
					for (int k = 1; k <= 4; k++) { float s = float(k) / 4.0; occ = max(occ, (t * (1.0 - s) - (1.0 - textureLod(set_a, vec3(uv + toSun * (t * s), float(layer)), lod).r)) * (1.0 - s * 0.6)); }
					shadow = sat(occ * 6.0) * fade;
				}
			}
		}
#endif
		vec4 tex = textureGrad(set_a, vec3(uv, float(layer)), gx, gy);
		vec4 tb = textureGrad(set_b, vec3(uv, float(layer)), gx, gy);
		vec2 s0 = (tb.rg - 0.5) * 4.0;
		float crack = tb.b; float svar = tb.a;
		vec3 bump = pl.T * s0.x + pl.B * s0.y;
		if (blend1 > 0.02) {
			Pl q = plane_for(a1, p, mdp, mdq, mn);
			vec4 ua = textureGrad(set_a, vec3(q.uv / tile, float(layer)), q.dx / tile, q.dy / tile);
			vec4 ub = textureGrad(set_b, vec3(q.uv / tile, float(layer)), q.dx / tile, q.dy / tile);
			vec2 s1 = (ub.rg - 0.5) * 4.0;
			tex = mix(tex, ua, blend1); crack = mix(crack, ub.b, blend1); svar = mix(svar, ub.a, blend1);
			bump = mix(bump, q.T * s1.x + q.B * s1.y, blend1);
		}
		N = normalize(mn + bump - mn * dot(bump, mn));
#ifdef LOCAL_MAP
		N = normalize(R * N);
#endif

		// large-scale value and hue variation so no two stones match
		float big = gnoise3(p * 0.55 + inst.w * 13.0);
		float mid = gnoise3(p * 2.1);
		base = layer == 3 ? mix(soil_rockdark * 1.25, vec3(0.30, 0.255, 0.215), tex.g) : mix(soil_rockdark * 0.9, soil_rock * 1.1, tex.g);
		base *= (1.0 + big * 0.55 + mid * 0.22) * tint.rgb;
		base = mix(base, base * vec3(1.14, 0.90, 0.76), sat(gnoise3(p * 0.9 + 31.0) * 1.6));      // iron staining
		base = mix(base, soil_rockdark * 0.55, crack * 0.7);
		rough = tex.b;

		if (paint_k > 0.0) {
			// faded vermilion lacquer: flakes away in patches, along cracks and on every worn edge
			float flake = gnoise3(p * 1.35) * 0.85 + gnoise3(p * 5.3) * 0.35 + gnoise3(p * 17.0) * 0.16 + (0.5 - tex.r) * 0.5 + wear_v * 0.7;
			float paint = (1.0 - smoothstep(0.02, 0.16, flake)) * paint_k * (1.0 - crack);
			base = mix(base, vec3(0.215, 0.032, 0.018) * (0.75 + tex.g * 0.6), paint);
			rough = mix(rough, 0.5, paint);
		}

		// worn edges catch light
		float wear = sat(wear_v * (0.75 + mid * 1.2));
		base = mix(base, base * 2.1 + vec3(0.05, 0.036, 0.026), wear * 0.65);
		// the raised grain of the stone is polished pale, the hollows stay dark
		base *= mix(0.82, 1.22, smoothstep(0.34, 0.74, tex.r));
		rough -= wear * 0.14;

		// dust settles on anything facing up, deeper in the hollows of the stone
		float up = smoothstep(0.48, 0.86, N.y * 0.75 + Ng.y * 0.25 + gnoise3(p * 3.3) * 0.22 + (0.55 - tex.r) * 0.28);
		base = mix(base, soil_dust * (0.62 + mid * 0.2), up * 0.82);
		rough = mix(rough, 0.95, up);

		// damp, dark foot and a skirt of blown soil
		float reach = clamp(tint.w * 0.4, 0.03, 0.42);
		float foot = 1.0 - smoothstep(0.0, reach * (1.0 + gnoise3(p * 2.7) * 0.6), y);
		base = mix(base, soil_damp * 1.25, foot * 0.8);
		ao = mix(tex.a, 1.0, up * 0.4) * mix(1.0, 0.45, 1.0 - smoothstep(-0.02, reach * 1.3, y));
		ao *= 0.82 + 0.18 * sat(Ng.y + 0.8);
		rough = aa_rough(rough, svar);
		if (kind == 4) {   // a fresh break: pale, sharp grain, no dust or lacquer on it
			vec3 q = local_p * 11.0;
			base = mix(soil_rock * 0.75, vec3(0.34, 0.27, 0.21), sat(0.5 + gnoise3(q) * 0.9 + gnoise3(q * 2.9) * 0.4));
			rough = 0.92; ao = 0.85;
		}
		if (dmg > 0.0) {   // cracks run through struck stone before it gives way
			float n = gnoise3(local_p * 2.1 + inst.w * 9.0) + 0.35 * gnoise3(local_p * 6.3);
			float line = (1.0 - smoothstep(0.003, 0.016, abs(n))) * sat(dmg);
			base *= 1.0 - line * 0.6; ao *= 1.0 - line * 0.4;
		}
		if (burn > 0.0) {   // charred, with embers that breathe
			float ch = sat(0.6 + gnoise3(local_p * 1.7) * 1.4);
			base = mix(base, vec3(0.012, 0.009, 0.008), ch * 0.85);
			float e = smoothstep(0.30, 0.62, gnoise3(local_p * 9.0 + vec3(0.0, -g_time.x * 0.15, 0.0))) * ch;
			em += vec3(2.6, 0.55, 0.06) * e * (0.7 + 0.3 * sin(g_time.x * 5.0 + local_p.x * 9.0));
		}
	}

	float h = haze_amount(wpos, CAMERA_POSITION_WORLD);
	rough = mix(clamp(rough, 0.03, 1.0), 1.0, h);
	NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz;
	ROUGHNESS = rough;
	ALBEDO = vec3(0.0);
	EMISSION = lit_world(base * (1.0 - h), rough, 0.0, ao, shadow, N, V, FRAGCOORD.xy) + em * (1.0 - h) + haze_color(wpos, CAMERA_POSITION_WORLD) * h;
}
void light() { }
