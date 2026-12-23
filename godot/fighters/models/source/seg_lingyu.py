# Which faces of LINGYU belong to what. Used by rig_lingyu.py. blender -b -P seg_lingyu.py -- shows the parts in flat colours (work/lingyu/tmp/seg).
# 0 body, 1 long hair, 2 pleated skirt, 4 sash ends, 5 trousers, 6 loose strands beside the face, 8 side ribbons
import bpy, bmesh, sys, os, heapq, math, numpy as np
here = os.path.dirname(os.path.abspath(__file__)); W = os.path.join(here, 'work', 'lingyu', ''); sys.path.insert(0, here)
from lib_seiran import get, show_parts

LEG = ((.085, .040, .92), (.095, .045, .50), (.110, .055, .09))       # hip, knee, ankle of the left leg

def leg_dist(fc):
    p = fc.copy(); p[:, 0] = np.abs(p[:, 0]); best = np.full(len(p), 9.)
    for a, b in zip(LEG[:-1], LEG[1:]):
        a, b = np.array(a), np.array(b); d = b - a; t = np.clip((p - a) @ d / (d @ d), 0, 1); best = np.minimum(best, np.linalg.norm(p - a - t[:, None] * d, axis=1))
    return best

def segment(me, base):
    srgb = np.clip(base, 0, 1) ** .4545; H, WD = srgb.shape[:2]; nf = len(me.polygons)
    fc = get(me.polygons, 'center', 3); fn = get(me.polygons, 'normal', 3); uv = get(me.uv_layers[0].data, 'uv', 2).reshape(nf, 3, 2).mean(1)
    col = srgb[np.clip((uv[:, 1] * H).astype(int), 0, H - 1), np.clip((uv[:, 0] * WD).astype(int), 0, WD - 1)]; r, g, b = col.T; mx = col.max(1); x, y, z = fc.T; ax = np.abs(x)
    green = (g > r * 1.08) & (g > .25)
    skin = (r > g * 1.1) & (r > .6)
    bm = bmesh.new(); bm.from_mesh(me); bm.edges.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    adj = [[] for _ in range(nf)]
    for e in bm.edges:
        if len(e.link_faces) != 2: continue
        a, c = e.link_faces[0].index, e.link_faces[1].index
        d = fc[c] - fc[a]; ang = math.acos(max(-1., min(1., float(fn[a] @ fn[c])))); concave = float(d @ fn[a]) > 0
        L = float(np.linalg.norm(d)); w = L * (1 + (40 * max(0, ang - .2) if concave else .3 * ang)) + L * 8 * max(0, float(np.abs(col[a] - col[c]).sum()) - .15)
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

    out = np.zeros(nf, np.int8)
    # ---- long hair
    seed = np.zeros(nf, np.int8); dom = (z > .952) & (z < 1.56) & (y > .02)          # below the tips the dark patch is the skirt's own
    seed[dom & (mx < .36) & (y > .095) & (z < 1.45)] = 1
    seed[dom & ((mx > .55) | green)] = 2
    seed[dom & (y < .045)] = 2
    hair = grow(seed, dom) == 1
    # ---- side ribbons: they hang outside the skirt
    edge = np.interp(z, [.15, .25, .45, .65, .82, .98, 1.10], [.31, .29, .262, .222, .19, .172, .150])
    seed = np.zeros(nf, np.int8); dom = (z > .12) & (z < 1.075) & ~hair
    seed[dom & (ax > edge + .012)] = 8
    seed[dom & (ax < edge - .03)] = 2
    seed[dom & (z > 1.045)] = 2
    ribbon = grow(seed, dom) == 8
    # ---- front sash ends
    sash = green & (ax < .065) & (y < -.055) & (z > .74) & (z < .995) & ~ribbon
    # ---- trousers against the skirt
    ld = leg_dist(fc); dom = (z > .16) & (z < .80) & ~hair & ~ribbon
    seed = np.zeros(nf, np.int8)
    seed[dom & (ld < .064) & (z < .74) & ~green] = 5
    seed[dom & (ld > .090)] = 2
    seed[dom & green] = 2
    lab = grow(seed, dom & (ld < .10) | dom & (ld > .09))
    trousers = lab == 5
    skirt = (z > .16) & (z < .955) & ~hair & ~ribbon & ~sash & ~trousers
    # shoes and ankles stay with the body
    skirt &= ~((z < .20) & (ld < .085))
    legs_ = (z < .565) & (z > .12) & ((ld < .060) | ((ld < .070) & ~green)) & ~hair & ~ribbon
    trousers |= legs_; skirt &= ~legs_
    out[skirt] = 2; out[trousers] = 5; out[sash] = 4; out[ribbon] = 8; out[hair] = 1
    strand = ~hair & (z > 1.43) & (z < 1.545) & (y < .025) & (ax > .050) & (mx < .62) & ~skin & ~green
    out[strand] = 6
    for _ in range(3):                                            # single stray faces take the label of their neighbours
        new = out.copy()
        for i in range(nf):
            nb = [out[j] for j, _w in adj[i]]
            if nb and nb.count(out[i]) == 0 and nb.count(nb[0]) >= 2: new[i] = nb[0]
        out = new
    return out

if __name__ == '__main__':
    bpy.ops.wm.open_mainfile(filepath=W + 'low.blend'); ob = bpy.data.objects['lingyu']; me = ob.data
    lab = segment(me, np.load(W + 'base.npy').astype(np.float32)); np.save(W + 'tmp/lab.npy', lab)
    print({int(k): int((lab == k).sum()) for k in np.unique(lab)})
    show_parts(ob, lab, W + 'tmp/seg')
