// Draws of all solid debris, lit here (there is no material G-buffer). Vertex w = mesh variant, so one indirect draw per variant needs no extra uniform.
#include <frame>
#include <common>
#include <dirt.colors>
#include <screenlight>
#include <vsm 2>
#include <gi 3>

struct Grit { p : vec3f, size : f32, v : vec3f, vol : f32, prev : vec3f, age : f32, rest : f32, heat : f32, damp : f32, spin : f32 };
struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<storage, read> mesh : array<vec4f>;
@group(1) @binding(1) var<storage, read> vis : array<u32>;
@group(1) @binding(2) var<storage, read> grit : array<Grit>;
@group(1) @binding(2) var<storage, read> body : array<Body>;

struct Ground { stage : vec4f };
@group(1) @binding(3) var<uniform> ground : Ground;

struct VOut {
  @builtin(position) pos : vec4f,
  @location(0) world : vec3f,
  @location(1) local : vec3f,
  @location(2) up : vec3f,
  @location(3) @interpolate(flat) look : vec4f,   // x seed, y heat, z damp, w size
};


fn axisAngle(a : vec3f, ang : f32) -> vec4f { return vec4f(a * sin(ang * 0.5), cos(ang * 0.5)); }

// Where a vertex is now and where it was a frame ago. moved = 0 for what lies still: the motion pass then draws nothing for it.
struct Placed { w : vec3f, was : vec3f, local : vec3f, up : vec3f, look : vec4f, moved : f32 };

fn placeGrit(vi : u32, ii : u32) -> Placed {
  let m = mesh[vi];
  let i = vis[u32(m.w) * 131072u + ii];
  let g = grit[i];
  let h = hash11(i * 3u + 1u); let h2 = hash11(i * 7u + 5u);
  let axis = normalize(vec3f(h - 0.5, h2 - 0.5, fract(h * 13.7) - 0.5) + vec3f(1e-3));
  let q = axisAngle(axis, g.spin + h * TAU);
  let off = quatRotate(q, m.xyz) * g.size * smoothstep(0.45, 1.6, distance(g.p, frame.camPos.xyz));
  // fast chips smear along their path; reads as speed even before motion blur
  let motion = g.p - g.prev;
  let ml = length(motion);
  var stretch = vec3f(0.0);
  // (splash crumbs, marked by a negative rest, stretch further while they are fast)
  if (ml > 0.012) { let d = motion / ml; stretch = d * dot(off, d) * select(min(ml / (g.size * 6.0), 1.6), min(ml / (g.size * 3.0), 3.5), g.rest < -0.5); }
  return Placed(g.p + off + stretch, g.prev + off + stretch, m.xyz, quatRotate(q, vec3f(0.0, 1.0, 0.0)), vec4f(h2, g.heat, g.damp, g.size), select(0.0, 1.0, ml > 0.002));
}

fn placeBody(m : vec4f, i : u32, scale : f32, seed : u32) -> Placed {
  let b = body[i];
  let w = b.p + quatRotate(b.q, m.xyz) * b.r * scale;
  let was = b.prevP.xyz + quatRotate(b.prevQ, m.xyz) * b.prevP.w * scale;
  // a sleeping lump keeps the last step of its flight in prevP: it does not move any more
  let moved = select(0.0, 1.0, b.sleep <= 0.45 && distance(w, was) > 0.002);
  return Placed(w, was, m.xyz, quatRotate(b.q, vec3f(0.0, 1.0, 0.0)), vec4f(hash11(i * seed + 3u), b.heat, b.damp, b.r), moved);
}

fn placeClod(vi : u32, ii : u32) -> Placed { let m = mesh[vi]; return placeBody(m, vis[u32(m.w) * 12288u + ii], 1.08, 11u); }
fn placeRock(vi : u32, ii : u32) -> Placed { let m = mesh[vi]; return placeBody(m, vis[u32(m.w) * 384u + ii], 1.0, 17u); }

fn lit(p : Placed) -> VOut {
  var o : VOut;
  o.pos = frame.viewProj * vec4f(p.w, 1.0);
  o.world = p.w; o.local = p.local; o.up = p.up; o.look = p.look;
  return o;
}

@vertex fn vsGrit(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut { return lit(placeGrit(vi, ii)); }
@vertex fn vsClod(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut { return lit(placeClod(vi, ii)); }
@vertex fn vsRock(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut { return lit(placeRock(vi, ii)); }

// ---- motion vectors (the "motion" phase): uv now minus uv before, without jitter
struct MOut { @builtin(position) pos : vec4f, @location(0) now : vec4f, @location(1) was : vec4f };

fn moving(p : Placed) -> MOut {
  var o : MOut;
  if (p.moved < 0.5) { o.pos = vec4f(0.0, 0.0, 0.0, 1.0); return o; }          // all corners on one point: no pixels
  o.pos = frame.viewProj * vec4f(p.w, 1.0);
  o.now = frame.viewProjNJ * vec4f(p.w, 1.0);
  o.was = frame.prevViewProjNJ * vec4f(p.was, 1.0);
  return o;
}

@vertex fn mvGrit(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> MOut { return moving(placeGrit(vi, ii)); }
@vertex fn mvClod(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> MOut { return moving(placeClod(vi, ii)); }
@vertex fn mvRock(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> MOut { return moving(placeRock(vi, ii)); }
@fragment fn fsMotion(i : MOut) -> @location(0) vec4f { return vec4f(ndcToUv(i.now.xy / i.now.w) - ndcToUv(i.was.xy / i.was.w), 1.0, 0.0); }

#include "lit.wgsl"

@fragment fn fsSoil(i : VOut) -> @location(0) vec4f {
  let N = flatNormal(i.world);
  let h = i.look.x;
  let dry = mix(SOIL_DRY, SOIL_DRY_LIGHT, sat(h * 1.7 - 0.55));
  // one side of every lump is old sunbaked crust, the broken faces are darker fresh soil
  let crust = smoothstep(0.15, 0.6, dot(N, i.up));
  let grain = vnoise2(i.local.xy * 4.0 + h * 31.0) * 0.5 + vnoise2(i.local.yz * 9.0 + h * 17.0) * 0.5;
  var soil = mix(mix(SOIL_DRY * 0.62, SOIL_DAMP, sat(i.look.z)), dry, crust * (1.0 - sat(i.look.z) * 0.6));
  soil = mix(soil, SOIL_DAMP, sat(i.look.z - 0.35) * 0.7);
  if (fract(h * 7.31) > 0.91) { soil = mix(SOIL_ROCK_DARK, SOIL_ROCK, fract(h * 3.7)); }
  soil *= (0.72 + 0.56 * grain) * (0.82 + 0.36 * fract(h * 19.3));
  let glow = i.look.y * (0.55 + 0.9 * sat(grain * 1.8 - 0.4));
  if (ground.stage.x > 0.5) {
    // the second stage: black volcanic glass and basalt, a few pieces still ember-hot
    soil = mix(vec3f(0.018, 0.017, 0.022), vec3f(0.075, 0.066, 0.068), grain * grain) * (0.7 + 0.6 * fract(h * 19.3));
    return light(i.world, i.pos.xy, i.look.w, soil, N, 0.3 + 0.4 * grain, max(glow, step(0.9, fract(h * 13.7)) * (0.55 + 0.45 * sat(grain))));
  }
  return light(i.world, i.pos.xy, i.look.w, soil, N, 0.92, glow);
}

@fragment fn fsRock(i : VOut) -> @location(0) vec4f {
  var N = flatNormal(i.world);
  let h = i.look.x;
  let q = i.local * 2.3 + h * 27.0;
  let n1 = fbm3(q, 3); let n2 = gnoise3(q * 5.0);
  // breaks up the facets without smoothing them away
  N = normalize(N + vec3f(gnoise3(q * 3.1 + 5.0), gnoise3(q * 3.1 + 11.0), gnoise3(q * 3.1 + 23.0)) * 0.28);
  var col = mix(SOIL_ROCK_DARK, SOIL_ROCK * 1.12, sat(0.78 + n1 * 1.1 + (h - 0.5) * 0.9));
  col *= 0.85 + 0.3 * smoothstep(-0.1, 0.1, sin((i.local.y + n1 * 0.5) * 11.0 + h * 9.0));
  col *= 0.93 + 0.14 * n2;
  let dust = sat((N.y - 0.2) * 1.8 + n1 * 0.8) * (1.0 - sat(i.look.z));
  col = mix(col, SOIL_DRY * (0.95 + 0.3 * n2), dust * 0.7);
  col = mix(col, col * 0.45, sat(i.look.z) * 0.6);
  // short broken fissures: the second noise cuts the contour lines into pieces
  let crack = smoothstep(0.035, 0.0, abs(gnoise3(q * 1.9 + 41.0) + 0.25 * gnoise3(q * 6.0))) * smoothstep(0.05, 0.35, gnoise3(q * 1.1 + 67.0));
  col *= 1.0 - crack * 0.3;
  if (ground.stage.x > 0.5) {
    col = vec3f(0.022, 0.02, 0.028) * (0.8 + 0.8 * sat(0.5 + n1));
    return light(i.world, i.pos.xy, i.look.w, col, N, 0.34, max(i.look.y * crack * 2.0, crack * 0.8));
  }
  return light(i.world, i.pos.xy, i.look.w, col, N, 0.78 + 0.15 * n2, i.look.y * crack * 2.0);
}
