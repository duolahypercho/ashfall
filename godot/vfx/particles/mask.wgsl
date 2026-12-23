// Where the fighters are on screen, at an eighth of the resolution, spread a hand's width outward: dust thins there.
// r = how much of a body is here (soft), g = its nearest distance, b = it is close to the floor (legs, someone lying).
#include <frame>
#include <common>

@group(1) @binding(0) var linTex : texture_2d<f32>;
@group(1) @binding(1) var normTex : texture_2d<f32>;      // a = 1 on characters, weapons and everything loose
@group(1) @binding(2) var src : texture_2d<f32>;
@group(1) @binding(3) var dst : texture_storage_2d<rgba16float, write>;

const NONE : f32 = 10000.0;

// flying slabs, lanterns and rocks carry the same mark as characters: only what lies on a body counts, or the dust gets square holes
fn onFighter(P : vec3f) -> bool {
  for (var i = 0u; i < frame.counts.y; i++) {
    let c = capsules[i];
    if (c.owner > 1.5) { continue; }
    let r = c.r + 0.38;
    let d = P - closestOnSegment(P, c.a, c.b);
    if (dot(d, d) < r * r) { return true; }
  }
  return false;
}

@compute @workgroup_size(8, 8) fn down(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= textureDimensions(dst))) { return; }
  let full = vec2i(frame.res.xy);
  var z = NONE; var low = 0.0; var n = 0.0; var near = vec3f(0.0);
  for (var y = 0; y < 4; y++) { for (var x = 0; x < 4; x++) {
    let p = min(vec2i(id.xy) * 8 + vec2i(x, y) * 2 + 1, full - 1);
    if (textureLoad(normTex, p, 0).a <= 0.5) { continue; }
    let d = textureLoad(linTex, p, 0).r;
    let P = (frame.invView * vec4f(viewPosFromLinear((vec2f(p) + 0.5) * frame.res.zw, d), 1.0)).xyz;
    n += 1.0; if (d < z) { z = d; near = P; }
    if (P.y - heightAt(P.xz) < 0.55) { low += 1.0; }
  } }
  if (n > 0.0 && !onFighter(near)) { n = 0.0; z = NONE; low = 0.0; }
  textureStore(dst, id.xy, vec4f(min(n / 3.0, 1.0), z, low / max(n, 1.0), 0.0));
}

fn spread(id : vec2i, step : vec2i) -> vec4f {
  let size = vec2i(textureDimensions(src));
  var cov = 0.0; var z = NONE; var low = 0.0;
  for (var k = -5; k <= 5; k++) {
    let s = textureLoad(src, clamp(id + step * k, vec2i(0), size - 1), 0);
    if (s.r <= 0.0) { continue; }
    let c = s.r * sat((6.0 - abs(f32(k))) / 3.0);
    cov = max(cov, c); z = min(z, s.g); low = max(low, s.b);
  }
  return vec4f(cov, z, low, 0.0);
}
@compute @workgroup_size(8, 8) fn spreadX(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= textureDimensions(dst))) { return; }
  textureStore(dst, id.xy, spread(vec2i(id.xy), vec2i(1, 0)));
}
@compute @workgroup_size(8, 8) fn spreadY(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= textureDimensions(dst))) { return; }
  textureStore(dst, id.xy, spread(vec2i(id.xy), vec2i(0, 1)));
}
