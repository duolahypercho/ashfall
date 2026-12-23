// Super / beam-charge backdrop: darkens the world behind the fighters, lays dark brush strokes and the owner's sigil.
#include <frame>
#include <common>
struct Backdrop { center : vec2f, amount : f32, dark : f32, pal : f32, depth : f32, age : f32, sigil : f32 };
@group(1) @binding(0) var<storage, read> B : array<Backdrop>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
#include "fx.wgsl"

@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }

fn poly(p : vec2f, n : f32, rot : f32) -> f32 {
  let a = atan2(p.y, p.x) + rot; let s = TAU / n;
  return cos(floor(0.5 + a / s) * s - a) * length(p);
}
fn line(d : f32, w : f32, px : f32) -> f32 { return 1.0 - smoothstep(w - px, w + px, abs(d)); }
fn disc(d : f32, px : f32) -> f32 { return smoothstep(px, -px, d); }

// each fighter's seal. returns vec2(line work, hot spots)
fn sigil(style : i32, q : vec2f, T : f32, px : f32) -> vec2f {
  var m = 0.0; var hot = 0.0;
  let rr = length(q); let ang = atan2(q.y, q.x);
  switch (style) {
    case 0 {   // storm: counter-turning octagons, a ring of bolt teeth, eight drum studs
      m = max(line(poly(q, 8.0, T * 0.5) - 0.92, 0.03, px), line(poly(q, 8.0, -T * 0.7) - 0.79, 0.01, px));
      let a = ang + T * 0.5;
      let zig = abs(fract(a / TAU * 24.0) - 0.5) - 0.25;
      m = max(m, line(rr - 1.1 - zig * 0.18, 0.022 * sat(0.5 + zig * 3.0) + 0.006, px));
      let s = TAU / 8.0; let id = floor(a / s + 0.5);
      hot = disc(poly(q - vec2f(cos(id * s - T * 0.5), sin(id * s - T * 0.5)), 4.0, id * s) - 0.06, px);
      m = max(m, line(poly(q, 4.0, T * 0.9) - 0.52, 0.006, px));
    }
    case 1 {   // hellfire halo: burning ring with curling flame teeth and three tomoe
      m = max(line(rr - 0.9, 0.018, px), line(rr - 0.74, 0.006, px));
      let f = fract((ang + rr * 2.4 - T * 1.4) / TAU * 14.0);
      let tooth = 0.93 + 0.34 * pow(1.0 - abs(f - 0.5) * 2.0, 2.0);
      m = max(m, disc(rr - tooth, px) * smoothstep(0.92 - px, 0.92 + px, rr));
      for (var k = 0; k < 3; k++) {
        let base = f32(k) * TAU / 3.0 - T * 1.1;
        hot = max(hot, disc(length(q - vec2f(cos(base), sin(base)) * 0.42) - 0.11, px));
        let da = fract((base - ang) / TAU) * TAU;
        let tail = (1.0 - da / 1.7) * 0.11;
        if (da < 1.7) { hot = max(hot, disc(abs(rr - 0.42 - (tail - 0.11) * 0.6) - tail, px)); }
      }
    }
    case 2 {   // mountain: nested hexagons and three peaks
      m = max(line(poly(q, 6.0, 0.0) - 0.95, 0.035, px), line(poly(q, 6.0, 0.52) - 0.78, 0.014, px));
      for (var k = -1; k <= 1; k++) {
        let c = q - vec2f(f32(k) * 0.34, -0.22);
        let h = select(0.42, 0.66, k == 0);
        hot = max(hot, line(c.y - (h - abs(c.x) * 1.7), 0.03, px) * step(-0.02, c.y));
      }
      hot = max(hot, line(q.y + 0.24, 0.02, px) * step(abs(q.x), 0.62));
    }
    case 3 {   // night: two rings of black feathers
      let s = TAU / 11.0; let a = ang + T * 0.35;
      let id = floor(a / s + 0.5); let u = vec2f(rr - 0.86, (a - id * s) * rr);
      let leaf = abs(u.y) - 0.085 * sqrt(sat(1.0 - sq(u.x / 0.3)));
      m = max(disc(leaf, px) * step(abs(u.x), 0.3), line(rr - 0.5, 0.008, px));
      hot = max(line(u.y, 0.006, px) * step(abs(u.x), 0.27), line(length(q - vec2f(0.14, 0.05)) - 0.3, 0.014, px) * step(length(q - vec2f(0.3, 0.1)), 0.42));
    }
    case 4 {   // gale: spiral arms
      let a = fract((ang + rr * 3.4 - T * 2.0) / TAU * 5.0);
      m = disc(abs(a - 0.5) - 0.11 * sat(1.2 - rr), px * 4.0) * step(0.2, rr) * step(rr, 1.12);
      hot = max(line(rr - 1.14, 0.012, px), line(rr - 0.2, 0.02, px));
    }
    case 5 {   // winter: a great snow crystal
      let s = TAU / 6.0; let a = abs(ang + T * 0.2 - s * floor((ang + T * 0.2) / s + 0.5));
      let p = vec2f(cos(a), sin(a)) * rr;
      m = line(p.y, 0.02, px) * step(p.x, 1.1);
      for (var k = 0; k < 3; k++) {
        let x0 = 0.36 + f32(k) * 0.23;
        m = max(m, line(p.y - (p.x - x0) * 0.8, 0.016, px) * step(x0, p.x) * step(p.x, x0 + 0.17));
      }
      hot = max(line(poly(q, 6.0, -T * 0.4) - 0.28, 0.016, px), line(poly(q, 6.0, T * 0.3) - 1.16, 0.008, px));
    }
    case 6 {   // sunburst: a gold hoop with curling cloud bumps
      m = max(line(rr - 0.86, 0.04, px), line(rr - 0.7, 0.008, px));
      let s = TAU / 9.0; let a = ang - T * 0.6; let id = floor(a / s + 0.5);
      let c = vec2f(cos(id * s + T * 0.6), sin(id * s + T * 0.6)) * 1.06;
      let u = q - c;
      hot = line(length(u) - 0.11 - 0.035 * fract((atan2(u.y, u.x) + id) / TAU * 1.0), 0.018, px);
      m = max(m, disc(abs(rr - 0.86) - 0.06, px) * step(0.8, fract((ang + T) / TAU * 4.0)));
    }
    case 7 {   // jade: interlocking rings
      m = max(line(rr - 0.92, 0.018, px), line(rr - 0.3, 0.012, px));
      for (var k = 0; k < 6; k++) {
        let a = f32(k) * TAU / 6.0 + T * 0.5;
        hot = max(hot, line(length(q - vec2f(cos(a), sin(a)) * 0.6) - 0.3, 0.012, px));
      }
    }
    case 8 {   // gunsight
      m = max(line(rr - 0.82, 0.016, px), line(rr - 0.5, 0.006, px));
      let cross = max(line(q.x, 0.008, px), line(q.y, 0.008, px)) * step(0.22, rr) * step(rr, 1.14);
      m = max(m, cross);
      m = max(m, line(rr - 1.0, 0.035, px) * step(0.62, fract((ang + T * 0.8) / TAU * 8.0)));
      hot = disc(rr - 0.05, px);
    }
    default {  // the wheel: a slot-machine roulette
      let s = fract((ang + T * 1.3) / TAU * 12.0);
      m = max(disc(abs(rr - 0.82) - 0.12, px) * step(0.5, s), line(rr - 1.02, 0.018, px));
      m = max(m, line(rr - 0.64, 0.012, px));
      let a = ang - T * 0.9; let st = TAU / 16.0; let id = floor(a / st + 0.5);
      let c = vec2f(cos(id * st + T * 0.9), sin(id * st + T * 0.9)) * 1.14;
      hot = disc(length(q - c) - 0.035, px) * step(0.5, fract(id * 0.5 + floor(T * 8.0) * 0.5));
      let sb = TAU / 5.0; let b = abs(ang + T * 0.5 - sb * floor((ang + T * 0.5) / sb + 0.5)) / sb * 2.0;
      hot = max(hot, line(rr - mix(0.46, 0.2, b), 0.016, px));
    }
  }
  return vec2f(m, hot);
}

@fragment fn fs(@builtin(position) pos : vec4f) -> @location(0) vec4f {
  let b = B[0]; let P = i32(b.pal); let T = frame.time.x;
  let sceneZ = textureLoad(linTex, vec2i(pos.xy), 0).r;
  let behind = smoothstep(b.depth + 0.7, b.depth + 4.0, sceneZ);     // only what is behind the fighters
  if (behind <= 0.0) { discard; }
  var p = (pos.xy * frame.res.zw - b.center) * vec2f(frame.misc.y, -1.0) * 2.0;   // 1 = half screen height
  let r = length(p); let a = atan2(p.y, p.x) / TAU + 0.5;
  let style = styleOf(P);
  var o = Cel(vec3f(0.0), 0.0);
  over(&o, mix(vec3f(0.004, 0.003, 0.012), PAL[P].deep.rgb * 0.2, 0.5), b.dark, 1.0);

  if (b.amount > 0.0) {
    // brush strokes rushing outward: long dry-brush bristles along the radius
    let tt = floor(T * 12.0) / 12.0;
    for (var k = 0; k < 2; k++) {
      let fk = f32(k);
      var ang = a * select(3.0, 5.0, k == 1) + fk * 0.37;
      if (style == 1 || style == 4 || style == 6) { ang += r * 0.16 - T * 0.05; }    // fire and wind strokes swirl
      let n = nz(vec2f(ang, r * 0.10 - tt * select(0.9, 1.5, k == 1))).r;
      let br = nz(vec2f(ang * 7.0, r * 0.05 - tt * 1.3)).a;
      let stroke = smoothstep(0.60, 0.64, n + (br - 0.5) * 0.22) * smoothstep(0.30, 0.75, r - fk * 0.1);
      let edge = smoothstep(0.54, 0.58, n + (br - 0.5) * 0.22) * smoothstep(0.30, 0.75, r - fk * 0.1) - stroke;
      over(&o, PAL[P].deep.rgb * 0.5, 0.82, stroke * b.amount);
      over(&o, mix(PAL[P].fringe.rgb, PAL[P].main.rgb, fk) * 1.2, 0.75, sat(edge) * b.amount);
      over(&o, PAL[P].hot.rgb * 2.0, 0.8, step(0.80, br) * stroke * step(0.69, n) * b.amount);
    }
  }
  if (b.sigil > 0.0) {
    let px = 2.0 * frame.res.w;
    let grow = 1.0 - pow(1.0 - sat(b.age * 3.5), 3.0);
    let q = p / (0.72 * (0.55 + 0.45 * grow));
    let m = sigil(style, q, T, px * 1.6);
    let dis = step(1.0 - b.sigil, nz(q * 0.3).g + 0.05);
    over(&o, PAL[P].main.rgb * 2.6, 0.9, m.x * dis);
    over(&o, PAL[P].hot.rgb * 4.4, 0.95, m.y * dis);
    over(&o, PAL[P].main.rgb * 0.3 * sq(sat(1.0 - abs(length(q) - 0.9) / 0.5)) * b.sigil, 0.0, 1.0);
  }
  return vec4f(o.c * behind, o.a * behind);
}
