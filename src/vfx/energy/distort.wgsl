// Refraction into the distortion buffer (rg = uv offset, b = chroma split). Same instance layout as the sprites.
#include <frame>
#include <common>
struct Sprite { c : vec3f, kind : f32, u : vec3f, t : f32, v : vec3f, seed : f32, pal : f32, intensity : f32, p0 : f32, p1 : f32, alpha : f32, pull : f32, p2 : f32, pad : f32 };
@group(1) @binding(0) var<storage, read> S : array<Sprite>;
@group(1) @binding(1) var noiseTex : texture_2d<f32>;

struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(-1, -1), vec2f(1, -1), vec2f(-1, 1), vec2f(-1, 1), vec2f(1, -1), vec2f(1, 1));
  let s = S[ii]; let q = corner[vi];
  var o : O; o.p = frame.viewProj * vec4f(s.c + s.u * q.x + s.v * q.y, 1.0); o.q = q; o.i = ii;
  return o;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let s = S[i.i]; let q = i.q; let T = frame.time.x;
  var off = vec2f(0.0); var chroma = 0.0;
  if (s.kind < 0.5) {            // expanding lens ring
    let r = length(q); let e = 1.0 - pow(1.0 - s.t, 2.5);
    let R = mix(0.15, 0.85, e);
    let band = exp(-sq((r - R) / (0.07 + 0.05 * s.t))) * smoothstep(1.0, 0.86, r);
    let dir = normalize(q + vec2f(1e-5));
    off = vec2f(dir.x, -dir.y) * band * s.intensity * (1.0 - s.t);
    chroma = band * (1.0 - s.t) * s.intensity * 0.35;
  } else {                       // heat shimmer: a long soft strip around a beam, or a round blob
    let fall = select(sq(sat(1.0 - length(q))), sq(sat(1.0 - abs(q.y))) * sat((1.0 - abs(q.x)) * 6.0), s.kind < 1.5);
    let uv = select(q * 0.9, vec2f(q.x * s.p0 * 0.11 - T * 2.6, q.y * 0.5), s.kind < 1.5);
    let n = textureSampleLevel(noiseTex, sRepeat, uv + vec2f(0.0, -T * 0.7) + s.seed, 0.0).rg - 0.5;
    off = n * fall * s.intensity;
  }
  return vec4f(off * s.alpha, chroma * s.alpha, 0.0);
}
