# The map takes part in the fight

The goal: when people use skills and blast things, the map itself changes; two ultimates together blow the whole place out and lead into a new one. This file is the contract between the arena (`world/arena/`), the ground (`world/dirt/`), rules (`game/`), effects (`vfx/`), light (`render/`) and sound.

## 1. Principles

- Every strong action leaves something you still see ten seconds later, and most of it for the whole match (all rounds). `match:reset` restores everything.
- Cause and effect are readable: the thing that breaks is in the line or the radius of the blow, it breaks from that side, and the pieces fly away from it.
- Never in the way: the fight lane (|x| < 13, -1.2 < z < 1.2) stays walkable and the fighters stay readable. Solid leftovers in the lane are flat or lower than 25 cm; bigger ones stand at |z| > 1.6.
- The simulation is deterministic and never reads the picture. All of this is presentation, driven by events.
- Shadows, GI and height follow: `Core.casters.invalidate`, `Core.proxies` with a new version, `tex.height`.
- No hitch: everything is built and warmed at load. Breaking one thing costs under 1 ms CPU in its frame, switching the arena under 4 ms per frame, spread over the white picture.
- Budgets at 2560x1440: arena 0.8 ms, dirt 0.6 ms, unchanged, also when everything is broken.

## 2. Breakable ruins (arena)

`Core.mod.arena.damage(pos, radius, power, dir)`: power 0..1 as in `hit`. The arena listens to the events itself (own `reactions.gd`); `damage` is there for everyone else.

| thing | whole -> damaged -> broken |
|---|---|
| lantern | flame flickers and the roof tilts -> falls into 6 to 9 pieces, the flame dies, its light and its emissive proxy go out |
| masonry blocks | shift and turn -> tumble, split in two or three |
| pillars, drums | crack lines -> break at the crack, the upper part falls over |
| monoliths | rope snaps, papers fly -> split along a slanted plane, the top slides off |
| torii | struck: lintel burns -> the lintel drops at one end -> both legs stand alone |
| spires and rocks near the lane | chips -> top gone |

What does it: heavy hits and slams (radius about 3 m, light effect), projectiles that miss or end near the edge, wall bounces, beams (everything along the line and behind the victim), supers (radius about 7 m), ultimates (what the table in DESIGN_MOVES.md section 4 says, plus radius about 14 m). Falling pieces are real rigid motion with bounces on the current ground height, come to rest and stay. Dust, sparks and sound come from the events the arena emits: `world:break { kind, pos, size, dir, power }` and `world:land { kind, pos, size, speed }`.

## 3. Ground (dirt)

On top of the craters that already exist:

- **Broken plates**: strong impacts lift slabs of the cracked crust at the rim of the crater; they tilt, stay, and can be broken again.
- **Fissures**: ENMA's and the ultimates' cracks open for real in the height field, with glowing rock at the bottom that cools over 20 to 40 s and leaves a dark scar.
- **Marks per element**, in a second field texture `tex.mark` (rgba8: r char, g frost, b glass / wet, a gold or jade dust) that the ground shader reads: lightning glass, fire char, frost that melts slowly, wind-combed soil, jade dust, coins.
- Marks fade very slowly (minutes), craters soften but never vanish during a match.

## 4. The second arena: THE HOLLOW

Reached by the double ultimate. The sunset breaks like a pane of glass; behind it is a black sky full of stars and one huge cracked moon. The floor is a floating slab of black volcanic glass and basalt with magma shining out of its cracks; around it hang the broken pieces of the old arena, half the torii, turning slowly; far below lies a glowing sea of magma.

- Light: the moon is the new sun (cool, hard, from behind and the side, other direction than the first), magma gives warm bounce from below through emissive proxies, so GI and SSGI are clearly visible. The fighters must read at least as well as in the first arena.
- Same size, same lane, same height rules, same `Terrain.base_height`, so rules, dirt and feet do not change. Digging here throws black glass and embers.
- `Core.mod.arena.set_stage(i)`, `stage` (0 or 1), signal through the events `stage:break { pos, from, to, dur }` and `stage:enter { stage }`, both emitted by the rules. The arena answers `stage:break` with the cracking sky (a screen of glass pieces that carries the old picture and falls away) and does the switch on `stage:enter`.
- Everything of both stages is built at load. Damage of each stage is kept until `match:reset`.
- Breakables here: hanging pieces, glass columns, two broken lanterns.

## 5. Looks after every kind of move

light: footprints and scuffs. medium: small dents, dust. heavy: dent, a loosened plate, nearby stones jump. projectile: mark of its element where it ends. super: a scar through the lane and broken ruins behind the victim. ultimate: the fighter's own lasting change. double ultimate: a new place.
