# blender -b -P strand_atlas.py    -> ../hair/strands.png: four kinds of hair ribbon, one under the other: full, medium, thin, single hairs. The hairs run along u (root at 0).
# R coverage, G one random value per hair, B how deep the hair lies in the ribbon (0 below, 1 on top).
import os, bpy, numpy as np
W, H, SS = 1024, 128, 3; rng = np.random.default_rng(7); out = np.zeros((H * 4, W, 3), np.float32)
u = (np.arange(W) + .5) / W
for row, (count, wide, wave, clump) in enumerate([(46, 3.4, .035, .35), (30, 3.2, .05, .45), (16, 3.0, .07, .5), (5, 2.6, .10, .3)]):
    a = np.zeros((H * SS, W), np.float32); g = np.zeros_like(a) + .5; d = np.zeros_like(a); y = ((np.arange(H * SS) + .5) / (H * SS))[:, None]
    centres = rng.uniform(.2, .8, 3); order = np.sort(rng.uniform(0, 1, count))
    for z in order:                                               # from the lowest hair to the top one
        y0 = .5 + (rng.uniform(-.44, .44)); c = centres[np.argmin(abs(centres - y0))]
        path = y0 + (c - y0) * clump * u ** 1.6 + wave * np.sin(u * rng.uniform(2.0, 5.5) + rng.uniform(0, 6.3)) * (.3 + u) * .5
        path = np.clip(path, .03, .97); start = rng.uniform(-.06, .07); end = rng.uniform(.70, 1.0) if row < 3 else rng.uniform(.85, 1.0)
        w = wide * rng.uniform(.7, 1.25) / H * .5 * np.clip((end - u) / .22, 0, 1) ** .7 * np.clip((u - start) / .05, 0, 1)
        cover = np.clip((w[None] - abs(y - path[None])) * H * SS / 1.5 + .5, 0, 1) * (w[None] > 0)
        rnd = rng.uniform(0, 1); a = a + cover * (1 - a); g = g * (1 - cover) + rnd * cover; d = d * (1 - cover) + z * cover
    for k, m in enumerate((a, g, d)): out[row * H:(row + 1) * H, :, k] = m.reshape(H, SS, W).mean(1)
    print(row, "mean coverage", round(float(a.mean()), 2))
here = os.path.dirname(os.path.abspath(__file__)); im = bpy.data.images.new("strands", W, H * 4, alpha=False); im.colorspace_settings.name = "Non-Color"
im.pixels.foreach_set(np.concatenate([np.clip(out[::-1], 0, 1), np.ones((H * 4, W, 1), np.float32)], 2).astype(np.float32).ravel()); im.filepath_raw = os.path.join(here, "..", "hair", "strands.png"); im.file_format = "PNG"; im.save()
