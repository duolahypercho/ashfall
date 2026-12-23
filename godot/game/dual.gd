extends RefCounted
## Two ultimates at once (DESIGN_MOVES.md section 5): charge, meet, a lock decided by presses, the world breaks, both fall into the
## other arena. Nobody is knocked out by it.

const K := preload("consts.gd")
const U := preload("ultdata.gd")
const Super := preload("supers.gd")

const SHARE := { win = 0.12, lose = 0.35, tie = 0.22 }          # of the other fighter's full ultimate

var dual := true
var long := true
var sim: RefCounted
var a: RefCounted          # who started
var v: RefCounted          # who answered
var i := -1
var pt := 0
var t := 0
var dir := 1.0             # from a toward v
var mid := 0.0
var lock: Dictionary = {}
var winner := -1           # player index, -1 = tie
var z := [0.0, 0.0]
var _from := [0.0, 0.0]

func _init(s: RefCounted, first: RefCounted, second: RefCounted) -> void:
	sim = s; a = first; v = second
	a.y = 0.0; a.py = 0.0; v.y = 0.0; v.py = 0.0
	for f in [a, v]:
		f.end_move(); f.go("cine"); f.vx = 0.0; f.vy = 0.0; f.invul = 9999; f.expression("shout")
	dir = 1.0 if v.x >= a.x else -1.0
	mid = clampf((a.x + v.x) / 2.0, -K.STAGE_X + 4.0, K.STAGE_X - 4.0)
	var u: Dictionary = v.c.ultimate
	sim.emit("super:start", { f = v.i, name = u.name, title = u.title, tier = 2, ult = u.name, long = true, dual = true, parts = U.DUAL.map(func(p): return p[0]) })
	sim.emit("dual:start", { f = a.i, other = v.i })
	sim.count("dual", "start")
	_begin(0)

func part_name() -> String: return U.DUAL[i][0]
func part_ticks() -> int: return U.DUAL[i][1]

func _begin(index: int) -> void:
	i = index; pt = 0
	var name := part_name()
	var length: float = part_ticks() * K.TICK
	_from = [a.x, v.x]
	sim.emit("super:beat", { f = a.i, ult = "dual", beat = name, i = i, pos = Vector3((a.x + v.x) / 2.0, 1.2, 0) })
	for f in [a, v]:
		# "both ultIn clips at once": each fighter's own entry
		f.play("ultIn" if name == "dualMeet" else name, { fade = 0.05, restart = true, loop = name == "dualLock", length = length })
	match name:
		"dualLock":
			lock = { t = 0, a = 0, b = 0, last = [-9, -9], p = 0.5, pos = Vector3(mid, 1.3, 0), size = 1.0, dur = part_ticks() }
			sim.clash = lock
			sim.slowmo(0.5, 500); sim.stop(120)
		"dualBreak":
			_settle()
			sim.emit("stage:break", { pos = Vector3((a.x + v.x) / 2.0, 1.3, 0), from = sim.stage, to = 1 - sim.stage, dur = length })
			sim.shake(1.4, 0.8); sim.slowmo(0.35, 600)
		"dualFall":
			sim.clear_field()
			sim.stage = 1 - sim.stage
			sim.emit("stage:enter", { stage = sim.stage })
			sim.count("dual", "stage")

## The presses are counted like a beam clash: player 0 is side a of the meter.
func _results() -> void:
	sim.clash = null
	var first: RefCounted = sim.fighters[0]; var other: RefCounted = sim.fighters[1]
	winner = 0 if lock.a > lock.b else (1 if lock.b > lock.a else -1)
	sim.count("dual", "tie" if winner < 0 else "won")
	sim.emit("dual:result", { winner = winner, a = lock.a, b = lock.b })
	sim.emit("clash", { pos = lock.pos, power = 1.0, size = 1.0, hold = false })

func _settle() -> void:
	for f in [a, v]:
		var o: RefCounted = f.opp()
		var share: float = SHARE.tie if winner < 0 else (SHARE.win if winner == f.i else SHARE.lose)
		var full: float = float(U.STRIKE_BASE[o.c.ultimate.finisher]) * o.c.ultimate.mult * sim.rate(o)
		var d := roundf(full * share)
		d = minf(d, maxf(0.0, f.hp - 1.0))          # nobody is knocked out by it
		f.hp -= d
		f.recover = maxf(f.hp, f.recover - d * 0.5)
		f.flash(Vector3.ONE, 1.0); f.expression("hurt")
		var vw: Variant = sim.view(f.i)
		if vw: vw.set_damage(1.0 - f.hp / f.max_hp)
		sim.emit("hit", { attacker = o.i, victim = f.i, pos = f.pos(f.c.height * 0.6), dir = Vector3(-f.facing, 0.3, 0).normalized(), power = 1.0 if share > 0.3 else 0.6, kind = "super", move = o.c.ultimate.name, launch = false, counter = false, combo = 1, damage = d, limb = "body" })

func _done() -> void:
	sim.clash = null
	for f in [a, v]:
		f.invul = 0
		sim.emit("super:end", { f = f.i })
	sim.cine = null

func abort() -> void:
	_done()
	for f in [a, v]:
		if f.state == "cine": f.neutral()

func update() -> void:
	t += 1; pt += 1
	var n := part_ticks()
	var u := clampf(float(pt) / n, 0.0, 1.0)
	var smooth := u * u * (3.0 - 2.0 * u)
	var close: float = (a.c.half + v.c.half) / 2.0 + 0.3          # half distance with the powers between them
	var side := [-dir, dir]
	var who := [a, v]
	for k in 2:
		var f: RefCounted = who[k]
		match part_name():
			"dualCharge": f.x = lerpf(_from[k], mid + side[k] * 2.6, smooth)
			"dualMeet": f.x = lerpf(_from[k], mid + side[k] * close, u * u)
			"dualLock": f.x = mid + side[k] * close + (lock.p - 0.5) * dir * 2.2
			"dualBreak":
				f.x = _from[k] + side[k] * 0.5 * smooth
				f.y = 0.8 * smooth
			"dualFall":
				f.x = lerpf(_from[k], mid + side[k] * 2.2, smooth)
				f.y = 0.8 + 2.4 * sin(u * PI * 0.5)
			"dualLand":
				f.x = mid + side[k] * 2.2
				f.y = maxf(0.0, 3.2 * (1.0 - u * u * 1.6))
				if pt == int(n * 0.8): sim.emit("land", { f = f.i, pos = f.pos(), speed = 14.0 })
		f.x = clampf(f.x, -K.STAGE_X + f.c.half, K.STAGE_X - f.c.half)
		f.facing = side[1 - k]
	if part_name() == "dualLock":
		lock.t = pt
		Super.count_presses(sim, lock)
		var shown: float = lock.p + sin(pt * 0.11) * 0.03 * maxf(0.0, 1.0 - float(pt) / n)
		lock.pos = Vector3((a.x + v.x) / 2.0 + (shown - 0.5) * dir * 0.8, 1.3, 0)
		if pt % 7 == 1:
			sim.emit("clash", { pos = lock.pos, power = 1.0, size = 1.0, hold = pt > 1 }); sim.shake(0.6, 0.2)
	if pt < n: return
	if part_name() == "dualLock": _results()
	if i + 1 < U.DUAL.size():
		_begin(i + 1)
		return
	for f in [a, v]:
		f.y = 0.0; f.py = 0.0; f.face(); f.neutral()
	_done()
	for f in [a, v]: f.invul = 20
