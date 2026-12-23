class_name CoreChunks
## Small WGSL chunks that the core registers next to frame.wgsl and common.wgsl.

const SKY := """
// Equirectangular HDR sky map (Core.tex.sky), rgba16float 1024x512, 8 mips, mip n = progressively blurred (roughness * 6 is a good lod).
fn skyUV(d : vec3f) -> vec2f { return vec2f(atan2(d.z, d.x) * 0.15915494309 + 0.5, acos(clamp(d.y, -1.0, 1.0)) * 0.31830988618); }
fn skyDir(uv : vec2f) -> vec3f { let phi = (uv.x - 0.5) * 6.28318530718; let th = uv.y * 3.14159265359; return vec3f(cos(phi) * sin(th), cos(th), sin(phi) * sin(th)); }
fn skySample(t : texture_2d<f32>, d : vec3f, lod : f32) -> vec3f { return textureSampleLevel(t, sRepeat, skyUV(d), lod).rgb; }
"""

const SCREENLIGHT := """
// Short screen-space ray toward the light: grounds feet, pebbles and cloth folds that the shadow map is too coarse for.
fn contactShadow(lin : texture_2d<f32>, P : vec3f, L : vec3f, dist : f32, noise : f32, len : f32) -> f32 {
  let steps = 10;
  let ha = frame.viewProj * vec4f(P, 1.0); let hb = frame.viewProj * vec4f(P + L * len, 1.0);
  var occ = 0.0;
  for (var i = 0; i < steps; i++) {
    let t = (f32(i) + noise) / f32(steps);
    let h = mix(ha, hb, t);
    let uv = ndcToUv(h.xy / h.w);
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { break; }
    let dz = h.w - textureLoad(lin, vec2i(uv * frame.res.xy), 0).r;
    let lo = 0.0008 * dist + 0.003; let hi = 0.06 + 0.006 * dist;                 // soft at both ends: a hard limit draws edges across faces
    if (dz > lo && dz < hi) { occ = max(occ, (1.0 - t * t) * smoothstep(lo, lo * 2.5, dz) * (1.0 - smoothstep(hi * 0.35, hi, dz))); if (occ > 0.9) { break; } }
  }
  return 1.0 - occ * smoothstep(40.0, 15.0, dist);
}
struct LightSample { L : vec3f, atten : f32, specL : vec3f, widen : f32 };
fn sampleLight(l : Light, P : vec3f, R : vec3f) -> LightSample {
  var s : LightSample;
  let c = closestOnSegment(P, l.posA, l.posB);
  let d = c - P; let d2 = dot(d, d); let r2 = l.range * l.range;
  let w = sat(1.0 - (d2 * d2) / (r2 * r2));
  s.atten = w * w / (d2 + max(l.size * l.size, 0.01));
  let dl = sqrt(max(d2, 1e-6));
  s.L = d / dl;
  let cr = dot(d, R) * R - d;                                 // representative point on the emitter sphere for specular
  s.specL = normalize(d + cr * sat(l.size / max(length(cr), 1e-4)));
  s.widen = sat(l.size / (dl * 2.0));
  return s;
}
"""

## Fallback sky, so there always is one. The arena overwrites every mip of Core.tex.sky at start-up.
const DEFAULT_SKY := """
#include <frame>
#include <common>
#include <sky>
@group(1) @binding(0) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let d = skyDir((vec2f(id.xy) + 0.5) / size);
  let blur = 1024.0 / size.x;
  let s = max(dot(d, frame.sunDir.xyz), 0.0);
  var c = mix(vec3f(1.35, 0.62, 0.32), vec3f(0.16, 0.26, 0.55), pow(sat(d.y), 0.45)) * 0.9;
  c += vec3f(2.4, 1.2, 0.5) * pow(s, max(2.0, 24.0 / blur)) + frame.sunColor.rgb * 6.0 * pow(s, 1200.0 / (blur * blur)) / blur;
  if (d.y < 0.0) { c = mix(c, vec3f(0.16, 0.10, 0.08), sat(-d.y * 6.0)); }
  textureStore(dst, id.xy, vec4f(c, 1.0));
}
"""

## Debug pictures, Core.debug_view: 2 normal 3 roughness 4 occlusion 5 sun visibility 6 irradiance 7 specular 8 motion 9 shadow pages 10 heightfield 13 distance 14 character mask
const DEBUG := """
#include <frame>
#include <common>
@group(1) @binding(0) var gNormal : texture_2d<f32>;
@group(1) @binding(1) var linTex  : texture_2d<f32>;
@group(1) @binding(2) var l0      : texture_2d<f32>;
@group(1) @binding(3) var l1      : texture_2d<f32>;
@group(1) @binding(4) var motion  : texture_2d<f32>;
@group(1) @binding(5) var dst     : texture_storage_2d<rgba16float, write>;
#include <vsm 2>
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let uv = (vec2f(id.xy) + 0.5) * frame.outRes.zw;
  if (any(uv >= vec2f(1.0))) { return; }
  let p = vec2i(uv * frame.res.xy); let g = textureLoad(gNormal, p, 0); let lin = textureLoad(linTex, p, 0).r;
  let P = (frame.invView * vec4f(viewPosFromLinear(uv, lin), 1.0)).xyz;
  let a = textureLoad(l0, p, 0); let b = textureLoad(l1, p, 0);
  var c = vec3f(0.0);
  switch frame.counts.w {
    case 2u: { c = octDecode(g.xy) * 0.5 + 0.5; }
    case 3u: { c = vec3f(g.z); }
    case 4u: { c = vec3f(a.a); }
    case 5u: { c = vec3f(b.a); }
    case 6u: { c = a.rgb * INV_PI; }
    case 7u: { c = b.rgb; }
    case 8u: { c = vec3f(abs(textureLoad(motion, p, 0).xy) * 40.0, textureLoad(motion, p, 0).z * 0.3); }
    case 9u: { c = vsmDebug(P, distance(P, frame.camPos.xyz)) * (0.35 + 0.65 * b.a); }
    case 10u: { c = fieldAt(P.xz).gba + vec3f(max(0.0, fieldAt(P.xz).r) * 2.0); }
    case 13u: { c = vec3f(lin / 40.0); }
    case 14u: { c = vec3f(g.w); }
    default: {}
  }
  if (isSky(lin)) { c = vec3f(0.0); }
  textureStore(dst, id.xy, vec4f(c, 1.0));
}
"""
