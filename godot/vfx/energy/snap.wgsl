// Freezes a character's silhouette out of last frame's G-buffer into one slot of an atlas (4 x 2 slots of 256 x 256).
#include <frame>
struct Ghost { o : vec4f, u : vec4f, v : vec4f, rect : vec4f, more : vec4f };   // more.x = lifetime   // o.w depth, u.w pal, v.w birth, rect = screen uv min, max
@group(1) @binding(0) var<storage, read> G : array<Ghost>;
@group(1) @binding(1) var normalTex : texture_2d<f32>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
@group(1) @binding(3) var atlas : texture_storage_2d<rgba8unorm, write>;
@group(1) @binding(4) var<storage, read> jobs : array<u32>;

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let slot = jobs[id.z];
  let g = G[slot];
  let st = (vec2f(id.xy) + 0.5) / 256.0;
  let uv = mix(g.rect.xy, g.rect.zw, st);
  var m = 0.0;
  var nr = vec3f(0.5);
  if (all(uv >= vec2f(0.0)) && all(uv < vec2f(1.0))) {
    let p = vec2i(uv * frame.res.xy);
    let n = textureLoad(normalTex, p, 0);
    if (n.a > 0.5 && abs(textureLoad(linTex, p, 0).r - g.o.w) < 0.9) { m = 1.0; nr = vec3f(n.xy * 0.5 + 0.5, n.z); }
  }
  textureStore(atlas, vec2i(vec2u(slot % 4u, slot / 4u) * 256u + id.xy), vec4f(nr, m));
}
