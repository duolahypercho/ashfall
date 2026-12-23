// Resting pebbles, clods and a few rocks already lying on the ground, so the first dash has something to scatter.
#include <frame>
#include <common>
#include <terrain>
#include "shared.wgsl"

struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<storage, read_write> body : array<Body>;

fn yaw(a : f32, tilt : f32) -> vec4f { return normalize(quatMul(vec4f(0.0, sin(a * 0.5), 0.0, cos(a * 0.5)), vec4f(sin(tilt), 0.0, sin(tilt * 0.7), 1.0))); }

@compute @workgroup_size(64) fn clods(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= 3072u) { return; }
  let r = rnd4(i, 101u); let r2 = rnd4(i, 103u);
  // loose clusters read better than a uniform sprinkle
  let cl = rnd4(i / 6u, 107u);
  var xz = vec2f((cl.x - 0.5) * 30.0, (cl.y * cl.y - 0.28) * 13.0) + (r.xy - 0.5) * (0.25 + cl.z * 1.1);
  var b : Body;
  b.r = 0.008 + 0.028 * r.z * r.z * r.z * r.z;
  b.p = vec3f(xz.x, baseHeight(xz) + b.r * 0.55, xz.y);
  b.q = yaw(r.w * TAU, (r2.x - 0.5) * 0.3);
  b.sleep = 1.0; b.w = vec3f(b.r * 0.6, 0.0, 0.0);
  b.damp = r2.y * 0.25;
  b.prevP = vec4f(b.p, b.r); b.prevQ = b.q;
  body[i] = b;
}

@compute @workgroup_size(16) fn rocks(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= 64u) { return; }
  let r = rnd4(i, 201u); let r2 = rnd4(i, 203u);
  var z = -1.9 - r.y * r.y * 6.0;
  if (i % 5u == 0u) { z = 1.7 + r.y * 2.5; }                  // a few small ones in front, never in the fight lane
  let xz = vec2f((r.x - 0.5) * 26.0, z);
  var b : Body;
  b.r = select(0.05 + 0.14 * r.z * r.z, 0.04 + 0.05 * r.z, z > 0.0);
  b.p = vec3f(xz.x, baseHeight(xz) + b.r * 0.42, xz.y);
  b.q = yaw(r.w * TAU, (r2.x - 0.5) * 0.12);
  b.sleep = 1.0; b.v = vec3f(b.r * 0.42, 0.0, 0.0);
  b.prevP = vec4f(b.p, b.r); b.prevQ = b.q;
  body[i] = b;
}
