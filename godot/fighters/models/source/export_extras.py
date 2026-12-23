# blender -b -P export_extras.py -- <id>    work/<id>/rigged.blend -> ../<id>/<id>.glb. Blender exports custom properties of POSE bones only, so tip, tie, stiff and travel are copied there first.
# Run it as the last step after rig_<id>.py, for every fighter.
import bpy, sys, os, json, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import haircards
fid = sys.argv[sys.argv.index("--") + 1]; here = os.path.dirname(os.path.abspath(__file__)); bpy.ops.wm.open_mainfile(filepath=os.path.join(here, "work", fid, "rigged.blend"))
S = bpy.context.scene; ar = next(o for o in S.objects if o.type == "ARMATURE"); n = 0
for b in ar.data.bones:
    for k in ("tip", "tie", "stiff", "travel"):
        if k in b: v = b[k]; ar.pose.bones[b.name][k] = list(v) if hasattr(v, "__len__") and not isinstance(v, str) else v; n += 1
for p in ar.pose.bones: p.rotation_mode = "QUATERNION"; p.rotation_quaternion = (1, 0, 0, 0); p.location = (0, 0, 0); p.scale = (1, 1, 1)
ob = [o for o in S.objects if o.type == "MESH" and any(m.type == "ARMATURE" for m in o.modifiers)]; out = os.path.join(here, "..", fid, fid + ".glb"); old = os.path.getsize(out) if os.path.exists(out) else 0
hair = haircards.build(ob[0], ar, fid) if fid in haircards.HAIR else None
if hair: ob.append(hair[0])
bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in ob + [ar]]
bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format="GLB", export_animations=False, export_extras=True, export_yup=True, export_all_influences=False, export_tangents=True, export_image_format="AUTO", export_def_bones=False)
if hair: haircards.flow_tangents(out, hair[1])
f = open(out, "rb"); f.seek(12); L = struct.unpack("<II", f.read(8))[0]; g = json.loads(f.read(L)); ex = [x for x in g["nodes"] if "extras" in x]
print("EXPORT", fid, "properties", n, "nodes with extras", len(ex), "tips", sum("tip" in x["extras"] for x in ex), "ties", sum("tie" in x["extras"] for x in ex), "stiff", sum("stiff" in x["extras"] for x in ex), "meshes", len(ob), "MB", round(old / 1e6, 1), "->", round(os.path.getsize(out) / 1e6, 1))
