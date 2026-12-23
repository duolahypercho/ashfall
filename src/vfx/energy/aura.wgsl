// Body-hugging aura: the fighter's capsules are projected onto a camera-facing plane through the pelvis, and the flame
// field is that 2D silhouette smeared upward and torn by scrolling noise, then posterized into cel bands.
// mode 1 draws the same silhouette as a flat fresnel ghost (afterimage fallback for views without posed buffers).
#include <frame>
#include <common>
struct Aura {
  c : vec3f, level : f32, right : vec3f, mode : f32, up : vec3f, pal : f32,
  box : vec4f,                        // x min, x max, y min, y max in plane metres
  info : vec4f,                       // count, alpha, seed, plane view depth
  seg : array<vec4f, 20>, rad : array<vec4f, 5> };
@group(1) @binding(0) var<storage, read> A : array<Aura>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var idTex : texture_2d<f32>;
#include <fx-energy>

struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1));
  let k = corner[vi];
  let q = vec2f(mix(A[ii].box.x, A[ii].box.y, k.x), mix(A[ii].box.z, A[ii].box.w, k.y));
  var o : O; o.p = frame.viewProj * vec4f(A[ii].c + A[ii].right * q.x + A[ii].up * q.y, 1.0); o.q = q; o.i = ii;
  return o;
}

// drawn figure (cel materials 10..14 and their ink, 15) at this pixel?
fn figure(p : vec2i) -> bool {
  let id = textureLoad(idTex, clamp(p, vec2i(0), vec2i(textureDimensions(idTex)) - 1), 0).a * 255.0;
  return id > 9.5 && id < 15.5;
}
// 1 at the drawn silhouette, 0 from r pixels outward
fn hug(p : vec2i, r : f32) -> f32 {
  var best = 0.0;
  for (var ring = 1; ring <= 3; ring++) {
    let k = f32(ring) / 3.0;
    for (var i = 0; i < 8; i++) {
      let a = (f32(i) + 0.5 * f32(ring & 1)) * TAU / 8.0;
      if (figure(p + vec2i(round(vec2f(cos(a), sin(a)) * r * k)))) { best = max(best, 1.0 - k + 0.34); }
    }
    if (best > 0.0) { break; }
  }
  return best;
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
  let pal = i32(A[id].pal); let L = A[id].level; let seed = A[id].info.z;
  let q = i.q;
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  var o = Cel(vec3f(0.0), 0.0);

  if (A[id].mode > 0.5) {            // ghost: hard rim, faint interior, horizontal scan breaks
    let f = field(id, q, q, 1.0);
    if (f.body > 0.03) { discard; }
    if (sceneZ < A[id].info.w - 0.35) { discard; }
    let rim = sat(1.0 + f.body / 0.07);
    let scan = step(0.22, fract((q.y + A[id].c.y) * 17.0));
    over(&o, P_MAIN[pal] * (0.45 + 2.6 * rim * rim), 0.32 + 0.45 * rim, aa(f.body, 0.0, 0.008) * mix(0.45, 1.0, scan));
    over(&o, P_HOT[pal] * 5.0, 0.9, aa(f.body, 0.0, 0.005) * aa(-0.016, f.body, 0.005));
    let k = A[id].info.y;
    return vec4f(o.c * k, o.a * k);
  }

  let jag = pal == 0;
  // storm moves in snaps (on twos), fire flows
  let T = select(frame.time.x, floor(frame.time.x * 15.0) / 15.0, jag) + seed;
  let wy = q.y + A[id].c.y;          // world height
  let lift = max(q.y + 0.2, 0.0);
  var p = q;
  if (jag) {
    // zigzag kinks that snap sideways: angular, never curly
    let z = abs(fract(wy * 3.1 - T * 3.0) - 0.5) - 0.25;
    let z2 = abs(fract(wy * 7.3 - T * 5.0 + q.x) - 0.5) - 0.25;
    p.x += (z * 0.17 + z2 * 0.07) * min(lift, 1.2) * (0.35 + 0.65 * L);
  } else {
    let n = nz(vec2f(q.x * 0.4, wy * 0.3 - T * 0.85)).rg - 0.5;
    let curl = sin(wy * 4.2 - T * 8.0 + q.x * 2.0 + n.x * 3.0);
    p += vec2f(curl * 0.11 + n.x * 0.16, n.y * 0.06) * min(0.2 + lift * 0.7, 1.3) * (0.35 + 0.65 * L);
  }
  // tongues are explicit pointed columns: each has its own height that breathes over time
  var spike = 0.0;
  for (var k = 0; k < 2; k++) {
    let c = p.x * select(3.3, 5.9, k == 1) + f32(k) * 0.43 + seed;
    let id = floor(c);
    let h = nz(vec2f(id * 0.137 + f32(k) * 0.5, T * select(0.55, 0.85, jag))).r;
    let tri = sat(1.0 - abs(fract(c) - 0.5) * 2.0);
    spike = max(spike, sat((h - 0.25) * 1.8) * pow(tri, select(1.5, 1.15, jag)) * select(1.0, 0.6, k == 1));
  }
  let stretch = 1.0 + L * L * 5.0 * spike + L * 0.8;
  let width = 0.028 + 0.19 * L;
  let f = field(id, p, q, stretch);
  if (f.d > width * 1.6 + 0.05) { discard; }

  // one low-frequency tear, stretched along the rise, so the tips pinch off into slivers
  let n2 = nz(vec2f(p.x * 0.9 + p.y * select(0.25, 0.0, jag), wy * 0.3 - T * 1.6)).g;
  let high = sat(f.rise * 1.4 - 0.1);
  var F = f.d / width + (n2 - 0.5) * 1.3 * high + high * high * 0.25;
  // saw-tooth barbs raking upward off the flanks
  let tooth = fract(wy * select(2.2, 2.8, jag) - abs(q.x) * select(2.6, 3.4, jag) - T * select(3.2, 4.2, jag) + step(0.0, q.x) * 0.5);
  F -= (tooth * tooth * tooth - 0.3) * select(0.55, 0.65, jag) * L * sat(f.d * 14.0);
  let w = clamp(px / width, 0.01, 0.25) * 0.9;
  let streak = nz(vec2f(p.x * 4.2 + seed, wy * 0.3 - T * 2.2)).r;
  let ground = smoothstep(0.0, 0.16, wy);
  let pulse = 1.0 + 0.25 * step(0.5, fract(T * 12.0)) * L;

  // figures, and anything nearer than the aura plane, stay in front of it
  let pix = vec2i(i.p.xy);
  if (figure(pix) || sceneZ < A[id].info.w - 0.45) { discard; }
  {
    let thin = 0.45 + 0.55 * L;
    // dark outline, fringe, saturated body, hot inner, white core line hugging the silhouette
    over(&o, P_DEEP[pal], 0.82 * thin, aa(F, 1.0, w));
    over(&o, P_FRINGE[pal] * 1.25, 0.82 * thin, aa(F, 0.80, w));
    over(&o, P_MAIN[pal] * 1.55 * pulse, 0.80 * thin, aa(F, 0.54, w));
    over(&o, P_HOT[pal] * 2.7 * pulse, 0.88 * thin, aa(F, 0.08 + 0.05 * L, w));
    over(&o, P_CORE[pal] * (2.0 + 3.0 * L) * pulse, 0.9 * thin, aa(F, -0.22, w) * step(0.3, streak + L * 0.25));
    over(&o, P_HOT[pal] * 4.0, 0.7, aa(0.74, streak, 0.015) * aa(F, 0.7, w) * aa(0.1, f.rise, 0.05) * L);
    // the white line that hugs the drawn silhouette itself, not the collision capsules
    let line = hug(pix, clamp(0.02 / px, 2.0, 9.0) * (0.6 + 0.5 * L));
    over(&o, P_CORE[pal] * (2.4 + 3.6 * L), 1.0, smoothstep(0.30, 0.42, line) * sat((L - 0.12) * 2.4));
  }
  let k = A[id].info.y * ground;
  return vec4f(o.c * k, o.a * k);
}
