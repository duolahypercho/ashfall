// Probe rays: sphere trace the static volume and the heightfield, intersect capsules analytically, shade the hit.
#include <frame>
#include <common>
#include <sky>
#include <terrain>
@group(1) @binding(0) var<uniform> gi : GIParams;
@group(1) @binding(1) var<storage, read> giProbes : array<vec4f>;
@group(1) @binding(2) var<storage, read_write> rays : array<vec4f>;   // rgb radiance, a distance to static geometry
@group(1) @binding(3) var giVol : texture_3d<f32>;
@group(1) @binding(4) var giEmissive : texture_3d<f32>;
@group(1) @binding(5) var giIrr : texture_2d<f32>;
@group(1) @binding(6) var giDep : texture_2d<f32>;
@group(1) @binding(7) var skyTex : texture_2d<f32>;
#include "probes.wgsl"
#include "lookup.wgsl"
#include "scene.wgsl"

const TMAX : f32 = 45.0;
// art direction, not physics: blasts and beams are the show, so their bounce is pushed. Sun and sky stay exact.
const DYN_BOUNCE : f32 = 2.0;

// returns distance, or -1 on a miss; kind 0 static, 1 ground
fn traceStatic(o : vec3f, d : vec3f, kind : ptr<function, u32>) -> f32 {
  var t = 0.0;
  for (var i = 0; i < 48; i++) {
    let p = o + d * t;
    let ds = giSdf(p);
    var dg = 1e3;
    if (p.y < 2.6 || d.y < 0.0) {
      // above every mound only the slope toward the ground matters
      dg = select((p.y - giGround(p.xz)) * 0.65, (p.y - 1.6) / max(-d.y, 0.05), p.y > 2.6);
    }
    let m = min(ds, dg);
    if (m < 0.035) { *kind = select(1u, 0u, ds < dg); return max(t + m, 0.0); }
    t += max(m, 0.07);
    if (t > TMAX || (p.y > 14.0 && d.y > 0.0)) { return -1.0; }
  }
  // ran out of steps while grazing: whatever is underneath is the best guess
  let p = o + d * t;
  if (p.y < 1.5 && d.y < 0.05) { *kind = 1u; return t; }
  return -1.0;
}

// 1 = the segment from p along l is clear of static geometry and ground
fn visibility(p : vec3f, l : vec3f, tmax : f32, steps : i32) -> f32 {
  var t = 0.12; var v = 1.0;
  for (var i = 0; i < steps; i++) {
    if (t >= tmax) { break; }
    let q = p + l * t;
    if (q.y > 12.0) { break; }
    var d = giSdf(q);
    if (q.y < 2.0) { d = min(d, (q.y - giGround(q.xz)) + 0.02); }
    v = min(v, sat(d * 10.0 / t));
    if (v <= 0.02) { return 0.0; }
    t += clamp(d, 0.12, 2.5);
  }
  return v;
}

struct CapHit { t : f32, i : i32 };
fn hitCapsules(o : vec3f, d : vec3f, tmax : f32) -> CapHit {
  var best = CapHit(tmax, -1);
  for (var c = 0u; c < gi.n.x; c++) {
    let s = gi.cl[c]; let oc = s.xyz - o; let along = dot(oc, d);
    if (dot(oc, oc) - along * along > s.w * s.w || along < -s.w || along - s.w > best.t) { continue; }
    for (var j = gi.clr[c].x; j < gi.clr[c].x + gi.clr[c].y; j++) {
      let k = capsules[j];
      let ba = k.b - k.a; let oa = o - k.a;
      let baba = max(dot(ba, ba), 1e-6); let bard = dot(ba, d); let baoa = dot(ba, oa);
      let rdoa = dot(d, oa); let oaoa = dot(oa, oa);
      let a = baba - bard * bard; var b = baba * rdoa - baoa * bard; var cc = baba * oaoa - baoa * baoa - k.r * k.r * baba;
      var h = b * b - a * cc;
      if (h < 0.0) { continue; }
      var t = (-b - sqrt(h)) / max(a, 1e-6);
      let y = baoa + t * bard;
      if (y <= 0.0 || y >= baba) {
        let cap = select(o - k.b, oa, y <= 0.0);
        b = dot(d, cap); cc = dot(cap, cap) - k.r * k.r;
        h = b * b - cc;
        if (h < 0.0) { continue; }
        t = -b - sqrt(h);
      }
      if (t > 0.0 && t < best.t) { best = CapHit(t, i32(j)); }
    }
  }
  return best;
}

fn directLight(P : vec3f, N : vec3f) -> vec3f {       // irradiance from the sun and the dynamic lights
  var E = vec3f(0.0);
  let L = frame.sunDir.xyz; let ndl = dot(N, L);
  if (ndl > 0.0 && gi.flags.w < 0.5) { E += frame.sunColor.rgb * ndl * visibility(P + N * 0.12, L, 25.0, 24); }
  if (gi.flags.w > 0.5) { return E; }
  for (var i = 0u; i < frame.counts.x; i++) {
    let l = lights[i];
    if (l.kind == 1.0) { continue; }
    let d = closestOnSegment(P, l.posA, l.posB) - P; let d2 = dot(d, d); let r2 = l.range * l.range;
    if (d2 >= r2) { continue; }
    let w = sat(1.0 - (d2 * d2) / (r2 * r2));
    let dl = sqrt(max(d2, 1e-6)); let dir = d / dl;
    let nl = dot(N, dir);
    if (nl <= 0.0) { continue; }
    // the floor on the denominator keeps one ray that lands beside an emitter from outshining the rest
    var c = l.color * (w * w / (d2 + max(l.size * l.size, 0.09))) * nl;
    if (max3(c) < 0.015) { continue; }
    c *= visibility(P + N * 0.12, dir, dl - l.size - 0.12, 14);
    E += c * DYN_BOUNCE;
  }
  return E;
}

fn shade(P : vec3f, N : vec3f, albedoIn : vec3f) -> vec3f {
  let furnace = gi.flags.w > 0.5;
  let albedo = select(min(albedoIn, vec3f(0.9)), vec3f(1.0), furnace);
  // previous probes carry every earlier bounce
  var E = directLight(P, N) + giGather(P, N, N) * PI * select(1.0, 0.0, gi.a.w < 0.5);
  return albedo * INV_PI * E;
}

@compute @workgroup_size(16) fn main(@builtin(global_invocation_id) id : vec3u) {
  let n = u32(gi.a.x);
  let probe = id.y;
  if (id.x >= n || probe >= GI_COUNT) { return; }
  let pd = giProbes[probe];
  if (pd.w < 0.5) { return; }
  let o = GI_ORIGIN + vec3f(giProbeCoord(probe)) * GI_SPACING + pd.xyz;
  let d = quatRotate(gi.rot, sphericalFibonacci(f32(id.x), f32(n)));
  let furnace = gi.flags.w > 0.5;

  var kind = 0u;
  let ts = traceStatic(o, d, &kind);
  let tStatic = select(ts, TMAX, ts < 0.0);
  var cap = CapHit(tStatic, -1);
  if (!furnace) { cap = hitCapsules(o, d, tStatic); }

  var rad = vec3f(0.0);
  if (cap.i >= 0) {
    let k = capsules[cap.i];
    let P = o + d * cap.t;
    let N = normalize(P - closestOnSegment(P, k.a, k.b));
    if (k.emit > 0.0) { rad = k.albedo.rgb * k.emit; }
    else { rad = shade(P, N, k.albedo.rgb); }
  } else if (ts >= 0.0) {
    var P = o + d * ts;
    if (kind == 1u) {
      let h = giGround(P.xz);
      P.y = h;
      let inField = all(abs(P.xz) < vec2f(23.6));
      var N = vec3f(0.0, 1.0, 0.0);
      var albedo = gi.soil.rgb;
      var glow = vec3f(0.0);
      if (inField) {
        let f = fieldAt(P.xz);
        N = heightNormal(P.xz);
        albedo = mix(gi.soil.rgb, gi.damp.rgb, sat(f.b * 0.8 + f.g * 0.25));
        glow = vec3f(1.0, 0.28, 0.06) * (f.a * f.a * 6.0);
      }
      if (furnace) { glow = vec3f(0.0); N = vec3f(0.0, 1.0, 0.0); }
      rad = shade(P, N, albedo) + glow;
    } else {
      var N = giSdfNormal(P);
      if (dot(N, d) > 0.3) {
        rad = vec3f(0.0);                                   // back face: the ray started inside something
      } else {
        P += N * max(0.03 - giSdf(P), 0.0);
        let uvw = giVolUV(P - N * 0.06);
        let albedo = textureSampleLevel(giVol, sLinear, uvw, 0.0).rgb;
        let glow = textureSampleLevel(giEmissive, sLinear, uvw, 0.0).rgb;
        rad = shade(P, N, albedo) + select(glow, vec3f(0.0), furnace);
      }
    }
  } else {
    // the sun is lit separately, so the blurred disc must not count twice
    rad = select(min(skySample(skyTex, d, 3.0), vec3f(4.0)), vec3f(1.0), furnace);
  }
  rad *= min(1.0, 60.0 / max(max3(rad), 1e-4));
  rays[probe * n + id.x] = vec4f(rad, tStatic);
}
