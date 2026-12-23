# Weapons

Twenty-two GLB files made in Blender by script (`source/`; second set in `models2.py`). Godot axes: shaft, barrel or blade along **+Z**, up **+Y**,
metres, origin in the main hand (props that stand or fly have it at the floor or the centre). One material per file with
2048 (some of the second set 1024) base colour, normal, ORM (occlusion R, roughness G, metal B), plus emission for `fan`, `rifle`, `slot_machine`,
`jade_orb`. All part nodes rest with identity rotation except the fan ribs.

## Who holds what

| file | fighter | bone / use | nodes besides the meshes |
|---|---|---|---|
| naginata | hisame (1.90) | `weaponR`; left hand at `grip2` | grip2 z -0.55, base, tip z 1.35, butt z -0.85 |
| fan | seiran (1.74) | one each on `weaponR` and `weaponL` | base (rivet), tip z 0.338, butt |
| staff | wukong (1.65) | `weaponR`; left hand at `grip2` | grip2 z -0.45, base, tip (child of cap_tip), butt |
| rifle | hitman (1.88) | `weaponR`; left hand at `grip2` | grip2 (0, .05, .34), muzzle (0, .085, .622), eject (-.026, .09, .07), laser_point, tip, butt |
| bazooka | hitman | `weaponR` during `sig2`; left hand at `grip2` | grip2 (0, -.02, .34), muzzle (0, .115, .75), eject (rear venturi), tip, butt |
| kanabo | enma (2.35) | `weaponR`; left hand at `grip2` | grip2 z -0.22, base, tip z 1.31, butt z -0.45 |
| spear | enma | thrown shot `spear`, origin at the balance | base, tip z 1.24, butt z -1.1 |
| feather_blade | kuroha (1.95) | shot and super `feather`; can sit on a hand bone | base, tip z 0.36, butt z -0.09 |
| jade_orb | lingyu (1.74) | shot `jade` and the hanging orbs, origin at centre, 0.24 wide | |
| coin | jackpot (1.40) | shot and super `coin`, faces along X, 0.14 wide | |
| slot_machine | jackpot | `reels` signature, stands on the floor, faces +Z, 1.24 tall | reels, tray, tip, lever_knob (child of lever) |
| desk | jackpot | desk slam and `ult3`, floor origin: white desk on open X legs, lit strip, cans, cables; top 0.845 high, 1.91 x 0.91 (cables and floor cans to 2.05 x 1.13), seen end on | tip (top surface) |
| boulder | gozan (2.45) | shot `boulder`, origin at centre, about 0.77 wide | |
| stone_wall | gozan | `wall` signature, floor origin; slab 0.5 (X, the hit box w.x +- 0.25) x 2.0 x 1.3 (Z); broken ground to 0.96 x 1.98 | tip (y 2.0); meshes slab, ground, rope, streamers |

RAIKEN fights bare-handed (his orb is an effect), so there is no file. Sizes and triangle counts: see `check.sh` output.

## Second set (DESIGN_MOVES.md sections 3 and 4)

All come through `Core.mod.fighters.prop(name)`. Origin in the main hand unless said, long axis +Z, metres. Numbers for
`SETS` in `fighters/anim/weapons.gd` (that file belongs to the animation work):

| file | fighter | butt | tip | radius (at the grip) | grip / other hand | triangles, maps |
|---|---|---|---|---|---|---|
| vajra | raiken | -0.21 | 0.21 | 0.016 | origin, held in the middle; `hang` (0, .018, 0) for the belt | 16.8k, 1024 + glow |
| stone_maul | gozan | -0.56 | 1.48 (head centre z 1.20) | 0.068 | origin; `grip2` z -0.30 | 19.9k, 2048 |
| jian | lingyu | -0.15 | 0.80 | 0.013 | origin (it floats; no hand needed) | 14.0k, 1024 + glow |
| knife | hitman | -0.068 | 0.235 | 0.012 | origin, edge toward -Y | 5.8k, 1024 |
| knife_sheath | hitman | - | - | - | same origin as `knife`: one transform puts the knife in it; `mouth`, `mount` (+X side) | 5.9k, 1024 |
| pistol | hitman | -0.035 | 0.15 | 0.016 | origin in the grip; `grip2` (0, -.028, -.004) | 4.9k, 1024 |
| keyboard | jackpot | -0.045 | 0.395 (cable to 0.46) | 0.013 thick, 0.073 half wide | origin at the near short end; `grip2` z 0.36; keys face -X | 16.4k, 2048 + glow |
| chair | jackpot | - | - | 0.05 | floor origin, faces +Z; `grip` (0, 1.04, -.238) on top of the back rest (child of `seat`), `sit` (0, .42, 0) | 24.5k, 2048 |

Suggested entries: `["weaponR", "vajra", -0.21, 0.21, 0.016]`, `["weaponR", "stone_maul", -0.56, 1.48, 0.068]`,
`["weaponR", "knife", -0.068, 0.235, 0.012]`, `["weaponR", "pistol", -0.035, 0.15, 0.016]`,
`["weaponR", "keyboard", -0.045, 0.395, 0.013]`. For the chair swung by its back: place it at
`hand_transform * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO) * Transform3D(Basis(), -grip)` (the chair
then hangs along the hand's +Z).

Parts:
* **vajra**: `grip`, `head_front`, `head_back`.
* **stone_maul**: `shaft` (twisted root), `head` (split boulder), `roots` (holding it), `torn_end`, `rope`, `streamers`;
  `head_centre`. The striking faces are toward -Y and +Y.
* **jian**: `blade`, `guard`, `handle`, `tassel` (origin at the pommel ring, so it can swing).
* **pistol**: `frame`, `slide` (slides -Z, about 0.025), `trigger`, `magazine` (drop along -Y, tilted with the grip);
  `muzzle` (0, .052, .15), `eject` (-.015, .063, .04), right side.
* **keyboard**: `case`, `keys`, `deco`, and `key_00` .. `key_09`, each with its origin at its own centre, to fly off (-X).
* **chair**: `base`, `wheels`, `seat` (turn with `rotation.y`; armrests and back go with it).

In the hands and from the fight camera, both arenas, before/after when `source/tmp/hands_before_<set>.png` exists:
`TAG=after SET=1 python3 tools/lab.py "only=fighters,arena,gi,vsm,post size=1920x1080" @fighters/weapons/source/hands_check.gd`

The game mirrors little toward the camera, so worn and coated metal is only part metal in the maps (`mats.py`, the
`*_lit` finishes, applied per file in `build.py`); a fully metallic surface turns black there.

Check in the game's own lighting (writes `source/tmp/contact_game.png`):
`python3 tools/lab.py "only=fighters,arena,gi,vsm,post size=900x900" @fighters/weapons/source/ingame_check.gd --import`

## Moving parts

* **Staff, lengthening.** `shaft_mid` has its origin at its lower end (z -0.64) and is 1.38 long. For an added length
  `d`: `shaft_mid.scale.z = (1.38 + d) / 1.38`, `cap_tip.position.z = 0.74 + d`. The gold ends keep their shape. The
  present `scale.z` on the whole node also works but stretches the ends.
* **Fans, folding.** `rib_00` .. `rib_12`, each pivoting on the rivet; `silk_NN` is a child of `rib_NN` (00..11). Open
  rest: `rib_i.rotation.x = 1.0 - i / 6.0`. For `open` in 0..1: `rib_i.rotation.x = (1.0 - i / 6.0) * open` and
  `silk_i.scale.y = lerp(0.12, 1.0, open)`.
* **Rifle.** `magazine` (pull down -Y), `bolt` (slides -Z, about 0.05), `stock`, `trigger`, `optic`, `laser`.
* **Bazooka.** `sling` is the webbing strap (rigid). Hide `rocket` once fired; it can also be duplicated as the projectile (its origin is at (0, .115, .66)).
* **Slot machine.** `reel_1` (viewer's left), `reel_2`, `reel_3` turn about X. Eight faces: coin, desk, heart, skull,
  twice. Symbol `s` (0..3) faces front at `rotation.x = s * PI / 4` (or `(s + 4) * PI / 4`). `lever` pivots at its
  hub: pull with `rotation.x` 0 -> +1.1.

## Rebuild and check

```
B=/Applications/Blender.app/Contents/MacOS/Blender
$B -b --factory-startup --python-exit-code 1 --python source/build.py -- naginata fan     # no names: everything
source/check.sh naginata fan        # import in a throwaway Godot project, print sizes and nodes, render to source/tmp/
```

Worn `knife` and `knife_sheath` are rolled a quarter turn (`WORN_ROLL` in `weapons.gd`) so the leather face shows.
