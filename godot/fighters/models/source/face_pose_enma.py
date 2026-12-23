# blender -b -P face_pose_enma.py -- <id> <out> [views]   The faces of face.gd (its LOOKS, this fighter's strengths, the lids' own travel): neutral, angry, hurt, shout, shut.
import bpy, sys, os, math
from mathutils import Vector, Quaternion
a = sys.argv[sys.argv.index("--") + 1:]; fid, out = a[:2]; here = os.path.dirname(os.path.abspath(__file__)); os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.join(here, "work", fid, "rigged.blend")); S = bpy.context.scene; ar = next(o for o in S.objects if o.type == "ARMATURE"); P = ar.pose.bones
JAW, BROW, LID, MOUTH = {"enma": (1.6, 1.3, .8, 1.3), "gozan": (.8, .7, .7, .5)}[fid]
LOOKS = {"neutral": [0, 0, 0, 0, 0, 0], "angry": [1.5, -.0035, 8, .11, -.002, 0], "hurt": [9, .003, -8, .58, -.002, .003], "shout": [19, -.003, 8, -.11, .002, .001], "shut": [6, 0, -2, 1, -.001, 0]}
S.render.engine = "CYCLES"; S.cycles.samples = 24; S.cycles.use_denoising = False; S.cycles.device = "GPU"; S.view_settings.view_transform = "Standard"; pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
for d in pr.devices: d.use = True
w = bpy.data.worlds.new("w"); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.7, .7, .74, 1); S.world = w
l = bpy.data.objects.new("l", bpy.data.lights.new("l", "SUN")); l.data.energy = 2; l.rotation_euler = (.9, .2, -.5); S.collection.objects.link(l)
c = bpy.data.objects.new("c", bpy.data.cameras.new("c")); c.data.type = "ORTHO"; S.collection.objects.link(c); S.camera = c; S.render.resolution_x = S.render.resolution_y = 500
z = (P["face_lidL"].head.z + P["face_mouthL"].head.z) / 2; c.data.ortho_scale = .42 if fid == "enma" else .5
for i, (nm, e) in enumerate(LOOKS.items()):
    jaw, lift, tilt, lid, up, wide = e
    for p in P: p.rotation_mode = "QUATERNION"; p.location = (0, 0, 0); p.rotation_quaternion = (1, 0, 0, 0)
    P["face_jaw"].rotation_quaternion = Quaternion((1, 0, 0), math.radians(jaw * JAW))          # bones point up: x = his left, y = up, z = forward, like body space
    for s, sg in (("L", 1), ("R", -1)):
        P["face_brow" + s].location = (0, lift * BROW, 0); P["face_brow" + s].rotation_quaternion = Quaternion((0, 0, 1), math.radians(tilt * BROW * sg))
        way = ar.data.bones["face_lid" + s].get("travel", .0095 * LID); P["face_lid" + s].location = (0, -way * lid, way * .2 * max(0, lid))
        P["face_mouth" + s].location = (wide * sg * MOUTH, up * MOUTH, 0)
    for v, d in (("front", (0, -1, 0)), ("q", (.7, -1, .05))):
        d = Vector(d).normalized(); c.location = Vector((0, -.1, z)) + d * 3; c.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); S.render.filepath = os.path.join(out, "%d-%s-%s.png" % (i, nm, v)); bpy.ops.render.render(write_still=True)
