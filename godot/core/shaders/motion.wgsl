// Per-pixel motion for TAA and motion blur, in uv units, current minus previous, without jitter.
// Godot writes velocity only for what moves by itself. Everything else gets the motion of the camera from its depth.
#include <frame>
#include <common>
@group(1) @binding(0) var velTex : texture_2d<f32>;                                  // previous uv minus current uv, 0 where nothing wrote
@group(1) @binding(1) var linTex : texture_2d<f32>;
@group(1) @binding(2) var dst    : texture_storage_2d<rgba16float, write>;           // xy motion, z = 1 where an object moved by itself

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= vec2u(frame.res.xy))) { return; }
  let p = vec2i(id.xy);
  let v = textureLoad(velTex, p, 0).xy;
  let uv = (vec2f(id.xy) + 0.5) * frame.res.zw;
  var m : vec2f; var own = 0.0;
  if (any(v != vec2f(0.0)) && all(abs(v) < vec2f(0.9))) {
    // both projections carried their own jitter, take the difference out again
    m = -v - vec2f(frame.jitter.x - frame.jitter.z, frame.jitter.w - frame.jitter.y) * 0.5; own = 1.0;
  } else {
    let lin = textureLoad(linTex, p, 0).r;
    let P = (frame.invView * vec4f(viewPosFromLinear(uv, lin), 1.0)).xyz;
    let now = frame.viewProjNJ * vec4f(P, 1.0);
    m = ndcToUv(now.xy / now.w) - projectPrev(P).xy;
  }
  textureStore(dst, p, vec4f(m, own, 0.0));
}
