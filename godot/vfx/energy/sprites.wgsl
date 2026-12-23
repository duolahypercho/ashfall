// Designed-shape quads. Each kind is a drawn silhouette with hard cel bands, animated by its normalized age t.
#include <frame>
#include <common>
#include "inst.wgsl"
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var<storage, read> PAL : array<Pal>;
@group(1) @binding(4) var normalTex : texture_2d<f32>;
#include "fx.wgsl"

struct Sp { kind : i32, pal : i32, t : f32, seed : f32, k : f32, p0 : f32, p1 : f32, p2 : f32 };

fn angDiff(a : f32, b : f32) -> f32 { return abs(fract((a - b) / TAU + 0.5) - 0.5) * TAU; }
fn sdBox(p : vec2f, b : vec2f) -> f32 { let d = abs(p) - b; return length(max(d, vec2f(0.0))) + min(max(d.x, d.y), 0.0); }
fn sdSeg(p : vec2f, a : vec2f, b : vec2f) -> f32 { let pa = p - a; let ba = b - a; return length(pa - ba * sat(dot(pa, ba) / dot(ba, ba))); }

#include "shapes_core.wgsl"
#include "shapes_fighters.wgsl"

@fragment fn fs(i : O) -> @location(0) vec4f {
  let n = S[i.i]; let q = i.q;
  let s = Sp(i32(n.p.w), i32(n.c.x), i.t, n.f.y, n.c.y, n.c.z, n.c.w, n.e.z);
  let w = clamp(fwidth(q.x) + fwidth(q.y), 0.002, 0.12) * 0.6;
  let pix = vec2i(i.p.xy);
  let sceneZ = textureLoad(linTex, pix, 0).r;
  let fade = select(1.0, sat((1.0 - s.t) / max(n.e.w, 0.001)), n.e.w > 0.0);
  let k = n.e.x * fade * sat((sceneZ - i.z + n.e.y) * 7.0 + 0.15);
  if (k == 0.0) { discard; }
  let figure = textureLoad(normalTex, pix, 0).a > 0.5;
  var o = Cel(vec3f(0.0), 0.0);
  switch (s.kind) {
    case 0 { o = star(s, q, w); }
    case 1 { o = core(s, q, w); }
    case 2 { o = ring(s, q, w); }
    case 3 { o = shard(s, q, w); }
    case 4 { o = plate(s, q, w); }
    case 5 { o = slash(s, q, w); }
    case 6 { o = orb(s, q, w, figure); }
    case 7 { o = needle(s, q, w); }
    case 8 { o = petals(s, q, w); }
    case 9 { o = slices(s, q, w); }
    case 10 { let r = length(q); o = Cel(PAL[s.pal].main.rgb * s.k * sq(sat(1.0 - r)) * (1.0 - s.t), 0.0); }
    case 11 { if (!figure) { o = converge(s, q, w); } }
    case 12 { o = spear(s, q, w); }
    case 13 { o = tongue(s, q, w); }
    case 14 { o = feather(s, q, w); }
    case 15 { o = rock(s, q, w); }
    case 16 { o = crystal(s, q, w); }
    case 17 { o = flake(s, q, w); }
    case 18 { o = cloud(s, q, w); }
    case 19 { o = jade(s, q, w); }
    case 20 { o = coin(s, q, w); }
    case 21 { o = symbol(s, q, w); }
    case 22 { o = rocket(s, q, w); }
    case 23 { o = bullet(s, q, w); }
    case 24 { o = muzzle(s, q, w); }
    case 25 { o = windblade(s, q, w); }
    case 26 { o = smoke(s, q, w); }
    case 27 { o = tornado(s, q, w); }
    case 28 { o = wall(s, q, w); }
    case 29 { o = reel(s, q, w); }
    case 30 { o = staff(s, q, w); }
    case 31 { o = swoosh(s, q, w); }
    case 34 { o = petalSoft(s, q, w); }
    case 35 { o = card(s, q, w); }
    case 32 { o = stance(s, q, w); if (figure) { o.c *= 0.3; o.a *= 0.3; } }
    default { o = cartridge(s, q, w); }
  }
  var r = Cel(o.c * k, o.a * k);
  if (figure) {
    // the small core at the contact point is the one thing that may stay
    let age = select(PAL[3].core.x - n.f.z, 10.0, n.f.w > 0.5);
    let b = overBody(r.c, r.a, age);
    let keep = select(0.0, 1.0 - smoothstep(0.2, 0.42, length(q)), s.kind == 1);
    r = Cel(mix(b.c, r.c, keep), mix(b.a, r.a, keep));
  }
  if (r.a < 0.002 && max3(r.c) < 0.01) { discard; }
  return vec4f(r.c, r.a);
}
