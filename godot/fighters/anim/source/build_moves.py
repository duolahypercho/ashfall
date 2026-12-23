# One fighter's own moves: source/moves/<id>.py -> moves/<id>.glb + moves/<id>.json. Headless only, a few seconds:
#   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P godot/fighters/anim/source/build_moves.py -- hisame
import os, sys, importlib
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, 'moves'))
sys.dont_write_bytecode = True
from bake import *
import kit

ids = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
if not ids: raise SystemExit('say which fighter: ... -P build_moves.py -- hisame')
out = os.path.join(OUT, 'moves')
os.makedirs(out, exist_ok=True)

for fid in ids:
    module = importlib.import_module(fid)
    clips = module.moves()
    kit.check(fid, clips)
    raw = []
    library, _ = bake({'': clips}, export_actions=False, raw=raw)
    write_json(os.path.join(out, fid + '.json'), library)
    target = os.path.join(out, fid + '.glb')
    if not os.path.exists(target + '.import'):          # same import settings as the library: nothing compressed away
        src = open(os.path.join(OUT, 'library.glb.import')).read()
        open(target + '.import', 'w').write('[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[params]\n' + src.split('[params]')[1])
    write_glb(target, raw)
    print('moves/%s: %d clips  %.0f s' % (fid, len(library), time.time() - T0))
