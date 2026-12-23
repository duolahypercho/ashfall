// The caldera rim in three layers plus the vent cone. Self-shaded and unlit in the G-buffer: at these distances the
// atmosphere matters more than the BRDF, and it keeps the ridges exactly consistent with the sky behind them.
#include <frame>
#include <common>
#include <sky>
#include <arena>

@group(1) @binding(0) var skyTex : texture_2d<f32>;

struct VOut { @builtin(position) pos : vec4f, @location(0) world : vec3f, @location(1) n : vec3f, @location(2) info : vec2f };
@vertex fn vs(@location(0) p : vec4f, @location(1) n : vec4f) -> VOut {
  var o : VOut;
  o.world = p.xyz; o.n = n.xyz; o.info = vec2f(p.w, n.w);    // height fraction, layer
  o.pos = frame.viewProj * vec4f(p.xyz, 1.0);
  return o;
}

@fragment fn fs(i : VOut) -> GOut {
  let layer = i.info.y;
  let scale = select(select(0.035, 0.07, layer < 1.5), 0.16, layer < 0.5);
  let q = i.world * scale;
  // gullies and ledges as a normal detail the mesh is too coarse to carry
  let e = 0.16;
  let n0 = fbm3(q * vec3f(1.0, 1.9, 1.0), 4);
  // narrow vertical gullies running down the cliff faces
  let gully = 1.0 - abs(gnoise3(vec3f(q.x * 3.2, q.y * 0.55, q.z * 3.2) + n0));
  let grad = vec3f(fbm3((q + vec3f(e, 0.0, 0.0)) * vec3f(1.0, 1.9, 1.0), 4) - n0, fbm3((q + vec3f(0.0, e, 0.0)) * vec3f(1.0, 1.9, 1.0), 4) - n0, fbm3((q + vec3f(0.0, 0.0, e)) * vec3f(1.0, 1.9, 1.0), 4) - n0) / e;
  let N = normalize(normalize(i.n) - grad * 1.4);
  let L = frame.sunDir.xyz;
  let band = fbm3(vec3f(q.x * 0.3, q.y * 4.5 + n0, q.z * 0.3), 3);
  let albedo = mix(SOIL_ROCKDARK * 0.55, SOIL_ROCK * 0.62, sat(0.5 + band * 1.6 + n0 * 0.35)) * (1.0 - 0.42 * smoothstep(0.6, 0.98, gully));
  let sun = frame.sunColor.rgb * INV_PI * sat(dot(N, L) * 1.4 - 0.2) * sat(0.6 + n0 * 2.0) * 0.8;
  let amb = frame.skyAmbient.rgb * (0.30 + 0.30 * N.y) * sat(0.75 + n0);
  var col = albedo * (sun + amb);
  // rim light where a ridge turns toward the low sun
  let V = normalize(frame.camPos.xyz - i.world);
  let rim = pow(1.0 - sat(dot(N, V)), 3.0) * sat(dot(-V, L) + 0.15) * smoothstep(0.55, 1.0, i.info.x);
  col += vec3f(0.55, 0.24, 0.10) * rim;

  // atmosphere: deeper per layer, thicker in the valleys
  let dist = distance(i.world, frame.camPos.xyz);
  let h = (1.0 - exp(-dist / 640.0)) * mix(1.0, 0.55, smoothstep(0.0, 1.0, i.info.x));
  let d = -V;
  let haze = skySample(skyTex, normalize(vec3f(d.x, 0.05, d.z)), 3.0) * 0.62;
  col = mix(col, haze, sat(h));

  var o : GOut;
  o.g0 = vec4f(0.0, 0.0, 0.0, 16.0 / 255.0);
  o.g1 = vec4f(octEncode(N), 1.0, 0.0);
  o.g2 = vec4f(col, 1.0);
  o.g3 = vec4f(motionOf(i.world), 0.0, 0.0);
  return o;
}

// ---- smoke rising from the vent: a camera-facing sheet drawn over sky and far ridges ----
struct SOut { @builtin(position) pos : vec4f, @location(0) uv : vec2f, @location(1) world : vec3f };
const VENT = vec3f(62.0, 30.0, -300.0);
@vertex fn smokeVS(@builtin(vertex_index) i : u32) -> SOut {
  let q = vec2f(f32(i & 1u), f32((i >> 1u) & 1u));
  var o : SOut;
  o.uv = q;
  o.world = VENT + vec3f((q.x - 0.3) * 95.0, q.y * 72.0 - 3.0, 0.0);
  o.pos = frame.viewProj * vec4f(o.world, 1.0);
  return o;
}
@fragment fn smokeFS(i : SOut) -> @location(0) vec4f {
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
