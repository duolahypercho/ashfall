// Accumulates the noisy gather over frames, with per-tap rejection and a neighbourhood clamp against trails.
// This runs before the colour pass, so tex.motion still describes the LAST frame. Static pixels are reprojected from depth
// with the camera alone. Character pixels try last frame's motion (constant velocity) and the camera-only guess, and keep
// whichever finds a character at the right depth there.
#include <frame>
#include <common>
#include "params.wgsl"
@group(1) @binding(0) var<uniform> gi : GIParams;
@group(1) @binding(1) var rawTex : texture_2d<f32>;
@group(1) @binding(2) var geomTex : texture_2d<f32>;
@group(1) @binding(3) var prevGeom : texture_2d<f32>;
@group(1) @binding(4) var histTex : texture_2d<f32>;
@group(1) @binding(5) var histLen : texture_2d<f32>;
@group(1) @binding(6) var gMotion : texture_2d<f32>;
@group(1) @binding(7) var outTex : texture_storage_2d<rgba16float, write>;
@group(1) @binding(8) var outLen : texture_storage_2d<r32float, write>;

struct Hist { c : vec4f, len : f32, w : f32, err : f32 };

fn history(prevUV : vec2f, expected : f32, N : vec3f, hero : f32, size : vec2i) -> Hist {
  var r = Hist(vec4f(0.0), 0.0, 0.0, 1e9);
  if (gi.flags.z > 0.5 || any(prevUV < vec2f(0.0)) || any(prevUV > vec2f(1.0))) { return r; }
  // history texel centres sit on full-res pixel 2i, matching this pixel's own uv convention
  let h = (prevUV * frame.res.xy - 0.5) * 0.5;
  let base = vec2i(floor(h)); let f = h - floor(h);
  let tol = select(0.03 * expected + 0.04, 0.05 * expected + 0.1, hero > 0.5);
  let minDot = select(0.75, 0.6, hero > 0.5);
  var err = 0.0;
  for (var k = 0; k < 4; k++) {
    let o = vec2i(k & 1, k >> 1);
    let q = base + o;
    if (any(q < vec2i(0)) || any(q >= size)) { continue; }
    let pg = textureLoad(prevGeom, q, 0);
    if (pg.x <= 0.0 || pg.w != hero) { continue; }
    let dz = abs(pg.x - expected); let cs = dot(octDecode(pg.yz), N);
    if (dz > tol || cs < minDot) { continue; }
    let w = select(1.0 - f.x, f.x, o.x == 1) * select(1.0 - f.y, f.y, o.y == 1) + 1e-4;
    r.c += textureLoad(histTex, q, 0) * w;
    r.len += textureLoad(histLen, q, 0).r * w;
    r.w += w;
    err += (dz / tol + (1.0 - cs)) * w;
  }
  if (r.w > 0.0) { r.c /= r.w; r.len /= r.w; r.err = err / r.w; }
  return r;
}

fn motionAt(uv : vec2f) -> vec3f {
  return textureLoad(gMotion, clamp(vec2i(uv * frame.res.xy), vec2i(0), vec2i(frame.res.xy) - 1), 0).xyz;
}
// Last frame's motion of whatever is now at uv. On a leading edge the pixel was background then, so look around it too.
fn heroMotion(uv : vec2f) -> vec3f {
  var m = motionAt(uv);
  if (m.z < 0.5) {
    for (var k = 0; k < 8; k++) {
      let r = select(0.015, 0.04, k >= 4) * select(-1.0, 1.0, (k & 1) == 1);
      let o = select(vec2f(r / frame.misc.y, 0.0), vec2f(0.0, r), (k & 2) == 2);
      let c = motionAt(uv + o);
      if (c.z > 0.5) { m = c; break; }
    }
  }
  if (m.z > 0.5) {
    let c = motionAt(uv - m.xy);
    if (c.z > 0.5) { m = c; }
  }
  return m;
}

// 0..1: how close P is to a fighter or volume that moves fast. Its contact shade and bounce must not stay behind.
fn nearMoving(P : vec3f) -> f32 {
  var v = 0.0;
  for (var c = 0u; c < gi.n.x; c++) {
    let speed = bitcast<f32>(gi.clr[c].z);
    if (speed < 0.3) { continue; }
    let s = gi.cl[c];
    v = max(v, sat(speed / 3.0) * sat(1.0 - (distance(P, s.xyz) - s.w) / 0.8));
  }
  return v;
}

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

  let uv = (vec2f(pix * 2) + 0.5) * frame.res.zw;
  let ray = normalize(worldFromDepth(uv, 0.5) - frame.camPos.xyz);      // any depth: only the ray through the pixel is needed
  let fwd = -frame.invView[2].xyz;
  let P = frame.camPos.xyz + ray * (g.x / max(dot(ray, fwd), 1e-3));
  let N = octDecode(g.yz);
  // camera motion of the point itself, so the sub-pixel jitter of this frame does not move the lookup
  let now = frame.viewProjNJ * vec4f(P, 1.0); let was = frame.prevViewProjNJ * vec4f(P, 1.0);
  let still = uv - (ndcToUv(now.xy / now.w) - ndcToUv(was.xy / was.w));

  var h = history(still, was.w, N, g.w, size);
  if (g.w > 0.5) {
    let m = heroMotion(uv);
    if (m.z > 0.5) {
      let a = history(uv - m.xy, was.w, N, g.w, size);
      if (a.w > 1e-3 && (h.w <= 1e-3 || a.err <= h.err + 0.05)) { h = a; }
    }
  }

  var out = cur; var newLen = 1.0;
  if (h.w > 1e-3) {
    newLen = min(h.len + 1.0, 32.0);
    let k = 1.6 + 1.0 * (1.0 - gi.a.z);
    let clamped = clamp(h.c, m1 - sd * k - 0.02, m1 + sd * k + 0.02);
    // history far outside what the neighbourhood sees now is stale: forget it faster
    if (abs(clamped.a - h.c.a) > 0.15) { newLen = min(newLen, 8.0); }
    newLen = min(newLen, mix(32.0, 5.0, nearMoving(P)));
    let alpha = max(max(1.0 / newLen, 0.055), gi.a.z * 0.45);
    out = mix(clamped, cur, alpha);
  }
  textureStore(outTex, pix, out);
  textureStore(outLen, pix, vec4f(newLen));
}
