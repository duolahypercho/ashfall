// Afterimages of posed character meshes: fresnel shells in the energy colour.
#include <frame>
#include <common>
struct Ghost { pal : f32, alpha : f32, age : f32, seed : f32 };
@group(1) @binding(0) var<storage, read> G : array<Ghost>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var<storage, read> pos : array<vec4f>;
@group(1) @binding(3) var<storage, read> nrm : array<vec4f>;
#include <fx-energy>

struct O { @builtin(position) p : vec4f, @location(0) n : vec3f, @location(1) w : vec3f, @location(2) @interpolate(flat) i : u32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var o : O; let p = pos[vi].xyz;
  o.p = frame.viewProj * vec4f(p, 1.0); o.n = nrm[vi].xyz; o.w = p; o.i = ii;
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let g = G[i.i]; let pal = i32(g.pal);
  let f = 1.0 - abs(dot(normalize(i.n), normalize(frame.camPos.xyz - i.w)));
  var o = Cel(vec3f(0.0), 0.0);
  let scan = step(0.22, fract(i.w.y * 17.0));
  let er = nz(i.w.xy * 0.9 + g.seed).r;
  if (er < g.age * g.age) { discard; }
  over(&o, P_MAIN[pal] * 0.35, 0.22, mix(0.4, 1.0, scan));
  over(&o, P_MAIN[pal] * 2.0, 0.65, aa(0.55, f, 0.03));
  over(&o, P_HOT[pal] * 5.0, 0.9, aa(0.80, f, 0.03));
  return vec4f(o.c * g.alpha, o.a * g.alpha);
}
