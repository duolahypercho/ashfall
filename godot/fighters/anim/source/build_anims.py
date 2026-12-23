# Builds the shared animation library (library.glb + library.json + rig.blend). Headless only:
#   /Applications/Blender.app/Contents/MacOS/Blender -b -P godot/fighters/anim/source/build_anims.py
# One fighter's own moves are built by build_moves.py, in seconds.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
from bake import *
import variants

library, exports = bake(variants.all_sets())
write_json(os.path.join(OUT, 'library.json'), library)

# ---- stick stand-ins and the .blend ---------------------------------------------------------------------------------
sticks = []
for n, back, front in (('weaponR', -0.7, 1.35), ('weaponL', -0.05, 0.35)):
    md = bpy.data.meshes.new('stick_' + n)
    r = 0.014
    a, b = REST[IDX[n]] + V(0, 0, back), REST[IDX[n]] + V(0, 0, front)
    co = [bl(p + V(dx, dy, 0)) for p in (a, b) for dx, dy in ((-r, -r), (r, -r), (r, r), (-r, r))]
    md.from_pydata(co, [], [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]])
    ob = bpy.data.objects.new('stick_' + n, md)
    scene.collection.objects.link(ob)
    ob.vertex_groups.new(name=n).add(list(range(8)), 1.0, 'REPLACE')
    ob.parent = deform
    ob.modifiers.new('Armature', 'ARMATURE').object = deform
    sticks.append(ob)

export(os.path.join(OUT, 'library.glb'), (deform, body), exports)
for tr in deform.animation_data.nla_tracks: tr.mute = True
control.animation_data_create()
idle = bpy.data.actions['rig|idle']
control.animation_data.action = idle
control.animation_data.action_slot = idle.slots[0]
control.hide_render = True
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, 'rig.blend'), compress=True)
print('clips %d  verts %d  bones %d  %.0f s' % (len(library), len(m.co), len(NAMES), time.time() - T0))
