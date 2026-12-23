// Depth-aware upsample of the half resolution smoke buffer onto the HDR image.
#include <frame>
#include <common>
@group(1) @binding(0) var smokeTex : texture_2d<f32>;
@group(1) @binding(1) var linTex : texture_2d<f32>;
@group(1) @binding(2) var idTex : texture_2d<f32>;
@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4f { return fsTriangle(i); }
@fragment fn fs(@builtin(position) p : vec4f) -> @location(0) vec4f {
  let z = textureLoad(linTex, vec2i(p.xy), 0).r;
  let size = vec2i(textureDimensions(smokeTex));
  // half texel n was shaded at its centre, which is full resolution coordinate 2n + 1
  let h = p.xy * 0.5 - 0.5;
  let b = vec2i(floor(h)); let f = h - floor(h);
  var sum = vec4f(0.0); var wsum = 0.0;
  for (var j = 0; j < 4; j++) {
    let o = vec2i(j & 1, j >> 1);
    let c = clamp(b + o, vec2i(0), size - 1);
    let s = textureLoad(smokeTex, c, 0);
    let zh = textureLoad(linTex, c * 2, 0).r;
    let w = select(1.0 - f.x, f.x, o.x == 1) * select(1.0 - f.y, f.y, o.y == 1);
    let dw = w / (0.02 + abs(zh - z) / max(z, 0.1) * 12.0);
    sum += s * dw; wsum += dw;
  }
  var c = sum / max(wsum, 1e-5);
  // the figures (material ids 10..15) must stay readable in any cloud: it can veil them, not hide them
  let id = textureLoad(idTex, vec2i(p.xy), 0).a * 255.0;
  if (id > 9.5 && id < 15.5) { c *= 0.34 / max(0.34, c.a); }
  if (c.a <= 0.0 && dot(c.rgb, vec3f(1.0)) <= 0.0) { discard; }
  return c;
}
