#include <frame>
#include <common>
// Temporal anti-aliasing and, below full resolution, temporal upsampling: history and output are at output size, the current
// picture at render size. History alpha carries view depth for the disocclusion test.
struct U { reset : f32, sx : f32, sy : f32, pad : f32 };      // sx, sy = output pixels per render pixel
@group(1) @binding(0) var<uniform> u : U;
@group(1) @binding(1) var curTex : texture_2d<f32>;
@group(1) @binding(2) var motionTex : texture_2d<f32>;
@group(1) @binding(3) var linTex : texture_2d<f32>;
@group(1) @binding(4) var histTex : texture_2d<f32>;
@group(1) @binding(5) var outTex : texture_storage_2d<rgba16float, write>;

// inverse-luminance weighting: everything is filtered in this compressed space, so fireflies cannot dominate
fn squash(c : vec3f) -> vec3f { return c / (1.0 + luma(c)); }
fn unsquash(c : vec3f) -> vec3f { return c / max(1.0 - luma(c), 1e-4); }
fn toYCoCg(c : vec3f) -> vec3f { return vec3f(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 0.5 * c.r - 0.5 * c.b, -0.25 * c.r + 0.5 * c.g - 0.25 * c.b); }
fn fromYCoCg(c : vec3f) -> vec3f { return vec3f(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }
fn clean(c : vec3f) -> vec3f { return min(max(c, vec3f(0.0)), vec3f(6.0e4)); }

fn histAt(uv : vec2f) -> vec3f { return textureSampleLevel(histTex, sLinear, uv, 0.0).rgb; }
fn catmullRom(uv : vec2f) -> vec3f {            // 5 bilinear taps
  let size = vec2f(textureDimensions(histTex)); let inv = 1.0 / size;
  let pos = uv * size; let t1 = floor(pos - 0.5) + 0.5; let f = pos - t1;
  let w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
  let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  let w2 = f * (0.5 + f * (2.0 - 1.5 * f));
  let w3 = f * f * (-0.5 + 0.5 * f);
  let w12 = w1 + w2;
  let p0 = (t1 - 1.0) * inv; let p3 = (t1 + 2.0) * inv; let p12 = (t1 + w2 / w12) * inv;
  let a = w12.x * w0.y; let b = w0.x * w12.y; let c = w12.x * w12.y; let d = w3.x * w12.y; let e = w12.x * w3.y;
  let s = histAt(vec2f(p12.x, p0.y)) * a + histAt(vec2f(p0.x, p12.y)) * b + histAt(p12) * c + histAt(vec2f(p3.x, p12.y)) * d + histAt(vec2f(p12.x, p3.y)) * e;
  return max(s / (a + b + c + d + e), vec3f(0.0));
}

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let odim = vec2i(textureDimensions(outTex));
  let dim = vec2i(textureDimensions(curTex));
  let opix = vec2i(id.xy);
  if (opix.x >= odim.x || opix.y >= odim.y) { return; }
  let uv = (vec2f(opix) + 0.5) / vec2f(odim);
  let jpix = vec2f(frame.jitter.x, -frame.jitter.y) * 0.5 * frame.res.xy;    // how far the image is shifted this frame
  let here = uv * frame.res.xy;                                              // this output pixel, in render pixels, unjittered
  let pix = clamp(vec2i(floor(here + jpix)), vec2i(0), dim - 1);             // the sample that landed closest
  let scale = vec2f(u.sx, u.sy);
  let up = sat((max(u.sx, u.sy) - 1.0) * 8.0);
  var m1 = vec3f(0.0); var m2 = vec3f(0.0); var filt = vec3f(0.0); var wsum = 0.0; var wmax = 0.0;
  var closest = 1e9; var cpix = pix; var centre = vec3f(0.0); var centreZ = 0.0;
  var nmin = vec3f(1e9); var nmax = vec3f(-1e9);
  for (var j = -1; j <= 1; j++) {
    for (var i = -1; i <= 1; i++) {
      let q = clamp(pix + vec2i(i, j), vec2i(0), dim - 1);
      let c = clean(textureLoad(curTex, q, 0).rgb);
      let z = textureLoad(linTex, q, 0).r;
      let t = squash(c);
      let y = toYCoCg(t);
      m1 += y; m2 += y * y; nmin = min(nmin, y); nmax = max(nmax, y);
      let d = (vec2f(pix + vec2i(i, j)) + 0.5 - jpix - here) * scale;        // distance in output pixels
      let w = exp(-2.29 * dot(d, d));
      filt += t * w; wsum += w; wmax = max(wmax, w);
      if (z < closest) { closest = z; cpix = q; }
      if (i == 0 && j == 0) { centre = c; centreZ = z; }
    }
  }
  filt /= max(wsum, 1e-5);
  // without a usable history: the current picture, resampled where the output pixel really is
  let plain = squash(clean(textureSampleLevel(curTex, sLinear, uv + jpix * frame.res.zw, 0.0).rgb));
  filt = mix(plain, filt, max(1.0 - up, sat(wsum * 4.0)));
  let far = frame.prevCamPos.w;
  let sky = closest > far * 0.9;
  let vel = textureLoad(motionTex, cpix, 0).xy;               // the closest surface around, so silhouettes move with their owner
  let cuv = (vec2f(cpix) + 0.5) * frame.res.zw;
  let huv = uv - vel;
  if (u.reset > 0.5 || any(huv < vec2f(0.0)) || any(huv > vec2f(1.0))) {
    textureStore(outTex, opix, vec4f(unsquash(mix(filt, plain, up)), centreZ));
    return;
  }
  var hist = squash(clean(catmullRom(huv)));
  // disocclusion: everything near the reprojected spot was in front of this surface last frame
  var miss = 0.0;
  if (!sky) {
    let P = (frame.invView * vec4f(viewPosFromLinear(cuv, closest), 1.0)).xyz;
    let expectZ = (frame.prevViewProjNJ * vec4f(P, 1.0)).w;
    let hz = textureGather(3, histTex, sPoint, huv + (cuv - uv));
    miss = smoothstep(1.0, 2.0, (expectZ - max(max(hz.x, hz.y), max(hz.z, hz.w))) / (expectZ * 0.04 + 0.12));
  }

  // variance clipping in YCoCg toward the box centre
  let mean = m1 / 9.0;
  let sigma = sqrt(max(m2 / 9.0 - mean * mean, vec3f(0.0)));
  let speed = length(vel * frame.outRes.xy);
  let still = 1.0 - sat(speed * 5.0);          // one pixel wide edges blink with the jitter unless resting pixels trust their history
  let gamma = mix(mix(1.35, 0.9, sat(speed / 6.0)), 2.6, still);
  let lo = max(mean - sigma * gamma, nmin); let hi = min(mean + sigma * gamma, nmax);
  let bc = 0.5 * (lo + hi); let be = 0.5 * (hi - lo) + 1e-5;
  var h = toYCoCg(hist);
  let off = h - bc;
  let unit = abs(off / be);
  let over = max(unit.x, max(unit.y, unit.z));
  if (over > 1.0) { h = bc + off / over; }
  hist = fromYCoCg(h);

  // Additive effects have no motion vectors: very bright pixels that changed follow the current frame.
  let fx = sat((max3(centre) - 2.0) / 5.0);
  let change = sat(abs(luma(filt) - luma(hist)) * 7.0 - 0.1);
  var alpha = mix(0.07 + sat(speed / 30.0) * 0.08, 0.045, still);
  alpha *= mix(1.0, clamp(wmax, 0.1, 1.0), up);       // upsampling: a frame whose samples fell far from this pixel counts less
  alpha = mix(alpha, 0.5, fx * change);
  alpha = mix(alpha, 1.0, miss);
  let res = mix(hist, mix(filt, plain, miss * up), alpha);
  textureStore(outTex, opix, vec4f(unsquash(res), centreZ));
}
