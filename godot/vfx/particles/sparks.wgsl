// Sparks, flakes, embers and motes (additive), plus the ambient ash (premultiplied). All at full resolution.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Draw { ramp : array<vec4f, 15>, focus : vec4f };     // 5 colour ids x (hot, mid, cold); focus.x = distance
@group(1) @binding(0) var<uniform> D : Draw;
@group(1) @binding(1) var<storage, read> sparks : array<Spark>;
@group(1) @binding(2) var<storage, read> alive : array<u32>;
@group(1) @binding(3) var<storage, read> ambient : array<Ambient>;
@group(1) @binding(4) var maskTex : texture_2d<f32>;      // where the fighters are (mask.wgsl)

struct O {
  @builtin(position) p : vec4f,
  @location(0) q : vec2f,              // px: along the streak from the tail, and across
  @location(1) @interpolate(flat) shape : vec3f,     // streak length px, half width px, type
  @location(2) color : vec3f,
  @location(3) alpha : f32,
  @location(4) @interpolate(flat) seed : f32,
};

fn hidden() -> O { var o : O; o.p = vec4f(0.0, 0.0, -1.0, 1.0); return o; }
fn corner(vi : u32) -> vec2f { return vec2f(f32(vi & 1u), f32((vi >> 1u) & 1u)) * 2.0 - 1.0; }
fn ramp(id : u32, t : f32) -> vec3f {                    // t 1 = fresh, 0 = dead
  let hot = D.ramp[id * 3u].rgb; let mid = D.ramp[id * 3u + 1u].rgb; let cold = D.ramp[id * 3u + 2u].rgb;
  return select(mix(cold, mid, sat(t * 2.0)), mix(mid, hot, sat(t * 2.0 - 1.0)), t > 0.5);
}

// A soft round dot whose size and brightness follow a thin-lens blur: near embers melt into bokeh.
fn dot_(center : vec3f, radius : f32, vi : u32, color : vec3f, alpha : f32, kind : f32) -> O {
  let h = frame.viewProj * vec4f(center, 1.0);
  if (h.w < 0.25) { return hidden(); }
  let pxPerM = frame.proj[1][1] * frame.res.y * 0.5 / h.w;
  let base = radius * pxPerM;
  let coc = max(D.focus.x - h.w - 1.2, 0.0) / h.w * frame.res.y * 0.0042;
  let r = max(base + coc, 0.9);
  var o : O;
  o.q = corner(vi) * (r + 1.0);
  o.p = vec4f(h.xy + o.q * frame.res.zw * 2.0 * h.w, h.zw);
  o.shape = vec3f(sat(coc / max(base + coc, 0.01)), r, kind);
  let k = clamp(sq((base + 0.5) / (r + 0.5)), 0.06, 1.0);
  o.color = color; o.alpha = alpha * k;
  return o;
}

// a burst at the point of contact must not wipe out who it hits: in front of a body the sparks are faint
fn thin(p : vec3f) -> f32 {
  let h = frame.viewProj * vec4f(p, 1.0);
  if (h.w < 0.25) { return 1.0; }
  let uv = ndcToUv(h.xy / h.w);
  let m = textureSampleLevel(maskTex, sLinear, uv, 0.0);
  let size = vec2i(textureDimensions(maskTex));
  let z = textureLoad(maskTex, clamp(vec2i(uv * vec2f(size)), vec2i(0), size - 1), 0).g;
  return 1.0 - m.r * smoothstep(z + 0.6, z + 0.3, h.w) * 0.82;
}

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var o = streak(vi, ii);
  let s = sparks[alive[ii]];
  o.alpha *= thin(s.pos - s.vel * 0.012);
  return o;
}

fn streak(vi : u32, ii : u32) -> O {
  let s = sparks[alive[ii]];
  if (s.age >= s.life) { return hidden(); }
  let kind = s.kind & 255u;
  let t = 1.0 - sat(s.age / s.life);
  let phase = (s.seed >> 8u) & 1023u;
  let flicker = 0.62 + 0.38 * step(0.35, fract(f32(phase) * 0.137 + floor(frame.time.x * 38.0 + f32(phase)) * 0.618));
  let q = corner(vi);

  if (kind == T_FLAKE) {                                 // a tumbling metal chip that glints when it faces the sun
    let a = f32(phase) * 0.37 + s.age * (14.0 + f32(phase % 13u));
    let axis = normalize(vec3f(fract(f32(phase) * 0.711), fract(f32(phase) * 0.331), fract(f32(phase) * 0.173)) - 0.5);
    let tv = normalize(cross(axis, vec3f(0.31, 0.93, 0.19)));
    let e0 = tv * cos(a) + cross(axis, tv) * sin(a);
    let e1 = axis;
    let n = normalize(cross(e0, e1));
    let world = s.pos + (e0 * q.x + e1 * q.y * 0.55) * s.size;
    let V = normalize(frame.camPos.xyz - s.pos);
    let H = normalize(frame.sunDir.xyz + V);
    var o : O;
    o.p = frame.viewProj * vec4f(world, 1.0);
    o.q = q; o.shape = vec3f(0.0, 0.0, 1.0);
    o.color = ramp(s.color, t) * (0.25 + 7.0 * t * t) + frame.sunColor.rgb * (pow(abs(dot(n, H)), 24.0) * 1.6 + abs(dot(n, frame.sunDir.xyz)) * 0.04);
    o.alpha = sat(t * 4.0);
    return o;
  }

  if (kind == T_ARC) {                                   // from pos to pos + vel; the jagged path is drawn in the fragment shader
    var h = frame.viewProj * vec4f(s.pos, 1.0);
    let tl = frame.viewProj * vec4f(s.pos + s.vel, 1.0);
    if (h.w < 0.25 || tl.w < 0.25) { return hidden(); }
    let d = (tl.xy / tl.w - h.xy / h.w) * frame.res.xy * 0.5;
    let len = max(length(d), 1.0);
    let dir = d / len;
    let pad = len * 0.45 + 4.0;
    let base = select(h, tl, q.y > 0.0);
    let off = dir * q.y * 3.0 + vec2f(-dir.y, dir.x) * q.x * pad;
    var o : O;
    o.p = vec4f(base.xy + off * frame.res.zw * 2.0 * base.w, base.zw);
    o.q = vec2f(select(-3.0, len + 3.0, q.y > 0.0), q.x * pad);
    o.shape = vec3f(len, max(s.size * frame.proj[1][1] * frame.res.y * 0.5 / h.w, 0.9), 3.0);
    o.color = ramp(s.color, 0.45 + 0.5 * t);
    o.alpha = sat(t * 2.5);
    o.seed = f32(phase) + floor(frame.time.x * 30.0 + f32(phase % 7u)) * 17.0;       // it jumps
    return o;
  }

  if (kind == T_COAL) {
    let c = ramp(s.color, t * 0.8) * (0.6 + 3.0 * t * t) * (0.7 + 0.3 * flicker);
    return dot_(s.pos, s.size * (0.6 + 0.4 * t), vi, c, sat(t * 4.0), 2.0);
  }

  if (kind == T_SNOW) {
    return dot_(s.pos, s.size, vi, vec3f(0.8, 0.9, 1.05) * (0.9 + 0.5 * flicker), sat(t * 2.5), 2.0);
  }

  if (kind == T_EMBER) {
    let c = ramp(s.color, t * 0.85 + 0.1) * (0.8 + 5.0 * t) * (0.55 + 0.45 * flicker);
    return dot_(s.pos, s.size, vi, c, sat(t * 3.0), 2.0);
  }

  // velocity-stretched capsule, built in screen space so it stays thin and sharp at any distance
  let isMote = kind == T_MOTE;
  let isStreak = kind == T_STREAK;
  let stretch = select(select(0.024, 0.030, isMote), 0.075, isStreak);
  let head = s.pos;
  let tail = s.pos - s.vel * min(stretch, s.age);
  var h = frame.viewProj * vec4f(head, 1.0);
  let tl = frame.viewProj * vec4f(tail, 1.0);
  if (h.w < 0.25 || tl.w < 0.25) { return hidden(); }
  let sh = h.xy / h.w * frame.res.xy * 0.5; let st = tl.xy / tl.w * frame.res.xy * 0.5;
  var d = sh - st; let len = length(d);
  d = select(vec2f(0.0, 1.0), d / max(len, 1e-4), len > 0.05);
  let want = s.size * frame.proj[1][1] * frame.res.y * 0.5 / h.w * (0.45 + 0.55 * t);
  let half = max(want, 0.85);
  let pad = half * 2.6;
  let along = select(-pad, len + pad, q.y > 0.0);
  let across = q.x * pad;
  let base = select(tl, h, q.y > 0.0);
  let off = d * select(-pad, pad, q.y > 0.0) + vec2f(-d.y, d.x) * across;
  var o : O;
  o.p = vec4f(base.xy + off * frame.res.zw * 2.0 * base.w, base.zw);
  o.q = vec2f(along, across);
  o.shape = vec3f(len, half, 0.0);
  let intensity = select(1.0 + 8.0 * t * t * t, 2.5 + 4.0 * sat(s.age * 6.0), isMote) * flicker * clamp(want / half + 0.35, 0.0, 1.0);
  o.color = ramp(s.color, select(t * 0.92, 0.45 + 0.4 * sat(s.age * 2.0), isMote)) * intensity;
  if (s.color == 4u) { o.color = ramp(4u, t * 0.8) * (0.7 + 1.6 * t) * flicker; }      // hot metal stays orange even where many cross
  o.alpha = sat(t * select(5.0, 8.0, isMote)) * select(1.0, sat(s.age * 12.0), isMote);
  if (isStreak) { o.color = ramp(s.color, 0.8) * (1.6 + 1.5 * t); o.alpha = sat(t * 2.0) * sat(s.age * 20.0); }
  return o;
}

// a random zigzag, -1 .. 1, one corner every unit of x
fn zig(x : f32, seed : f32) -> f32 {
  let k = u32(max(x, 0.0)); let s = u32(seed);
  return mix(hash11(k * 131u + s), hash11(k * 131u + 131u + s), fract(x)) * 2.0 - 1.0;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let kind = i.shape.z;
  if (kind == 3.0) {
    let len = i.shape.x; let u = i.q.x / len; let amp = len * 0.2;
    if (u < 0.0 || u > 1.0) { return vec4f(0.0); }
    let path = zig(u * 5.0, i.seed) * amp * smoothstep(0.0, 0.2, u);
    var d = abs(i.q.y - path);
    let fork = 0.3 + 0.3 * hash11(u32(i.seed) + 9u);
    if (u > fork && u < fork + 0.45) {                   // one branch leaves the main stroke
      let root = zig(fork * 5.0, i.seed) * amp;
      let side = select(-1.0, 1.0, (u32(i.seed) & 1u) == 0u);
      let b = root + (u - fork) * len * 0.55 * side + zig(u * 9.0, i.seed + 41.0) * amp * 0.4;
      d = min(d, abs(i.q.y - b) * 1.5);
    }
    let w = i.shape.y * (1.0 - 0.6 * u);
    let core = sat(w - d + 0.6);
    let halo = exp(-d * d / 14.0) * 0.35;
    return vec4f((i.color * (core * 3.0 + halo * 2.0) + vec3f(core * core * 2.0)) * i.alpha, 0.0);
  }
  if (kind == 1.0) {
    let e = max(abs(i.q.x), abs(i.q.y) + abs(i.q.x) * 0.45);
    return vec4f(i.color * i.alpha * step(e, 1.0), 0.0);
  }
  if (kind == 2.0) {
    let d = length(i.q) / i.shape.y;
    let sharp = exp(-d * d * 3.2);
    let disc = smoothstep(1.05, 0.8, d) * (0.55 + 0.45 * smoothstep(0.45, 0.85, d));
    return vec4f(i.color * mix(sharp, disc, i.shape.x) * i.alpha, 0.0);
  }
  let u = clamp(i.q.x, 0.0, i.shape.x);
  let d = length(vec2f(i.q.x - u, i.q.y));
  let half = i.shape.y;
  let taper = 0.25 + 0.75 * sq(u / max(i.shape.x, 0.001));
  let core = sat(half * (0.4 + 0.6 * taper) - d + 0.5);
  let halo = exp(-d * d / (half * half * 3.0)) * 0.16;
  let white = vec3f(luma(i.color)) * sat(1.0 - d / half) * 0.3;
  return vec4f((i.color * (core + halo) + white * core) * taper * i.alpha, 0.0);
}

// ---- ambient ash and embers --------------------------------------------------------------------
@vertex fn vsAmbient(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let a = ambient[ii];
  let t = frame.time.x;
  if (a.glow > 0.5) {
    let pulse = 0.55 + 0.45 * sin(t * (3.0 + a.seed * 5.0) + a.seed * 40.0);
    let c = mix(D.ramp[1].rgb, D.ramp[0].rgb, a.seed * pulse) * (1.2 + 3.5 * pulse);
    return dot_(a.pos, 0.006 + 0.008 * fract(a.seed * 9.1), vi, c, 1.0, 2.0);
  }
  // ash: a tumbling dark flake with a warm edge where the low sun shines through it
  let size = 0.004 + 0.009 * sq(fract(a.seed * 17.3));
  let spin = t * (1.5 + a.seed * 3.0) + a.seed * 30.0;
  let h = frame.viewProj * vec4f(a.pos, 1.0);
  if (h.w < 0.3) { return hidden(); }
  let through = pow(sat(dot(normalize(a.pos - frame.camPos.xyz), frame.sunDir.xyz)), 6.0);
  let lit = vec3f(0.045, 0.04, 0.042) * (frame.skyAmbient.rgb * 1.5 + 0.4) + frame.sunColor.rgb * (0.006 + 0.07 * through) * (0.4 + 0.6 * abs(sin(spin)));
  if (D.focus.x - h.w > 2.2) { return dot_(a.pos, size * 0.6, vi, lit, 0.5, 3.0); }
  let q = rot2(spin * 0.4 + a.seed * 6.0) * (corner(vi) * vec2f(1.0, 0.25 + 0.75 * abs(cos(spin))));
  let px = max(size * frame.proj[1][1] * frame.res.y * 0.5 / h.w, 1.0);
  var o : O;
  o.p = vec4f(h.xy + q * px * frame.res.zw * 2.0 * h.w, h.zw);
  o.q = corner(vi); o.shape = vec3f(0.0, 0.0, 4.0);
  o.color = lit; o.alpha = 0.6;
  return o;
}

@fragment fn fsAmbient(i : O) -> @location(0) vec4f {
  if (i.shape.z == 4.0) {
    let a = i.alpha * step(abs(i.q.x) + abs(i.q.y) * 0.7 + 0.2 * sin(i.q.x * 7.0), 1.0);
    return vec4f(i.color * a, a);
  }
  let d = length(i.q) / i.shape.y;
  let sharp = exp(-d * d * 3.0);
  let disc = smoothstep(1.05, 0.75, d) * 0.85;
  let v = mix(sharp, disc, i.shape.x) * i.alpha;
  if (i.shape.z == 3.0) { return vec4f(i.color * v, v); }     // blurred ash near the lens occludes
  return vec4f(i.color * v, 0.0);
}
