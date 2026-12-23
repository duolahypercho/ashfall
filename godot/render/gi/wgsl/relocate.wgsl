// Moves probes out of rock and soil, and switches off the ones that cannot be saved.
#include <frame>
#include <common>
#include <terrain>
#include <gi_grid>
@group(1) @binding(0) var giVol : texture_3d<f32>;
@group(1) @binding(1) var<storage, read_write> probes : array<vec4f>;
#include "scene.wgsl"
#include "probes.wgsl"

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= GI_COUNT) { return; }
  let home = GI_ORIGIN + vec3f(giProbeCoord(id.x)) * GI_SPACING;
  var p = home;
  var ok = true;
  let floorY = giGround(p.xz) + 0.25;
  if (p.y < floorY) { ok = floorY - p.y < 0.85; p.y = floorY; }
  for (var k = 0; k < 6; k++) {
    let d = giSdf(p);
    if (d >= 0.28) { break; }
    p += giSdfNormal(p) * (0.32 - d);
    p.y = max(p.y, giGround(p.xz) + 0.2);
  }
  if (giSdf(p) < 0.08 || distance(p, home) > 1.0) { ok = false; }
  probes[id.x] = vec4f(select(vec3f(0.0), p - home, ok), select(0.0, 1.0, ok));
}
