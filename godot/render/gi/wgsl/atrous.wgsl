// Edge-aware a-trous step. Short history widens it, so disocclusions are smoothed instead of sparkling.
#include <frame>
#include <common>
@group(1) @binding(0) var srcTex : texture_2d<f32>;
@group(1) @binding(1) var geomTex : texture_2d<f32>;
@group(1) @binding(2) var lenTex : texture_2d<f32>;
@group(1) @binding(3) var outTex : texture_storage_2d<rgba16float, write>;

override STEP : i32 = 1;

fn viewAt(p : vec2i, z : f32) -> vec3f { return viewPosFromLinear((vec2f(p * 2) + 0.5) * frame.res.zw, z); }

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2i(textureDimensions(outTex));
  let pix = vec2i(id.xy);
  if (any(pix >= size)) { return; }
  let c = textureLoad(srcTex, pix, 0);
  let g = textureLoad(geomTex, pix, 0);
  if (g.x <= 0.0) { textureStore(outTex, pix, c); return; }
  let len = textureLoad(lenTex, pix, 0).r;
  let young = sat(1.0 - (len - 1.0) / 8.0);
  let spread = select(STEP, STEP * 2, young > 0.5);
  let P = viewAt(pix, g.x);
  let N = octDecode(g.yz);
  let Nv = normalize((frame.view * vec4f(N, 0.0)).xyz);
  let l = luma(c.rgb);
  let sigmaL = 0.35 * l + 0.06 + young * 2.0;
  var sum = c; var wsum = 1.0;
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    if (x == 0 && y == 0) { continue; }
    let q = pix + vec2i(x, y) * spread;
    if (any(q < vec2i(0)) || any(q >= size)) { continue; }
    let qg = textureLoad(geomTex, q, 0);
    if (qg.x <= 0.0) { continue; }
    let s = textureLoad(srcTex, q, 0);
    let plane = abs(dot(viewAt(q, qg.x) - P, Nv));
    var w = select(0.5, 0.25, x != 0 && y != 0);
    w *= exp(-plane / (0.004 * g.x + 0.01));
    w *= pow(max(dot(N, octDecode(qg.yz)), 0.0), 24.0);
    w *= exp(-abs(luma(s.rgb) - l) / sigmaL);
    w *= exp(-abs(s.a - c.a) * 4.0 * (1.0 - young));      // keeps contact occlusion crisp
    sum += s * w; wsum += w;
  } }
  textureStore(outTex, pix, sum / wsum);
}
