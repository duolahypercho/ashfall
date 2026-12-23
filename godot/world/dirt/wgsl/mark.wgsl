// The mark field: char, frost, glass / wet, gold or jade dust. State in half floats, published as rgba8 (Core.tex.mark).
#include <frame>
#include <common>
#include <terrain>

struct Brush {
  a : vec4f,   // xy start (x, z), zw end
  b : vec4f,   // x radius (m), y amount, z shape (0 disc 1 ring 2 line 3 spiral 4 lotus 5 branches), w seed
  c : vec4u,   // x kind (0 char 1 frost 2 glass 3 wet 4 dust 5 held frost), yz first texel, w reach 0..1000 (a spiral or lotus being drawn)
};
@group(1) @binding(0) var<uniform> U : Brush;
@group(1) @binding(1) var<storage, read_write> st : array<vec4u>;      // (char, frost) (glass, wet) (dust, held) spare
@group(1) @binding(2) var dst : texture_storage_2d<rgba8unorm, write>;
@group(1) @binding(3) var<storage, read> ground : array<vec4f>;   // the heightfield state: x solid, y loose

struct M { char_ : f32, frost : f32, glass : f32, wet : f32, dust : f32, held : f32 };
fn load(i : u32) -> M {
  let v = st[i]; let a = unpack2x16float(v.x); let b = unpack2x16float(v.y); let c = unpack2x16float(v.z);
  return M(a.x, a.y, b.x, b.y, c.x, c.y);
}
fn save(i : u32, c : vec2u, m : M) {
  st[i] = vec4u(pack2x16float(vec2f(m.char_, m.frost)), pack2x16float(vec2f(m.glass, m.wet)), pack2x16float(vec2f(m.dust, m.held)), 0u);
  // A mark is laid on from above, so on the steep wall of a hole it would smear into coloured streaks: walls keep none of it.
  // The bright ones (frost, gold, jade) also leave wherever soil was dug up: speckled over broken earth they read as noise.
  // Scorching and glass stay on the flat floor of a crater, which is what the blow did to it.
  let k = surfaceKept(c);
  textureStore(dst, c, sat4(vec4f(m.char_ * mix(0.3, 1.0, k.x), m.frost * k.x * k.y, max(m.glass, m.wet * 0.55) * k.x, m.dust * k.x * k.y)));
}
fn height(x : u32, y : u32) -> f32 { let s = ground[y * 1024u + x]; return s.x + s.y; }
// x: flat enough to hold a mark, y: not dug up
fn surfaceKept(c : vec2u) -> vec2f {
  let xz = (vec2f(c) + 0.5) * (48.0 / 1024.0) - 24.0;
  let q = clamp(c, vec2u(2u), vec2u(1021u));
  let slope = max(abs(height(q.x + 2u, q.y) - height(q.x - 2u, q.y)), abs(height(q.x, q.y + 2u) - height(q.x, q.y - 2u))) / (4.0 * 48.0 / 1024.0);
  let dug = baseHeight(xz) - height(c.x, c.y);
  return vec2f(1.0 - smoothstep(0.22, 0.5, slope), 1.0 - smoothstep(0.012, 0.045, dug));
}
fn sat4(v : vec4f) -> vec4f { return clamp(v, vec4f(0.0), vec4f(1.0)); }

fn coverage(xz : vec2f) -> f32 {
  let shape = u32(U.b.z); let R = U.b.x; let seed = U.b.w;
  let rel = xz - U.a.xy;
  let noise = vnoise2(xz * 4.3 + seed) - 0.5;
  let fine = vnoise2(xz * 17.0 + seed * 3.0) - 0.5;
  if (shape == 2u) {
    let e = U.a.zw - U.a.xy; let t = sat(dot(rel, e) / max(dot(e, e), 1e-6));
    let n = length(rel - e * t) / (R * (1.0 + 0.6 * noise + 0.25 * fine));
    return 1.0 - smoothstep(0.55, 1.0, n);
  }
  let d = length(rel);
  if (d > R * 1.45) { return 0.0; }
  let ang = atan2(rel.y, rel.x);
  if (shape == 0u) {
    let n = d / (R * (1.0 + 0.55 * noise + 0.2 * fine));
    return 1.0 - smoothstep(0.55, 1.0, n);
  }
  if (shape == 1u) {
    let n = (d - R * (1.0 + 0.18 * noise)) / max(R * 0.13, 0.08);
    return exp(-n * n) * sat(1.0 + fine * 1.5);
  }
  let reach = f32(U.c.w) / 1000.0;
  if (shape == 3u) {
    // three arms wound two turns, drawn from the middle outwards
    let n = d / R;
    if (n > reach) { return 0.0; }
    let arm = abs(fract((ang / TAU - n * 1.6) * 3.0 + noise * 0.08) - 0.5);
    let line = 1.0 - smoothstep(0.05, 0.16, arm * sat(n * 1.7 + 0.15));
    return line * (1.0 - smoothstep(0.82, 1.0, n));
  }
  if (shape == 4u) {
    // eight petals, a second ring of eight inside, and the seed head
    let n = d / R;
    if (n > reach * 1.05) { return 0.0; }
    let outer = 0.5 + 0.5 * pow(abs(cos(ang * 4.0)), 0.6);
    let inner = 0.26 + 0.28 * pow(abs(cos(ang * 4.0 + 1.5708)), 0.6);
    let w = 0.028 + 0.012 * noise;
    var v = max(1.0 - smoothstep(w * 0.6, w * 1.8, abs(n - outer)), 1.0 - smoothstep(w * 0.6, w * 1.8, abs(n - inner)));
    v = max(v, 1.0 - smoothstep(0.08, 0.14, n));
    v = max(v, 0.35 * step(n, outer) * sat(0.6 + noise));
    return v;
  }
  // lightning: forked arms from the middle
  var v = 1.0 - smoothstep(0.05, 0.3, d / R);
  for (var k = 0u; k < 7u; k++) {
    let h = hash11(k * 31u + u32(seed * 997.0)); let h2 = hash11(k * 77u + 5u + u32(seed * 331.0));
    let a0 = (f32(k) + h * 0.8) / 7.0 * TAU;
    let len = R * (0.55 + 0.6 * h2);
    let dir = vec2f(cos(a0), sin(a0)); let side = vec2f(-dir.y, dir.x);
    let u = dot(rel, dir);
    if (u < 0.0 || u > len) { continue; }
    let jag = (vnoise2(vec2f(u * 3.4, h * 40.0)) - 0.5) * 0.55 + (vnoise2(vec2f(u * 11.0, h * 90.0)) - 0.5) * 0.16;
    let off = dot(rel, side) - jag * min(u * 1.4, 1.0);
    let w = (0.055 * (1.0 - u / len) + 0.012) * clamp(R * 0.45, 1.0, 2.6);
    v = max(v, 1.0 - smoothstep(w, w * 2.2, abs(off)));
    let fork = off - (u - len * 0.45) * (h - 0.5) * 1.6;
    if (u > len * 0.45 && u < len * 0.85) { v = max(v, (1.0 - smoothstep(w * 0.6, w * 1.5, abs(fork))) * 0.8); }
  }
  return v;
}

@compute @workgroup_size(8, 8) fn paint(@builtin(global_invocation_id) id : vec3u) {
  let c = U.c.yz + id.xy;
  if (c.x >= 1024u || c.y >= 1024u) { return; }
  let xz = (vec2f(c) + 0.5) * (48.0 / 1024.0) - 24.0;
  let v = coverage(xz) * U.b.y;
  if (v <= 0.004) { return; }
  let i = c.y * 1024u + c.x;
  var m = load(i);
  let kind = U.c.x;
  if (kind == 0u) { m.char_ = max(m.char_, v); m.frost = max(0.0, m.frost - v); }
  else if (kind == 1u) { m.frost = max(m.frost, v); }
  else if (kind == 2u) { m.glass = max(m.glass, v); }
  else if (kind == 3u) { m.wet = max(m.wet, v); }
  else if (kind == 4u) { m.dust = max(m.dust, v); }
  else { m.frost = max(m.frost, v); m.held = max(m.held, v); m.char_ *= 1.0 - v; }
  save(i, c, m);
}

// One sixteenth of the rows per frame. b.y = seconds since this texel was last visited.
@compute @workgroup_size(8, 8) fn fade(@builtin(global_invocation_id) id : vec3u) {
  let c = U.c.yz + id.xy;
  let i = c.y * 1024u + c.x;
  if (all(st[i] == vec4u(0u))) { return; }
  var m = load(i);
  let dt = U.b.y;
  m.char_ = max(0.0, m.char_ - dt / 420.0);
  m.glass = max(0.0, m.glass - dt / 900.0);
  m.dust = max(0.0, m.dust - dt / 600.0);
  if (U.c.x == 1u) { m.held = 0.0; }                                 // a new round: the ice starts to thaw
  if (m.held < 0.3) {
    let melt = min(m.frost, dt / 55.0);
    m.frost -= melt;
    m.wet = min(1.0, m.wet + melt * 1.4);
  }
  if (m.frost <= 0.01) { m.wet = max(0.0, m.wet - dt / 70.0); }
  save(i, c, m);
}

// Whole field again (after a stage switch or the toggle).
@compute @workgroup_size(8, 8) fn show(@builtin(global_invocation_id) id : vec3u) {
  let i = id.y * 1024u + id.x;
  save(i, id.xy, load(i));
}
