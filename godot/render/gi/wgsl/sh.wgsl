// Squeezes the atlas into three 3D textures (L1 per colour channel) so giProbe() is three filtered fetches.
#include <frame>
#include <common>
@group(1) @binding(0) var<storage, read> giProbes : array<vec4f>;
@group(1) @binding(1) var giIrr : texture_2d<f32>;
@group(1) @binding(2) var giDep : texture_2d<f32>;
@group(1) @binding(3) var outR : texture_storage_3d<rgba16float, write>;
@group(1) @binding(4) var outG : texture_storage_3d<rgba16float, write>;
@group(1) @binding(5) var outB : texture_storage_3d<rgba16float, write>;
#include "probes.wgsl"

fn irr(c : vec3i, d : vec3f) -> vec3f { return textureSampleLevel(giIrr, sLinear, giIrrUV(c, d), 0.0).rgb; }

struct L1 { a : vec3f, x : vec3f, y : vec3f, z : vec3f };
fn probeL1(c : vec3i) -> L1 {
  let px = irr(c, vec3f(1, 0, 0)); let nx = irr(c, vec3f(-1, 0, 0));
  let py = irr(c, vec3f(0, 1, 0)); let ny = irr(c, vec3f(0, -1, 0));
  let pz = irr(c, vec3f(0, 0, 1)); let nz = irr(c, vec3f(0, 0, -1));
  return L1((px + nx + py + ny + pz + nz) / 6.0, (px - nx) * 0.5, (py - ny) * 0.5, (pz - nz) * 0.5);
}

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= GI_COUNT) { return; }
  let c = giProbeCoord(id.x);
  var s = L1(vec3f(0.0), vec3f(0.0), vec3f(0.0), vec3f(0.0));
  if (giProbes[id.x].w > 0.5) {
    s = probeL1(c);
  } else {
    // a probe inside rock borrows from its neighbours so that interpolation never darkens
    var n = 0.0;
    for (var k = 0; k < 6; k++) {
      var o = vec3i(0); o[k >> 1] = select(1, -1, (k & 1) == 1);
      let q = c + o;
      if (any(q < vec3i(0)) || any(q >= GI_N) || giProbes[giProbeIndex(q)].w < 0.5) { continue; }
      let t = probeL1(q);
      s.a += t.a; s.x += t.x; s.y += t.y; s.z += t.z; n += 1.0;
    }
    let inv = 1.0 / max(n, 1.0);
    s = L1(s.a * inv, s.x * inv, s.y * inv, s.z * inv);
  }
  textureStore(outR, c, vec4f(s.a.r, s.x.r, s.y.r, s.z.r));
  textureStore(outG, c, vec4f(s.a.g, s.x.g, s.y.g, s.z.g));
  textureStore(outB, c, vec4f(s.a.b, s.x.b, s.y.b, s.z.b));
}
