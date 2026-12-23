"""blender -b --factory-startup --python-exit-code 1 --python build.py -- naginata fan ...   (no names: everything)"""
import os, sys, importlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import pipe, models, models2
models.ALL.update(models2.ALL)

names = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
dry = '--dry' in names
names = [n for n in names if not n.startswith('--')] or list(models.ALL)
# first-set files whose metal went black in the game take the part-metal finishes; the approved ones are left alone
_iron = {'black_iron': 'iron_lit', 'gunmetal': 'gun_lit', 'gold': 'gold_lit', 'brass': 'brass_lit', 'club_iron': 'club_lit', 'blade': 'blade_lit',
         'spear_steel': 'spear_lit', 'anodised': 'anod_lit', 'anodised_black': 'anod_black_lit', 'mag_steel': 'mag_lit', 'worn_steel': 'steel_lit'}
LIT = ('rifle', 'bazooka', 'naginata', 'staff', 'kanabo', 'spear')

for n in names:
    model, opts = models.ALL[n]()
    if n in LIT:
        for part in model.parts.values():
            part.fmat = [_iron.get(k, k) for k in part.fmat]
            if n in ('kanabo', 'spear'):
                part.fmat = [{'iron_lit': 'haft_iron', 'oak_dark': 'haft_wood'}.get(k, k) for k in part.fmat]
    pipe.log(n, 'tris', sum(p.tris() for p in model.parts.values()))
    if not dry: pipe.run(model, **opts)
