// Super / beam-charge backdrop: darkens the world behind the fighters, lays dark brush strokes and the owner's sigil.
#include <frame>
#include <common>
struct Backdrop { center : vec2f, amount : f32, dark : f32, pal : f32, depth : f32, age : f32, sigil : f32 };
@group(1) @binding(0) var<storage, read> B : array<Backdrop>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
#include <fx-energy>

@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }

fn poly(p : vec2f, n : f32, rot : f32) -> f32 {
  let a = atan2(p.y, p.x) + rot; let s = TAU / n;
  return cos(floor(0.5 + a / s) * s - a) * length(p);
}
fn line(d : f32, w : f32, px : f32) -> f32 { return 1.0 - smoothstep(w - px, w + px, abs(d)); }

@fragment fn fs(@builtin(position) pos : vec4f) -> @location(0) vec4f {
  let b = B[0]; let pal = i32(b.pal); let T = frame.time.x;
  let sceneZ = textureLoad(linTex, vec2i(pos.xy), 0).r;
  // only what is behind the fighters
  let behind = smoothstep(b.depth + 0.7, b.depth + 4.0, sceneZ);
  if (behind <= 0.0) { discard; }
  var p = (pos.xy * frame.res.zw - b.center) * vec2f(frame.misc.y, -1.0) * 2.0;   // 1 = half screen height
  let r = length(p); let a = atan2(p.y, p.x) / TAU + 0.5;
  var o = Cel(vec3f(0.0), 0.0);
  over(&o, vec3f(0.004, 0.003, 0.012) * select(1.0, 0.4, pal == 1), b.dark, 1.0);

  if (b.amount > 0.0) {
    // brush strokes rushing outward: long dry-brush bristles along the radius
    let tt = floor(T * 12.0) / 12.0;
    for (var k = 0; k < 2; k++) {
      let fk = f32(k);
      var ang = a * select(3.0, 5.0, k == 1) + fk * 0.37;
      if (pal == 1) { ang += r * 0.16 - T * 0.05; }    // hellfire strokes swirl
      let n = nz(vec2f(ang, r * 0.10 - tt * select(0.9, 1.5, k == 1))).r;
      let br = nz(vec2f(ang * 7.0, r * 0.05 - tt * 1.3)).a;
      let stroke = smoothstep(0.60, 0.64, n + (br - 0.5) * 0.22) * smoothstep(0.30, 0.75, r - fk * 0.1);
      let edge = smoothstep(0.54, 0.58, n + (br - 0.5) * 0.22) * smoothstep(0.30, 0.75, r - fk * 0.1) - stroke;
      over(&o, P_DEEP[pal] * 0.5, 0.82, stroke * b.amount);
      over(&o, mix(P_FRINGE[pal], P_MAIN[pal], fk) * 1.3, 0.75, sat(edge) * b.amount);
      over(&o, P_HOT[pal] * 2.2, 0.8, step(0.80, br) * stroke * step(0.69, n) * b.amount);
    }
  }
  if (b.sigil > 0.0) {
    let px = 2.0 * frame.res.w;
    let grow = 1.0 - pow(1.0 - sat(b.age * 3.5), 3.0);
    let q = p / (0.72 * (0.55 + 0.45 * grow));
    var m = 0.0; var hot = 0.0;
    if (pal == 0) {
      // storm seal: two counter-turning octagons, a ring of bolt teeth, eight drum studs
      m = max(line(poly(q, 8.0, T * 0.5) - 0.92, 0.03, px), line(poly(q, 8.0, -T * 0.7) - 0.79, 0.01, px));
      let ang = atan2(q.y, q.x) + T * 0.5;
      let zig = abs(fract(ang / TAU * 24.0) - 0.5) - 0.25;
      m = max(m, line(length(q) - 1.1 - zig * 0.18, 0.022 * sat(0.5 + zig * 3.0) + 0.006, px));
      let s = TAU / 8.0; let id = floor(ang / s + 0.5);
      let c = vec2f(cos(id * s - T * 0.5), sin(id * s - T * 0.5)) * 1.0;
      hot = smoothstep(px, -px, poly(q - c, 4.0, id * s) - 0.06);
      m = max(m, line(poly(q, 4.0, T * 0.9) - 0.52, 0.006, px));
    } else {
      // hellfire halo: a burning ring with curling flame teeth and three tomoe inside
      let rr = length(q); let ang = atan2(q.y, q.x);
      m = max(line(rr - 0.9, 0.018, px), line(rr - 0.74, 0.006, px));
      let f = fract((ang + rr * 2.4 - T * 1.4) / TAU * 14.0);
      let tooth = 0.93 + 0.34 * pow(1.0 - abs(f - 0.5) * 2.0, 2.0);
      m = max(m, smoothstep(px, -px, rr - tooth) * smoothstep(0.92 - px, 0.92 + px, rr));
      for (var k = 0; k < 3; k++) {
        let base = f32(k) * TAU / 3.0 - T * 1.1;
        let c = vec2f(cos(base), sin(base)) * 0.42;
        let dd = q - c;
        hot = max(hot, smoothstep(px, -px, length(dd) - 0.11));
        let da = fract((base - ang) / TAU) * TAU;
        let tail = (1.0 - da / 1.7) * 0.11;
        if (da < 1.7) { hot = max(hot, smoothstep(px, -px, abs(rr - 0.42 - (tail - 0.11) * 0.6) - tail)); }
      }
    }
    let dis = step(1.0 - b.sigil, nz(q * 0.3).g + 0.05);
    over(&o, P_MAIN[pal] * 3.0, 0.9, m * dis);
    over(&o, P_HOT[pal] * 5.5, 0.95, hot * dis);
    over(&o, P_MAIN[pal] * 0.35 * sq(sat(1.0 - abs(length(q) - 0.9) / 0.5)) * b.sigil, 0.0, 1.0);
  }
  return vec4f(o.c * behind, o.a * behind);
}
