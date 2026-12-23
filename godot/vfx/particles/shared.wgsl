// Particle layouts shared by the simulation and the draw shaders. Include after <frame> and <common>.
const SMOKE_CAP : u32 = 2048u;
const SMOKE_RING : u32 = 1536u;     // live limit: bounds overdraw when the screen fills with smoke
const SPARK_CAP : u32 = 32768u;
const SPARK_RING : u32 = 24576u;    // slots filled by CPU emitters; the rest belong to impact splinters
const PROP_CAP : u32 = 1024u;
const AMBIENT_CAP : u32 = 2000u;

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
// solid little things: feathers, leaves, petals, ice, coins, stone, brass
struct Prop {
  pos : vec3f, age : f32,
  vel : vec3f, life : f32,
  q : vec4f,
  axis : vec3f, spin : f32,
  color : vec3f, size : f32,
  center : vec2f, swirl : f32, kind : u32,
  prevP : vec4f,          // where it was a frame ago, for the motion vectors
  prevQ : vec4f,
};
// irradiance on one smoke card vertex from the six flipbook directions
struct Lit { e0 : vec4f, e1 : vec4f, e2 : vec4f, e3 : vec4f, e4 : vec4f, e5 : vec4f, rim : vec4f };

const T_SPARK : u32 = 0u;
const T_FLAKE : u32 = 1u;
const T_EMBER : u32 = 2u;
const T_MOTE  : u32 = 3u;
const T_ARC   : u32 = 4u;      // a short branching arc: stands, re-rolls its path, dies
const T_COAL  : u32 = 5u;      // a heavy ember: falls, bounces, lies glowing
const T_SNOW  : u32 = 6u;      // powder: hangs, then sinks on the wind
const T_STREAK : u32 = 7u;     // a thin curling thread of air

const P_FEATHER : u32 = 0u;
const P_LEAF : u32 = 1u;
const P_PETAL : u32 = 2u;
const P_ICE : u32 = 3u;
const P_COIN : u32 = 4u;
const P_CHIP : u32 = 5u;
const P_CASING : u32 = 6u;
const P_NEEDLE : u32 = 7u;
const P_HAIR : u32 = 8u;
const P_CONFETTI : u32 = 9u;
const P_TOKEN : u32 = 10u;
// thin things that flutter, are cut from a card and are lit from both sides
fn isSoft(k : u32) -> bool { return k <= P_PETAL || k == P_HAIR || k == P_CONFETTI; }

struct Card { world : vec3f, R : vec3f, U : vec3f, V : vec3f, q : vec2f, size : f32, t : f32 };
// one of the 3 x 3 grid points of a smoke billboard (used by the lighting compute and the vertex shader)
// cold smoke (dust) may have a ceiling: its height above the ground is kept in glow.x, which only fire uses otherwise
fn ceilingOf(s : Smoke) -> f32 { return select(0.0, s.glow.x, s.heat == 0.0); }
fn smokeCard(s : Smoke, vi : u32) -> Card {
  var c : Card;
  // pulled-in corners: an octagon, a quarter less overdraw than the quad
  var q = vec2f(f32(vi % 3u), f32(vi / 3u)) - 1.0;
  if (q.x != 0.0 && q.y != 0.0) { q *= 0.76; }
  let t = sat(s.age / s.life);
  let size = mix(s.size0, s.size1, 1.0 - exp(-s.age * 10.0)) + s.size1 * select(0.62, 0.30, s.heat > 0.4) * t;    // dust keeps spreading, fireballs hold together
  let V = normalize(frame.camPos.xyz - s.pos);
  let r0 = normalize(cross(vec3f(0.0, 1.0, 0.0), V));
  let u0 = cross(V, r0);
  let co = cos(s.rot); let sn = sin(s.rot);
  var R = r0 * co + u0 * sn;
  let U = u0 * co - r0 * sn;
  if ((s.variant & 4u) != 0u) { R = -R; }
  // per particle aspect so the same flipbook never reads as the same sprite twice
  let squash = 0.68 + 0.74 * fract(s.seed * 13.7);
  var w = size * squash; var h = size / squash;
  let top = ceilingOf(s);
  if (top > 0.0) { let fit = min(h, max(top * 0.72, 0.12)); w = min(w * 0.95 + (h - fit) * 0.25, fit * 1.9); h = fit; }     // held down, it spreads sideways
  c.world = s.pos + R * (q.x * w) + U * (q.y * h);
  c.R = R; c.U = U; c.V = V; c.q = q; c.size = size; c.t = t;
  return c;
}
