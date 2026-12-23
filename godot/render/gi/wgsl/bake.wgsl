// Voxelises the analytic proxies into the distance + albedo volume and the emissive volume.
#include <frame>
#include <common>
#include <gi_grid>

struct Proxy {
  c : vec3f, shape : f32,          // 0 box, 1 ellipsoid, 2 cylinder, 3 capsule
  x : vec3f, hx : f32,             // unit axes with their half extents
  y : vec3f, hy : f32,
  z : vec3f, hz : f32,
  albedo : vec3f, round : f32,
  emissive : vec3f, pad : f32,
};
@group(1) @binding(0) var<storage, read> proxies : array<Proxy>;
@group(1) @binding(1) var<uniform> count : vec4u;
@group(1) @binding(2) var outAlbedo : texture_storage_3d<rgba16float, write>;
@group(1) @binding(3) var outEmissive : texture_storage_3d<rgba16float, write>;

fn proxyDist(k : Proxy, p : vec3f) -> f32 {
  let d = p - k.c;
  let q = vec3f(dot(d, k.x), dot(d, k.y), dot(d, k.z));
  // shapes thinner than a voxel would be stepped over by rays
  let h = max(vec3f(k.hx, k.hy, k.hz), vec3f(GI_VOXEL * 0.6));
  let shape = u32(k.shape);
  if (shape == 1u) {
    let k0 = length(q / h); let k1 = length(q / (h * h));
    if (k1 < 1e-5) { return -min(h.x, min(h.y, h.z)); }
    return k0 * (k0 - 1.0) / k1;
  }
  if (shape == 2u) {
    let r = (h.x + h.z) * 0.5;
    let e = vec2f(length(q.xz / h.xz) * r - r, abs(q.y) - h.y);
    return min(max(e.x, e.y), 0.0) + length(max(e, vec2f(0.0)));
  }
  if (shape == 3u) {
    let r = (h.x + h.z) * 0.5; let s = max(h.y - r, 0.0);
    return length(q - vec3f(0.0, clamp(q.y, -s, s), 0.0)) - r;
  }
  let rr = min(k.round, min(h.x, min(h.y, h.z)));
  let e = abs(q) - h + rr;
  return length(max(e, vec3f(0.0))) + min(max(e.x, max(e.y, e.z)), 0.0) - rr;
}

@compute @workgroup_size(4, 4, 4) fn main(@builtin(global_invocation_id) id : vec3u) {
  let at = id + vec3u(0u, 0u, count.y);                        // count.y: first z layer of this frame's slice
  if (any(at >= GI_VOL_DIM)) { return; }
  let p = GI_VOL_MIN + (vec3f(at) + 0.5) * GI_VOXEL;
  var best = 8.0; var albedo = vec3f(0.0); var emissive = vec3f(0.0);
  for (var i = 0u; i < count.x; i++) {
    let k = proxies[i];
    let bound = length(vec3f(k.hx, k.hy, k.hz)) + GI_VOXEL;
    if (distance(p, k.c) - bound > best) { continue; }
    let d = proxyDist(k, p);
    if (d < best) { best = d; albedo = k.albedo; emissive = k.emissive; }
  }
  textureStore(outAlbedo, at, vec4f(albedo, best));
  textureStore(outEmissive, at, vec4f(emissive, 1.0));
}
