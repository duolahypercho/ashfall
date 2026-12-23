// Skinned casters promise only a loose sphere. Their real footprint in light space, found on the GPU, is several times
// smaller: that many fewer pages to allocate and to draw the whole mesh into.
#include <frame>
#include <common>
#include <vsm_shared>

struct Work { cnt : array<atomic<u32>, 16>, req : array<atomic<u32>, 6144>, dyn : array<atomic<u32>, 6144>, lists : array<u32, 10240>, bounds : array<atomic<i32>, 768> };
struct Skin { verts : u32, bone : u32, slot : u32, pad : u32 };
const BIAS : i32 = 1048576;

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> work : Work;
@group(2) @binding(0) var<uniform> C : Skin;
@group(2) @binding(1) var<storage, read> positions : array<f32>;
@group(2) @binding(2) var<storage, read> skin : array<vec4u>;   // per vertex: 4 x u16 bone, 4 x unorm16 weight
@group(2) @binding(3) var<storage, read> bones : array<vec4f>;
// All pages of this caster see the same animated vertex in light space.
@group(2) @binding(4) var<storage, read_write> projected : array<vec4f>;

@compute @workgroup_size(64) fn reduce(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= C.verts) { return; }
  let p = vec4f(positions[i * 3u], positions[i * 3u + 1u], positions[i * 3u + 2u], 1.0);
  let s = skin[i];
  let j = vec4u(s.x & 0xffffu, s.x >> 16u, s.y & 0xffffu, s.y >> 16u);
  let w = vec4f(unpack2x16unorm(s.z), unpack2x16unorm(s.w));
  var q = vec3f(0.0); var total = 0.0;
  for (var k = 0u; k < 4u; k++) {
    if (w[k] <= 0.0) { continue; }
    let o = (C.bone + j[k]) * 3u;
    q += w[k] * vec3f(dot(bones[o], p), dot(bones[o + 1u], p), dot(bones[o + 2u], p));
    total += w[k];
  }
  q /= max(total, 1e-5);
  let xy = vec2f(dot(U.right.xyz, q), dot(U.up.xyz, q));
  let z = clamp((U.right.w - dot(U.sun.xyz, q)) / U.up.w, 0.0, 1.0);
  projected[i] = vec4f(xy, z, 1.0);
  let l = vec2i(floor(xy * 1000.0));
  let b = C.slot * 4u;
  atomicMax(&work.bounds[b], BIAS - l.x); atomicMax(&work.bounds[b + 1u], BIAS - l.y);
  atomicMax(&work.bounds[b + 2u], BIAS + l.x + 1); atomicMax(&work.bounds[b + 3u], BIAS + l.y + 1);
}
