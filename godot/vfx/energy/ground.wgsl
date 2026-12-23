// Ground effects that follow the heightfield: shockwave rings, glowing fissures, frost fields and burning ground.
#include <frame>
#include <common>
// a: x, z, r0, radius   b: birth, life, seed, kind   c: pal, intensity, seconds of glow, 0
struct Decal { a : vec4f, b : vec4f, c : vec4f };
@group(1) @binding(0) var<storage, read> D : array<Decal>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

override SEG : u32 = 48u;
override RINGS : u32 = 14u;
struct O { @builtin(position) p : vec4f, @location(0) xz : vec2f, @location(1) @interpolate(flat) i : u32, @location(2) @interpolate(flat) r : vec2f, @location(3) @interpolate(flat) age : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let d = D[ii];
  var o : O; o.p = vec4f(3.0, 3.0, 0.5, 1.0); o.i = ii; o.xz = vec2f(0.0); o.r = vec2f(0.0); o.age = 0.0;
  let age = frame.time.x - d.b.x;
  if (age < 0.0 || age >= d.b.y) { return o; }
  let t = age / d.b.y;
  var r0 = 0.0; var r1 = d.a.w;
  if (d.b.w < 0.5) {
    r1 = d.a.z + (d.a.w - d.a.z) * (1.0 - pow(1.0 - t, 3.0));
    r0 = r1 * (0.55 + 0.35 * t);
  }
  let a = f32(vi % (SEG + 1u)) / f32(SEG) * TAU;
  let k = f32(vi / (SEG + 1u)) / f32(RINGS);
  let off = vec2f(cos(a), sin(a)) * mix(r0, r1, k);
  let xz = d.a.xy + off;
  // beyond the simulated field the ground is flat enough at y = 0
  let y = mix(0.0, heightAt(xz), fieldInside(xz));
  var w = vec3f(xz.x, y + 0.035, xz.y);
  w += normalize(frame.camPos.xyz - w) * 0.05;
  o.p = frame.viewProj * vec4f(w, 1.0); o.xz = off; o.r = vec2f(r0, r1); o.age = age;
  return o;
}

fn angDiff(a : f32, b : f32) -> f32 { return (fract((a - b) / TAU + 0.5) - 0.5) * TAU; }

@fragment fn fs(i : O) -> @location(0) vec4f {
  let d = D[i.i]; let P = i32(d.c.x); let seed = d.b.z; let kind = d.b.w;
  let t = sat(i.age / d.b.y); let intensity = d.c.y;
  let r = length(i.xz); let a = atan2(i.xz.y, i.xz.x);
  var o = Cel(vec3f(0.0), 0.0);
  var alpha = 1.0;
  if (kind < 0.5) {
    // shockwave ring: hard leading edge, dragged streaks behind it
    let k = sat((r - i.r.x) / max(i.r.y - i.r.x, 0.001));
    let n = nz(vec2f(a / TAU * 5.0 + seed, r * 0.25)).r;
    let n2 = nz(vec2f(a / TAU * 11.0, r * 0.12 - t * 0.8 + seed)).r;
    let brk = step(t * 1.2 - 0.25, n);
    let lead = aa(0.88 + (n - 0.5) * 0.1, k, 0.01) * aa(k, 0.97, 0.01);
    over(&o, mix(PAL[P].fringe.rgb, PAL[P].main.rgb, 0.6) * 0.8, 0.12, sq(smoothstep(0.30, 0.90, k)) * aa(k, 0.90, 0.02) * smoothstep(0.42, 0.66, n2) * (1.0 - t) * brk);
    over(&o, mix(PAL[P].core.rgb * 5.0, PAL[P].main.rgb * 2.0, sat(t * 1.7)) * intensity, 0.9, lead * brk * (1.0 - t * t));
  } else if (kind < 1.5) {
    // fissures: a few main cracks that wander, each with two branches, plus broken plates at the centre
    let R = i.r.y;
    if (r > R) { discard; }
    alpha = min(1.0, (1.0 - t) * 3.0);
    let grow = 1.0 - pow(1.0 - sat(i.age * 7.0), 3.0);
    let wob = (nz(vec2f(r * 0.45 + seed, a * 0.16)).a - 0.5) * 0.55 + (nz(vec2f(r * 1.6, seed * 3.0)).a - 0.5) * 0.18;
    var best = 9.0; var reach = 0.0;
    for (var k = 0; k < 7; k++) {
      let h = hash33(vec3i(k, i32(seed * 811.0), 2));
      let ang = (f32(k) + h.x * 0.7) / 7.0 * TAU;
      let len = R * (0.45 + 0.55 * h.y) * grow;
      for (var br = 0; br < 3; br++) {
        var start = 0.0; var dev = 0.0; var l = len;
        if (br > 0) {
          let h2 = hash33(vec3i(k, br, i32(seed * 97.0)));
          start = len * (0.2 + 0.45 * h2.x); dev = select(-0.75, 0.75, br == 1) * (0.6 + 0.6 * h2.y); l = start + len * 0.45 * h2.z;
        }
        if (r < start || r > l) { continue; }
        let off = wob + dev * (r - start) / max(r, 0.05);
        let dist = abs(angDiff(a, ang + off)) * max(r, 0.04);
        let wd = 0.036 * (1.0 - r / max(l, 0.01)) * select(1.0, 0.6, br > 0) * (0.5 + R * 0.45);
        let v = dist / max(wd, 1e-4);
        if (v < best) { best = v; reach = r / R; }
      }
    }
    let vor = voronoi2(i.xz * 3.4 + seed * 9.0);
    let plates = vor.y / (0.055 * sat(1.0 - r / (R * 0.38 * grow + 0.001)));
    if (r < R * 0.38 * grow && plates < best) { best = plates; reach = r / R; }
    // cooling: white, then the element colour, then dark ember, then only the black scar.
    // gozan's cracks stay amber for as long as they glow.
    let cool = i.age / max(d.c.z, 0.01) + reach * 0.35;
    var c = PAL[P].core.rgb * 5.0;
    c = mix(c, PAL[P].hot.rgb * 3.2, sat(cool * 7.0));
    c = mix(c, PAL[P].main.rgb * 1.7, sat(cool * 3.0 - 0.4));
    c = mix(c, PAL[P].fringe.rgb * 0.35, sat(cool * 2.2 - 0.9));
    if (styleOf(P) == 2) { c = PAL[P].ember.rgb * mix(5.0, 1.4, sat(cool)); }
    let glow = (1.0 - sat(cool * 1.5 - 0.6)) * step(0.001, intensity);
    over(&o, vec3f(0.004, 0.002, 0.001), 0.7, aa(best, 2.6, 0.5));
    over(&o, c * intensity, 0.92 * glow, aa(best, 1.0, 0.2) * sat(glow * 2.0));
    over(&o, PAL[P].main.rgb * 0.3 * glow * sq(sat(1.0 - best / 6.0)), 0.0, 1.0);
  } else if (kind < 2.5) {
    // frost field: a plate of ice with a jagged border, cell ridges and six-fold glints
    let R = i.r.y;
    let grow = 1.0 - pow(1.0 - sat(i.age * 3.5), 3.0);
    let edge = R * grow * (0.86 + 0.14 * nz(vec2f(a / TAU * 6.0 + seed, 0.3)).a + 0.08 * abs(fract(a / TAU * 23.0) - 0.5));
    if (r > edge) { discard; }
    alpha = 1.0 - smoothstep(0.8, 1.0, t);
    let v = voronoi2(i.xz * 2.6 + seed * 9.0);
    let n = nz(i.xz * 0.22 + seed).g;
    over(&o, mix(PAL[P].deep.rgb * 2.2, PAL[P].main.rgb * 0.55, sat(n * 1.6 - 0.3 + v.z * 0.35)), 0.62, 1.0);
    over(&o, PAL[P].hot.rgb * 1.5 * intensity, 0.9, aa(v.y, 0.045, 0.012));
    over(&o, PAL[P].core.rgb * 2.6, 1.0, aa(v.y, 0.014, 0.008));
    over(&o, PAL[P].hot.rgb * 2.6, 0.95, aa(edge - 0.09, r, 0.02));
    let gl = hash21(vec2i(floor(i.xz * 7.0)));
    over(&o, PAL[P].core.rgb * 6.0, 1.0, step(0.985, gl) * step(0.6, sin(frame.time.x * 7.0 + gl * 90.0)));
  } else if (kind > 3.5) {
    // lava ring: a molten channel broken by black crust, the lane inside stays
    let R = i.r.y;
    let grow = 1.0 - pow(1.0 - sat(i.age * 2.2), 3.0);
    let n = nz(i.xz * 0.19 + seed).r - 0.5;
    let ring = abs(length(i.xz * vec2f(1.0, 1.75)) - R * 0.86 * grow - n * 0.8);
    let width = 0.42 + n * 0.3;
    if (ring > width + 0.5) { discard; }
    alpha = 1.0 - smoothstep(0.75, 1.0, t);
    let v = voronoi2(i.xz * 2.3 + seed * 5.0 + vec2f(frame.time.x * 0.12, 0.0));
    let flow = nz(i.xz * 0.45 - vec2f(frame.time.x * 0.2, 0.0)).g;
    over(&o, vec3f(0.006, 0.002, 0.001), 0.7, aa(ring, width + 0.3, 0.3));
    let molten = aa(ring, width, 0.05);
    over(&o, PAL[P].fringe.rgb * 1.8, 1.0, molten);
    over(&o, PAL[P].main.rgb * 1.4, 0.0, sq(sat(1.0 - abs(ring - width) / 0.3)));      // light spilling over the lips of the crack
    over(&o, PAL[P].main.rgb * 3.0, 1.0, molten * aa(0.42, flow, 0.04));
    over(&o, PAL[P].hot.rgb * 4.0, 1.0, molten * aa(v.y, 0.09, 0.03));
    over(&o, vec3f(0.012, 0.004, 0.002), 0.95, molten * aa(0.2, v.y, 0.03) * aa(flow, 0.46, 0.05));
    over(&o, PAL[P].main.rgb * 0.5 * sq(sat(1.0 - (ring - width) / 0.5)), 0.0, 1.0 - molten);
  } else {
    // burning ground: broken patches of flame over a black scorch, shrinking as it dies
    let R = i.r.y;
    let n = nz(i.xz * 0.32 + vec2f(seed, -frame.time.x * 0.35)).r;
    let n2 = nz(i.xz * 0.8 + vec2f(seed, -frame.time.x * 0.9)).g;
    let fall = 1.0 - r / R + (n - 0.5) * 0.9;
    if (fall < 0.0) { discard; }
    alpha = 1.0 - smoothstep(0.85, 1.0, t);
    let heat = (n2 * 0.9 + fall * 0.6) * (1.0 - smoothstep(0.55, 1.0, t));
    over(&o, PAL[P].deep.rgb * 0.3, 0.82, aa(0.02, fall, 0.03));
    over(&o, PAL[P].fringe.rgb * 1.6, 0.9, aa(0.72, heat, 0.03));
    over(&o, PAL[P].main.rgb * 2.6 * intensity, 0.95, aa(0.86, heat, 0.03));
    over(&o, PAL[P].hot.rgb * 3.8 * intensity, 1.0, aa(1.0, heat, 0.02));
  }
  if (textureLoad(normalTex, vec2i(i.p.xy), 0).a > 0.5) { alpha *= 0.15; }      // a mark on the ground never paints a leg
  return vec4f(o.c * alpha, o.a * alpha);
}
