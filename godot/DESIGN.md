# ASHFALL for Godot 4.8: design

The port of the web version in the parent folder. That version is the reference for rules, timing, look and speed.

## 1. Must have

None of these may be dropped or swapped for something weaker without a decision to do so. Each has its own switch, so it can be shown working: off and on, same frozen frame, with its cost in ms.

| Feature | Switch | Accepted when |
|---|---|---|
| Global illumination, several bounces, dynamic | `gi` | a beam or aura tints ground and fighters nearby; shaded ground picks up bounced colour |
| Screen-space GI with occlusion | `ssgi` | contact areas darken, small-scale colour bleeds; no ghosting behind a moving fighter |
| Virtual shadow map | `vsm` | pages are marked from what the camera sees, allocated, drawn and cached; a debug view shows the pages; shadow edges stay sharp in close-ups |
| PBR with parallax occlusion mapping | `pom` | cracks have depth at a grazing angle and shadow themselves |
| HDR | `hdr` | 16-bit scene-linear pipeline, extended output on an HDR screen, tone mapped on any other |
| Dirt physics | `dirt` | hits and beams dig, soil flies and lands, the volume balances, footprints and craters stay |
| Under 10 ms | | GPU time per frame at 2560x1440 on a Mac Studio M5 Ultra, slowest frame of a scripted fight |

Also carried over: volumetric fog, contact shadows, motion blur, bloom, anti-aliasing, the anime effects, the deterministic fight, the automatic resolution.

Everything else in this file serves this table.

## 2. Read this first

* `core/core.gd` (the frame, 330 lines), `core/gpu.gd` (WebGPU-shaped layer over RenderingDevice), `core/registries.gd`, `core/events.gd`, `core/palette.gd`, `core/shaders/{frame,common}.wgsl`, `core/shading/*.gdshaderinc`, and the stand-in for your module in `stubs/`.
* The matching folder of the web version in `../src/`. Its contracts are in `../ARCHITECTURE.md`. **The raw WGSL passes run here unchanged** except for the differences in section 4. Port them, do not rewrite them: they are tuned.
* Work only inside your own folder. If a core file or another module blocks you, do not patch it: write what you need in your report.

## 3. Conventions

* Metres, seconds, Y up. The fight line is the X axis at z = 0, fighters stand on y = 0 with x in [-12, 12], the camera is at +Z. `facing = +1` looks to +X. Limb names are logical: poses are authored for facing +1 with side R nearest the camera and are mirrored for facing -1.
* Linear colours. Mid grey 0.18, sunlit ground about 0.3, energy body 2 to 6, core 8 to 20, one-frame flash up to 40. Shared colours only from `Palette`; energy colours with `Palette.of(f)` because the player picks one of ten fighters.
* `Core.time.dt` is slow-motion time, `real_dt` is not. Hitstop freezes only the two fighters (`view.time_scale = 0`).
* Fighter ids: `raiken enma gozan kuroha seiran hisame wukong lingyu hitman jackpot`. Never write code for "fighter 0 = Raiken".
* Look: warm low sun behind the fighters, up right; long shadows toward the camera; cool teal-violet shade; semi-realistic anime characters on a physically based world. Effects are designed shapes with timing (anticipation, 1 to 3 frame peak, fast falloff), not soft glowing blobs.
* GDScript: typed, tabs, no allocation of GPU objects per frame, no `class_name` in modules (use `const X := preload("x.gd")`; the global class list is only refreshed by an import). Comments say why, not what. One line per simple statement is fine, long lines are fine.

## 4. Raw GPU passes: what differs from the web version

* `Core.gpu.compute(path_or_text, entry, constants, defines)`, `Core.gpu.render(path_or_text, vs, fs, opts)`, `gpu.bind(program, group, [resources by @binding index])`, `gpu.mark("module.pass")` then `gpu.dispatch(...)`. No explicit layouts. A binding the entry point does not use may be `null`. `override` constants go into `constants` and are baked in.
* Group 0 is bound automatically and only if the shader uses it. A pass that writes a texture from group 0 (`tex.height`) must not read group 0's copy in the same shader; simulate in your own texture and `gpu.rd.texture_copy`.
* **Scene depth is reversed: 1 near, 0 far and sky.** `linearDepth`, `worldFromDepth`, `ndcToUv` from `<frame>` already know. `depth >= 1.0` tests become `isSky(linear)`. Draws against scene depth use `depth = "test"` or `"write"` (greater-equal). Your own depth targets may stay 0..1 with `"less"`.
* There is no material G-buffer. Available: `tex.lin_depth` (r32float, metres, far plane on sky), `tex.normal` (oct normal xy, roughness, 1 = character), `tex.motion` (uv motion of the last finished frame until `post`), `tex.light0`, `tex.light1`, `tex.prev_color`, `tex.color` and `tex.depth` (Godot's), `tex.height`, `tex.sky`, `tex.blue_noise`.
* No `async`: everything runs in `setup()`. Read-back: `gpu.rd.buffer_get_data_async(buf, callable)`, `texture_get_data_async`.
* Create screen-sized things in `Core.on_resize(func(w, h): ...)`. Bind groups die with their textures: rebuild them there. `Core.tex.color` may only be used once the frame runs: compare the RID and rebuild when it changed (see `stubs/post.gd`).
* Render phases get `fn(list, framebuffer)`: call `gpu.draw(list, program, framebuffer, [sets], vertices, instances)`. Targets there: one rgba16float colour plus the scene depth. `opaque` draws may write depth, the others must not.
* Raw opaque draws light themselves: `#include <vsm 2>` gives `sunShadow`, `#include <gi 3>` gives `giProbe`, `<screenlight>` gives `sampleLight`; bind with `Core.mod.vsm.bind(p, 2)` and `Core.mod.gi.bind(p, 3)` **every frame** (the RID may change).
* The SPIR-V cache is `spv/`, keyed by content. WGSL reserved words and implicit conversions fail as on the web; errors are printed with source lines.

## 5. Spatial materials

`#include "res://core/shading/surface.gdshaderinc"` for the world, `hero.gdshaderinc` for characters and weapons. `core/shading/world.gdshader` is the shortest complete example. Lit colour goes to `EMISSION`, `ALBEDO = vec3(0.0)`, empty `light()`, `NORMAL` and `ROUGHNESS` written, render mode `ambient_light_disabled, shadows_disabled, fog_disabled`. Characters and weapons: `gi_mode = GI_MODE_DYNAMIC`. Everything that should cast a shadow is added to `Core.casters`, static things also to `Core.proxies` (formats in `core/registries.gd`). Do not use Godot's lights, shadows, environment effects or GI.

## 6. Modules

`extends GameModule` (`core/module.gd`): `setup()`, `ready_late()`, `update(dt, real_dt)`. Other modules through `Core.mod.<name>`, only from `ready_late()` on. Event subscriptions in a `reactions.gd`. With its toggle in `Core.toggles` off, a feature costs 0 ms and leaves a correct picture; toggles change at run time.

| module | file | GPU budget, 2560x1440 | toggles |
|---|---|---|---|
| Godot itself + core | | 2.3 ms | |
| arena | `world/arena/arena.gd` | 0.8 ms on top of a plain ground | `pom` |
| dirt | `world/dirt/dirt.gd` | 0.6 ms | `dirt` |
| virtual shadow map + volumetric light | `render/vsm/vsm.gd` | 1.1 ms | `vsm`, `fog` |
| GI + SSGI | `render/gi/gi.gd` | 1.6 ms | `gi`, `ssgi` |
| post, HDR, automatic resolution | `render/post/post.gd` | 0.7 ms | `taa bloom motion_blur screen_fx` |
| energy | `vfx/energy/energy.gd` | 0.5 ms | `energy` |
| particles | `vfx/particles/particles.gd` | 0.5 ms | `particles` |
| fighters | `fighters/fighters.gd` | 0.4 ms, 0.6 ms CPU | |
| game | `game/game.gd` | CPU 0.5 ms | |
| ui, audio | `ui/ui.gd`, `audio/audio.gd` | CPU 0.3 ms | |

**arena** sets `Core.sun`, `Core.sky_ambient`, `Core.exposure`, fills every mip of `tex.sky`, draws the sky in `backdrop` order 0, adds ground, rocks and ruins to `Core.world`, registers casters and proxies. Inside the 48 m field the visible ground is exactly `tex.height.r`.

**dirt** `impulse({ type = "crater"|"trench"|"blast"|"scuff"|"lift", pos, pos2?, dir?, radius, depth?, strength, up?, duration? })`, `ground_height(x, z)`, `reset()`. Publishes `tex.height`, calls `Core.casters.invalidate(center, radius)`. Owns grains, clods, rocks (raw draws in `opaque`); dust belongs to particles.

**vsm** `wgsl(group) -> String` with `fn sunShadow(P, N, pix : vec2f, dist : f32) -> f32` and `fn vsmDebug(P, dist) -> vec3f`; `bind(program, group) -> RID`; `stats`. Consumes `Core.casters` and the heightfield. Skinned casters: `skin = { bones: RID, base: int }`, 3 vec4 rows per skin bind in world space, bones and weights from the mesh's own skin buffer.

**gi** `wgsl(group)` with `struct GI { irradiance, ao, specular }`, `giSample(P, N, V, uv, pix, rough)`, `giProbe(P, N)`; `bind(program, group)`; `stats`. Irradiance is E: outgoing diffuse = albedo * E / PI.

**post** `encode()` reads `tex.color`, `tex.motion`, `tex.lin_depth`, `tex.distortion`, writes the resolved scene-linear picture to `tex.prev_color` and the display-linear picture to `tex.out`. `hdr`, `set_hdr(on)`, `fx` with `impact_frame speed_lines radial_blur chroma flash letterbox desaturate exposure_kick focus` (signatures in `stubs/post.gd`).

**energy** auras, projectiles, beams, lightning, trails and slash arcs, impact shapes, rings, refraction, block barrier, ground cracks, afterimages, super backdrops, all dynamic lights. `afterimage(f, opts) ring(opts) crack(opts) lightning(a, b, opts)`. `Core.mod.fighters.views[f].posed` gives the skinned meshes for ghosts when the real fighters exist; draw nothing if it is missing.

**particles** `emit(kind, opts)`, `kinds`. Sparks, embers, smoke, dust, explosions, ash, motes.

**fighters** `views[2]`; a view is a Node3D: `index id facing time_scale clips`, `play(clip, { fade, speed, loop, restart, startup, active, recovery })` (seconds; the strike lands exactly at `startup`), `set_locomotion({ vx, vy, grounded, crouch })`, `look_at_point(pos or null)`, `get_point(name)`, `get_prev_point(name)` (`pelvis chest neck head face shoulderL elbowL handL hipL kneeL footL toeL` and R, `weapon weaponTip`), `set_flash(color, amount)`, `set_aura(level)`, `set_damage(0..1)`, `set_expression(neutral|angry|shout|hurt|smirk|closed)`.
Clips: `idle walkF walkB run backdash crouch jump fall land airdash block crouchBlock blockHit guardBreak jab cross roundhouse heavy sweep uppercut axekick throw airPunch airKick airSpike fireball charge powerup beamCharge beamFire teleport rushDash flurry finisher ultCharge ultSlam hitHigh hitLow hitHeavy launch wallSplat knockdown getup intro taunt win lose` plus `sig1 sig2` (signature moves) and `sidestep`. A fighter may override any clip with `<id>/<clip>`.

**game** `state` as in `stubs/game.gd`, `projectiles beams set_mode start pause set_difficulty moves cam_preset select(f, id)`. Sets `Core.fighter_ids`, `Core.time.scale`, `Core.camera`, view position, facing, time_scale. The simulation runs at a fixed 60 Hz and is deterministic; it never reads the picture.

**ui** Control nodes under `Core.screen`'s parent, above the picture. **audio** Godot buses with baked sound files.

## 7. Skeleton and character files

The bone names, parents and proportions of `../src/fighters/skeleton.js`, but the **rest pose is a T-pose** (arms straight along ±X at shoulder height, palms down) because the models are generated in a T-pose. The character faces +Z in Godot, its left side is +X; every bone's rest rotation is identity. `root` (on the ground) is the parent of `hips`. Extra bones per fighter hang below these names (`tail1..n`, `scarf1..n`, `hair*`, `cloth*`, `wing*`).
Heights in metres: raiken 1.80, enma 2.35, gozan 2.45, kuroha 1.95, seiran 1.74, hisame 1.90, wukong 1.65, lingyu 1.74, hitman 1.88, jackpot 1.40.
Files: `fighters/models/<id>/<id>.glb`, `fighters/anim/library.glb` (made by headless Blender from a script that is kept), `weapons/<name>.glb`.

## 8. The ten fighters

| id | role | signature | counterplay the opponent can use |
|---|---|---|---|
| raiken | rushdown, fists | straight fast orb; spends ½ bar to cancel a blocked string into a dash | the cancel shows a blue flash; throw or uppercut it |
| enma | slow heavy | heavy swallows one hit; arcing spear leaves burning ground for 2 s | multi-hit strings break the armour; burning ground is visible |
| gozan | grappler | command throw from 1.6 m; raises a stone wall that blocks projectiles | jump the throw; the wall breaks after two hits |
| kuroha | tricks | teleport leaves a feather clone; one substitution escape per round | the real exit is shown before arrival; the escape always lands behind |
| seiran | air mobility, two fans | tornado lifts; fan block returns projectiles | the return has a fixed window; tornado is slow |
| hisame | longest reach, naginata | ice field slows dashes; counter stance | throw beats the stance; ice melts after 4 s |
| wukong | mixups, staff | staff extends to 3 m; hair clone repeats the last move once | the clone vanishes when hit |
| lingyu | control, jade ribbons | up to two qi orbs hang in the air and return on command | orbs can be hit away |
| hitman | zoner, rifle and bazooka | aimed burst with a laser line; bazooka with knockback on himself | 6 rounds, then a reload that can be punished |
| jackpot | gambler | pays 60 health for three reels: coin rain, desk slam, heal, or a dud | reels stop one after the other, the result is readable before it acts |

Rules for all of them, from the playtest document: fun before any meter is spent; one easy way to do something impressive; distinct picture, hitstop and sound for hit, block and miss; every strong option has an answer that is taught next to it; one escape with a clear price; the defender never waits longer than 2.5 s outside an ultimate; a beam clash is scored from player inputs only and shows its beat at the meeting point; teleports show the real destination before arrival; short cinematics on normal supers, the long one only when it ends the round; best of three, rematch offered at once.

## 9. Techniques from the Hypercho vocabulary

| used | where |
|---|---|
| hit-stop, input-buffering, animation-canceling, telegraphing, i-frames, hitbox/hurtbox, knockback, fixed-timestep | game |
| anticipation, follow-through, squash-and-stretch, secondary-motion, additive-animation, motion-warping, foot-ik, animation-state-machine, blend-shapes | fighters |
| screen-shake, camera-smoothing, look-ahead, cinematic-camera, silhouette-readability, value-hierarchy, visual-clutter | game camera, post |
| ddgi, multi-bounce-gi, ssgi, hybrid-gi, gtao, specular-occlusion, denoising, importance-sampling, blue-noise | gi |
| virtual-shadow-maps, contact-shadows, pcss, volumetric-fog, god-rays, cloud-shadows, aerial-perspective | vsm, core, arena |
| parallax-occlusion-mapping, height blending, anti-tiling, detail-normal-maps, triplanar, weathering, edge-wear, microfacet-brdf, specular-AA | arena |
| cel-shading, outline-rendering, skin-shading, sheen, translucency, eye-shading | fighters |
| TAA with motion-vectors, per-object-motion-blur, bloom, agx-tone-mapping, color-grading, hdr-rendering, sharpening, vignette, film-grain, dynamic-resolution, frame-pacing | post |
| gpu-particles, soft-particles, flipbook, trail-renderers, heat-haze, debris, decals, object-pooling, indirect-draw | effects, dirt |
| adaptive-music, dynamic-mixing, footstep-surfaces, haptic-feedback, damage-numbers | audio, ui |

Not used: hardware ray tracing (Godot has none on Metal), upscalers (native resolution fits the budget).

## 10. Working and testing

```
cd godot
python3 tools/lab.py "only=dirt" "await lab.until('hit', 4); await lab.snap('dirt-hit')"
python3 tools/lab.py "only=dirt size=2560x1440" "await lab.step(60); return await lab.bench(200)"
python3 tools/lab.py "only=game headless" @game/test.gd          a file with  func run(lab):
```
`only=` loads the real version of the listed modules and stand-ins for the rest. The helpers are documented at the top of `lab/lab.gd`. The stand-in game plays a 22 s script that emits every event (`stubs/game.gd`). In a one-line script use `;` or real newlines, and `G` = `Core.gpu`, `M` = `Core.mod`. **A run that prints an error is a failed run.** Pictures land in `.snaps/`; prefix the names with your module and look at every one with the Read tool. Judge several moments of an effect, not one lucky frame, and compare with the web version (`node tools/run.mjs` in the parent folder, see ARCHITECTURE.md section 6; its dev server runs on port 5173).
Other programs use the same GPU, so times are noisy: use `low`, repeat, trust the lowest run, and never run a bench for longer than needed.
The window is small and unfocused on purpose. Kill only processes you started.
