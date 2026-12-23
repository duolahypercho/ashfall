// CPU-built ribbons: lightning bolts, limb slash arcs, energy streamers, speed streaks, fire trails.
#include <frame>
#include <common>
@group(1) @binding(0) var<storage, read> unused : array<vec4f>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
#include <fx-energy>

struct O {
  @builtin(position) p : vec4f, @location(0) uv : vec2f,
  @location(1) @interpolate(flat) style : f32, @location(2) @interpolate(flat) pal : f32,
  @location(3) a : f32, @location(4) @interpolate(flat) k : f32, @location(5) @interpolate(flat) seed : f32, @location(6) z : f32 };

@vertex fn vs(@location(0) a : vec4f, @location(1) b : vec4f, @location(2) c : vec4f) -> O {
  var o : O; o.p = frame.viewProj * vec4f(a.xyz, 1.0); o.uv = vec2f(a.w, b.x);
  o.style = b.y; o.pal = b.z; o.a = b.w; o.k = c.x; o.seed = c.y; o.z = o.p.w;
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  var o = Cel(vec3f(0.0), 0.0);
  let pal = i32(i.pal); let u = i.uv.x; let v = i.uv.y; let av = abs(v);
  let w = clamp(fwidth(v), 0.01, 0.5);
  let T = frame.time.x;
  switch (i32(i.style)) {
    case 0 {    // lightning: hard white core, saturated sheath, thin coloured halo
      over(&o, P_MAIN[pal] * 1.3 * sq(1.0 - av), 0.0, 1.0);
      over(&o, P_MAIN[pal] * 3.6, 0.85, aa(av, 0.5, w));
      over(&o, P_CORE[pal] * 16.0, 1.0, aa(av, 0.24, w));
    }
    case 1 {    // sword-like arc: v = +1 is the razor edge, streaks inside, tail erodes
      let h = v * 0.5 + 0.5;                                                     // 0 inside, 1 razor edge
      let broad = nz(vec2f(u * 0.10 + i.seed, h * 0.30 + i.seed * 3.0)).r;       // long bands that run with the swing
      let thin = nz(vec2f(u * 0.05 + i.seed * 5.0, h * 0.85 + i.seed)).g;
      let ht = max(w * 0.5, 0.004);
      // the inside edge climbs toward the tail and closes the crescent into a point
      let inner = 0.98 * smoothstep(-0.10, 1.0, u) + (broad - 0.5) * 0.30 * (0.35 + u);
      let g = sat((h - inner) / max(1.0 - inner, 0.02));
      let cover = aa(inner, h, ht * 1.5) * aa(h, 0.995, ht);
      if (cover <= 0.0) { discard; }
      let fade = (1.0 - smoothstep(0.55, 1.0, u));
      // soft body, then three drawn bands toward the edge
      over(&o, P_FRINGE[pal] * 1.1, 0.50 * smoothstep(0.0, 0.5, g), 1.0);
      over(&o, P_MAIN[pal] * 2.4, 0.80, aa(0.42 + (broad - 0.5) * 0.30, g, 0.03));
      over(&o, P_HOT[pal] * 4.0, 0.92, aa(0.72 + (thin - 0.5) * 0.22, g, 0.02));
      over(&o, P_CORE[pal] * (9.0 * (1.0 - u) + 2.5), 1.0, aa(0.925 - 0.05 * (1.0 - u), g, 0.02));
      over(&o, P_HOT[pal] * 3.0, 0.7, aa(0.70, thin, 0.03) * aa(0.12, g, 0.05) * (1.0 - u));
      o.c *= cover * fade; o.a *= cover * fade;
    }
    case 2 {    // energy streamer
      let n = nz(vec2f(u * 1.6 - T * 3.2 + i.seed, i.seed * 5.0)).r;
      let brk = step(u * 0.75, n + 0.12);
      over(&o, P_FRINGE[pal] * 1.5, 0.7, aa(av, 1.0, w) * brk);
      over(&o, P_MAIN[pal] * 3.0, 0.95, aa(av, 0.72 * (1.0 - u * 0.5), w) * brk);
      over(&o, P_CORE[pal] * 9.0, 1.0, aa(av, 0.34 * (1.0 - u), w) * brk);
    }
    case 3 {    // speed streak: thin hot line
      over(&o, P_HOT[pal] * 2.0, 0.55, aa(av, 0.9, w));
      over(&o, P_CORE[pal] * 7.0, 0.9, aa(av, 0.35, w));
    }
    default {   // fire trail with a near-black torn edge
      let n = nz(vec2f(u * 1.4 - T * 2.6 + i.seed, v * 0.5)).r;
      let edge = 1.0 - u * 0.35 + (n - 0.5) * 1.1 * (0.3 + u);
      let brk = step(u * u * 0.85, n + 0.08);
      over(&o, P_DEEP[pal], 0.85, aa(av, edge, w) * brk);
      over(&o, P_FRINGE[pal] * 2.2, 0.95, aa(av, edge - 0.18, w) * brk);
      over(&o, P_MAIN[pal] * 3.4, 0.95, aa(av, edge - 0.42 - u * 0.2, w) * brk);
      over(&o, P_HOT[pal] * 6.0, 1.0, aa(av, edge - 0.66 - u * 0.5, w));
      over(&o, P_CORE[pal] * 10.0, 1.0, aa(av, 0.2 - u * 0.7, w));
    }
  }
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  let k = i.a * sat((sceneZ - i.z) * 6.0 + 0.6);
  return vec4f(o.c * i.k * k, o.a * k);
}
