extends RefCounted
## Plays one ultimate from its table in ultdata.gd: charge -> entry (guard or sidestep it) -> the fighter's own scene.
## The LONG cut only when it will end the round; the SHORT one plays the parts marked s, with the same total damage.

const K := preload("consts.gd")
const U := preload("ultdata.gd")

const ROOM := 4.5          # the anchor keeps this far from the stage walls, so the scene fits

var dual := false
var sim: RefCounted
var a: RefCounted
var v: RefCounted
var id := ""
var parts: Array = []
var i := -1                # part index; -1 = charge
var pt := 0                # ticks inside the part
var t := 0                 # ticks since the start
var long := false
var guaranteed := false
var caught := false        # the entry connected
var dir := 1.0
var _held := false                      # the victim is already staggering through parts without a strike
var anchor := 0.0
var contact := 1.0         # centre distance of two bodies touching
var total := 0.0
var weight_all := 1.0
var weight_done := 0.0
var dealt := 0.0
var z := [0.0, 0.0]        # depth offsets by player index, presentation only
var beam: Variant = null
var _a_keys: Array = []
var _v_keys: Array = []

func _init(s: RefCounted, attacker: RefCounted) -> void:
	sim = s; a = attacker; v = a.opp(); id = a.id
	var u: Dictionary = a.c.ultimate
	total = float(U.STRIKE_BASE[u.finisher]) * u.mult * sim.rate(a)
	long = v.hp <= roundf(total)
	parts = U.parts_of(id, long)
	weight_all = 0.0
	for p in parts:
		for k in p.get("hits", []).size(): weight_all += _weight(p, k)
	contact = a.c.half + v.c.half
	# cancelled into from a combo: the victim is already reeling and cannot guard it
	guaranteed = v.state == "hitstun" or v.state == "launched"
	a.face(); dir = a.facing
	a.go("cine"); a.vx = 0.0; a.vy = 0.0; a.y = 0.0; a.py = 0.0; a.invul = 9999
	a.play("ultCharge", { fade = 0.08, restart = true, startup = U.CHARGE * K.TICK, length = U.CHARGE * K.TICK })
	a.expression("shout")
	if v.state == "charge":
		sim.emit("charge:stop", { f = v.i }); v.neutral()
	sim.emit("super:start", { f = a.i, name = u.name, title = u.title, tier = 2, ult = u.name, long = long, parts = parts.map(func(p): return p.n) })
	_beat("charge")
	sim.slowmo(0.6, 260)
	sim.shake(0.3, 0.8)

static func _weight(p: Dictionary, k: int) -> float:
	var w: Variant = p.get("w", 1.0)
	return float(w[k]) if w is Array else float(w)

func part() -> Dictionary: return parts[i] if i >= 0 and i < parts.size() else {}
func part_name() -> String: return "charge" if i < 0 else String(part().n)

func _beat(name: String) -> void: sim.emit("super:beat", { f = a.i, ult = a.c.ultimate.name, beat = name, i = i, pos = a.pos(1.2) })

func _fx(name: String) -> void:
	sim.emit("ult:fx", { f = a.i, ult = a.c.ultimate.name, name = name, i = i, pos = Vector3(v.x, v.y, 0), from = a.pos(a.c.height * 0.7, 0.5), to = v.pos(v.c.height * 0.6), dur = (int(part().t) - pt) * K.TICK, long = long })

func _strike(p: Dictionary, k: int, limb := "handR") -> void:
	weight_done += _weight(p, k)
	var sum := roundf(total * weight_done / weight_all)
	var d := sum - dealt
	dealt = sum
	var at: Vector3 = sim.contact_point(v, a.pos(a.c.height * 0.65, 0.9))
	a.combo += 1; a.combo_damage += d; a.combo_hold = 100
	v.hp = maxf(0.0, v.hp - d)
	v.recover = maxf(v.hp, v.recover - d * 0.5)
	var vc: String = p.get("vc", "hitHeavy")
	v.play(vc, { fade = 0.02, restart = true })
	var last := weight_done >= weight_all - 0.001
	var power: float = 1.0 if last else p.get("p", 0.5)
	v.flash(Vector3.ONE, 1.0 if power > 0.8 else 0.45); v.expression("hurt")
	var vw: Variant = sim.view(v.i)
	if vw: vw.set_damage(1.0 - v.hp / v.max_hp)
	var up: bool = vc == "launch"
	var ground: bool = p.get("ground", false)
	var way := Vector3(dir * 0.25, 1, 0) if up else (Vector3(dir * 0.2, -1, 0) if ground else Vector3(dir, 0.15, 0))
	sim.emit("hit", { attacker = a.i, victim = v.i, pos = at, dir = way.normalized(), power = power, kind = "super", move = a.c.ultimate.name, launch = up, counter = false, combo = a.combo, damage = d, limb = limb })
	sim.stop(190.0 if last else (60.0 if long else 35.0) + power * 50.0)
	sim.shake(power * 0.7, 0.18)
	if last:
		sim.slowmo(0.35, 650 if long else 220)
		sim.shake(1.3 if long else 0.9, 0.7)
		sim.emit("ult:fx", { f = a.i, ult = a.c.ultimate.name, name = "map", i = i, pos = Vector3(v.x, 0, 0), from = a.pos(), to = v.pos(), dur = 0.0, long = long })

func _end_beam() -> void:
	if beam != null and beam.phase != "end":
		beam.phase = "end"; beam.time = 0.0; sim.emit("beam:end", { b = beam })
	beam = null

func _release() -> void:
	_end_beam()
	a.invul = 0
	sim.emit("super:end", { f = a.i })
	sim.cine = null

func abort() -> void:
	_release()
	if a.state == "cine": a.neutral()
	if v.state == "cine": v.neutral()

func update() -> void:
	t += 1; pt += 1
	if i < 0:
		# the victim is held by the flash; a jumping one drifts back down
		v.vx = 0.0; v.y = maxf(0.0, v.y - 2.5 * K.TICK)
		if pt >= U.CHARGE: _begin(0)
		return
	var p := part()
	_move(p)
	for f in p.get("fx", []):
		if int(f[0]) == pt: _fx(f[1])
	if p.get("beam", false): _bolt(p)
	var hits: Array = p.get("hits", [])
	if i == 0:
		if pt >= int(p.t):
			if not _judge_entry(): return
			caught = true
			_strike(p, 0)
	else:
		var k := hits.find(pt)
		if k >= 0: _strike(p, k, ["handR", "handL", "footR", "handL", "footL"][k % 5])
	if pt >= int(p.t):
		if i + 1 < parts.size(): _begin(i + 1)
		else: _finish()

## Guard or step off the line as the entry arrives.
func _judge_entry() -> bool:
	var evaded: bool = v.state == "sidestep" and v.t <= 22
	var guard: bool = not guaranteed and (v.pad().is_down("guard") or v.pad().is_down("right" if dir > 0.0 else "left"))
	if not (guard or evaded or (v.y > 1.2 and not guaranteed)): return true
	if guard and not evaded and v.y < 0.01:
		v.go("idle")
		sim.block(a, v, { damage = 60.0, push = 7.0, power = 0.8, kind = "super", move = a.c.ultimate.name, blockstun = 26, guard = 45, chip = 0.5, hitstop = 120 })
	elif v.state == "cine": v.neutral()
	a.go("recoil"); a.stun = 42; a.vx = -dir * 4.0
	a.play("land", { restart = true })
	_release()
	return false

func _begin(index: int) -> void:
	_end_beam()
	i = index; pt = 0
	var p := part()
	var n: int = p.t
	if i == 1:
		v.end_move()
		v.go("cine"); v.vx = 0.0; v.vy = 0.0
		a.combo = 0; a.combo_damage = 0.0
		anchor = clampf(v.x, -K.STAGE_X + ROOM, K.STAGE_X - ROOM)
	# movement keys begin where the two are now
	var free: bool = p.get("free", false) or p.has("hold")
	var ax: float
	if free: ax = (a.x - anchor) * dir
	else:
		var gap: float = (a.x - v.x) * dir
		ax = gap - contact if gap >= contact else (gap + contact if gap <= -contact else (0.01 if gap > 0.0 else -0.01))
	_a_keys = [[0, ax, a.y, "", z[a.i]]] + p.get("a", [])
	var vx: float = (v.x - anchor) * dir
	var keys: Array = p.get("v", [])
	if i == 0: _v_keys = []
	elif keys.is_empty(): _v_keys = [[0, vx, v.y, "", 0.0], [mini(n, 14), 0.0, v.y if v.y > 0.05 else 0.0, "", 0.0]]
	else: _v_keys = [[0, vx, v.y, "", 0.0]] + keys
	_beat(p.n)
	var hits: Array = p.get("hits", [])
	var strike: int = hits[0] if not hits.is_empty() else 0
	# the clip is exactly as long as the part, its contact on the first strike
	var o := { fade = 0.03, restart = true, loop = false, length = n * K.TICK }
	if strike > 0:
		o.startup = strike * K.TICK; o.active = minf(4.0, n - strike) * K.TICK; o.recovery = maxf(0.0, n - strike - 4) * K.TICK
	a.play(p.n, o)
	var vs: Array = p.get("vs", [])
	if not vs.is_empty() and not _held: v.play(vs[0], { fade = 0.12, restart = true, loop = false, length = int(vs[1]) * K.TICK })
	_held = not vs.is_empty()
	if i == 0: sim.emit("dash", { f = a.i, pos = a.pos(), dir = Vector3(dir, 0, 0) })

static func _sample(keys: Array, at: int) -> Array:
	var prev: Array = keys[0]
	for k in range(1, keys.size()):
		var key: Array = keys[k]
		var ease: String = key[3] if key.size() > 3 else ""
		if at < int(key[0]):
			if ease == "!": return [float(prev[1]), float(prev[2]), _z(prev), false]
			var u := clampf(float(at - int(prev[0])) / maxf(1.0, int(key[0]) - int(prev[0])), 0.0, 1.0)
			u = u * u if ease == "in" else (1.0 - (1.0 - u) * (1.0 - u) if ease == "out" else u * u * (3.0 - 2.0 * u))
			return [lerpf(prev[1], key[1], u), lerpf(prev[2], key[2], u), lerpf(_z(prev), _z(key), u), false]
		if at == int(key[0]) and ease == "!": return [float(key[1]), float(key[2]), _z(key), true]
		prev = key
	return [float(prev[1]), float(prev[2]), _z(prev), false]

static func _z(key: Array) -> float: return float(key[4]) if key.size() > 4 else 0.0

func _move(p: Dictionary) -> void:
	var ak := _sample(_a_keys, pt)
	a.y = maxf(0.0, ak[1]); z[a.i] = ak[2]
	var hold: Array = p.get("hold", [])
	if i == 0:
		# the entry: the victim is still loose (guard, sidestep), the attacker travels to them
		v.vx = 0.0; v.y = maxf(0.0, v.y - 4.0 * K.TICK)
		if v.pad().take("sidestep") and v.state in ["idle", "walk", "block", "crouch"]: v.sidestep()
		if v.state == "sidestep": v.t += 1
		a.x = v.x + dir * (signf(ak[0]) * (contact + absf(ak[0])))
	elif not hold.is_empty():
		a.x = anchor + dir * ak[0]
		var u := clampf(pt / 8.0, 0.0, 1.0)
		var from: Array = _v_keys[0]
		v.x = lerpf(anchor + dir * from[1], a.x + dir * hold[0], u)
		v.y = maxf(0.0, lerpf(from[2], a.y + hold[1], u))
	else:
		var vk := _sample(_v_keys, pt)
		v.x = anchor + dir * vk[0]; v.y = maxf(0.0, vk[1]); z[v.i] = vk[2]
		if vk[3]: v.px = v.x; v.py = v.y
		if p.get("free", false): a.x = anchor + dir * ak[0]
		else: a.x = v.x + dir * (signf(ak[0]) * (contact + absf(ak[0])))
	_keep_apart(not hold.is_empty())
	if ak[3]:
		a.px = a.x; a.py = a.y
	var face: String = p.get("face", "")
	var toward: float = signf(v.x - a.x)
	if toward == 0.0: toward = dir
	a.facing = -toward if face == "away" else (dir if face == "walk" else toward)
	v.facing = -toward

## On stage, and never inside each other unless one holds the other (or they pass each other in depth).
func _keep_apart(holding: bool) -> void:
	var la: float = K.STAGE_X - a.c.half; var lv: float = K.STAGE_X - v.c.half
	v.x = clampf(v.x, -lv, lv); a.x = clampf(a.x, -la, la)
	if holding or absf(z[a.i] - z[v.i]) > 0.6 or absf(a.y - v.y) >= 1.25: return
	if absf(a.x - v.x) >= contact - 0.001: return
	var side: float = signf(a.x - v.x)
	if side == 0.0: side = -dir
	a.x = v.x + side * contact
	if absf(a.x) > la:
		a.x = clampf(a.x, -la, la); v.x = clampf(a.x - side * contact, -lv, lv)

## A bolt from the sky on the strike.
func _bolt(p: Dictionary) -> void:
	var at: int = p.hits[0]
	if pt == 8:
		beam = { id = sim.next_id, f = a.i, kind = "ultimate", origin = Vector3(v.x, 14.0, 0), dir = Vector3.DOWN, length = 0.0, radius = a.c.ultimate.radius, power = 1.0, phase = "charge", time = 0.0, clash = false }
		sim.next_id += 1
		sim.beams.append(beam)
		sim.emit("beam:charge", { b = beam })
	if beam == null: return
	if beam.phase == "charge": beam.origin = Vector3(v.x, 14.0, 0)
	if pt == at:
		beam.phase = "fire"; beam.time = 0.0
		sim.emit("beam:start", { b = beam })
		sim.shake(1.0, 0.6)
	if pt >= at and beam.phase == "fire":
		beam.length = minf(14.0, beam.length + 7.0)
		if pt == at: sim.emit("beam:hit", { b = beam, pos = v.pos(1.0), victim = v.i })
	if pt == at + 12: _end_beam()

func _finish() -> void:
	z = [0.0, 0.0]
	a.y = 0.0; a.py = 0.0; v.y = 0.0; v.py = 0.0
	a.go("recoil"); a.stun = 20; a.vx = 0.0
	v.go("knockdown"); v.vx = 0.0
	v.play("knockdown", { fade = 0.1, restart = true })
	sim.combo_end(v)
	_release()
