// Physical page management: validate and age the cache, allocate (free list, then least recently used), pick what to redraw.
#include <frame>
#include <common>
#include <vsm_shared>

struct Work { cnt : array<atomic<u32>, 16>, req : array<atomic<u32>, 6144>, dyn : array<atomic<u32>, 6144>, lists : array<u32, 10240>, bounds : array<i32, 768> };
struct Page { x : i32, y : i32, level : i32, used : u32, flags : u32, p0 : u32, p1 : u32, p2 : u32 };
const DIRTY : u32 = 1u;
const CONTENT : u32 = 2u;
// counters: 0..4 eviction bucket sizes, 5 allocations, 6 redraws, 7 dynamic pages, 8 resident, 9 requested, 10 pending, 11 failed,
// 12 dynamic pages asked for by the world alone, 13..15 pairs listed, dropped, dropped from static draws

@group(1) @binding(0) var<uniform> U : VsmU;
@group(1) @binding(1) var<storage, read_write> work : Work;
@group(1) @binding(2) var<storage, read_write> pages : array<Page>;
@group(1) @binding(3) var<storage, read_write> slots : array<vec4u>;   // x physical+1, y redraw record+1, z dynamic page+1
@group(1) @binding(4) var<storage, read_write> pageList : array<PageRec>;
@group(1) @binding(5) var<storage, read_write> table : array<u32>;
@group(1) @binding(6) var<storage, read_write> slotDirty : array<u32>;      // casters that left or settled there (cull.wgsl)
@group(2) @binding(0) var<storage, read_write> args : array<u32>;

override LEVEL : u32 = 0u;

fn slotPage(s : u32) -> vec2i {                    // the absolute page a toroidal slot stands for in this window
  let level = s / 1024u; let o = U.origin[level].xy;
  let c = vec2i(i32(s % 32u), i32((s / 32u) % 32u));
  return o + ((c - o) & vec2i(31));
}

// every physical page: drop it if it left the window, flag it if something changed under it, sort it by age
@compute @workgroup_size(64) fn age(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= VSM_STATIC) { return; }
  var pg = pages[i];
  var bucket = 0u;
  if (pg.level >= 0) {
    let level = u32(pg.level); let p = vec2i(pg.x, pg.y); let s = vsmSlot(level, p);
    if (U.info.w == 1u || !vsmInWindow(U.origin[level].xy, p) || slots[s].x != i + 1u) {
      if (slots[s].x == i + 1u) { slots[s].x = 0u; }
      pg.level = -1; pg.flags = 0u;
    } else {
      let ps = vsmPageSize(level);
      let lo = vec2f(p) * ps; let hi = lo + ps;
      for (var k = 0u; k < U.info.z; k++) {
        let d = U.dirty[k];
        if (distance(clamp(d.xy, lo, hi), d.xy) <= d.z) { pg.flags |= DIRTY; break; }
      }
      if (slotDirty[s] != 0u) { pg.flags |= DIRTY; }
      atomicAdd(&work.cnt[8], 1u);
      if (atomicLoad(&work.req[s]) != 0u) { pg.used = U.info.x; bucket = 5u; }
      else {
        let a = U.info.x - pg.used;
        bucket = select(select(select(4u, 3u, a > 4u), 2u, a > 30u), 1u, a > 180u);
      }
    }
  }
  pages[i] = pg;
  if (bucket < 5u) { let n = atomicAdd(&work.cnt[bucket], 1u); work.lists[bucket * VSM_STATIC + n] = i; }
}

// one level per dispatch, coarse first, so a shortage always costs the finest detail
@compute @workgroup_size(64) fn alloc(@builtin(global_invocation_id) id : vec3u) {
  let s = LEVEL * 1024u + id.x;
  if (atomicLoad(&work.req[s]) == 0u || slots[s].x != 0u) { return; }
  var n = atomicAdd(&work.cnt[5], 1u);
  var found = false; var i = 0u;
  for (var b = 0u; b < 5u; b++) {
    let c = atomicLoad(&work.cnt[b]);
    if (n < c) { i = work.lists[b * VSM_STATIC + n]; found = true; break; }
    n -= c;
  }
  if (!found) { atomicAdd(&work.cnt[11], 1u); return; }
  let old = pages[i];
  if (old.level >= 0) { let os = vsmSlot(u32(old.level), vec2i(old.x, old.y)); slots[os].x = 0u; }
  else { atomicAdd(&work.cnt[8], 1u); }
  let p = slotPage(s);
  pages[i] = Page(p.x, p.y, i32(LEVEL), U.info.x, DIRTY, 0u, 0u, 0u);
  slots[s].x = i + 1u;
}

// requested pages that are stale go on the redraw list (up to the budget); pages with moving things get a dynamic page
@compute @workgroup_size(64) fn build(@builtin(global_invocation_id) id : vec3u) {
  let s = LEVEL * 1024u + id.x;
  var e = slots[s];
  e.y = 0u; e.z = 0u;
  if (atomicLoad(&work.req[s]) != 0u && e.x != 0u) {
    atomicAdd(&work.cnt[9], 1u);
    let i = e.x - 1u;
    let p = vec2i(pages[i].x, pages[i].y);
    if ((pages[i].flags & DIRTY) != 0u) {
      // the budget only applies to refreshing pages that already have something to show
      let n = atomicAdd(&work.cnt[6], 1u);
      let have = (pages[i].flags & CONTENT) != 0u;
      if (n < VSM_MAXR && (n < U.info.y || (!have && n < U.info.y * 3u))) {
        pageList[n] = PageRec(LEVEL, p.x, p.y, i, -2.0, 3.0, 0.0, 0.0);
        e.y = n + 1u;
        pages[i].flags = CONTENT;
      } else { atomicAdd(&work.cnt[10], 1u); if (n < VSM_MAXR) { pageList[n] = PageRec(6u, 0, 0, 0u, 0.0, 0.0, 0.0, 0.0); } }
    }
    // rank 2 (fighters, weapons) always gets a page, the world may not take the last 256
    let rank = atomicLoad(&work.dyn[s]);
    var may = rank == 2u;
    if (rank == 1u) { may = atomicAdd(&work.cnt[12], 1u) < VSM_DYNAMIC - 256u; }
    if (may) {
      let d = atomicAdd(&work.cnt[7], 1u);
      if (d < VSM_DYNAMIC) { pageList[VSM_MAXR + d] = PageRec(LEVEL, p.x, p.y, d, 0.0, 0.0, 0.0, 0.0); e.z = d + 1u; }
    }
  }
  slots[s] = e;
}

@compute @workgroup_size(64) fn publish(@builtin(global_invocation_id) id : vec3u) {
  let s = id.x; if (s >= VSM_SLOTS) { return; }
  let e = slots[s];
  var v = 0u;
  if (e.x != 0u) {
    let i = e.x - 1u;
    if ((pages[i].flags & CONTENT) != 0u) {
      v = i | E_VALID;
      if (e.y != 0u) { v |= E_RENDERED; }
      if (e.z != 0u) { v |= E_DYN | ((e.z - 1u) << E_DYNSHIFT); }
      else if (atomicLoad(&work.dyn[s]) != 0u) { v |= E_DYNMISS; }
      if (atomicLoad(&work.req[s]) != 0u) { v |= E_REQ; }
    }
  }
  table[s] = v;
}

@compute @workgroup_size(1) fn finalize() {
  let n = min(atomicLoad(&work.cnt[6]), VSM_MAXR);
  args[1] = n;                          // page reset quads
  args[5] = n;                          // terrain patches
  args[12] = (n + 63u) / 64u;           // terrain height bounds dispatch
}
