// Spawning, integration, splinters, ambient drift and the smoke depth sort. No per-particle work on the CPU.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Emitter {
  a : vec4f,     // pos, radius
  b : vec4f,     // dir, spread
  c : vec4f,     // line extent, up bias (m/s)
  d : vec4f,     // speed min, max, life min, max
  e : vec4f,     // size0, size1, drag, buoyancy
  f : vec4f,     // smoke albedo, density
  g : vec4f,     // heat, variant, shape, colour id
  h : vec4u,     // first thread, count, type, unused
};
struct Sim {
  counts : vec4u,                // smoke spawn, spark spawn, smoke emitters, spark emitters
  heads : vec4u,                 // smoke head, spark head, seed, unused
  props : vec4u,                 // prop spawn, prop emitters, prop head, unused
  winds : array<vec4f, 16>,      // the world wind (world/wind.gd) sampled along the fight line, x = -16 .. 16
  glow : array<vec4f, 4>,        // smoke emission colour per id, 0 = blackbody
  attract : array<vec4f, 4>,     // xyz, strength
  push : array<vec4f, 16>,       // pairs: (pos, radius), (directional velocity, radial speed). One frame each
};

@group(1) @binding(0) var<uniform> U : Sim;
@group(1) @binding(1) var<storage, read> emitters : array<Emitter>;
@group(1) @binding(2) var<storage, read_write> smoke : array<Smoke>;
@group(1) @binding(3) var<storage, read_write> sparks : array<Spark>;
@group(1) @binding(4) var<storage, read_write> ambient : array<Ambient>;
@group(1) @binding(5) var<storage, read_write> keys : array<u32>;
@group(1) @binding(6) var<storage, read_write> alive : array<u32>;
@group(1) @binding(7) var<storage, read_write> args : array<atomic<u32>>;    // [0..3] smoke draw, [4..7] spark draw, [8..11] prop draw, [12..15] moving props (motion vectors)
@group(1) @binding(8) var<storage, read_write> splits : array<atomic<u32>>;   // [0] requests, [1] splinter ring head, then 8 words each
@group(1) @binding(9) var<storage, read_write> largs : array<u32>;
@group(1) @binding(10) var<storage, read_write> aliveP : array<u32>;
@group(1) @binding(11) var<storage, read_write> props : array<Prop>;
@group(1) @binding(12) var<storage, read_write> movingP : array<u32>;

const MAX_SPLITS : u32 = 512u;

fn rnd(i : u32, k : u32) -> vec4f {
  let a = pcg3(vec3u(i, U.heads.z, k));
  return vec4f(vec3f(a >> vec3u(8u)) / 16777215.0, f32(pcg(a.x ^ a.y) >> 8u) / 16777215.0);
}
fn unit(u : vec2f) -> vec3f { let z = u.x * 2.0 - 1.0; let r = sqrt(sat(1.0 - z * z)); let a = TAU * u.y; return vec3f(r * cos(a), z, r * sin(a)); }

struct Birth { pos : vec3f, vel : vec3f, life : f32, k : vec4f, ang : f32 };
fn birth(e : Emitter, i : u32, n : u32, slot : u32) -> Birth {
  let r0 = rnd(slot, 1u); let r1 = rnd(slot, 2u); let r2 = rnd(slot, 3u);
  let shape = u32(e.g.z);
  var b : Birth;
  b.k = r2;
  let speed = mix(e.d.x, e.d.y, r0.x * r0.x * 0.5 + r0.x * 0.5);
  b.life = mix(e.d.z, e.d.w, r0.y);
  let jit = unit(r1.xy) * pow(r1.z, 0.33);
  var dir = vec3f(0.0, 1.0, 0.0);
  b.pos = e.a.xyz;
  if (shape == 1u || shape == 5u) {                 // ring on the ground: racing outward, or spiralling inward
    let th = TAU * (f32(i) + r0.z * 0.8) / f32(n);
    let rad = vec3f(cos(th), 0.0, sin(th));
    b.ang = th;
    b.pos += rad * e.a.w * (0.8 + 0.4 * r0.w) + vec3f(0.0, r1.y * 0.06, 0.0);
    dir = rad + vec3f(0.0, e.b.w * r1.w, 0.0);
    if (shape == 5u) { dir = normalize(vec3f(-rad.z, 0.0, rad.x) - rad * 0.55); }
  } else if (shape == 2u) {                         // along a line
    b.pos += e.c.xyz * ((f32(i) + r0.z) / f32(n)) + jit * e.a.w;
    dir = normalize(mix(e.b.xyz, unit(r1.wx), e.b.w) + vec3f(0.0, 1e-4, 0.0));
  } else if (shape == 3u) {                         // shell around a point, swirling (motes about to be drawn in)
    let s = unit(r1.wx);
    b.pos += s * e.a.w * (0.55 + 0.45 * r0.z);
    b.pos.y = max(b.pos.y, 0.03);
    dir = normalize(cross(vec3f(0.0, 1.0, 0.0), s) + vec3f(0.0, 1e-3, 0.0));
  } else if (shape == 4u) {                         // flat fan perpendicular to dir
    let t = basisFromNormal(normalize(e.b.xyz));
    let th = TAU * r1.w;
    dir = normalize(t[0] * cos(th) + t[1] * sin(th) + t[2] * (r0.z - 0.35) * e.b.w);
    b.pos += jit * e.a.w;
  } else {                                          // point or ball, cone about dir
    b.pos += jit * e.a.w;
    dir = normalize(mix(e.b.xyz, unit(r1.wx), e.b.w) + vec3f(0.0, 1e-4, 0.0));
  }
  b.vel = dir * speed + vec3f(0.0, e.c.w * (0.4 + 0.6 * r0.w), 0.0);
  return b;
}

fn findEmitter(i : u32, first : u32, count : u32) -> u32 {
  for (var k = first; k < first + count; k++) { if (i - emitters[k].h.x < emitters[k].h.y) { return k; } }
  return first;
}

@compute @workgroup_size(64) fn spawnSmoke(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= U.counts.x) { return; }
  let e = emitters[findEmitter(i, 0u, U.counts.z)];
  let slot = (U.heads.x + i) % SMOKE_RING;
  var b = birth(e, i - e.h.x, e.h.y, slot);
  var s : Smoke;
  // bursts stay mostly in the fight plane: smoke flung at the lens only hides the fighters
  if (u32(e.g.z) == 0u) { b.vel.z *= 0.4; b.pos.z = mix(e.a.z, b.pos.z, 0.6); }
  s.pos = b.pos; s.vel = b.vel; s.life = b.life; s.age = 0.0;
  let j = 0.72 + 0.56 * b.k.x;
  s.size0 = e.e.x * j; s.size1 = e.e.y * j; s.drag = e.e.z * (0.85 + 0.3 * b.k.w); s.buoy = e.e.w * (0.6 + 0.8 * b.k.y);
  var v = u32(e.g.y);
  if (v == 3u) {                                    // ground rolls stay upright and tumble away from where they travel
    let right = frame.invView[0].xyz;
    if (dot(b.vel, right) < 0.0) { v |= 4u; }
    s.rot = (b.k.z - 0.5) * 0.16; s.spin = 0.0;
  } else {
    if (b.k.y > 0.5) { v |= 4u; }
    s.rot = b.k.z * TAU; s.spin = (b.k.w - 0.5) * 0.9;
  }
  s.variant = v;
  let tone = 0.86 + 0.28 * fract(b.k.x * 7.31);
  s.color = e.f.rgb * tone; s.density = e.f.w;
  s.heat = e.g.x * (0.75 + 0.5 * fract(b.k.z * 5.7));
  s.seed = b.k.y;
  if (e.g.x > 0.0) { s.glow = U.glow[u32(e.g.w)].rgb; }
  else {
    // dust: e.g.w is its ceiling in centimetres (0 = none)
    let top = e.g.w * 0.01;
    s.glow = vec3f(top, 0.0, 0.0);
    if (top > 0.0) {
      let big = top > 0.8;
      let k = rnd(slot, 7u);
      // never thrown at the lens: what would come forward goes behind the fight, a heavy slam goes well behind
      s.vel.z = -abs(s.vel.z) * 0.8 - select(0.1, 1.6, big) * k.x;
      s.pos.z = min(s.pos.z, e.a.z - select(0.05, 0.4, big));
      s.life *= select(0.85, 0.55, big);
      // no two alike: size, weight and kind
      let j2 = 0.55 + 1.0 * k.y * k.y;
      s.size0 *= j2; s.size1 *= j2;
      s.density *= 0.5 + 0.7 * k.z;
      if (k.w < 0.28) { s.variant = 2u | (s.variant & 4u); s.size1 *= 1.25; s.density *= 0.8; }        // thin wisps between the lumps
      s.rot = (b.k.z - 0.5) * select(1.6, 0.4, !big); s.spin = (b.k.w - 0.5) * 0.3;
    }
  }
  smoke[slot] = s;
}

@compute @workgroup_size(64) fn spawnSparks(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= U.counts.y) { return; }
  let e = emitters[findEmitter(i, U.counts.z, U.counts.w)];
  let slot = (U.heads.y + i) % SPARK_RING;
  let b = birth(e, i - e.h.x, e.h.y, slot + SMOKE_CAP);
  var p : Spark;
  // born spread along their own path, so a burst opens as a spray instead of a solid white ball
  let lead = f32(pcg(slot + U.heads.z * 31u) >> 24u) / 255.0 * 0.028;
  p.pos = b.pos; p.vel = b.vel; p.life = b.life; p.age = 0.0;
  if (e.h.z == T_SPARK) { p.pos += b.vel * lead; p.age = lead; }
  p.size = e.e.x * (0.65 + 0.7 * b.k.x * b.k.x);
  p.kind = e.h.z;
  p.color = u32(e.g.w);
  p.seed = pcg(slot * 7919u + U.heads.z);
  sparks[slot] = p;
}

fn windAt(p : vec3f) -> vec3f {
  let x = clamp((p.x + 16.0) * (15.0 / 32.0), 0.0, 14.999);
  let i = u32(x);
  return mix(U.winds[i].xyz, U.winds[i + 1u].xyz, fract(x));
}
fn pushed(p : vec3f, gain : f32) -> vec3f {
  var dv = vec3f(0.0);
  for (var i = 0u; i < 8u; i++) {
    let a = U.push[i * 2u]; if (a.w <= 0.0) { continue; }
    let d = p - a.xyz; let l = length(d);
    if (l < a.w) {
      let b = U.push[i * 2u + 1u];
      let f = sq(1.0 - l / a.w);
      dv += (b.xyz + d / max(l, 0.05) * b.w) * f * gain;
    }
  }
  return dv;
}

@compute @workgroup_size(64) fn updateSmoke(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= SMOKE_CAP) { return; }
  var s = smoke[i];
  let dt = frame.time.y;
  if (s.age >= s.life) { return; }
  s.age += dt;
  if (dt > 0.0) {
    var v = s.vel * exp(-s.drag * dt);
    v.y += s.buoy * dt;
    let turb = curl3(s.pos * 0.8 + vec3f(0.0, -frame.time.x * 0.35, s.seed * 9.0));
    v += turb * dt * 0.55;
    if (s.age > dt * 1.5) { v += pushed(s.pos, 0.55); }        // a blast moves what was there before it, not its own fireball
    s.pos += (v + windAt(s.pos) * (sat(s.age * 1.5) * 0.8)) * dt;
    let top = ceilingOf(s);
    if (top > 0.0) {                                             // held under its ceiling, and a slam's cloud keeps drifting back
      let limit = heightAt(s.pos.xz) + max(top * 0.55, 0.12);
      if (s.pos.y > limit) { s.pos.y += (limit - s.pos.y) * sat(dt * 9.0); v.y = min(v.y, 0.0); }
      if (top > 0.8 && s.pos.z > -1.1) { v.z -= 3.5 * dt; }
    }
    s.rot += s.spin * dt * exp(-s.age * 1.2);
    let size = mix(s.size0, s.size1, 1.0 - exp(-s.age * 10.0));
    let lift = select(0.42, 0.30, (s.variant & 3u) == 3u);
    let floorY = heightAt(s.pos.xz) + size * lift;
    if (s.pos.y < floorY) { s.pos.y += (floorY - s.pos.y) * sat(dt * 30.0); v.y = max(v.y, 0.0); }
    s.vel = v;
  }
  smoke[i] = s;
  if (s.age >= s.life) { return; }
  // Simulate off-screen puffs so they can drift back in, but only light and
  // sort cards that can intersect the view. The bound includes their squash,
  // aged expansion, ceiling constraint and the pulled-in corners.
  let clip = frame.viewProj * vec4f(s.pos, 1.0);
  let radius = 1.7 * (max(s.size0, s.size1) + s.size1 * 0.62);
  let slope = vec2f(frame.proj[0][0], frame.proj[1][1]);
  let margin = radius * sqrt(1.0 + slope * slope);
  if (clip.w + radius < 0.5 || any(abs(clip.xy) > vec2f(clip.w) + margin)) { return; }
  let q = u32(sat(clip.w / 80.0) * 2097150.0);
  keys[atomicAdd(&args[1], 1u)] = ((2097150u - q) << 11u) | i;
}

var<workgroup> wk : array<u32, 2048>;
var<workgroup> population : u32;
@compute @workgroup_size(256) fn sortSmoke(@builtin(local_invocation_index) li : u32) {
  if (li == 0u) {
    population = atomicLoad(&args[1]);
    largs[0] = (population * 9u + 63u) / 64u;  // 9 light samples per visible card
    largs[1] = 1u; largs[2] = 1u;
  }
  let count = workgroupUniformLoad(&population);
  if (count < 2u) { return; }
  // Round just this draw's key count up to a power of two. Index breaks
  // depth ties deterministically regardless of the order of the atomics.
  let width = 1u << (32u - countLeadingZeros(count - 1u));
  for (var i = li; i < width; i += 256u) {
    wk[i] = select(0xffffffffu, keys[i], i < count);
  }
  workgroupBarrier();
  for (var k = 2u; k <= width; k <<= 1u) {
    for (var j = k >> 1u; j > 0u; j >>= 1u) {
      for (var n = li; n < width / 2u; n += 256u) {
        let a = ((n & ~(j - 1u)) << 1u) | (n & (j - 1u));      // n-th index with bit j clear
        let b = a | j;
        let up = (a & k) == 0u;
        let x = wk[a]; let y = wk[b];
        if ((x > y) == up) { wk[a] = y; wk[b] = x; }
      }
      workgroupBarrier();
    }
  }
  for (var i = li; i < count; i += 256u) { keys[i] = wk[i]; }
}

fn requestSplit(p : vec3f, v : vec3f, color : u32) {
  let n = atomicAdd(&splits[0], 1u);
  if (n >= MAX_SPLITS) { return; }
  let o = 4u + n * 8u;
  atomicStore(&splits[o], bitcast<u32>(p.x)); atomicStore(&splits[o + 1u], bitcast<u32>(p.y)); atomicStore(&splits[o + 2u], bitcast<u32>(p.z)); atomicStore(&splits[o + 3u], color);
  atomicStore(&splits[o + 4u], bitcast<u32>(v.x)); atomicStore(&splits[o + 5u], bitcast<u32>(v.y)); atomicStore(&splits[o + 6u], bitcast<u32>(v.z));
}

@compute @workgroup_size(64) fn updateSparks(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= SPARK_CAP) { return; }
  var p = sparks[i];
  if (p.age >= p.life) { return; }
  let dt = frame.time.y;
  p.age += dt;
  let kind = p.kind & 255u;
  if (dt > 0.0 && kind != T_ARC) {
    var v = p.vel;
    if (kind == T_COAL) {
      v *= exp(-0.5 * dt);
      v.y -= 9.8 * dt;
    } else if (kind == T_SNOW) {
      let w = windAt(p.pos);
      v = w + (v - w) * exp(-5.0 * dt);
      v.y -= 1.8 * smoothstep(0.25, 0.8, p.age) * dt;
      v += pushed(p.pos, 0.8);
    } else if (kind == T_STREAK) {
      v *= exp(-2.2 * dt);
      let turn = (7.0 + f32(p.seed & 7u)) * select(-1.0, 1.0, (p.seed & 8u) != 0u) * dt;
      v = vec3f(rot2(turn) * v.xy, v.z);
    } else if (kind == T_SPARK || kind == T_FLAKE) {
      let drag = select(2.6, 3.4, kind == T_FLAKE);
      v *= exp(-drag * dt);
      v.y -= select(11.0, 7.5, kind == T_FLAKE) * dt;
      v += pushed(p.pos, 0.3);
    } else if (kind == T_EMBER) {
      v *= exp(-2.2 * dt);
      v.y += 0.9 * dt;
      v += (curl3(p.pos * 0.9 + vec3f(0.0, -frame.time.x * 0.5, 0.0)) * 3.2 + windAt(p.pos) * 1.4) * dt;
      v += pushed(p.pos, 0.8);
    } else {                                                  // mote: accelerate into the attractor while orbiting it
      let at = U.attract[(p.kind >> 8u) & 3u];
      let d = at.xyz - p.pos; let l = max(length(d), 1e-3);
      let pull = at.w * (0.35 + p.age * 3.0);
      v = mix(v, d / l * (2.0 + pull * 7.0) + cross(vec3f(0.0, 1.0, 0.0), d / l) * 2.2 * sat(l), 1.0 - exp(-dt * (2.0 + p.age * 9.0)));
      if (l < 0.13 + length(v) * dt) { p.age = p.life; }
    }
    var next = p.pos + v * dt;
    if (kind != T_MOTE) {
      let h = heightAt(next.xz) + 0.006;
      if (next.y < h && v.y < 0.0) {
        let n = heightNormal(next.xz);
        next.y = h;
        let vn = dot(v, n);
        if (vn < 0.0) {
          let bounces = (p.kind >> 8u) & 255u;
          let speed = length(v);
          v -= n * vn * 1.38;                                  // restitution 0.38
          let tang = v - n * dot(v, n);
          let jit = vec3f(rnd(i, 11u).xyz) - 0.5;
          v -= tang * 0.28;                                    // skitter
          v += vec3f(jit.x, 0.0, jit.z) * speed * 0.3;
          if (kind == T_SPARK && bounces == 0u && speed > 3.4 && (p.seed & 7u) < 3u) { requestSplit(next, v, p.color); p.life = min(p.life, p.age + 0.12); }
          if (kind == T_SNOW) { v = vec3f(0.0); }
          else if (kind == T_COAL) { if (bounces >= 2u) { v = vec3f(0.0); } }
          else if (bounces >= 2u) { v *= 0.3; p.life = min(p.life, p.age + 0.18); }
          p.kind = kind | ((bounces + 1u) << 8u);
        }
      }
    }
    p.pos = next; p.vel = v;
  }
  sparks[i] = p;
  if (p.age < p.life) { alive[atomicAdd(&args[5], 1u)] = i; }
}

@compute @workgroup_size(64) fn split(@builtin(global_invocation_id) id : vec3u) {
  let n = id.x; if (n >= min(atomicLoad(&splits[0]), MAX_SPLITS)) { return; }
  let o = 4u + n * 8u;
  let pos = vec3f(bitcast<f32>(atomicLoad(&splits[o])), bitcast<f32>(atomicLoad(&splits[o + 1u])), bitcast<f32>(atomicLoad(&splits[o + 2u])));
  let color = atomicLoad(&splits[o + 3u]);
  let vel = vec3f(bitcast<f32>(atomicLoad(&splits[o + 4u])), bitcast<f32>(atomicLoad(&splits[o + 5u])), bitcast<f32>(atomicLoad(&splits[o + 6u])));
  let speed = length(vel);
  for (var k = 0u; k < 4u; k++) {
    let slot = SPARK_RING + atomicAdd(&splits[1], 1u) % (SPARK_CAP - SPARK_RING);
    let r = rnd(n * 4u + k, 21u);
    var p : Spark;
    p.pos = pos; p.vel = vel * (0.4 + 0.5 * r.w) + unit(r.xy) * speed * 0.55 + vec3f(0.0, speed * 0.25 * r.z, 0.0);
    p.age = 0.0; p.life = 0.14 + 0.3 * r.z; p.size = 0.0045; p.color = color; p.seed = pcg(slot + U.heads.z);
    p.kind = T_SPARK | (1u << 8u);
    sparks[slot] = p;
  }
}

// ---- ambient ash and floating embers: a persistent cloud that wraps around the fight --------------
const BOX_MIN : vec3f = vec3f(-17.0, 0.0, -10.0);
const BOX : vec3f = vec3f(34.0, 7.5, 16.0);

@compute @workgroup_size(64) fn initAmbient(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= AMBIENT_CAP) { return; }
  let r = rnd(i, 31u); let q = rnd(i, 32u);
  var a : Ambient;
  a.pos = BOX_MIN + BOX * vec3f(r.x, r.y * r.y * 0.6 + r.y * 0.4, r.z);
  a.vel = vec3f(0.0); a.seed = r.w;
  a.glow = select(0.0, 1.0, q.x < 0.17);
  ambient[i] = a;
}

@compute @workgroup_size(64) fn updateAmbient(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= AMBIENT_CAP) { return; }
  var a = ambient[i];
  let dt = frame.time.y; if (dt <= 0.0) { return; }
  let t = frame.time.x;
  let swirl = curl3(a.pos * 0.42 + vec3f(0.0, -t * 0.08, a.seed * 2.0));
  let drift = windAt(a.pos) + swirl * mix(0.45, 0.8, a.glow) + vec3f(0.0, mix(-0.22 - a.seed * 0.18, 0.12 + a.seed * 0.3, a.glow), 0.0);
  a.vel = mix(a.vel, drift, 1.0 - exp(-dt * 1.3));
  a.vel += pushed(a.pos, 1.1);
  a.pos += a.vel * dt;
  let h = heightAt(a.pos.xz) + 0.03;
  if (a.pos.y < h) { if (a.glow > 0.5) { a.pos.y = h; a.vel.y = 0.3; } else { a.pos.y += BOX.y; } }
  var rel = (a.pos - BOX_MIN) / BOX;
  if (any(rel < vec3f(0.0)) || any(rel > vec3f(1.0))) { rel = fract(rel); a.pos = BOX_MIN + rel * BOX; a.vel = drift; }
  ambient[i] = a;
}

// ---- solid particles ---------------------------------------------------------------------------
fn quatAxis(a : vec3f, ang : f32) -> vec4f { return vec4f(a * sin(ang * 0.5), cos(ang * 0.5)); }

@compute @workgroup_size(64) fn spawnProps(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= U.props.x) { return; }
  let e = emitters[findEmitter(i, U.counts.z + U.counts.w, U.props.y)];
  let slot = (U.props.z + i) % PROP_CAP;
  let b = birth(e, i - e.h.x, e.h.y, slot + 3000u);
  let r = rnd(slot, 41u); let r2 = rnd(slot, 42u);
  var p : Prop;
  p.pos = b.pos; p.vel = b.vel * vec3f(1.0, 1.0, 0.6); p.life = b.life; p.age = 0.0;      // thrown things stay near the fight plane
  p.q = normalize(vec4f(r.xyz - 0.5, r.w - 0.5));
  p.axis = unit(r2.xy);
  p.kind = u32(e.g.y);
  p.spin = mix(4.0, 16.0, r2.z) * select(1.0, 0.45, p.kind <= P_PETAL);
  p.color = e.f.rgb * (0.8 + 0.4 * r2.w);
  p.size = e.e.x * (0.75 + 0.5 * b.k.x);
  p.center = e.a.xz; p.swirl = e.g.x;
  if (p.kind == P_NEEDLE || p.kind == P_HAIR) { p.spin *= 0.3; }
  if ((p.kind == P_FEATHER || p.kind == P_NEEDLE) && length(p.vel) > 1.5) {      // thrown point first
    let d = normalize(p.vel);
    p.q = select(normalize(vec4f(0.0, -d.z, d.y, 1.0 + d.x)), vec4f(0.0, 0.0, 1.0, 0.0), d.x < -0.999);
    p.spin = 0.0;
  }
  if (isSoft(p.kind)) {
    p.pos.z -= 0.25; p.vel.z = -abs(p.vel.z) - 0.35;
    p.size *= 0.7 + 0.65 * r.x;
  }
  p.prevP = vec4f(p.pos, 0.0); p.prevQ = p.q;
  props[slot] = p;
}

@compute @workgroup_size(64) fn updateProps(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= PROP_CAP) { return; }
  var p = props[i];
  if (p.age >= p.life) { return; }
  let dt = frame.time.y;
  p.age += dt;
  p.prevP = vec4f(p.pos, 0.0); p.prevQ = p.q;
  if (dt > 0.0) {
    let soft = isSoft(p.kind);             // flutters; everything else falls like a stone and bounces
    let needle = p.kind == P_NEEDLE;
    let w = windAt(p.pos);
    var v = p.vel;
    let seed = f32(pcg(i) >> 8u) / 16777215.0;
    if (soft) {
      let air = w * 0.8;                                     // it settles into the moving air, not to rest
      v = air + (v - air) * exp(-3.0 * dt);
      v.y -= select(2.6, 3.6, p.kind == P_LEAF) * dt;
      let ph = p.age * (4.0 + seed * 3.0) + seed * TAU;
      v += vec3f(sin(ph), 0.0, cos(ph * 0.7) * 0.5) * dt * 2.2;
      v += pushed(p.pos, 0.9);
    } else if (needle) {                                     // hangs in the air, then sinks
      v = w * 0.5 + (v - w * 0.5) * exp(-6.0 * dt);
      v.y -= 10.0 * smoothstep(0.3, 0.75, p.age) * dt;
      v += pushed(p.pos, 0.6);
    } else {
      v *= exp(-0.5 * dt);
      v.y -= 9.8 * dt;
      v += pushed(p.pos, 0.12);
    }
    if (p.swirl > 0.0 && p.age < p.swirl) {                  // caught in a vortex around center
      let d = p.pos.xz - p.center; let l = max(length(d), 0.08);
      let n = d / l;
      let rad = 0.35 + 0.35 * sat(p.pos.y / 2.2) + seed * 0.25;
      let want = vec3f(-n.y * 4.5 - n.x * (l - rad) * 4.0, 1.1 + seed * 0.9, n.x * 4.5 - n.y * (l - rad) * 4.0);
      v = mix(v, want, 1.0 - exp(-dt * 7.0));
    }
    var next = p.pos + v * dt;
    let thick = select(select(0.14, 0.3, p.kind == P_CASING || p.kind == P_ICE || p.kind == P_CHIP), 0.09, needle);
    let h = heightAt(next.xz) + select(p.size * thick, 0.008, soft);
    var grounded = false;
    if (next.y <= h && v.y <= 0.0) {
      next.y = h; grounded = true;
      if (soft && length(w.xz) > 1.7) {                      // a gust picks it up again
        v = vec3f(w.x * 0.5, (length(w.xz) - 1.7) * 0.8 + 0.2, w.z * 0.5);
        p.spin = max(p.spin, 5.0);
      } else if (!soft && !needle && v.y < -0.8) {
        let bounce = select(0.34, 0.48, p.kind == P_COIN || p.kind == P_CASING || p.kind == P_TOKEN);
        let jit = rnd(i, 43u).xyz - 0.5;
        v = vec3f(v.x * 0.72 + jit.x * 0.6, -v.y * bounce, v.z * 0.72 + jit.z * 0.6);
        p.axis = normalize(jit + vec3f(0.0, 0.01, 0.0));
        p.spin *= 0.75;
      } else {
        v = vec3f(v.x * exp(-dt * 7.0), 0.0, v.z * exp(-dt * 7.0));
        if (length(v) < 0.35) { v = vec3f(0.0); }          // lying still: the flutter must not keep it shivering
        p.spin *= exp(-dt * 9.0);
      }
    }
    p.q = normalize(quatMul(quatAxis(p.axis, p.spin * dt), p.q));
    if ((needle || p.kind == P_FEATHER) && !grounded && length(v) > 1.5) {      // slices point first while it is fast
      let ax = cross(quatRotate(p.q, vec3f(1.0, 0.0, 0.0)), normalize(v));
      p.q = normalize(p.q + quatMul(vec4f(ax * min(dt * 9.0, 0.6), 0.0), p.q));
    }
    if (grounded && length(v) < 0.9) {                        // lie down flat
      let z = quatRotate(p.q, vec3f(0.0, 0.0, 1.0));
      let up = select(vec3f(0.0, -1.0, 0.0), vec3f(0.0, 1.0, 0.0), z.y >= 0.0);
      let ax = cross(z, up);
      p.q = normalize(p.q + quatMul(vec4f(ax * min(dt * 7.0, 1.0), 0.0), p.q));
    }
    p.pos = next; p.vel = v;
  }
  props[i] = p;
  if (p.age < p.life) {
    aliveP[atomicAdd(&args[9], 1u)] = i;
    if (distance(p.pos, p.prevP.xyz) > 0.0015 || abs(dot(p.q, p.prevQ)) < 0.999995) { movingP[atomicAdd(&args[13], 1u)] = i; }
  }
}

