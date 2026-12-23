// Sky bake: gradient + torn cirrus + broken cloud bands + a volcanic ash plume. rgb radiance (sun disc excluded), a = transmittance toward space.
// The fight camera only sees about 0..13 degrees of elevation, so the interesting structure lives low.
#include <frame>
#include <common>
#include <sky>

@group(1) @binding(0) var<uniform> tile : vec4u;
@group(1) @binding(1) var noiseTex : texture_3d<f32>;
@group(1) @binding(2) var dst : texture_storage_2d<rgba16float, write>;

fn nz(p : vec3f) -> vec4f { return textureSampleLevel(noiseTex, sRepeat, p, 0.0); }
fn hg(c : f32, g : f32) -> f32 { let g2 = g * g; return (1.0 - g2) / (4.0 * PI * pow(1.0 + g2 - 2.0 * g * c, 1.5)); }
fn azimuth(d : vec3f) -> f32 { return atan2(d.x, -d.z); }   // 0 = straight ahead (-Z), positive to the right

fn gradient(d : vec3f) -> vec3f {
  let el = max(d.y, 0.0);
  let s = max(dot(d, frame.sunDir.xyz), 0.0);
  let flat_ = max(dot(normalize(d.xz + vec2f(1e-5)), normalize(frame.sunDir.xz)), 0.0);
  let warm = pow(flat_, 3.0);
  let horizon = mix(vec3f(0.42, 0.19, 0.25), vec3f(1.75, 0.66, 0.21), warm);
  let band = mix(vec3f(0.21, 0.115, 0.23), vec3f(0.78, 0.27, 0.18), warm);
  let upper = vec3f(0.085, 0.165, 0.31);
  let zenith = vec3f(0.050, 0.135, 0.26);
  var c = mix(horizon, band, smoothstep(0.0, 0.10, el));
  c = mix(c, upper, smoothstep(0.07, 0.34, el));
  c = mix(c, zenith, smoothstep(0.30, 0.95, el));
  // the calm bright gap the fighters read against
  let gap = exp(-sq(azimuth(d) / 0.42)) * exp(-el / 0.10);
  c += vec3f(0.62, 0.36, 0.20) * gap;
  c += vec3f(0.65, 0.27, 0.08) * pow(s, 10.0) + vec3f(1.9, 1.0, 0.38) * pow(s, 100.0) + vec3f(4.0, 2.7, 1.4) * pow(s, 900.0);
  return c;
}

fn cirrus(d : vec3f, base : vec3f) -> vec4f {
  let p = d.xz / (d.y + 0.11);
  let r = rot2(0.34) * p;
  let warp = vec2f(nz(vec3f(r * 0.09, 0.13)).r, nz(vec3f(r * 0.09, 0.57)).r) - 0.5;
  let q = r + warp * 1.7;
  let a = nz(vec3f(q.x * 0.045, q.y * 0.33, 0.31)).r;
  let b = nz(vec3f(q.x * 0.16, q.y * 1.35, 0.77)).r;
  let c = nz(vec3f(q.x * 0.55, q.y * 4.3, 0.19)).b;
  var dens = smoothstep(0.50, 0.78, a * 0.55 + b * 0.34 + c * 0.17);
  dens *= smoothstep(0.34, 0.60, nz(vec3f(p * 0.055, 0.9)).r);   // torn into separate flocks
  dens *= smoothstep(0.015, 0.09, d.y) * (1.0 - smoothstep(0.55, 0.9, d.y));
  if (dens <= 0.0) { return vec4f(base, 1.0); }
  let s = dot(d, frame.sunDir.xyz);
  let lit = mix(vec3f(0.46, 0.15, 0.19), vec3f(1.7, 0.66, 0.26), pow(sat(s), 2.0)) + vec3f(3.0, 1.7, 0.7) * pow(sat(s), 24.0);
  let high = smoothstep(0.12, 0.5, d.y);
  let col = mix(lit, vec3f(0.20, 0.17, 0.36), high * 0.75);
  let alpha = dens * 0.86;
  return vec4f(mix(base, col, alpha), 1.0 - alpha);
}

fn bankDensity(p : vec3f) -> f32 {
  let h = (p.y - 1.0) / 0.34;
  if (h < 0.0 || h > 1.0) { return 0.0; }
  let base = nz(p * vec3f(0.052, 0.34, 0.115));
  let cover = nz(vec3f(p.x * 0.017, 0.4, p.z * 0.033)).r;
  var d = base.r * 0.62 + base.g * 0.38 - 0.62 + (cover - 0.5) * 0.75;
  d -= (1.0 - nz(p * vec3f(0.28, 0.8, 0.45)).g) * 0.17 + (0.5 - nz(p * 1.1).b) * 0.07;
  let profile = smoothstep(0.0, 0.18, h) * (1.0 - smoothstep(0.45, 1.0, h));
  return sat(d * 5.0) * profile;
}

// broken bands of cloud near the horizon, lit from the sun side
fn bank(d : vec3f, behind : vec4f, jitter : f32) -> vec4f {
  if (d.y < 0.004) { return behind; }
  let t0 = 1.0 / (d.y + 0.028); let t1 = 1.34 / (d.y + 0.028);
  let n = 40; let dt = (t1 - t0) / f32(n);
  let L = frame.sunDir.xyz;
  let s = dot(d, L);
  let phase = mix(hg(s, 0.72), hg(s, -0.15), 0.25);
  var trans = 1.0; var col = vec3f(0.0);
  for (var i = 0; i < n; i++) {
    let t = t0 + (f32(i) + jitter) * dt;
    var p = d * t; p.y = 1.0 + (d.y + 0.028) * t - 1.0;
    let dens = bankDensity(p);
    if (dens <= 0.002) { continue; }
    var od = 0.0;
    for (var k = 1; k <= 5; k++) { od += bankDensity(p + L * (f32(k) * 0.075)) * 0.075; }
    let sunT = exp(-od * 17.0);
    let amb = mix(vec3f(0.10, 0.052, 0.11), vec3f(0.17, 0.11, 0.22), sat((p.y - 1.0) / 0.34));
    let light = vec3f(4.6, 2.0, 0.75) * sunT * (0.16 + phase * 3.2) + amb;
    let a = 1.0 - exp(-dens * dt * 6.5);
    col += trans * a * light;
    trans *= 1.0 - a;
    if (trans < 0.02) { break; }
  }
  let fade = smoothstep(0.004, 0.05, d.y);
  // distance haze: far cloud melts into the horizon color
  let haze = exp(-t0 * 0.028);
  let c = col + behind.rgb * trans;
  return vec4f(mix(behind.rgb, c, fade * haze), mix(1.0, trans, fade * haze) * behind.a);
}

// ash column rising from beyond the rim, leaning downwind toward the sun
fn plumeCenter(y : f32) -> vec3f {
  let az = -0.36;
  let lean = y * y * 0.055 + y * 0.10;
  return vec3f(sin(az) * 10.0 + lean + 0.20 * sin(y * 2.1 + 1.0), y, -cos(az) * 10.0 + 0.15 * sin(y * 1.7));
}
fn plumeRadius(y : f32) -> f32 { return 0.34 + y * 0.20 + smoothstep(3.0, 4.6, y) * 0.9; }
fn plumeDensity(p : vec3f, detail : bool) -> f32 {
  if (p.y < 0.0 || p.y > 5.6) { return 0.0; }
  let c = plumeCenter(p.y);
  let r = plumeRadius(p.y);
  var q = p - c;
  q.x /= 1.0 + smoothstep(2.8, 5.0, p.y) * 0.9;            // the top shears into an anvil
  let rad = length(q) / r;
  if (rad > 1.7) { return 0.0; }
  let n1 = nz(p * 0.21 + vec3f(0.0, -0.05, 0.0));
  var v = 1.0 - rad + (n1.g - 0.52) * 2.0 + (n1.r - 0.5) * 1.1;
  if (detail) { let n2 = nz(p * 0.77); v += (n2.g - 0.55) * 0.65 + (nz(p * 2.3).b - 0.5) * 0.22; }
  return sat(v * 3.2) * (1.0 - smoothstep(4.4, 5.6, p.y));
}
fn plume(d : vec3f, behind : vec4f, jitter : f32) -> vec4f {
  let az = azimuth(d);
  if (az < -0.95 || az > 0.55 || d.y < -0.01 || d.y > 0.62) { return behind; }
  let L = frame.sunDir.xyz;
  let n = 90; let t0 = 7.4; let t1 = 13.6; let dt = (t1 - t0) / f32(n);
  let s = dot(d, L);
  let phase = mix(hg(s, 0.62), hg(s, -0.1), 0.3);
  var trans = 1.0; var col = vec3f(0.0);
  for (var i = 0; i < n; i++) {
    let p = d * (t0 + (f32(i) + jitter) * dt);
    let dens = plumeDensity(p, true);
    if (dens <= 0.002) { continue; }
    var od = 0.0;
    var st = 0.07;
    var lp = p;
    for (var k = 0; k < 7; k++) { lp += L * st; od += plumeDensity(lp, false) * st; st *= 1.4; }
    let sunT = exp(-od * 5.5);
    let edge = 1.0 - dens;                                  // thin fringe scatters forward: the silver lining
    let light = vec3f(7.5, 3.5, 1.3) * sunT * (0.04 + phase * (0.8 + 2.6 * edge)) + mix(vec3f(0.048, 0.028, 0.048), vec3f(0.062, 0.052, 0.10), sat(p.y * 0.25));
    let a = 1.0 - exp(-dens * dt * 5.0);
    col += trans * a * light * mix(0.75, 1.0, nz(p * 0.5).r);
    trans *= 1.0 - a;
    if (trans < 0.015) { break; }
  }
  // aerial perspective on the column itself, stronger near its foot
  let hz = 0.20 + 0.55 * exp(-d.y / 0.05);
  col = mix(col, behind.rgb * (1.0 - trans), hz * 0.7);
  return vec4f(behind.rgb * trans + col, behind.a * trans);
}

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = id.xy + tile.xy;
  let size = vec2f(textureDimensions(dst));
  let d = skyDir((vec2f(p) + 0.5) / size);
  var c : vec4f;
  if (d.y < -0.03) {
    let g = vec3f(0.13, 0.078, 0.055);
    c = vec4f(mix(gradient(vec3f(d.x, 0.0, d.z)) * 0.7, g, sat((-d.y - 0.03) * 7.0)), 0.0);
  } else {
    let up = vec3f(d.x, max(d.y, 0.0), d.z);
    let jitter = ign(vec2f(p), 0.0);
    c = cirrus(up, gradient(up));
    c = bank(up, c, jitter);
    c = plume(up, c, fract(jitter + 0.37));
    // warm dust sitting on the horizon
    let flat_ = max(dot(normalize(d.xz + vec2f(1e-5)), normalize(frame.sunDir.xz)), 0.0);
    let dust = exp(-max(d.y, 0.0) / 0.035);
    c = vec4f(mix(c.rgb, mix(vec3f(0.36, 0.17, 0.20), vec3f(1.5, 0.62, 0.22), pow(flat_, 3.0)), dust * 0.55), c.a * (1.0 - dust * 0.6));
  }
  textureStore(dst, p, c);
}
