#include <common>
@group(1) @binding(0) var dst : texture_storage_3d<rgba8unorm, write>;
fn rnd(c : vec3i, n : i32, s : i32) -> vec3f { return hash33(((c % n) + n) % n + vec3i(s * 131)); }
fn value(p : vec3f, n : i32, s : i32) -> f32 {
  let q = p * f32(n); let i = vec3i(floor(q)); let f = fract(q); let u = f * f * (3.0 - 2.0 * f);
  let a = mix(rnd(i, n, s).x, rnd(i + vec3i(1, 0, 0), n, s).x, u.x); let b = mix(rnd(i + vec3i(0, 1, 0), n, s).x, rnd(i + vec3i(1, 1, 0), n, s).x, u.x);
  let c = mix(rnd(i + vec3i(0, 0, 1), n, s).x, rnd(i + vec3i(1, 0, 1), n, s).x, u.x); let d = mix(rnd(i + vec3i(0, 1, 1), n, s).x, rnd(i + vec3i(1, 1, 1), n, s).x, u.x);
  return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}
fn worley(p : vec3f, n : i32, s : i32) -> f32 {
  let q = p * f32(n); let i = vec3i(floor(q)); let f = fract(q); var m = 1.0;
  for (var z = -1; z <= 1; z++) { for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let g = vec3i(x, y, z); let r = vec3f(g) + rnd(i + g, n, s) - f; m = min(m, dot(r, r));
  } } }
  return 1.0 - sqrt(m);
}
@compute @workgroup_size(4, 4, 4) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = (vec3f(id) + 0.5) / f32(textureDimensions(dst).x);
  let fbm = value(p, 4, 1) * 0.5 + value(p, 8, 2) * 0.27 + value(p, 16, 3) * 0.15 + value(p, 32, 4) * 0.08;
  let bill = worley(p, 4, 5) * 0.6 + worley(p, 9, 6) * 0.28 + worley(p, 18, 7) * 0.12;
  let fine = value(p, 32, 8) * 0.55 + value(p, 64, 9) * 0.45;
  textureStore(dst, id, vec4f(fbm, bill, fine, 1.0));
}
