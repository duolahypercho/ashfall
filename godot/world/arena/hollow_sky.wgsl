// The Hollow's sky, smooth parts only (nebula, moon halo, the glow of the magma sea below). Stars and the moon itself are
// drawn sharp on top by hollow_draw.wgsl. Baked once at load; also what the ground and glass reflect.
#include <frame>
#include <common>
#include <sky>
#include "hollow_common.wgsl"

@group(1) @binding(0) var dst : texture_storage_2d<rgba16float, write>;

fn space(d : vec3f) -> vec3f {
  var c = mix(vec3f(0.0045, 0.0050, 0.013), vec3f(0.0015, 0.0018, 0.006), sat(d.y * 2.0));
  // a river of dust and light across the sky, tilted
  let axis = normalize(vec3f(0.55, 0.78, 0.30));
  let w = vec3f(fbm3(d * 3.1, 4), fbm3(d * 3.1 + 7.0, 4), fbm3(d * 3.1 + 13.0, 4));
  let band = exp(-sq((dot(d, axis) - 0.28 + w.x * 0.22) / 0.20));
  let cloud = sat(0.5 + fbm3(d * 4.3 + w * 1.6, 5) * 1.6);
  let dark = smoothstep(0.02, 0.32, fbm3(d * 9.0 + w * 2.0, 4));
  c += 1.5 * band * cloud * cloud * mix(vec3f(0.070, 0.022, 0.110), vec3f(0.012, 0.060, 0.085), sat(0.5 + w.y * 2.0)) * (1.0 - dark * 0.75);
  // fainter rose clouds elsewhere, so no part of the sky is empty
  let other = smoothstep(0.08, 0.42, fbm3(d * 2.2 + w * 1.2 + 31.0, 5));
  c += other * vec3f(0.050, 0.010, 0.040) * (1.0 - band * 0.7);
  return c;
}

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2f(textureDimensions(dst));
  let d = skyDir((vec2f(id.xy) + 0.5) / size);
  var c = space(d);
  let m = dot(d, MOON);
  c += vec3f(0.10, 0.12, 0.22) * pow(sat(m), 22.0) + vec3f(0.30, 0.34, 0.55) * pow(sat(m), 160.0);
  // the moon itself, coarse: what glass and wet ground mirror
  c = mix(c, vec3f(0.75, 0.82, 1.05), smoothstep(cos(MOON_R), cos(MOON_R * 0.9), m));
  // magma light rising from below the horizon, broken up so it reads as smoke over a sea of fire
  let smoke = sat(0.55 + fbm3(vec3f(d.x * 3.0, d.y * 9.0, d.z * 3.0), 5) * 1.8);
  c += vec3f(0.42, 0.075, 0.012) * exp(-abs(d.y + 0.015) / 0.055) * smoke;
  c += vec3f(0.16, 0.018, 0.020) * exp(-max(d.y, 0.0) / 0.16) * smoke * smoke;
  c = mix(c, vec3f(0.55, 0.10, 0.015) * (0.4 + 1.2 * smoke), smoothstep(-0.02, -0.45, d.y));
  textureStore(dst, id.xy, vec4f(c, 1.0));
}
