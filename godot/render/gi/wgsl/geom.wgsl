// Half-resolution view depth, octahedral world normal and character flag. One fixed pixel of each 2x2 block, so surfaces never blend.
#include <frame>
#include <common>
@group(1) @binding(0) var linTex : texture_2d<f32>;
@group(1) @binding(1) var gNormal : texture_2d<f32>;
@group(1) @binding(2) var outGeom : texture_storage_2d<rgba32float, write>;   // x view depth (0 = sky), yz oct normal, w 1 = character

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = textureDimensions(outGeom);
  if (any(id.xy >= size)) { return; }
  let p = min(vec2i(id.xy) * 2, vec2i(frame.res.xy) - 1);
  var z = textureLoad(linTex, p, 0).r;
  if (isSky(z)) { z = 0.0; }
  let n = textureLoad(gNormal, p, 0);
  textureStore(outGeom, id.xy, vec4f(z, n.xy, select(0.0, 1.0, n.w > 0.5)));
}
