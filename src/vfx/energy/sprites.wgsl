// Designed-shape quads. Each type is a drawn silhouette with hard cel bands, animated by its normalized age t.
#include <frame>
#include <common>
struct Sprite { c : vec3f, kind : f32, u : vec3f, t : f32, v : vec3f, seed : f32, pal : f32, intensity : f32, p0 : f32, p1 : f32, alpha : f32, pull : f32, p2 : f32, pad : f32 };
@group(1) @binding(0) var<storage, read> S : array<Sprite>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var idTex : texture_2d<f32>;
#include <fx-energy>

struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32, @location(2) z : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(-1, -1), vec2f(1, -1), vec2f(-1, 1), vec2f(-1, 1), vec2f(1, -1), vec2f(1, 1));
  let s = S[ii]; let q = corner[vi];
  var w = s.c + s.u * q.x + s.v * q.y;
  if (s.pull != 0.0) { let d = frame.camPos.xyz - w; let l = length(d); w += d * (min(s.pull, l * 0.6) / l); }
  var o : O; o.p = frame.viewProj * vec4f(w, 1.0); o.q = q; o.i = ii; o.z = o.p.w;
  return o;
}

fn angDiff(a : f32, b : f32) -> f32 { return abs(fract((a - b) / TAU + 0.5) - 0.5) * TAU; }

// ---- impact star: a few long tapered spikes, biased along +x (the hit direction), hollowing out as it dies
fn star(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let t = s.t; let n = i32(s.p0); let bias = s.p1; let pal = i32(s.pal);
  let r = length(q); let a = atan2(q.y, q.x);
  let grow = 1.0 - pow(1.0 - sat(t * 2.6), 3.0);
  var reach = 0.10 * (1.0 - t); var reach2 = reach;
  for (var k = 0; k < n; k++) {
    let h = hash33(vec3i(k, i32(s.seed * 977.0), 3));
    let ang = (f32(k) + h.x * 0.9) / f32(n) * TAU;
    let along = max(cos(ang), 0.0);
    let big = select(0.30, 0.66, k % 4 == 0);
    let len = (big + h.y * 0.34) * (1.0 + bias * along * along * 1.1) / (1.0 + bias * 0.9) * (0.45 + 0.55 * grow);
    let wid = select(0.19, 0.34, k % 4 == 0) * (0.5 + h.z) * (1.0 - 0.55 * t);
    let d = angDiff(a, ang) * max(r, 0.12);
    // straight-edged tapered spike: half width shrinks linearly to the tip
    let taper = sat(1.0 - r / len);
    let half = wid * taper * 0.85;
    if (d < half) { reach = max(reach, len); reach2 = max(reach2, len * (1.0 - d / max(half, 1e-4))); }
    else { reach = max(reach, len * (1.0 - d / (wid * 0.85 + 1e-4))); }
  }
  let inner = 0.19 * grow * (1.0 - t);
  let edge = max(reach, inner);
  // erosion: the centre burns out first and noise chews the rest
  let er = nz(q * 0.55 + vec2f(s.seed, s.seed * 1.7)).r;
  let hole = smoothstep(0.30, 1.0, t) * (edge * 1.1);
  let cover = aa(r, edge, w) * aa(hole + (er - 0.5) * 0.25 * t, r, w) * step(smoothstep(0.55, 1.0, t) * 0.95, er + 0.02);
  if (cover <= 0.001) { return o; }
  let rel = r / max(edge, 1e-3);
  let hot = 1.0 - smoothstep(0.05, 0.6, t);
  var c = P_FRINGE[pal] * 1.6;
  if (rel < 0.82 || reach2 > r * 1.25) { c = P_MAIN[pal] * 3.2; }
  if (rel < 0.68 * (1.0 - t * 0.6) + 0.06) { c = P_HOT[pal] * 6.0; }
  if (rel < 0.52 * (1.0 - t)) { c = P_CORE[pal] * (9.0 + 14.0 * hot); }
  over(&o, c * s.intensity, 0.94, cover);
  // dark ink rim just outside the shape, gives it a cel silhouette on bright ground
  let rim = aa(r, edge + 0.028, w) * (1.0 - aa(r, edge, w)) * (1.0 - t) * step(inner + 0.02, r);
  over(&o, P_DEEP[pal], 0.75, rim);
  return o;
}

fn core(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  let a = atan2(q.y, q.x);
  // a pinched four-point glint with a torn edge, never a plain disc
  let aq = pow(abs(q), vec2f(0.72));
  let r = pow(aq.x + aq.y, 1.0 / 0.72) * 0.82 * (1.0 + 0.3 * (nz(vec2f(a * 0.55, s.seed)).a - 0.5));
  let k = 1.0 - t;
  if (r < 1.0) {
    let glow = sq(1.0 - r);
    over(&o, P_MAIN[pal] * 2.0 * glow * s.intensity * k, 0.0, 1.0);
    over(&o, P_HOT[pal] * 4.0 * s.intensity, 0.9, aa(r, 0.62 * k + 0.05, w));
    over(&o, P_CORE[pal] * (12.0 + 26.0 * k * k) * s.intensity, 1.0, aa(r, 0.44 * k, w));
  }
  return o;
}

fn ring(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  let a = atan2(q.y, q.x); let r = length(q);
  let e = 1.0 - pow(1.0 - t, 3.0);
  let R = mix(0.18, 0.96, e);
  let n = nz(vec2f(a / TAU * 2.0, s.seed)).r;
  let th = s.p0 * sq(1.0 - t) * (0.25 + n * 0.8) + 0.004;
  let brk = step(t * 1.15 - 0.25, nz(vec2f(a / TAU * 3.0 + 0.3, s.seed * 2.0)).g);
  let outer = aa(r, R, w) * aa(R - th, r, w) * brk;
  over(&o, P_MAIN[pal] * 3.0 * s.intensity, 0.9, outer);
  over(&o, P_CORE[pal] * 10.0 * s.intensity, 1.0, outer * aa(r, R - th * 0.45, w) * step(t, 0.45));
  let lip = aa(r, R - th, w) * aa(R - th * 2.6, r, w) * brk;
  over(&o, P_FRINGE[pal] * 1.3 * s.intensity, 0.55 * (1.0 - t), lip);
  return o;
}

fn shard(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  // irregular four-sided splinter
  let d = abs(q.x) * select(1.0, 1.5, q.x < 0.0) + abs(q.y + q.x * 0.22) * 1.05;
  let k = 1.0 - smoothstep(0.55, 1.0, t);
  let cover = aa(d, k, w * 2.0);
  over(&o, P_DEEP[pal], 0.85, cover);
  over(&o, P_MAIN[pal] * 3.0 * s.intensity, 0.9, aa(d, k * 0.72, w * 2.0));
  over(&o, P_CORE[pal] * 9.0 * s.intensity, 1.0, aa(d, k * 0.38, w * 2.0) * step(q.y, 0.05));
  return o;
}

// ---- block barrier: angular hexagonal plate, flashes, then cracks and drops apart
fn plate(s : Sprite, qIn : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  var q = qIn;
  let v = voronoi2(q * 2.3 + s.seed * 7.0);
  let drop = smoothstep(0.42, 1.0, t);
  q += (vec2f(fract(v.z * 7.3), fract(v.z * 13.1)) - 0.5) * drop * 0.55 + vec2f(0.0, drop * drop * 0.3);
  if (drop > 0.0 && fract(v.z * 3.7) < drop * 0.9) { return o; }
  let p = abs(q);
  let hex = max(p.x * 1.62, p.y * 0.96 + p.x * 0.72);
  let pop = 0.78 + 0.22 * sat(t * 9.0);
  let d = hex / pop;
  if (d > 1.06) { return o; }
  let flash = 1.0 - smoothstep(0.0, 0.22, t);
  let fade = 1.0 - smoothstep(0.7, 1.0, t);
  over(&o, P_MAIN[pal] * (0.55 + 5.0 * flash), 0.30 + 0.4 * flash, aa(d, 1.0, w) * fade);
  // bevel frame and an inner hexagon
  over(&o, P_HOT[pal] * (4.0 + 6.0 * flash), 0.95, aa(d, 1.0, w) * aa(0.88, d, w) * fade);
  over(&o, P_HOT[pal] * 2.5, 0.6, aa(d, 0.62, w) * aa(0.585, d, w) * fade);
  over(&o, P_DEEP[pal], 0.8, aa(d, 1.06, w) * aa(1.0, d, w) * fade);
  // cracks radiating from the contact point
  let crack = aa(v.y, 0.035 + 0.05 * (1.0 - length(q)), 0.012) * smoothstep(0.05, 0.16, t) * aa(length(qIn), 0.35 + t * 1.3, 0.05);
  over(&o, P_CORE[pal] * 11.0, 1.0, crack * aa(d, 0.98, w) * fade);
  over(&o, P_CORE[pal] * 22.0, 1.0, flash * aa(length(vec2f(qIn.x * 2.2, qIn.y)), 0.34, w * 2.0));
  return o;
}

// ---- crescent slash (clash): sharp lens shape that sweeps along x
fn slash(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  let head = mix(0.35, 1.0, sat(t * 9.0));
  let tail = smoothstep(0.2, 1.0, t) * 2.0 - 1.0;
  if (q.x > head || q.x < tail) { return o; }
  let lens = (1.0 - q.x * q.x);
  let y = q.y - (1.0 - q.x * q.x) * s.p0;
  let half = lens * lens * 0.55 * (1.0 - t * 0.8);
  let d = abs(y) / max(half, 1e-4);
  over(&o, P_DEEP[pal], 0.8, aa(d, 1.55, 0.08));
  over(&o, P_MAIN[pal] * 4.0 * s.intensity, 0.95, aa(d, 1.0, 0.06));
  over(&o, P_CORE[pal] * 18.0 * s.intensity, 1.0, aa(d, 0.45, 0.06));
  return o;
}

// ---- projectile orb: fresnel shell, two counter-rotating warped interiors, star flare
fn orb(s : Sprite, qIn : vec2f, w : f32, figure : bool) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let T = frame.time.x;
  let q = qIn * 2.0;            // sphere radius 1 = half of the quad
  let r = length(q);
  let a = atan2(q.y, q.x);
  if (figure && r > 1.0) { return o; }      // halo, corona and flare never wash over a face
  if (r < 1.9) { over(&o, P_MAIN[pal] * 0.9 * sq(sat(1.0 - (r - 0.8) / 1.1)), 0.0, 1.0); }
  // torn outer corona
  let cn = nz(vec2f(a / TAU * 3.0, r * 0.2 - T * 2.2)).r;
  let corona = aa(r, 1.0 + cn * cn * 0.85, w * 2.0) * aa(0.9, r, w);
  over(&o, P_FRINGE[pal] * 1.8, 0.75, corona);
  if (r < 1.0) {
    let z = sqrt(1.0 - r * r);
    let sp = q / (1.0 + z);      // spherical lens so the interior reads as a ball
    let w1 = nz(sp * 0.35 + vec2f(T * 0.31, -T * 0.47)).rg - 0.5;
    let n1 = nz(rot2(T * 3.1) * sp * 0.42 + w1 * 0.5).r;
    let n2 = nz(rot2(-T * 4.7) * sp * 0.65 - w1 * 0.4 + 0.37).b;
    var c = P_DEEP[pal] * 1.5 + P_MAIN[pal] * 0.6;
    if (n1 > 0.42) { c = P_MAIN[pal] * 2.6; }
    if (n1 > 0.62) { c = P_HOT[pal] * 4.0; }
    if (n2 > 0.55) { c = P_HOT[pal] * 6.0; }
    let fres = pow(1.0 - z, 1.6);
    c += P_HOT[pal] * 7.0 * fres;
    over(&o, c * s.intensity, 0.96, aa(r, 1.0, w * 2.0));
    over(&o, P_CORE[pal] * 14.0 * s.intensity, 1.0, aa(r, 0.42 + 0.07 * nz(vec2f(a * 0.3, T * 3.0)).a, w * 2.0));
  }
  // star flare: four long thin points plus two short diagonals
  let spin = 0.25 * sin(floor(T * 15.0) * 1.7);
  let p = rot2(spin) * q;
  let f1 = max(0.0, 1.0 - abs(p.x) / 0.07 / max(0.05, 1.0 - abs(p.y) / 2.0)) * step(abs(p.y), 2.0);
  let f2 = max(0.0, 1.0 - abs(p.y) / 0.07 / max(0.05, 1.0 - abs(p.x) / 2.0)) * step(abs(p.x), 2.0);
  over(&o, P_CORE[pal] * 9.0 * s.intensity * sat(max(f1, f2)), 0.0, 1.0);
  return o;
}

// ---- needle: long tapered streak along x, fattest near the leading end
fn needle(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  let x = q.x;
  let prof = select((1.0 - x) / 0.35, (x + 1.0) / 1.65, x < 0.65);
  let half = sat(prof) * (1.0 - t * 0.7);
  let d = abs(q.y) / max(half, 1e-4);
  let cut = aa(-1.0 + 2.0 * t * t, x, 0.04);
  over(&o, P_MAIN[pal] * 3.0 * s.intensity, 0.9, aa(d, 1.0, 0.25) * cut);
  over(&o, P_CORE[pal] * 12.0 * s.intensity, 1.0, aa(d, 0.45, 0.15) * cut);
  return o;
}

// ---- splash: a crown of pointed petals around a hollow centre (beam hit, eruptions)
fn petals(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t; let n = s.p0;
  let r = length(q); if (r > 1.0) { return o; }
  let a = atan2(q.y, q.x) + s.seed * TAU + r * s.p1;   // p1 twists them into curling tongues
  let wob = nz(vec2f(a * 0.3, r * 0.8 - frame.time.x * 3.0 + s.seed)).r - 0.5;
  var cover = 0.0; var rel = 0.0; var rim = 0.0;
  for (var layer = 0; layer < 2; layer++) {
    let m = n * select(1.0, 1.0, layer == 0);
    let c = fract(a / TAU * m + f32(layer) * 0.5 + wob * 0.35);
    let id = floor(a / TAU * m + f32(layer) * 0.5 + wob * 0.35);
    let h = fract(sin((id - m * floor(id / m)) * 12.9898 + s.seed * 7.0) * 43758.5453);
    let len = (0.55 + 0.45 * h) * select(0.72, 1.0, layer == 0);
    let tip = sat(1.0 - abs(c - 0.5) * 2.0);
    let edge = len * (0.34 + 0.66 * pow(tip, 1.6));
    cover = max(cover, aa(r, edge, w)); rim = max(rim, aa(r, edge + 0.035, w));
    rel = max(rel, sat(1.0 - r / max(edge, 1e-3)));
  }
  let hole = mix(s.p2, 0.95, smoothstep(0.1, 1.0, t));
  let er = nz(q * 0.5 + s.seed).g;
  let keep = aa(hole + wob * 0.3, r, w * 2.0) * step(smoothstep(0.55, 1.0, t), er + 0.02);
  over(&o, P_DEEP[pal], 0.8, rim * keep * (1.0 - cover));
  var c = P_FRINGE[pal] * 1.7;
  if (rel > 0.14) { c = P_MAIN[pal] * 3.0; }
  if (rel > 0.34) { c = P_HOT[pal] * 5.5; }
  if (rel > 0.52 && t < 0.5) { c = P_CORE[pal] * 11.0; }
  over(&o, c * s.intensity, 0.93, cover * keep);
  return o;
}

// ---- teleport: vertical slices that shear apart
fn slices(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  // two layers of cuts, off the grid and of very different width and height: a few broad slabs, many hairlines
  for (var layer = 0; layer < 2; layer++) {
    let n = select(6.0, 17.0, layer == 1);
    let x = (q.x * 0.5 + 0.5) * n; let col = floor(x);
    let h = hash33(vec3i(i32(col), i32(s.seed * 91.0), 5 + layer)); let g = hash33(vec3i(i32(col), i32(s.seed * 37.0), 11 + layer));
    if (g.x < select(0.10, 0.38, layer == 1)) { continue; }
    let c = 0.5 + (g.y - 0.5) * 0.5;
    let body = 1.0 - sq((col + c) / n * 2.0 - 1.0);
    let y = q.y - select(-1.0, 1.0, h.x > 0.5) * s.p0 * t * t * (0.4 + 1.2 * h.y);
    let len = body * mix(0.22, 1.0, h.z) * (1.0 - t * 0.5);
    let thick = (1.0 - t * t) * mix(0.08, select(0.85, 0.42, layer == 1), sq(h.y)) * sat((1.0 - abs(y) / max(len, 1e-3)) * 1.5);
    let d = abs(fract(x) - c) * 2.0 / max(thick, 1e-3);
    over(&o, P_MAIN[pal] * 3.0 * s.intensity, 0.9, aa(d, 1.0, 0.25) * step(abs(y), len));
    over(&o, P_CORE[pal] * 14.0 * s.intensity, 1.0, aa(d, 0.42, 0.18) * step(abs(y), len * 0.8));
  }
  return o;
}

// ---- charge-up: streaks rushing into the centre
fn converge(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let T = frame.time.x;
  let r = length(q); if (r > 1.0 || r < 0.04) { return o; }
  let a = atan2(q.y, q.x) / TAU + 0.5;
  for (var layer = 0; layer < 2; layer++) {
    let n = select(29.0, 53.0, layer == 1);
    let id = floor(a * n);
    let h = hash33(vec3i(i32(id), layer, i32(s.seed * 31.0)));
    if (h.z > s.p0) { continue; }
    let c = abs(fract(a * n) - 0.5) * 2.0;
    let ph = fract(T * (1.9 + h.x * 1.8) + h.y);
    let head = 1.0 - ph * ph;           // accelerates inward
    let len = 0.10 + 0.35 * ph;
    let x = (r - head) / len;
    if (x < 0.0 || x > 1.0) { continue; }
    let half = (1.0 - x) * sat(x * 9.0) * (0.35 + 0.3 * h.x) * sat(1.0 - head * head * head);
    let d = c * r * 3.0 / max(half * 0.9, 1e-4);
    over(&o, P_MAIN[pal] * 3.0 * s.intensity, 0.85, aa(d, 1.0, 0.25));
    over(&o, P_CORE[pal] * 9.0 * s.intensity, 1.0, aa(d, 0.4, 0.2));
  }
  return o;
}

// ---- ENMA's javelin: layered flame cones streaming back from a white tip (+x is forward)
fn spear(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let T = frame.time.x;
  let x = q.x; let back = sat((0.82 - x) / 1.82);           // 0 at the tip, 1 at the tail
  let n = nz(vec2f(x * 0.55 + T * 4.2, q.y * 0.22 + s.seed));
  let lick = (n.r - 0.5) * 1.3 * back;
  let y = q.y + lick * 0.6 + sin(x * 7.0 + T * 31.0) * 0.12 * back;
  // flame barbs: sawtooth edge sweeping backward
  let saw = fract(x * 2.3 + T * 9.0 + select(0.0, 0.5, y > 0.0));
  let tip = select(sat((1.0 - x) / 0.18), 1.0, x < 0.82);
  let half = tip * mix(0.22, 0.62, sat(back * 2.2)) * (1.0 - back * back * 0.72) * (0.72 + 0.55 * saw * sat(back * 3.0));
  let d = abs(y) / max(half, 1e-4);
  let keep = step(back * back * 0.75, n.g + 0.12);
  over(&o, P_DEEP[pal], 0.9, aa(d, 1.32, 0.06) * keep);
  over(&o, P_FRINGE[pal] * 2.0, 0.95, aa(d, 1.1, 0.05) * keep);
  over(&o, P_MAIN[pal] * 3.6, 0.95, aa(d + back * 0.55, 0.95, 0.05) * keep);
  over(&o, P_HOT[pal] * 5.5, 1.0, aa(d + back * 1.15, 0.78, 0.05));
  over(&o, P_CORE[pal] * 17.0, 1.0, aa(d + back * 2.1, 0.62, 0.05));
  return o;
}

// ---- one curling flame tongue, root at x = -1
fn tongue(s : Sprite, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(s.pal); let t = s.t;
  let u = q.x * 0.5 + 0.5;
  let y = q.y - sin(u * 5.2 + s.seed * 6.0 - frame.time.x * 11.0) * 0.55 * u * u;
  let n = nz(vec2f(u * 0.5 - frame.time.x * 2.0 + s.seed, y * 0.3)).r;
  let half = pow(1.0 - u, 1.25) * sat(u * 4.0 + 0.1) * 0.95 * (0.5 + n * 1.0) * (1.0 - t * 0.5);
  let d = abs(y) / max(half, 1e-4);
  let keep = step(smoothstep(0.25, 1.0, t) * u * 1.3, n + 0.05) * aa(t * t * 1.5 - 0.5, u, 0.03);
  over(&o, P_DEEP[pal], 0.9, aa(d, 1.35, 0.08) * keep);
  over(&o, P_MAIN[pal] * 2.8 * s.intensity, 0.95, aa(d, 1.0, 0.06) * keep);
  over(&o, P_HOT[pal] * 5.0 * s.intensity, 1.0, aa(d + u * 0.5 + t * 0.7, 0.66, 0.06) * keep);
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let s = S[i.i]; let q = i.q;
  let w = clamp(fwidth(q.x) + fwidth(q.y), 0.002, 0.08) * 0.6;
  let id = textureLoad(idTex, vec2i(i.p.xy), 0).a * 255.0;
  let figure = id > 9.5 && id < 15.5;
  var o : Cel;
  switch (i32(s.kind)) {
    case 0 { o = star(s, q, w); }
    case 1 { o = core(s, q, w); }
    case 2 { o = ring(s, q, w); }
    case 3 { o = shard(s, q, w); }
    case 4 { o = plate(s, q, w); }
    case 5 { o = slash(s, q, w); }
    case 6 { o = orb(s, q, w, figure); }
    case 7 { o = needle(s, q, w); }
    case 8 { o = petals(s, q, w); }
    case 9 { o = slices(s, q, w); }
    case 10 { let r = length(q); o = Cel(P_MAIN[i32(s.pal)] * s.intensity * sq(sat(1.0 - r)) * (1.0 - s.t), 0.0); }
    case 11 { if (figure) { discard; } o = converge(s, q, w); }
    case 12 { o = spear(s, q, w); }
    default { o = tongue(s, q, w); }
  }
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  let soft = sat((sceneZ - i.z + s.pull) * 7.0 + 0.15);
  let k = s.alpha * soft;
  if (o.a * k < 0.002 && max3(o.c) * k < 0.01) { discard; }
  return vec4f(o.c * k, o.a * k);
}
