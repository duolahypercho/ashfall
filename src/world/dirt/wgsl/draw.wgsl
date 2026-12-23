// G-buffer draws of all solid debris. Vertex w = mesh variant, so one indirect draw per variant needs no extra uniform.
#include <frame>
#include <common>
#include <dirt.colors>

struct Grit { p : vec3f, size : f32, v : vec3f, vol : f32, prev : vec3f, age : f32, rest : f32, heat : f32, damp : f32, spin : f32 };
struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };

@group(1) @binding(0) var<storage, read> mesh : array<vec4f>;
@group(1) @binding(1) var<storage, read> vis : array<u32>;
@group(1) @binding(2) var<storage, read> grit : array<Grit>;
@group(1) @binding(2) var<storage, read> body : array<Body>;

struct VOut {
  @builtin(position) pos : vec4f,
  @location(0) world : vec3f,
  @location(1) cur : vec4f,
  @location(2) prev : vec4f,
  @location(3) local : vec3f,
  @location(4) up : vec3f,
  @location(5) @interpolate(flat) look : vec4f,   // x seed, y heat, z damp, w size
};

fn finishVertex(w : vec3f, pw : vec3f) -> VOut {
  var o : VOut;
  o.pos = frame.viewProj * vec4f(w, 1.0);
  o.world = w;
  o.cur = frame.viewProjNJ * vec4f(w, 1.0);
  o.prev = frame.prevViewProjNJ * vec4f(pw, 1.0);
  return o;
}

fn axisAngle(a : vec3f, ang : f32) -> vec4f { return vec4f(a * sin(ang * 0.5), cos(ang * 0.5)); }

@vertex fn vsGrit(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut {
  let m = mesh[vi];
  let i = vis[u32(m.w) * 131072u + ii];
  let g = grit[i];
  let h = hash11(i * 3u + 1u); let h2 = hash11(i * 7u + 5u);
  let axis = normalize(vec3f(h - 0.5, h2 - 0.5, fract(h * 13.7) - 0.5) + vec3f(1e-3));
  let q = axisAngle(axis, g.spin + h * TAU);
  let off = quatRotate(q, m.xyz) * g.size * smoothstep(0.45, 1.6, distance(g.p, frame.camPos.xyz));
  // fast chips smear along their path; reads as speed even before motion blur
  let motion = g.p - g.prev;
  let ml = length(motion);
  var stretch = vec3f(0.0);
  if (ml > 0.012) { let d = motion / ml; stretch = d * dot(off, d) * min(ml / (g.size * 6.0), 1.6); }
  var o = finishVertex(g.p + off + stretch, g.prev + off + stretch);
  o.local = m.xyz; o.up = quatRotate(q, vec3f(0.0, 1.0, 0.0));
  o.look = vec4f(h2, g.heat, g.damp, g.size);
  return o;
}

@vertex fn vsClod(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut {
  let m = mesh[vi];
  let i = vis[u32(m.w) * 12288u + ii];
  let b = body[i];
  var o = finishVertex(b.p + quatRotate(b.q, m.xyz) * b.r * 1.08, b.prevP.xyz + quatRotate(b.prevQ, m.xyz) * b.prevP.w * 1.08);
  o.local = m.xyz; o.up = quatRotate(b.q, vec3f(0.0, 1.0, 0.0));
  o.look = vec4f(hash11(i * 11u + 3u), b.heat, b.damp, b.r);
  return o;
}

@vertex fn vsRock(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> VOut {
  let m = mesh[vi];
  let i = vis[u32(m.w) * 384u + ii];
  let b = body[i];
  var o = finishVertex(b.p + quatRotate(b.q, m.xyz) * b.r, b.prevP.xyz + quatRotate(b.prevQ, m.xyz) * b.prevP.w);
  o.local = m.xyz; o.up = quatRotate(b.q, vec3f(0.0, 1.0, 0.0));
  o.look = vec4f(hash11(i * 17u + 9u), b.heat, b.damp, b.r);
  return o;
}

struct GOut {
  @location(0) albedo : vec4f,
  @location(1) normal : vec4f,
  @location(2) emissive : vec4f,
  @location(3) motion : vec4f,
};

fn flatNormal(world : vec3f) -> vec3f {
  var n = normalize(cross(dpdx(world), dpdy(world)) + vec3f(0.0, 1e-9, 0.0));
  if (dot(n, frame.camPos.xyz - world) < 0.0) { n = -n; }
  return n;
}

fn pack(i : VOut, albedo : vec3f, N : vec3f, rough : f32, glow : f32) -> GOut {
  // grains sitting on or in the soil get darkened where they meet it
  let above = i.world.y - heightAt(i.world.xz);
  let ao = mix(0.5, 1.0, sat(above / max(i.look.w * 1.4, 0.008)));
  var o : GOut;
  o.albedo = vec4f(sqrt(max(albedo, vec3f(0.0))), 3.0 / 255.0);
  o.normal = vec4f(octEncode(N), rough, 0.0);
  let hot = sat(glow);
  o.emissive = vec4f(vec3f(1.0, 0.27, 0.045) * hot * hot * 7.0, ao);
  let mv = (i.cur.xy / i.cur.w - i.prev.xy / i.prev.w) * vec2f(0.5, -0.5);
  o.motion = vec4f(mv, 0.0, 0.0);
  return o;
}

@fragment fn fsSoil(i : VOut) -> GOut {
  let N = flatNormal(i.world);
  let h = i.look.x;
  var dry = mix(SOIL_DRY, SOIL_DRY_LIGHT, sat(h * 1.7 - 0.55));
  // one side of every lump is old sunbaked crust, the broken faces are darker fresh soil
  let crust = smoothstep(0.15, 0.6, dot(N, i.up));
  let grain = vnoise2(i.local.xy * 4.0 + h * 31.0) * 0.5 + vnoise2(i.local.yz * 9.0 + h * 17.0) * 0.5;
  var soil = mix(mix(SOIL_DRY * 0.62, SOIL_DAMP, sat(i.look.z)), dry, crust * (1.0 - sat(i.look.z) * 0.6));
  soil = mix(soil, SOIL_DAMP, sat(i.look.z - 0.35) * 0.7);
  if (fract(h * 7.31) > 0.91) { soil = mix(SOIL_ROCK_DARK, SOIL_ROCK, fract(h * 3.7)); }
  soil *= (0.72 + 0.56 * grain) * (0.82 + 0.36 * fract(h * 19.3));
  let glow = i.look.y * (0.55 + 0.9 * sat(grain * 1.8 - 0.4));
  return pack(i, soil, N, 0.92, glow);
}

@fragment fn fsRock(i : VOut) -> GOut {
  var N = flatNormal(i.world);
  let h = i.look.x;
  let q = i.local * 2.3 + h * 27.0;
  let n1 = fbm3(q, 3); let n2 = gnoise3(q * 5.0);
  // breaks up the facets without smoothing them away
  N = normalize(N + vec3f(gnoise3(q * 3.1 + 5.0), gnoise3(q * 3.1 + 11.0), gnoise3(q * 3.1 + 23.0)) * 0.28);
  var col = mix(SOIL_ROCK_DARK, SOIL_ROCK * 1.12, sat(0.78 + n1 * 1.1 + (h - 0.5) * 0.9));
  col *= 0.85 + 0.3 * smoothstep(-0.1, 0.1, sin((i.local.y + n1 * 0.5) * 11.0 + h * 9.0));
  col *= 0.93 + 0.14 * n2;
  let dust = sat((N.y - 0.2) * 1.8 + n1 * 0.8) * (1.0 - sat(i.look.z));
  col = mix(col, SOIL_DRY * (0.95 + 0.3 * n2), dust * 0.7);
  col = mix(col, col * 0.45, sat(i.look.z) * 0.6);
  // short broken fissures: the second noise cuts the contour lines into pieces
  let crack = smoothstep(0.035, 0.0, abs(gnoise3(q * 1.9 + 41.0) + 0.25 * gnoise3(q * 6.0))) * smoothstep(0.05, 0.35, gnoise3(q * 1.1 + 67.0));
  col *= 1.0 - crack * 0.3;
  return pack(i, col, N, 0.78 + 0.15 * n2, i.look.y * crack * 2.0);
}
