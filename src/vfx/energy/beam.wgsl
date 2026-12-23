// Beams and eruption pillars: a camera-facing strip along an axis whose fragment draws every layer from (metres along, radii across).
// style 0 = beam, 1 = eruption pillar (RAIKEN lightning column / ENMA fire column by palette).
#include <frame>
#include <common>
struct Beam {
  o : vec3f, len : f32, dir : vec3f, radius : f32,
  pal : f32, style : f32, age : f32, endAge : f32,   // endAge < 0 while firing
  flash : f32, seed : f32, total : f32, tip : f32 };   // tip: length of the nose in radii
@group(1) @binding(0) var<storage, read> B : array<Beam>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
#include <fx-energy>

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
  let pal = i32(b.pal); let T = frame.time.x;
  let R = b.radius;
  var x = i.q.x; var y = i.q.y;
  let fire = b.style > 0.5 && pal == 1;
  let storm = b.style > 0.5 && pal == 0;
  var o = Cel(vec3f(0.0), 0.0);

  // width jitter on twos
  let j = hash11(u32(floor(T * 30.0)) + u32(b.seed * 100.0));
  var wid = 0.90 + 0.20 * j;
  wid *= 1.0 + 0.55 * b.flash;
  // thin neck at the muzzle, bulging head pushing forward
  if (b.style < 0.5) {
    wid *= mix(0.22, 1.0, sat(x / 1.5));
    wid *= 1.0 + 0.4 * exp(-sq((x - b.len + R * 1.4) / (R * 1.5)));
  } else {
    wid *= 1.0 + 0.9 * exp(-sq(x / (R * 1.6))) - 0.3 * sat(x / b.len);
  }
  var shatter = 0.0;
  if (b.endAge >= 0.0) {
    // collapse into a thread; the thread then breaks into slivers that sharpen to nothing at both ends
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
  // beyond the current length the nose tapers into a torn spear, every layer shorter than the one around it
  var ay = abs(y) / wid;
  if (x > b.len) {
    let t = (x - b.len) / (R * b.tip * min(wid, 1.0) + 0.001);
    ay += t * sqrt(t) * (0.75 + 1.1 * nz(vec2f(x * 0.09 - flow * 2.2, y * 0.55 + b.seed)).r);
  }
  if (b.style > 0.5 && x > b.len - R * 3.0) { ay *= 1.0 + sq(sat((x - b.len + R * 3.0) / (R * 3.0))) * 1.6; }

  // silhouette: long torn waves racing along the axis, pointed lobes
  let side = select(0.0, 0.43, y > 0.0);
  var e1 = nz(vec2f(x * 0.075 - flow * 1.35, side + b.seed)).r - 0.5;
  var e2 = nz(vec2f(x * 0.21 - flow * 2.3, side * 2.0 + 0.2)).a - 0.5;
  var d = ay - e1 * 0.55 - e2 * 0.3;
  var lick = 0.0;
  if (fire) {
    // curling tongues peel off the column and climb
    let c = sin(x * 2.4 - T * 17.0 + ay * 2.4 + select(0.0, 2.1, y > 0.0));
    lick = max(0.0, nz(vec2f(x * 0.19 - T * 2.4 + ay * 0.16, side + 0.6)).r - 0.42) * 2.9 * (0.75 + 0.25 * c);
    d = ay - lick * 0.85 - e2 * 0.3;
  } else if (storm) {
    let z = abs(fract(x * 1.6 - floor(T * 20.0) * 0.37) - 0.5);
    d = ay - e2 * 0.7 - z * 0.5;
  }
  let w = clamp(fwidth(d), 0.008, 0.2) * 0.7;

  // soft spill so the air around it glows a little
  over(&o, P_MAIN[pal] * 0.55 * sq(sat(1.0 - (ay - 0.8) / (HALF - 0.9 - b.style * 0.1))) * select(1.0, 0.25, shatter > 0.0), 0.0, 1.0);

  // helical ribbons: the back half hides behind the body, the front half crosses over it
  var back = Cel(vec3f(0.0), 0.0); var fwd = Cel(vec3f(0.0), 0.0);
  if (b.style < 0.5 && b.endAge < 0.0) {
    for (var k = 0; k < 2; k++) {
      let ph = x * 1.9 - T * 30.0 + f32(k) * PI;
      let yh = sin(ph) * 1.55 * wid * sat(x / 1.2);
      let z = cos(ph);
      // torn into racing segments so they read as speed, not as tubing
      let gap = nz(vec2f(x * 0.16 - T * 2.4 + f32(k) * 0.37, 0.21 * f32(k))).r;
      let th = (0.042 + 0.030 * z) * sat(x * 0.8) * sat((b.len - x) * 0.7 + 0.4) * smoothstep(0.40, 0.72, gap);
      let dy = abs(y - yh) / max(th * (1.0 + abs(z) * 1.4), 0.001);
      let col = select(P_FRINGE[pal] * 1.2, P_HOT[pal] * 3.6, z > 0.0);
      if (z > 0.0) { over(&fwd, P_DEEP[pal], 0.8, aa(dy, 1.7, 0.2)); over(&fwd, col, 0.97, aa(dy, 1.1, 0.15)); over(&fwd, P_CORE[pal] * 9.0, 1.0, aa(dy, 0.4, 0.15)); }
      else { over(&back, col, 0.85, aa(dy, 1.0, 0.15)); }
    }
  }
  over(&o, back.c, back.a, 1.0);

  // body layers
  let curlY = y + select(0.0, sin(x * 2.3 - T * 19.0 + y * 1.3) * 0.45, fire);
  let streak = nz(vec2f(x * select(0.035, 0.14, fire) - flow * 1.9, curlY * select(0.95, 0.6, fire) + b.seed)).r;
  let fine = nz(vec2f(x * select(0.06, 0.2, fire) - flow * 3.1, curlY * select(2.3, 1.2, fire) + 0.5)).r;
  if (fire) {
    over(&o, P_DEEP[pal], 0.95, aa(d, 1.42, w));
    over(&o, P_FRINGE[pal] * 1.7, 0.96, aa(d, 1.18, w));
  } else {
    over(&o, P_DEEP[pal], 0.85, aa(d, 1.34, w));
    over(&o, P_FRINGE[pal] * 2.0, 0.93, aa(d, 1.16, w));
  }
  var mid = P_MAIN[pal] * 3.0;
  if (streak > 0.60) { mid = P_HOT[pal] * 4.6; }
  if (streak < 0.34) { mid = P_MAIN[pal] * 1.3; }
  if (fine > 0.70) { mid = P_CORE[pal] * 7.0; }
  over(&o, mid, 0.97, aa(d, 0.90, w));
  let dIn = ay - e2 * 0.2 - (streak - 0.5) * 0.55 - (fine - 0.5) * 0.25;
  over(&o, P_HOT[pal] * 6.5, 1.0, aa(dIn, 0.58, w * 2.0));
  over(&o, P_CORE[pal] * (15.0 + 22.0 * b.flash), 1.0, aa(dIn, 0.34 - select(0.0, 0.12, fire), w * 2.0));
  // fire columns carry black tears inside so the body never reads as a flat bar
  if (fire) { over(&o, P_DEEP[pal], 0.9, aa(0.66, nz(vec2f(x * 0.12 - flow * 2.0, y * 0.5 + 0.3)).g, 0.02) * aa(0.45, ay, 0.05) * aa(d, 1.0, w)); }

  // flecks torn off the edge
  let fl = nz(vec2f(x * 0.11 - flow * 2.8, y * 0.8 + 0.7));
  let fleck = aa(0.70, fl.r, 0.015) * aa(1.25, d, w) * aa(d, 2.3, 0.2);
  over(&o, P_HOT[pal] * 4.0, 0.9, fleck * (1.0 - shatter));

  over(&o, fwd.c, fwd.a, 1.0);

  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  var k = sat((sceneZ - i.z) * 2.5 + 0.55);
  if (b.style > 0.5) { k = sat((sceneZ - i.z) * 5.0 + 0.12); }
  k *= sat((x + R * 0.6) / (R * 1.2));
  if (b.endAge >= 0.0) { k *= 1.0 - sq(sat((b.endAge - 0.3) / 0.15)); }
  if (b.style > 0.5) {
    k *= sat((b.total - x) / (R * 2.0));
    if (b.endAge > 0.12) { k *= step((b.endAge - 0.12) * 3.2, nz(vec2f(x * 0.2 - T * 2.0, y * 0.35)).g + 0.1); }
  }
  return vec4f(o.c * k, o.a * k);
}
