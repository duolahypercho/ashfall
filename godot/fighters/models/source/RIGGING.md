# Rigging the ten fighters

The goal: clothes and hair move with the body, and characters and animation look realistic.
RAIKEN is finished and is the worked example. Read `stage1.py`, `fix_raiken.py`, `rig_raiken.py`, `mask_raiken.py`, `look.py`, `pose_check.py` in full first,
then `../../anim/source/rig.py` (BONES: names and hierarchy, rest rotations identity) and `../../anim/cloth.gd`, `../../anim/view.gd` (how the game uses them).

## Pipeline per fighter
1. `stage1.py` has been run for you (or is running: wait for `work/<id>/low.blend` and `*.npy`; log in `work/stage1-<id>.log`). Do not run it again unless its log shows a fault.
2. `fix_<id>.py`: only the repairs this model needs (unbaked texels, bad normals in touching folds, stray colours). Always write `*_fixed.npy`, also when nothing changed.
   Known faults of the generator: a fine woven or dotted pattern on smooth parts (hair, skin, bark, stone). Remove it there in base, normal and roughness without losing real detail.
3. `rig_<id>.py`: joints measured from THIS body, all BONES present, at most 4 influences, weights smooth over joints, no vertex without weight.
   Move code that is the same for everyone into `riglib.py` only if you are the first to need it; if the file exists, use it and add to it, never change what others rely on.
4. Everything that would hang or swing gets its own chain: bone names with the prefixes scarf cloth pants hair tail wing braid ribbon sleeve, last bone has the `tip` extra
   (Godot axes). Parts fused to the body in the model (skirt to trousers, hair to back, ribbons to skirt) must be cut loose, get an inner side, and the body below must be closed.
5. Face bones, children of `head`, not simulated: `face_jaw`, `face_browL/R`, `face_lidL/R` (upper lids), `face_mouthL/R` (corners). Small soft weights; moving them
   a few millimetres must give a believable angry, hurt and shouting face. Skip a bone the face cannot use and say so (a beak has a jaw but no corners).
   `L` is always the character's own left side.
6. `mask_<id>.py`: `<id>_mask.png`, 2K: R skin (also hide and leathery beast skin), G hair and fur, B eyes.
7. Export `../<id>/<id>.glb` (same settings and texture set as RAIKEN: base, ORM with occlusion in red, normal, emission where the body glows) and `work/<id>/rigged.blend`.

## Checks before you report
- `look.py` pictures of the bind pose against `art/tripo/<id>-view/` and `art/turnaround/<id>/`: nothing lost.
- `pose_check.py` with at least: guard, jab, uppercut, roundhouse, run, crouch, knockdown, win and "bend", from front, side and back, plus close-ups of
  both hands as fists, shoulders with arms up and down, hips and knees in a deep crouch. LOOK at every picture. Fix collapsing, spikes, cloth inside the body, fused parts.
- In the game: `python3 tools/lab.py "size=1200x1200 off=energy,particles,ui who=<id> tag=<id>" @lab/portrait.gd` from `godot/`. Report what is still wrong, plainly.

## Rules
- Work only in `fighters/models/<id>/`, `fighters/models/source/*_<id>.py`, `riglib.py`, `work/<id>/`. Never touch other fighters, `anim/`, `core/`, `src/`, `art/`.
- No downloads or installs. No generation services: Tripo and image calls cost money.
- Blender only headless, in your own process (`/Applications/Blender.app/Contents/MacOS/Blender -b -P script.py -- args`). Never use an open Blender window.
- Close every Godot window you open (`tools/lab.py` does it by itself). Stop only processes you started, by their process id.
- Temporary files in your own folder `work/<id>/tmp/`. Do not start other agents.

## Addition: how sheets hold together
The game ties neighbouring chains of one sheet so that a skirt does not split into strips. Put the extra `tie` on the FIRST bone of a chain: the name of the first bone of its
neighbour (string), e.g. clothA1.tie = "clothB1". Leave it out at an opening (front slit, back slit). A closed ring ties the last chain to the first. Hair masses side by side may be tied too.
Chains without any `tie` in the whole model fall back to RAIKEN layout, so any model with sheets must set it.
Extra `stiff` (0 loose .. 1 nearly rigid, default 0.3) on the first bone sets how firm the chain is. More than 26 letters: clothAA1 and so on. Keep the total under about 40 chains per fighter (CPU).

## Addition: hair strands, faces, imports
- `strands.py -- <id> [strength] [strand mm]` combs strands into hair and fur along each lock (needs the mask picture). Run it after fix and mask, before rig. RAIKEN uses `1.6 1.0`.
- `face_check.py -- work/<id>/rigged.blend work/<id>/face` shows neutral, angry, hurt, shouting and shut eyes. `rig_raiken.py` ("face") is the example. LOOK at the result.
- The mask must mark the WHOLE face as skin, lips and nostrils too, or they get an orange rim in the game.
- `tools/lab.py` now imports changed models by itself.

## Addition: real mouths
`facelib.py` opens closed lips along the lip line and builds a mouth cavity with teeth: `patches()` before the maps are saved, `cut_mouth()` while the mesh is a bmesh, `jaw_weight()` and
`lid_weight()` for the weights. `rig_raiken.py` shows every call (search facelib, fp, mtag). Measure lip line, its half width, lash line and opening of the eye from a straight front
picture first: a line 5 mm off ruins the expression. Closed mouths need it; a mouth that is already open (ENMA, JACKPOT) needs only a clean split and weights. Do not edit facelib.py
in ways that change RAIKEN; add parameters. Keep dark brows out of the lid weight. No smoothing on `mouth` points. All five faces of `face_check.py` must convince, from the front and the side.

## Addition: last step, always
`export_extras.py -- <id>` after every rig run. Blender drops custom properties of ordinary bones at export; this copies `tip`, `tie`, `stiff`, `travel` to the pose bones and writes the glb.

## Addition: hair ribbons
- `haircards.py` grows ribbons of fine strands along the sculpted locks (settings per fighter in `HAIR`: gap, length, width, lift, loose, past, droop, zones by height). `export_extras.py` calls it, so it stays the last step for every fighter; nothing else to run.
- The result is a second mesh `haircards` in the glb, skinned like the lock below it, drawn by `fighters/anim/hair.gdshader`, and the hair direction in the tangents of the body mesh (`hair_flow` in `model.gdshader`). It casts no shadow; the locks below do. Vertex colours are stored as sRGB.
- `strand_atlas.py` paints `fighters/models/hair/strands.png` (full, medium, thin, single hairs). KUROHA has feathers and gets no ribbons.
- Check: `lab/portrait.gd` with `who=<id>`; cost: `lab/hair_cost.gd` (ribbons on and off in turns).
