// Shared by the arena's raw G-buffer passes. Aerial perspective lives inside the G-buffer: the lit share of a surface is
// scaled down through albedo and the in-scattered share is added as emissive, so near, mid and far always agree.
struct GOut { @location(0) g0 : vec4f, @location(1) g1 : vec4f, @location(2) g2 : vec4f, @location(3) g3 : vec4f };

fn hazeColor(P : vec3f, sky : texture_2d<f32>) -> vec3f {
  let d = normalize(P - frame.camPos.xyz);
  return skySample(sky, normalize(vec3f(d.x, 0.045, d.z)), 3.0) * 0.62;
}
fn hazeAmount(P : vec3f) -> f32 {
  let dist = max(distance(P, frame.camPos.xyz) - 22.0, 0.0);
  return (1.0 - exp(-dist / 380.0)) * (0.35 + 0.65 * exp(-max(P.y, 0.0) / 45.0));
}
fn motionOf(P : vec3f) -> vec2f {
  let c = frame.viewProjNJ * vec4f(P, 1.0); let p = frame.prevViewProjNJ * vec4f(P, 1.0);
  return (c.xy / c.w - p.xy / p.w) * vec2f(0.5, -0.5);
}
// False while the core contact shadow still starts its ray at the parallax-displaced point: it then finds the flat mesh
// in front of every relief pixel and blacks out the ground. The offset is capped below its bias until that is fixed.
override TRUE_HEIGHT_OFF : bool = true;

fn packG(P : vec3f, albedo : vec3f, matId : f32, N : vec3f, rough : f32, emissive : vec3f, ao : f32, heightOff : f32, aux : f32, sky : texture_2d<f32>) -> GOut {
  let h = hazeAmount(P);
  var o : GOut;
  o.g0 = vec4f(sqrt(max(albedo * (1.0 - h), vec3f(0.0))), matId / 255.0);
  o.g1 = vec4f(octEncode(N), clamp(mix(rough, 1.0, h), 0.03, 1.0), 0.0);
  o.g2 = vec4f(emissive * (1.0 - h) + hazeColor(P, sky) * h, ao);
  o.g3 = vec4f(motionOf(P), select(max(heightOff, -0.0012), heightOff, TRUE_HEIGHT_OFF), aux);
  return o;
}
