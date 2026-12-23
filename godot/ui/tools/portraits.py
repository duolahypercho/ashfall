#!/usr/bin/env python3
"""Reduced copies of art/turnaround/<id>/<id>_front.png for the menus: <id>.png (whole figure) and <id>_bust.png.
  python3 ui/tools/portraits.py [contact-sheet.png]     (from godot/)"""
import os, sys
from PIL import Image

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
IDS = 'raiken enma gozan kuroha seiran hisame wukong lingyu hitman jackpot'.split()
# side of the bust square as a share of the figure's height, and its top edge (share of height, from the top of the figure)
BUST = {'raiken': (.44, -.01), 'enma': (.50, -.01), 'gozan': (.60, 0.0), 'kuroha': (.44, -.01), 'seiran': (.44, -.01), 'hisame': (.44, -.01), 'wukong': (.55, -.02), 'lingyu': (.42, -.01), 'hitman': (.40, -.01), 'jackpot': (.58, -.01)}


def out(name):
    return os.path.join(root, 'ui', 'portraits', name + '.png')


for i in IDS:
    # the turnaround pictures already carry a clean alpha channel
    im = Image.open(os.path.join(root, 'art', 'turnaround', i, i + '_front.png')).convert('RGBA')
    full = im.crop(im.getchannel('A').point(lambda v: 255 if v > 40 else 0).getbbox())
    h = full.height
    side, top = BUST[i]
    s = round(side * h)
    cx, y = full.width // 2, round(top * h)
    full.crop((cx - s // 2, y, cx - s // 2 + s, y + s)).resize((512, 512), Image.LANCZOS).save(out(i + '_bust'), optimize=True)
    k = 512 / max(full.size)
    small = full.resize((round(full.width * k), round(full.height * k)), Image.LANCZOS)
    small.save(out(i), optimize=True)
    print(i, small.size)

if len(sys.argv) > 1:
    sheet = Image.new('RGB', (2560, 1536), (40, 20, 48))
    for n, i in enumerate(IDS):
        b = Image.open(out(i + '_bust'))
        sheet.paste(b, ((n % 5) * 512, (n // 5) * 512), b)
        f = Image.open(out(i))
        sheet.paste(f, ((n % 5) * 512, 1024 + (n // 5) * 256), f)
    sheet.resize((1600, 960), Image.LANCZOS).save(sys.argv[1])
