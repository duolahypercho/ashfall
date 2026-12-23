class_name EventBus extends RefCounted
## Gameplay emits, every presentation system (effects, dirt, post, HUD, audio) subscribes in its own reactions.gd.
## Payloads are Dictionaries. Positions are Vector3 in world metres, `f` is a player index (0 or 1).
##
## MATCH    match:intro {}                        round:start {round,countdown?}  round:fight {round,countdown?}
##          round:count {round,remaining}  # 3, 2, 1, omitted in training and quick starts
##          round:end {winner, perfect, ko}       match:end {winner}              match:reset {}
## MOVES    move:start {f, move, kind, clip?}            move:active {f, move, limb}     move:end {f, move}
##          limb: handL|handR|footL|footR|body|weapon      kind: light|medium|heavy|special|super|throw
##          clip: the clip the rules chose (jabC / crossC under 1.25 m gap, else the move's name); the view may be playing a stand-in
## CONTACT  hit {attacker, victim, pos, dir, power, kind, move, launch, counter, combo, damage, limb}
##          power 0..1 (light ~0.2, heavy ~0.6, super 1). dir = unit vector the victim is pushed along
##          block {attacker, victim, pos, dir, power, kind}       whiff {f, move, pos}
##          guardbreak {attacker, victim, pos, dir}
##          clash {pos, power, hold?, size?}   (hold: a small pulse of a beam clash under way; size: 0..1 of the usual)
## MOTION   footstep {f, pos, speed}   jump {f, pos}   land {f, pos, speed}   dash {f, pos, dir}   backdash {f, pos, dir}   airdash {f, pos, dir}
##          teleport {f, from, to}   teleport:mark {f, from, to, dur} (the destination, before arrival)     knockdown {f, pos, speed}   groundbounce {f, pos, speed}   wallbounce {f, pos, dir, speed}   slide {f, pos, dir, speed}
## ENERGY   charge:start {f}   charge:stop {f}   powerup {f, pos}
##          projectile:spawn {p}   projectile:hit {p, pos, victim (int or -1), blocked}   projectile:end {p}
##             p = {id, f, kind, pos, vel, radius, power, alive, ...}   live Dictionary, read p.pos every frame. kinds: orb wave spear + one per fighter, see game/roster.gd
##          beam:charge {b}   beam:start {b}   beam:hit {b, pos, victim}   beam:end {b}
##             b = {id, f, kind: super|ultimate, origin, dir, length, radius, power, phase: charge|fire|end, time}   live Dictionary
## SUPER    super:start {f, name, title, tier, ult?, long?, parts?, dual?}   super:beat {f, beat, pos, ult?, i?}   super:end {f}
##             tier 1 = super (1 bar), 2 = ultimate (3 bars).
##             Supers: beat = charge, beam | volley | wave.
##             Ultimates (game/ultdata.gd, DESIGN_MOVES.md section 4): one beat at the start of each part, beat = the part's name (charge, ultIn,
##             ult1..ult4, ultEnd; i = index among the parts played, -1 for charge), ult = the ultimate's name, f = the attacker, pos = attacker.
##             parts = the names that will play (the SHORT cut leaves some out). The clip of a part is its name, exactly as long as the part.
##          ult:fx {f, ult, name, i, pos, from, to, dur, long}   a prop or effect of a part: pos = victim's feet, from = attacker, to = victim,
##             dur = seconds left in the part. Names per part in game/ultdata.gd (fx = ...). name "map" = the ultimate's lasting mark
##             (the final strike; DESIGN_MOVES.md "Map:"), pos = on the ground under the victim.
##          The bolt of raiken's ultimate is a beam:* of kind ultimate pointing down.
## DOUBLE   dual:start {f, other}   dual:result {winner (-1 tie), a, b (presses of player 0, 1)}
##          super:start twice (dual = true for the answer), super:beat {f, ult = "dual", beat = dualCharge..dualLand, i, pos}, super:end twice
##          The lock shows in game.state.clash like a beam clash (p, flip, pos, t, dur).
## STAGE    stage:break {pos, from, to, dur}   stage:enter {stage}   (0 the sunset, 1 THE HOLLOW; also emitted with 0 when a new match starts after 1)
##          stage:switch {stage}   (the arena has just swapped the place behind the glass, between break and enter)
## FIGHTER  signature {f, id, phase, pos, ...}   a fighter's own mechanic (ice field, stance, slot reels, clone...), documented in game/roster.gd
## TIME     hitstop {ms}   slowmo {scale, ms}
## CAMERA   camera:cut {}  (temporal passes drop their history)   shake {amp, dur}
## MAP      world:break {kind, pos, size, dir, power}   world:land {kind, pos, size, speed}   (the arena emits: ruins crack, break and their pieces land)
## UI       ui:confirm {}  ui:move {}  setting {key, value}

var _map := {}
var _any: Array[Callable] = []
var history: Array[String] = []

func on(type: String, fn: Callable) -> void:
	if type == "*": _any.append(fn); return
	(_map.get_or_add(type, []) as Array).append(fn)

func off(type: String, fn: Callable) -> void:
	if type == "*": _any.erase(fn)
	elif _map.has(type): _map[type].erase(fn)

func emit(type: String, payload := {}) -> void:
	for fn: Callable in _map.get(type, []): fn.call(payload)
	for fn in _any: fn.call(type, payload)
	history.append(type)
	if history.size() > 200: history.remove_at(0)
