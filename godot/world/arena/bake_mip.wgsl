// One mip step of both material maps. The slope variance that averaging removes from the normals is kept in outB.a,
// the shaders turn it into roughness so distant ground does not glitter.
@group(1) @binding(0) var srcA : texture_2d<f32>;
@group(1) @binding(1) var srcB : texture_2d<f32>;
@group(1) @binding(2) var dstA : texture_storage_2d<rgba8unorm, write>;
@group(1) @binding(3) var dstB : texture_storage_2d<rgba8unorm, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= textureDimensions(dstA))) { return; }
  let p = vec2i(id.xy) * 2;
  var a = vec4f(0.0); var s : array<vec4f, 4>; var mean = vec4f(0.0);
  for (var i = 0; i < 4; i++) {
    let q = p + vec2i(i & 1, i >> 1u);
    a += textureLoad(srcA, q, 0); s[i] = textureLoad(srcB, q, 0); mean += s[i];
  }
  mean *= 0.25;
  var v = 0.0;
  for (var i = 0; i < 4; i++) { let d = (s[i].rg - mean.rg) * 4.0; v += s[i].a * s[i].a * 4.0 + dot(d, d); }
  textureStore(dstA, id.xy, a * 0.25);
  textureStore(dstB, id.xy, vec4f(mean.rgb, sqrt(v * 0.25) * 0.5));
}
