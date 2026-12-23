// Draws casters into their physical pages. Depth only; a triangle is cut at the page border by clip distances.
// GLSL, unlike the other passes: naga writes clip_distances as a whole array, which the Metal compiler refuses.
// Built once per variant: VS_RESET, VS_TERRAIN, VS_MESH or VS_SKIN, and DYN 0/1 (the atlas). NDC y points down here (no WGSL flip).

#define LEVELS 6u

struct PageRec { uint level; int x; int y; uint phys; float hmin; float hmax; float pad0; float pad1; };
layout(set = 1, binding = 0, std140) uniform VsmU { vec4 right; vec4 up; vec4 sun; vec4 cam; vec4 camPos; vec4 field; } U;
layout(set = 1, binding = 1, std430) readonly buffer Pages { PageRec pageList[]; };

#if defined(VS_MESH) || defined(VS_SKIN)
// x: instance | push away from the sun in mm << 16, y: page
layout(set = 1, binding = 2, std430) readonly buffer Visible { uvec2 visible[]; };
#endif
#ifdef VS_MESH
layout(location = 0) in vec3 pos;
layout(set = 2, binding = 0, std430) readonly buffer Rows { vec4 rows[]; };
#endif
#ifdef VS_SKIN
layout(set = 2, binding = 0, std140) uniform Caster { uint verts; uint bone; uint slot; uint indices; } C;
layout(set = 2, binding = 1, std430) readonly buffer Posed { vec4 posed[]; };
layout(set = 2, binding = 2, std430) readonly buffer IndexData { uint ix[]; };
layout(set = 2, binding = 3, std430) readonly buffer Batches { uvec2 runs[]; };
#endif
#ifdef VS_TERRAIN
layout(set = 1, binding = 3) uniform texture2D heightTex;
layout(set = 1, binding = 4) uniform sampler sLinear;
#endif

out gl_PerVertex { vec4 gl_Position; float gl_ClipDistance[4]; };

float pageSize(uint level) { return 0.25 * float(1u << level); }

vec4 atlasClip(PageRec rec, vec2 local, float depth) {
	uint cols = DYN == 1 ? 32u : 64u;
	vec2 dim = DYN == 1 ? vec2(32.0, 24.0) : vec2(64.0, 32.0);
	vec2 uv = (vec2(float(rec.phys % cols), float(rec.phys / cols)) + local) / dim;
	return vec4(uv.x * 2.0 - 1.0, uv.y * 2.0 - 1.0, depth, 1.0);
}

void clipTo(vec2 local) {
	gl_ClipDistance[0] = local.x; gl_ClipDistance[1] = 1.0 - local.x; gl_ClipDistance[2] = local.y; gl_ClipDistance[3] = 1.0 - local.y;
}

void project(PageRec rec, vec3 w) {
	vec2 local = vec2(dot(U.right.xyz, w), dot(U.up.xyz, w)) / pageSize(rec.level) - vec2(float(rec.x), float(rec.y));
	gl_Position = atlasClip(rec, local, clamp((U.right.w - dot(U.sun.xyz, w)) / U.up.w, 0.0, 1.0));
	clipTo(local);
}

void nothing() { gl_Position = vec4(0.0, 0.0, -1.0, 1.0); clipTo(vec2(-1.0)); }

#ifdef VS_RESET
// wipe a physical page before it is redrawn
void main() {
	const vec2 q[6] = vec2[](vec2(0, 0), vec2(1, 0), vec2(0, 1), vec2(0, 1), vec2(1, 0), vec2(1, 1));
	PageRec rec = pageList[gl_InstanceIndex];
	if (rec.level >= LEVELS) { nothing(); return; }
	vec2 local = q[gl_VertexIndex];
	gl_Position = atlasClip(rec, local, 1.0);
	clipTo(vec2(0.5));
}
#endif

#ifdef VS_TERRAIN
// same as core/terrain.gd
float ramp(float a, float b, float x) { float t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
float baseHeight(vec2 p) {
	float x = p.x, z = p.y;
	float lane = 0.016 * sin(x * 0.9 + 1.3) * sin(z * 1.1 + 0.4) + 0.009 * sin(x * 2.3 + z * 1.7);
	float mounds = 0.42 + 0.30 * sin(x * 0.37 + 0.7) + 0.17 * sin(x * 0.83 + z * 0.41 + 2.1) + 0.10 * sin(z * 0.9 + x * 0.21);
	return lane + ramp(-5.5, -15.0, z) * mounds - 0.25 * ramp(8.0, 20.0, z);
}
// The heightfield casts too (crater rims, mounds). One grid per page, stretched along the sun's azimuth to cover
// exactly the strip of ground that lands in the page.
void main() {
	PageRec rec = pageList[gl_InstanceIndex];
	if (rec.level >= LEVELS) { nothing(); return; }
	int v = gl_VertexIndex;
	vec2 g = vec2(float(v % 25) / 24.0, float(v / 25) / 64.0);
	float ps = pageSize(rec.level);
	float sinE = max(U.sun.y, 0.08), cosE = sqrt(1.0 - U.sun.y * U.sun.y);
	float b0 = (rec.hmin * cosE - float(rec.y + 1) * ps) / sinE;
	float b1 = (rec.hmax * cosE - float(rec.y) * ps) / sinE;
	float a = (float(rec.x) + mix(-0.02, 1.02, g.x)) * ps;
	vec2 xz = U.right.xz * a + normalize(U.sun.xz + vec2(1e-6, 0.0)) * mix(b0, b1, g.y);
	vec2 uv = (xz - U.field.xy) / U.field.z;
	float h = all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0))) ? textureLod(sampler2D(heightTex, sLinear), uv, 0.0).r : baseHeight(xz) - 0.08;
	// Sunk below the deepest parallax relief (receivers are moved down by it) and the drawn mesh's tessellation error:
	// only real rims and mounds should cast, and their shadows do not care about 6 cm.
	project(rec, vec3(xz.x, h - 0.062 - 0.001953125 * float(1u << rec.level) * 0.5, xz.y));
}
#endif

#ifdef VS_MESH
void main() {
	uvec2 e = visible[gl_InstanceIndex];      // the draw's first instance is its place in the list
	uint i = (e.x & 0xffffu) * 3u;
	vec4 p = vec4(pos, 1.0);
	vec3 w = vec3(dot(rows[i], p), dot(rows[i + 1u], p), dot(rows[i + 2u], p));
	project(pageList[e.y], w - U.sun.xyz * (float(e.x >> 16) * 0.001));
}
#endif

#ifdef VS_SKIN
// skin.wgsl already posed and projected each vertex while measuring its bounds.
void main() {
	uint instance = uint(gl_InstanceIndex);
	uvec2 run;
	if ((instance & 0x1000000u) == 0u) {
		run = runs[instance];
	} else {
		run = uvec2(0u, visible[instance & 0xffffffu].y);
	}
	uint i = run.x + uint(gl_VertexIndex);
	if (i >= C.indices) { nothing(); return; }
	vec3 pos = posed[ix[i]].xyz;
	PageRec rec = pageList[run.y];
	vec2 local = pos.xy / pageSize(rec.level) - vec2(float(rec.x), float(rec.y));
	gl_Position = atlasClip(rec, local, pos.z);
	clipTo(local);
}
#endif
