// Real openings in the ground: narrow jagged cuts along segments. They do not move material (the walls part), so they live in their
// own depth buffer that is subtracted when the height field is published. Height queries ignore it: feet stand on the lips.
#include <frame>
#include <common>
#include <terrain>
#include "shared.wgsl"

struct Seg { a : vec4f, b : vec4f };     // a: from xz, to xz. b: half width, depth, heat, seed
struct Job { n : u32, x0 : u32, y0 : u32, pad : u32 };

@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<uniform> job : Job;
@group(1) @binding(2) var<storage, read> segs : array<Seg>;
@group(1) @binding(3) var<storage, read_write> state : array<vec4f>;
@group(1) @binding(4) var<storage, read_write> crack : array<f32>;
@group(1) @binding(5) var<storage, read_write> tileUntil : array<atomic<u32>>;
@group(1) @binding(6) var dst : texture_storage_2d<rgba16float, write>;

fn shownHeat(w : f32) -> f32 { if (w <= 1.0) { return w; } return sat((w - 1.0) * 1.6); }

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let c = vec2u(job.x0, job.y0) + id.xy;
  if (c.x >= 1024u || c.y >= 1024u) { return; }
  let i = c.y * 1024u + c.x;
  let xz = vec2f(c) * DCELL + DORIGIN + DCELL * 0.5;
  // at the fighters' feet a crack is a hairline, to the sides it gapes
  let side = smoothstep(0.3, 1.5, abs(xz.y));
  var cut = 0.0; var heat = 0.0; var near = 0.0;
  let warp = vec2f(vnoise2(xz * 6.0) - 0.5, vnoise2(xz * 6.0 + 19.0) - 0.5) * 0.09;
  for (var k = 0u; k < job.n; k++) {
    let s = segs[k];
    let e = s.a.zw - s.a.xy; let rel = xz + warp - s.a.xy;
    let t = sat(dot(rel, e) / max(dot(e, e), 1e-6));
    let d = length(rel - e * t);
    let w = s.b.x * mix(0.55, 1.0, side) * (0.7 + 0.6 * vnoise2(xz * 3.0 + s.b.w));
    let n = d / max(w, 0.03);
    if (n < 1.0) {
      let dep = mix(min(s.b.y, 0.045), s.b.y, side) * (1.0 - n * n * n) * (0.75 + 0.5 * vnoise2(xz * 9.0));
      cut = max(cut, dep);
      heat = max(heat, s.b.z * sat(1.25 - n));
    }
    near = max(near, sat(1.4 - n * 0.55));
  }
  if (near <= 0.0) { return; }
  var s = state[i];
  crack[i] = max(crack[i], cut);
  if (heat > 0.02) { s.w = max(s.w, 1.0 + min(heat, 1.0)); }
  if (cut > 0.0) { s.z = 1.0; }
  state[i] = s;
  atomicMax(&tileUntil[(c.y / 16u) * 64u + c.x / 16u], P.timeMs + 45000u);
  let churn = max(sat(s.y * 28.0 + max(baseHeight(xz) - s.x, 0.0) * 9.0), sat(cut * 30.0 + near * 0.3));
  textureStore(dst, c, vec4f(s.x + s.y - crack[i], churn, sat(s.z), shownHeat(s.w)));
}
