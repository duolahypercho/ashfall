#include <frame>
#include <common>
// Per-pixel motion blur: tile max, neighbour max, then a depth-aware gather along the dominant velocity.
// Runs at output size; motion and depth are at render size. Velocities are half blur lengths in output pixels. Shutter 0.4 of the frame.
const TILE : i32 = 32;
const SHUTTER : f32 = 0.4;
const SAMPLES : i32 = 12;

@group(1) @binding(0) var motionTex : texture_2d<f32>;
@group(1) @binding(1) var tileTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var srcTex : texture_2d<f32>;
@group(1) @binding(4) var outTex : texture_storage_2d<rgba16float, write>;

fn renderPix(q : vec2i) -> vec2i {
  return min(vec2i((vec2f(q) + 0.5) * frame.outRes.zw * frame.res.xy), vec2i(frame.res.xy) - 1);
}
fn halfVel(q : vec2i) -> vec2f {
  let v = textureLoad(motionTex, renderPix(q), 0).xy * frame.outRes.xy * (SHUTTER * 0.5);
  let l = length(v);
  let lim = frame.outRes.y / 45.0;             // 32 px half length at 1440p
  return select(v, v * (lim / l), l > lim);
}

@compute @workgroup_size(8, 8) fn tile(@builtin(global_invocation_id) id : vec3u) {
  let t = vec2i(id.xy);
  if (any(t >= vec2i(textureDimensions(outTex)))) { return; }
  let dim = vec2i(frame.outRes.xy);
  var best = vec2f(0.0); var bl = 0.0;
  for (var j = 0; j < 8; j++) {
    for (var i = 0; i < 8; i++) {
      // a sparse, staggered grid: limbs and debris worth blurring are wider than 4 px
      let q = min(t * TILE + vec2i(i * 4 + 1 + (j & 1) * 2, j * 4 + 1 + (i & 1)), dim - 1);
      let v = halfVel(q);
      let l = dot(v, v);
      if (l > bl) { bl = l; best = v; }
    }
  }
  textureStore(outTex, t, vec4f(best, 0.0, 0.0));
}

@compute @workgroup_size(8, 8) fn neighbour(@builtin(global_invocation_id) id : vec3u) {
  let t = vec2i(id.xy);
  let dim = vec2i(textureDimensions(outTex));
  if (any(t >= dim)) { return; }
  var best = vec2f(0.0); var bl = 0.0;
  for (var j = -1; j <= 1; j++) {
    for (var i = -1; i <= 1; i++) {
      let v = textureLoad(tileTex, clamp(t + vec2i(i, j), vec2i(0), dim - 1), 0).xy;
      let l = dot(v, v);
      if (l > bl) { bl = l; best = v; }
    }
  }
  textureStore(outTex, t, vec4f(best, 0.0, 0.0));
}

fn srcAt(q : vec2i) -> vec3f { return textureSampleLevel(srcTex, sLinear, (vec2f(q) + 0.5) * frame.outRes.zw, 0.0).rgb; }

@compute @workgroup_size(8, 8) fn gather(@builtin(global_invocation_id) id : vec3u) {
  let pix = vec2i(id.xy);
  let dim = vec2i(textureDimensions(outTex));
  if (any(pix >= dim)) { return; }
  let col = srcAt(pix);
  let noise = ign(vec2f(pix), f32(frame.counts.z));
  let tdim = vec2i(textureDimensions(tileTex));
  // dithered tile lookup hides the tile grid
  let jit = vec2i((vec2f(noise, fract(noise * 7.31)) - 0.5) * 12.0);
  let vn = textureLoad(tileTex, clamp((pix + jit) / TILE, vec2i(0), tdim - 1), 0).xy;
  if (dot(vn, vn) < 0.5) { textureStore(outTex, pix, vec4f(col, 1.0)); return; }

  let vc = max(length(halfVel(pix)), 0.5);
  let zc = textureLoad(linTex, renderPix(pix), 0).r;
  let taps = select(8, SAMPLES, frame.misc.w >= 3.0);
  var w = 1.0 / vc * f32(taps) * 0.25;
  var sum = col * w;
  for (var i = 0; i < taps; i++) {
    let t = (f32(i) + noise) / f32(taps) * 2.0 - 1.0;
    let q = clamp(vec2i(vec2f(pix) + 0.5 + vn * t), vec2i(0), dim - 1);
    let d = abs(t) * length(vn);
    let zs = textureLoad(linTex, renderPix(q), 0).r;
    let vs = max(length(halfVel(q)), 0.5);
    let soft = 0.05 * zc + 0.05;
    let front = sat(1.0 - (zs - zc) / soft);     // sample in front of the centre
    let back = sat(1.0 - (zc - zs) / soft);
    let a = front * sat(1.0 - d / vs) + back * sat(1.0 - d / vc)
      + (1.0 - smoothstep(0.9 * vs, 1.1 * vs, d)) * (1.0 - smoothstep(0.9 * vc, 1.1 * vc, d)) * 2.0;
    sum += srcAt(q) * a;
    w += a;
  }
  textureStore(outTex, pix, vec4f(sum / w, 1.0));
}
