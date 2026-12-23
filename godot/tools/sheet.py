# python3 tools/sheet.py out.jpg cols cell a.png b.png ...   Plain contact sheet on a flat grey ground.
import sys, os
from PIL import Image, ImageDraw
out, cols, cell = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); fs = sys.argv[4:]
s = Image.new('RGB', (cols * cell, -(-len(fs) // cols) * cell), (128, 128, 132))
for i, f in enumerate(fs):
    m = Image.open(f).convert('RGBA'); m.thumbnail((cell, cell), Image.LANCZOS); x, y = i % cols * cell, i // cols * cell
    s.paste(m, (x + (cell - m.width) // 2, y + (cell - m.height) // 2), m); ImageDraw.Draw(s).text((x + 8, y + 6), os.path.basename(f)[:-4], fill=(20, 20, 20))
s.save(out, quality=92)
