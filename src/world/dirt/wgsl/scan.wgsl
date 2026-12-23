// Builds the list of 16x16 texel tiles that need work this frame. A quiet field costs this scan and nothing else.
#include <frame>
#include <common>
#include <dirt.shared>

struct Stamp { a : vec4f, b : vec4f, c : vec4f, d : vec4f };
@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<uniform> stamps : array<Stamp, 32>;
@group(1) @binding(2) var<storage, read_write> tileUntil : array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> list : array<u32>;
@group(1) @binding(4) var<storage, read_write> args : array<atomic<u32>>;

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let t = id.x; let c = vec2i(i32(t % 64u), i32(t / 64u));
  let lo = vec2f(c) * 0.75 + DORIGIN; let hi = lo + 0.75;
  for (var k = 0u; k < P.stampCount; k++) {
    let s = stamps[k];
    let e = select(s.a.xy, s.b.xy, u32(s.b.z) == 1u || u32(s.b.z) == 2u);
    let reach = s.a.z * 2.7;
    let mn = min(s.a.xy, e) - reach; let mx = max(s.a.xy, e) + reach;
    if (all(hi > mn) && all(lo < mx)) { atomicMax(&tileUntil[t], P.timeMs + 45000u); break; }
  }
  var on = false;
  for (var j = -1; j <= 1; j++) { for (var i = -1; i <= 1; i++) {
    let n = c + vec2i(i, j);
    if (any(n < vec2i(0)) || any(n > vec2i(63))) { continue; }
    if (atomicLoad(&tileUntil[u32(n.y * 64 + n.x)]) > P.timeMs) { on = true; }
  } }
  if (on) { let k = atomicAdd(&args[0], 1u); list[k] = t; }
}
