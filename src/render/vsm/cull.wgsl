// Caster culling: every instance against the pages it overlaps. Produces per-caster (instance, page) lists and indirect draws.
#include <frame>
#include <common>
#include <vsm_shared>

struct Work { cnt : array<atomic<u32>, 16>, req : array<atomic<u32>, 6144>, dyn : array<atomic<u32>, 6144>, lists : array<u32, 10240>, bounds : array<atomic<i32>, 768> };
// bounds: per dynamic mesh, (-min x, -min y, max x, max y) in light-space millimetres, biased positive so a cleared buffer is "empty"
const BIAS : i32 = 1048576;
struct Caster { r0 : vec4f, r1 : vec4f, r2 : vec4f, sphere : vec4f, base : u32, cap : u32, count : u32, flags : u32, radius : f32, argsAt : u32, p0 : u32, p1 : u32 };

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> work : Work;
@group(1) @binding(2) var<storage, read_write> slots : array<vec4u>;
@group(1) @binding(3) var<storage, read_write> args : array<atomic<u32>>;
@group(1) @binding(4) var<storage, read_write> visible : array<vec2u>;
@group(2) @binding(0) var<uniform> C : Caster;
@group(2) @binding(1) var<storage, read> instances : array<vec4f>;

const MARK : u32 = 0u;
const STATIC : u32 = 1u;
const DYNAMIC : u32 = 2u;
override MODE : u32 = 0u;

// Skinned fighters move every vertex and only promise a loose sphere. Their real footprint in light space, found on the GPU,
// is several times smaller: that many fewer pages to allocate and to draw the whole mesh into.
@compute @workgroup_size(64) fn reduce(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= C.count) { return; }
  let p = vec4f(instances[i].xyz, 1.0);             // bound here: the caster's vertex positions
  let w = vec3f(dot(C.r0, p), dot(C.r1, p), dot(C.r2, p));
  let q = vec2i(floor(vec2f(dot(U.right.xyz, w), dot(U.up.xyz, w)) * 1000.0));
  let k = C.p0 * 4u;
  atomicMax(&work.bounds[k], BIAS - q.x); atomicMax(&work.bounds[k + 1u], BIAS - q.y);
  atomicMax(&work.bounds[k + 2u], BIAS + q.x + 1); atomicMax(&work.bounds[k + 3u], BIAS + q.y + 1);
}

// flags: 1 instanced, 2 batch (many single-mesh casters culled by one dispatch: `instances` then holds
// per caster a sphere and (visible base, capacity, args offset))
struct Out { base : u32, cap : u32, at : u32 };
fn emit(o : Out, inst : u32, rec : u32) {
  let n = atomicAdd(&args[o.at + 1u], 1u);
  if (n < o.cap) { visible[o.base + n] = vec2u(inst, rec); }
}

@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= C.count) { return; }
  if (MODE == STATIC && atomicLoad(&work.cnt[6]) == 0u) { return; }
  var c = C.sphere.xyz; var r = C.sphere.w;
  var out = Out(C.base, C.cap, C.argsAt);
  var box = 0u;
  if ((C.flags & 2u) != 0u) {
    let s = instances[i * 2u]; let m = bitcast<vec4u>(instances[i * 2u + 1u]);
    c = s.xyz; r = s.w; out = Out(m.x, m.y, m.z); box = m.w;
  } else if ((C.flags & 1u) != 0u) {
    let r0 = instances[i * 3u]; let r1 = instances[i * 3u + 1u]; let r2 = instances[i * 3u + 2u];
    let sc = max(max(length(vec3f(r0.x, r1.x, r2.x)), length(vec3f(r0.y, r1.y, r2.y))), length(vec3f(r0.z, r1.z, r2.z)));
    c = vec3f(r0.w, r1.w, r2.w); r = C.radius * sc;
    if (sc < 1e-4) { return; }                            // dead debris is parked with zero scale
  }
  var mn = vec2f(dot(U.right.xyz, c), dot(U.up.xyz, c)) - r;
  var mx = mn + 2.0 * r;
  if (box != 0u) {
    let k = (box - 1u) * 4u;
    let a = vec4i(atomicLoad(&work.bounds[k]), atomicLoad(&work.bounds[k + 1u]), atomicLoad(&work.bounds[k + 2u]), atomicLoad(&work.bounds[k + 3u]));
    if (a.z == 0) { return; }
    mn = vec2f(vec2i(BIAS) - a.xy) * 0.001; mx = vec2f(a.zw - vec2i(BIAS)) * 0.001;
  }
  for (var level = 0u; level < VSM_LEVELS; level++) {
    if (r < vsmTexel(level) * 0.6) { break; }             // too small to leave a mark at this resolution
    let ps = vsmPageSize(level);
    let o = U.origin[level].xy;
    let lo = max(vec2i(floor(mn / ps)), o);
    let hi = min(vec2i(floor(mx / ps)), o + vec2i(31));
    for (var y = lo.y; y <= hi.y; y++) {
      for (var x = lo.x; x <= hi.x; x++) {
        let s = vsmSlot(level, vec2i(x, y));
        if (MODE == MARK) {
          if (atomicLoad(&work.dyn[s]) == 0u) { atomicStore(&work.dyn[s], 1u); }
        } else if (MODE == STATIC) {
          let k = slots[s].y; if (k != 0u) { emit(out, i, k - 1u); }
        } else {
          let k = slots[s].z; if (k != 0u) { emit(out, i, VSM_MAXR + k - 1u); }
        }
      }
    }
  }
}
