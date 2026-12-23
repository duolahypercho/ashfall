// Shared by every GI shader: per-frame parameters, probe addressing and the accurate 8-probe lookup.
// The includer declares giProbes (storage, xyz relocation offset, w 1 = active), giIrr and giDep.
#include <gi_grid>

#include "params.wgsl"

fn giProbeCoord(i : u32) -> vec3i {
  let n = vec3u(GI_N);
  return vec3i(vec3u(i % n.x, (i / n.x) % n.y, i / (n.x * n.y)));
}
fn giProbeIndex(c : vec3i) -> u32 { return u32(c.x + c.y * GI_N.x + c.z * GI_N.x * GI_N.y); }
fn giAtlasCorner(c : vec3i) -> vec2f { return vec2f(f32(c.x + c.y * GI_N.x), f32(c.z)); }

// Direction of an atlas texel, border texels included: a border texel repeats the interior texel it wraps onto.
fn giTexelDir(t : vec2u, size : i32) -> vec3f {
  let n = size - 2;
  var c = vec2i(t) - 1;
  let outX = c.x < 0 || c.x >= n; let outY = c.y < 0 || c.y >= n;
  if (outX && outY) { c = select(vec2i(0), vec2i(n - 1), c < vec2i(0)); }
  else if (outX) { c = vec2i(clamp(c.x, 0, n - 1), n - 1 - c.y); }
  else if (outY) { c = vec2i(n - 1 - c.x, clamp(c.y, 0, n - 1)); }
  return octDecode((vec2f(c) + 0.5) / f32(n) * 2.0 - 1.0);
}
fn giIrrUV(c : vec3i, d : vec3f) -> vec2f { return (giAtlasCorner(c) * 8.0 + 1.0 + (octEncode(d) * 0.5 + 0.5) * 6.0) / GI_IRR_SIZE; }
fn giDepUV(c : vec3i, d : vec3f) -> vec2f { return (giAtlasCorner(c) * 16.0 + 1.0 + (octEncode(d) * 0.5 + 0.5) * 14.0) / GI_DEP_SIZE; }
