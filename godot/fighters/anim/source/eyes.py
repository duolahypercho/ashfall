# The painted eyes of the ten fighters, measured once so the shader can move the iris inside them.
#   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P fighters/anim/source/eyes.py -- look <out dir> [ids]
#       flat front pictures of every eye with a grid, to trace the opening and the iris from (EYES below)
#   ... -P fighters/anim/source/eyes.py -- bake <out dir> [ids]
#       writes fighters/anim/eyes/<id>_map.png, <id>_iris.png and <id>.json
# <id>_map.png, in the model's UVs: R which texels are eyeball (inside the lids), GB where on the flat picture of that eye,
# A which eye (0.5 the fighter's right, 1 the left). Because it lives in UV space it moves with the head and never paints a lid.
# <id>_iris.png, per eye side by side: top row the iris alone (alpha = where it is), middle row the eye with the iris taken out,
# bottom row the shut lid: the skin's colour, and in alpha how far down the opening a pixel is (0 upper rim, 1 lower).
import bpy, json, os, struct, sys, zlib
import numpy as np

here = os.path.dirname(os.path.abspath(__file__)); anim = os.path.dirname(here); models = os.path.join(os.path.dirname(anim), 'models')
OUT = os.path.join(anim, 'eyes')
PW, PH = 256, 160                  # pixels of one flat eye picture
SIZE = 2048                        # the map
TRACE = os.path.join(here, 'eyes.json')        # traced by hand from the `look` pictures: per id, per eye

def write_png(path, a):
    h, w, c = a.shape
    raw = b''.join(b'\0' + r.tobytes() for r in a)
    ch = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6 if c == 4 else 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 6)) + ch(b'IEND', b''))

def picture(path):
    """An image file as floats 0..1, row 0 at the BOTTOM (the way UVs count)."""
    im = bpy.data.images.load(path)
    w, h = im.size
    a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a)
    bpy.data.images.remove(im)
    return a.reshape(h, w, 4)[..., :3]

def sample(tex, uv):
    h, w = tex.shape[:2]
    x = np.clip(uv[..., 0] % 1.0 * w - 0.5, 0, w - 1.001); y = np.clip(uv[..., 1] % 1.0 * h - 0.5, 0, h - 1.001)
    x0 = x.astype(int); y0 = y.astype(int); fx = (x - x0)[..., None]; fy = (y - y0)[..., None]
    return (tex[y0, x0] * (1 - fx) * (1 - fy) + tex[y0, x0 + 1] * fx * (1 - fy) + tex[y0 + 1, x0] * (1 - fx) * fy + tex[y0 + 1, x0 + 1] * fx * fy)

def triangles(fid):
    """World positions (n,3,3) and UVs (n,3,2) of the body mesh, without the hair ribbons."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, fid, fid + '.glb'))
    P, U = [], []
    for o in bpy.context.scene.objects:
        if o.type != 'MESH' or 'haircard' in o.name.lower() or not o.data.uv_layers: continue
        if any(m and m.name.lower().startswith('haircards') for m in o.data.materials): continue
        me = o.data; me.calc_loop_triangles()
        n = len(me.loop_triangles)
        vi = np.empty(n * 3, np.int32); me.loop_triangles.foreach_get('vertices', vi)
        li = np.empty(n * 3, np.int32); me.loop_triangles.foreach_get('loops', li)
        co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
        uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get('uv', uv); uv = uv.reshape(-1, 2)
        M = np.array(o.matrix_world, np.float32)
        co = co @ M[:3, :3].T + M[:3, 3]
        P.append(co[vi].reshape(-1, 3, 3)); U.append(uv[li].reshape(-1, 3, 2))
    return np.concatenate(P), np.concatenate(U)

def seeds(P, U, mask):
    """Where the material mask says eyes are: one centre, facing and half width per eye, the fighter's right first."""
    c = P.mean(1); cu = U.mean(1)
    on = sample(mask, cu)[:, 2] > 0.5
    normal = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    out = []
    pts = c[on]; mid = np.median(pts[:, 0])
    for side in (-1, 1):
        sel = on & ((c[:, 0] - mid) * side > 0)
        q = c[sel]; at = np.median(q, 0)
        near = np.linalg.norm(q - at, axis=1) < 0.06
        at = q[near].mean(0)
        # the surface's own normals catch lids and sockets: an eye is looked at from the front, a little outward
        n = np.array([0.22 * side, -1.0, 0.0]); n /= np.linalg.norm(n)
        out.append((at, n))
    half = float(np.clip(np.linalg.norm(out[0][0] - out[1][0]) * 0.42, 0.019, 0.036))
    return [(a, n, half) for a, n in out]

def frame(n):
    u = np.cross([0, 0, 1], n); u /= np.linalg.norm(u)
    return u, np.cross(n, u)

def flat(P, U, at, n, half):
    """The eye seen straight on: for every pixel of a PW x PH picture the UV of the nearest surface (nan = nothing)."""
    u, v = frame(n)
    d = P - at
    X = d @ u; Y = d @ v; Z = d @ n
    hh = half * PH / PW
    near = (X.max(1) > -half) & (X.min(1) < half) & (Y.max(1) > -hh) & (Y.min(1) < hh) & (np.abs(Z).max(1) < 0.035)
    px = (X[near] / half * 0.5 + 0.5) * PW; py = (0.5 - Y[near] / hh * 0.5) * PH
    uv = np.full((PH, PW, 2), np.nan, np.float32); depth = np.full((PH, PW), -1e9, np.float32)
    for x, y, z, t in zip(px, py, Z[near], U[near]):
        raster(x, y, z, t, uv, depth)
    return uv

def raster(x, y, z, val, out, depth):
    h, w = out.shape[:2]
    x0 = max(int(np.floor(x.min())), 0); x1 = min(int(np.ceil(x.max())) + 1, w)
    y0 = max(int(np.floor(y.min())), 0); y1 = min(int(np.ceil(y.max())) + 1, h)
    if x1 <= x0 or y1 <= y0: return
    den = (y[1] - y[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (y[0] - y[2])
    if abs(den) < 1e-9: return
    gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
    a = ((y[1] - y[2]) * (gx - x[2]) + (x[2] - x[1]) * (gy - y[2])) / den
    b = ((y[2] - y[0]) * (gx - x[2]) + (x[0] - x[2]) * (gy - y[2])) / den
    c = 1 - a - b
    zz = a * z[0] + b * z[1] + c * z[2]
    inside = (a >= -1e-4) & (b >= -1e-4) & (c >= -1e-4) & (zz > depth[y0:y1, x0:x1])
    if not inside.any(): return
    depth[y0:y1, x0:x1][inside] = zz[inside]
    out[y0:y1, x0:x1][inside] = (a[..., None] * val[0] + b[..., None] * val[1] + c[..., None] * val[2])[inside]

def colours(uv, tex):
    ok = ~np.isnan(uv[..., 0])
    img = np.zeros((PH, PW, 3), np.float32)
    img[ok] = sample(tex, uv[ok])
    return img

def load(fid):
    d = os.path.join(models, fid)
    P, U = triangles(fid)
    alb = picture(os.path.join(d, '%s_%s_albedo.png' % (fid, fid)))
    mask = picture(os.path.join(d, fid + '_mask.png'))
    em = os.path.join(d, '%s_%s_emission.png' % (fid, fid))
    return P, U, alb, mask, picture(em) if os.path.exists(em) else None

def look(fid, out):
    P, U, alb, mask, em = load(fid)
    pics = []
    for at, n, half in seeds(P, U, mask):
        uv = flat(P, U, at, n, half)
        img = colours(uv, alb)
        for k in range(1, 8):          # a line every 32 px, the labels are counted from the top left
            img[:, k * 32] = img[:, k * 32] * 0.6 + 0.4 * np.array([0, 1, 1])
        for k in range(1, 5):
            img[k * 32] = img[k * 32] * 0.6 + 0.4 * np.array([0, 1, 1])
        pics.append(img)
        print(fid, 'at', np.round(at, 4).tolist(), 'n', np.round(n, 2).tolist(), 'half %.4f' % half)
    img = np.concatenate([pics[0], np.ones((PH, 8, 3), np.float32) * [1, 0, 1], pics[1]], 1)
    img = np.repeat(np.repeat(img, 3, 0), 3, 1)
    write_png(os.path.join(out, 'eye-%s.png' % fid), (np.clip(img, 0, 1) * 255 + .5).astype(np.uint8))

def inside(poly, gx, gy):
    """1 inside the traced outline, fading over `soft` pixels at its edge."""
    n = len(poly); d = np.full(gx.shape, 1e9, np.float32); odd = np.zeros(gx.shape, bool)
    for i in range(n):
        ax, ay = poly[i]; bx, by = poly[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        t = np.clip(((gx - ax) * ex + (gy - ay) * ey) / max(ex * ex + ey * ey, 1e-9), 0, 1)
        d = np.minimum(d, np.hypot(gx - ax - ex * t, gy - ay - ey * t))
        if ay != by:
            odd ^= ((ay > gy) != (by > gy)) & (gx < ax + (gy - ay) * ex / ey)
    return np.where(odd, d, -d)

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def bilinear(img, x, y):
    h, w = img.shape[:2]
    x = np.clip(x, 0, w - 1.001); y = np.clip(y, 0, h - 1.001)
    x0 = x.astype(int); y0 = y.astype(int); fx = (x - x0)[..., None]; fy = (y - y0)[..., None]
    return img[y0, x0] * (1 - fx) * (1 - fy) + img[y0, x0 + 1] * fx * (1 - fy) + img[y0 + 1, x0] * (1 - fx) * fy + img[y0 + 1, x0 + 1] * fx * fy

def split(img, eye, gx, gy, white=None):
    """The iris alone (with alpha) and the eye without it."""
    cx, cy, rx, ry = eye['iris']
    opening = inside(eye['open'], gx, gy)
    q = np.hypot((gx - cx) / rx, (gy - cy) / ry)                  # 1 = the rim of the iris
    alpha = smooth(1.12, 0.94, q)
    # what the lid hides of the iris is the mirror of what shows below the middle (and the other way round)
    seen = opening > 0.5
    sprite = img.copy()
    for my, mx in ((1, 0), (0, 1), (1, 1)):
        x2 = np.where(mx, 2 * cx - gx, gx); y2 = np.where(my, 2 * cy - gy, gy)
        fill = (~seen) & (inside(eye['open'], x2, y2) > 0.5)
        sprite[fill] = bilinear(img, x2 - 0.5, y2 - 0.5)[fill]
        seen |= fill
    if not seen[q < 1.1].all() and seen[q < 1.0].any():
        sprite[~seen] = np.median(img[(q < 1.0) & (opening > 0.5)], 0)
    # the white behind it: carried across each row from just outside the iris, on both sides where both exist
    bare = img.copy()
    clean = (opening > 0.8) & (q > 1.16)
    everywhere = np.median(img[clean], 0) if clean.any() else np.median(img[opening > 0.8], 0)
    if white is not None: everywhere = np.array(white) / 255.0
    for row in range(PH):
        hole = np.where(q[row] <= 1.16)[0]
        if not len(hole): continue
        ends = []
        for side, edge in ((-1, hole[0]), (1, hole[-1])):
            got = [img[row, x] for x in range(edge + side, edge + side * 9, side) if 0 <= x < PW and clean[row, x]]
            ends.append(np.mean(got, 0) if got else None)
        a = ends[0] if ends[0] is not None else (ends[1] if ends[1] is not None else everywhere)
        b = ends[1] if ends[1] is not None else a
        if white is not None: a = b = everywhere
        t = np.linspace(0, 1, len(hole))[:, None]
        bare[row, hole] = a * (1 - t) + b * t
    for _ in range(4):                    # soften the rows into each other
        blur = (np.roll(bare, 1, 0) + np.roll(bare, -1, 0) + bare * 2) / 4
        bare[q <= 1.16] = blur[q <= 1.16]
    return np.dstack([sprite, alpha]), bare

def in_patch(T):
    """Traced in the pixels of the `look` picture (3x, the second eye 264 px further right): to pixels of one flat eye."""
    for k, eye in enumerate(T['eyes']):
        off = k * (PW + 8)
        eye['open'] = [[x / 3 - off, y / 3] for x, y in eye['open']]
        for key in ('iris', 'erase'):
            if key in eye: x, y, rx, ry = eye[key]; eye[key] = [x / 3 - off, y / 3, rx / 3, ry / 3]
        eye['skin'] = [eye['skin'][0] / 3 - off, eye['skin'][1] / 3]
    return T

def lid(img, eye, gx, gy, shade=1.0):
    """The shut lid over one eye: the colour of the skin beside it, darker toward the fold, and each pixel's place between
    the rims of the opening, column by column."""
    cx, cy = int(eye['skin'][0]), int(eye['skin'][1])
    skin = np.median(img[max(cy - 4, 0):cy + 5, max(cx - 8, 0):cx + 9].reshape(-1, 3), 0)
    opening = inside(eye['open'], gx, gy) > -1.0
    cols = np.where(opening.any(0))[0]
    top = np.array([np.argmax(opening[:, x]) for x in cols], np.float32)
    bot = np.array([PH - 1 - np.argmax(opening[::-1, x]) for x in cols], np.float32)
    for a in (top, bot):                     # a traced outline is angular: round it
        for _ in range(6): a[1:-1] = (a[:-2] + a[2:] + 2 * a[1:-1]) / 4
    top = np.interp(np.arange(PW), cols, top); bot = np.interp(np.arange(PW), cols, bot)
    t = np.clip((gy - top[None, :]) / np.maximum(bot - top, 6.0)[None, :], 0, 1)
    colour = skin[None, None, :] * shade * (1.04 - 0.22 * np.clip(1 - t / 0.35, 0, 1))[..., None]
    return np.dstack([colour, t])

def bake(fid, traced):
    P, U, alb, mask, em = load(fid)
    T = in_patch(traced[fid])
    gy, gx = np.mgrid[0:PH, 0:PW].astype(np.float32) + 0.5
    mapa = np.zeros((SIZE, SIZE, 4), np.float32); depth = np.full((SIZE, SIZE), -1e9, np.float32)
    atlas = np.zeros((PH * 3, PW * 2, 4), np.float32); glows = np.zeros((PH * 3, PW * 2, 4), np.float32)
    info = { 'eyes': [] }
    found = seeds(P, U, mask)
    for k, (at, n, half) in enumerate(found):
        eye = T['eyes'][k]
        uv = flat(P, U, at, n, half)
        img = colours(uv, alb)
        sprite, bare = split(img, eye, gx, gy, eye.get('white'))
        # something painted in the white that is not the iris (it would stay put while the eye moves): always covered
        gone = np.zeros((PH, PW), np.float32)
        if 'erase' in eye:
            cx, cy, rx, ry = eye['erase']
            gone = smooth(1.25, 0.9, np.hypot((gx - cx) / rx, (gy - cy) / ry))
            for row in np.where(gone.max(1) > 0)[0]:
                hole = np.where(gone[row] > 0)[0]
                t = np.linspace(0, 1, len(hole))[:, None]
                bare[row, hole] = img[row, hole[0] - 2] * (1 - t) + img[row, hole[-1] + 2] * t
        atlas[:PH, k * PW:(k + 1) * PW] = sprite
        atlas[PH:PH * 2, k * PW:(k + 1) * PW] = np.dstack([bare, gone])
        atlas[PH * 2:, k * PW:(k + 1) * PW] = lid(img, eye, gx, gy, T.get("shade", 1.0))
        if T.get('glow') and em is not None:
            g = colours(uv, em); gs, gb = split(g, eye, gx, gy, [0, 0, 0])
            glows[:PH, k * PW:(k + 1) * PW] = gs
            glows[PH:PH * 2, k * PW:(k + 1) * PW] = np.dstack([gb, np.zeros((PH, PW))])
        # the map: every triangle of the eyeball, drawn in UV space with its place on the flat picture
        u, v = frame(n); d = P - at
        X = d @ u; Y = d @ v; Z = d @ n
        hh = half * PH / PW
        px = (X / half * 0.5 + 0.5) * PW; py = (0.5 - Y / hh * 0.5) * PH
        # a hair wider than traced, so a shut lid leaves no bright rim
        opening = smooth(-2.5, 1.0, inside(eye['open'], gx, gy) + T.get('grow', 0))
        ys, xs = np.where(opening > 0)
        near = (px.max(1) > xs.min()) & (px.min(1) < xs.max() + 1) & (py.max(1) > ys.min()) & (py.min(1) < ys.max() + 1) & (np.abs(Z).max(1) < 0.035)
        # only surface that the flat picture saw: nothing behind the eyeball, no back of the lid
        seen = np.full((PH, PW), -1e9, np.float32); tmp = np.zeros((PH, PW, 1), np.float32)
        for t in np.where(near)[0]: raster(px[t], py[t], Z[t], np.zeros((3, 1)), tmp, seen)
        for t in np.where(near)[0]:
            front = np.array([seen[min(max(int(py[t, i]), 0), PH - 1), min(max(int(px[t, i]), 0), PW - 1)] for i in range(3)])
            if not T.get("deep") and (Z[t] < front - 0.0035).all(): continue      # deep: a glow on the lid rims goes out too
            val = np.stack([px[t] / PW, py[t] / PH, np.zeros(3), np.zeros(3)], 1)
            val[:, 3] = 0.5 if k == 0 else 1.0
            val = val[:, [2, 0, 1, 3]]                       # R weight (later), GB place, A eye
            val[:, 0] = 1.0
            raster(U[t][:, 0] * SIZE, U[t][:, 1] * SIZE, Z[t], val, mapa, depth)
        mine = (mapa[..., 3] > 0) & (np.abs(mapa[..., 3] - (0.5 if k == 0 else 1.0)) < 0.1)
        where = mapa[mine]
        mapa[mine, 0] = bilinear(opening[..., None], where[:, 1] * PW - 0.5, where[:, 2] * PH - 0.5)[:, 0]
        cx, cy, rx, ry = eye['iris']
        info['eyes'].append({ 'iris': [cx / PW, cy / PH, rx / PW, ry / PH], 'half': float(half), 'open': [float(xs.min()) / PW, float(ys.min()) / PH, float(xs.max() + 1) / PW, float(ys.max() + 1) / PH] })
    # keep only what is eyeball, then grow the place coordinates a few texels past the edge so filtering has something to read
    off = mapa[..., 0] <= 0.004
    mapa[off, 1:] = 0
    have = ~off
    for _ in range(4):
        for shift, axis in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
            take = ~have & np.roll(have, shift, axis)
            mapa[take, 1:] = np.roll(mapa, shift, axis)[take, 1:]
            have |= take
    os.makedirs(OUT, exist_ok=True)
    write_png(os.path.join(OUT, fid + '_map.png'), (np.clip(mapa[::-1], 0, 1) * 255 + .5).astype(np.uint8))
    write_png(os.path.join(OUT, fid + '_iris.png'), (np.clip(atlas, 0, 1) * 255 + .5).astype(np.uint8))
    if T.get('glow'): write_png(os.path.join(OUT, fid + '_glow.png'), (np.clip(glows, 0, 1) * 255 + .5).astype(np.uint8))
    info['max'] = [T['max'][0] / PW, T['max'][1] / PH]; info['glow'] = bool(T.get('glow'))
    info['lash'] = T.get('lash', 0.0); info['geometry_lids'] = bool(T.get('geometry_lids')); info['fill_lids'] = bool(T.get('fill_lids'))
    json.dump(info, open(os.path.join(OUT, fid + '.json'), 'w'))
    keep_as_is(fid)
    print(fid, 'eyeball texels', int((mapa[..., 0] > 0.5).sum()))

def keep_as_is(fid):
    """The pictures are data: Godot must not bleed colour into their clear pixels or squeeze them for the GPU. It keeps these
    import settings once a picture has been imported (run this again, or `bake` twice, around the first import)."""
    for kind, mips in (('map', 'false'), ('iris', 'true'), ('glow', 'true')):
        path = os.path.join(OUT, '%s_%s.png.import' % (fid, kind))
        if not os.path.exists(path): continue
        t = open(path).read()
        for key, val in (('process/fix_alpha_border', 'false'), ('detect_3d/compress_to', '0'), ('mipmaps/generate', mips), ('compress/mode', '0')):
            t = '\n'.join(key + '=' + val if l.startswith(key + '=') else l for l in t.split('\n'))
        open(path, 'w').write(t)

args = sys.argv[sys.argv.index('--') + 1:]
mode, out = args[0], args[1]
ids = args[2].split(',') if len(args) > 2 else 'raiken enma gozan kuroha seiran hisame wukong lingyu hitman jackpot'.split()
traced = json.load(open(TRACE)) if mode == 'bake' else None
for fid in ids:
    if mode == 'look': look(fid, out)
    elif fid in traced: bake(fid, traced)
