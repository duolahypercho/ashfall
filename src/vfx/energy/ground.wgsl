// Ground effects that follow the heightfield: shockwave rings and glowing fissures.
#include <frame>
#include <common>
struct Decal { x : f32, z : f32, r0 : f32, r1 : f32, t : f32, seed : f32, kind : f32, pal : f32, intensity : f32, alpha : f32, age : f32, p0 : f32 };
@group(1) @binding(0) var<storage, read> D : array<Decal>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
#include <fx-energy>

const SEG : u32 = 64u;
const RINGS : u32 = 20u;
struct O { @builtin(position) p : vec4f, @location(0) xz : vec2f, @location(1) @interpolate(flat) i : u32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let d = D[ii];
  var kx = array<u32, 6>(0, 1, 0, 0, 1, 1); var ky = array<u32, 6>(0, 0, 1, 1, 0, 1);
  let cell = vi / 6u; let c = vi % 6u;
  let a = f32(cell % SEG + kx[c]) / f32(SEG) * TAU;
  let k = f32(cell / SEG + ky[c]) / f32(RINGS);
  let r = mix(d.r0, d.r1, k);
  let off = vec2f(cos(a), sin(a)) * r;
  let xz = vec2f(d.x, d.z) + off;
  // beyond the simulated field the ground is flat enough at y = 0
  let y = mix(0.0, heightAt(xz), fieldInside(xz));
  var w = vec3f(xz.x, y + 0.035, xz.y);
  w += normalize(frame.camPos.xyz - w) * 0.05;
  var o : O; o.p = frame.viewProj * vec4f(w, 1.0); o.xz = off; o.i = ii;
  return o;
}

fn angDiff(a : f32, b : f32) -> f32 { return (fract((a - b) / TAU + 0.5) - 0.5) * TAU; }

@fragment fn fs(i : O) -> @location(0) vec4f {
  let d = D[i.i]; let pal = i32(d.pal);
  let r = length(i.xz); let a = atan2(i.xz.y, i.xz.x);
  var o = Cel(vec3f(0.0), 0.0);
  if (d.kind < 0.5) {
    // shockwave ring: hard leading edge, dragged streaks behind it
    let k = sat((r - d.r0) / max(d.r1 - d.r0, 0.001));
    let n = nz(vec2f(a / TAU * 5.0 + d.seed, r * 0.25)).r;
    let n2 = nz(vec2f(a / TAU * 11.0, r * 0.12 - d.t * 0.8 + d.seed)).r;
    let brk = step(d.t * 1.2 - 0.25, n);
    let lead = aa(0.88 + (n - 0.5) * 0.1, k, 0.01) * aa(k, 0.97, 0.01);
    over(&o, mix(P_FRINGE[pal], P_MAIN[pal], 0.6) * 0.8, 0.12, sq(smoothstep(0.30, 0.90, k)) * aa(k, 0.90, 0.02) * smoothstep(0.42, 0.66, n2) * (1.0 - d.t) * brk);
    over(&o, mix(P_CORE[pal] * 7.0, P_MAIN[pal] * 2.2, sat(d.t * 1.7)) * d.intensity, 0.9, lead * brk * (1.0 - d.t * d.t));
  } else {
    // fissures: a few main cracks that wander, each with two branches, plus broken plates at the centre
    let R = d.r1;
    if (r > R) { discard; }
    let grow = 1.0 - pow(1.0 - sat(d.age * 7.0), 3.0);
    let wob = (nz(vec2f(r * 0.45 + d.seed, a * 0.16)).a - 0.5) * 0.55 + (nz(vec2f(r * 1.6, d.seed * 3.0)).a - 0.5) * 0.18;
    var best = 9.0;       // distance / width
    var reach = 0.0;
    let n = 7;
    for (var k = 0; k < n; k++) {
      let h = hash33(vec3i(k, i32(d.seed * 811.0), 2));
      let ang = (f32(k) + h.x * 0.7) / f32(n) * TAU;
      let len = R * (0.45 + 0.55 * h.y) * grow;
      for (var br = 0; br < 3; br++) {
        var start = 0.0; var dev = 0.0; var l = len;
        if (br > 0) {
          let h2 = hash33(vec3i(k, br, i32(d.seed * 97.0)));
          start = len * (0.2 + 0.45 * h2.x); dev = select(-0.75, 0.75, br == 1) * (0.6 + 0.6 * h2.y); l = start + len * 0.45 * h2.z;
        }
        if (r < start || r > l) { continue; }
        let along = r - start;
        let off = wob + dev * along / max(r, 0.05);
        let dist = abs(angDiff(a, ang + off)) * max(r, 0.04);
        let wd = 0.036 * (1.0 - r / max(l, 0.01)) * select(1.0, 0.6, br > 0) * (0.5 + R * 0.45);
        let v = dist / max(wd, 1e-4);
        if (v < best) { best = v; reach = r / R; }
      }
    }
    let vor = voronoi2(i.xz * 3.4 + d.seed * 9.0);
    let plates = vor.y / (0.055 * sat(1.0 - r / (R * 0.38 * grow + 0.001)));
    if (r < R * 0.38 * grow && plates < best) { best = plates; reach = r / R; }
    // cooling: white, then the element colour, then dark ember, then only the black scar
    let cool = d.age / max(d.p0, 0.01) + reach * 0.35;
    var c = P_CORE[pal] * 7.0;
    c = mix(c, P_HOT[pal] * 3.5, sat(cool * 7.0));
    c = mix(c, P_MAIN[pal] * 1.8, sat(cool * 3.0 - 0.4));
    c = mix(c, P_FRINGE[pal] * 0.35, sat(cool * 2.2 - 0.9));
    let glow = 1.0 - sat(cool * 1.5 - 0.6);
    over(&o, vec3f(0.004, 0.002, 0.001), 0.7, aa(best, 2.6, 0.5));
    over(&o, c * d.intensity, 0.92 * glow, aa(best, 1.0, 0.2) * sat(glow * 2.0));
    over(&o, P_MAIN[pal] * 0.35 * glow * sq(sat(1.0 - best / 6.0)), 0.0, 1.0);
  }
  return vec4f(o.c * d.alpha, o.a * d.alpha);
}
