// Page marking: which virtual pages does this frame need? Reads this frame's linear depth, so a camera cut costs nothing extra.
#include <frame>
#include <common>
#include <vsm_shared>

struct Work { cnt : array<atomic<u32>, 16>, req : array<atomic<u32>, 6144>, dyn : array<atomic<u32>, 6144>, lists : array<u32, 10240>, bounds : array<i32, 768> };
@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> work : Work;
@group(1) @binding(2) var linTex : texture_2d<f32>;

fn request(level : u32, p : vec2i) {
  if (!vsmInWindow(U.origin[level].xy, p)) { return; }
  let s = vsmSlot(level, p);
  if (atomicLoad(&work.req[s]) == 0u) { atomicStore(&work.req[s], 1u); }   // test first: thousands of pixels share a page
}
// Request the page under a light-space point, plus the neighbours the filter kernel would reach into.
fn requestAround(level : u32, lxy : vec2f, radius : f32) {
  let ps = vsmPageSize(level);
  let f = lxy / ps; let p = vec2i(floor(f)); let q = fract(f);
  let m = min(radius / ps, 0.25);
  let dx = select(select(0, 1, q.x > 1.0 - m), -1, q.x < m);
  let dy = select(select(0, 1, q.y > 1.0 - m), -1, q.y < m);
  request(level, p);
  if (dx != 0) { request(level, p + vec2i(dx, 0)); }
  if (dy != 0) { request(level, p + vec2i(0, dy)); }
  if (dx != 0 && dy != 0) { request(level, p + vec2i(dx, dy)); }
}
fn lightXY(P : vec3f) -> vec2f { return vec2f(dot(U.right.xyz, P), dot(U.up.xyz, P)); }
fn worldAt(uv : vec2f, linZ : f32) -> vec3f { return (frame.invView * vec4f(viewPosFromLinear(uv, linZ), 1.0)).xyz; }

// one pixel out of 4x4, rotating, so the whole screen is visited every 16 frames
@compute @workgroup_size(8, 8) fn pixels(@builtin(global_invocation_id) id : vec3u) {
  let k = U.info.x * 7u;
  let p = id.xy * 4u + vec2u(k & 3u, (k >> 2u) & 3u);
  if (p.x >= u32(frame.res.x) || p.y >= u32(frame.res.y)) { return; }
  let z = textureLoad(linTex, vec2i(p), 0).r;
  if (z > 400.0) { return; }
  let P = worldAt((vec2f(p) + 0.5) * frame.res.zw, z);
  let lxy = lightXY(P);
  let lf = vsmLevelF(distance(P, frame.camPos.xyz), lxy, U.cam.xy, U.sun.w, U.cam.w);
  let level = u32(floor(lf));
  requestAround(level, lxy, 0.07);
  if (lf - floor(lf) > 0.7 && level < VSM_LEVELS - 1u) { requestAround(level + 1u, lxy, 0.07); }
}

// the fog march only needs coarse shadows, but it needs them in mid air where no pixel is
@compute @workgroup_size(8, 8) fn rays(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= 48u || id.y >= 32u) { return; }
  let uv = (vec2f(id.xy) + 0.5) / vec2f(48.0, 32.0);
  let zmax = min(textureLoad(linTex, vec2i(uv * frame.res.xy), 0).r, 48.0);
  for (var i = 0u; i < 24u; i++) {
    let t = (f32(i) + 0.5) / 24.0;
    let lxy = lightXY(worldAt(uv, zmax * t * t));
    let d = abs(lxy - U.cam.xy);
    let reach = u32(ceil(log2(max(max(d.x, d.y) / 3.5, 1.0))));
    requestAround(clamp(reach, 3u, VSM_LEVELS - 1u), lxy, 0.1);
  }
}

// the two coarsest levels stay resident around the camera: there is always something to fall back on
@compute @workgroup_size(8, 8) fn coarse(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= 12u || id.y >= 12u) { return; }
  for (var l = 4u; l < VSM_LEVELS; l++) {
    let p = vec2i(floor(U.cam.xy / vsmPageSize(l))) + vec2i(id.xy) - vec2i(6);
    request(l, p);
  }
}
