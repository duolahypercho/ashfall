// Smoke rising from the vent: a camera-facing sheet drawn over sky and far ridges.
#include <frame>
#include <common>
#include <sky>

@group(1) @binding(0) var skyTex : texture_2d<f32>;

struct SOut { @builtin(position) pos : vec4f, @location(0) uv : vec2f, @location(1) world : vec3f };
const VENT = vec3f(62.0, 30.0, -300.0);
@vertex fn vs(@builtin(vertex_index) i : u32) -> SOut {
  let q = vec2f(f32(i & 1u), f32((i >> 1u) & 1u));
  var o : SOut;
  o.uv = q;
  o.world = VENT + vec3f((q.x - 0.3) * 95.0, q.y * 72.0 - 3.0, 0.0);
  o.pos = frame.viewProj * vec4f(o.world, 1.0);
  return o;
}
@fragment fn fs(i : SOut) -> @location(0) vec4f {
  let t = frame.time.x;
  let h = i.uv.y;
  let x = (i.uv.x - 0.3) * 95.0 - h * h * 40.0;                 // wind bends the column over
  let width = 3.5 + h * 17.0;
  let p = vec2f(x / 13.0 - h * 0.6, h * 5.4 - t * 0.11);
  let n = fbm2(p + vec2f(fbm2(p * 1.7 - vec2f(0.0, t * 0.05), 3)), 5);
  let body = 1.0 - abs(x) / width;
  var a = sat((body + (n - 0.52) * 2.6) * 1.7) * smoothstep(0.0, 0.06, h) * (1.0 - smoothstep(0.55, 1.0, h));
  if (a <= 0.003) { discard; }
  let glow = exp(-h * 16.0);
  let side = sat(0.5 + x / width * 0.7 + (n - 0.5) * 1.5);      // lit from the right, where the sun is
  var col = mix(vec3f(0.11, 0.065, 0.095), vec3f(0.62, 0.30, 0.20), side * side);
  col += vec3f(2.6, 0.7, 0.1) * glow * sat(n * 1.6 - 0.3);
  let d = normalize(i.world - frame.camPos.xyz);
  col = mix(col, skySample(skyTex, normalize(vec3f(d.x, 0.05, d.z)), 3.0) * 0.72, 0.34);
  a *= 0.88;
  return vec4f(col * a, a);
}
