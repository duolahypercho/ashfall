// Solid particles: feathers, leaves, petals (cut-out cards, lit from both sides), ice, coins, stone chips and brass (small faceted solids).
#include <frame>
#include <common>
#include "shared.wgsl"
#include <screenlight>
#include <vsm 2>
#include <gi 3>

@group(1) @binding(0) var<storage, read> props : array<Prop>;
@group(1) @binding(1) var<storage, read> aliveP : array<u32>;

struct O {
  @builtin(position) p : vec4f,
  @location(0) world : vec3f,
  @location(1) uv : vec3f,                        // shape coordinates
  @location(2) @interpolate(flat) color : vec3f,
  @location(3) @interpolate(flat) kind : u32,
  @location(4) @interpolate(flat) seed : f32,
};

// point k of a ring of n
fn ring(k : u32, n : u32, r : f32) -> vec2f { let a = TAU * f32(k % n) / f32(n); return vec2f(cos(a), sin(a)) * r; }

// local position of vertex vi (120 per particle, the unused ones collapse)
fn shape(kind : u32, vi : u32, seed : u32) -> vec3f {
  let tri = vi / 3u; let c = vi % 3u;
  if (isSoft(kind)) {                             // bent strip of 4 quads along x
    if (vi >= 24u) { return vec3f(0.0); }
    var cu = array<vec2f, 6>(vec2f(0.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0), vec2f(0.0, -1.0), vec2f(1.0, 1.0), vec2f(0.0, 1.0));
    let q = cu[vi % 6u];
    let x = (f32(vi / 6u) + q.x) * 0.5 - 1.0;
    if (kind == P_HAIR) { return vec3f(x, q.y * 0.075 * (1.0 - 0.5 * x * x) + x * x * 0.42 - 0.14, x * 0.12); }
    let w = select(select(select(0.62, 0.5, kind == P_LEAF), 0.34, kind == P_FEATHER), 0.62, kind == P_CONFETTI);
    return vec3f(x, q.y * w, x * x * 0.3 - 0.1 + q.y * q.y * select(0.0, 0.18, kind == P_PETAL));
  }
  if (kind == P_ICE || kind == P_CHIP || kind == P_NEEDLE) {          // two cones on a hexagon: a splinter of ice, or a lumpy stone
    if (tri >= 12u) { return vec3f(0.0); }
    let top = tri < 6u;
    if (c == 0u) { return vec3f(select(-1.0, 1.0, top) * select(1.0, 0.62, kind == P_CHIP), 0.0, 0.0); }
    let corner = (tri % 6u + c - 1u) % 6u;
    let j = f32(pcg(seed + corner * 77u) >> 24u) / 255.0;
    let yz = ring(corner, 6u, select(select(0.27, 0.5 + 0.5 * j, kind == P_CHIP), 0.085, kind == P_NEEDLE));
    return vec3f(select(0.0, (j - 0.5) * 0.6, kind == P_CHIP), yz.x, yz.y * select(0.75, 0.6, kind == P_CHIP));
  }
  // coin and casing: a ten sided prism
  if (tri >= 40u) { return vec3f(0.0); }
  var r = 1.0; var h = 0.13;
  if (kind == P_CASING) { r = 0.34; h = 1.0; }
  if (kind == P_TOKEN) { h = 0.2; }
  var p : vec3f;                                  // z = prism axis
  if (tri < 20u) {                                // caps
    let k = tri % 10u; let z = select(-h, h, tri < 10u);
    if (c == 0u) { p = vec3f(0.0, 0.0, z); } else { p = vec3f(ring(k + c - 1u, 10u, r), z); }
  } else {                                        // side quads
    let s = tri - 20u; let k = s / 2u;
    var ks = array<u32, 6>(0u, 1u, 1u, 0u, 1u, 0u);
    var zs = array<f32, 6>(-1.0, -1.0, 1.0, -1.0, 1.0, 1.0);
    let j = (s % 2u) * 3u + c;
    p = vec3f(ring(k + ks[j], 10u, r), zs[j] * h);
  }
  return select(p, p.zxy, kind == P_CASING);      // brass lies along x
}

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let i = aliveP[ii];
  let s = props[i];
  let seed = pcg(i + 17u);
  let local = shape(s.kind, vi, seed);
  let fade = sat((s.life - s.age) / 0.35) * sat(s.age * 30.0 + 0.3);
  var o : O;
  o.world = s.pos + quatRotate(s.q, local) * s.size * fade;
  o.p = frame.viewProj * vec4f(o.world, 1.0);
  if (s.age >= s.life) { o.p = vec4f(0.0, 0.0, -1.0, 1.0); }
  o.uv = local; o.color = s.color; o.kind = s.kind; o.seed = f32(seed >> 8u) / 16777215.0;
  return o;
}

// the cut-out silhouettes, shared by the colour and the motion pass
fn outline(k : u32, uv : vec3f, seed : f32) -> bool {
  let x = uv.x;
  if (k == P_FEATHER) {
    let y = uv.y / 0.34;
    let w = sqrt(sat(1.0 - x * x)) * sat((x + 0.75) * 2.2) * select(1.0, 0.72, y > 0.0);
    let barb = fract(x * 5.0 - abs(y) * 2.2 + seed * 7.0);
    let line = 1.0 - smoothstep(0.03, 0.09, abs(uv.y));
    return !(max(w, line * 0.18) < abs(y) || (barb < 0.16 && abs(y) > w * 0.45));
  }
  if (k == P_LEAF) {
    let w = pow(sat(1.0 - x * x), 0.85) * 0.5 * (1.0 - 0.18 * x);
    return abs(uv.y) <= max(w, select(0.0, 0.05, x < -0.6));
  }
  if (k == P_PETAL) {
    let w = sqrt(sat(1.0 - x * x)) * (0.28 + 0.34 * sat((x + 1.0) * 0.6));
    return !(abs(uv.y) > w || x > 0.82 + abs(uv.y) * 0.9);
  }
  return true;
}

// ---- motion vectors (the "motion" phase): uv now minus uv before, without jitter. Here binding 1 is the list of those that moved.
struct MOut {
  @builtin(position) p : vec4f, @location(0) now : vec4f, @location(1) was : vec4f, @location(2) uv : vec3f,
  @location(3) @interpolate(flat) kind : u32, @location(4) @interpolate(flat) seed : f32,
};

@vertex fn mv(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> MOut {
  let i = aliveP[ii];
  let s = props[i];
  let seed = pcg(i + 17u);
  let local = shape(s.kind, vi, seed);
  let scale = s.size * sat((s.life - s.age) / 0.35) * sat(s.age * 30.0 + 0.3);
  let now = s.pos + quatRotate(s.q, local) * scale;
  var o : MOut;
  o.p = frame.viewProj * vec4f(now, 1.0);
  o.now = frame.viewProjNJ * vec4f(now, 1.0);
  o.was = frame.prevViewProjNJ * vec4f(s.prevP.xyz + quatRotate(s.prevQ, local) * scale, 1.0);
  o.uv = local; o.kind = s.kind; o.seed = f32(seed >> 8u) / 16777215.0;
  return o;
}

@fragment fn fsMotion(i : MOut) -> @location(0) vec4f {
  if (!outline(i.kind, i.uv, i.seed)) { discard; }
  return vec4f(ndcToUv(i.now.xy / i.now.w) - ndcToUv(i.was.xy / i.was.w), 1.0, 0.0);
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let k = i.kind;
  var albedo = i.color;
  var line = 0.0;
  let x = i.uv.x;
  let P = i.world;
  var N = normalize(cross(dpdx(P), dpdy(P)));      // flat shading: every facet catches its own light (before any discard: derivatives)
  if (k == P_FEATHER) {
    let y = i.uv.y / 0.34;
    line = 1.0 - smoothstep(0.03, 0.09, abs(i.uv.y));
    albedo *= 0.7 + 0.6 * fract(x * 5.0 - abs(y) * 2.2 + i.seed * 7.0);
  } else if (k == P_LEAF) {
    line = 1.0 - smoothstep(0.015, 0.055, abs(i.uv.y));
    albedo *= 0.8 + 0.35 * step(0.5, fract((x - abs(i.uv.y) * 1.4) * 3.5));
    albedo = mix(albedo, albedo * 1.7, line * 0.6);
  } else if (k == P_PETAL) {
    albedo = mix(vec3f(0.75, 0.6, 0.6), albedo, sat(x * 0.6 + 0.8));          // pale at the base, coloured at the tip
  }
  if (!outline(k, i.uv, i.seed)) { discard; }

  let V = normalize(frame.camPos.xyz - P);
  if (dot(N, V) < 0.0) { N = -N; }
  let dist = distance(P, frame.camPos.xyz);
  let L = frame.sunDir.xyz;
  let soft = isSoft(k);
  let metal = k == P_COIN || k == P_CASING || k == P_HAIR;
  let sh = sunShadow(P + L * 0.01, select(-N, N, dot(N, L) >= 0.0), i.p.xy, dist);
  let sun = frame.sunColor.rgb * sh;
  let gi = giProbe(P, N);
  let NoL = dot(N, L);
  var diff = sat(NoL) * sun + gi;
  if (soft) { diff += sun * sat(-NoL) * select(0.65, 0.12, k == P_FEATHER); }          // thin: the low sun shines through
  let H = normalize(L + V);
  let ice = k == P_ICE || k == P_NEEDLE;
  let rough = select(select(0.55, 0.16, ice), 0.3, metal);
  var f0 = vec3f(select(0.04, 0.12, ice));
  if (metal) { f0 = i.color; }
  let a = rough * rough;
  var spec = F_Schlick(f0, sat(dot(V, H))) * D_GGX(sat(dot(N, H)), max(a, 0.04)) * 0.25 * sat(NoL) * sun;
  let R = reflect(-V, N);
  var env = giProbe(P, R) * INV_PI * envBRDFApprox(f0, rough, sat(dot(N, V)));
  if (metal) { env = f0 * (giProbe(P, R) * INV_PI * 1.6 + frame.sunColor.rgb * pow(sat(dot(R, L)), 6.0) * 0.25 + vec3f(0.12, 0.08, 0.05)); }
  var add = vec3f(0.0);
  for (var j = 0u; j < frame.counts.x; j++) {
    let lt = lights[j];
    if (lt.kind == 1.0) { continue; }
    let ls = sampleLight(lt, P, R);
    if (ls.atten <= 0.0) { continue; }
    diff += lt.color * ls.atten * (sat(dot(N, ls.L)) + select(0.0, 0.3, soft));
    add += lt.color * ls.atten * f0 * pow(sat(dot(R, ls.specL)), 24.0) * 4.0;
  }
  var col = albedo * select(1.0, 0.08, metal) * diff * INV_PI + spec + env + add;
  if (ice) {                                       // light trapped inside: brighter at grazing angles
    let fr = pow(1.0 - sat(dot(N, V)), 2.0);
    col += i.color * (gi * INV_PI * (0.35 + fr) + sun * INV_PI * pow(sat(dot(-V, L)), 2.0) * 0.6);
  }
  if (k == P_FEATHER) {                            // oily sheen, and the quill
    col += vec3f(0.12, 0.05, 0.3) * pow(1.0 - sat(dot(N, V)), 1.5) * (gi + sun * 0.3) * INV_PI + line * diff * 0.02;
  }
  if (k == P_FEATHER) {                            // the violet edge: it must read on black
    let y = i.uv.y / 0.34;
    let w = sqrt(sat(1.0 - x * x)) * select(1.0, 0.72, y > 0.0);
    col += vec3f(0.42, 0.08, 1.0) * smoothstep(0.55, 0.95, abs(y) / max(w, 0.05)) * 1.6;
  }
  if (k == P_TOKEN) {                              // a casino chip: white blocks on the rim and a white ring
    let rr = length(i.uv.xy);
    let block = step(0.72, rr) * step(0.5, fract(atan2(i.uv.y, i.uv.x) * (6.0 / TAU)));
    let ring = step(0.36, rr) * step(rr, 0.48);
    col = mix(col, vec3f(0.85) * diff * INV_PI, sat(block + ring));
  }
  if (k == P_CONFETTI) { col += i.color * 0.35; }  // foil: bright from any side
  if (k == P_COIN) {                               // raised rim and a struck mark
    let rr = length(i.uv.xy);
    col *= 1.0 + 0.35 * step(0.74, rr) - 0.35 * step(rr, 0.34) * step(0.2, rr);
  }
  return vec4f(col, 1.0);
}
