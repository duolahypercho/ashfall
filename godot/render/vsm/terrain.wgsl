// Height bounds for the built-in heightfield caster: a coarse min/max grid, then one tight range per page being redrawn.
#include <frame>
#include <common>
#include <terrain>
#include <vsm_shared>

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> pageList : array<PageRec>;
@group(1) @binding(2) var<storage, read_write> tiles : array<vec2f>;   // 64 x 64 over the field

@compute @workgroup_size(8, 8) fn reduce(@builtin(global_invocation_id) id : vec3u) {
  let n = u32(frame.field.w) / 64u;
  var lo = 1e9; var hi = -1e9;
  // one texel past the edge: bilinear filtering blends into the neighbouring tile
  for (var y = 0u; y <= n; y++) {
    for (var x = 0u; x <= n; x++) {
      let h = textureLoad(heightTex, min(id.xy * n + vec2u(x, y), vec2u(u32(frame.field.w) - 1u)), 0).r;
      lo = min(lo, h); hi = max(hi, h);
    }
  }
  tiles[id.y * 64u + id.x] = vec2f(lo, hi);
}

@compute @workgroup_size(64) fn bounds(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= VSM_MAXR) { return; }
  var rec = pageList[i];
  if (rec.level >= VSM_LEVELS) { return; }
  let ps = vsmPageSize(rec.level);
  let sinE = max(U.sun.y, 0.08); let cosE = sqrt(1.0 - U.sun.y * U.sun.y);
  let across = U.right.xz; let along = normalize(U.sun.xz + vec2f(1e-6, 0.0));
  var h = vec2f(-2.0, 3.5);
  for (var it = 0; it < 3; it++) {
    let b0 = (h.x * cosE - f32(rec.y + 1) * ps) / sinE;
    let b1 = (h.y * cosE - f32(rec.y) * ps) / sinE;
    let c0 = across * (f32(rec.x) * ps) + along * b0;
    let ex = across * ps; let ey = along * (b1 - b0);
    let mn = c0 + min(ex, vec2f(0.0)) + min(ey, vec2f(0.0));
    let mx = c0 + max(ex, vec2f(0.0)) + max(ey, vec2f(0.0));
    var lo = 1e9; var hi = -1e9;
    let ta = vec2i(floor((mn - frame.field.xy) / frame.field.z * 64.0));
    let tb = vec2i(floor((mx - frame.field.xy) / frame.field.z * 64.0));
    for (var y = max(ta.y, 0); y <= min(tb.y, 63); y++) {
      for (var x = max(ta.x, 0); x <= min(tb.x, 63); x++) {
        let t = tiles[u32(y * 64 + x)]; lo = min(lo, t.x); hi = max(hi, t.y);
      }
    }
    if (any(ta < vec2i(0)) || any(tb > vec2i(63))) {      // part of the patch is beyond the simulated field
      for (var y = 0; y < 5; y++) {
        for (var x = 0; x < 5; x++) {
          let v = baseHeight(mix(mn, mx, vec2f(f32(x), f32(y)) / 4.0));
          lo = min(lo, v - 0.15); hi = max(hi, v + 0.15);
        }
      }
    }
    h = vec2f(lo - 0.03, hi + 0.03);
  }
  pageList[i].hmin = h.x; pageList[i].hmax = h.y;
}
