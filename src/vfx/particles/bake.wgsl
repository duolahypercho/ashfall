// Load-time bake of the smoke flipbooks. Per frame: procedural 3D density (curl-advected) -> six axis-aligned
// light sweeps (a prefix sum per column, so self-shadowing costs O(voxels)) -> one view march per pixel.
#include <frame>
#include <common>

const VN : i32 = 96;        // density volume
const TILE : u32 = 256u;    // pixels per flipbook frame
const FRAMES : f32 = 64.0;

// ---- tiling noise, generated once ------------------------------------------------------------
@group(1) @binding(0) var noiseOut : texture_storage_3d<rgba8unorm, write>;

fn wrapI(p : vec3i, n : i32) -> vec3i { return ((p % vec3i(n)) + vec3i(n)) % vec3i(n); }
fn pnoise(p : vec3f, period : i32) -> f32 {
  let i = vec3i(floor(p)); let f = fract(p);
  let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  var r : array<f32, 8>;
  for (var k = 0; k < 8; k++) {
    let o = vec3i(k & 1, (k >> 1) & 1, (k >> 2) & 1);
    r[k] = dot(normalize(hash33(wrapI(i + o, period) + vec3i(period * 7)) * 2.0 - 1.0), f - vec3f(o));
  }
  return mix(mix(mix(r[0], r[1], u.x), mix(r[2], r[3], u.x), u.y), mix(mix(r[4], r[5], u.x), mix(r[6], r[7], u.x), u.y), u.z);
}
fn worley(p : vec3f, period : i32) -> f32 {      // 1 at cell centres: round billows
  let i = vec3i(floor(p)); let f = fract(p); var best = 4.0;
  for (var z = -1; z <= 1; z++) { for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let g = vec3i(x, y, z);
    let d = vec3f(g) + hash33(wrapI(i + g, period) + vec3i(period * 13)) - f;
    best = min(best, dot(d, d));
  } } }
  return 1.0 - sat(sqrt(best));
}
fn pfbm(p : vec3f, base : i32) -> f32 {
  var s = 0.0; var a = 0.55; var f = base;
  for (var o = 0; o < 4; o++) { s += a * pnoise(p * f32(f), f); a *= 0.5; f *= 2; }
  return s;
}

// r: perlin fbm, g: billow (worley fbm), b: second perlin, a: fine billow. 4 base cells per tile.
@compute @workgroup_size(4, 4, 4) fn noiseShape(@builtin(global_invocation_id) id : vec3u) {
  let p = (vec3f(id) + 0.5) / vec3f(textureDimensions(noiseOut));
  let r = pfbm(p, 4) * 0.9 + 0.5;
  let g = worley(p * 4.0, 4) * 0.65 + worley(p * 8.0, 8) * 0.25 + worley(p * 16.0, 16) * 0.1;
  let b = pfbm(p + vec3f(0.37, 0.61, 0.13), 6) * 0.9 + 0.5;
  let a = worley(p * 10.0, 10) * 0.65 + worley(p * 20.0, 20) * 0.35;
  textureStore(noiseOut, id, vec4f(r, g, b, a));
}

fn pot(p : vec3f) -> vec3f {
  return vec3f(pnoise(p * 4.0, 4) + 0.5 * pnoise(p * 8.0, 8), pnoise(p * 4.0 + 1.7, 4) + 0.5 * pnoise(p * 8.0 + 3.1, 8), pnoise(p * 4.0 + 5.2, 4) + 0.5 * pnoise(p * 8.0 + 7.9, 8));
}
@compute @workgroup_size(4, 4, 4) fn noiseCurl(@builtin(global_invocation_id) id : vec3u) {
  let p = (vec3f(id) + 0.5) / vec3f(textureDimensions(noiseOut));
  let e = 0.02;
  let dx = (pot(p + vec3f(e, 0, 0)) - pot(p - vec3f(e, 0, 0))) / (2.0 * e);
  let dy = (pot(p + vec3f(0, e, 0)) - pot(p - vec3f(0, e, 0))) / (2.0 * e);
  let dz = (pot(p + vec3f(0, 0, e)) - pot(p - vec3f(0, 0, e))) / (2.0 * e);
  let c = vec3f(dy.z - dz.y, dz.x - dx.z, dx.y - dy.x) * 0.055;
  textureStore(noiseOut, id, vec4f(c * 0.5 + 0.5, 1.0));
}

// ---- flipbook frames -------------------------------------------------------------------------
struct Job { v : u32, f : u32, pad0 : u32, pad1 : u32 };
@group(2) @binding(0) var<uniform> job : Job;

@group(1) @binding(1) var shapeTex : texture_3d<f32>;
@group(1) @binding(2) var curlTex : texture_3d<f32>;
@group(1) @binding(3) var densOut : texture_storage_3d<rgba16float, write>;

fn N(p : vec3f) -> vec4f { return textureSampleLevel(shapeTex, sRepeat, p, 0.0); }
fn C(p : vec3f) -> vec3f { return textureSampleLevel(curlTex, sRepeat, p, 0.0).xyz * 2.0 - 1.0; }

fn smaxk(a : f32, b : f32, k : f32) -> f32 { let h = sat(0.5 + 0.5 * (a - b) / k); return mix(b, a, h) + k * h * (1.0 - h); }
// Inside distance of a cluster of round billows spread evenly over a ball, each swelling in its own time.
// The silhouette stays cauliflower-round however far the churn inside has gone.
fn cluster(p : vec3f, v : u32, R : f32, t : f32) -> f32 {
  var d = R * 0.70 - length(p);
  for (var i = 0; i < 13; i++) {
    let h = hash33(vec3i(i, i32(v) * 17 + 5, 3));
    let y = 1.0 - (f32(i) + 0.5) / 13.0 * 2.0; let a = f32(i) * 2.39996 + h.x * 0.8; let c = sqrt(1.0 - y * y);
    let r = R * (0.30 + 0.24 * h.y) * mix(0.70, 1.0, smoothstep(0.0, 0.2 + 0.4 * h.z, t));
    d = smaxk(d, r - length(p - vec3f(cos(a) * c, y, sin(a) * c) * R * (0.56 + 0.14 * h.z)), 0.035);
  }
  return d;
}

// returns density, heat. p in [-1, 1]^3 (+z toward the camera), t 0..1 over the flipbook
fn densityAt(p : vec3f, v : u32, t : f32) -> vec2f {
  let off = vec3f(f32(v) * 0.273, f32(v) * 0.619, f32(v) * 0.137);
  var q = p * 1.14;                                 // margin, so billows never reach the tile mask and print a circle

  if (v == 3u) {                                   // ground roll: the leading end curls over itself
    let c = vec2f(0.26, -0.12); let d = q.xy - c;
    q = vec3f(c + rot2(t * 1.1 * exp(-dot(d, d) * 6.0)) * d, q.z);
  }
  let still = q;

  // backward advection through a drifting curl field: the churn grows with time
  let amp = mix(0.05, 0.40, t) * select(select(1.0, 1.7, v == 2u), 1.25, v == 3u);
  for (var k = 0; k < 3; k++) { q -= C(q * 0.27 + off + vec3f(0.0, -t * 0.16, t * 0.07)) * (amp / 3.0); }

  // the body barely follows the flow, the folds follow it halfway: full advection tears the ball into a pointed star
  let body = mix(still, q, 0.22);
  if (v != 2u) { q = mix(still, q, 0.5); }

  let grow = 1.0 - exp(-t * 6.0);
  let n = N(q * 0.34 + off + vec3f(0.0, -t * 0.09, 0.0));
  let fine = N(q * 0.86 + off.zxy - vec3f(0.0, t * 0.22, 0.0));
  var dens = 0.0;
  var heat = 0.0;

  if (v == 0u) {                                   // billowing dust puff
    let R = 0.62 + 0.18 * grow;
    let d = cluster(body, v, R, t) + (n.g - 0.55) * 0.34 + (fine.g - 0.5) * 0.20;
    dens = smoothstep(0.0, 0.08, d) * (0.55 + 0.9 * n.b);
    dens = sat(dens - (1.0 - fine.a) * mix(0.10, 1.15, t * t) - smoothstep(0.45, 1.0, t) * (1.0 - n.g) * 0.7);
  } else if (v == 1u) {                            // explosion ball: cauliflower with a hot core
    let R = 0.60 + 0.22 * grow;
    let d = cluster(body, v, R, t) + (n.g - 0.55) * 0.36 + (fine.g - 0.5) * 0.24;
    dens = smoothstep(0.0, 0.05, d) * (0.8 + 0.5 * n.b);
    dens = sat(dens - (1.0 - fine.a) * t * t * 0.95 - smoothstep(0.6, 1.0, t) * (1.0 - n.g) * 0.55);
    let core = sat(1.0 - length(q) / (R * 1.25));
    let crack = smoothstep(0.62, 0.30, fine.g * 0.55 + n.g * 0.45);      // fire shows in the creases between billows
    let cool = 1.0 - smoothstep(0.04, 0.62, t);
    heat = sat((core * 1.5 + crack * 0.9) * cool + core * core * 0.6 * (1.0 - smoothstep(0.3, 0.9, t)) + (1.0 - smoothstep(0.0, 0.14, t)) * 0.7);
  } else if (v == 2u) {                            // thin wisp: ridged sheets and filaments
    let w = N(q * vec3f(0.30, 0.55, 0.55) + off);
    let ridge = 1.0 - abs(w.r * 2.0 - 1.0);
    let r2 = length(q * vec3f(0.95, 1.55, 1.3));
    let body = sat((0.55 + 0.2 * grow - r2 + (n.g - 0.45) * 0.95 + (fine.g - 0.45) * 0.4) * 2.6);
    dens = body * smoothstep(0.80, 1.0, ridge + (fine.g - 0.5) * 0.4) * 1.5;
    dens = sat(dens - (1.0 - fine.a) * t * 0.7);
  } else {                                         // ground-hugging roll: low, wide, flat bottom
    let s = vec3f(body.x * 0.92, (body.y + 0.18) * 1.42, body.z * 1.10);
    let R = 0.70 + 0.20 * grow;
    let d = cluster(s, v, R, t) + (n.g - 0.55) * 0.40 + (fine.g - 0.5) * 0.26;
    dens = smoothstep(0.0, 0.09, d) * (0.6 + 0.8 * n.b) * smoothstep(-0.62, -0.40, q.y);
    dens = sat(dens - (1.0 - fine.a) * mix(0.12, 1.1, t * t) - smoothstep(0.5, 1.0, t) * (1.0 - n.g) * 0.6);
  }
  let edge = 1.0 - smoothstep(0.82, 0.95, max(length(p.xy), abs(p.z)));   // keeps every frame inside its tile
  return vec2f(dens * edge, heat);
}

@compute @workgroup_size(4, 4, 4) fn density(@builtin(global_invocation_id) id : vec3u) {
  let p = (vec3f(id) + 0.5) / f32(VN) * 2.0 - 1.0;
  let d = densityAt(p, job.v, f32(job.f) / (FRAMES - 1.0));
  textureStore(densOut, id, vec4f(d, 0.0, 1.0));
}

// ---- light sweeps ----------------------------------------------------------------------------
@group(1) @binding(4) var densTex : texture_3d<f32>;
@group(1) @binding(5) var<storage, read_write> light : array<f32>;
override AXIS : u32 = 0u;

fn voxel(a : i32, b : i32, i : i32) -> vec3i {
  if (AXIS == 0u) { return vec3i(i, a, b); }
  if (AXIS == 1u) { return vec3i(a, i, b); }
  return vec3i(a, b, i);
}
// multiple scattering stand-in: light reaches deeper than single scattering would let it
fn trans(tau : f32) -> f32 { return mix(exp(-tau), exp(-tau * 0.22), 0.28); }

@compute @workgroup_size(8, 8) fn sweep(@builtin(global_invocation_id) id : vec3u) {
  let a = i32(id.x); let b = i32(id.y);
  let k = select(7.5, 9.5, job.v == 1u) * (2.0 / f32(VN));
  var acc = 0.0;
  for (var i = VN - 1; i >= 0; i--) {              // light entering from the + side
    let p = voxel(a, b, i); let d = textureLoad(densTex, p, 0).r * k;
    light[u32((p.z * VN + p.y) * VN + p.x) * 6u + AXIS * 2u] = trans(acc + d * 0.5); acc += d;
  }
  acc = 0.0;
  for (var i = 0; i < VN; i++) {
    let p = voxel(a, b, i); let d = textureLoad(densTex, p, 0).r * k;
    light[u32((p.z * VN + p.y) * VN + p.x) * 6u + AXIS * 2u + 1u] = trans(acc + d * 0.5); acc += d;
  }
}

@group(1) @binding(6) var<storage, read> lightR : array<f32>;
@group(1) @binding(7) var laOut : texture_storage_3d<rgba8unorm, write>;
@group(1) @binding(8) var lbOut : texture_storage_3d<rgba8unorm, write>;

@compute @workgroup_size(4, 4, 4) fn pack(@builtin(global_invocation_id) id : vec3u) {
  let i = ((id.z * u32(VN) + id.y) * u32(VN) + id.x) * 6u;
  textureStore(laOut, id, vec4f(lightR[i], lightR[i + 1u], lightR[i + 2u], lightR[i + 3u]));
  textureStore(lbOut, id, vec4f(lightR[i + 4u], lightR[i + 5u], 0.0, 1.0));
}

// ---- view march ------------------------------------------------------------------------------
@group(1) @binding(9) var laTex : texture_3d<f32>;
@group(1) @binding(10) var lbTex : texture_3d<f32>;
@group(1) @binding(11) var atlasA : texture_storage_2d_array<rgba8unorm, write>;   // transmittance +X -X +Y -Y
@group(1) @binding(12) var atlasB : texture_storage_2d_array<rgba8unorm, write>;   // +Z -Z, opacity, heat

@compute @workgroup_size(8, 8) fn march(@builtin(global_invocation_id) id : vec3u) {
  let px = vec2f(id.xy) + 0.5;
  let xy = vec2f(px.x / f32(TILE) * 2.0 - 1.0, 1.0 - px.y / f32(TILE) * 2.0);
  let steps = 112;
  let dz = 2.0 / f32(steps);
  let sigma = select(select(11.0, 16.0, job.v == 1u), 7.0, job.v == 2u);
  var T = 1.0; var la = vec4f(0.0); var lb = vec2f(0.0); var heat = 0.0; var w = 0.0;
  let jitter = f32(pcg(id.x * 1973u + id.y * 9277u + job.f * 26699u) & 255u) / 255.0;
  for (var i = 0; i < steps; i++) {
    let z = 1.0 - (f32(i) + jitter) * dz;
    let uvw = vec3f(xy, z) * 0.5 + 0.5;
    let s = textureSampleLevel(densTex, sLinear, uvw, 0.0);
    if (s.r > 0.002) {
      let a = 1.0 - exp(-s.r * sigma * dz);
      let c = T * a;
      la += textureSampleLevel(laTex, sLinear, uvw, 0.0) * c;
      lb += textureSampleLevel(lbTex, sLinear, uvw, 0.0).rg * c;
      heat += s.g * c; w += c;
      T *= 1.0 - a;
      if (T < 0.01) { break; }
    }
  }
  if (w > 1e-4) { la /= w; lb /= w; heat /= w; } else { la = vec4f(1.0); lb = vec2f(1.0); }
  let tile = vec2u(job.f % 8u, job.f / 8u) * TILE;
  textureStore(atlasA, tile + id.xy, job.v, la);
  textureStore(atlasB, tile + id.xy, job.v, vec4f(lb, w, heat));
}

// ---- mips ------------------------------------------------------------------------------------
@group(1) @binding(13) var mipSrc : texture_2d_array<f32>;
@group(1) @binding(14) var mipDst : texture_storage_2d_array<rgba8unorm, write>;
@compute @workgroup_size(8, 8) fn mip(@builtin(global_invocation_id) id : vec3u) {
  let size = textureDimensions(mipDst);
  if (id.x >= size.x || id.y >= size.y || id.z >= textureNumLayers(mipDst)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / vec2f(size);
  textureStore(mipDst, id.xy, id.z, textureSampleLevel(mipSrc, sLinear, uv, i32(id.z), 0.0));
}
