// Lights every grid point of every live smoke card: sun through the shadow map, sky and bounce from the probes, energy lights.
// A compute pass, so any shadow or GI chunk can be used and only live cards are paid for.
#include <frame>
#include <common>
#include "shared.wgsl"
#include <vsm 2>
#include <gi 3>

@group(1) @binding(0) var<storage, read> smoke : array<Smoke>;
@group(1) @binding(1) var<storage, read> keys : array<u32>;
@group(1) @binding(2) var<storage, read_write> lit : array<Lit>;
@group(1) @binding(3) var<storage, read> args : array<u32>;

// A beam a hand away would drive the dust far past white and flatten every billow: roll the energy lights off, hue kept.
fn squeeze(c : vec3f) -> vec3f { return c / (1.0 + max3(c) / 9.0); }

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let t = id.x;
  let ii = t / 9u;
  if (ii >= args[1]) { return; }
  let s = smoke[keys[ii] & 2047u];
  let c = smokeCard(s, t % 9u);
  let world = c.world; let R = c.R; let U = c.U; let V = c.V; let size = c.size;

  var e : array<vec3f, 6>;
  let L = frame.sunDir.xyz;
  let sp = world + L * 0.05;
  let sh = sunShadow(sp, L, vec2f(f32(t % 61u), f32(t % 53u)), distance(sp, frame.camPos.xyz));
  let E = frame.sunColor.rgb * sh;
  var l = vec3f(dot(L, R), dot(L, U), dot(L, V));
  var p = max(l, vec3f(0.0)); var n = max(-l, vec3f(0.0));
  e[0] = E * p.x * p.x; e[1] = E * n.x * n.x; e[2] = E * p.y * p.y; e[3] = E * n.y * n.y; e[4] = E * p.z * p.z; e[5] = E * n.z * n.z;
  // forward scattering: looking toward the sun, thin parts of the cloud light up
  let rim = E * pow(sat(dot(-V, L)), 4.0) * 0.9;

  // sky and bounce light from the probes, from above and from the camera side
  let up = giProbe(world, vec3f(0.0, 1.0, 0.0)) * 0.52;
  let front = giProbe(world, V) * 0.62;
  e[0] += (up + front) * 0.4; e[1] += (up + front) * 0.4; e[2] += up; e[3] += front * 0.4; e[4] += front * 0.75; e[5] += front * 0.6;

  // dynamic lights, including from inside the cloud
  var d0 = vec3f(0.0); var d1 = vec3f(0.0); var d2a = vec3f(0.0); var d3 = vec3f(0.0); var d4 = vec3f(0.0); var d5 = vec3f(0.0);
  for (var i = 0u; i < frame.counts.x; i++) {
    let lt = lights[i];
    if (lt.kind == 1.0) { continue; }
    let cp = closestOnSegment(world, lt.posA, lt.posB);
    let d = cp - world; let d2 = dot(d, d); let r2 = lt.range * lt.range;
    let w = sat(1.0 - (d2 * d2) / (r2 * r2));
    if (w <= 0.0) { continue; }
    let soft = max(lt.size, size * 0.55);
    let atten = w * w / (d2 + soft * soft);
    let c3 = lt.color * atten;
    let Ld = d / sqrt(max(d2, 1e-6));
    l = vec3f(dot(Ld, R), dot(Ld, U), dot(Ld, V));
    p = max(l, vec3f(0.0)); n = max(-l, vec3f(0.0));
    let inside = sat(1.0 - sqrt(d2) / (size * 1.2)) * 0.5;       // a source within the puff lights it from every side
    d0 += c3 * (p.x * p.x + inside); d1 += c3 * (n.x * n.x + inside); d2a += c3 * (p.y * p.y + inside);
    d3 += c3 * (n.y * n.y + inside); d4 += c3 * (p.z * p.z + inside); d5 += c3 * (n.z * n.z + inside);
  }
  e[0] += squeeze(d0); e[1] += squeeze(d1); e[2] += squeeze(d2a); e[3] += squeeze(d3); e[4] += squeeze(d4); e[5] += squeeze(d5);
  var o : Lit;
  o.e0 = vec4f(e[0], 0.0); o.e1 = vec4f(e[1], 0.0); o.e2 = vec4f(e[2], 0.0); o.e3 = vec4f(e[3], 0.0); o.e4 = vec4f(e[4], 0.0); o.e5 = vec4f(e[5], 0.0); o.rim = vec4f(rim, 0.0);
  lit[t] = o;
}
