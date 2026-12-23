// Depth-aware upsample of the quarter resolution fog, premultiplied over the lit image and sky.
#include <frame>
#include <common>
@group(1) @binding(0) var fogTex : texture_2d<f32>;
@group(1) @binding(1) var fogDepth : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;

@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }

@fragment fn fs(@builtin(position) pos : vec4f) -> @location(0) vec4f {
  let lin = textureLoad(linTex, vec2i(pos.xy), 0).r;
  let c = (pos.xy - 2.0) * 0.25 - 0.5 + 0.5 / 4.0;
  let base = vec2i(floor(c)); let f = fract(c);
  let hi = vec2i(textureDimensions(fogTex)) - 1;
  var sum = vec4f(0.0); var total = 0.0;
  for (var k = 0; k < 4; k++) {
    let o = vec2i(k & 1, k >> 1);
    let p = clamp(base + o, vec2i(0), hi);
    let bw = mix(1.0 - f.x, f.x, f32(o.x)) * mix(1.0 - f.y, f.y, f32(o.y));
    let z = textureLoad(fogDepth, p, 0).r;
    let w = (bw + 0.02) / (1e-3 + abs(min(z, 90.0) - min(lin, 90.0)) / (min(lin, 90.0) * 0.08 + 0.1) + 0.05);
    sum += textureLoad(fogTex, p, 0) * w; total += w;
  }
  let v = sum / total;
  return vec4f(v.rgb, 1.0 - v.a);
}
