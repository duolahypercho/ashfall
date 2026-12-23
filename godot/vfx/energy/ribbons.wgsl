// CPU-built ribbon segments, pulled from a storage buffer: bolts, limb arcs, streamers, speed streaks, fire tails, silk, laser, wind, smoke.
#include <frame>
#include <common>
// c0: left 0 xyz, u0   c1: right 0 xyz, u1   c2: left 1 xyz, alpha0   c3: right 1 xyz, alpha1   k: style, pal, intensity, seed
struct Seg { c0 : vec4f, c1 : vec4f, c2 : vec4f, c3 : vec4f, k : vec4f };
@group(1) @binding(0) var<storage, read> G : array<Seg>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f, @location(1) a : f32, @location(2) @interpolate(flat) i : u32, @location(3) z : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let g = G[ii];
  // l0 r0 l1 | l1 r0 r1
  var end = array<u32, 6>(0, 0, 1, 1, 0, 1); var side = array<f32, 6>(-1, 1, -1, -1, 1, 1);
  let e = end[vi]; let v = side[vi];
  var w = select(g.c0.xyz, g.c1.xyz, v > 0.0);
  if (e == 1u) { w = select(g.c2.xyz, g.c3.xyz, v > 0.0); }
  var o : O; o.p = frame.viewProj * vec4f(w, 1.0); o.uv = vec2f(select(g.c0.w, g.c1.w, e == 1u), v);
  o.a = select(g.c2.w, g.c3.w, e == 1u); o.i = ii; o.z = o.p.w;
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  var o = Cel(vec3f(0.0), 0.0);
  let k = G[i.i].k;
  let P = i32(k.y); let seed = k.w; let u = i.uv.x; let v = i.uv.y; let av = abs(v);
  let w = clamp(fwidth(v), 0.01, 0.5);
  let T = frame.time.x;
  switch (i32(k.x)) {
    case 0 {    // lightning: hard white core, saturated sheath, thin coloured halo
      over(&o, PAL[P].main.rgb * 1.2 * sq(1.0 - av), 0.0, 1.0);
      over(&o, PAL[P].main.rgb * 3.2, 0.85, aa(av, 0.5, w));
      over(&o, PAL[P].core.rgb * 8.0, 1.0, aa(av, 0.22, w));
    }
    case 1 {    // sword-like arc: v = +1 is the razor edge, streaks inside, tail erodes
      let h = v * 0.5 + 0.5;
      let broad = nz(vec2f(u * 0.10 + seed, h * 0.30 + seed * 3.0)).r;
      let thin = nz(vec2f(u * 0.05 + seed * 5.0, h * 0.85 + seed)).g;
      let ht = max(w * 0.5, 0.004);
      let inner = 0.98 * smoothstep(-0.10, 1.0, u) + (broad - 0.5) * 0.30 * (0.35 + u);
      let g = sat((h - inner) / max(1.0 - inner, 0.02));
      let cover = aa(inner, h, ht * 1.5) * aa(h, 0.995, ht);
      if (cover <= 0.0) { discard; }
      let fade = (1.0 - smoothstep(0.55, 1.0, u));
      over(&o, PAL[P].fringe.rgb * 1.1, 0.50 * smoothstep(0.0, 0.5, g), 1.0);
      over(&o, PAL[P].main.rgb * 2.2, 0.80, aa(0.42 + (broad - 0.5) * 0.30, g, 0.03));
      over(&o, PAL[P].hot.rgb * 3.4, 0.92, aa(0.72 + (thin - 0.5) * 0.22, g, 0.02));
      over(&o, PAL[P].core.rgb * (5.0 * (1.0 - u) + 2.0), 1.0, aa(0.925 - 0.05 * (1.0 - u), g, 0.02));
      over(&o, PAL[P].hot.rgb * 3.0, 0.7, aa(0.70, thin, 0.03) * aa(0.12, g, 0.05) * (1.0 - u));
      o.c *= cover * fade; o.a *= cover * fade;
    }
    case 2 {    // energy streamer
      let n = nz(vec2f(u * 1.6 - T * 3.2 + seed, seed * 5.0)).r;
      let brk = step(u * 0.75, n + 0.12);
      over(&o, PAL[P].fringe.rgb * 1.5, 0.7, aa(av, 1.0, w) * brk);
      over(&o, PAL[P].main.rgb * 2.8, 0.95, aa(av, 0.72 * (1.0 - u * 0.5), w) * brk);
      over(&o, PAL[P].core.rgb * 6.0, 1.0, aa(av, 0.32 * (1.0 - u), w) * brk);
    }
    case 3 {    // speed streak: thin hot line
      over(&o, PAL[P].hot.rgb * 2.0, 0.55, aa(av, 0.9, w));
      over(&o, PAL[P].core.rgb * 5.0, 0.9, aa(av, 0.35, w));
    }
    case 4 {    // fire trail with a near-black torn edge
      let n = nz(vec2f(u * 1.4 - T * 2.6 + seed, v * 0.5)).r;
      let edge = 1.0 - u * 0.35 + (n - 0.5) * 1.1 * (0.3 + u);
      let brk = step(u * u * 0.85, n + 0.08);
      over(&o, PAL[P].deep.rgb, 0.88, aa(av, edge, w) * brk);
      over(&o, PAL[P].fringe.rgb * 2.2, 0.95, aa(av, edge - 0.18, w) * brk);
      over(&o, PAL[P].main.rgb * 3.0, 0.95, aa(av, edge - 0.42 - u * 0.2, w) * brk);
      over(&o, PAL[P].hot.rgb * 4.6, 1.0, aa(av, edge - 0.66 - u * 0.5, w));
      over(&o, PAL[P].core.rgb * 6.0, 1.0, aa(av, 0.2 - u * 0.7, w));
    }
    case 5 {    // silk ribbon: flat jade cloth with bright hems, a lotus stripe and a twist that shows its dark side
      let twist = sin(u * 9.0 - T * 7.0 + seed * 6.0);
      let tail = 1.0 - smoothstep(0.7, 1.0, u);
      let notch = step(0.93, u) * step(av, (u - 0.93) * 14.0);
      var c = PAL[P].main.rgb * 1.7;
      if (twist < -0.25) { c = PAL[P].deep.rgb * 3.0; }
      over(&o, c, 0.93, aa(av, 0.96, w) * (1.0 - notch));
      over(&o, PAL[P].fringe.rgb * 2.6, 0.95, aa(abs(v - 0.34 * twist), 0.13, w) * (1.0 - notch));
      over(&o, PAL[P].core.rgb * 3.6, 1.0, aa(abs(av - 0.82), 0.09, w) * (1.0 - notch));
      o.c *= tail; o.a *= tail;
    }
    case 6 {    // laser sight: a hair-thin hard line, marching dashes of glow around it
      over(&o, PAL[P].ember.rgb * 1.6, 0.0, sq(1.0 - av) * (0.5 + 0.5 * step(0.5, fract(u * 3.0 - T * 6.0))));
      over(&o, PAL[P].ember.rgb * 5.0, 1.0, aa(av, 0.24, w));
      over(&o, PAL[P].core.rgb * 5.0, 1.0, aa(av, 0.07, w));
    }
    case 7 {    // wind stroke: broken pale line with a coloured edge
      let n = nz(vec2f(u * 2.0 - T * 4.0 + seed, seed * 3.0)).g;
      let taper = sat(u * 6.0) * (1.0 - u);
      let brk = step(0.3, n);
      over(&o, PAL[P].main.rgb * 2.2, 0.75, aa(av, taper * 1.4, w) * brk);
      over(&o, PAL[P].core.rgb * 3.6, 0.95, aa(av, taper * 0.55, w) * brk);
    }
    default {   // rocket smoke: lumpy grey column, lit by the burn near its head
      let n = nz(vec2f(u * 2.2 - T * 0.8 + seed, v * 0.35 + seed)).r;
      let lump = 0.45 + n * 0.9;
      let keep = step(u * u, nz(vec2f(u * 3.0 + seed, v * 0.5)).g + 0.1);
      over(&o, vec3f(0.13, 0.115, 0.11), 0.72, aa(av, lump, w * 2.0) * keep * (1.0 - u));
      over(&o, vec3f(0.40, 0.34, 0.30), 0.7, aa(av - v * 0.25, lump * 0.6, w * 2.0) * keep * (1.0 - u));
      over(&o, PAL[P].main.rgb * 2.6, 0.9, aa(av, lump * 0.55, w) * sq(sat(1.0 - u * 4.0)));
    }
  }
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  let kk = i.a * sat((sceneZ - i.z) * 6.0 + 0.6);
  if (o.a * kk < 0.002 && max3(o.c) * kk < 0.01) { discard; }
  var r = Cel(o.c * k.z * kk, o.a * kk);
  if (textureLoad(normalTex, vec2i(i.p.xy), 0).a > 0.5) { r = overBody(r.c, r.a, 1.0); }      // streamers carry no age: over a body always thin
  return vec4f(r.c, r.a);
}
