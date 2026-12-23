# Everything a moves file needs:  from kit import *
import math
from poses import *
from clips import gait, build, sm, frac, TAU, RAIKEN, ENMA, GOZAN
import variants
from variants import stance_gait, breathe, alive, weapon_run

sin, cos = math.sin, math.cos
_sets = None


def stance(fid):
    """The fighter's standing pose: start every key from it (or from another key made from it)."""
    global _sets
    if _sets is None: _sets = variants.all_sets()
    own = _sets.get(fid, {}).get('idle') or _sets.get('enma' if fid == 'gozan' else '', {}).get('idle') or _sets['']['idle']
    return list(own['cyc'](0.0))


def shared(fid, name):
    """The clip the fighter has today (to start a new one from, or to compare)."""
    stance(fid)
    return _sets.get(fid, {}).get(name) or _sets[''][name]


HELD = ('', 'vajra', 'kanabo', 'spear', 'stone_maul', 'feather_blade', 'fan', 'naginata', 'staff', 'jian', 'knife', 'pistol', 'rifle', 'bazooka', 'keyboard', 'chair', 'coin')


def check(fid, clips):
    """Mistakes that are easy to make are errors here, not puzzles in the game."""
    if not clips: raise ValueError(fid + ': moves() returned nothing')
    for name, c in clips.items():
        where = '%s/%s: ' % (fid, name)
        unknown = set(c) - set(CLIP_WORDS)
        if unknown: raise ValueError(where + 'unknown clip option ' + ', '.join(unknown))
        if (c['keys'] is None) == (c['cyc'] is None): raise ValueError(where + 'give keys or cyc, not both or neither')
        if c['dur'] <= 0: raise ValueError(where + 'no length')
        if c['keys']:
            times = [k[0] for k in c['keys']]
            if times != sorted(times): raise ValueError(where + 'key times go backwards: %s' % times)
            if times[0] > 1e-6: raise ValueError(where + 'the first key must be at time 0')
            if times[-1] > c['dur'] + 1e-6: raise ValueError(where + 'a key lies after the end (dur %.3f)' % c['dur'])
            for k in c['keys']:
                if len(k[1]) != N: raise ValueError(where + 'a key is not a pose')
        if c['phases']:
            S, A, R = c['phases']
            if not (0 < S < c['dur'] + 1e-6): raise ValueError(where + 'the strike time lies outside the clip')
        holds = c['hold']
        if holds is not None:
            for d in ([holds] if isinstance(holds, dict) else [h[1] for h in holds]):
                for bone, item in d.items():
                    if bone not in ('weaponR', 'weaponL'): raise ValueError(where + 'hold knows weaponR and weaponL, not ' + bone)
                    if item not in HELD: raise ValueError(where + 'nobody holds a "%s": %s' % (item, ', '.join(HELD[1:])))
        for e in (c['fan'] or []):
            if len(e) != 3: raise ValueError(where + 'fan is [[seconds, openR, openL], ...]')
        for e in (c['tail'] or []):
            if len(e) != 3: raise ValueError(where + 'tail is [[seconds, yaw_degrees, pitch_degrees], ...]')
        for bone in (c['props'] or {}):
            if bone not in ('prop1', 'prop2', 'prop3', 'prop4'): raise ValueError(where + 'props are prop1..prop4, not ' + bone)
