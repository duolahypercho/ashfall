// Beams and eruption pillars: a camera-facing strip along an axis whose fragment draws every layer from (metres along, radii across).
// style 0 = beam, 1 = eruption pillar. The fighter's style picks the body: fire, storm, or a smooth flow.
#include <frame>
#include <common>
struct Beam {
  o : vec3f, len : f32, dir : vec3f, radius : f32,
  pal : f32, style : f32, age : f32, endAge : f32,   // endAge < 0 while firing
  flash : f32, seed : f32, total : f32, tip : f32 };   // tip: length of the nose in radii
@group(1) @binding(0) var<storage, read> B : array<Beam>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

const HALF : f32 = 3.0;
struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32, @location(2) z : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let b = B[ii];
  let seg = vi / 6u; let c = vi % 6u;
  var kx = array<f32, 6>(0, 1, 0, 0, 1, 1); var ky = array<f32, 6>(-1, -1, 1, 1, -1, 1);
  let u = (f32(seg) + kx[c]) / 24.0;
  let s = mix(-b.radius, b.len + b.radius * max(4.5, b.tip * 2.5), u);
  let p = b.o + b.dir * s;
  let half = select(HALF, HALF * 1.6, b.style > 0.5);
  let side = normalize(cross(b.dir, frame.camPos.xyz - p));
  var o : O; o.p = frame.viewProj * vec4f(p + side * ky[c] * b.radius * half, 1.0);
  o.q = vec2f(s, ky[c] * half); o.i = ii; o.z = o.p.w;
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let b = B[i.i];
  let P = i32(b.pal); let T = frame.time.x;
  let R = b.radius;
  var x = i.q.x; var y = i.q.y;
  let fs0 = styleOf(P);
  let fireLike = fs0 == 1 || fs0 == 6;
  let fire = b.style > 0.5 && fireLike;
  let storm = b.style > 0.5 && !fireLike;
  var o = Cel(vec3f(0.0), 0.0);
  if (b.style > 1.5) {
    // the bolt that comes down through the picture: it stands behind the bodies (depth), so they read as dark shapes
    if (x < 0.0) { discard; }
    let step24 = floor(T * 24.0);
    let off = (nz(vec2f(x * 0.11 + step24 * 0.37, b.seed)).r - 0.5) * 0.7 + (nz(vec2f(x * 0.43 + step24 * 0.61, 0.3)).a - 0.5) * 0.22;
    let ay = abs(y - off * sat(x * 0.4));
    let w = clamp(fwidth(ay), 0.008, 0.2) * 0.7;
    let ragged = nz(vec2f(x * 0.27 - T * 2.6, select(0.1, 0.55, y > off))).r - 0.5;
    over(&o, vec3f(0.07, 0.05, 0.42) * sq(sat(1.0 - ay / 2.1)), 0.0, 1.0);
    let edge = 0.56 + ragged * 0.5;
    over(&o, mix(vec3f(0.32, 0.55, 2.6), vec3f(0.62, 0.14, 1.75), smoothstep(0.18, edge, ay)), 0.82, aa(ay, edge, w * 2.0));
    over(&o, vec3f(2.4, 2.9, 5.0), 1.0, aa(ay, 0.19, w));
    over(&o, vec3f(7.0, 7.4, 8.0), 1.0, aa(ay, 0.11, w));
    // a dark gap round the bodies, so that what runs over their edges is seen
    let px = i.p.xy; var near = 0.0;
    for (var k = 0; k < 8; k++) {
      let d = vec2f(cos(f32(k) * TAU / 8.0), sin(f32(k) * TAU / 8.0)) * frame.res.y;
      near += 0.085 * step(0.5, textureLoad(normalTex, vec2i(px + d * 0.022), 0).a) + 0.05 * step(0.5, textureLoad(normalTex, vec2i(px + d * 0.052), 0).a);
    }
    near = sat(near * 2.2);
    o.c *= 1.0 - 0.9 * near;
    o.a = mix(o.a, max(o.a * 0.3, 0.45), near);
    let zk = textureLoad(linTex, vec2i(i.p.xy), 0).r;
    var k2 = sat((zk - i.z) * 2.5 + 0.55);
    if (b.endAge >= 0.0) { k2 *= 1.0 - sat(b.endAge / 0.3); }
    return vec4f(o.c * k2, o.a * k2);
  }

  let j = hash11(u32(floor(T * 30.0)) + u32(b.seed * 100.0));     // width jitter on twos
  var wid = 0.90 + 0.20 * j;
  wid *= 1.0 + 0.55 * b.flash;
  if (b.style < 0.5) {
    wid *= mix(0.22, 1.0, sat(x / 1.5));
    wid *= 1.0 + 0.4 * exp(-sq((x - b.len + R * 1.4) / (R * 1.5)));
  } else {
    wid *= 1.0 + 0.9 * exp(-sq(x / (R * 1.6))) - 0.3 * sat(x / b.len);
  }
  var shatter = 0.0;
  if (b.endAge >= 0.0) {
    let col = sat(b.endAge / 0.16);
    wid *= mix(1.0, 0.09, 1.0 - sq(1.0 - col));
    shatter = select(sat((b.endAge - 0.13) / 0.3), 0.0, b.style > 0.5);
    if (shatter > 0.0) {
      let n = nz(vec2f(x * 0.10 - T * 0.7, b.seed * 3.1)).r * 0.6 + nz(vec2f(x * 0.33 - T * 1.5, b.seed * 5.3)).g * 0.4;
      let left = sat((n + 0.10 - shatter * 0.85) * 3.2);
      if (left <= 0.0) { discard; }
      wid *= left * (1.0 + 1.2 * left * left);
    }
  }
  if (x < -R * 0.6) { discard; }
  if (fire) { y += sin(x * 1.7 - T * 13.0) * 0.28 * sat(x * 0.5) + (nz(vec2f(x * 0.11 - T * 1.7, b.seed)).r - 0.5) * 0.9 * sat(x * 0.4); }

  let flow = select(T * 3.4, T * 1.6, fire);
  var ay = abs(y) / wid;
  if (x > b.len) {
    let t = (x - b.len) / (R * b.tip * min(wid, 1.0) + 0.001);
    ay += t * sqrt(t) * (0.75 + 1.1 * nz(vec2f(x * 0.09 - flow * 2.2, y * 0.55 + b.seed)).r);
  }
  if (b.style > 0.5 && x > b.len - R * 3.0) { ay *= 1.0 + sq(sat((x - b.len + R * 3.0) / (R * 3.0))) * 1.6; }

  let side = select(0.0, 0.43, y > 0.0);
  var e1 = nz(vec2f(x * 0.075 - flow * 1.35, side + b.seed)).r - 0.5;
  var e2 = nz(vec2f(x * 0.21 - flow * 2.3, side * 2.0 + 0.2)).a - 0.5;
  var d = ay - e1 * 0.55 - e2 * 0.3;
  if (fire) {
    let c = sin(x * 2.4 - T * 17.0 + ay * 2.4 + select(0.0, 2.1, y > 0.0));
    let lick = max(0.0, nz(vec2f(x * 0.19 - T * 2.4 + ay * 0.16, side + 0.6)).r - 0.42) * 2.9 * (0.75 + 0.25 * c);
    d = ay - lick * 0.85 - e2 * 0.3;
  } else if (storm) {
    let z = abs(fract(x * 1.6 - floor(T * 20.0) * 0.37) - 0.5);
    d = ay - e2 * 0.7 - z * 0.5;
  }
  let w = clamp(fwidth(d), 0.008, 0.2) * 0.7;
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  var visibility = sat((sceneZ - i.z) * 2.5 + 0.55);
  if (b.style > 0.5) { visibility = sat((sceneZ - i.z) * 5.0 + 0.12); }
  visibility *= sat((x + R * 0.6) / (R * 1.2));
  if (b.endAge >= 0.0) { visibility *= 1.0 - sq(sat((b.endAge - 0.3) / 0.15)); }
  if (b.style > 0.5) {
    visibility *= sat((b.total - x) / (R * 2.0));
    if (b.endAge > 0.12) { visibility *= step((b.endAge - 0.12) * 3.2, nz(vec2f(x * 0.2 - T * 2.0, y * 0.35)).g + 0.1); }
  }
  if (visibility == 0.0) { discard; }

  over(&o, PAL[P].main.rgb * 0.5 * sq(sat(1.0 - (ay - 0.8) / (HALF - 0.9 - b.style * 0.1))) * select(1.0, 0.25, shatter > 0.0), 0.0, 1.0);

  // helical ribbons: the back half hides behind the body, the front half crosses over it
  var back = Cel(vec3f(0.0), 0.0); var fwd = Cel(vec3f(0.0), 0.0);
  if (b.style < 0.5 && b.endAge < 0.0) {
    for (var k = 0; k < 2; k++) {
      let ph = x * 1.9 - T * 30.0 + f32(k) * PI;
      let yh = sin(ph) * 1.55 * wid * sat(x / 1.2);
      let z = cos(ph);
      let gap = nz(vec2f(x * 0.16 - T * 2.4 + f32(k) * 0.37, 0.21 * f32(k))).r;
      let th = (0.042 + 0.030 * z) * sat(x * 0.8) * sat((b.len - x) * 0.7 + 0.4) * smoothstep(0.40, 0.72, gap);
      let dy = abs(y - yh) / max(th * (1.0 + abs(z) * 1.4), 0.001);
      let col = select(PAL[P].fringe.rgb * 1.2, PAL[P].hot.rgb * 3.4, z > 0.0);
      if (z > 0.0) { over(&fwd, PAL[P].deep.rgb, 0.8, aa(dy, 1.7, 0.2)); over(&fwd, col, 0.97, aa(dy, 1.1, 0.15)); over(&fwd, PAL[P].core.rgb * 6.0, 1.0, aa(dy, 0.4, 0.15)); }
      else { over(&back, col, 0.85, aa(dy, 1.0, 0.15)); }
    }
  }
  over(&o, back.c, back.a, 1.0);

  let curlY = y + select(0.0, sin(x * 2.3 - T * 19.0 + y * 1.3) * 0.45, fire);
  let streak = nz(vec2f(x * select(0.035, 0.14, fire) - flow * 1.9, curlY * select(0.95, 0.6, fire) + b.seed)).r;
  let fine = nz(vec2f(x * select(0.06, 0.2, fire) - flow * 3.1, curlY * select(2.3, 1.2, fire) + 0.5)).r;
  if (fire) {
    over(&o, PAL[P].deep.rgb, 0.95, aa(d, 1.42, w));
    over(&o, PAL[P].fringe.rgb * 1.7, 0.96, aa(d, 1.18, w));
  } else {
    over(&o, PAL[P].deep.rgb, 0.85, aa(d, 1.34, w));
    over(&o, PAL[P].fringe.rgb * 2.0, 0.93, aa(d, 1.16, w));
  }
  var mid = PAL[P].main.rgb * 2.7;
  if (streak > 0.60) { mid = PAL[P].hot.rgb * 4.0; }
  if (streak < 0.34) { mid = PAL[P].main.rgb * 1.2; }
  if (fine > 0.70) { mid = PAL[P].core.rgb * 4.5; }
  over(&o, mid, 0.97, aa(d, 0.90, w));
  let dIn = ay - e2 * 0.2 - (streak - 0.5) * 0.55 - (fine - 0.5) * 0.25;
  over(&o, PAL[P].hot.rgb * mix(5.0, 3.0, b.style), 1.0, aa(dIn, 0.56 - 0.14 * b.style, w * 2.0));
  over(&o, PAL[P].core.rgb * (mix(5.0, 2.2, b.style) + mix(14.0, 5.0, b.style) * b.flash), 1.0, aa(dIn, 0.30 - select(0.0, 0.1, fire) - 0.1 * b.style, w * 2.0));
  if (fire) { over(&o, PAL[P].deep.rgb, 0.9, aa(0.66, nz(vec2f(x * 0.12 - flow * 2.0, y * 0.5 + 0.3)).g, 0.02) * aa(0.45, ay, 0.05) * aa(d, 1.0, w)); }

  let fl = nz(vec2f(x * 0.11 - flow * 2.8, y * 0.8 + 0.7));
  let fleck = aa(0.70, fl.r, 0.015) * aa(1.25, d, w) * aa(d, 2.3, 0.2);
  over(&o, PAL[P].hot.rgb * 3.6, 0.9, fleck * (1.0 - shatter));

  over(&o, fwd.c, fwd.a, 1.0);

  var r = Cel(o.c * visibility, o.a * visibility);
  // nothing to protect where the beam is empty: most of the strip is
  if (r.a < 0.004 && max3(r.c) < 0.02) { discard; }
  // a gap round whoever stands in it (four taps), and over the body itself the common rule
  if (abs(i.q.y) < 2.2) {
    let px = vec2i(i.p.xy); let g = i32(frame.res.y * 0.035);
    let near = step(0.5, textureLoad(normalTex, px + vec2i(g, g), 0).a) + step(0.5, textureLoad(normalTex, px + vec2i(-g, g), 0).a)
             + step(0.5, textureLoad(normalTex, px + vec2i(g, -g), 0).a) + step(0.5, textureLoad(normalTex, px + vec2i(-g, -g), 0).a);
    if (near > 0.0) {
      if (textureLoad(normalTex, px, 0).a > 0.5) { r = overBody(r.c, r.a, b.age); }
      let open = 1.0 - 0.6 * sat(near * 0.5) * sat(b.age / 0.1);
      r = Cel(r.c * open, r.a * open);
    }
  }
  return vec4f(r.c, r.a);
}
