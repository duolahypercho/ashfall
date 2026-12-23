// Clod ground contact, friction, rolling, sleeping, breaking and retirement.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Grit { p : vec3f, size : f32, v : vec3f, vol : f32, prev : vec3f, age : f32, rest : f32, heat : f32, damp : f32, spin : f32 };
struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<storage, read_write> body : array<Body>;
@group(1) @binding(2) var<storage, read_write> out : array<vec4f>;
@group(1) @binding(3) var<storage, read_write> grit : array<Grit>;
@group(1) @binding(4) var<storage, read_write> dep : array<atomic<u32>>;
@group(1) @binding(5) var<storage, read_write> tileUntil : array<atomic<u32>>;

#include "deposit.wgsl"
#include "particle.wgsl"

// prevP/prevQ must hold the state of last frame, not of the previous substep
@compute @workgroup_size(64) fn snapshot(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x;
  if (body[i].r <= 0.0) { return; }
  body[i].prevP = vec4f(body[i].p, body[i].r);
  body[i].prevQ = body[i].q;
}

@compute @workgroup_size(64) fn finish(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; var b = body[i];
  if (b.r <= 0.0) { return; }
  let dt = P.dt;
  if (dt <= 1e-6) { return; }
  let o = out[i];
  let r = rnd4(i, 61u);
  b.heat *= exp(-dt * 0.55);
  if (b.kind > 0.5 && (b.sleep > 0.45 || b.age > 0.0)) { b.age += dt; }
  if (b.sleep <= 0.45) {
    var p = o.xyz;
    let vIn = b.v;
    var v = (p - b.p) / dt;
    var contact = o.w > 0.0;
    var impact = length(v - vIn);
    let h = heightAt(p.xz);
    let rest = b.r * 0.62;                                  // lumps sit slightly embedded in the soil
    var n = vec3f(0.0, 1.0, 0.0);
    if (p.y < h + rest) {
      n = heightNormal(p.xz);
      p.y = h + rest;
      contact = true;
      let vn = dot(v, n);
      if (vn < 0.0) {
        impact = max(impact, -vn);
        let tang = v - n * vn;
        let tl = length(tang);
        let keep = max(0.0, tl - 0.75 * (-vn) - 1.1 * dt) / max(tl, 1e-5);
        v = tang * keep - n * min(vn, 0.0) * select(0.0, 0.22, vn < -1.2);
      }
      let out_ = dot(v, n);
      if (out_ > 1.4 && dot(vIn, n) < 1.4) { v -= n * (out_ - 1.4); }
      // gravity pulls along slopes; steep crater walls let lumps roll to the bottom
      let downhill = vec3f(0.0, -9.81, 0.0) + n * 9.81 * n.y;
      if (length(downhill) > 4.4) { v += downhill * dt * 0.55; }
    }
    if (o.w > 0.0) { v *= 1.0 / (1.0 + dt * 5.0); }          // friction inside a pile
    let hit = bodyPush(p, v, b.r);
    if (hit.flag > 0.0) { p = hit.p; v = hit.v; b.sleep = 0.0; }
    let sp = length(v);
    if (sp > 14.0 && b.kind < 1.5) { v *= 14.0 / sp; }
    if (contact && b.kind > 1.5) { b.kind = 1.0; v *= 0.35; }
    if (contact) {
      // rolling: spin follows the slide velocity
      let roll = cross(n, v) / max(b.r, 0.01);
      b.w = mix(b.w, roll, sat(dt * 18.0));
    }
    let wl = length(b.w);
    if (wl > 30.0) { b.w *= 30.0 / wl; }
    b.q = normalize(b.q + 0.5 * dt * quatMul(vec4f(b.w, 0.0), b.q));
    b.p = p; b.v = v;
    if (contact && length(v) < 0.16) { b.sleep += dt; } else { b.sleep = max(0.0, b.sleep - dt * 2.0); }
    if (b.sleep > 0.45) { b.v = vec3f(0.0); b.w = vec3f(b.p.y - heightAt(b.p.xz), 0.0, 0.0); }
    // hard landings split a lump: half its volume leaves as chips
    if (impact > 4.2 && b.r > 0.022 && b.kind > 0.5) {
      b.r *= 0.7; b.vol *= 0.5;
      for (var k = 0u; k < 3u; k++) {
        let q = rnd4(i * 8u + k, P.frameIdx);
        let slot = 98304u + (i * 8u + k) % 32768u;
        var g : Grit;
        g.p = p + (q.xyz - 0.5) * b.r;
        g.v = v * 0.5 + (q.xyz - vec3f(0.5, 0.1, 0.5)) * vec3f(2.6, 1.8, 2.6);
        g.size = 0.005 + q.w * 0.008;
        g.vol = b.vol / 3.0 + select(0.0, grit[slot].vol, grit[slot].size > 0.0);
        g.prev = p; g.damp = 0.8; g.heat = b.heat; g.spin = q.x * 6.0;
        grit[slot] = g;
      }
      b.vol = 0.0;
    }
  }
  var life = 9.0 + r.x * 16.0;
  if (b.p.z > 0.15 && b.p.z < 2.0 && abs(b.p.x) < 14.0) { life = 0.8 + r.x * 2.0; }     // no drift of lumps in front of the feet
  if (b.kind > 0.5 && b.age > life) {                         // shrink into the ground
    b.r -= dt * 0.022;
    b.p.y -= dt * 0.012;
    if (b.r <= 0.006) { depositVol(b.p.xz, b.vol); b.r = 0.0; b.vol = 0.0; }
  }
  if (abs(b.p.x) > 23.0 || abs(b.p.z) > 23.0 || b.p.y < -4.0) { b.r = 0.0; b.vol = 0.0; }
  body[i] = b;
}
