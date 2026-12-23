// Visible list for the indirect draw and a compact matrix list of the lumps big enough to cast shadows.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<storage, read_write> body : array<Body>;
@group(1) @binding(1) var<storage, read_write> vis : array<u32>;
@group(1) @binding(2) var<storage, read_write> args : array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> inst : array<vec4f>;
@group(1) @binding(4) var<storage, read_write> casting : array<atomic<u32>>;   // instances written, the shadow map reads it as its draw count

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; let b = body[i];
  if (b.r <= 0.0) { return; }
  let variant = i % 3u;
  let k = atomicAdd(&args[15u + variant * 5u + 1u], 1u);
  vis[variant * 12288u + k] = i;
  if (b.r > 0.022) {
    let c = atomicAdd(&args[50u], 1u);
    if (c < 4096u) {
      atomicMax(&casting[0], c + 1u);
      let x = quatRotate(b.q, vec3f(b.r, 0.0, 0.0)); let y = quatRotate(b.q, vec3f(0.0, b.r, 0.0)); let z = quatRotate(b.q, vec3f(0.0, 0.0, b.r));
      inst[c * 3u] = vec4f(x.x, y.x, z.x, b.p.x);
      inst[c * 3u + 1u] = vec4f(x.y, y.y, z.y, b.p.y);
      inst[c * 3u + 2u] = vec4f(x.z, y.z, z.z, b.p.z);
    }
  }
}
