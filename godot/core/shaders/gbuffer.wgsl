// Turns Godot's depth and normal-roughness prepass into the screen textures that every raw pass reads.
#include <frame>
#include <common>
@group(1) @binding(0) var depthTex  : texture_2d<f32>;
@group(1) @binding(1) var nrTex     : texture_2d<f32>;                               // view-space normal, roughness + "dynamic" bit
@group(1) @binding(2) var linOut    : texture_storage_2d<r32float, write>;           // distance along the view axis in m, far plane on the sky
@group(1) @binding(3) var normalOut : texture_storage_2d<rgba16float, write>;        // octahedral world normal, roughness, 1 = character

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= vec2u(frame.res.xy))) { return; }
  let p = vec2i(id.xy);
  let d = textureLoad(depthTex, p, 0).r;
  textureStore(linOut, p, vec4f(linearDepth(d)));
  if (d <= 0.0) { textureStore(normalOut, p, vec4f(octEncode(frame.invView[2].xyz), 1.0, 0.0)); return; }
  let g = textureLoad(nrTex, p, 0);
  let n = normalize((frame.invView * vec4f(g.xyz * 2.0 - 1.0, 0.0)).xyz);
  // Godot stores roughness in the lower half of the channel for static objects and mirrored in the upper half for
  // GI_MODE_DYNAMIC ones. That bit marks the characters and what they carry.
  let hero = g.a > 0.5;
  let rough = sat(select(g.a, 1.0 - g.a, hero) * 255.0 / 127.0);
  textureStore(normalOut, p, vec4f(octEncode(n), max(rough, 0.03), select(0.0, 1.0, hero)));
}

// Only the distance, after raw passes drew more opaque things into the depth buffer.
@compute @workgroup_size(8, 8) fn linear(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= vec2u(frame.res.xy))) { return; }
  textureStore(linOut, vec2i(id.xy), vec4f(linearDepth(textureLoad(depthTex, vec2i(id.xy), 0).r)));
}
