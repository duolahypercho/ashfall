// Casters against pages, all instances of all casters in one table.
//   classify  is it moving or at rest? Dirties the cached pages it left or joins, asks for dynamic pages where it moves.
//   count     how many (instance, page) pairs each draw needs: static draws only for pages being redrawn.
//   prefix    hands out the places: fighters and weapons first, then large world pieces, then small ones.
//   emit      writes the pairs.
#include <frame>
#include <common>
#include <vsm_shared>

struct Work { cnt : array<atomic<u32>, 16>, req : array<atomic<u32>, 6144>, dyn : array<atomic<u32>, 6144>, lists : array<u32, 10240>, bounds : array<atomic<i32>, 768> };
struct Caster { count : u32, mesh : u32, flags : u32, gen : u32, first : u32, aux : u32, p0 : u32, p1 : u32 };
struct Mesh { centre : vec3f, radius : f32, half : vec3f, cell1 : f32, md : u32, lods : u32, group : u32, cell2 : f32 };
// at: while at rest, the row the cached pages were drawn with; while moving, last frame's row
struct Row { a : vec4f, b : vec4f, c : vec4f };
struct State { at : Row, still : u32, flags : u32, gen : u32, pad : u32 };
struct Params { high : u32, draws : u32, places : u32, pad : u32 };

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> work : Work;
@group(1) @binding(2) var<storage, read_write> slots : array<vec4u>;
@group(1) @binding(3) var<storage, read_write> args : array<atomic<u32>>;
@group(1) @binding(4) var<storage, read_write> visible : array<vec2u>;
@group(1) @binding(5) var<storage, read> rows : array<vec4f>;
@group(1) @binding(6) var<storage, read> owner : array<u32>;
@group(1) @binding(7) var<storage, read> casters : array<Caster>;
@group(1) @binding(8) var<storage, read> meshes : array<Mesh>;
@group(1) @binding(9) var<storage, read_write> state : array<State>;
@group(1) @binding(10) var<storage, read_write> slotDirty : array<atomic<u32>>;
@group(1) @binding(11) var<storage, read_write> cursor : array<atomic<u32>>;
@group(1) @binding(12) var<uniform> P : Params;
@group(1) @binding(13) var<storage, read> mdGroup : array<u32>;

const NONE : u32 = 0xffffffffu;
const PRIORITY : u32 = 2u;
const SKINNED : u32 = 4u;
const STARTS_STILL : u32 = 8u;
const RESTS : u32 = 1u;              // state.flags: in the cached pages
const MOVES : u32 = 2u;              // in the dynamic pages
const ALIVE : u32 = 4u;
const SETTLE : u32 = 10u;            // still this long: goes into the cache
const OVERLAP : u32 = 8u;            // and stays dynamic this much longer, until its cached pages are surely drawn
const BIAS : i32 = 1048576;
const MD_ARGS : u32 = 2048u;
const SKIN_DRAWS : u32 = 64u;

struct Box { ok : bool, mn : vec2f, mx : vec2f, size : f32, scale : f32 };

fn lightBox(row : Row, m : Mesh) -> Box {
  let cx = vec3f(row.a.x, row.b.x, row.c.x); let cy = vec3f(row.a.y, row.b.y, row.c.y); let cz = vec3f(row.a.z, row.b.z, row.c.z);
  let scale = sqrt(max(max(dot(cx, cx), dot(cy, cy)), dot(cz, cz)));
  let c = vec4f(m.centre, 1.0);
  let w = vec3f(dot(row.a, c), dot(row.b, c), dot(row.c, c));
  let R = U.right.xyz; let Up = U.up.xyz;
  let h = vec2f(abs(dot(R, cx)) * m.half.x + abs(dot(R, cy)) * m.half.y + abs(dot(R, cz)) * m.half.z,
                abs(dot(Up, cx)) * m.half.x + abs(dot(Up, cy)) * m.half.y + abs(dot(Up, cz)) * m.half.z);
  let mid = vec2f(dot(R, w), dot(Up, w));
  return Box(scale > 1e-4, mid - h, mid + h, max(h.x, h.y), scale);
}
fn skinBox(slot : u32) -> Box {
  let k = slot * 4u;
  let a = vec4i(atomicLoad(&work.bounds[k]), atomicLoad(&work.bounds[k + 1u]), atomicLoad(&work.bounds[k + 2u]), atomicLoad(&work.bounds[k + 3u]));
  let mn = vec2f(vec2i(BIAS) - a.xy) * 0.001; let mx = vec2f(a.zw - vec2i(BIAS)) * 0.001;
  return Box(a.z != 0, mn, mx, max(mx.x - mn.x, mx.y - mn.y) * 0.5, 1.0);
}
fn rowsOf(i : u32) -> Row { return Row(rows[i * 3u], rows[i * 3u + 1u], rows[i * 3u + 2u]); }
fn apart(a : vec4f, b : vec4f) -> f32 { let d = abs(a - b); return max(max(d.x, d.y), max(d.z, d.w)); }

// The pages a box touches on one level, clipped to the window: xy first, zw last.
fn span(b : Box, level : u32) -> vec4i {
  let ps = vsmPageSize(level);
  let o = U.origin[level].xy;
  return vec4i(max(vec2i(floor(b.mn / ps)), o), min(vec2i(floor(b.mx / ps)), o + vec2i(31)));
}
// a shadow narrower than about a texel leaves nothing
fn tooSmall(b : Box, level : u32) -> bool { return b.size < vsmTexel(level) * 0.6; }

fn dirtyPages(b : Box) {
  if (!b.ok) { return; }
  for (var level = 0u; level < VSM_LEVELS; level++) {
    if (tooSmall(b, level)) { break; }
    let s = span(b, level);
    for (var y = s.y; y <= s.w; y++) { for (var x = s.x; x <= s.z; x++) { atomicStore(&slotDirty[vsmSlot(level, vec2i(x, y))], 1u); } }
  }
}
fn askDynamic(b : Box, rank : u32) {
  for (var level = 0u; level < VSM_LEVELS; level++) {
    if (tooSmall(b, level)) { break; }
    let s = span(b, level);
    for (var y = s.y; y <= s.w; y++) {
      for (var x = s.x; x <= s.z; x++) {
        let k = vsmSlot(level, vec2i(x, y));
        if (atomicLoad(&work.dyn[k]) < rank) { atomicMax(&work.dyn[k], rank); }
      }
    }
  }
}

@compute @workgroup_size(64) fn classify(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= P.high) { return; }
  let o = owner[i];
  if (o == NONE) { state[i].flags = 0u; return; }
  let c = casters[o];
  let alive = i - c.first < c.count;
  if ((c.flags & SKINNED) != 0u) {
    var f = 0u;
    if (alive) { let b = skinBox(c.aux); if (b.ok) { f = MOVES | ALIVE; askDynamic(b, 2u); } }
    state[i].flags = f;
    return;
  }
  let m = meshes[c.mesh];
  let priority = (c.flags & PRIORITY) != 0u;
  var st = state[i];
  var cur = rowsOf(i);
  if (!alive) { cur = Row(vec4f(0.0), vec4f(0.0), vec4f(0.0)); }
  var rests = (st.flags & RESTS) != 0u;
  if (st.gen != c.gen || st.pad != o + 1u) {                  // a new tenant of this slot
    rests = !priority && alive && (c.flags & STARTS_STILL) != 0u;
    st.at = cur; st.still = select(0u, 1000u, rests); st.gen = c.gen; st.pad = o + 1u;
    if (rests) { dirtyPages(lightBox(cur, m)); }
  } else {
    let diff = max(apart(cur.a, st.at.a), max(apart(cur.b, st.at.b), apart(cur.c, st.at.c)));
    if (diff > 0.002) {
      if (rests) { dirtyPages(lightBox(st.at, m)); rests = false; }
      st.still = 0u; st.at = cur;
    } else {
      st.still = min(st.still + 1u, 1000u);
      if (!rests && !priority && alive && st.still == SETTLE) { rests = true; st.at = cur; dirtyPages(lightBox(cur, m)); }
    }
  }
  var f = 0u;
  if (alive) {
    let b = lightBox(cur, m);
    if (b.ok) {
      f = ALIVE;
      if (rests) { f |= RESTS; }
      if (!rests || st.still < SETTLE + OVERLAP) { f |= MOVES; askDynamic(b, select(1u, 2u, priority)); }
    }
  }
  st.flags = f;
  state[i] = st;
}

// the coarsest version of the mesh whose error stays within a few texels of this level
fn lodFor(m : Mesh, scale : f32, level : u32) -> u32 {
  let allow = vsmTexel(level) * 2.5 / (0.5 * scale);
  if (m.lods > 2u && m.cell2 <= allow) { return 2u; }
  if (m.lods > 1u && m.cell1 <= allow) { return 1u; }
  return 0u;
}
fn argAt(draw : u32) -> u32 { return 16u + draw * 5u; }            // draws: (mesh, lod) x {static, dynamic}, then skinned

var<private> writing : bool;
fn pair(draw : u32, word : u32, page : u32) {
  if (!writing) { atomicAdd(&args[argAt(draw) + 1u], 1u); return; }
  let n = atomicAdd(&cursor[draw], 1u);
  if (n >= atomicLoad(&args[argAt(draw) + 1u])) { return; }
  let first = atomicLoad(&args[argAt(draw) + 4u]);
  visible[first + n] = vec2u(word, page);
}

fn visit(i : u32) {
  let f = state[i].flags;
  if ((f & ALIVE) == 0u) { return; }
  let o = owner[i];
  let c = casters[o];
  let skinned = (c.flags & SKINNED) != 0u;
  let still = (f & RESTS) != 0u && atomicLoad(&work.cnt[6]) != 0u;
  let moving = (f & MOVES) != 0u;
  if (!still && !moving) { return; }
  var b : Box;
  var m : Mesh;
  if (skinned) { b = skinBox(c.aux); } else { m = meshes[c.mesh]; b = lightBox(rowsOf(i), m); }
  for (var level = 0u; level < VSM_LEVELS; level++) {
    if (tooSmall(b, level)) { break; }
    var draw = MD_ARGS + c.aux;                                // skinned: its own draw, dynamic only
    var word = i;
    var lod = 0u;
    if (!skinned) {
      lod = lodFor(m, b.scale, level);
      // a coarse mesh is pushed away from the sun by its error, so it never shadows the fine one it stands for
      let cell = select(select(0.0, m.cell1, lod == 1u), m.cell2, lod == 2u);
      word |= min(u32(cell * b.scale * 500.0), 65535u) << 16u;
      draw = (m.md + lod) * 2u;
    }
    let s = span(b, level);
    for (var y = s.y; y <= s.w; y++) {
      for (var x = s.x; x <= s.z; x++) {
        let e = slots[vsmSlot(level, vec2i(x, y))];
        if (still && e.y != 0u) { pair(draw, word, e.y - 1u); }
        if (moving && e.z != 0u) { pair(select(draw + 1u, draw, skinned), word, VSM_MAXR + e.z - 1u); }
      }
    }
  }
}

@compute @workgroup_size(64) fn count(@builtin(global_invocation_id) id : vec3u) {
  writing = false;
  if (id.x < P.high) { visit(id.x); }
}
@compute @workgroup_size(64) fn emit(@builtin(global_invocation_id) id : vec3u) {
  writing = true;
  if (id.x < P.high) { visit(id.x); }
}

// One dispatch per rank over all draws: fighters and weapons (0), large world pieces (1), small ones (2). Inside a rank the
// order does not matter; a lower rank only gets what the ranks before it left. (A single serial prefix sum cost 0.17 ms.)
override RANK : u32 = 0u;

@compute @workgroup_size(64) fn prefix(@builtin(global_invocation_id) id : vec3u) {
  let k = id.x;                                              // 0..63 skinned draws, then (mesh, lod) x {static, dynamic}
  var draw = MD_ARGS + k;
  var rank = 0u;
  var still = false;
  if (k >= SKIN_DRAWS) {
    draw = k - SKIN_DRAWS;
    if (draw >= P.draws * 2u) { return; }
    rank = mdGroup[draw / 2u];
    still = (draw & 1u) == 0u;
  }
  if (rank != RANK) { return; }
  let at = argAt(draw);
  let want = atomicLoad(&args[at + 1u]);
  if (want == 0u) { return; }
  let first = atomicAdd(&work.cnt[13], want);
  let got = min(want, P.places - min(first, P.places));
  atomicStore(&args[at + 1u], got);
  atomicStore(&args[at + 4u], first);
  if (got < want) {
    atomicAdd(&work.cnt[14], want - got);
    if (still) { atomicAdd(&work.cnt[15], want - got); }
  }
}
