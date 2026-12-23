// Ground simulation. state = (solid height, loose thickness, dampness, heat) per texel.
// Visible height = solid + loose. Only loose material slides; digging turns solid into rim and ejecta.
#include <frame>
#include <common>
#include <terrain>
#include "shared.wgsl"

struct Stamp {
  a : vec4f,   // xy start (x, z), z radius, w depth
  b : vec4f,   // xy end or direction, z type (0 crater 1 trench 2 scuff 3 blast 4 footprint), w rim fraction
  c : vec4f,   // heat, damp, seed, max cut this frame (m)
  d : vec4f,   // x lane depth limit (m)
};
@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<uniform> stamps : array<Stamp, 32>;
@group(1) @binding(2) var<storage, read_write> state : array<vec4f>;
@group(1) @binding(3) var<storage, read_write> tileUntil : array<atomic<u32>>;
@group(1) @binding(4) var<storage, read_write> list : array<u32>;
@group(1) @binding(5) var<storage, read_write> budget : array<atomic<u32>>;   // per stamp: cut, rim added, rim weight
@group(1) @binding(6) var<storage, read_write> dep : array<atomic<u32>>;
@group(1) @binding(7) var<storage, read_write> scratch : array<f32>;
@group(1) @binding(8) var<storage, read_write> crack : array<f32>;
@group(2) @binding(0) var dst : texture_storage_2d<rgba16float, write>;

fn texelWorld(c : vec2u) -> vec2f { return vec2f(c) * DCELL + DORIGIN + DCELL * 0.5; }
fn texelOf(w : vec3u, l : vec3u) -> vec2u { let t = list[w.x]; return vec2u(t % 64u, t / 64u) * 16u + l.xy; }

struct Shape { cut : f32, rim : f32, damp : f32, heat : f32 };

fn stampShape(s : Stamp, xz : vec2f) -> Shape {
  var o = Shape(0.0, 0.0, 0.0, 0.0);
  let kind = u32(s.b.z); let R = s.a.z; let seed = s.c.z;
  let rel = xz - s.a.xy;
  if (kind == 0u) {
    let d = length(rel);
    if (d > R * 2.7) { return o; }
    let ang = atan2(rel.y, rel.x);
    let dir = vec2f(cos(ang), sin(ang));
    let wob = 1.0 + 0.34 * (vnoise2(dir * 2.3 + seed) - 0.5) + 0.20 * (vnoise2(dir * 7.0 + seed * 2.0) - 0.5) + 0.07 * (vnoise2(xz * 7.0) - 0.5);
    let n = d / (R * wob);
    if (n < 1.0) {
      let clumps = 0.90 + 0.20 * vnoise2(xz * 3.5 + seed) + 0.09 * (vnoise2(xz * 13.0) - 0.5);
      o.cut = (1.0 - n * n * n) * (1.0 - 0.25 * n) * clumps;
      o.damp = sat(1.25 - n);
      o.heat = sat(1.0 - n * 1.6);
    }
    // raised rim, then ejecta rays that thin out with distance
    let ring = exp(-sq((n - 1.10) / select(0.22, 0.11, n < 1.10))) * (0.45 + 1.1 * vnoise2(dir * 5.0 + seed + 3.0)) * 1.5;
    var ray = 0.0;
    if (n > 1.05 && n < 2.6) {
      let streak = pow(vnoise2(dir * 11.0 + seed + vec2f(n * 0.35)), 5.0);
      ray = streak * 3.6 * exp(-(n - 1.0) * 1.9) * smoothstep(1.05, 1.3, n) * (0.4 + 1.2 * vnoise2(xz * 9.0));
      o.damp = max(o.damp, sat(streak * 3.0) * (2.6 - n) * 0.45);
    }
    o.rim = (ring + ray) * (0.6 + 0.8 * vnoise2(xz * 11.0));
  } else if (kind == 1u || kind == 2u) {
    let e = s.b.xy - s.a.xy; let len = max(length(e), 1e-3); let ax = e / len;
    let along = dot(rel, ax); let t = clamp(along, 0.0, len);
    let d = length(rel - ax * t);
    if (d > R * 2.4) { return o; }
    let wob = 1.0 + 0.35 * (vnoise2(vec2f(along * 3.1, seed)) - 0.5) + 0.2 * (vnoise2(xz * 8.0) - 0.5);
    var n = d / (R * wob);
    let side = sign(rel.x * ax.y - rel.y * ax.x);
    if (kind == 1u) {
      if (n < 1.0) {
        o.cut = (1.0 - n * n) * (0.85 + 0.3 * vnoise2(vec2f(along * 6.0, d * 9.0)));
        o.damp = sat(1.3 - n);
        o.heat = sat(1.15 - n * 1.25) * (0.75 + 0.5 * vnoise2(xz * 5.0 + seed));
      }
      o.rim = exp(-sq((n - 1.3) / 0.25)) * (0.3 + 1.6 * vnoise2(vec2f(along * 2.6, side * 3.0 + seed))) * (0.6 + 0.8 * vnoise2(xz * 12.0));
    } else {
      // scuff: shallow drag mark deepening toward the front, where the pushed material banks up
      let u = sat(along / len);
      n = d / (R * wob * (0.6 + 0.4 * u));
      if (n < 1.0 && along < len) { o.cut = (1.0 - n * n) * (0.45 + 0.55 * u) * (0.8 + 0.4 * vnoise2(xz * 14.0)); o.damp = 0.8 * (1.0 - n * 0.5); }
      let front = length(rel - ax * (len + R * 0.55));
      o.rim = exp(-sq((front - R * 0.35) / (R * 0.55))) * 1.4 + exp(-sq((n - 1.25) / 0.25)) * 0.35 * u * step(along, len);
      o.rim *= 0.5 + vnoise2(xz * 13.0);
    }
  } else if (kind == 3u) {
    let n = length(rel) / (R * (1.0 + 0.3 * (vnoise2(xz * 3.0 + seed) - 0.5)));
    if (n < 1.0) { o.cut = 1.0 - n * n; o.damp = (1.0 - n) * 0.5; }
    o.rim = exp(-sq((n - 1.15) / 0.2));
  } else {
    let ax = normalize(s.b.xy + vec2f(1e-5, 0.0));
    let q = vec2f(dot(rel, ax) / 1.6, dot(rel, vec2f(-ax.y, ax.x)));
    let n = length(q) / R;
    if (n < 1.0) { o.cut = sat((1.0 - n) * 2.5); o.damp = 0.35 * o.cut; }
    o.rim = exp(-sq((n - 1.35) / 0.3));
  }
  return o;
}

// The camera stands on the near side (+z) of the lane: heaps and lips go to the far side and the ends, so the feet stay in view.
fn lipHere(xz : vec2f) -> f32 {
  if (abs(xz.x) > 14.0 || xz.y > 3.5) { return 1.0; }
  return mix(1.0, 0.03, smoothstep(-0.4, 0.05, xz.y));
}

@compute @workgroup_size(16, 16) fn carve(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = texelOf(w, l); let i = c.y * 1024u + c.x; let xz = texelWorld(c);
  var s = state[i];
  let base = baseHeight(xz);
  for (var k = 0u; k < P.stampCount; k++) {
    let st = stamps[k];
    var m = stampShape(st, xz);
    m.rim *= lipHere(xz);
    if (m.cut > 0.0) {
      let h = s.x + s.y;
      var cut = 0.0;
      if (u32(st.b.z) == 3u) { cut = min(s.y * m.cut, st.c.w) + min(max(h - (base - st.a.w * m.cut), 0.0), st.c.w); cut = min(cut, st.c.w); }
      else {
        let want = st.a.w * m.cut;
        // repeated hits keep deepening, down to the lane limit
        var goal = min(base - want, h - want * 0.3);
        // in the lane no blow, however big, digs past 20 cm: fighters stand in what they dug, and their feet must stay readable
        let limit = mix(min(st.d.x, 0.20), 0.65, smoothstep(1.2, 2.2, abs(xz.y)));
        goal = max(goal, base - limit * (0.9 + 0.1 * m.cut));
        // where the ground is deep already a blow mostly stirs it: holes stay single holes with their own rims
        let deep = sat((base - h) / max(limit, 0.05));
        cut = min(h - goal, st.c.w) * (1.0 - 0.85 * deep * deep);
      }
      if (cut > 0.0) {
        let a = min(cut, s.y); s.y -= a; s.x -= cut - a;
        atomicAdd(&budget[k * 3u], u32(cut * DAREA * 1e7 + 0.5));
      }
      s.z = max(s.z, m.damp);
      s.w = max(s.w, m.heat * st.c.x);
    } else if (m.damp > 0.0) { s.z = max(s.z, m.damp * st.c.y); }
    if (m.rim > 0.004) { atomicAdd(&budget[k * 3u + 2u], u32(min(m.rim, 4.0) * 256.0)); }
  }
  state[i] = s;
}

@compute @workgroup_size(16, 16) fn rim(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = texelOf(w, l); let i = c.y * 1024u + c.x; let xz = texelWorld(c);
  var s = state[i];
  for (var k = 0u; k < P.stampCount; k++) {
    let st = stamps[k];
    var m = stampShape(st, xz);
    m.rim *= lipHere(xz);
    if (m.rim <= 0.004) { continue; }
    let total = f32(atomicLoad(&budget[k * 3u + 2u]));
    let cut = f32(atomicLoad(&budget[k * 3u])) * 1e-7;
    if (total <= 0.0 || cut <= 0.0) { continue; }
    let amount = cut * st.b.w * f32(u32(min(m.rim, 4.0) * 256.0)) / total;
    s.y += amount / DAREA;
    atomicAdd(&budget[k * 3u + 1u], u32(amount * 1e7 + 0.5));
  }
  state[i] = s;
}

// Deposits, cooling, drying, healing, and crumbling of walls too steep to stand.
@compute @workgroup_size(16, 16) fn age(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = texelOf(w, l); let i = c.y * 1024u + c.x; let xz = texelWorld(c);
  var s = state[i];
  s.y += f32(atomicExchange(&dep[i], 0u)) * 1e-8 / DAREA;
  let dt = P.dt;
  s.z *= exp(-dt / 12.0);
  // ordinary heat dies in seconds; molten rock at the bottom of a fissure or in a lava ring (above 1) cools for half a minute
  if (s.w > 1.0) { s.w -= dt / 32.0; if (s.w <= 1.0) { s.w = 0.0; } } else { s.w *= exp(-dt / 1.9); }
  if (s.w < 0.004) { s.w = 0.0; }
  // Craters soften but never vanish: only what is deeper (or heaped higher) than a walkable limit settles back towards it.
  if (P.heal > 0.0) {
    let keep = mix(0.06, 0.30, smoothstep(1.3, 2.4, abs(xz.y)));
    let dev = s.x - baseHeight(xz);
    let over = max(abs(dev) - keep, 0.0);
    s.x -= sign(dev) * min(over, dt * P.heal * over * 0.1);
    s.y -= min(max(s.y - keep * 0.7, 0.0), dt * P.heal * max(s.y - keep * 0.7, 0.0) * 0.05);
  }
  let cx = min(max(c.x, 1u), 1022u); let cy = min(max(c.y, 1u), 1022u); let j = cy * 1024u + cx;
  let low = min(min(state[j - 1u].x, state[j + 1u].x), min(state[j - 1024u].x, state[j + 1024u].x));
  let steep = s.x - low - DCELL * 0.8;                     // walls of hard ground stand at about 38 degrees, no steeper
  if (steep > 0.0) { let q = steep * min(1.0, dt * 9.0); s.x -= q; s.y += q; }
  // Whatever on the near side would hide the feet of someone standing in the lane (a lip, or the untouched ground beside a
  // crater they stand in) is cut down and thrown to the far side: the hole opens towards the camera.
  if (xz.y > 0.12 && xz.y < 3.2 && abs(xz.x) < 14.0) {
    let a = state[512u * 1024u + c.x]; let b = state[509u * 1024u + c.x];
    let lane = vec2f(xz.x, 0.0);
    let feet = min(min(a.x + a.y, b.x + b.y) - baseHeight(lane), 0.015);
    let over = s.x + s.y - baseHeight(xz) - (feet + 0.025 + 0.055 * (xz.y - 0.12));
    if (over > 0.001) {
      let shift = over * min(1.0, dt * 10.0);
      let loose = min(shift, s.y);
      s.y -= loose; s.x -= shift - loose;
      s.z = max(s.z, 0.25);
      let to = vec2u(c.x, u32((-1.1 - xz.y - DORIGIN) / DCELL));
      atomicAdd(&dep[to.y * 1024u + to.x], u32(shift * DAREA * 1e8 + 0.5));
      atomicMax(&tileUntil[(to.y / 16u) * 64u + to.x / 16u], P.timeMs + 45000u);
    }
  }
  state[i] = s;
}

// Mass-conserving flow toward the angle of repose. Both texels of a pair compute the same transfer.
@compute @workgroup_size(16, 16) fn slide(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = vec2i(texelOf(w, l)); let i = c.y * 1024 + c.x;
  let s = state[i]; let h = s.x + s.y;
  var net = 0.0;
  for (var k = 0; k < 9; k++) {
    let o = vec2i(k % 3 - 1, k / 3 - 1);
    if (k == 4) { continue; }
    let n = c + o;
    if (any(n < vec2i(0)) || any(n > vec2i(1023))) { continue; }
    let t = state[n.y * 1024 + n.x];
    let dh = h - (t.x + t.y);
    let lim = 0.6745 * DCELL * length(vec2f(o));            // tan(34 deg)
    if (dh > lim) { net -= min((dh - lim) * 0.115, s.y * 0.125); }
    else if (-dh > lim) { net += min((-dh - lim) * 0.115, t.y * 0.125); }
  }
  scratch[i] = max(0.0, s.y + net);
}

@compute @workgroup_size(16, 16) fn settle(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = texelOf(w, l); let i = c.y * 1024u + c.x;
  state[i].y = scratch[i];
}

fn publish(c : vec2u, s : vec4f, base : f32, gap : f32) {
  let churn = max(sat(s.y * 28.0 + max(base - s.x, 0.0) * 9.0), sat(gap * 30.0));
  var heat = s.w;
  if (heat > 1.0) { heat = sat((heat - 1.0) * 1.6); }
  textureStore(dst, c, vec4f(s.x + s.y - gap, churn, sat(s.z), heat));
}

@compute @workgroup_size(16, 16) fn emit(@builtin(workgroup_id) w : vec3u, @builtin(local_invocation_id) l : vec3u) {
  let c = texelOf(w, l);
  publish(c, state[c.y * 1024u + c.x], baseHeight(texelWorld(c)), crack[c.y * 1024u + c.x]);
}

@compute @workgroup_size(16, 16) fn init(@builtin(global_invocation_id) id : vec3u) {
  let c = id.xy;
  let s = vec4f(baseHeight(texelWorld(c)), 0.0, 0.0, 0.0);
  state[c.y * 1024u + c.x] = s;
  publish(c, s, s.x, 0.0);
}

// Coarse copy of the fight lane for CPU groundHeight queries. 300 x 48 samples, every second texel.
@compute @workgroup_size(16, 16) fn strip(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= 300u || id.y >= 128u) { return; }
  let c = vec2u(213u, 384u) + id.xy * 2u;
  let s = state[c.y * 1024u + c.x];
  scratch[id.y * 300u + id.x] = s.x + s.y;
}

// The toggle: republish the dug ground after it was off, or show the untouched rest shape while it is off.
@compute @workgroup_size(16, 16) fn publish_all(@builtin(global_invocation_id) id : vec3u) {
  let c = id.xy;
  publish(c, state[c.y * 1024u + c.x], baseHeight(texelWorld(c)), crack[c.y * 1024u + c.x]);
}

@compute @workgroup_size(16, 16) fn flatten(@builtin(global_invocation_id) id : vec3u) {
  let c = id.xy; let base = baseHeight(texelWorld(c));
  publish(c, vec4f(base, 0.0, 0.0, 0.0), base, 0.0);
}
