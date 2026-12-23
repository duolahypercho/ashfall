// Grit: 4-14 mm chips. Ballistic with quadratic drag, bounce, then they rest and hand their volume back to the ground.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Grit {
  p : vec3f, size : f32,       // size = half extent, 0 = dead
  v : vec3f, vol : f32,        // represented volume (m^3)
  prev : vec3f, age : f32,
  rest : f32, heat : f32, damp : f32, spin : f32,
};
@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<storage, read_write> grit : array<Grit>;
@group(1) @binding(2) var<storage, read_write> vis : array<u32>;
@group(1) @binding(3) var<storage, read_write> args : array<atomic<u32>>;
@group(1) @binding(4) var<storage, read_write> dep : array<atomic<u32>>;
@group(1) @binding(5) var<storage, read_write> tileUntil : array<atomic<u32>>;

#include "deposit.wgsl"
#include "particle.wgsl"

const CAP : u32 = 131072u;

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  // Clod fragments can land anywhere in the reserve. Visit the regular
  // ring from newest to oldest, retaining physical ids for physics and RNG.
  const RING = 98304u;
  const RESERVED = CAP - RING;
  var i = RING + id.x;
  if (id.x >= RESERVED) {
    let back = id.x - RESERVED + 1u;
    i = (P.gritCursor + P.gritTotal + RING - back) % RING;
  }
  if (grit[i].size <= 0.0) { return; }
  var g = grit[i];
  let dt = P.dt;
  g.prev = g.p;
  if (dt > 1e-6) {
    g.age += dt;
    g.heat *= exp(-dt * 0.8);
    let r = rnd4(i, 5u);
    let splash = g.rest < -0.5;
    var fo = applyForces(g.p, g.v, i, dt, 1.15);
    if (splash) { fo.flag = 0.0; }
    if (fo.flag > 0.0) { g.v = fo.v; g.rest = 0.0; }
    let half = g.size * 0.45;
    if (g.rest > 0.0) {
      g.rest += dt;
      let h = heightAt(g.p.xz);
      if (g.p.y - h > 0.05) { g.rest = 0.0; }
      else { g.p.y = h + half; }
      let b = bodyPush(g.p, g.v, g.size);
      if (b.flag > 0.0 && length(b.v) > 0.5) { g.p = b.p; g.v = b.v; g.rest = 0.0; }
    }
    if (splash) {
      g.v.y -= select(SPLASH_G.x, SPLASH_G.y, g.v.y > 0.0) * dt;
      g.v = vec3f(g.v.x * exp(-dt * 1.5), g.v.y, g.v.z * exp(-dt * 1.5));      // the air holds it back sideways
      g.p += g.v * dt;
      g.spin += dt * 14.0;
      let h = heightAt(g.p.xz) + half;
      if (g.v.y < 0.0 && g.p.y < h) { g.p.y = h; g.v *= 0.12; g.rest = 0.0; }    // lands and stays where it fell
    } else if (g.rest <= 0.0) {
      if (fo.flag < 2.0) { g.v.y -= select(9.81, 19.0, g.v.y < 0.0) * dt; }        // earth comes down hard, it does not drift
      // the shared breeze and its gusts carry what is small and in the air
      g.v += vec3f(P.wind.x - g.v.x, 0.0, P.wind.y - g.v.z) * min(1.0, dt * 0.5);
      // smaller chips have lower terminal speed, so the fine fraction stalls first and the curtain separates by size
      let vt = 5.5 + g.size * 1500.0;
      var sp = length(g.v);
      if (sp > 13.0) { g.v *= 13.0 / sp; sp = 13.0; }
      g.v /= 1.0 + 9.81 * sp * dt / (vt * vt);
      let t = g.age * 9.0 + r.x * 40.0;
      g.v += vec3f(sin(t + g.p.y * 7.0), 0.0, cos(t * 1.3 + g.p.x * 7.0)) * min(sp, 4.0) * dt * 0.5;
      g.p += g.v * dt;
      g.spin += dt * sp * (6.0 + r.y * 8.0);
      let h = heightAt(g.p.xz) + half;
      if (g.p.y < h) {
        let n = heightNormal(g.p.xz);
        g.p.y = h;
        let vn = dot(g.v, n);
        if (vn < 0.0) {
          let tang = g.v - n * vn;
          let tl = length(tang);
          let keep = max(0.0, tl - 0.9 * (-vn) - 2.5 * dt) / max(tl, 1e-5);
          g.v = tang * keep - n * vn * (0.18 + 0.2 * r.z);
        }
        if (length(g.v) < 0.45 && n.y > 0.72) { g.rest = 1e-4; g.v = vec3f(0.0); }
      }
      let b = bodyPush(g.p, g.v, g.size);
      if (b.flag > 0.0) { g.p = b.p; g.v = b.v; }
    }
    let life = 1.2 + r.w * r.w * 7.0;
    var done = abs(g.p.x) > 23.0 || abs(g.p.z) > 23.0 || g.age > 40.0;
    if (g.rest > life || g.age > 14.0) {                  // sink into the ground instead of popping
      g.size *= exp(-dt * 5.0);
      if (g.size < 0.0017) { done = true; }
    }
    if (done) { depositVol(g.p.xz, g.vol); g.size = 0.0; g.vol = 0.0; }
  }
  grit[i] = g;
  if (g.size > 0.0) {
    let variant = i % 3u;
    let k = atomicAdd(&args[variant * 5u + 1u], 1u);
    vis[variant * CAP + k] = i;
  }
}
