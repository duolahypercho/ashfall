// The weather of an ultimate: dims the world (the fighters much less) and lays each fighter's own sky behind them.
#include <frame>
#include <common>
// top: rgb, world dim   low: rgb, figure dim   a: pattern, pattern amount, seconds, depth of the fighters   b: player, seed, 0, 0
struct Veil { top : vec4f, low : vec4f, a : vec4f, b : vec4f };
@group(1) @binding(0) var<storage, read> V : array<Veil>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }

@fragment fn fs(@builtin(position) pos : vec4f) -> @location(0) vec4f {
  let v = V[0]; let T = v.a.z; let P = i32(v.b.x);
  let pix = vec2i(pos.xy);
  let uv = pos.xy * frame.res.zw;
  let figure = textureLoad(normalTex, pix, 0).a > 0.5;
  let sceneZ = textureLoad(linTex, pix, 0).r;
  let behind = smoothstep(v.a.w + 0.8, v.a.w + 4.5, sceneZ);
  let p = (uv - 0.5) * vec2f(frame.misc.y, -1.0) * 2.0;            // 1 = half the screen height
  let far = smoothstep(v.a.w + 5.0, v.a.w + 24.0, sceneZ);
  var o = Cel(vec3f(0.0), 0.0);
  // near things only lose brightness (their own colours stay; the ultimate's colour reaches them as light);
  // only the distance takes the sky's hue
  let sky = mix(v.low.rgb, v.top.rgb, sat(p.y * 0.8 + 0.4));
  if (figure) { over(&o, vec3f(0.0), v.low.w, 1.0); }
  else { over(&o, sky * far * 0.5, v.top.w * mix(0.7, 1.0, behind), 1.0); }
  let pat = i32(v.a.x);
  // fire, wind and sunburst live in the sky; lightning, snow and the night's rim may come nearer, never onto a figure
  let amt = v.a.y * select(behind, far, pat == 2 || pat == 5 || pat == 7) * select(1.0, 0.0, figure);
  if (amt <= 0.001) { return vec4f(o.c, o.a); }
  switch (i32(v.a.x)) {
    case 1 {      // storm: forked verticals that strike and die on threes
      let tt = floor(T * 14.0);
      for (var k = 0; k < 4; k++) {
        let h = hash33(vec3i(k, i32(tt), 7));
        if (h.z > 0.55) { continue; }
        let wob = (nz(vec2f(p.y * 0.45 + h.y * 3.0, h.x)).a - 0.5) * 0.5 + (nz(vec2f(p.y * 1.7, h.y)).a - 0.5) * 0.14;
        let d = abs(p.x - (h.x * 3.6 - 1.8) - wob);
        over(&o, PAL[P].main.rgb * 1.6, 0.6, aa(d, 0.022, 0.012) * smoothstep(-0.35, 0.2, p.y) * amt);
        over(&o, PAL[P].core.rgb * 3.0, 1.0, aa(d, 0.006, 0.004) * smoothstep(-0.35, 0.2, p.y) * amt);
      }
    }
    case 2 {      // hell: heat climbing from below in torn tongues
      let n = nz(vec2f(p.x * 0.55, p.y * 0.3 - T * 0.55)).r + (nz(vec2f(p.x * 1.7, p.y * 0.9 - T * 1.4)).g - 0.5) * 0.5;
      let h = n - (p.y + 1.02) * 0.82;          // the fire stays low, the sky above it stays dark
      over(&o, PAL[P].fringe.rgb * 1.2, 0.8, smoothstep(0.02, 0.07, h) * amt);
      over(&o, PAL[P].main.rgb * 1.5, 0.85, smoothstep(0.16, 0.21, h) * amt);
      over(&o, PAL[P].hot.rgb * 1.3, 0.75, smoothstep(0.36, 0.40, h) * amt);
      over(&o, vec3f(0.01, 0.002, 0.002), 0.8, smoothstep(0.1, 0.5, nz(vec2f(p.x * 0.3 + T * 0.1, p.y * 0.5 - T * 0.2)).r - 0.35) * sat(p.y) * amt);
    }
    case 3 {      // night: nothing but a violet rim round the edge of the picture and a thin moon
      let vig = smoothstep(0.75, 1.9, length(p * vec2f(0.72, 1.0)));
      over(&o, PAL[P].fringe.rgb * 0.45, 0.8, vig * amt * 0.4);
      if (sceneZ > 300.0) {
        let far4 = frame.invViewProj * vec4f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.5, 1.0);
        let ray = normalize(far4.xyz / far4.w - frame.camPos.xyz);
        let to = normalize(vec3f(0.34, 0.2, -1.0));
        let right = normalize(cross(to, vec3f(0.0, 1.0, 0.0))); let upv = cross(right, to);
        if (dot(ray, to) > 0.9) {
          let q = vec2f(dot(ray, right), dot(ray, upv)) / 0.042;          // 1 = the disc's radius
          let r = length(q);
          let lit = (1.0 - smoothstep(0.96, 1.0, r)) * smoothstep(0.82, 0.9, length(q - vec2f(0.42, 0.26)));
          over(&o, PAL[P].hot.rgb * 0.5, 0.5, sq(sat(1.0 - (r - 0.8) / 2.6)) * 0.45 * v.a.y);      // halo
          over(&o, mix(PAL[P].hot.rgb, vec3f(1.0), 0.5) * 0.9, 0.9, lit * v.a.y);
          over(&o, vec3f(2.2, 2.0, 2.6), 1.0, lit * smoothstep(0.86, 0.97, r) * v.a.y);             // the thin bright edge
        }
      }
    }
    case 5 {      // wind: long curved strokes sweeping round the fight
      for (var k = 0; k < 2; k++) {
        let y = p.y + sin(p.x * 1.3 + T * 2.0 + f32(k) * 2.0) * 0.22 + p.x * p.x * 0.05;
        let band = y * select(3.1, 5.3, k == 1) + f32(k) * 0.37;
        let h = hash11(u32(floor(band) + 64.0) + u32(k) * 131u);
        let run = fract(p.x * (0.16 + 0.1 * h) - T * (0.9 + h) + h * 7.0);
        let d = abs(fract(band) - 0.5);
        let k2 = sat(1.0 - abs(run - 0.3) / 0.3) * step(0.35, h);
        over(&o, PAL[P].main.rgb * 1.3, 0.55, aa(d, 0.09 * k2, 0.02) * step(0.001, k2) * amt);
        over(&o, PAL[P].core.rgb * 1.6, 0.8, aa(d, 0.025 * k2, 0.012) * step(0.001, k2) * amt);
      }
    }
    case 6 {      // stillness: snow that hangs, barely moving
      for (var k = 0; k < 3; k++) {
        let s = 4.0 + f32(k) * 4.0;
        let q = p * s + vec2f(f32(k) * 7.3, T * (0.08 + 0.04 * f32(k)));
        let c = floor(q); let h = hash33(vec3i(vec2i(c), k));
        if (h.z > 0.45) { continue; }
        let d = length(fract(q) - 0.2 - 0.6 * h.xy);
        over(&o, vec3f(0.8, 0.9, 1.0), 0.9, aa(d, 0.04 + 0.04 * h.z, 0.02) * amt);
      }
      over(&o, vec3f(0.16, 0.26, 0.48), 0.18, smoothstep(1.0, 2.0, length(p * vec2f(0.7, 1.0))) * v.a.y * select(1.0, 0.0, figure));
    }
    case 7 {      // gold: a turning sunburst
      let a = atan2(p.y - 0.1, p.x) / TAU + T * 0.035; let r = length(p - vec2f(0.0, 0.1));
      let ray = abs(fract(a * 22.0) - 0.5);
      over(&o, PAL[P].main.rgb * 0.9, 0.55, aa(ray, 0.17, 0.012) * smoothstep(0.35, 0.9, r) * amt);
      over(&o, PAL[P].hot.rgb * 1.5, 0.6, aa(ray, 0.05, 0.008) * smoothstep(0.5, 1.2, r) * amt);
      over(&o, PAL[P].hot.rgb * 1.2, 0.5, aa(abs(r - 0.92), 0.012, 0.005) * amt);
    }
    default {}
  }
  return vec4f(o.c, o.a);
}
