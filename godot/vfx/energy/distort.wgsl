// Refraction into the distortion buffer (rg = uv offset, b = chroma split). p2: 0 ripple ring, 1 long strip (beams), 2 blob.
#include <frame>
#include <common>
#include "inst.wgsl"
@group(1) @binding(1) var noiseTex : texture_2d<f32>;
@group(1) @binding(2) var normalTex : texture_2d<f32>;

@fragment fn fs(i : O) -> @location(0) vec4f {
  let s = S[i.i]; let q = i.q; let T = frame.time.x; let amp = s.c.y; let kind = s.e.z;
  var off = vec2f(0.0); var chroma = 0.0;
  if (kind < 0.5) {
    let r = length(q); let e = 1.0 - pow(1.0 - i.t, 2.5);
    let R = mix(0.15, 0.85, e);
    let band = exp(-sq((r - R) / (0.07 + 0.05 * i.t))) * smoothstep(1.0, 0.86, r);
    let dir = normalize(q + vec2f(1e-5));
    off = vec2f(dir.x, -dir.y) * band * amp * (1.0 - i.t);
    chroma = band * (1.0 - i.t) * amp * 0.35;
  } else {
    let fall = select(sq(sat(1.0 - length(q))), sq(sat(1.0 - abs(q.y))) * sat((1.0 - abs(q.x)) * 6.0), kind < 1.5);
    let uv = select(q * 0.9, vec2f(q.x * s.c.z * 0.11 - T * 2.6, q.y * 0.5), kind < 1.5);
    let n = textureSampleLevel(noiseTex, sRepeat, uv + vec2f(0.0, -T * 0.7) + s.f.y, 0.0).rg - 0.5;
    off = n * fall * amp;
  }
  let dim = select(1.0, 0.2, textureLoad(normalTex, vec2i(i.p.xy) * 2, 0).a > 0.5);      // bodies keep their shape
  return vec4f(off * s.e.x * dim, chroma * s.e.x * dim, 0.0);
}
