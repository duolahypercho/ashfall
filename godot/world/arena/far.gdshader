// The caldera rim in three layers plus the vent cone. Self-shaded and not lit by the light pass: at these distances the
// atmosphere matters more than the BRDF, and it keeps the ridges exactly consistent with the sky behind them.
shader_type spatial;
render_mode ambient_light_disabled, shadows_disabled, fog_disabled, cull_disabled;
#include "res://core/shading/surface.gdshaderinc"

uniform vec3 soil_rock; uniform vec3 soil_rockdark;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() { wpos = VERTEX; wnrm = NORMAL; }

// Vertical erosion ribs: ridged noise stretched down the face, so it reads as buttresses and gullies instead of blobs.
float ribs(vec3 q) {
	float a = 1.0 - abs(gnoise3(q * vec3(1.0, 0.22, 1.0)));
	float b = 1.0 - abs(gnoise3(q * vec3(2.7, 1.5, 2.7) + 5.3));
	return a * a * 0.7 + b * b * 0.3;
}

void fragment() {
	float layer = UV.y;
	float scale = layer < 0.5 ? 0.16 : (layer < 1.5 ? 0.085 : 0.042);
	vec3 q = wpos * scale;
	// broken rock: blocky detail that interrupts the ribs, or they read as folded cloth
	float crag = gnoise3(q * vec3(4.6, 6.5, 4.6));
	float crag2 = gnoise3(q * vec3(4.6, 6.5, 4.6) + vec3(19.1, 3.7, 7.9));
	vec3 G = normalize(wnrm);
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	// crags: the mesh facets themselves carry part of the shading, which keeps the edges hard
	vec3 F = normalize(cross(dFdx(wpos), dFdy(wpos)));
	if (dot(F, V) < 0.0) { F = -F; }
	if (dot(G, V) < 0.0) { G = -G; }

	float n0 = fbm3(q, 3);
	float warp = n0 * 1.3;
	float r0 = ribs(q * 1.6 + vec3(warp, 0.0, -warp));
	vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), G) + vec3(1e-4, 0.0, 0.0));
	float e = 0.09;
	float dr = (ribs(q * 1.6 + vec3(warp, 0.0, -warp) + T * e) - r0) / e;
	// strata: hard ledges that catch the sun over a dark undercut
	float sy = q.y * 2.6 + n0 * 1.4;
	float f = fract(sy);
	float ledge = smoothstep(0.70, 0.86, f) * (1.0 - smoothstep(0.92, 1.0, f));
	float under = smoothstep(0.45, 0.66, f) * (1.0 - smoothstep(0.66, 0.72, f));
	vec3 N = normalize(mix(G, F, 0.55) - T * (dr * 0.28 + crag2 * 0.5) + vec3(0.0, ledge * 0.8 - under * 0.5 + crag * 0.55, 0.0));

	vec3 L = g_sun_dir.xyz;
	float band = gnoise3(vec3(q.x * 0.25, floor(sy) * 0.73, q.z * 0.25));
	vec3 albedo = mix(soil_rockdark * 0.5, soil_rock * 0.66, sat(0.45 + band * 1.1 + n0 * 0.35));
	albedo *= mix(0.66, 1.06, smoothstep(0.25, 0.75, r0)) * (1.0 - under * 0.55) * (1.0 + ledge * 0.45) * (1.0 + crag * 0.45);
	// ash and scree lie on whatever is flat enough
	albedo = mix(albedo, soil_rock * 0.8, smoothstep(0.62, 0.88, N.y) * 0.6);
	// the sun sits behind the rim, so the faces toward the arena are mostly in shade and only turned flanks light up
	float ndl = sat(dot(N, L) * 1.4 - 0.1);
	vec3 sun = g_sun_color.rgb * INV_PI * ndl * sat(0.75 + n0) * 0.85;
	vec3 amb = g_sky_ambient.rgb * (0.34 + 0.26 * N.y) * mix(0.6, 1.0, r0);
	vec3 col = albedo * (sun + amb);
	// rim light where a ridge turns toward the low sun
	float rim = pow(1.0 - sat(dot(N, V)), 3.0) * sat(dot(-V, L) + 0.15) * smoothstep(0.6, 1.0, UV.x);
	col += vec3(0.55, 0.24, 0.10) * rim;

	// atmosphere: each layer sits deeper and cooler, and dust pools in the valleys between them
	float dist = distance(wpos, CAMERA_POSITION_WORLD);
	float h = (1.0 - exp(-dist / 620.0)) * mix(1.0, 0.62, smoothstep(0.0, 1.0, UV.x));
	float peak = layer < 0.5 ? 9.0 : (layer < 1.5 ? 26.0 : 62.0);
	float mist = exp(-max(wpos.y, 0.0) / (peak * 0.34)) * (layer < 0.5 ? 0.22 : 0.42);
	vec3 d = -V;
	vec3 sky = sky_at(normalize(vec3(d.x, 0.05, d.z)), 3.0);
	float toward = pow(sat(dot(normalize(d.xz), normalize(L.xz))), 3.0);
	vec3 haze = mix(sky * vec3(0.46, 0.50, 0.66), sky * 0.66, toward);      // violet away from the sun, amber into it
	col = mix(col, haze, sat(h));
	col = mix(col, haze * 1.12, mist);

	NORMAL = (VIEW_MATRIX * vec4(N, 0.0)).xyz;
	ROUGHNESS = 1.0;
	ALBEDO = vec3(0.0);
	EMISSION = col;
}
void light() { }
