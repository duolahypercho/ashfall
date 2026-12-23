# Writing a fighter's own moves

One file per fighter: `fighters/anim/source/moves/<id>.py`. It builds `fighters/anim/moves/<id>.glb` + `<id>.json`.
A clip in it replaces the shared clip of the same name for that fighter only; new names (`jabC`, `crossC`, `ult1`...) are added.
Touch only your own file. Names and ultimate lengths are fixed in `DESIGN_MOVES.md`; strike ticks come from there and
`game/roster.gd`.

## Build, look, test (from `godot/`)

```
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P fighters/anim/source/build_moves.py -- hisame
SHEET_ID=hisame SHEET_CLIPS=jab,cross,heavy python3 tools/lab.py "only=fighters size=960x720" @fighters/anim/sheets.gd --import
SELF_IDS=hisame SELF_CLIPS=jab,cross,heavy python3 tools/lab.py "only=fighters size=640x640" @fighters/anim/self_test.gd
```

`--import` makes Godot read the rebuilt file (lab.py also does it by itself when a `.glb` changed). The build takes
seconds; run only your own id. Sheets: `.snaps/fighters-<name>.png` (side row, three-quarter row per clip;
`SHEET_VIEW=side|quarter`, `SHEET_EVERY=2` for every second frame = motion, not poses). Test pictures:
`.snaps/fighters-self.png`. Run the whole test for your fighter (without `SELF_CLIPS`) before you hand in.

## The file

```python
from kit import *

G = stance('hisame')          # the standing pose; build every key from it


def moves():
    c = {}
    # attack(stance, (startup, active, recovery) in seconds, anti, chamber, strike, ...)
    # startup = the hit tick / 60. Each step is a change on top of the previous one.
    c['jab'] = attack(G, (7 / 60, 4 / 60, 12 / 60), limb='weapon', expr='angry',
        anti=dict(hips=[0, 0.85, -0.08], hr=[8, 4, 0], R=dict(p=[0.3, -0.42, 0.34])),     # load: away from the target
        chamber=dict(hips=[0, 0.84, -0.1], R=dict(p=[0.34, -0.4, 0.26])),
        strike=dict(hips=[0, 0.79, 0.22], hr=[34, 12, 0], ch=[10, 6, 0], R=dict(p=[0.14, -0.04, 1.02], e=[-1, -0.6, 0]),
                    fr=dict(p=[-0.12, 0, 0.66], pitch=0), W=dict(d=[0, 0, 1], two=1, lpos=-0.55)),
        back=dict(hips=[0, 0.84, 0.04]))

    # anything that is not an attack: keys. K(seconds, pose, how it arrives, face)
    guard = pose(G, hips=[0, 0.8, -0.08], hd=[0, 8, 0], W=dict(d=[0.1, 0.96, 0.2], two=1))
    c['win'] = timed([K(0, G), K(0.3, guard, 'io', 'neutral'), K(1.2, pose(guard, hips=[0.02, 0.805, -0.08]), 'io', 'smirk'),
                      K(2.0, G, 'io')])

    # a loop: a function of seconds (the last moment must meet the first)
    def idle(t):
        w = TAU * t / 3.0
        return pose(G, hips=[0.02 * sin(w), 0.85 + 0.012 * sin(2 * w), -0.02])
    c['idle'] = clip(cyc=idle, dur=3.0, loop=True, fade=0.18)
    return c
```

`shared(id, name)` (today's clip, to read), `breathe(g, T, ...)`, `alive(g, T, ...)` (breathing + weight shift),
`stance_gait(g, speed, ...)`, `weapon_run(g, pump, ...)`, `gait(...)`, `mix(a, b, k)` are all in `kit`. Read
`source/variants.py`: it is full of working examples.

## A pose

Body space, metres of the 1.80 m build: **+x the fighter's left, +y up, +z toward the opponent**. R is the camera side.

| word | meaning |
|---|---|
| `hips=[x, y, z]` | pelvis (standing about y 0.9) |
| `hr, sp, ch` | pelvis / spine / chest `[yaw (+left), pitch (+forward), roll (+right)]` in degrees |
| `hd` | head, same, in body space (not relative to the chest) |
| `R=`, `L=` `dict(...)` | `p` wrist from the shoulder in **arm lengths**; `e` which way the elbow points; `palm` palm normal; `flex` wrist; `c` finger curl 0..1 (or `[knuckle, tip]`); `idx` index finger (-1 points); `spread` |
| `fr=`, `fl=` `dict(...)` | `p=[x, lift, z]` ball of the foot, or `k=` ankle from the hip in **leg lengths** (kicks); `yaw`, `pitch` (+ heel up), `roll`, `toe`, `knee` |
| `spin=[pitch, yaw, roll]` | turns the whole figure about the pelvis |
| `W=`, `WL=` `dict(...)` | weapon direction of the right / left hand: `d=[x,y,z]`; `two=1` the left hand grips the same shaft at `lpos` metres from the right hand (negative = toward the butt) |
| `prop1..prop4` `dict(p=, r=, s=)` | a free object: place in body space, `[yaw,pitch,roll]`, scale (0 = gone) |

A misspelled word is an error at build time, not a silent nothing.

## Clip options

`limb` (`handR`, `handL`, `footR`, `footL`, `weapon`, `weaponTip`: what strikes; at contact it stays exactly where you
put it, everything else may be nudged out of the body), `expr` (`neutral`, `angry`, `shout`, `hurt`, `smirk`, `closed`),
`fade` (seconds of blend into the clip), `look` (0..1 head follows the opponent), `loop`, `plant` (feet stick to the floor).

`hold` — what is in the hands: `{'weaponR': 'knife', 'weaponL': ''}`, or changing: `[[0.0, {...}], [0.4, {...}]]`.
Names: vajra, kanabo, spear, stone_maul, feather_blade, fan, naginata, staff, jian, knife, pistol, rifle, bazooka,
keyboard, chair, coin (a stick stands in until `fighters/weapons/<name>.glb` exists). A hand you do not mention keeps the
fighter's usual thing. Worn things (HITMAN's knife, pistol, rifle, bazooka; RAIKEN's vajra; LINGYU's jian) show on the
body whenever no hand has them: move the hand to that place before the `hold` changes, so the draw is seen.

`props={'prop1': 'chair'}` — names what `prop1` is; key `prop1=dict(...)` in the poses.

`fan=[[0.0, 0.2, 0.2], [0.12, 1.0, 0.2]]` — SEIRAN only: from those seconds on, how open the right and left fan are (0..1);
opening snaps. Without it the fans are open, half folded while running.

LINGYU: when `prop1` is `jian`, the `weapon` / `weaponTip` points (trails, sparks) follow the sword.

`tail=[[0.0, 0, 0], [0.2, 40, 25]]` — a tail leans this way (yaw + to the fighter's left, pitch + up, degrees from its rest),
blending between the times; it still swings on top. For counterbalance.

`join=True` — the hands are meant to touch (prayer, a clasp): the collision pass and the test leave them alone.
Two-handed grips are recognised by themselves.

## What makes a clip good

- **Anticipation**: first move away from where you are going; the bigger the blow, the longer and lower.
- **Order**: feet push, hips turn, then chest, shoulder, hand, weapon. `attack()` staggers this for you if your poses
  actually move the hips and chest; an arm that moves alone looks like a puppet.
- **Weight over the planted foot**: shift the hips over it before the other leg leaves the floor.
- **Contact held for a moment**: a few frames at full extension (`active`), a shade past the target, then back.
- **Follow-through and settle**: the weapon carries on, the body catches it, comes home under the line it went out on,
  dips slightly past the stance.
- **Overlap**: nothing arrives everywhere at once; no two limbs mirror each other; nothing is perfectly still in a hold.
- **Keep limbs apart**: hands pass in front of the chest, not through it; a long weapon needs elbows out. The pass at run
  time moves elbows and hands a little; if the test still lists your clip, the pose is wrong: change the pose.
- Knees and elbows bend one way only. Feet go above the head only when the body tips with them.

## What the test says

`depth  clip  id  frame  part in part`. Limit 1.5 cm. Capsules are measured from each model's mesh, so a golem's forearm
is thick and a goblin's head is big: test with the real model (it does that for you). `frame` is in 60ths from the start
of the clip played at its own timing.
