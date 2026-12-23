# Which faces of SEIRAN belong to what. Used by rig_seiran.py. blender -b -P seg_seiran.py -- shows the parts in flat colours (work/seiran/tmp/seg).
# 0 body, 1 ponytail, 2 leaf skirt, 3 shoulder cape, 4 sash end, 5 trousers, 6 loose front strands, 7 earrings
import bpy, bmesh, sys, os, heapq, math, numpy as np
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'seiran', '')

def get(col, attr, k, t=np.float32):
    a = np.empty(len(col) * k, t); col.foreach_get(attr, a); return a.reshape(-1, k) if k > 1 else a

def segment(me, base):
    srgb = np.clip(base, 0, 1) ** .4545; H, WD = srgb.shape[:2]; nf = len(me.polygons)
    fc = get(me.polygons, 'center', 3); fn = get(me.polygons, 'normal', 3); uv = get(me.uv_layers[0].data, 'uv', 2).reshape(nf, 3, 2)
    def samp(p): return srgb[np.clip((p[:, 1] * H).astype(int), 0, H - 1), np.clip((p[:, 0] * WD).astype(int), 0, WD - 1)]
    col = samp(uv.mean(1)); r, g, b = col.T; mx = col.max(1); x, y, z = fc.T; ax = np.abs(x)
    cream = (r > g * 1.03) & (r < g * 1.27) & (mx > .5)
    shade = (r > g * 1.03) & (r < g * 1.36) & (mx > .28)        # cream in shadow
    skin = (r > g * 1.3) & (r > .45) & (b < r * .65)
    leather = (r > g * 1.38) & (mx < .7)
    hairc = (g >= r * .98) & (mx < .75)                       # the dark green and its pale streaks (the same green as the tunic)
    pale = (g > r * 1.02) & (mx > .34)

    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table()
    adj = [[] for _ in range(nf)]
    for e in bm.edges:
        if len(e.link_faces) < 2: continue
        a, c = e.link_faces[0].index, e.link_faces[1].index
        d = fc[c] - fc[a]; ang = math.acos(max(-1., min(1., float(fn[a] @ fn[c])))); concave = float(d @ fn[a]) > 0
        L = float(np.linalg.norm(d)); w = L * (1 + (40 * max(0, ang - .2) if concave else .3 * ang))
        hue = float(np.abs(col[a] / max(mx[a], .05) - col[c] / max(mx[c], .05)).sum())
        w += L * 25 * max(0, hue - .12)
        adj[a].append((c, w)); adj[c].append((a, w))
    bm.free()

    def grow(seed, domain):
        lab = np.zeros(nf, np.int8); heap = [(0., int(i), int(seed[i])) for i in np.nonzero(seed)[0]]; heapq.heapify(heap)
        while heap:
            d, i, l = heapq.heappop(heap)
            if lab[i]: continue
            lab[i] = l
            for j, c in adj[i]:
                if domain[j] and not lab[j]: heapq.heappush(heap, (d + c, j, l))
        return lab

    # ---- ponytail against everything else
    seed = np.zeros(nf, np.int8)
    seed[hairc & (y > .235) & (z > .93)] = 1; seed[hairc & (z > 1.70) & (y > .14)] = 1; seed[hairc & (y > .2) & (z > 1.45)] = 1
    seed[hairc & (y > .165) & (z > 1.04) & (z < 1.34)] = 1
    seed[cream | skin | leather] = 2
    seed[(y < .02) & (z < 1.36)] = 2
    seed[(z < .90) & (y < .17)] = 2
    seed[(z < 1.64) & (z > 1.50) & (y < .075) & (ax < .09)] = 2       # scalp and face stay on the head
    seed[(z > 1.64) & (y < .10)] = 2
    seed[z < .86] = 2
    lab = grow(seed, z > .80)
    hair = lab == 1

    out = np.zeros(nf, np.int8)
    # ---- leaf skirt against trousers and belt
    seed = np.zeros(nf, np.int8)
    dom = (z > .50) & (z < 1.02) & ~(hair & ((y > .2) | (z > .96)))
    seed[dom & hairc & (z > .72) & (z < .92) & ~pale] = 2
    seed[dom & cream & (z < .80)] = 5
    seed[dom & (z < .60)] = 5
    seed[dom & (leather | (z > .975))] = 1
    seed[dom & (ax < .02) & (z < .72)] = 5
    lab = grow(seed, dom)
    out[lab == 2] = 2; out[lab == 5] = 5
    out[(z <= .50)] = 0
    # sash end: pale jade on her left hip
    sash = pale & ~hair & (x > .0) & (y < -.03) & (z > .74) & (z < .965)
    out[sash] = 4
    hair &= ~((out == 2) | (out == 5) | (out == 4))
    # ---- cape: the cream of the shoulders
    seed = np.zeros(nf, np.int8)
    dom = (z > 1.12) & (z < 1.50) & (ax < .34) & ~hair
    seed[dom & cream & (z > 1.22)] = 3
    seed[dom & shade & (ax > .11) & (y > -.06)] = 3
    seed[dom & (skin | hairc | leather)] = 1
    lab = grow(seed, dom)
    out[lab == 3] = 3
    # ---- loose strands beside the face
    strand = hairc & ~hair & (z > 1.39) & (z < 1.535) & (y < .022) & (((z > 1.49) & (ax > .064)) | ((z <= 1.49) & (ax > .040)))
    out[strand & (out == 0)] = 6
    # ---- earrings: the hoops below the ears
    ring = (r > g * 1.3) & (z > 1.405) & (z < 1.462) & (ax > .054) & (ax < .11) & (y > .0) & (y < .09) & ~hair
    out[ring] = 7
    out[hair] = 1
    # the hem between leaf skirt and trousers: round off the torn colour edge
    me.calc_loop_triangles(); tv = get(me.loops, 'vertex_index', 1, np.int32).reshape(nf, 3); nv = len(me.vertices)
    both = ((out == 2) | (out == 5) | (out == 0)) & (z > .56) & (z < .93)
    val = np.zeros(nv); cnt = np.zeros(nv); np.add.at(val, tv[both].ravel(), np.repeat((out[both] == 2).astype(float), 3)); np.add.at(cnt, tv[both].ravel(), 1); val = val / np.maximum(cnt, 1)
    ed = get(me.edges, 'vertices', 2, np.int32); ed = ed[(cnt[ed[:, 0]] > 0) & (cnt[ed[:, 1]] > 0)]
    for _ in range(14):
        acc = val.copy(); num = np.ones(nv); np.add.at(acc, ed[:, 0], val[ed[:, 1]]); np.add.at(acc, ed[:, 1], val[ed[:, 0]]); np.add.at(num, ed[:, 0], 1); np.add.at(num, ed[:, 1], 1); val = acc / num
    f2 = val[tv].mean(1) > .5
    sk_ = both & ((out == 2) | (out == 5)); out[sk_ & f2] = 2; out[sk_ & ~f2] = 5
    # single stray faces take the label of their neighbours
    for _ in range(3):
        new = out.copy()
        for i in np.nonzero((z > .5) & (z < 1.75))[0]:
            n = [out[j] for j, _w in adj[i]]
            if n and n.count(out[i]) == 0 and n.count(n[0]) >= 2: new[i] = n[0]
        out = new
    return out

if __name__ == '__main__':
    bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); ob = bpy.data.objects['seiran']; me = ob.data
    lab = segment(me, np.load(W + 'base.npy').astype(np.float32)); np.save(W + 'tmp/lab.npy', lab)
    print({int(k): int((lab == k).sum()) for k in np.unique(lab)})
    sys.path.insert(0, here); from lib_seiran import show_parts
    show_parts(ob, lab, W + 'tmp/seg')
