// Draws casters into their physical pages. Depth only; a triangle is cut at the page border by clip distances.
#include <frame>
#include <common>
#include <terrain>
#include <vsm_shared>

struct Caster { r0 : vec4f, r1 : vec4f, r2 : vec4f, sphere : vec4f, base : u32, cap : u32, count : u32, flags : u32, radius : f32, argsAt : u32, p0 : u32, p1 : u32 };

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read> pageList : array<PageRec>;
@group(1) @binding(2) var<storage, read> visible : array<vec2u>;
@group(2) @binding(0) var<uniform> C : Caster;
@group(2) @binding(1) var<storage, read> positions : array<vec4f>;
@group(2) @binding(2) var<storage, read> instances : array<vec4f>;

override DYN : bool = false;

struct VOut {
  @builtin(position) pos : vec4f,
  //CLIP @builtin(clip_distances) clip : array<f32, 4>,
  //DISCARD @location(0) local : vec2f,
};

fn atlasClip(rec : PageRec, local : vec2f, depth : f32) -> vec4f {
  let cols = select(64u, 32u, DYN);
  let dim = select(vec2f(64.0, 32.0), vec2f(32.0, 24.0), DYN);
  let uv = (vec2f(f32(rec.phys % cols), f32(rec.phys / cols)) + local) / dim;
  return vec4f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, depth, 1.0);
}

fn project(rec : PageRec, w : vec3f) -> VOut {
  let ps = vsmPageSize(rec.level);
  let local = vec2f(dot(U.right.xyz, w), dot(U.up.xyz, w)) / ps - vec2f(f32(rec.x), f32(rec.y));
  var o : VOut;
  o.pos = atlasClip(rec, local, clamp((U.right.w - dot(U.sun.xyz, w)) / U.up.w, 0.0, 1.0));
  //CLIP o.clip = array<f32, 4>(local.x, 1.0 - local.x, local.y, 1.0 - local.y);
  //DISCARD o.local = local;
  return o;
}

// wipe a physical page before it is redrawn
@vertex fn vsReset(@builtin(vertex_index) v : u32, @builtin(instance_index) ii : u32) -> @builtin(position) vec4f {
  var q = array<vec2f, 6>(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1));
  let rec = pageList[ii];
  if (rec.level >= VSM_LEVELS) { return vec4f(0.0, 0.0, -1.0, 1.0); }
  return atlasClip(rec, q[v], 1.0);
}

@vertex fn vsMesh(@builtin(vertex_index) v : u32, @builtin(instance_index) ii : u32) -> VOut {
  if (ii >= C.cap) { var o : VOut; o.pos = vec4f(0.0, 0.0, -1.0, 1.0); return o; }
  let e = visible[C.base + ii];
  let p = vec4f(positions[v].xyz, 1.0);
  var r0 = C.r0; var r1 = C.r1; var r2 = C.r2;
  if ((C.flags & 1u) != 0u) { r0 = instances[e.x * 3u]; r1 = instances[e.x * 3u + 1u]; r2 = instances[e.x * 3u + 2u]; }
  return project(pageList[e.y], vec3f(dot(r0, p), dot(r1, p), dot(r2, p)));
}

// The heightfield casts too (crater rims, mounds). One grid per page, stretched along the sun's azimuth to cover
// exactly the strip of ground that lands in the page.
@vertex fn vsTerrain(@builtin(vertex_index) v : u32, @builtin(instance_index) ii : u32) -> VOut {
  let rec = pageList[ii];
  if (rec.level >= VSM_LEVELS) { var o : VOut; o.pos = vec4f(0.0, 0.0, -1.0, 1.0); return o; }
  let g = vec2f(f32(v % 25u) / 24.0, f32(v / 25u) / 64.0);
  let ps = vsmPageSize(rec.level);
  let sinE = max(U.sun.y, 0.08); let cosE = sqrt(1.0 - U.sun.y * U.sun.y);
  let b0 = (rec.hmin * cosE - f32(rec.y + 1) * ps) / sinE;
  let b1 = (rec.hmax * cosE - f32(rec.y) * ps) / sinE;
  let a = (f32(rec.x) + mix(-0.02, 1.02, g.x)) * ps;
  let xz = U.right.xz * a + normalize(U.sun.xz + vec2f(1e-6, 0.0)) * mix(b0, b1, g.y);
  let uv = fieldUV(xz);
  var h = 0.0;
  if (all(uv > vec2f(0.0)) && all(uv < vec2f(1.0))) { h = fieldAt(xz).r; } else { h = baseHeight(xz) - 0.08; }
  // Sunk below the deepest parallax relief (receivers are moved down by it) and the drawn mesh's tessellation error:
  // only real rims and mounds should cast, and their shadows do not care about 6 cm.
  return project(rec, vec3f(xz.x, h - 0.062 - vsmTexel(rec.level) * 0.5, xz.y));
}

//DISCARD @fragment fn fs(i : VOut) { if (any(i.local < vec2f(0.0)) || any(i.local > vec2f(1.0))) { discard; } }
