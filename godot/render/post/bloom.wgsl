#include <frame>
#include <common>
// Bloom pyramid (13-tap down, tent up) and the glare of extreme emitters (anamorphic streak plus a small star).
struct B { exposure : f32, a : f32, b : f32, c : f32 };
@group(1) @binding(0) var<uniform> u : B;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var src2 : texture_2d<f32>;
@group(1) @binding(3) var dst : texture_storage_2d<rgba16float, write>;

fn tap(uv : vec2f) -> vec3f { return min(max(textureSampleLevel(src, sLinear, uv, 0.0).rgb, vec3f(0.0)), vec3f(2000.0)); }
fn karis(c : vec3f) -> f32 { return 1.0 / (1.0 + luma(c) * 0.25 * u.exposure); }

fn down13(uv : vec2f, t : vec2f, firefly : bool) -> vec3f {
  let a = tap(uv + t * vec2f(-2.0, -2.0)); let b = tap(uv + t * vec2f(0.0, -2.0)); let c = tap(uv + t * vec2f(2.0, -2.0));
  let d = tap(uv + t * vec2f(-2.0, 0.0));  let e = tap(uv);                        let f = tap(uv + t * vec2f(2.0, 0.0));
  let g = tap(uv + t * vec2f(-2.0, 2.0));  let h = tap(uv + t * vec2f(0.0, 2.0));  let i = tap(uv + t * vec2f(2.0, 2.0));
  let j = tap(uv + t * vec2f(-1.0, -1.0)); let k = tap(uv + t * vec2f(1.0, -1.0));
  let l = tap(uv + t * vec2f(-1.0, 1.0));  let m = tap(uv + t * vec2f(1.0, 1.0));
  var g0 = (j + k + l + m) * 0.25; var g1 = (a + b + d + e) * 0.25; var g2 = (b + c + e + f) * 0.25;
  var g3 = (d + e + g + h) * 0.25; var g4 = (e + f + h + i) * 0.25;
  var w0 = 0.5; var w1 = 0.125; var w2 = 0.125; var w3 = 0.125; var w4 = 0.125;
  if (firefly) { w0 *= karis(g0); w1 *= karis(g1); w2 *= karis(g2); w3 *= karis(g3); w4 *= karis(g4); }
  return (g0 * w0 + g1 * w1 + g2 * w2 + g3 * w3 + g4 * w4) / (w0 + w1 + w2 + w3 + w4);
}

@compute @workgroup_size(8, 8) fn downFirst(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  textureStore(dst, id.xy, vec4f(down13((vec2f(id.xy) + 0.5) / size, 1.0 / vec2f(textureDimensions(src)), true), 1.0));
}
@compute @workgroup_size(8, 8) fn down(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  textureStore(dst, id.xy, vec4f(down13((vec2f(id.xy) + 0.5) / size, 1.0 / vec2f(textureDimensions(src)), false), 1.0));
}
// src: the smaller accumulated level, src2: this level's downsample
@compute @workgroup_size(8, 8) fn up(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let uv = (vec2f(id.xy) + 0.5) / size;
  let t = 1.0 / vec2f(textureDimensions(src));
  var s = tap(uv) * 4.0;
  s += (tap(uv + vec2f(t.x, 0.0)) + tap(uv - vec2f(t.x, 0.0)) + tap(uv + vec2f(0.0, t.y)) + tap(uv - vec2f(0.0, t.y))) * 2.0;
  s += tap(uv + t) + tap(uv - t) + tap(uv + vec2f(t.x, -t.y)) + tap(uv + vec2f(-t.x, t.y));
  let here = textureSampleLevel(src2, sLinear, uv, 0.0).rgb;
  textureStore(dst, id.xy, vec4f(mix(here, s / 16.0, 0.64), 1.0));
}

// ---- glare: only values far beyond the display range ----
@compute @workgroup_size(8, 8) fn extract(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let uv = (vec2f(id.xy) + 0.5) / size;
  let t = 1.0 / vec2f(textureDimensions(src));
  var s = vec3f(0.0);
  for (var k = 0; k < 4; k++) {
    let c = tap(uv + t * (vec2f(f32(k & 1), f32(k >> 1u)) * 2.0 - 1.0));
    let m = max3(c) * u.exposure;
    s += c * (max(m - 11.0, 0.0) / max(m, 1e-4));
  }
  textureStore(dst, id.xy, vec4f(min(s * 0.25, vec3f(60.0)), 1.0));
}
fn blurX(uv : vec2f, step : f32, t : f32) -> vec3f {
  var s = textureSampleLevel(src, sLinear, uv, 0.0).rgb;
  var w = 1.0;
  for (var i = 1; i <= 3; i++) {
    let o = vec2f(f32(i) * step * t, 0.0);
    let k = 1.0 - f32(i) * 0.24;
    s += (textureSampleLevel(src, sLinear, uv + o, 0.0).rgb + textureSampleLevel(src, sLinear, uv - o, 0.0).rgb) * k;
    w += 2.0 * k;
  }
  return s / w;
}
@compute @workgroup_size(8, 8) fn streak1(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  textureStore(dst, id.xy, vec4f(blurX((vec2f(id.xy) + 0.5) / size, 1.0, 1.0 / size.x), 1.0));
}
@compute @workgroup_size(8, 8) fn streak2(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  textureStore(dst, id.xy, vec4f(blurX((vec2f(id.xy) + 0.5) / size, 5.5, 1.0 / size.x), 1.0));
}
// src: twice blurred streak, src2: extracted emitters (for the star). The streak is only faintly anamorphic blue: a stronger tint
// pulls gold toward olive and crimson toward violet
@compute @workgroup_size(8, 8) fn glare(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let uv = (vec2f(id.xy) + 0.5) / size;
  var c = blurX(uv, 17.0, 1.0 / size.x) * vec3f(0.82, 0.92, 1.18) * 1.6;
  var star = vec3f(0.0);
  for (var i = 1; i <= 6; i++) {
    let r = f32(i) * 1.7;
    let k = (1.0 - f32(i) / 7.0);
    for (var d = 0; d < 4; d++) {
      let dir = vec2f(select(-1.0, 1.0, (d & 1) == 0), select(-1.0, 1.0, (d & 2) == 0)) * r / size;
      star += textureSampleLevel(src2, sLinear, uv + dir, 0.0).rgb * k * k;
    }
  }
  textureStore(dst, id.xy, vec4f(c + star * 0.09, 1.0));
}
