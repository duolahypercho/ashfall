#include <frame>
#include <common>
#include <sky>
struct P { sigma : f32, mode : f32, a : f32, b : f32 };
@group(1) @binding(0) var<uniform> p : P;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = textureDimensions(dst);
  if (any(id.xy >= size)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / vec2f(size);
  var sum = vec3f(0.0); var wsum = 0.0;
  if (p.mode < 0.5) {
    let k = textureDimensions(src).x / size.x;
    for (var y = 0u; y < k; y++) { for (var x = 0u; x < k; x++) { sum += min(textureLoad(src, id.xy * k + vec2u(x, y), 0).rgb, vec3f(9.0)); wsum += 1.0; } }
    // a soft stand-in for the sun disc, kept low enough not to sparkle in glossy reflections
    let d = skyDir(uv);
    sum += wsum * p.a * vec3f(7.0, 4.4, 2.4) * smoothstep(0.99955, 0.99992, dot(d, frame.sunDir.xyz));
  } else {
    let d = skyDir(uv);
    let basis = basisFromNormal(d);
    for (var i = 0; i < 64; i++) {
      let r = sqrt((f32(i) + 0.5) / 64.0) * p.sigma * 2.0;
      let a = f32(i) * 2.39996323;
      let dir = normalize(basis * vec3f(sin(r) * cos(a), sin(r) * sin(a), cos(r)));
      let w = exp(-0.5 * sq(r / p.sigma));
      sum += textureSampleLevel(src, sRepeat, skyUV(dir), 0.0).rgb * w; wsum += w;
    }
  }
  textureStore(dst, id.xy, vec4f(sum / wsum, 1.0));
}
