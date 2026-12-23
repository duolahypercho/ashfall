// Broken plates, coins and jade shards: instanced meshes placed by the CPU (pieces.gd), lit like the other debris.
#include <frame>
#include <common>
#include <dirt.colors>
#include <screenlight>
#include <vsm 2>
#include <gi 3>
#include "lit.wgsl"

struct Ground { stage : vec4f };  // x arena, y heat remaining in broken slabs
@group(1) @binding(0) var<storage, read> mesh : array<vec4f>;      // xyz, w: 0 top face, 1 sides and underside
@group(1) @binding(1) var<storage, read> rows : array<vec4f>;      // 3 per instance, row-major 3x4
@group(1) @binding(2) var<storage, read> look : array<vec4f>;      // x kind (0 plate 1 coin 2 shard), y heat, z seed, w size. Coins: y thrown at, z height, w speed
@group(1) @binding(3) var<uniform> ground : Ground;
@group(1) @binding(4) var<storage, read> was : array<vec4f>;

struct VOut {
  @builtin(position) pos : vec4f,
  @location(0) world : vec3f,
  @location(1) local : vec4f,
  @location(2) @interpolate(flat) look : vec4f,
};

fn row(ii : u32, p : vec4f) -> vec3f { return vec3f(dot(rows[ii * 3u], p), dot(rows[ii * 3u + 1u], p), dot(rows[ii * 3u + 2u], p)); }

// Height of a coin above where it will lie, `age` seconds after it was thrown from h0 with vertical speed v: one fall, one small bounce.
fn fallen(h0 : f32, v : f32, age : f32) -> f32 {
  let t1 = (v + sqrt(max(v * v + 19.62 * h0, 0.0))) / 9.81;
  if (age < t1) { return max(h0 + v * age - 4.905 * age * age, 0.0); }
  let tb = age - t1; let vb = 0.24 * (9.81 * t1 - v);
  return max(vb * tb - 4.905 * tb * tb, 0.0);
}

// A vertex at game time `time`. Coins fly by themselves (look = kind, thrown at, from height, speed), everything else is where its rows say.
fn place(vi : u32, ii : u32, time : f32) -> vec3f {
  let m = mesh[vi]; let l = look[ii];
  var p = m.xyz; var lift = 0.0;
  if (u32(l.x) == 1u) {
    let age = max(time - l.y, 0.0);
    lift = fallen(l.z, l.w, age);
    // tumbling while airborne
    let a = min(lift * 6.0, 1.0) * (age * 17.0 + f32(ii) * 2.4);
    p = vec3f(p.x, p.y * cos(a) - p.z * sin(a), p.y * sin(a) + p.z * cos(a));
  }
  return row(ii, vec4f(p, 1.0)) + vec3f(0.0, lift, 0.0);
}

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut {
  let w = place(vi, ii, frame.time.x);
  var o : VOut;
  o.pos = frame.viewProj * vec4f(w, 1.0);
  o.world = w; o.local = mesh[vi]; o.look = look[ii];
  return o;
}

// ---- motion vectors: uv now minus uv before. was[] holds last frame's rows of what the CPU moves.
struct MOut { @builtin(position) pos : vec4f, @location(0) now : vec4f, @location(1) was : vec4f };

@vertex fn mv(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> MOut {
  let w = place(vi, ii, frame.time.x);
  var b : vec3f;
  if (u32(look[ii].x) == 1u) { b = place(vi, ii, frame.time.x - frame.time.y); }
  else { let p = vec4f(mesh[vi].xyz, 1.0); b = vec3f(dot(was[ii * 3u], p), dot(was[ii * 3u + 1u], p), dot(was[ii * 3u + 2u], p)); }
  var o : MOut;
  if (distance(w, b) < 0.001) { o.pos = vec4f(0.0, 0.0, 0.0, 1.0); return o; }
  o.pos = frame.viewProj * vec4f(w, 1.0);
  o.now = frame.viewProjNJ * vec4f(w, 1.0);
  o.was = frame.prevViewProjNJ * vec4f(b, 1.0);
  return o;
}
@fragment fn fsMotion(i : MOut) -> @location(0) vec4f { return vec4f(ndcToUv(i.now.xy / i.now.w) - ndcToUv(i.was.xy / i.was.w), 1.0, 0.0); }

@fragment fn fs(i : VOut) -> @location(0) vec4f {
  var N = flatNormal(i.world);
  let kind = u32(i.look.x);
  // a coin's look carries its flight instead of seed and size
  let seed = i.look.z; let size = select(i.look.w, 0.06, kind == 1u);
  let second = ground.stage.x > 0.5;
  if (kind == 1u) {                                                  // coin
    let ring = smoothstep(0.62, 0.7, length(i.local.xz)) - smoothstep(0.82, 0.9, length(i.local.xz));
    let gold = vec3f(1.0, 0.66, 0.2) * (0.75 + 0.35 * ring);
    let V = normalize(frame.camPos.xyz - i.world); let H = normalize(frame.sunDir.xyz + V);
    var col = light(i.world, i.pos.xy, size, gold * 0.35, N, 0.28, 0.0).rgb;
    // metal: tinted reflection of the sun and of the surroundings, a little glint of its own so a drift reads as gold
    col += gold * (frame.sunColor.rgb * pow(sat(dot(N, H)), 40.0) * 0.5 + giProbe(i.world, reflect(-V, N)) * INV_PI * 0.9 + 0.06);
    return vec4f(col, 1.0);
  }
  if (kind == 2u) {                                                  // jade shard
    let jade = mix(vec3f(0.05, 0.36, 0.24), vec3f(0.35, 0.75, 0.58), sat(i.local.y * 0.6 + vnoise2(i.local.xz * 5.0 + seed) - 0.2));
    let V = normalize(frame.camPos.xyz - i.world);
    var col = light(i.world, i.pos.xy, size, jade, N, 0.2, 0.0).rgb;
    col += jade * (0.12 + 0.5 * pow(1.0 - sat(dot(N, V)), 3.0));
    return vec4f(col, 1.0);
  }
  // a slab of the crust: the same baked soil as the floor on top, fresh damp soil on the broken faces
  let q = i.local.xz * size * 9.0 + seed * 7.0;
  let grain = vnoise2(q * 2.3) * 0.55 + vnoise2(q * 7.0) * 0.3 + vnoise2(q * 19.0) * 0.15;
  let fine = smoothstep(0.045, 0.0, voronoi2(q * 1.3 + vnoise2(q * 4.0)).y);
  let bump = vec3f(vnoise2(q * 5.0) - 0.5, 0.0, vnoise2(q * 5.0 + 31.0) - 0.5) + vec3f(vnoise2(q * 14.0) - 0.5, 0.0, vnoise2(q * 14.0 + 11.0) - 0.5) * 0.6;
  N = normalize(N + bump * 0.5);
  var albedo : vec3f; var rough = 0.92;
  if (i.local.w < 0.5) { albedo = mix(SOIL_DRY * 0.5, SOIL_DRY * 0.95, sat(grain * 1.6 - 0.3)) * (1.0 - fine * 0.5); }
  else { albedo = mix(SOIL_DAMP, SOIL_DRY * 0.45, grain * grain); }
  // still-hot slabs: thin seams on the broken faces, not a glowing plate
  var glow = i.look.y * ground.stage.y * 0.4 * smoothstep(0.68, 0.85, grain) * f32(i.local.w > 0.5);
  if (second) {
    albedo = vec3f(0.02, 0.019, 0.026) * (0.6 + 1.6 * grain); rough = select(0.22, 0.6, i.local.w > 0.5);
    glow = max(glow, f32(i.local.w > 0.5) * sat(vnoise2(q * 0.9) * 2.4 - 1.5));
  }
  return light(i.world, i.pos.xy, size * 0.3, albedo, N, rough, glow);
}
