// Consumer side: page table translation, contact-hardening filter, debug view. `$G` becomes the bind group index.
#include <frame>
#include <common>
#include <vsm_shared>

@group($G) @binding(0) var<uniform> vsmU : VsmU;
@group($G) @binding(1) var<storage, read> vsmTable : array<u32>;
@group($G) @binding(2) var vsmStaticTex : texture_depth_2d;
@group($G) @binding(3) var vsmDynTex : texture_depth_2d;
@group($G) @binding(4) var vsmCmp : sampler_comparison;

struct VsmHit { entry : u32, level : u32, local : vec2f };

fn vsmEntry(level : u32, p : vec2i) -> u32 {
  if (!vsmInWindow(vsmU.origin[level].xy, p)) { return 0u; }
  return vsmTable[vsmSlot(level, p)];
}

// Finest resident level at or above `first`. entry = 0 when nothing covers the point.
fn vsmFind(lxy : vec2f, first : u32) -> VsmHit {
  for (var l = first; l < VSM_LEVELS; l++) {
    let f = lxy / vsmPageSize(l);
    let p = vec2i(floor(f));
    let e = vsmEntry(l, p);
    if ((e & E_VALID) == 0u) { continue; }
    if ((e & E_DYNMISS) != 0u && l < VSM_LEVELS - 1u) { continue; }
    return VsmHit(e, l, clamp(fract(f), vec2f(0.5 / VSM_PAGE), vec2f(1.0 - 0.5 / VSM_PAGE)));   // clamped: a tap never reads the neighbouring physical page
  }
  return VsmHit(0u, 0u, vec2f(0.0));
}
fn vsmStaticXY(e : u32) -> vec2f { let i = e & E_PHYS; return vec2f(f32(i % 64u), f32(i / 64u)); }
fn vsmDynXY(e : u32) -> vec2f { let i = (e >> E_DYNSHIFT) & 0x3ffu; return vec2f(f32(i % 32u), f32(i / 32u)); }

fn vsmCompare(h : VsmHit, ref_ : f32) -> f32 {
  if (h.entry == 0u) { return 1.0; }
  var v = textureSampleCompareLevel(vsmStaticTex, vsmCmp, (vsmStaticXY(h.entry) + h.local) / vec2f(64.0, 32.0), ref_);
  if ((h.entry & E_DYN) != 0u) { v = min(v, textureSampleCompareLevel(vsmDynTex, vsmCmp, (vsmDynXY(h.entry) + h.local) / vec2f(32.0, 24.0), ref_)); }
  return v;
}
fn vsmDepth(h : VsmHit) -> f32 {
  if (h.entry == 0u) { return 1.0; }
  var d = textureLoad(vsmStaticTex, vec2i((vsmStaticXY(h.entry) + h.local) * VSM_PAGE), 0);
  if ((h.entry & E_DYN) != 0u) { d = min(d, textureLoad(vsmDynTex, vec2i((vsmDynXY(h.entry) + h.local) * VSM_PAGE), 0)); }
  return d;
}

fn vsmLight(P : vec3f) -> vec3f { return vec3f(dot(vsmU.right.xyz, P), dot(vsmU.up.xyz, P), dot(vsmU.sun.xyz, P)); }
fn vsmRef(z : f32) -> f32 { return (vsmU.right.w - z) / vsmU.up.w; }

fn vsmVogel(i : u32, n : f32, rot : f32) -> vec2f {
  let r = sqrt((f32(i) + 0.5) / n); let a = f32(i) * 2.39996323 + rot;
  return vec2f(cos(a), sin(a)) * r;
}

// Analytic capsule shadows: what you get with the shadow map switched off.
fn vsmCapsules(P : vec3f) -> f32 {
  let L = frame.sunDir.xyz; var s = 1.0;
  for (var i = 0u; i < frame.counts.y; i++) {
    let c = capsules[i]; if (c.emit > 0.0) { continue; }
    let ba = c.b - c.a; let oa = P - c.a; let baba = dot(ba, ba);
    let along = dot(oa, L); let reach = c.r + 0.35;                      // cheap reject: the sun ray misses it by metres
    if (dot(oa, oa) - along * along > 2.0 * (baba + reach * reach)) { continue; }
    let bard = dot(ba, L); let baoa = dot(ba, oa); let rdoa = dot(L, oa);
    let h = sat((baoa - bard * rdoa) / max(baba - bard * bard, 1e-5));
    let q = c.a + ba * h - P; let t = dot(q, L); if (t < c.r * 0.6) { continue; }
    let d = length(q - L * t) - c.r; s = min(s, smoothstep(-0.02 - t * 0.012, 0.02 + t * 0.012, d));
  }
  return s;
}

fn sunShadow(P : vec3f, N : vec3f, pix : vec2f, dist : f32) -> f32 {
  if (vsmU.cam.z < 0.5) { return vsmCapsules(P); }
  let bn = blueNoise(vec2u(pix), 3u);
  let lf = vsmLevelF(dist, vsmLight(P).xy, vsmU.cam.xy, vsmU.sun.w, vsmU.cam.w);
  // dithered hand-over to the next level over the last quarter of each one; TAA turns it into a blend
  let level = min(u32(floor(lf + bn.y * 0.25)), VSM_LEVELS - 1u);
  let texel = vsmTexel(level);

  let NoL = dot(N, vsmU.sun.xyz);
  let lp = vsmLight(P + N * texel * (0.8 + 1.6 * (1.0 - sat(NoL))));
  // receiver plane: how the surface's own depth changes across the filter kernel
  let nz = max(NoL, 0.25);
  var grad = -vec2f(dot(N, vsmU.right.xyz), dot(N, vsmU.up.xyz)) / nz;
  grad *= min(1.0, 3.2 / max(length(grad), 1e-4));
  let bias = texel * 0.9 + 0.0015;

  let spread = vsmU.camPos.w;                     // metres of penumbra radius per metre of blocker distance
  let search = clamp(spread * 4.0, texel * 2.0, texel * 40.0);
  let rot = bn.x * TAU;
  var sum = 0.0; var n = 0.0;
  for (var i = 0u; i < 6u; i++) {
    var o = vsmVogel(i, 6.0, rot + 1.7) * search;
    if (i == 0u) { o = vec2f(0.0); }
    let h = vsmFind(lp.xy + o, level);
    let zr = lp.z + dot(grad, o) + bias + length(o) * 0.12;
    let d = vsmDepth(h);
    if (d < vsmRef(zr)) { sum += vsmU.right.w - d * vsmU.up.w - zr; n += 1.0; }
  }
  if (n < 0.5) { return 1.0; }
  let radius = clamp(sum / n * spread, texel * 1.1, search);

  var lit = 0.0;
  for (var i = 0u; i < 10u; i++) {
    let o = vsmVogel(i, 10.0, rot) * radius;
    let h = vsmFind(lp.xy + o, level);
    lit += vsmCompare(h, vsmRef(lp.z + dot(grad, o) + bias));
  }
  return lit * 0.1;
}

// One hard tap on a coarse level: for the volumetric march and other low-frequency users.
fn vsmPoint(P : vec3f, minLevel : u32) -> f32 {
  if (vsmU.cam.z < 0.5) { return 1.0; }
  let lp = vsmLight(P);
  let d = abs(lp.xy - vsmU.cam.xy);
  let reach = u32(ceil(log2(max(max(d.x, d.y) / 3.5, 1.0))));
  let h = vsmFind(lp.xy, min(max(minLevel, reach), VSM_LEVELS - 1u));
  return vsmCompare(h, vsmRef(lp.z + 0.03));
}

fn vsmDebug(P : vec3f, dist : f32) -> vec3f {
  if (vsmU.cam.z < 0.5) { return vec3f(0.3); }
  var colors = array<vec3f, 6>(vec3f(0.95, 0.20, 0.16), vec3f(0.95, 0.62, 0.08), vec3f(0.35, 0.80, 0.18), vec3f(0.06, 0.72, 0.72), vec3f(0.18, 0.32, 0.95), vec3f(0.68, 0.20, 0.85));
  let lp = vsmLight(P);
  let want = min(u32(floor(vsmLevelF(dist, lp.xy, vsmU.cam.xy, vsmU.sun.w, vsmU.cam.w))), VSM_LEVELS - 1u);
  let h = vsmFind(lp.xy, want);
  if (h.entry == 0u) { return vec3f(0.12); }                                    // beyond the last level: lit, no pages
  let ps = vsmPageSize(h.level);
  let f = lp.xy / ps; let p = vec2i(floor(f)); let q = fract(f);
  var c = colors[h.level] * (select(0.55, 0.85, ((p.x + p.y) & 1) == 0));
  if (h.level != want) { c = mix(c, vec3f(0.5), 0.45); }                        // wanted a finer page than is resident
  if ((h.entry & E_RENDERED) != 0u) { c = mix(c, vec3f(1.1), 0.65); }           // redrawn this frame (the rest is cache)
  if ((h.entry & E_DYN) != 0u && fract((q.x + q.y) * 8.0) < 0.3) { c = mix(c, vec3f(1.0, 0.95, 0.8), 0.55); } // dynamic page
  let px = dist * vsmU.sun.w / ps;                                              // one pixel in page units
  let edge = min(min(q.x, 1.0 - q.x), min(q.y, 1.0 - q.y));
  if (edge < clamp(px * 1.2, 0.006, 0.08)) { c = vec3f(0.015); }
  return c;
}
