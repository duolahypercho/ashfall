# blender -b -P region_gozan.py -- <out> <mode: tex|part|wire|tripo> [clip]   The head, collar and chest of GOZAN from the portrait camera: textured, one flat
# colour per part, with a wireframe, or the untouched Tripo model from the same camera.
import bpy, sys, os, math, numpy as np
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index("--") + 1:]; out, mode = a[:2]; clip = a[2] if len(a) > 2 else ""; here = os.path.dirname(os.path.abspath(__file__)); os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.join(here, "work", "gozan", "rigged.blend")); S = bpy.context.scene; ar = next(o for o in S.objects if o.type == "ARMATURE"); body = next(o for o in S.objects if o.type == "MESH")
low_h = None
if mode == "tripo":
    H = 0
    bpy.ops.wm.open_mainfile(filepath=os.path.join(here, "work", "gozan", "low.blend")); o = max((o for o in bpy.context.scene.objects if o.type == "MESH"), key=lambda o: len(o.data.vertices)); H = max(v.co.z for v in o.data.vertices)
    bpy.ops.wm.read_factory_settings(use_empty=True); S = bpy.context.scene; bpy.ops.import_scene.gltf(filepath=os.path.join(here, "..", "..", "..", "art", "tripo", "gozan.glb"))
    hi = next(o for o in S.objects if o.type == "MESH"); bpy.context.view_layer.objects.active = hi; hi.parent = None; hi.matrix_world = Matrix.Rotation(-math.pi / 2, 4, "Z") @ hi.matrix_world
    bpy.ops.object.select_all(action="DESELECT"); hi.select_set(True); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    co = np.empty(len(hi.data.vertices) * 3, np.float32); hi.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3); k = H / (co[:, 2].max() - co[:, 2].min()); feet = co[co[:, 2] < co[:, 2].min() + .03 / k]; mid = (feet.min(0) + feet.max(0)) / 2
    co = (co - [mid[0], mid[1], co[:, 2].min()]) * k; co[:, 1] += -.10; hi.data.vertices.foreach_set("co", co.ravel()); hi.data.update()
    for q in list(S.objects):
        if q is not hi: bpy.data.objects.remove(q)
    body = hi
elif clip:
    bpy.ops.import_scene.gltf(filepath=os.path.join(here, "..", "..", "anim", "library.glb"))
    for q in list(S.objects):
        if q not in (ar, body): bpy.data.objects.remove(q)
    act = next(x for x in bpy.data.actions if x.name.split(".")[0] == clip or x.name == clip); ar.animation_data_create(); ar.animation_data.action = act
    if len(act.slots): ar.animation_data.action_slot = act.slots[0]
    S.frame_set(int(act.frame_range[0]))
bpy.context.view_layer.update()
NAMES = ["original surface", "plate walls", "chamfers", "moss strands", "jaw block", "inner rock body", "limb cores", "bead backs", "mouth stone", "lids"]
COL = [(.75, .75, .75), (.9, .05, .05), (.95, .55, 0), (.1, .7, .1), (.6, 0, .8), (0, .25, .95), (0, .75, .8), (.45, .2, .05), (.02, .02, .02), (.95, .2, .6)]
if mode in ("part", "wire"):
    me = body.data; kind = np.zeros(len(me.polygons), np.int32)
    if "dbg" in me.attributes: me.attributes["dbg"].data.foreach_get("value", kind)
    me.materials.clear()
    for n_, c in zip(NAMES, COL):
        m = bpy.data.materials.new(n_); m.use_nodes = True; nt = m.node_tree; p = next(q for q in nt.nodes if q.type == "BSDF_PRINCIPLED"); p.inputs["Base Color"].default_value = (*c, 1); p.inputs["Roughness"].default_value = .9
        if mode == "wire":
            w = nt.nodes.new("ShaderNodeWireframe"); w.use_pixel_size = True; w.inputs[0].default_value = .7; mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; nt.links.new(w.outputs[0], mix.inputs[0]); mix.inputs[6].default_value = (*c, 1); mix.inputs[7].default_value = (0, 0, 0, 1); nt.links.new(mix.outputs[2], p.inputs["Base Color"])
        me.materials.append(m)
    me.polygons.foreach_set("material_index", kind)
    print("faces", {NAMES[i]: int((kind == i).sum()) for i in range(10)})
S.render.engine = "CYCLES"; S.cycles.samples = 24; S.cycles.use_denoising = False; S.cycles.device = "GPU"; S.view_settings.view_transform = "Standard"; pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
for d in pr.devices: d.use = True
w = bpy.data.worlds.new("w"); w.use_nodes = True; next(n for n in w.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.45, .42, .5, 1); S.world = w
l = bpy.data.objects.new("l", bpy.data.lights.new("l", "SUN")); l.data.energy = 3; l.rotation_euler = (1.0, 0, -.9); S.collection.objects.link(l)
c = bpy.data.objects.new("c", bpy.data.cameras.new("c")); c.data.type = "ORTHO"; S.collection.objects.link(c); S.camera = c; S.render.resolution_x = S.render.resolution_y = 900
head = ar.pose.bones["head"].head.copy() if mode != "tripo" else Vector((0, -.12, 2.22))
for name, d, t, scale in (("face", (-.85, -.95, .05), head + Vector((0, -.05, .06)), .9), ("chest", (-.6, -1, .08), head + Vector((-.1, 0, -.32)), 1.7), ("front", (0, -1, 0), head + Vector((0, 0, -.12)), 1.1)):
    d = Vector(d).normalized(); c.location = t + d * 4; c.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); c.data.ortho_scale = scale; S.render.filepath = os.path.join(out, name + ".png"); bpy.ops.render.render(write_still=True)
