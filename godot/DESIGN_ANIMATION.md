# How a body moves: layers, motion matching, IK, physics, life

The goal: layered blending, motion matching, IK and physics, and as the last layer small signs of life:
the chest moves to breathe; eyes blink and look at loud sounds or people nearby; hair, chains and loose shirts flop and bounce with wind and gravity when an arm is pulled back.
Everything here is VIEW only. The rules (game/) decide position, timing and hits; no rule, damage or frame count changes.

## 1. Order of the layers, every frame, per fighter
1. BASE POSE. Neutral, walking, running, stopping, turning, crouching, landing: motion matching (section 2). Everything else: the clip the rules asked for, time-warped as now.
2. LAYERED BLEND by body part (section 3).
3. INERTIALIZE every jump of the pose (exists: view.gd `_from`, `_fade_t`). Extend it so the VELOCITY of the old pose carries on too, per body part: hips and legs settle first, spine next, arms and head last.
4. ALIVE, pose part (body.gd): breath, sway, lag. Never touches strike timing.
5. REACH: feet on the ground (exists: `_legs`), second hand on the shaft (exists: `_two_hands`), contact IK (section 4).
6. PHYSICS: powered ragdoll on top of the pose (section 5).
7. No limb through a body (exists: collide.gd). Runs after everything that moves arms and legs.
8. ALIVE, small parts: eyes, lids, face (face.gd), then cloth, hair, chains (cloth.gd) on the final body.

Switches in `Core.toggles`, all true by default: `anim_match`, `anim_layers`, `anim_reach`, `anim_ragdoll`, `anim_alive`. Off = today's behaviour, so before and after can be shown on the same build.

### Hooks (in view.gd now)
* `res://fighters/anim/reach.gd` and `ragdoll.gd` (`extends RefCounted`) are loaded per view in `build()`, only if the file exists and parses. A new file is picked up at the next build of a fighter.
* `reach.gd`: `setup(v)`, `reset()`, `apply(v, dt: float)`.  `ragdoll.gd`: `setup(v)`, `reset()`, `hit(point: Vector3, dir: Vector3, power: float)` (world space), `apply(v, dt: float)`, `done() -> bool`.
* `dt` is the fighter's own step (0 during hitstop); `v._real` is wall time. `v` is the view node.
* `reset()` is called on a cut (facing flips or the root jumps). `apply` runs only while its toggle is on.
* Order in `view.pose()`: sample, transition, alive pose, `_legs`, `_forward` (body space pose `v._p` / `v._d` exists from here), held weapons, `collide.solve_first` (legs, weapon, carrying hand), `_two_hands`, **reach**, **ragdoll**, `collide.solve_arms`, props, `_body_points`.
* Write the pose in `v._d[bone]` (global rotation delta) and `v._p[bone]` (body space, metres of the model; +x fighter's left, +y up, +z toward the opponent). `v._bone[name]` gives the bone index; `collide.gd` has `_ik(v, upper, lower, end, want, keep)` and `_swivel`. `v.planted[0/1]` says which feet are locked. `v._body.global_transform` maps body space to the world.
* `v.other` is the opponent's view (may be null). `v.other._collide.now(v.other, part)` gives a capsule `[a, b, radius, name]` in the other's body space. `v._clip.strike / recover / limb`, `v._ct` for timing.
* `v.impulse(dir, power, point = null)` calls `ragdoll.hit`; fighters.gd passes the hit event's `pos`.
* `v.landed()` (attacker, from fighters.gd on every hit): during that hit's freeze the view runs on wall time to exactly the strike, then waits out what it ran ahead.

## 2. Motion matching (matcher.gd)
* Database per fighter, built once at load (or baked to a file if that takes over 50 ms): the frames of every clip tagged as locomotion, 30 per second. Feature vector: both feet (position and velocity relative to the hips), hip height and velocity, where the root will be after 0.1, 0.2 and 0.35 s, crouch amount. Divide each by its spread; weights in one table.
* Wanted path: a critically damped spring on the speed the rules report (`set_locomotion`). A fighting game reacts at once, so the horizon is short and the root itself always comes from the rules.
* Search when the input changes sharply, otherwise every 0.12 s, the two fighters on different frames. The running clip gets a small bonus. A jump goes through the inertialization.
* Also used to ENTER clips: recovery to neutral, cancel from one attack into the next, landing to walk, get-up after the ragdoll (nearest first pose out of face-up / face-down). For an attack only the wind-up may be entered later; the strike frame stays exactly where the rules put it.
* The search is only as good as its clips. New clips per fighter from Blender (fighters/anim/source): start and stop forward, start and stop back, turn around, walk to run, run to stop with a skid, crouch down and up, small shuffle step. In each fighter's own style (weight, stance, habits), not one set scaled.

## 3. Layered blending (layers.gd)
* Masks with soft edges: legs+hips, spine+chest, armL, armR, head. Weight per bone, the spine shares the change over its joints.
* The upper body keeps its orientation in body space (not relative to the hips), so a strike still points at the opponent while the hips swing under it.
* Uses: a normal started while moving: legs keep stepping at the real speed and hand over to the attack's legs as the body stops, only for moves whose limb is a hand or a held weapon. Guarding while walking back. Being hit while standing: legs stagger or step, the upper body plays the flinch. Charging, shooting, taunting while the feet shuffle. Landing with the arms already in the next move.
* Flinches, leans and breath are ADDITIVE (delta against a reference pose, legs zero), scaled by the hit's power and turned to where it came from.

## 4. Reach (reach.gd)
* Attack: in the last 40 ms before the strike frame until the active frames end, the striking hand, foot or weapon tip is pulled onto the victim's real surface (capsules of collide.gd): at most 0.25 m, spread over hips, spine, shoulder and arm. Eases out in 0.12 s. Fast enough to read as aim, never a stretched arm: elbow and knee keep at least 8 degrees.
* Guard: the near forearm or weapon goes to where the blow arrives, and gives a little when it lands.
* Throws: the thrower's hands close on the victim's real body (wrist, collar, waist) while the rules hold them together.
* Rest: a hand on a hip, belt or knee stays there while the body breathes.

## 5. Physics (ragdoll.gd)
* About 15 points and the joint limits of a person (or of that creature), own solver at a fixed 120 Hz, no Godot physics nodes. Motors pull every joint to the animated pose, damping ratio about 1.
* A hit: the struck part and its neighbours drop to 20-50 % strength and get the impulse at the contact point; back to full in 0.3-1 s. Heavy bodies (enma, gozan) give less and take longer.
* Thrown, knocked down, wall, K.O.: strength falls to 0-15 %, the body tumbles, lands on the real ground (`Core.ground`, craters and rubble included), limbs flop and settle. The root still follows the rules; the ragdoll is held within 0.35 m of it. Then the nearest get-up.
* Weapons stay in the hand (weight at the wrist). Cloth and hair get the ragdoll's body, not the clip`s.

## 6. Alive
* Breath: chest and belly really rise (chest bone scale or a breath weight in the vertex shader, 1-2 % is enough), shoulders after it; rate and depth follow effort: calm, after a long combo, badly hurt. Never two fighters in step.
* Eyes: iris and pupil turn (eye bones, or the iris moved inside the eye mask in the shader if the eyes are painted on), eyes first, head 80-120 ms later. They watch the opponent's face or striking hand, jump in quick saccades, and glance at loud sounds near them (explosions, ruins breaking, the bell, a super starting) for 0.3-0.8 s when nothing threatens them. Blink on big gaze jumps, on blasts and dust, slower when hurt. No crossed or lost eyes at any angle; the lids follow the gaze a little.
* Wind: ONE wind for the world (`world/wind.gd`: direction, strength, gusts that travel across the arena, shock waves of blows and explosions). Hair, scarves, sleeves, chains, coat and also dust, embers and leaves read it. It changes, it never loops visibly, and it dies in THE HOLLOW except for blasts.
* Loose things react to the body: a pulled-back arm drags its sleeve, a stop lets the coat swing past, chains rattle with weight and hit the body, a landing bounces everything once. Gravity always wins at rest.

Built (switch `anim_alive`):
* `world/wind.gd`, for anything that drifts (dust, embers, leaves as well as hair): `const Wind := preload("res://world/wind.gd")`
  - `static func at(pos: Vector3) -> Vector3`: the air's velocity there, m/s, everything together (about 1-2 µs a call).
  - `static func breeze() -> Vector3` (steady part), `gusts(pos, all := false)` (gust fronts and shock waves), `waves(pos, all := false)`, `busy()`.
  - `static func gust()`: send a gust out now. By itself one sets out every 4-8 s, from the left, and crosses the arena as a front at 5.5 m/s. What it does to each kind of loose thing is the table SAIL in `cloth.gd`.
  - `static func blast(pos: Vector3, strength: float, radius: float, felt := false)`: a shock wave. It already listens to world:break, world:land, clash, projectile:hit, stage:break, super:start, hit, beam:hit, super:beat. `felt` = view.gust() gives the fighters' cloth that one already.
* Eyes: `fighters/anim/eyes/<id>_*` made by `fighters/anim/source/eyes.py` (outlines in `eyes.json`), drawn by `model.gdshader`, aimed by `face.gd`. Shut lids are drawn there too (the lid bones tore most faces; raiken and hisame keep theirs). A changed model or texture needs a new bake.
* Breath: `body.gd` (rate, depth, `swell`), the skin's swell is in `model.gdshader`.
* Baggy tops with no chain bones (hitman's jacket, jackpot's hoodie): a spring in `face.gd`, moved in the vertex shader.

## 7. Limits
CPU of both fighters together at most 1.0 ms on a quiet Mac, everything on (today about 0.5), no spike over 2 ms; what can runs on the worker thread. Typed arrays, no allocation per frame in the inner loops.
Nothing may pop: joint speed between two frames has no spike at a layer switch that the clip does not have itself (test it with numbers). self_test.gd stays at or under today's overlaps.

## 8. Who writes what
* view.gd, library.gd, layers.gd, matcher.gd, clips.py / variants.py / a new locomotion.py: the animation base agent. It calls the others` files at the places in section 1 (`_reach.apply(self, dt)`, `_ragdoll.apply(self, dt)`), guarded so a missing file does nothing.
* reach.gd, ragdoll.gd, collide.gd: the contact and physics agent.
* body.gd, face.gd, cloth.gd, world/wind.gd, eyes in model.gdshader: the alive agent.
* fighters/anim/source/moves/<id>.py: that fighter's animator.
