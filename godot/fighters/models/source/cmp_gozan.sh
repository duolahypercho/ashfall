# sh cmp_gozan.sh   region renders (tex, part, wire) next to the untouched Tripo model -> work/gozan/tmp/cmp_*.jpg
cd "$(dirname "$0")"; B=/Applications/Blender.app/Contents/MacOS/Blender
for m in tex part wire; do $B -b -P region_gozan.py -- work/gozan/tmp/r_$m $m 2>&1 | grep -E "faces|Error|Trace|line "; done
cd work/gozan/tmp; /usr/bin/python3 -c "
from PIL import Image,ImageDraw
for n in ('face','chest','front'):
    im=Image.new('RGB',(1800,1800),'white')
    for i,m in enumerate(('tripo','tex','part','wire')):
        a=Image.open('r_%s/%s.png'%(m,n)).convert('RGB'); im.paste(a,((i%2)*900,(i//2)*900)); ImageDraw.Draw(im).text(((i%2)*900+8,(i//2)*900+8),m,fill=(255,255,0))
    im.save('cmp_%s.jpg'%n,quality=92)
"
