// Fills this frame's ring-buffer slots from the emitter list. CLASS picks grit (0), clods (1) or rocks (2).
#include <frame>
#include <common>
#include <dirt.shared>

struct Grit { p : vec3f, size : f32, v : vec3f, vol : f32, prev : vec3f, age : f32, rest : f32, heat : f32, damp : f32, spin : f32 };
struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<uniform> emitters : array<Emit, 64>;
@group(1) @binding(2) var<storage, read_write> budget : array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> grit : array<Grit>;
@group(1) @binding(4) var<storage, read_write> body : array<Body>;

#include <dirt.particle>

fn find(k : u32) -> i32 {
  for (var e = 0; e < 64; e++) { let n = emitters[e].n; if (k >= n.x && k < n.x + n.y) { return e; } }
  return -1;
}
fn ejectaVol(e : Emit) -> f32 {
  if (e.n.w >= 32u) { return 0.0; }
  let cut = f32(atomicLoad(&budget[e.n.w * 3u])); let back = f32(atomicLoad(&budget[e.n.w * 3u + 1u]));
  return max(cut - back, 0.0) * 1e-7 * e.e.x;
}

@compute @workgroup_size(64) fn spawnGrit(@builtin(global_invocation_id) id : vec3u) {
  let k = id.x; if (k >= P.gritTotal) { return; }
  let ei = find(k); if (ei < 0) { return; }
  let e = emitters[ei];
  let slot = (P.gritCursor + k) % 98304u;
  let r = rnd4(k + P.gritCursor, P.frameIdx); let r2 = rnd4(k + P.gritCursor, P.frameIdx + 7919u);
  let s = emitSpawn(e, r, r2);
  var g : Grit;
  g.p = s.p; g.v = s.v * (0.85 + 0.3 * r2.w);
  g.size = 0.0035 + 0.0085 * r2.z * r2.z * r2.z;
  g.vol = ejectaVol(e);
  g.prev = s.p - s.v * P.dt * 0.5; g.age = 0.0;
  g.rest = 0.0; g.heat = e.e.y * sat(r.w * 3.0 - 2.1); g.damp = e.e.z * (0.4 + r2.x * 0.8); g.spin = r2.y * TAU;
  let old = grit[slot];
  if (old.size > 0.0) { g.vol += old.vol; }                 // never lose material to the ring
  grit[slot] = g;
}

@compute @workgroup_size(64) fn spawnClod(@builtin(global_invocation_id) id : vec3u) {
  let k = id.x; if (k >= P.clodTotal) { return; }
  let ei = find(k); if (ei < 0) { return; }
  let e = emitters[ei];
  let slot = 3072u + (P.clodCursor + k) % 9216u;
  let r = rnd4(k + P.clodCursor, P.frameIdx + 17u); let r2 = rnd4(k + P.clodCursor, P.frameIdx + 1009u);
  let s = emitSpawn(e, r, r2);
  var b : Body;
  let size = r2.z * r2.z;
  b.r = 0.012 + 0.022 * size;
  b.p = s.p + vec3f(0.0, b.r, 0.0); b.v = s.v * (1.0 - size * 0.22);
  b.vol = ejectaVol(e);
  b.q = normalize(r - 0.5);
  b.w = (rnd4(k, P.frameIdx + 3u).xyz - 0.5) * 22.0; b.sleep = 0.0;
  b.heat = e.e.y * sat(r.w * 3.0 - 2.35); b.damp = e.e.z * (0.3 + r2.x); b.age = 0.0; b.kind = 1.0;
  b.prevP = vec4f(b.p - b.v * P.dt * 0.5, b.r); b.prevQ = b.q;
  let old = body[slot];
  if (old.r > 0.0) { b.vol += old.vol; }
  body[slot] = b;
}

@compute @workgroup_size(16) fn spawnRock(@builtin(global_invocation_id) id : vec3u) {
  let k = id.x; if (k >= P.rockTotal) { return; }
  let ei = find(k); if (ei < 0) { return; }
  let e = emitters[ei];
  let slot = 64u + (P.rockCursor + k) % 320u;
  let r = rnd4(k + P.rockCursor, P.frameIdx + 29u); let r2 = rnd4(k + P.rockCursor, P.frameIdx + 2003u);
  let s = emitSpawn(e, r, r2);
  var b : Body;
  let size = r2.z * r2.z * r2.z;
  b.r = (0.045 + 0.165 * size) * clamp(e.p.w * 0.55, 0.55, 1.15);
  b.p = s.p + vec3f(0.0, b.r * 0.7, 0.0);
  b.v = s.v * (0.82 - size * 0.25);
  b.vol = ejectaVol(e);
  b.q = normalize(r - 0.5);
  b.w = (rnd4(k, P.frameIdx + 5u).xyz - 0.5) * 16.0; b.sleep = 0.0;
  b.heat = e.e.y * sat(r.w * 3.0 - 2.5) * 0.5; b.damp = e.e.z * r2.x; b.age = 0.0; b.kind = 1.0;
  b.prevP = vec4f(b.p - b.v * P.dt * 0.5, b.r); b.prevQ = b.q;
  let old = body[slot];
  if (old.r > 0.0) { b.vol += old.vol; }
  body[slot] = b;
}
