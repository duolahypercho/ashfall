// Group 0 is the same for every raw GPU pass in the project. Built and uploaded by core/core.gd.
struct Frame {
  view          : mat4x4f,
  proj          : mat4x4f,   // jittered
  viewProj      : mat4x4f,   // jittered
  invViewProj   : mat4x4f,   // inverse of the jittered viewProj
  viewProjNJ    : mat4x4f,   // no jitter
  prevViewProjNJ: mat4x4f,   // previous frame, no jitter
  invView       : mat4x4f,
  invProj       : mat4x4f,   // inverse of the jittered proj
  camPos        : vec4f,     // xyz world, w near
  prevCamPos    : vec4f,     // xyz world, w far
  res           : vec4f,     // render width, height, 1/width, 1/height
  outRes        : vec4f,     // output width, height, 1/width, 1/height
  jitter        : vec4f,     // xy current jitter in NDC, zw previous
  time          : vec4f,     // x game seconds (slow-mo/hitstop scaled), y scaled dt, z frame index, w real seconds
  sunDir        : vec4f,     // xyz unit vector TOWARD the sun, w angular radius (rad)
  sunColor      : vec4f,     // rgb sun irradiance on a facing surface, w exposure multiplier
  skyAmbient    : vec4f,     // rgb average sky radiance, w time scale
  field         : vec4f,     // heightfield: x origin X, y origin Z, z size (m), w texels per side
  counts        : vec4u,     // x lights, y capsules, z frame index, w flags
  fighterA      : vec4f,     // xyz pelvis position of fighter 0, w aura level 0..1
  fighterB      : vec4f,     // xyz pelvis position of fighter 1, w aura level 0..1
  misc          : vec4f,     // x tan(fovY/2), y aspect, z real dt, w quality tier (0 low .. 3 ultra)
};

// Point light when posA == posB, capsule (line) light otherwise.
struct Light {
  posA  : vec3f, range  : f32,   // light has zero effect beyond `range` metres
  posB  : vec3f, size   : f32,   // emitter radius in metres (widens specular)
  color : vec3f, kind   : f32,   // radiant intensity (W/sr-like, HDR); kind 0 = normal, 1 = characters only, 2 = world only
};

// Moving body parts and energy volumes. Dirt collides with them, GI traces them.
struct Capsule {
  a : vec3f, r     : f32,
  b : vec3f, owner : f32,        // 0/1 fighter index, 2+ = other
  va: vec3f, emit  : f32,        // velocity of end a (m/s); emit > 0 = glowing (probe rays pick it up)
  vb: vec3f, pad   : f32,        // velocity of end b (m/s)
  albedo : vec4f,                // rgb diffuse albedo (or emissive color when emit > 0)
};

@group(0) @binding(0) var<uniform>       frame    : Frame;
@group(0) @binding(1) var<storage, read> lights   : array<Light>;
@group(0) @binding(2) var<storage, read> capsules : array<Capsule>;
@group(0) @binding(3) var sLinear  : sampler;               // linear, clamp
@group(0) @binding(4) var sRepeat  : sampler;               // linear + mips, repeat
@group(0) @binding(5) var sPoint   : sampler;               // nearest, clamp
@group(0) @binding(6) var blueNoiseTex : texture_2d<f32>;   // 128x128 rgba8unorm, 4 independent channels
@group(0) @binding(7) var heightTex    : texture_2d<f32>;   // heightfield rgba16float: r height (m), g loose/disturbed 0..1, b damp/dark fresh soil 0..1, a heat/glow 0..1+

// ---- heightfield -----------------------------------------------------------------------------
fn fieldUV(xz : vec2f) -> vec2f { return (xz - frame.field.xy) / frame.field.z; }
fn fieldInside(xz : vec2f) -> f32 {           // 1 inside the simulated square, fades to 0 over the last 5 %
  let d = abs(fieldUV(xz) * 2.0 - 1.0);
  return 1.0 - smoothstep(0.90, 1.0, max(d.x, d.y));
}
fn fieldAt(xz : vec2f) -> vec4f { return textureSampleLevel(heightTex, sLinear, fieldUV(xz), 0.0); }
fn heightAt(xz : vec2f) -> f32 { return fieldAt(xz).r; }
fn heightNormal(xz : vec2f) -> vec3f {
  let e = frame.field.z / frame.field.w;
  let l = heightAt(xz - vec2f(e, 0.0)); let r = heightAt(xz + vec2f(e, 0.0));
  let d = heightAt(xz - vec2f(0.0, e)); let u = heightAt(xz + vec2f(0.0, e));
  return normalize(vec3f(l - r, 2.0 * e, d - u));
}

// ---- depth and position reconstruction -------------------------------------------------------
// Scene depth is Godot's reversed Z: 1 at near, 0 at far and on the sky. uv has its origin top-left, NDC y points up.
// Never test depth >= 1.0 for the sky, use isSky(linear depth).
fn uvToNdc(uv : vec2f) -> vec2f { return vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0); }
fn ndcToUv(ndc : vec2f) -> vec2f { return vec2f(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5); }
fn worldFromDepth(uv : vec2f, depth : f32) -> vec3f {
  let h = frame.invViewProj * vec4f(uvToNdc(uv), depth, 1.0);
  return h.xyz / h.w;
}
fn linearDepth(depth : f32) -> f32 {          // positive distance along the view axis (m)
  return frame.proj[3][2] / (depth + frame.proj[2][2]);
}
fn isSky(linZ : f32) -> bool { return linZ > frame.prevCamPos.w * 0.995; }
fn viewPosFromLinear(uv : vec2f, linZ : f32) -> vec3f {   // view space (camera looks down -Z)
  let ndc = uvToNdc(uv);
  return vec3f((ndc.x + frame.proj[2][0]) / frame.proj[0][0], (ndc.y + frame.proj[2][1]) / frame.proj[1][1], -1.0) * linZ;
}
fn projectPrev(P : vec3f) -> vec3f {          // previous-frame uv (xy) and depth (z)
  let h = frame.prevViewProjNJ * vec4f(P, 1.0);
  return vec3f(ndcToUv(h.xy / h.w), h.z / h.w);
}
fn blueNoise(pix : vec2u, k : u32) -> vec4f { // spatial blue noise, animated with the golden ratio
  let t = textureLoad(blueNoiseTex, (pix + vec2u(k * 37u, k * 71u)) & vec2u(127u), 0);
  return fract(t + f32(frame.counts.z & 63u) * vec4f(0.61803399, 0.75487767, 0.56984029, 0.81917251));
}
