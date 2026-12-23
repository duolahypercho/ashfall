// A hero's bounding box can reach over a hundred pages. Cut the index stream
// into short runs and send a run only to pages touched by its posed bounds.
// Both passes operate entirely on the GPU. One draw per skinned mesh.
#include <frame>
#include <common>
#include <vsm_shared>

override SKIN_AT : u32 = 10256u;
override RUN : u32 = 96u;
override COPIES : u32 = 24u;
struct Skin { verts : u32, bone : u32, slot : u32, indices : u32 };
@group(1) @binding(0) var<storage, read> args : array<u32>;
@group(1) @binding(1) var<storage, read_write> draws : array<atomic<u32>>;
@group(1) @binding(2) var<storage, read> visible : array<vec2u>;
@group(1) @binding(3) var<storage, read> pages : array<PageRec>;
@group(2) @binding(0) var<uniform> C : Skin;
@group(2) @binding(1) var<storage, read> posed : array<vec4f>;
@group(2) @binding(2) var<storage, read> indices : array<u32>;
@group(2) @binding(3) var<storage, read_write> pairs : array<vec2u>;

fn capacity(n : u32) -> u32 { return ((n + RUN - 1u) / RUN) * COPIES; }

@compute @workgroup_size(64) fn bin(@builtin(global_invocation_id) id : vec3u) {
  let first = id.x * RUN;
  let at = SKIN_AT + C.slot * 5u;
  let count = args[at + 1u];
  if (first >= C.indices || count == 0u) { return; }
  let end = min(C.indices, first + RUN);
  var lo = vec2f(1e20);
  var hi = vec2f(-1e20);
  for (var i = first; i < end; i += 3u) {
    let a = posed[indices[i]].xy;
    let b = posed[indices[i + 1u]].xy;
    let c = posed[indices[i + 2u]].xy;
    lo = min(lo, min(a, min(b, c)));
    hi = max(hi, max(a, max(b, c)));
  }
  let start = args[at + 4u];
  for (var i = 0u; i < count; i++) {
    let page = visible[start + i].y;
    let rec = pages[page];
    let size = vsmPageSize(rec.level);
    let origin = vec2f(f32(rec.x), f32(rec.y)) * size;
    if (any(hi < origin) || any(lo > origin + size)) { continue; }
    let n = atomicAdd(&draws[C.slot * 4u + 1u], 1u);
    if (n < capacity(C.indices)) { pairs[n] = vec2u(first, page); }
  }
}

// If the compact list filled, submit the complete original mesh on every
// requested page. The high bit of the first instance selects this path.
@compute @workgroup_size(64) fn finish(@builtin(global_invocation_id) id : vec3u) {
  let src = SKIN_AT + id.x * 5u;
  let dst = id.x * 4u;
  if (atomicLoad(&draws[dst + 1u]) > capacity(args[src])) {
    atomicStore(&draws[dst], args[src]);
    atomicStore(&draws[dst + 1u], args[src + 1u]);
    atomicStore(&draws[dst + 3u], args[src + 4u] | 0x1000000u);
  } else {
    atomicStore(&draws[dst], RUN);
  }
}
