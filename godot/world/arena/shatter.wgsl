// The sky and horizon crack from the meeting point like a pane of glass: cracks race outward glowing, one short burst of light,
// then the pieces, still carrying the old picture, tumble away with the new place behind them. Drawn over the scene before post. Screen space, units of picture height.
#include <frame>
#include <common>

struct P { centre : vec2f, t : f32, dur : f32, after : f32, aspect : f32, flash : f32, pad1 : f32 };
@group(1) @binding(0) var<uniform> p : P;
@group(1) @binding(1) var shot : texture_2d<f32>;
@group(1) @binding(2) var<storage, read> verts : array<vec4f>;    // per vertex: (position, shard centre), (random, random, inner, radius of centre)

struct O { @builtin(position) pos : vec4f, @location(0) uv : vec2f, @location(1) inner : f32, @location(2) rnd : f32, @location(3) tilt : f32, @location(4) lit : f32, @location(5) fade : f32 };

@vertex fn vs(@builtin(vertex_index) i : u32) -> O {
  let a = verts[i * 2u]; let b = verts[i * 2u + 1u];
  var at = a.xy - a.zw;                     // relative to the shard's middle
  let c = a.zw; let r1 = b.x; let r2 = b.y; let rc = b.w;
  let u = p.t / p.dur;
  let reach = smoothstep(0.0, 0.50, u) * 3.0;
  let fall = p.dur * (0.50 + 0.30 * sat(rc / 1.9) + 0.12 * r1);
  var tau = max(p.t - fall, 0.0);
  if (p.after > 0.0) { tau = max(p.dur - fall, 0.0) + p.after * 0.55; }       // behind the white they drift more slowly
  // the pane splits slightly as soon as it cracks, then each piece spins about its own axis and drops
  let gap = smoothstep(0.0, 1.0, sat((reach - rc) * 2.0)) * 0.012 * (0.4 + r2);
  let spin = tau * (2.0 + 4.0 * r2) * select(-1.0, 1.0, r1 > 0.5);
  let turn = tau * (1.5 + 3.0 * r1);
  at = rot2(spin * 0.35) * at;
  at.x *= cos(turn);
  var z = 1.0 + tau * (r2 * 1.4 - 0.45);
  z = max(z, 0.35);
  let dir = normalize(c + vec2f(1e-4, 0.0));
  var w = c + at + dir * (gap + tau * (0.25 + 0.5 * r2));
  w.y -= tau * tau * 1.05 - tau * 0.18 * r1;
  w = w * z + p.centre;
  var o : O;
  o.pos = vec4f(w.x / p.aspect * 2.0, w.y * 2.0, 0.0, 1.0);
  let src = a.xy + p.centre;                // the old picture travels with the piece
  o.uv = vec2f(src.x / p.aspect + 0.5, 0.5 - src.y);
  o.inner = b.z; o.rnd = r1; o.tilt = cos(turn);
  o.lit = sat((reach - rc) * 3.0);
  o.fade = 1.0 - smoothstep(0.35, 0.95, p.after);
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  if (i.lit <= 0.0 || i.fade <= 0.0) { discard; }
  let u = p.t / p.dur;
  let e = i.inner / max(fwidth(i.inner), 1e-5);          // pixels from the pane's border
  let uv = i.uv + (vec2f(i.rnd, fract(i.rnd * 7.3)) - 0.5) * 0.012 * i.lit;
  var c = textureSampleLevel(shot, sLinear, uv, 0.0).rgb * (0.75 + 0.35 * abs(i.tilt) + (i.rnd - 0.5) * 0.25);
  // a glint as the pane turns through the light
  c += vec3f(1.6, 1.7, 2.6) * pow(1.0 - abs(i.tilt), 6.0) * 0.4;
  // the lines burn brightest at the burst and then thin to a rim, so the new place is not drowned
  let heat = (0.45 + 0.55 * smoothstep(0.05, 0.45, u)) * (1.0 - 0.82 * smoothstep(0.50, 0.70, u)) * (1.0 - 0.5 * sat(p.after * 2.0));
  let edge = smoothstep(1.8, 0.3, e);
  let glow = exp(-e / 6.0);
  c += (vec3f(4.0, 3.5, 6.5) * edge * (0.12 + 0.88 * heat) + vec3f(0.20, 0.09, 0.50) * glow * heat) * i.lit;
  // glass: once the pieces are loose their borders let the place behind show through
  let thin = smoothstep(14.0, 1.0, e) * smoothstep(0.48, 0.62, u);
  return vec4f(c, i.fade * (1.0 - 0.45 * thin * (1.0 - edge)));
}

// the borders of each piece bend what is seen through them (drawn into the distortion target)
@fragment fn refractFs(i : O) -> @location(0) vec4f {
  if (i.lit <= 0.0 || i.fade <= 0.0) { discard; }
  let g = vec2f(dpdx(i.inner), dpdy(i.inner));
  let e = i.inner / max(abs(g.x) + abs(g.y), 1e-5);
  let k = smoothstep(9.0, 0.5, e) * smoothstep(0.45, 0.62, p.t / p.dur) * i.fade;
  return vec4f(g / max(length(g), 1e-6) * k * 0.014, k * 0.35, 0.0);
}

// one short burst from the meeting point: a few frames, and never more than the middle of the picture
struct L { @builtin(position) pos : vec4f, @location(0) uv : vec2f };
@vertex fn lightVs(@builtin(vertex_index) i : u32) -> L { var o : L; o.pos = fsTriangle(i); o.uv = vec2f(o.pos.x * 0.5 * p.aspect, o.pos.y * 0.5); return o; }
@fragment fn lightFs(i : L) -> @location(0) vec4f {
  let u = p.t / p.dur;
  let d = length(i.uv - p.centre);
  let seed = exp(-d * 11.0) * smoothstep(0.0, 0.2, u) * (1.0 - smoothstep(0.45, 0.62, u));      // the point the cracks run from
  let burst = p.flash * smoothstep(0.72, 0.10, d);
  let col = mix(vec3f(2.2, 1.7, 3.6), vec3f(9.0, 8.6, 10.0), exp(-d * 2.6));
  return vec4f(col + vec3f(8.0, 6.0, 11.0) * seed, sat(burst + seed * 0.8));
}
