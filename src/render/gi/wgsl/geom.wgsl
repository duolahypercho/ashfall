// Half-resolution view depth and world normal. One fixed pixel of each 2x2 block, so surfaces never blend.
#include <frame>
#include <common>
@group(1) @binding(0) var linTex : texture_2d<f32>;
@group(1) @binding(1) var gNormal : texture_2d<f32>;
@group(1) @binding(2) var gDepth : texture_depth_2d;
@group(1) @binding(3) var outGeom : texture_storage_2d<rgba32float, write>;

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = textureDimensions(outGeom);
  if (any(id.xy >= size)) { return; }
  let p = min(vec2i(id.xy) * 2, vec2i(frame.res.xy) - 1);
  var z = textureLoad(linTex, p, 0).r;
  if (textureLoad(gDepth, p, 0) >= 1.0) { z = 0.0; }          // sky
  textureStore(outGeom, id.xy, vec4f(z, octDecode(textureLoad(gNormal, p, 0).xy)));
}
