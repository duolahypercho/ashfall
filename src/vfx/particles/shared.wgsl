// Particle layouts shared by the simulation and the draw shaders.
const SMOKE_CAP : u32 = 2048u;
const SMOKE_RING : u32 = 1536u;     // live limit: bounds overdraw when the screen fills with smoke
const SPARK_CAP : u32 = 65536u;
const SPARK_RING : u32 = 57344u;      // slots filled by CPU emitters; the rest belong to impact splinters
const AMBIENT_CAP : u32 = 5200u;

struct Smoke {
  pos : vec3f, age : f32,
  vel : vec3f, life : f32,
  size0 : f32, size1 : f32, rot : f32, spin : f32,
  color : vec3f, density : f32,
  glow : vec3f, heat : f32,
  variant : u32, drag : f32, buoy : f32, seed : f32,     // variant: low 2 bits flipbook, bit 2 mirrored
};
struct Spark {
  pos : vec3f, age : f32,
  vel : vec3f, life : f32,
  size : f32, kind : u32, color : u32, seed : u32,      // kind: low byte type, byte 1 bounce count or attractor id
};
struct Ambient { pos : vec3f, seed : f32, vel : vec3f, glow : f32 };

const T_SPARK : u32 = 0u;
const T_FLAKE : u32 = 1u;
const T_EMBER : u32 = 2u;
const T_MOTE  : u32 = 3u;
