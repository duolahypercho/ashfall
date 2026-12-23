// The visible sky of the Hollow: the baked nebula, stars, and one huge cracked moon lit from inside.
#include <frame>
#include <common>
#include <sky>
#include "hollow_common.wgsl"

@group(1) @binding(0) var skyHi : texture_2d<f32>;

struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.p.z = 0.0; o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }

fn stars(d : vec3f, scale : f32, keep : f32, size : f32) -> vec3f {
  let p = d * scale;
  let i = vec3i(floor(p));
  let h = hash33(i);
  if (h.x < keep) { return vec3f(0.0); }
  let c = vec3f(i) + 0.25 + 0.5 * hash33(i + vec3i(7, 3, 1));
  let r = length(p - c);
  let tw = 0.75 + 0.25 * sin(frame.time.x * (1.0 + h.y * 3.0) + h.z * 40.0);
  return mix(vec3f(0.65, 0.75, 1.0), vec3f(1.0, 0.82, 0.62), h.y) * smoothstep(size, 0.0, r) * sq((h.x - keep) / (1.0 - keep)) * tw;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let d = normalize(worldFromDepth(i.uv, 0.5) - frame.camPos.xyz);
  var c = textureSampleLevel(skyHi, sRepeat, skyUV(d), 0.0).rgb;
  let high = smoothstep(-0.02, 0.10, d.y);
  c += (stars(d, 210.0, 0.985, 0.42) * 2.4 + stars(d, 95.0, 0.988, 0.30) * 5.0 + stars(d, 480.0, 0.975, 0.5) * 0.7) * high;

  let right = normalize(cross(MOON, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, MOON);
  let q = vec2f(dot(d, right), dot(d, up)) / sin(MOON_R);
  let r = length(q);
  if (dot(d, MOON) > 0.0 && r < 1.9) {
    if (r < 1.0) {
      let n = vec3f(q, sqrt(1.0 - r * r));
      let maria = smoothstep(-0.05, 0.30, fbm3(n * 2.1 + 4.0, 5));
      let grain = fbm3(n * 9.0, 4);
      var alb = mix(vec3f(0.60, 0.63, 0.72), vec3f(0.20, 0.22, 0.31), maria) * (0.85 + grain * 0.9);
      // craters: rims bright on the lit side, floors dark
      for (var k = 0; k < 2; k++) {
        let s = 4.5 + f32(k) * 6.0;
        let cell = vec3i(floor(n * s)); let h = hash33(cell + 11);
        if (h.x > 0.55) {
          let e = length(n * s - (vec3f(cell) + 0.3 + 0.4 * h)) / (0.14 + 0.22 * h.y);
          alb *= 1.0 - 0.35 * smoothstep(1.0, 0.55, e);
          alb += vec3f(0.22) * exp(-sq((e - 1.05) * 6.0)) * sat(0.5 + (q.x - 0.2));
        }
      }
      // lit from the right and above, a soft terminator, a thin bright limb
      let L = normalize(vec3f(-0.55, 0.40, 0.66));
      var m = alb * (0.09 + 1.25 * sat(dot(n, L)));
      m += vec3f(0.14, 0.18, 0.40) * pow(1.0 - n.z, 3.0);
      // the cracks: one great rift and a web of small ones, violet-white light inside
      let w = vec3f(gnoise3(n * 3.0), gnoise3(n * 3.0 + 5.0), gnoise3(n * 3.0 + 9.0)) * 0.13 + vec3f(gnoise3(n * 11.0), gnoise3(n * 11.0 + 4.0), gnoise3(n * 11.0 + 8.0)) * 0.05;
      let rift = abs(dot(n + w * 0.8, normalize(vec3f(0.82, 0.55, -0.12))) - 0.06);
      let web = abs(gnoise3((n + w) * 2.6 + 2.0));
      let near = smoothstep(0.55, 0.0, rift);
      let pulse = 0.85 + 0.15 * sin(frame.time.x * 0.9 + n.y * 6.0);
      let core = smoothstep(0.012, 0.002, rift) + smoothstep(0.018, 0.002, web) * near * 0.7;
      let glow = exp(-rift / 0.035) * 0.35 + exp(-web / 0.04) * near * 0.15;
      m *= 1.0 - smoothstep(0.045, 0.012, rift) * 0.75 - smoothstep(0.045, 0.012, web) * near * 0.55;
      m += (vec3f(4.2, 3.0, 6.5) * core + vec3f(0.55, 0.20, 1.1) * glow) * pulse;
      let edge = smoothstep(1.0, 0.985, r);
      c = mix(c, m, edge);
    }
    // halo and the shards that broke off, drifting beside the rift
    c += vec3f(0.14, 0.17, 0.36) * exp(-max(r - 1.0, 0.0) * 6.0) * smoothstep(0.98, 1.02, r);
    if (r > 1.02) {
      let p = q * 9.0 + vec2f(frame.time.x * 0.03, 0.0);
      let cell = vec2i(floor(p)); let h = hash33(vec3i(cell, 5));
      let along = exp(-sq((dot(q, vec2f(0.82, 0.55)) - 0.06) / 0.28)) * smoothstep(1.85, 1.1, r) * smoothstep(-0.2, 0.5, q.y);
      if (h.x > 0.62) {
        let o = p - (vec2f(cell) + 0.25 + 0.5 * h.yz);
        let size = (0.06 + 0.3 * h.y * h.y) * along;
        let s = smoothstep(size, size * 0.75, length(o) + gnoise3(vec3f(o * 7.0, h.x * 9.0)) * 0.12);
        c = mix(c, vec3f(0.30, 0.32, 0.46) * (0.35 + 0.9 * sat(-o.x * 3.0 + 0.5)), s);
      }
    }
  }
  return vec4f(c, 1.0);
}
