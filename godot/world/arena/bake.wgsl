// Load-time bake of the four tileable material sets. Everything is periodic over uv 0..1.
// Pass "shape" writes height/variation/roughness/mask, pass "finish" derives normals and cavity AO from the height.
#include <common>

struct Info { layer : u32, depth : f32, tile : f32, pad : f32 };
@group(1) @binding(0) var<uniform> info : Info;
@group(1) @binding(1) var dst0 : texture_storage_2d<rgba16float, write>;

fn wrapi(c : vec2i, n : vec2i) -> vec2i { return ((c % n) + n) % n; }
fn prnd(c : vec2i, n : vec2i, seed : i32) -> vec3f { return hash33(vec3i(wrapi(c, n), seed)); }
fn pnoise(uv : vec2f, n : vec2i, seed : i32) -> f32 {
  let p = uv * vec2f(n); let i = vec2i(floor(p)); let f = fract(p); let u = f * f * (3.0 - 2.0 * f);
  return mix(mix(prnd(i, n, seed).x, prnd(i + vec2i(1, 0), n, seed).x, u.x), mix(prnd(i + vec2i(0, 1), n, seed).x, prnd(i + vec2i(1, 1), n, seed).x, u.x), u.y);
}
fn pfbm(uv : vec2f, n : i32, oct : i32, seed : i32) -> f32 {
  var a = 0.5; var s = 0.0; var f = n;
  for (var i = 0; i < oct; i++) { s += a * pnoise(uv, vec2i(f), seed + i * 13); f *= 2; a *= 0.5; }
  return s / (1.0 - a * 2.0);
}
struct Vor { edge : f32, f1 : f32, id : vec3f, local : vec2f };
// Periodic Voronoi with a true distance to the cell border (in cell units), so cracks keep an even width.
fn pvor(uv : vec2f, n : vec2i, seed : i32) -> Vor {
  let p = uv * vec2f(n); let i = vec2i(floor(p)); let f = fract(p);
  var best = 9.0; var mg = vec2i(0); var mr = vec2f(0.0);
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let g = vec2i(x, y); let r = vec2f(g) + 0.1 + 0.8 * prnd(i + g, n, seed).xy - f; let d = dot(r, r);
    if (d < best) { best = d; mg = g; mr = r; }
  } }
  var edge = 9.0;
  for (var y = -2; y <= 2; y++) { for (var x = -2; x <= 2; x++) {
    let g = mg + vec2i(x, y); let r = vec2f(g) + 0.1 + 0.8 * prnd(i + g, n, seed).xy - f; let d = r - mr;
    if (dot(d, d) > 1e-5) { edge = min(edge, dot(0.5 * (mr + r), normalize(d))); }
  } }
  return Vor(edge, sqrt(best), prnd(i + mg, n, seed + 7), -mr);
}
// Rounded stones scattered on a jittered grid; returns height 0..1 (0 outside) and an id.
fn stones(uv : vec2f, n : i32, seed : i32, keep : f32, rmin : f32, rmax : f32) -> vec2f {
  let p = uv * f32(n); let i = vec2i(floor(p)); let f = fract(p); var h = 0.0; var id = 0.0;
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let g = vec2i(x, y); let a = prnd(i + g, vec2i(n), seed); let b = prnd(i + g, vec2i(n), seed + 3);
    if (b.z > keep) { continue; }
    var r = vec2f(g) + a.xy - f;
    r = rot2(b.x * TAU) * r; r.y *= 1.0 + b.y * 0.7;
    let rad = mix(rmin, rmax, a.z * a.z);
    let wob = 1.0 + (pnoise(uv, vec2i(n * 5), seed + 9) - 0.5) * 0.55;
    let q = length(r) / (rad * wob);
    if (q < 1.0) { let d = sqrt(1.0 - q * q) * (0.55 + 0.45 * (rad / rmax)); if (d > h) { h = d; id = b.x + 0.001; } }
  } }
  return vec2f(h, id);
}

// ---- (a) sunbaked crust: 3.2 m tile ----
fn crust(uv : vec2f) -> vec4f {
  let w = vec2f(pfbm(uv, 6, 4, 1), pfbm(uv, 6, 4, 2)) - 0.5;
  let w2 = vec2f(pfbm(uv, 28, 3, 3), pfbm(uv, 28, 3, 4)) - 0.5;
  let q = uv + w * 0.085 + w2 * 0.016;
  let big = pvor(q, vec2i(7), 11);
  let mid = pvor(q + w2 * 0.012, vec2i(19), 21);
  let fine = pvor(q + w2 * 0.006, vec2i(52), 31);
  let e1 = big.edge * info.tile / 7.0;            // metres to the plate border
  let e2 = mid.edge * info.tile / 19.0;
  let e3 = fine.edge * info.tile / 52.0;
  let widthN = pfbm(uv, 5, 3, 5);
  let wc = 0.0025 + 0.012 * smoothstep(0.25, 0.8, widthN);
  let openMid = smoothstep(0.42, 0.56, pfbm(uv, 4, 3, 6));
  let openFine = smoothstep(0.50, 0.66, pfbm(uv, 9, 3, 8));
  // plate body: each one tilted and at its own level, lips curled up toward the border
  let tilt = dot(big.local, big.id.xy - 0.5) * 0.22;
  let lip = exp(-sq((e1 - wc - 0.016) / 0.020));
  let lip2 = exp(-sq((e2 - 0.010) / 0.010)) * openMid;
  var h = 0.54 + (big.id.z - 0.5) * 0.20 + tilt + lip * 0.21 + lip2 * 0.09 + (mid.id.x - 0.5) * 0.07 * openMid;
  h += (pfbm(uv, 24, 4, 9) - 0.5) * 0.14 + (pfbm(uv, 180, 3, 10) - 0.5) * 0.07;
  let c1 = 1.0 - smoothstep(wc * 0.55, wc * 1.5 + 0.004, e1);
  let c2 = (1.0 - smoothstep(0.0012, 0.0055, e2)) * openMid;
  let c3 = (1.0 - smoothstep(0.0004, 0.0024, e3)) * openFine;
  h = mix(h, 0.02 + 0.08 * pfbm(uv, 90, 2, 12), c1);
  h = mix(h, min(h, 0.22), c2);
  h -= c3 * 0.11;
  var v = 0.46 + (big.id.x - 0.5) * 0.36 + lip * 0.20 + lip2 * 0.15 + (pfbm(uv, 14, 4, 14) - 0.5) * 0.55 + (pfbm(uv, 220, 2, 15) - 0.5) * 0.3;
  var rough = 0.90 - lip * 0.05;
  // pebbles sit on the plates and in the cracks
  let s1 = stones(uv, 34, 41, 0.22, 0.16, 0.46);
  let s2 = stones(uv, 96, 51, 0.30, 0.18, 0.48);
  var crack = max(c1, max(c2 * 0.8, c3 * 0.4));
  let base = max(h, 0.3);
  if (s1.x > 0.0) { let t = base + s1.x * 0.30 - 0.03; if (t > h) { h = t; v = 0.30 + s1.y * 0.55; rough = 0.74; crack = 0.0; } }
  if (s2.x > 0.0) { let t = max(h, 0.25) + s2.x * 0.11 - 0.015; if (t > h) { h = t; v = 0.25 + s2.y * 0.6; rough = 0.78; crack *= 0.3; } }
  return vec4f(sat(h), sat(v), rough, crack);
}

// ---- (b) loose damp soil with clods: 2 m tile ----
fn soil(uv : vec2f) -> vec4f {
  let w = vec2f(pfbm(uv, 7, 3, 101), pfbm(uv, 7, 3, 102)) - 0.5;
  let q = uv + w * 0.05;
  var h = 0.18 + (pfbm(q, 6, 5, 103) - 0.5) * 0.55;
  var v = 0.45 + (pfbm(q, 12, 4, 104) - 0.5) * 0.7;
  let a = stones(q, 9, 111, 0.55, 0.3, 0.72);
  let b = stones(q, 24, 121, 0.75, 0.25, 0.62);
  let c = stones(q, 70, 131, 0.85, 0.2, 0.55);
  let lump = pfbm(q, 60, 4, 105) - 0.5;
  if (a.x > 0.0) { h = max(h, 0.22 + a.x * 0.62 + lump * 0.3); v = mix(v, a.y, 0.35); }
  if (b.x > 0.0) { let t = 0.2 + b.x * 0.36 + lump * 0.2 + (h - 0.2) * 0.5; if (t > h) { h = t; v = mix(v, b.y, 0.45); } }
  if (c.x > 0.0) { h += c.x * 0.13; v = mix(v, c.y, 0.3); }
  h += (pfbm(uv, 200, 3, 106) - 0.5) * 0.14;
  let grit = stones(uv, 150, 141, 0.12, 0.2, 0.5);
  var rough = 0.93; var m = 0.0;
  if (grit.x > 0.0) { h += grit.x * 0.08; v = 0.9; rough = 0.62; m = 1.0; }
  return vec4f(sat(h), sat(v), rough, m);
}

// ---- (c) stratified rock, v = world height: 3 m tile ----
fn strata(uv : vec2f) -> vec4f {
  let w = pfbm(uv, 4, 4, 201) - 0.5; let w2 = pfbm(uv, 18, 4, 202) - 0.5;
  let y = fract(uv.y + w * 0.11 + w2 * 0.025) * 13.0;
  let li = i32(floor(y)); let f = fract(y);
  let r0 = hash33(vec3i(wrapi(vec2i(li, 0), vec2i(13, 1)), 203));
  let r1 = hash33(vec3i(wrapi(vec2i(li + 1, 0), vec2i(13, 1)), 203));
  // hard layers jut out, soft ones erode back; a thin groove separates them
  var h = mix(0.30 + 0.46 * r0.x, 0.30 + 0.46 * r1.x, smoothstep(0.86, 1.0, f));
  h += (f - 0.5) * 0.14 * r0.y;
  let groove = (1.0 - smoothstep(0.02, 0.10, abs(f - 0.93))) * step(0.35, r1.z);
  h -= groove * 0.16;
  let fr = pvor(uv + vec2f(w2, w) * 0.09, vec2i(9, 4), 211);
  let open = smoothstep(0.40, 0.62, pfbm(uv, 5, 3, 212));
  let c1 = (1.0 - smoothstep(0.012, 0.055, fr.edge)) * open;
  let blocks = pvor(uv + vec2f(w, w2) * 0.05, vec2i(17, 13), 215);
  h += (blocks.id.x - 0.5) * 0.14 + dot(blocks.local, blocks.id.yz - 0.5) * 0.13;
  let c2 = 1.0 - smoothstep(0.01, 0.07, blocks.edge);
  h -= c2 * 0.09 + c1 * 0.30;
  h += (pfbm(uv, 30, 4, 213) - 0.5) * 0.22 + (pfbm(uv, 190, 3, 214) - 0.5) * 0.10;
  let pit = stones(uv, 64, 216, 0.25, 0.15, 0.45);
  h -= pit.x * 0.09;
  let v = 0.5 + (r0.z - 0.5) * 0.75 + (pfbm(uv, 11, 4, 217) - 0.5) * 0.7 + (blocks.id.z - 0.5) * 0.2 - groove * 0.2;
  return vec4f(sat(h), sat(v), 0.82 + 0.12 * r0.y, max(c1, max(groove * 0.7, c2 * 0.4)));
}

// ---- (d) carved, chipped masonry: 2 m tile ----
fn masonry(uv : vec2f) -> vec4f {
  let w = vec2f(pfbm(uv, 8, 4, 301), pfbm(uv, 8, 4, 302)) - 0.5;
  var h = 0.72 + (pfbm(uv, 7, 5, 303) - 0.5) * 0.34;
  // chisel strokes: short parallel gouges whose direction changes from patch to patch
  let patchV = pvor(uv + w * 0.05, vec2i(6), 304);
  let k = select(vec2f(34.0, 12.0), vec2f(-12.0, 34.0), patchV.id.x > 0.5);
  let stroke = sin(TAU * (dot(uv, k) + pfbm(uv, 24, 3, 305) * 1.6));
  h += stroke * 0.030 * smoothstep(0.4, 0.7, pfbm(uv, 16, 3, 306));
  h += (pfbm(uv, 120, 4, 307) - 0.5) * 0.12;
  let pits = stones(uv, 48, 311, 0.35, 0.10, 0.42);
  h -= pits.x * 0.20;
  let chips = pvor(uv + w * 0.10, vec2i(11), 321);
  let chipped = step(0.80, chips.id.x) * smoothstep(0.0, 0.12, chips.edge);
  h -= chipped * (0.16 + dot(chips.local, chips.id.yz - 0.5) * 0.3);
  let cr = pvor(uv + w * 0.20 + (vec2f(pfbm(uv, 32, 3, 308), pfbm(uv, 32, 3, 309)) - 0.5) * 0.03, vec2i(3), 331);
  let crack = (1.0 - smoothstep(0.004, 0.018, cr.edge)) * smoothstep(0.45, 0.62, pfbm(uv, 4, 3, 310));
  h -= crack * 0.45;
  let v = 0.5 + (pfbm(uv, 5, 5, 312) - 0.5) * 0.9 + (pfbm(uv, 200, 2, 313) - 0.5) * 0.45 + chipped * 0.18 - pits.x * 0.15;
  return vec4f(sat(h), sat(v), 0.80 + chipped * 0.1, max(crack, pits.x * 0.5));
}

@compute @workgroup_size(8, 8) fn shape(@builtin(global_invocation_id) id : vec3u) {
  let uv = (vec2f(id.xy) + 0.5) / vec2f(textureDimensions(dst0));
  var r : vec4f;
  switch info.layer { case 0u: { r = crust(uv); } case 1u: { r = soil(uv); } case 2u: { r = strata(uv); } default: { r = masonry(uv); } }
  textureStore(dst0, id.xy, r);
}
