// 256x256 tileable noise: r,g = fbm (8 cells per tile), b = ridged, a = one octave with linear cells (angular shapes).
@group(1) @binding(0) var dst : texture_storage_2d<rgba8unorm, write>;

fn h(c : vec2u, s : u32) -> f32 {
  var v = c.x * 374761393u + c.y * 668265263u + s * 2246822519u;
  v = (v ^ (v >> 13u)) * 1274126177u;
  return f32((v ^ (v >> 16u)) >> 8u) / 16777215.0;
}
fn value(p : vec2u, n : u32, s : u32, smooth_ : bool) -> f32 {
  let f = vec2f(p) * f32(n) / 256.0;
  let i = vec2u(floor(f)); var u = fract(f);
  if (smooth_) { u = u * u * (3.0 - 2.0 * u); }
  let a = h(i % vec2u(n), s); let b = h((i + vec2u(1u, 0u)) % vec2u(n), s);
  let c = h((i + vec2u(0u, 1u)) % vec2u(n), s); let d = h((i + vec2u(1u, 1u)) % vec2u(n), s);
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
fn fbm(p : vec2u, s : u32) -> f32 {
  return (value(p, 8u, s, true) * 8.0 + value(p, 16u, s + 1u, true) * 4.0 + value(p, 32u, s + 2u, true) * 2.0 + value(p, 64u, s + 3u, true)) / 15.0;
}
fn boost(v : f32) -> f32 { return clamp((v - 0.5) * 1.6 + 0.5, 0.0, 1.0); }

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = id.xy;
  textureStore(dst, vec2i(p), vec4f(boost(fbm(p, 11u)), boost(fbm(p, 23u)), max(0.0, 1.0 - abs(fbm(p, 41u) - 0.5) * 5.0), value(p, 16u, 57u, false)));
}
