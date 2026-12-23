# Moves, weapons and ultimates: every fighter fights in their own way

The goal: each fighter's normals use their weapon, each ultimate is a different scene, movement looks real, hands and legs never pass through each other or the body. This file is the contract between rules (`game/`), animation (`fighters/anim/`), weapons (`fighters/weapons/`) and effects (`vfx/`). Names and clip lengths here are fixed; change them here first if you must.

## 1. Rules for all of it

- Weight first: anticipation, contact, follow-through, settle. Feet push the body; hips lead, then chest, shoulder, hand, weapon. No pose is held perfectly still.
- A weapon is carried by a real grip through the whole clip. A switch (knife to rifle) is seen: the hand goes to the holster, sling or belt.
- No limb crosses another limb or the own body deeper than 1.5 cm; no weapon passes through the own head, trunk or thigh. `fighters/anim/self_test.gd` measures it on the ten real models.
- Knees and elbows bend one way only, twist stays inside human range (creatures: inside what their model shows).
- Frame data stays as in `game/roster.gd` unless this file gives a reason. The hit lands on `startup`, always.
- Two fighters never share a clip for: jab, cross, heavy, uppercut, airSpike, any `ult*`.

## 2. Files

- `fighters/anim/source/moves/<id>.py` -> `fighters/anim/moves/<id>.glb` + `<id>.json`. One file per fighter, built alone, so animators never touch the same file. Loaded after `library.glb`; a clip here replaces the older one of the same name.
- Clip metadata gets two new optional fields:
  - `hold`: which models are in the hands during the clip, `{ "weaponR": "knife", "weaponL": "" }`; may change inside a clip: `[[0.0, {...}], [0.4, {...}]]` (seconds).
  - `props`: free objects moved by the clip itself, `{ "prop1": "chair" }`. The rig has four extra bones `prop1..prop4` directly under `root`; the animator keys them like any bone. Scale 0 = not there.
- Close and far versions of a light: when the gap is under 1.25 m the rules play `jabC` / `crossC` if the fighter has them, else `jab` / `cross`.

## 3. Normals

J J = jab, cross. K = roundhouse. L = heavy. S+K = sweep, S+L = uppercut (launcher), forward+K = axekick, in the air J / K / L.

| id | in the hands | J J | K, S+K, forward+K | L | S+L | air L |
|---|---|---|---|---|---|---|
| raiken | fists; `vajra` (golden two-ended thunderbolt, hangs at the belt) | snapping boxer jab, body hook | shin kick, spinning sweep, axe kick | vajra stab with the whole hip behind it, lightning runs along it | vajra rising cut | vajra driven straight down |
| enma | `kanabo` in one hand | close: horn butt, then knee. far: club butt poke, backhand | stamp kick, low club drag, overhead stomp | two-handed club swing from the floor up over the shoulder | golf swing | club dropped with the full weight |
| gozan | bare stone hands; `stone_maul` grows out of the ground for heavies | open palm shove, forearm chop | short stomp kick, ground slap that ripples, belly drop | pulls the maul from the ground and swings it | both palms scoop upward | falls as a boulder, fists together |
| kuroha | `feather_blade` between the claws, one per hand | two quick reverse-grip slashes, wing hides the second | talon kick, wing sweep, talon drop | spins with both wings open, blades out | wing beat lifts both, blades rising | folds the wings and dives |
| seiran | `fan` in each hand | folded fan taps like a dagger, second fan snaps open as a cut | high crescent kick, low fan turn, heel drop | both fans in one figure of eight | rising spiral with open fans | rides an open fan down, then stabs |
| hisame | `naginata` | close: shaft end to the ribs, then shaft push. far: two thrusts | front kick over the shaft, low reap with the blade, vertical cut | full circle cut, the coat follows | blade rises from behind the hip | falls behind the point |
| wukong | `staff` | close: staff end to the chin, tail slap. far: long thrust, roll along the neck into a second thrust | vaults on the staff to kick, low staff sweep, monkey stomp | staff spun behind the back and slammed | climbs the staff and kicks upward | staff between the legs, drops like a stake |
| lingyu | open palms; `jian` (jade sword that floats beside her and follows two fingers) | two soft palms with the breath behind them | crescent kick in the skirt opening, floating sword skims the floor, heel drop | two fingers point, the sword flies through and returns to her side | sword and palm rise together | sword first, she lands on its line |
| hitman | `knife` (chest sheath), `pistol` (hip), `rifle` (sling), `bazooka` (back) | close: knife slash, knife stab in reverse grip. far: muzzle thrust, stock swing | low kick to the knee, leg sweep, elbow drop | stock smash, then one point-blank pistol shot | knife from the hip to the chin | knee drop with the knife |
| jackpot | small claws; `keyboard`, `chair` (gaming chair), `coin` | close: rapid slaps, bite. far: keyboard swing, keyboard swing back | spinning kick that nearly topples him, slides on his seat, jumps off the chair | swings the chair | headbutt from a crouch, arms thrown up | belly flop |

JACKPOT is an original goblin streamer. Big streamer habits are welcome: leans into an invisible screen, slams the desk, spins in the chair, both hands on the head in disbelief, talks without a pause, paces, points at the chat. No real person's face, voice, name, logo or catchphrase.

## 4. Ultimates

Same price (3 bars), same total damage as now, same defence for all: the entry (`ultIn`) can be guarded or sidestepped; cancelled from a combo it cannot. LONG (about 5.5 s) only when it ends the round; SHORT (about 2.5 s) plays the parts marked S. Every part is one clip of exactly the given length in ticks (60 per second) and one `super:beat { f, ult, beat, i, pos }` at its start, `beat` = the part's name. `*` = a strike lands at that tick of the part. Victims use the shared reactions.

**raiken, TENRAI.** `ultIn` 12 S: gone in a flash, shoulder into the chest *12. `ult1` 72: seven crossing lightning dashes *8 *17 *26 *35 *44 *53 *62, he is only solid at each contact. `ult2` 40 S: uppercut with the vajra *10, victim hangs at 3.4 m. `ult3` 56 S: stands under them, raises the vajra, the sky answers with one huge bolt *38. `ultEnd` 40 S: turns away, vajra back to the belt. Map: glassed crater, the torii is struck and burns.

**enma, JIGOKU.** `ultIn` 14 S: charge, hand around the throat *14. `ult1` 60: lifts, two headbutts *22 *40, laughs. `ult2` 44: throws the victim up, plants the feet. `ult3` 48 S: two-handed club swing meets the falling body *30, it goes up. `ult4` 50 S: leaps after it, club over the head, drives it into the ground *38. `ultEnd` 44 S: rests the club on the shoulder in the fire. Map: lava ring, the lane stays split.

**gozan, DAISANGO.** `ultIn` 16 S: ground slap, two stone hands hold the feet *16. `ult1` 56: two walls (`stone_wall`) rise and clap together *40. `ult2` 60 S: tears a pillar out of the ground, turns once with it *44, victim flies up. `ult3` 54 S: catches the victim's fall with a slab dropped on top *40. `ultEnd` 50 S: sits down on the slab, moss grows. Map: standing slabs remain.

**kuroha, YAMIYO.** `ultIn` 12 S: the light goes, only two violet eyes, first cut *12. `ult1` 66: six cuts from six sides *8 *18 *28 *38 *48 *58, a feather clone at each. `ult2` 46 S: talons close on the shoulders *10, wings beat, up to 4.6 m. `ult3` 34 S: spinning head-first drop *30. `ultEnd` 44 S: lands on one foot, feathers settle. Map: feather blades stay stuck in the ground.

**seiran, TENPU.** `ultIn` 14 S: gust and fan snap *14. `ult1` 70 S: the dance, a tornado grows around the victim and lifts it and every loose stone *14 *28 *42 *56. `ult2` 52: she runs up the wind and cuts from above with both fans *16 *34. `ult3` 42 S: both fans close with one clap, the air collapses on the victim *26. `ultEnd` 46 S: opens one fan before the face. Map: a spiral is carved into the soil, light ruins are gone.

**hisame, ZETTAI.** `ultIn` 14 S: one step and the shaft against the throat *14. `ult1` 80: breath, snow, the picture nearly stops, HISAME walks past the victim without looking. `ult2` 40 S: one cut, too fast to see; nothing happens. `ult3` 46 S: blade is wiped, the ice around the victim bursts *24 with nearly all of the damage. `ultEnd` 40 S: plants the naginata. Map: the lane is ice for the rest of the round.

**wukong, SEITEN.** `ultIn` 14 S: staff trips the victim *14. `ult1` 72: blows on a hair, four clones play ball with the victim *10 *24 *38 *52 *64. `ult2` 40 S: the staff grows and lifts the victim on its end *12, up to 4 m. `ult3` 56 S: the staff is now a pillar, he swings it down with the whole body *40. `ultEnd` 46 S: sits on the staff, scratches, eats a peach. Map: a trench as long as the staff.

**lingyu, HOUOU.** `ultIn` 14 S: palm on the breastbone *14. `ult1` 64: circles, the jade orbs orbit, five touches on five points *10 *22 *34 *46 *58. `ult2` 60 S: twelve jade swords hang in a ring above, then fall in order *30 *36 *42 *48. `ult3` 44 S: one finger, the victim is thrown *22. `ultEnd` 46 S: the sword returns to her side. Map: jade shards and a lotus pattern in the soil.

**hitman, SHUEN.** `ultIn` 12 S: slides in low, knife *12. `ult1` 48: three knife cuts *10 *22 *36, sheath. `ult2` 44 S: kick that throws the victim up *10, pistol drawn, three shots at the falling body *22 *29 *36. `ult3` 58: rifle from the sling, a full magazine *14 *22 *30 *38 *46, drops it on the sling. `ult4` 52 S: bazooka from the back, one shot *34, he already turns away. `ultEnd` 44 S: straightens the tie, the fire is behind him. Map: blast crater, burning ruins.

**jackpot, ALLIN.** `ultIn` 14 S: rolls in on the chair *14. `ult1` 64: spins in the chair, feet out *10 *20 *30 *40 *50, falls off it dizzy. `ult2` 50: keyboard over the head *20 *36, keys fly. `ult3` 56 S: slams the desk again and again *12 *24 *36, both hands on the head. `ult4` 60 S: the slot machine shows three sevens, falls out of the sky on the victim *42, coins everywhere. `ultEnd` 50 S: runs in a circle, arms up. Map: coin drifts, the broken machine stays.

As built in `game/` (`ultdata.gd` holds the table and the clip fallbacks):
- Both cuts begin with a 36-tick charge before `ultIn` (clip `ultCharge`, beat `charge`, `i` = -1). It is the answer window of section 5. So SHORT runs 2.9 to 3.6 s and LONG 4.0 to 5.5 s of ticks, plus hitstop.
- Props and effects arrive as `ult:fx` events and the final mark as `ult:fx` name `map` (see `core/events.gd`). Beat names are the part names; the old `rush`, `launch`, `slam`, `finish` beats are gone.
- Where a fighter walks around or past the other (HISAME, LINGYU, JACKPOT) the rules give a depth offset to the picture only.
- A view should offer `has_clip(name) -> bool`, true for its own `<id>/<name>` clips too. Without it only the names in `view.clips` are asked for, and everything else plays the fallback.

## 5. Both at once

When one fighter starts an ultimate and the other also has 3 bars, stands on the ground and is free, pressing the ultimate before the rush begins answers it: `cine` becomes the double ultimate.

| part | ticks | what happens |
|---|---|---|
| `dualCharge` | 40 | both charge, camera between them |
| `dualMeet` | 12 | both ultIn clips at once, they meet in the middle |
| `dualLock` | 130 | the powers push; presses decide, as in the beam clash (same counting, same HUD meter) |
| `dualBreak` | 50 | light grows out of the meeting point; the world cracks like glass; `stage:break { pos, from, to, dur }` at its start |
| `dualFall` | 70 | white; `stage:enter { stage }`; both fall through the dark with the pieces of the old arena |
| `dualLand` | 40 | both land in the new place, fight goes on |

The loser of the lock takes 35 % of a full ultimate, the winner 12 %, a tie 22 % each. Nobody is knocked out by it (health stops at 1). The computer answers by difficulty. The next double ultimate leads back to the first arena with all its damage. A new match starts in the first arena.
Shared clips: `dualCharge`, `dualLock` (leaning into it, feet sliding), `dualFall`, `dualLand`; a fighter may have an own one.

As built: "free" means idle, walking, crouching, blocking, charging, landing or dashing. `super:beat` of these parts carries `ult = "dual"` and `f` = whoever started. `dualMeet` plays each fighter's `ultIn`. Also sent: `dual:start`, `dual:result`.
