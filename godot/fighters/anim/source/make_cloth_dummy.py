# A test model with the extra bones of a finished character: the mannequin plus two scarf tails (two chains each), a coat
# skirt of eight chains, pants flaps and two hair strands, with ribbon meshes. Writes ../cloth_dummy.glb.
#   /Applications/Blender.app/Contents/MacOS/Blender -b -P godot/fighters/anim/source/make_cloth_dummy.py
import bpy, sys, os, math
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import mannequin
from rig import BONES, IDX, NAMES, V


def bl(v): return Vector((v[0], -v[2], v[1]))


chains = {}          # name -> (base bone, [joint positions..., tip])
for letter, x in (('A', -0.10), ('B', -0.045), ('C', 0.045), ('D', 0.10)):
    pts = [V(x + (x * 0.25) * j / 5, 1.40 - 0.13 * j * (0.98 if j else 0), -0.125 - 0.02 * min(j, 2)) for j in range(6)]
    chains['scarf' + letter] = ('chest', pts)
for k, letter in enumerate('ABCDEFGH'):
    a = math.radians(22.5 + 45 * k)
    pts = [V(math.sin(a) * rx, y, math.cos(a) * rz) for rx, rz, y in ((0.150, 0.122, 0.975), (0.185, 0.160, 0.76), (0.215, 0.190, 0.55))]
    chains['cloth' + letter] = ('hips', pts)
for s, S in (('L', 1), ('R', -1)):
    chains['pants' + s] = ('shin' + s, [V(S * 0.135, 0.40, -0.055), V(S * 0.138, 0.30, -0.075)])
    chains['hair' + s] = ('head', [V(S * 0.05, 1.70, -0.08), V(S * 0.07, 1.66, -0.17), V(S * 0.085, 1.58, -0.21)])

# -- forty: a heavy case, 40 chains with `tie` and `stiff` extras and two-letter names (CPU tests)
forty = 'forty' in sys.argv
if forty:
    for i in range(24):
        a = math.radians(15 * i)
        chains['ribbonA' + chr(65 + i)] = ('hips', [V(math.sin(a) * rx, y, math.cos(a) * rz) for rx, rz, y in ((0.165, 0.14, 1.0), (0.21, 0.19, 0.78), (0.24, 0.22, 0.58))])

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
data = bpy.data.armatures.new('Armature')
arm = bpy.data.objects.new('Armature', data)
scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='EDIT')
made = {}


def bone(n, parent, pos):
    b = data.edit_bones.new(n)
    b.head = bl(pos); b.tail = bl(pos) + Vector((0, 0, 0.03)); b.roll = 0
    if parent: b.parent = made[parent]
    made[n] = b


for n, p, pos in BONES: bone(n, p, pos)
for name, (base, pts) in chains.items():
    parent = base
    for j, pos in enumerate(pts[:-1]):
        bone(name + str(j + 1), parent, pos)
        parent = name + str(j + 1)
bpy.ops.object.mode_set(mode='OBJECT')
for name, (base, pts) in chains.items():
    d = pts[-1] - pts[-2]
    data.bones[name + str(len(pts) - 1)]['tip'] = [d.x, d.y, d.z]          # Godot axes = body axes
if forty:
    ties = {'scarfA': 'scarfB', 'scarfC': 'scarfD'}
    for i, l in enumerate('ABCDEFGH'):
        if l != 'D': ties['cloth' + l] = 'cloth' + 'ABCDEFGH'[(i + 1) % 8]
    for i in range(24): ties['ribbonA' + chr(65 + i)] = 'ribbonA' + chr(65 + (i + 1) % 24)
    for a, b in ties.items(): data.bones[a + '1']['tie'] = b + '1'
    data.bones['hairL1']['stiff'] = 0.8

m = mannequin.build()
base_faces = len(m.faces)


def ribbon(names, widths=None, closed=False):
    """A sheet between neighbouring chains; a single chain becomes a narrow strip."""
    pairs = []
    if len(names) == 1:
        pairs = [(names[0], None)]
    else:
        pairs = [(names[i], names[i + 1]) for i in range(len(names) - 1)]
        if closed: pairs.append((names[-1], names[0]))
    for a, b in pairs:
        base, pa = chains[a]
        pb = chains[b][1] if b else [p + V(0.04 if p.x >= 0 else -0.04, 0, 0) for p in pa]
        start = len(m.co)
        n = len(pa)
        for j in range(n):
            for chain, pos in ((a, pa[j]), (b if b else a, pb[j])):
                m.co.append(pos)
                if j == 0: w = {chain + '1': 1.0}
                elif j == n - 1: w = {chain + str(n - 1): 1.0}
                else: w = {chain + str(j): 0.5, chain + str(j + 1): 0.5}
                m.weights.append(w)
        for j in range(n - 1):
            q = [start + j * 2, start + j * 2 + 1, start + j * 2 + 3, start + j * 2 + 2]
            m.faces.append(q); m.mats.append(3 if a.startswith('scarf') else 2 if a.startswith('cloth') else 1 if a.startswith('pants') else 4)


ribbon(['scarfA', 'scarfB']); ribbon(['scarfC', 'scarfD'])
ribbon(['cloth' + l for l in 'ABCDEFGH'], closed=True)
for s in 'LR':
    ribbon(['pants' + s]); ribbon(['hair' + s])

mesh = bpy.data.meshes.new('Dummy')
mesh.from_pydata([bl(c) for c in m.co], [], m.faces)
for name, col in (('suit', (0.05, 0.08, 0.22, 1)), ('skin', (0.55, 0.30, 0.19, 1)), ('coat', (0.02, 0.025, 0.07, 1)), ('scarf', (0.01, 0.30, 0.42, 1)), ('hair', (0.45, 0.47, 0.52, 1))):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    bsdf.inputs['Base Color'].default_value = col
    bsdf.inputs['Roughness'].default_value = 0.7
    mat.use_backface_culling = False
    mesh.materials.append(mat)
for poly, mi in zip(mesh.polygons, m.mats):
    poly.material_index = mi; poly.use_smooth = True
body = bpy.data.objects.new('Dummy', mesh)
scene.collection.objects.link(body)
groups = {b.name: body.vertex_groups.new(name=b.name) for b in data.bones}
for i, w in enumerate(m.weights):
    for b, v in w.items():
        if v > 0.001: groups[b].add([i], v, 'REPLACE')
body.parent = arm
body.modifiers.new('Armature', 'ARMATURE').object = arm
# the exporter takes the POSE bones' custom properties as node extras (data bones' are not written)
for b in data.bones:
    for k in b.keys(): arm.pose.bones[b.name][k] = b[k]
for o in scene.collection.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(os.path.dirname(HERE), 'cloth_dummy40.glb' if forty else 'cloth_dummy.glb'), export_format='GLB', use_selection=True,
                          export_yup=True, export_animations=False, export_skins=True, export_extras=True, export_materials='EXPORT')
print('dummy: %d verts, %d bones' % (len(m.co), len(data.bones)))
