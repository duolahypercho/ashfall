// Body-hugging aura: the fighter's capsules are projected onto a camera-facing plane through the pelvis, and the flame
// field is that 2D silhouette smeared upward and torn by scrolling noise, then posterized into cel bands.
// The shape knobs (jag, curl, wind, mist, height, strength) come from the fighter's style table.
// mode 1 draws the same silhouette as a flat fresnel ghost (clones and afterimages).
#include <frame>
#include <common>
struct Aura {
  c : vec3f, level : f32, right : vec3f, mode : f32, up : vec3f, pal : f32,
  box : vec4f,                        // x min, x max, y min, y max in plane metres
  info : vec4f,                       // count, alpha, seed, plane view depth
  shape : vec4f,                      // jag, curl, height, wind
  look : vec4f,                       // strength, mist (dark body), 0, 0
  seg : array<vec4f, 20>, rad : array<vec4f, 5> };
@group(1) @binding(0) var<storage, read> A : array<Aura>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1));
  let k = corner[vi];
  let q = vec2f(mix(A[ii].box.x, A[ii].box.y, k.x), mix(A[ii].box.z, A[ii].box.w, k.y));
  var o : O; o.p = frame.viewProj * vec4f(A[ii].c + A[ii].right * q.x + A[ii].up * q.y, 1.0); o.q = q; o.i = ii;
  return o;
}

// is a character drawn at this pixel?
fn figure(p : vec2i) -> bool { return textureLoad(normalTex, clamp(p, vec2i(0), vec2i(frame.res.xy) - 1), 0).a > 0.5; }
// 1 at the drawn silhouette, 0 from r pixels outward
fn hug(p : vec2i, r : f32) -> f32 {
  for (var ring = 1; ring <= 3; ring++) {
    let k = f32(ring) / 3.0;
    for (var i = 0; i < 8; i++) {
      let a = (f32(i) + 0.5 * f32(ring & 1)) * TAU / 8.0;
      if (figure(p + vec2i(round(vec2f(cos(a), sin(a)) * r * k)))) { return 1.0 - k + 0.34; }
    }
  }
  return 0.0;
}

struct Field { d : f32, body : f32, rise : f32 };
fn field(i : u32, p : vec2f, body0 : vec2f, stretch : f32) -> Field {
  var f = Field(9.0, 9.0, 0.0);
  let n = u32(A[i].info.x);
  for (var k = 0u; k < n; k++) {
    let s = A[i].seg[k]; let r = A[i].rad[k >> 2u][k & 3u];
    let a = s.xy; let ab = s.zw - a; let l2 = max(dot(ab, ab), 1e-6);
    let pa = p - a;
    var d = pa - ab * sat(dot(pa, ab) / l2);
    let rise = max(d.y, 0.0);
    d.y = select(d.y, d.y / stretch, d.y > 0.0);
    let ds = length(d) - r;
    if (ds < f.d) { f.d = ds; f.rise = rise; }
    let pb = body0 - a;
    f.body = min(f.body, length(pb - ab * sat(dot(pb, ab) / l2)) - r);
  }
  return f;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let id = i.i;
  let px = fwidth(i.q.x) + fwidth(i.q.y);   // metres per pixel, taken before any branching
  let P = i32(A[id].pal); let L = A[id].level; let seed = A[id].info.z;
  let q = i.q;
  let pix = vec2i(i.p.xy);
  let sceneZ = textureLoad(linTex, pix, 0).r;
  var o = Cel(vec3f(0.0), 0.0);

  if (A[id].mode > 0.5) {            // ghost: hard rim, faint interior, horizontal scan breaks
    let f = field(id, q, q, 1.0);
    if (f.body > 0.03) { discard; }
    if (sceneZ < A[id].info.w - 0.35) { discard; }
    let rim = sat(1.0 + f.body / 0.07);
    let scan = step(0.22, fract((q.y + A[id].c.y) * 17.0));
    over(&o, PAL[P].main.rgb * (0.45 + 2.2 * rim * rim), 0.32 + 0.45 * rim, aa(f.body, 0.0, 0.008) );
    over(&o, PAL[P].hot.rgb * 4.0, 0.9, aa(f.body, 0.0, 0.005) * aa(-0.016, f.body, 0.005));
    o.c *= 0.3; o.a *= 0.3;
    let k = A[id].info.y;
    return vec4f(o.c * k, o.a * k);
  }

  let jag = A[id].shape.x; let curl = A[id].shape.y; let tall = A[id].shape.z; let wind = A[id].shape.w;
  let strength = A[id].look.x; let mist = A[id].look.y;
  // angular energies move in snaps (on twos), fire and mist flow
  let T = select(frame.time.x, floor(frame.time.x * 15.0) / 15.0, jag > 0.5) + seed;
  let wy = q.y + A[id].c.y;          // world height
  let lift = max(q.y + 0.2, 0.0);
  var p = q;
  if (jag > 0.0) {
    let z = abs(fract(wy * 3.1 - T * 3.0) - 0.5) - 0.25;
    let z2 = abs(fract(wy * 7.3 - T * 5.0 + q.x) - 0.5) - 0.25;
    p.x += (z * 0.17 + z2 * 0.07) * min(lift, 1.2) * (0.35 + 0.65 * L) * jag;
  }
  if (curl > 0.0) {
    let n = nz(vec2f(q.x * 0.4, wy * 0.3 - T * 0.85)).rg - 0.5;
    let c = sin(wy * 4.2 - T * 8.0 + q.x * 2.0 + n.x * 3.0);
    p += vec2f(c * 0.11 + n.x * 0.16, n.y * 0.06) * min(0.2 + lift * 0.7, 1.3) * (0.35 + 0.65 * L) * curl;
  }
  if (wind > 0.0) { p.x += sin(wy * 9.0 - T * 13.0) * 0.12 * L * wind * step(0.0, sin(wy * 2.3 + T * 4.0)); }
  // tongues are explicit pointed columns: each has its own height that breathes over time
  var spike = 0.0;
  for (var k = 0; k < 2; k++) {
    let c = p.x * select(3.3, 5.9, k == 1) + f32(k) * 0.43 + seed;
    let cid = floor(c);
    let h = nz(vec2f(cid * 0.137 + f32(k) * 0.5, T * select(0.55, 0.85, jag > 0.5))).r;
    let tri = sat(1.0 - abs(fract(c) - 0.5) * 2.0);
    spike = max(spike, sat((h - 0.25) * 1.8) * pow(tri, mix(1.5, 1.15, jag)) * select(1.0, 0.6, k == 1));
  }
  let stretch = 1.0 + (L * L * 4.0 * spike + L * 0.5) * tall;
  let width = (0.028 + 0.19 * L) * (0.3 + 0.7 * strength) * 0.55;
  let f = field(id, p, q, stretch);
  if (f.d > width * 1.6 + 0.05) { discard; }

  let n2 = nz(vec2f(p.x * 0.9 + p.y * (1.0 - jag) * 0.25, wy * 0.3 - T * 1.6)).g;
  let high = sat(f.rise * 1.4 - 0.1);
  var F = f.d / width + (n2 - 0.5) * 1.3 * high + high * high * 0.25;
  // saw-tooth barbs raking upward off the flanks
  let tooth = fract(wy * mix(2.2, 2.8, jag) - abs(q.x) * mix(2.6, 3.4, jag) - T * mix(3.2, 4.2, jag) + step(0.0, q.x) * 0.5);
  F -= (tooth * tooth * tooth - 0.3) * mix(0.55, 0.65, jag) * L * sat(f.d * 14.0);
  // wind: horizontal gaps spiralling up, so the aura reads as blades of air rather than flame
  if (wind > 0.0) { F += wind * step(0.58, fract(wy * 4.5 - T * 3.5 + q.x * 0.8)) * 1.2 * sat(f.d * 30.0); }
  let w = clamp(px / width, 0.01, 0.25) * 0.9;
  let streak = nz(vec2f(p.x * 4.2 + seed, wy * 0.3 - T * 2.2)).r;
  let ground = smoothstep(0.0, 0.16, wy);
  let pulse = 1.0 + 0.2 * step(0.5, fract(T * 12.0)) * L;

  // figures, and anything nearer than the aura plane, stay in front of it
  if (figure(pix) || sceneZ < A[id].info.w - 0.45) { discard; }
  // the band next to the drawn body stays clear and a little dark, so the character's own edge reads
  let near = sat(hug(pix, clamp(0.035 / px, 3.0, 16.0)) * 1.8);
  let thin = (0.45 + 0.55 * L) * (0.5 + 0.5 * strength) * (1.0 - near) * (1.0 - 0.18 * curl);
  // torn into separate tongues: rising slots cut the field so it is never one closed shape
  let slot = smoothstep(0.50, 0.62, nz(vec2f(p.x * 2.3 + seed * 0.7, wy * 0.22 - T * 0.9)).g);
  let open_ = 1.0 - 0.85 * slot * smoothstep(0.02, 0.10, f.d);
  over(&o, PAL[P].deep.rgb, 0.8 * thin, aa(F, 1.0 + mist * 0.3, w));
  over(&o, PAL[P].fringe.rgb * 1.05, 0.8 * thin, aa(F, 0.80 - mist * 0.2, w));
  over(&o, PAL[P].main.rgb * 0.9 * pulse, 0.55 * thin, aa(F, 0.50 - mist * 0.3, w));
  // the dark energies keep a black body inside the rim
  if (mist > 0.0) { over(&o, PAL[P].deep.rgb * 0.5, 0.85 * thin * mist, aa(F, 0.22 + 0.2 * (streak - 0.5), w)); }
  over(&o, PAL[P].hot.rgb * 1.0 * pulse, 0.6 * thin * (1.0 - mist), aa(F, 0.0, w) * step(0.35, streak));
  over(&o, PAL[P].hot.rgb * 2.2, 0.6, aa(0.76, streak, 0.015) * aa(F, 0.7, w) * aa(0.12, f.rise, 0.05) * L * (1.0 - near));
  over(&o, PAL[P].deep.rgb, 0.3 * near, aa(F, 0.6, w));
  let k = A[id].info.y * ground * open_;
  return vec4f(o.c * k, o.a * k);
}
