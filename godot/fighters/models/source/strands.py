# blender -b -P strands.py -- <id> [strength 1.0] [strand mm 0.9]
# Combs fine strands into the hair and fur of a fighter: colour, roughness and normal map. Strands follow each lock: its long axis is the direction in which the
# surface bends least. Needs work/<id>/low.blend, *_fixed.npy and <id>_mask.png (G = hair). Run after fix and mask, before rig. Running it again starts from the uncombed maps.
import bpy, sys, os, json, numpy as np
a = sys.argv[sys.argv.index("--") + 1:]; fid = a[0]; power = float(a[1]) if len(a) > 1 else 1.0; mm = float(a[2]) if len(a) > 2 else 0.9
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, "work", fid, ""); note = W + "combed.json"; names = ("base_fixed", "rm_fixed", "normal_fixed"); f = lambda n: W + n + ".npy"
done = json.load(open(note)) if os.path.exists(note) else {}
for n in names:
    if done.get(n) != os.path.getmtime(f(n)): np.save(f(n + "_plain"), np.load(f(n)))       # fresh from fix_<id>.py
base, rm, nrm = [np.load(f(n + "_plain")).astype(np.float32) for n in names]; P = np.load(f("pos")).astype(np.float32); R = P.shape[0]
bpy.ops.wm.open_mainfile(filepath=W + "low.blend"); ob = next(o for o in bpy.context.scene.objects if o.type == "MESH"); me = ob.data; n = len(me.vertices)
im = bpy.data.images.load(os.path.join(here, "..", fid, fid + "_mask.png")); im.colorspace_settings.name = "Non-Color"; r = im.size[0]; px = np.empty(r * r * 4, np.float32); im.pixels.foreach_get(px); G = px.reshape(r, r, 4)[..., 1].repeat(R // r, 0).repeat(R // r, 1)
co = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3); N = np.empty(n * 3, np.float32); me.vertices.foreach_get("normal", N); N = N.reshape(-1, 3)
e = np.empty(len(me.edges) * 2, np.int32); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2); d = co[e[:, 1]] - co[e[:, 0]]; L = np.linalg.norm(d, axis=1) + 1e-9; dN = (N[e[:, 1]] - N[e[:, 0]])
b = dN / L[:, None]; C = (b[:, :, None] * b[:, None, :]) * L[:, None, None]; T = np.zeros((n, 3, 3), np.float64); np.add.at(T, e[:, 0], C); np.add.at(T, e[:, 1], C); deg = np.maximum(np.bincount(e.ravel(), minlength=n), 1)[:, None, None]
for _ in range(14):                                              # along the surface only, so neighbouring locks do not mix
    q = np.zeros_like(T); np.add.at(q, e[:, 0], T[e[:, 1]]); np.add.at(q, e[:, 1], T[e[:, 0]]); T = .4 * T + .6 * q / deg
big = np.trace(T, axis1=1, axis2=2)[:, None, None] * 10 + 1; T += N[:, :, None] * N[:, None, :] * big; flow = np.linalg.eigh(T)[1][:, :, 0].astype(np.float32)
flow -= N * (flow * N).sum(1, keepdims=True); flow /= np.linalg.norm(flow, axis=1, keepdims=True) + 1e-9
head = np.array([0, 0, co[:, 2].max() * .88]); ref = co - head; ref /= np.linalg.norm(ref, axis=1, keepdims=True) + 1e-9; ref[:, 2] -= .6; flow *= np.where((flow * ref).sum(1) < 0, -1, 1)[:, None]
at = me.attributes.new("flow", "FLOAT_VECTOR", "POINT"); at.data.foreach_set("vector", flow.ravel())
S = bpy.context.scene; S.render.engine = "CYCLES"; S.cycles.samples = 1; S.cycles.device = "CPU"; S.render.bake.margin = 4; m = bpy.data.materials.new("f"); m.use_nodes = True; nt = m.node_tree; me.materials.clear(); me.materials.append(m)
o = next(x for x in nt.nodes if x.type == "OUTPUT_MATERIAL"); em = nt.nodes.new("ShaderNodeEmission"); an = nt.nodes.new("ShaderNodeAttribute"); an.attribute_name = "flow"; nt.links.new(an.outputs["Vector"], em.inputs[0]); nt.links.new(em.outputs[0], o.inputs[0])
t = nt.nodes.new("ShaderNodeTexImage"); fi = bpy.data.images.new("flow", R // 2, R // 2, float_buffer=True, alpha=False); fi.colorspace_settings.name = "Non-Color"; t.image = fi; nt.nodes.active = t
bpy.ops.object.select_all(action="DESELECT"); ob.hide_set(False); ob.select_set(True); bpy.context.view_layer.objects.active = ob; bpy.ops.object.bake(type="EMIT", use_selected_to_active=False)
F = np.empty((R // 2) ** 2 * 4, np.float32); fi.pixels.foreach_get(F); F = F.reshape(R // 2, R // 2, 4)[..., :3].repeat(2, 0).repeat(2, 1)
ok = np.abs(P).sum(2) > 1e-6; hair = ok & (G > .02); p = P[hair]; fl = F[hair]; fl /= np.linalg.norm(fl, axis=1, keepdims=True) + 1e-6
def h3(i): i = i.astype(np.int64) & 0xffffffff; v = (i[:, 0] * 73856093 ^ i[:, 1] * 19349663 ^ i[:, 2] * 83492791) & 0xffffffff; v = ((v ^ (v >> 13)) * 1274126177) & 0xffffffff; return ((v ^ (v >> 16)) & 0xffff).astype(np.float32) / 65535
def noise(q):
    i = np.floor(q); g = q - i; g = g * g * (3 - 2 * g); r = 0
    for c in np.ndindex(2, 2, 2): w = np.prod(np.where(np.array(c), g, 1 - g), 1); r = r + w * h3(i + np.array(c))
    return r
def streak(cell, half, k):                                      # noise averaged along the lock
    r = np.zeros(len(p), np.float32)
    for lo in range(0, len(p), 400000):
        q, u = p[lo:lo + 400000], fl[lo:lo + 400000]
        for s in np.linspace(-half, half, k): r[lo:lo + 400000] += noise((q + u * s) / cell)
    r -= r.mean(); return r / (r.std() + 1e-6)
fine = streak(mm * .001, .012, 17); wide = streak(mm * .0034, .030, 13); hh = np.zeros((R, R), np.float32); amt = G[hair]; hh[hair] = .7 * fine + .5 * wide
size = np.linalg.norm(np.roll(P, -1, 1) - np.roll(P, 1, 1), axis=2) / 2; size = np.where(hair & (size < .003) & (size > 5e-5), size, 1e9); hgt = np.zeros((R, R), np.float32); hgt[hair] = (.7 * fine + .9 * wide) * mm * .00016 * power * amt
gx = (np.roll(hgt, -1, 1) - np.roll(hgt, 1, 1)) / 2 / size; gy = (np.roll(hgt, -1, 0) - np.roll(hgt, 1, 0)) / 2 / size; edge = ~(np.roll(hair, 1, 0) & np.roll(hair, -1, 0) & np.roll(hair, 1, 1) & np.roll(hair, -1, 1)); gx[edge] = gy[edge] = 0
v = nrm[hair] * 2 - 1; v[:, 0] -= np.clip(gx[hair], -.7, .7); v[:, 1] -= np.clip(gy[hair], -.7, .7); v /= np.linalg.norm(v, axis=1, keepdims=True); nrm[hair] = v * .5 + .5
base[hair] *= np.clip(1 + power * amt * (.13 * fine + .10 * wide), .45, 1.6)[:, None]; rm[hair, 0] = np.clip(rm[hair, 0] - .05 * power * amt * fine, .2, 1)
for nme, arr in zip(names, (base, rm, nrm)): np.save(f(nme), arr.astype(np.float16)); done[nme] = os.path.getmtime(f(nme))
json.dump(done, open(note, "w")); print("combed", int(hair.sum()), "texels; slope", round(float(np.abs(gx[hair]).mean()), 3), "texel mm", round(float(np.median(size[hair])) * 1000, 2))
