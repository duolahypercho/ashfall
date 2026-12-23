# ASHFALL: architecture and module contracts

A 2.5D anime fighting game. Three.js r188 `WebGPURenderer` draws the geometry and the additive effects; raw WGSL passes on the **same GPUDevice** do simulation, shadows, GI, lighting and HDR output. Hard limit: **under 10 ms GPU per frame at 2560x1440** on the target machine (Apple M5 Ultra), with quality toggles for weaker GPUs.

Start with this file, then `src/core/engine.js`, `src/core/gpu.js`, `src/core/wgsl/*.wgsl` and `src/stubs/example.js` (working copy-paste patterns for every interop path).

## 1. Art direction

Sunset duel in a volcanic caldera. Low warm sun **behind** the fighters (up and to the right), long shadows coming toward the camera, cool teal-violet shade. Cracked dry earth over loose dark soil, broken stone monoliths and torii ruins, drifting ash and dust. Characters are cel shaded with ink outlines on a physically based world (think high-end anime arena fighters).

* Fighter 0 **RAIKEN**, "Storm Fist": lean, silver-white spiky hair, navy and white gi, long cyan scarf. Electric blue energy, violet fringe, white core, lightning.
* Fighter 1 **ENMA**, "Crimson Oni": tall and broad, flame-red mane, horns, black and crimson hakama, gold trim. Crimson and gold hellfire with near-black smoke.
* Shared colors live in `src/core/palette.js`. Use them; do not invent new soil, dust or energy colors.

Effects must read as **designed shapes with timing** (anticipation, a 1 to 3 frame peak, fast falloff with drag), not as soft glowing blobs. Hot white core, saturated body, darker fringe. Hard cel-like edges mixed with fine detail.

## 2. Conventions

* Metres, seconds, Y up. The fight line is the X axis at z = 0. The default camera sits at +Z looking toward -Z. Fighters stand on y = 0, x in [-12, 12].
* `facing = +1` looks toward +X. **Limb names are logical**: poses are authored for facing +1 with side R nearest to the camera. For facing -1 the pose is mirrored, and `getPoint('handR')` still returns the hand that the animation calls R.
* All colors are linear. Scene units: mid grey 0.18, sunlit ground about 0.3, energy body 2 to 6, energy core 8 to 20, single-frame flash up to 40.
* WebGPU standard depth: 0 near, 1 far, `depth32float`. UV origin top left. Octahedral world normals. Matrices column-major.
* Time: `engine.time.dt` is slow-motion scaled, `engine.time.realDt` is not. Hitstop freezes only the two fighters (`view.timeScale = 0`); the world and the effects keep moving.
* Randomness in simulation comes from `pcg`/`hash33` seeded with the frame index and the particle index.
* Never allocate GPU objects per frame. No garbage in per-frame JS (reuse vectors and typed arrays). Create pipelines with the async helpers in `create*()`, so nothing compiles during play.

## 3. Frame

```
JS      game.update(realDt) -> fighters.update(dt) -> energy, dirt, particles, arena (dt) -> post, ui, audio (realDt)
sim     compute: skinning, dirt, particles                         engine.addPass('sim', name, fn(gpu))
shadow  virtual shadow map: page marking, allocation, raster       'shadow'
gi      probe tracing and update                                   'gi'
gbuffer three.js renders engine.scene into 4 targets + depth       then 'gbuffer' fn(pass): raw draws into the same open pass
        linDepth (r32float view distance)                          core
screen  SSGI and other screen-space compute                        'screen'
light   deferred lighting into tex.hdr                             core, src/render/lighting
backdrop sky(0), volumetric light(10), lit smoke(20)               'backdrop' fn(pass), depth read-only
fx      three.js renders engine.fxScene (additive HDR)             then 'transparent' fn(pass)
distort engine.distortScene (half res uv offsets)                  then 'distortion' fn(pass)
post    TAA, bloom, tone map, HDR/SDR output                       post.encode(gpu, outView)
```

G-buffer (write it only through `gbufferMaterial()` in `src/core/gbuffer.js`, or match it exactly in raw passes):

| target | format | content |
|---|---|---|
| gAlbedo | rgba8unorm | sqrt(albedo), material id / 255 |
| gNormal | rgba16float | octahedral world normal xy, roughness, metalness |
| gEmissive | rgba16float | emissive rgb, AO |
| gMotion | rgba16float | uv motion current minus previous, height offset (m, <= 0), aux |

`aux` on world materials (ids 0 to 4) is the parallax self-shadow: 0 = lit, 1 = fully shadowed by the surface's own relief. On hair it shifts the highlight band.

`engine.tex.*` are GPUTextures: `gAlbedo gNormal gEmissive gMotion depth linDepth hdr prevColor distortion height sky blueNoise`; `engine.views.*` are their default views. The screen-sized ones are recreated on resize, so build bind groups that use them inside `engine.onResize(fn)` (it also calls you once immediately). `engine.three.*` holds the TSL-side wrappers (`height`, `linDepth`, `distortion`, `blueNoise`).

`tex.height`: 1024x1024 `rgba16float` over the 48x48 m square centred on the origin. r = height in m, g = loose/disturbed, b = damp fresh soil, a = heat glow. The dirt module publishes it, everyone else only reads it. **Inside the field the visible ground is exactly `tex.height.r`.**

`src/core/terrain.js` holds the rest shape: `baseHeight(x, z)` in JS and `baseHeight(xz)` in the WGSL chunk `<terrain>`. The core fills `tex.height` with it at start. Use it to place props and to continue the ground outside the field. Game logic is flat (y = 0 is the floor everywhere); the fighter module moves the visible body by the ground height.

`src/core/governor.js` holds the frame under 10 ms on slower GPUs. Once per 45 displayed frames it works out what a frame costs with the GPU at full speed (`engine.perf.cost`, also in F1), using the constant work of `gi.trace` as its clock, and sets `engine.quality.autoScale` (1 down to 0.5) and `quality.tier` (3, 2, 1). The internal size is `renderScale * autoScale` of the canvas, capped at `quality.maxPixels`. Waiting for other programs does not count, and a cut that does not save time is taken back. In a browser without GPU timing it goes by the frame rate alone: down below 50 fps, up one step at a time. `quality.auto = false` or the settings menu turns it off. It runs only in the live loop, so `G.step` and `G.bench` always measure full size.

## 4. WGSL rules

* Group 0 is always bound (frame uniforms, lights, capsules, samplers, blue noise, heightfield): `#include <frame>` and `#include <common>`. Your bind groups are 1 to 3.
* Build layouts with `gpu.bgl(...)`, pipelines with `await gpu.computePipeline/renderPipeline(...)`, passes with `gpu.compute(label, fn)` / `gpu.render(label, desc, fn)`. Labels show up in the profiler, so prefix them with your module name.
* `tex.height` is in group 0. A pass that has group 0 bound cannot also write to it: simulate in your own textures, then `gpu.enc.copyTextureToTexture(...)`.
* In compute and in non-uniform control flow use `textureSampleLevel` or `textureLoad`, never `textureSample`.
* No `vec3` arrays in storage buffers. A `vec3f` followed by an `f32` packs into 16 bytes.
* A texture cannot be sampled and written in the same dispatch: ping-pong. `r32float`, `r32uint`, `r32sint` allow read_write storage.
* WGSL has no implicit conversions between i32, u32 and f32, and `mix`, `select`, `min` need matching types. `let` is immutable. Reserved words include `ref`, `target`, `filter`, `active`, `common`, `final`, `meta`, `patch`, `precise`, `shared`, `smooth`, `sample`... avoid them as names.
* Compile errors are printed with source context and are listed by `G.errors()`.
* Stay within the default limits so weaker GPUs work: at most 8 storage buffers, 16 sampled textures and 4 storage textures per stage, workgroup size at most 256, 16 KB workgroup memory.

## 5. Module contracts

Each module lives in its own folder and exports one async factory: `createX(engine, ctx)`. `ctx` fills up as modules load (`ctx.fighters, ctx.game, ctx.dirt, ctx.energy, ctx.particles, ctx.arena, ctx.post, ctx.ui, ctx.audio`), so read it lazily inside `update`/handlers, not at creation. An optional `async ready()` runs after all modules exist. Events are documented in `src/core/events.js`. Put your event subscriptions in a `reactions.js`.

Keep a change inside its module's folder where you can: everything else depends only on the contracts below.

| module | folder | GPU budget at 1440p | toggle |
|---|---|---|---|
| arena | `src/world/arena/` | 1.0 ms (G-buffer share + sky) | pom |
| dirt | `src/world/dirt/` | 1.0 ms | dirt |
| vsm + volumetric light | `src/render/vsm/` | 1.5 ms | vsm, fog |
| gi + ssgi | `src/render/gi/` | 2.0 ms | gi, ssgi |
| post + HDR | `src/render/post/` | 1.2 ms | taa, bloom, motionBlur, screenFx |
| energy VFX | `src/vfx/energy/` | 0.9 ms | energy |
| particle VFX | `src/vfx/particles/` | 1.3 ms | particles |
| fighter animation | `src/fighters/anim/` | CPU only, 0.4 ms | |
| fighter models | `src/fighters/model/`, `src/fighters/index.js` | 0.3 ms | |
| game | `src/game/` | CPU only, 0.4 ms | |
| ui | `src/ui/` | DOM only | |
| audio | `src/audio/` | CPU only | |

With its toggle off a module must cost 0 ms and leave the picture correct.

### arena: `createArena(engine) -> { update(dt) }`
Sets `engine.sun {dir, color, angular}`, `engine.skyAmbient`, `engine.exposure`. Fills every mip of `engine.tex.sky` (equirect 1024x512, 8 mips, `skyUV`/`skyDir` in chunk `<sky>`). Draws the visible sky in `backdrop` order 0. Adds ground, rocks and ruins to `engine.scene`, registers them in `engine.casters` and `engine.proxies`.

### dirt: `createDirt(engine, ctx) -> { impulse(o), groundHeight(x, z), reset(), update(dt) }`
`impulse({ type:'crater'|'trench'|'blast'|'scuff'|'lift', pos, pos2?, dir?, radius, depth?, strength, up?, duration? })`. `groundHeight` is a CPU query (async readback, a few frames old; `reset()` drops copies that are still on their way). Publishes `tex.height`. Calls `engine.casters.invalidate(center, radius)` where the ground changed.

### vsm: `createVSM(engine) -> { bgl, bindGroup, wgsl(group), stats }`
WGSL chunk: `fn sunShadow(P: vec3f, N: vec3f, pix: vec2f, dist: f32) -> f32` (1 = lit) and `fn vsmDebug(P: vec3f, dist: f32) -> vec3f`. `bindGroup` is read every frame (a getter is fine). Consumes `engine.casters` (format in `src/core/registries.js`) plus the heightfield as a built-in caster.

### gi: `createGI(engine) -> { bgl, bindGroup, wgsl(group), stats }`
WGSL chunk: `struct GI { irradiance: vec3f, ao: f32, specular: vec3f }`, `fn giSample(P, N, V, uv: vec2f, pix: vec2f, rough: f32) -> GI`, `fn giProbe(P: vec3f, N: vec3f) -> vec3f`. `irradiance` is E: outgoing diffuse = albedo * E / PI. Reads `engine.proxies`, capsules, lights, `tex.height`, `tex.sky`, `tex.prevColor`.

### post: `createPost(engine, ctx) -> { encode(gpu, outView), fx, setHDR(on), hdr, update(realDt) }`
Reads `tex.hdr`, `tex.gMotion`, `tex.linDepth`, `tex.distortion`. Writes the resolved scene-linear image into `tex.prevColor` (SSGI reads it next frame). `engine.resetHistory` is true on a camera cut or resize.
`fx`: `impactFrame({pos, dir, power, style})`, `speedLines(amount, seconds, centerWorld?)`, `radialBlur(amount, seconds, centerWorld?)`, `chroma(amount, seconds)`, `flash(rgb, amount, seconds)`, `letterbox(on)`, `desaturate(amount, seconds)`, `exposureKick(ev, seconds)`, `focus(worldPos, amount)`.

### energy: `createEnergy(engine, ctx) -> { update(dt), afterimage(f, opts), ring(opts), crack(opts), lightning(a, b, opts) }`
Owns: auras, projectiles, beams, lightning, limb trails and slash arcs, impact bursts (mesh shapes), shockwave rings and refraction, block barrier, ground crack decals, afterimages, super backdrops, and **all dynamic lights** (`engine.lights`).

### particles: `createParticles(engine, ctx) -> { update(dt), emit(kind, opts), kinds }`
Owns everything made of many small or soft things: sparks, embers, smoke, dust, explosions, ash fall, energy motes. The dirt module owns solid grains, clods and rocks and never draws dust.

### fighters: `createFighters(engine, ctx) -> { views: [FighterView, FighterView], update(dt) }`
```
view.index, view.id, view.root (Object3D: feet position, set by game), view.facing (set by game), view.timeScale (set by game)
view.play(clip, { fade, speed, loop, restart, startup, active, recovery })   // phases in seconds: the strike lands exactly at `startup`
view.setLocomotion({ vx, vy, grounded, crouch })        // vx is along the facing direction
view.lookAt(worldPos | null)
view.getPoint(name, out), view.getPrevPoint(name, out)  // names in src/fighters/skeleton.js POINTS
view.setFlash(color, amount) view.setAura(level) view.setDamage(0..1) view.setExpression('neutral'|'angry'|'shout'|'hurt'|'smirk'|'closed')
view.clips[name] -> { duration, strike, recover, loop }
view.posed -> { positions, prevPositions, normals, indices: GPUBuffers, indexCount, vertexCount }   // world space, for afterimages
```
Clip names: `idle walkF walkB run backdash crouch jump fall land airdash` / `block crouchBlock blockHit guardBreak` / `jab cross roundhouse heavy sweep uppercut axekick throw` / `airPunch airKick airSpike` / `fireball charge powerup beamCharge beamFire teleport` / `rushDash flurry finisher ultCharge ultSlam` / `hitHigh hitLow hitHeavy launch wallSplat knockdown getup` / `intro taunt win lose`.

### anim: `src/fighters/anim/index.js` exports `class Animator`
```
new Animator(skeleton, { index, style: 'raiken'|'enma' })
animator.root (Vector3), facing, timeScale, play(), setLocomotion(), lookAt(), clips
animator.groundHeight = (x, z) => y          // set by the owner, used for foot planting
animator.update(dt)                          // fills animator.world: Matrix4[skeleton.count] in world space, and animator.expression
```
`src/fighters/anim/preview.js` exports `createFighters(engine, ctx)`: a capsule figure driven by the Animator, same view interface as the stub. Load it with `?anim` in the URL.

### game: `createGame(engine, ctx) -> Game`
```
game.state = { phase:'title'|'intro'|'fight'|'ko'|'result', mode:'cpu'|'versus'|'demo'|'training', round, timer, paused,
               players:[{ name, title, hp, maxHp, recover, meter, maxMeter, combo, comboDamage, wins, state, move }], announce: null | { text, sub, t },
               clash: null | { p, flip } }          // beam clash: player 1's share of the push, and whether player 1 stands on the right
game.projectiles[], game.beams[]   live objects as documented in events.js
game.setMode(mode), game.start(), game.pause(on), game.setDifficulty(0..3), game.moves[f] (move list for the UI), game.camPreset
```

### ui: `createUI(engine, ctx)`, audio: `createAudio(engine, ctx)`
DOM inside `#ui`; Web Audio, synthesized, no asset files.

## 6. Working and testing

Start the dev server with `npm run dev -- --port 5173 --strictPort`. The headless runner uses it (about 5 s per run, real GPU, not throttled) and needs a Playwright Chromium, or `CHROMIUM=/path/to/binary`:

```
node tools/run.mjs "only=dirt" "await G.until('hit', 4); return G.snap('dirt-hit')"
node tools/run.mjs "only=dirt&size=2560x1440" "await G.step(60); return G.bench(200)"
node tools/run.mjs "only=dirt" @src/world/dirt/test.js
```

First argument: URL query. `only=` loads the real version of the listed modules and stubs for all others; without it everything is real. `&hdr=on` or `off`, `&size=WxH`. Second argument: the body of an async function (or `@file`) with `G`, `engine`, `ctx`, `log()` in scope; its return value is printed. The runner prints load failures, console output, WGSL errors and validation errors, and exits 1 if there were any. **A run with errors is a failed run**, even if the picture looks fine.

```js
await G.step(90)                 // 90 frames of 1/60 s. The stub game loops a 22 s script that emits every event (timeline in src/stubs/game.js)
await G.until('beam:start', 6)   // step until an event fires, then 6 more frames. Returns the event payload
G.governor                       // the automatic resolution, see section 3
G.cam('close')                   // side close low top wide ground face, null = scripted camera
G.view(5)                        // debug views: 1 albedo 2 normal 3 roughness/metal 4 AO 5 shadow 6 GI 7 probes 8 motion 9 shadow pages 10 heightfield 11 parallax 12 emissive, 0 off
return G.snap('mymodule-a')      // writes .snaps/mymodule-a.png. Look at it with the Read tool
return G.sheet('mymodule-b', 12, 2, { cols: 4, crop: [0.2, 0.2, 0.6, 0.6] })   // contact sheet: 12 frames, 2 apart. The way to judge motion and timing
G.fire('hit', {...})             // emit any event by hand
return G.bench(200)              // GPU/CPU ms per pass. Other programs share the GPU: use p50, repeat, trust the lowest run
```

| check | command |
|---|---|
| rules, frame data, fairness of the beam clash | `node tools/run.mjs "only=game" @src/game/test.js` |
| three minutes of CPU against CPU | `node tools/run.mjs "only=game" @src/game/soak.js` |
| dirt: volume balance, stability, reset | `node tools/run.mjs "only=dirt" @src/world/dirt/test.js` |
| particles | `node tools/run.mjs "only=particles" @src/vfx/particles/test.js` |
| sound: levels, polyphony, music | `node tools/run.mjs "only=audio" @src/audio/test.js` |

`src/ui/shot.mjs` works like the runner but captures the whole page with the HUD: `node src/ui/shot.mjs "size=1920x1080" "await G.step(90); await shot('hud')"` writes `.snaps/ui-hud.png`. The fighter meshes in `public/fighters` are baked by `node tools/bake-fighters.mjs`.

* Look at the output. Judge several moments of an effect, not one lucky frame.
* No asset files and no network. Everything is procedural.
* Plain modern JavaScript modules with the formatting of the existing code. WGSL goes in `.wgsl` files imported with `?raw`, or in tagged template strings when short. Comments explain why, not what.
