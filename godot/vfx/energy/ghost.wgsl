// Afterimages: the frozen silhouettes drawn as hard-edged shells in the energy colour, breaking up as they age.
#include <frame>
#include <common>
struct Ghost { o : vec4f, u : vec4f, v : vec4f, rect : vec4f, more : vec4f };   // more.x = lifetime
@group(1) @binding(0) var<storage, read> G : array<Ghost>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var atlas : texture_2d<f32>;
@group(1) @binding(5) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

struct O { @builtin(position) p : vec4f, @location(0) st : vec2f, @location(1) @interpolate(flat) i : u32, @location(2) w : vec3f, @location(3) z : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1));
  let g = G[ii]; let k = corner[vi];
  var o : O; o.p = vec4f(3.0, 3.0, 0.5, 1.0); o.st = k; o.i = ii; o.w = vec3f(0.0); o.z = 1.0;
  let age = frame.time.x - g.v.w;
  if (age < 0.0 || age >= g.more.x) { return o; }
  let w = g.o.xyz + g.u.xyz * k.x + g.v.xyz * k.y;     // v points down the screen
  o.p = frame.viewProj * vec4f(w, 1.0); o.w = w; o.z = o.p.w;
  return o;
}

fn mask(slot : u32, st : vec2f) -> f32 {
  let c = (vec2f(vec2u(slot % 4u, slot / 4u)) + clamp(st, vec2f(0.004), vec2f(0.996))) / vec2f(4.0, 2.0);
  return textureSampleLevel(atlas, sLinear, c, 0.0).a;
}

// A hair that became a monkey: the frozen body lit through its own normals, warm light inside, a bright fresnel edge, fur in
// the light, loose strands streaming up off it, a little see-through. It grows out of a puff, grain by grain.
fn golden(i : O, g : Ghost, P : i32) -> vec4f {
  let T = frame.time.x;
  let born = sat((T - g.more.z) / 0.24);
  if (nz(i.w.xy * 1.7 + f32(i.i % 4u) * 0.37).r * 0.9 + 0.05 > born) { discard; }
  let m = mask(i.i, i.st);
  if (textureLoad(linTex, vec2i(i.p.xy), 0).r < i.z - 0.6) { discard; }
  let hair = nz(vec2f(i.w.x * 5.0 + i.w.z * 3.0, i.w.y * 0.8 - T * 0.5)).g;
  if (m < 0.5) {
    for (var k = 1; k < 6; k++) {
      let sway = sin(i.w.y * 8.0 + T * 4.0 + i.w.x * 5.0) * 0.006 * f32(k);
      if (mask(i.i, i.st + vec2f(sway, f32(k) * 0.014)) > 0.5) {
        let a = smoothstep(0.56 + 0.02 * f32(k), 0.66 + 0.02 * f32(k), nz(vec2f(i.w.x * 17.0 + i.w.z * 9.0, i.w.y * 1.6 - T * 1.7)).r) * (1.0 - f32(k) / 6.0);
        return vec4f(vec3f(1.3, 0.82, 0.25) * a, a * 0.85);
      }
    }
    discard;
  }
  let c = (vec2f(vec2u(i.i % 4u, i.i / 4u)) + clamp(i.st, vec2f(0.004), vec2f(0.996))) / vec2f(4.0, 2.0);
  let s = textureSampleLevel(atlas, sLinear, c, 0.0);
  let N = octDecode(s.rg * 2.0 - 1.0);
  let V = normalize(frame.camPos.xyz - i.w);
  let NoL = dot(N, frame.sunDir.xyz);
  let fres = pow(1.0 - sat(abs(dot(N, V))), 2.2);
  let streak = smoothstep(0.5, 0.72, hair);
  // old gold: deep in the shade, warm in the sun, only the grazing edge really shines
  let gold = vec3f(0.9, 0.42, 0.07);
  var col = mix(gold * 0.045, gold * 0.42, smoothstep(-0.35, 0.95, NoL));
  col *= 0.7 + 0.65 * streak;
  col += vec3f(1.6, 1.15, 0.5) * 0.55 * pow(sat(NoL), 6.0);
  col += vec3f(1.6, 1.0, 0.3) * 1.25 * fres;
  col += gold * 0.16 * pow(sat(dot(N, V)), 3.0);                    // the soft light inside
  let edge = m - min(mask(i.i, i.st + vec2f(0.012, 0.0)), mask(i.i, i.st - vec2f(0.012, 0.0)));
  col += vec3f(1.6, 1.1, 0.4) * 0.6 * sat(edge);
  let a = 0.74 + 0.22 * fres;
  return vec4f(col * a, a);
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let g = G[i.i]; let P = i32(g.u.w);
  // strictly behind: an afterimage never paints over a body, and never reads as one more fighter
  if (textureLoad(normalTex, vec2i(i.p.xy), 0).a > 0.5) { discard; }
  if (g.more.y > 0.5) { return golden(i, g, P) * 0.34; }
  let age = sat((frame.time.x - g.v.w) / g.more.x);
  let m = mask(i.i, i.st);
  if (m < 0.4) { discard; }
  let e = 0.018;
  let inner = min(min(mask(i.i, i.st + vec2f(e, 0.0)), mask(i.i, i.st - vec2f(e, 0.0))), min(mask(i.i, i.st + vec2f(0.0, e * 0.6)), mask(i.i, i.st - vec2f(0.0, e * 0.6))));
  let rim = sat((m - inner) * 1.6);
  if (nz(i.w.xy * 0.9 + f32(i.i) * 0.13).r < age * age) { discard; }
  var o = Cel(vec3f(0.0), 0.0);
  over(&o, PAL[P].main.rgb * 0.6, 0.3, m);
  over(&o, PAL[P].main.rgb * 2.4, 0.75, rim);
  over(&o, PAL[P].hot.rgb * 4.0, 0.9, sat(rim * 2.0 - 1.0));
  let fade = 1.0 - age * age;
  // never over what stands in front of it
  if (textureLoad(linTex, vec2i(i.p.xy), 0).r < i.z - 0.6) { discard; }
  return vec4f(o.c * fade * 0.3, o.a * fade * 0.3);
}
