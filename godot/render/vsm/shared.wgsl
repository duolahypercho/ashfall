// Types and constants shared by every virtual shadow map shader. No bindings here.
//
// Six directional clipmap levels, 8 m to 256 m wide, each 4096^2 virtual texels cut into 32x32 pages of 128^2.
// Pages are addressed by their ABSOLUTE light-space page coordinate and stored toroidally, so a camera move only
// touches the pages that enter the window; everything else stays where it is, already rendered.
const VSM_LEVELS : u32 = 6u;
const VSM_SLOTS : u32 = 6144u;          // 6 * 32 * 32
const VSM_PAGE : f32 = 128.0;           // texels per page side
const VSM_PAGE0 : f32 = 0.25;           // metres per page on level 0
const VSM_TEXEL0 : f32 = 0.001953125;   // metres per texel on level 0
const VSM_STATIC : u32 = 2048u;         // physical pages in the static atlas (64 x 32)
const VSM_DYNAMIC : u32 = 768u;         // physical pages in the dynamic atlas (32 x 24)
const VSM_MAXR : u32 = 2048u;           // most static pages one frame can redraw

// sample table entry
const E_PHYS : u32 = 0xfffu;
const E_VALID : u32 = 0x1000u;          // static page has content
const E_RENDERED : u32 = 0x2000u;       // redrawn this frame
const E_DYN : u32 = 0x4000u;            // a dynamic page exists
const E_DYNMISS : u32 = 0x8000u;        // dynamic casters here but no page: use the coarser level
const E_DYNSHIFT : u32 = 16u;
const E_REQ : u32 = 0x4000000u;

struct VsmU {
  right  : vec4f,               // xyz light basis x, w depth origin (z of depth 0)
  up     : vec4f,               // xyz light basis y, w depth range (m)
  sun    : vec4f,               // xyz toward sun, w world size of one pixel at 1 m
  cam    : vec4f,               // xy camera in light space, z enabled, w level-of-detail scale
  camPos : vec4f,               // xyz camera, w penumbra scale
  dbg    : vec4f,
  info   : vec4u,               // x frame, y redraw budget, z dirty sphere count, w 1 = drop every page
  origin : array<vec4i, 6>,     // xy first page of each level's window
  dirty  : array<vec4f, 64>,    // xy light space centre, z radius: cached pages to redraw
};

struct PageRec { level : u32, x : i32, y : i32, phys : u32, hmin : f32, hmax : f32, pad0 : f32, pad1 : f32 };

fn vsmPageSize(level : u32) -> f32 { return VSM_PAGE0 * f32(1u << level); }
fn vsmTexel(level : u32) -> f32 { return VSM_TEXEL0 * f32(1u << level); }
fn vsmSlot(level : u32, p : vec2i) -> u32 { return level * 1024u + u32(p.y & 31) * 32u + u32(p.x & 31); }
fn vsmInWindow(origin : vec2i, p : vec2i) -> bool { let r = p - origin; return all(r >= vec2i(0)) && all(r < vec2i(32)); }
// Continuous level: fine enough for the pixel footprint, and coarse enough that the window still reaches the point.
fn vsmLevelF(dist : f32, lxy : vec2f, camL : vec2f, pixelSize : f32, lod : f32) -> f32 {
  let foot = log2(max(dist * pixelSize * lod / VSM_TEXEL0, 1.0));
  let d = abs(lxy - camL);
  let reach = log2(max(max(d.x, d.y) / 3.5, 1.0));
  return min(max(foot, ceil(reach)), 5.0);
}
