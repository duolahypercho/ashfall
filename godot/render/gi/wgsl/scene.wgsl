// Sampling the baked static volume. The includer declares giVol (rgb albedo, a signed distance in metres).
#include <gi_grid>

fn giVolUV(p : vec3f) -> vec3f { return (p - GI_VOL_MIN) / GI_VOL_SIZE; }
// Distance to static geometry. Outside the volume there is none, so return the distance to the volume itself.
fn giSdf(p : vec3f) -> f32 {
  let out = max(GI_VOL_MIN - p, p - (GI_VOL_MIN + GI_VOL_SIZE));
  let o = max(max(out.x, out.y), out.z);
  if (o > 0.0) { return o + 0.3; }
  return textureSampleLevel(giVol, sLinear, giVolUV(p), 0.0).a;
}
fn giSdfNormal(p : vec3f) -> vec3f {
  let e = vec2f(1.0, -1.0) * GI_VOXEL * 0.6;
  let n = e.xyy * giSdf(p + e.xyy) + e.yyx * giSdf(p + e.yyx) + e.yxy * giSdf(p + e.yxy) + e.xxx * giSdf(p + e.xxx);
  return n / max(length(n), 1e-5);
}
// The visible ground: the live heightfield, the rest shape beyond it.
fn giGround(xz : vec2f) -> f32 {
  if (any(abs(xz) > vec2f(23.6))) { return baseHeight(xz); }
  return heightAt(xz);
}
