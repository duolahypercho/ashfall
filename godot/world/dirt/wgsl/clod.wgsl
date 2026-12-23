// Clods: position-based dynamics with a hashed grid. Per substep: predict -> grid -> solve (Jacobi) -> finish.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Grit { p : vec3f, size : f32, v : vec3f, vol : f32, prev : vec3f, age : f32, rest : f32, heat : f32, damp : f32, spin : f32 };
struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

const N : u32 = 12288u;
const CELLS : u32 = 32768u;
const SLOTS : u32 = 8u;
const GSIZE : f32 = 0.085;     // at least the largest clod diameter

fn cellHash(c : vec3i) -> u32 { return (u32(c.x * 73856093) ^ u32(c.y * 19349663) ^ u32(c.z * 83492791)) % CELLS; }

@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<storage, read_write> body : array<Body>;
@group(1) @binding(2) var<storage, read_write> pred : array<vec4f>;
@group(1) @binding(3) var<storage, read_write> out : array<vec4f>;
@group(1) @binding(4) var<storage, read_write> cellCount : array<atomic<u32>>;
@group(1) @binding(5) var<storage, read_write> cellItems : array<u32>;
@group(1) @binding(6) var<storage, read_write> wake : array<atomic<u32>>;
@group(1) @binding(7) var<storage, read_write> busy : array<atomic<u32>>;    // the draw arguments; word 51 counts lumps that need the solver

#include "particle.wgsl"

fn asleep(b : Body) -> bool { return b.sleep > 0.45; }

override SECOND : bool = false;      // one-shot impulses must not be applied again in the second substep

// w of pred carries the radius so neighbours need only one buffer
@compute @workgroup_size(64) fn predict(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; var b = body[i];
  if (b.r <= 0.0) { pred[i] = vec4f(0.0, -100.0, 0.0, 0.0); return; }
  let dt = P.dt;
  if (dt <= 1e-6) { pred[i] = vec4f(b.p, b.r); return; }
  if (!SECOND && (b.kind > 0.5 || !asleep(b))) { atomicAdd(&busy[51], 1u); }
  var fo = applyForces(b.p, b.v, i, dt, 1.0);
  let splash = b.kind > 1.5;
  if (splash) { fo.flag = 0.0; fo.v = b.v; }
  if (SECOND && fo.flag == 1.0) { fo.flag = 0.0; fo.v = b.v; }
  var disturbed = fo.flag > 0.0 || atomicExchange(&wake[i], 0u) > 0u;
  if (asleep(b)) {
    // b.w holds the height above ground at the moment of falling asleep
    if (b.p.y - heightAt(b.p.xz) > b.w.x + 0.02) { disturbed = true; }
    let hit = bodyPush(b.p, b.v, b.r);
    if (hit.flag > 0.0) { disturbed = true; }
    if (!disturbed) { pred[i] = vec4f(b.p, b.r); return; }
    b.w = vec3f(0.0); b.sleep = 0.0;
    if (!SECOND && b.kind <= 0.5) { atomicAdd(&busy[51], 1u); }
  }
  if (fo.flag > 0.0) { b.sleep = 0.0; }
  b.v = fo.v;
  if (splash) { b.v.y -= select(SPLASH_G.x, SPLASH_G.y, b.v.y > 0.0) * dt; b.v = vec3f(b.v.x * exp(-dt * 1.5), b.v.y, b.v.z * exp(-dt * 1.5)); }
  else {
    if (fo.flag < 2.0) { b.v.y -= 9.81 * dt; }
    b.v /= 1.0 + length(b.v) * dt * 0.012 / b.r * 0.6;      // light lumps feel the air a little more
  }
  body[i] = b;
  pred[i] = vec4f(b.p + b.v * dt, b.r);
}

@compute @workgroup_size(64) fn clear(@builtin(global_invocation_id) id : vec3u) { atomicStore(&cellCount[id.x], 0u); }

@compute @workgroup_size(64) fn grid(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; let p = pred[i];
  if (p.w <= 0.0) { return; }
  let h = cellHash(vec3i(floor(p.xyz / GSIZE)));
  let k = atomicAdd(&cellCount[h], 1u);
  if (k < SLOTS) { cellItems[h * SLOTS + k] = i; }
}

@compute @workgroup_size(64) fn solve(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; let me = pred[i];
  out[i] = vec4f(me.xyz, 0.0);
  if (me.w <= 0.0) { return; }
  let b = body[i];
  if (asleep(b)) { out[i].w = 1.0; return; }
  var p = me.xyz;
  var corr = vec3f(0.0); var n = 0.0;
  let speed = length(b.v);
  let lo = vec3i(floor(me.xyz / GSIZE - 0.5));
  for (var k = 0; k < 8; k++) {
    let h = cellHash(lo + vec3i(k & 1, (k >> 1) & 1, (k >> 2) & 1));
    let count = min(atomicLoad(&cellCount[h]), SLOTS);
    for (var s = 0u; s < count; s++) {
      let j = cellItems[h * SLOTS + s];
      if (j == i) { continue; }
      let o = pred[j];
      var d = me.xyz - o.xyz; var l = length(d); let reach = (me.w + o.w) * 0.92;
      if (l >= reach) { continue; }
      if (l < 1e-5) { d = vec3f(f32(i > j) * 2.0 - 1.0, 0.5, 0.0); l = length(d); }
      let mj = o.w * o.w * o.w; let mi = me.w * me.w * me.w;
      corr += d / l * (reach - l) * (mj / (mi + mj));
      n += 1.0;
      if (speed > 0.35) { atomicStore(&wake[j], 1u); }
    }
  }
  if (n > 0.0) {
    var c = corr / max(1.0, n * 0.6);
    let cl = length(c);
    let cap = me.w * 0.45;                                // bounded correction keeps deep overlaps from exploding
    if (cl > cap) { c *= cap / cl; }
    p += c;
  }
  out[i] = vec4f(p, min(n, 1.0));
}
