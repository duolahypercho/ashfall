# blender -b -P face_check.py -- <rigged.blend> <out.png folder> [width m]   Neutral, angry, hurt, shouting, eyes shut: front and three-quarter close-ups of the face bones.
import bpy, sys, os, math, numpy as np
from mathutils import Vector, Quaternion
a = sys.argv[sys.argv.index("--") + 1:]; f, out = a[:2]; os.makedirs(out, exist_ok=True); bpy.ops.wm.open_mainfile(filepath=f); S = bpy.context.scene
ar = next(o for o in S.objects if o.type == "ARMATURE"); body = next(o for o in S.objects if o.type == "MESH"); PB = ar.pose.bones; top = max(v.co.z for v in body.data.vertices); u = float(PB["head"].head.z) / 1.485; width = float(a[2]) if len(a) > 2 else .26 * u
S.render.engine = "CYCLES"; S.cycles.samples = 32; S.cycles.use_denoising = False; S.cycles.device = "GPU"; S.view_settings.view_transform = "Standard"; pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
for d in pr.devices: d.use = True
w = bpy.data.worlds.new("w"); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.7, .7, .74, 1); S.world = w
l = bpy.data.objects.new("l", bpy.data.lights.new("l", "SUN")); l.data.energy = 2; l.rotation_euler = (.9, .2, -.5); S.collection.objects.link(l)
c = bpy.data.objects.new("c", bpy.data.cameras.new("c")); c.data.type = "ORTHO"; c.data.ortho_scale = width; S.collection.objects.link(c); S.camera = c; S.render.resolution_x = S.render.resolution_y = 560
E = {"neutral": {}, "angry": dict(brow=(-.0035, -8), lid=-.001, jaw=1.5, mouth=(-.002, .000)), "hurt": dict(brow=(.003, 8), lid=-.0055, jaw=9, mouth=(-.002, .003)), "shout": dict(brow=(-.003, -8), lid=.001, jaw=19, mouth=(.002, .001)), "shut": dict(lid=-.0095)}
ey = [PB[n].head for n in ("face_lidL", "face_mouthL", "face_jaw") if n in PB]; tgt = Vector((0, 0, sum(p.z for p in ey[:2]) / max(len(ey[:2]), 1)))
def mv(n, x=0, z=0, rot=0, axis=(1, 0, 0), out=0):                      # x to his left, z up (metres), degrees
    if n in PB: PB[n].rotation_mode = "QUATERNION"; PB[n].location = (x * u, z * u, out * u); PB[n].rotation_quaternion = Quaternion(axis, math.radians(rot))
for i, (nm, e) in enumerate(E.items()):
    for s, sg in (("L", 1), ("R", -1)):
        b = e.get("brow", (0, 0)); mv("face_brow" + s, 0, b[0], b[1] * sg * -1, (0, 0, 1)); mv("face_lid" + s, 0, e.get("lid", 0), 0, (1, 0, 0), max(0, -e.get("lid", 0)) * .2); m = e.get("mouth", (0, 0)); mv("face_mouth" + s, m[1] * sg, m[0])
    mv("face_jaw", 0, 0, e.get("jaw", 0))
    for v, d in (("front", (0, -1, 0)), ("q", (.7, -1, .05))):
        d = Vector(d).normalized(); c.location = tgt + d * 3; c.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); S.render.filepath = os.path.join(out, "face-%d-%s-%s.png" % (i, nm, v)); bpy.ops.render.render(write_still=True)
