// Accumulates the noisy gather along motion vectors, with per-tap rejection and a neighbourhood clamp against trails.
#include <frame>
#include <common>
#include <gi_params>
@group(1) @binding(0) var<uniform> gi : GIParams;
@group(1) @binding(1) var rawTex : texture_2d<f32>;
@group(1) @binding(2) var geomTex : texture_2d<f32>;
@group(1) @binding(3) var prevGeom : texture_2d<f32>;
@group(1) @binding(4) var histTex : texture_2d<f32>;
@group(1) @binding(5) var histLen : texture_2d<f32>;
@group(1) @binding(6) var gMotion : texture_2d<f32>;
@group(1) @binding(7) var outTex : texture_storage_2d<rgba16float, write>;
@group(1) @binding(8) var outLen : texture_storage_2d<r32float, write>;

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2i(textureDimensions(outTex));
  let pix = vec2i(id.xy);
  if (any(pix >= size)) { return; }
  let cur = textureLoad(rawTex, pix, 0);
  let g = textureLoad(geomTex, pix, 0);
  if (g.x <= 0.0) { textureStore(outTex, pix, cur); textureStore(outLen, pix, vec4f(0.0)); return; }

  var m1 = vec4f(0.0); var m2 = vec4f(0.0); var n = 0.0;
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let q = clamp(pix + vec2i(x, y) * 2, vec2i(0), size - 1);
    if (abs(textureLoad(geomTex, q, 0).x - g.x) > 0.1 * g.x) { continue; }
    let c = textureLoad(rawTex, q, 0);
    m1 += c; m2 += c * c; n += 1.0;
  } }
  m1 /= max(n, 1.0); m2 /= max(n, 1.0);
  let sd = sqrt(max(m2 - m1 * m1, vec4f(0.0)));

  let full = pix * 2;
  let uv = (vec2f(full) + 0.5) * frame.res.zw;
  let prevUV = uv - textureLoad(gMotion, min(full, vec2i(frame.res.xy) - 1), 0).xy;
  let world = worldFromDepth(uv, 0.5);                       // any depth: only the ray through the pixel is needed
  let ray = normalize(world - frame.camPos.xyz);
  let fwd = -frame.invView[2].xyz;
  let P = frame.camPos.xyz + ray * (g.x / max(dot(ray, fwd), 1e-3));
  let expected = (frame.prevViewProjNJ * vec4f(P, 1.0)).w;

  // history texel centres sit on full-res pixel 2i, matching this pixel's own uv convention
  let h = (prevUV * frame.res.xy - 0.5) * 0.5;
  let base = vec2i(floor(h)); let f = h - floor(h);
  var hist = vec4f(0.0); var len = 0.0; var wsum = 0.0;
  if (gi.flags.z < 0.5 && all(prevUV >= vec2f(0.0)) && all(prevUV <= vec2f(1.0))) {
    for (var k = 0; k < 4; k++) {
      let o = vec2i(k & 1, k >> 1);
      let q = base + o;
      if (any(q < vec2i(0)) || any(q >= size)) { continue; }
      let pg = textureLoad(prevGeom, q, 0);
      if (abs(pg.x - expected) > 0.03 * expected + 0.04 || dot(pg.yzw, g.yzw) < 0.75) { continue; }
      let w = select(1.0 - f.x, f.x, o.x == 1) * select(1.0 - f.y, f.y, o.y == 1) + 1e-4;
      hist += textureLoad(histTex, q, 0) * w;
      len += textureLoad(histLen, q, 0).r * w;
      wsum += w;
    }
  }
  var out = cur; var newLen = 1.0;
  if (wsum > 1e-3) {
    hist /= wsum; len /= wsum;
    newLen = min(len + 1.0, 32.0);
    let k = 1.6 + 1.0 * (1.0 - gi.a.z);
    let clamped = clamp(hist, m1 - sd * k - 0.02, m1 + sd * k + 0.02);
    // history far outside what the neighbourhood sees now is stale: forget it faster
    if (abs(clamped.a - hist.a) > 0.15) { newLen = min(newLen, 8.0); }
    let alpha = max(max(1.0 / newLen, 0.055), gi.a.z * 0.45);
    out = mix(clamped, cur, alpha);
  }
  textureStore(outTex, pix, out);
  textureStore(outLen, pix, vec4f(newLen));
}
