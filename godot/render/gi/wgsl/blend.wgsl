// Folds this frame's rays into the octahedral irradiance and depth-moment atlases.
#include <frame>
#include <common>
@group(1) @binding(0) var<uniform> gi : GIParams;
@group(1) @binding(1) var<storage, read> giProbes : array<vec4f>;
@group(1) @binding(2) var<storage, read> rays : array<vec4f>;
@group(1) @binding(3) var prevAtlas : texture_2d<f32>;
@group(1) @binding(4) var outAtlas : texture_storage_2d<rgba16float, write>;
#include "probes.wgsl"

var<workgroup> wRay : array<vec4f, 96>;
var<workgroup> wDir : array<vec3f, 96>;

// 0..1: how much this probe is affected by geometry that just changed. It forgets faster, so the new light arrives in about
// 0.3 s; the rest of the field keeps its calm history.
fn changed(c : vec3i) -> f32 {
  if (gi.chg.w <= 0.0) { return 0.0; }
  let d = max(abs(GI_ORIGIN + vec3f(c) * GI_SPACING - gi.chg.xyz) - gi.chgHalf.xyz, vec3f(0.0));
  return gi.chg.w * sat(1.0 - (length(d) - 2.5) / 2.5);
}

fn loadRays(probe : u32, lane : u32, lanes : u32) {
  let n = u32(gi.a.x);
  for (var i = lane; i < n; i += lanes) {
    wDir[i] = quatRotate(gi.rot, sphericalFibonacci(f32(i), f32(n)));
    wRay[i] = rays[probe * n + i];
  }
}

@compute @workgroup_size(8, 8) fn irradiance(@builtin(workgroup_id) wg : vec3u, @builtin(local_invocation_id) lid : vec3u, @builtin(local_invocation_index) li : u32) {
  let c = vec3i(i32(wg.x) % GI_N.x, i32(wg.x) / GI_N.x, i32(wg.y));
  let probe = giProbeIndex(c);
  loadRays(probe, li, 64u);
  workgroupBarrier();
  let texel = vec2u(wg.x, wg.y) * 8u + lid.xy;
  let old = textureLoad(prevAtlas, vec2i(texel), 0);
  // alpha 0 marks a probe without history: one that was inside something takes its first rays whole
  if (giProbes[probe].w < 0.5) { textureStore(outAtlas, texel, vec4f(old.rgb, 0.0)); return; }
  let dir = giTexelDir(lid.xy, 8);
  var sum = vec3f(0.0); var wsum = 0.0;
  for (var i = 0u; i < u32(gi.a.x); i++) {
    let w = max(dot(dir, wDir[i]), 0.0);
    sum += wRay[i].rgb * w; wsum += w;
  }
  let now = sum / max(wsum, 1e-4);
  var h = gi.a.y;
  let diff = max3(abs(now - old.rgb));
  if (diff > 0.12 && diff > 0.8 * max(max3(now), max3(old.rgb))) { h = min(h, 0.85); }
  // a flash that just ended must not linger
  if (luma(old.rgb) > 0.2 && luma(now) < luma(old.rgb) * 0.45) { h = min(h, 0.72); }
  // young probes average everything they have seen
  h = min(h, gi.a.w / (gi.a.w + 1.0));
  h = min(h, mix(1.0, 0.86, changed(c)));
  if (old.a < 0.5) { h = 0.0; }
  textureStore(outAtlas, texel, vec4f(mix(now, old.rgb, h), 1.0));
}

@compute @workgroup_size(16, 16) fn depth(@builtin(workgroup_id) wg : vec3u, @builtin(local_invocation_id) lid : vec3u, @builtin(local_invocation_index) li : u32) {
  let c = vec3i(i32(wg.x) % GI_N.x, i32(wg.x) / GI_N.x, i32(wg.y));
  let probe = giProbeIndex(c);
  loadRays(probe, li, 256u);
  workgroupBarrier();
  let texel = vec2u(wg.x, wg.y) * 16u + lid.xy;
  let old = textureLoad(prevAtlas, vec2i(texel), 0);
  // alpha 0 marks a probe without history: one that was inside something takes its first rays whole
  if (giProbes[probe].w < 0.5) { textureStore(outAtlas, texel, vec4f(old.rgb, 0.0)); return; }
  let dir = giTexelDir(lid.xy, 16);
  let limit = length(GI_SPACING) * 1.15;
  var sum = vec2f(0.0); var wsum = 0.0;
  for (var i = 0u; i < u32(gi.a.x); i++) {
    let cs = dot(dir, wDir[i]);
    if (cs < 0.7) { continue; }
    let w = pow(cs, 32.0);
    let d = min(wRay[i].a, limit);
    sum += vec2f(d, d * d) * w; wsum += w;
  }
  var now = old.rg;
  var keep = min(min(0.96, gi.a.w / (gi.a.w + 1.0)), mix(1.0, 0.8, changed(c)));
  if (old.a < 0.5) { keep = 0.0; }
  if (wsum > 1e-5) { now = mix(sum / wsum, old.rg, keep); }
  textureStore(outAtlas, texel, vec4f(now, 0.0, 1.0));
}
