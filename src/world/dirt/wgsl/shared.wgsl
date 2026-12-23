// Constants and structs shared by every dirt shader.
const DCELL : f32 = 0.046875;          // 48 m / 1024 texels
const DAREA : f32 = 0.002197265625;    // DCELL squared
const DORIGIN : f32 = -24.0;

struct Sim {
  timeMs : u32, stampCount : u32, forceCount : u32, heal : f32,
  dt : f32, frameIdx : u32, gritCursor : u32, gritTotal : u32,
  clodCursor : u32, clodTotal : u32, rockCursor : u32, rockTotal : u32,
};

// kind 0 curtain, 1 cone, 2 ring, 3 segment spray, 4 lift seed, 5 air burst
struct Emit {
  p : vec4f,   // xyz origin, w radius
  d : vec4f,   // xyz direction, w speed
  q : vec4f,   // xyz segment end, w unused
  n : vec4u,   // start in this frame's spawn list, count, kind, stamp index (or 255)
  e : vec4f,   // volume fraction of the stamp's ejecta per particle, heat, damp, spread
};

fn rnd4(a : u32, b : u32) -> vec4f {
  let x = pcg(a * 1664525u + b * 22695477u + 1u); let y = pcg(x); let z = pcg(y); let w = pcg(z);
  return vec4f(vec4u(x, y, z, w) >> vec4u(8u)) / 16777216.0;
}
