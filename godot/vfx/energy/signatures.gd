extends RefCounted
## The fighters' own mechanics (event "signature" {f, id, phase, pos, ...}). Each id draws one unmistakable picture; the ones that
## stay in the world are kept until a closing phase arrives or their time runs out.

const Kit := preload("kit.gd")
const Arcs := preload("arcs.gd")
const Aura := preload("aura.gd")
const Styles := preload("styles.gd")
const Props := preload("props.gd")
const CLOSING := ["end", "off", "break", "crumble", "vanish", "melt", "stop", "expire", "cancel"]

class Item extends RefCounted:
	var id := ""; var f := 0; var pos := Vector3.ZERO; var age := 0.0; var dur := 1.0; var seed := 0.0; var tick := 0.0
	var damage := 0.0; var radius := 1.0; var target := Vector3.ZERO
	var symbols := [0, 0, 0]; var stopped := [false, false, false]; var manual := false
	var light: Registries.Light

var kit: Kit
var arcs: Arcs
var aura: Aura
var props: Props
var items: Array[Item] = []
var views: Array = []
var ghost := Callable()        # ghost.call(f): an afterimage of fighter f

func _init(k: Kit, a: Arcs, au: Aura) -> void:
	kit = k; arcs = a; aura = au

func _find(id: String, f: int) -> Item:
	for i in items:
		if i.id == id and i.f == f: return i
	return null

func _drop(it: Item) -> void:
	if it.light: it.light.remove()
	items.erase(it)

func _new(id: String, f: int, pos: Vector3, dur: float) -> Item:
	var old := _find(id, f)
	if old and id != "wall": _drop(old)
	var it := Item.new(); it.id = id; it.f = f; it.pos = pos; it.dur = dur; it.seed = randf()
	items.append(it)
	return it

func clear() -> void:
	for i in items:
		if i.light: i.light.remove()
	items.clear()

func _facing(f: int) -> float: return views[f].facing if f < views.size() else 1.0

func event(e: Dictionary) -> void:
	if views.size() < 2: return
	var id := str(e.get("id", "")); var f: int = e.get("f", 0); var phase := str(e.get("phase", "start"))
	var v: Node3D = views[f]
	var pos: Vector3 = e.get("pos", v.get_point("chest"))
	var closing := CLOSING.has(phase)
	var col := Palette.of(f)
	match id:
		"wall": _wall(e, f, pos, phase, closing)
		"clone": _clone(e, f, pos, phase, closing, v)
		"tornado":
			if closing:
				var it := _find(id, f)
				if it: it.age = maxf(it.age, it.dur - 0.25)
				return
			if phase in ["spawn", "lift", "return"]:
				_twist(f, pos, phase)
				return
			var it := _new(id, f, pos, float(e.get("dur", 2.0)))
			it.light = kit.hold(pos + Vector3(0, 1.0, 0.4), col.hot, 7.0, 6.0)
			kit.decals.add(0, pos, 2.6, 0.4, f, 0.8, 1.2, 0.3)
			for i in 10:
				var a := i * TAU / 10.0
				kit.needle(Vector3(pos.x + cos(a) * 0.9, 0.1 + randf() * 0.4, pos.z + sin(a) * 0.9), Vector3(-sin(a) * 6.0, 2.0 + randf() * 3.0, cos(a) * 6.0), 0.6, 0.022, 0.3, f, 5.0)
		"icefield":
			if closing:
				var it := _find(id, f)
				if it:
					for i in 14: _ice_spark(it, f)
					it.age = maxf(it.age, it.dur - 0.2)
				return
			var radius := float(e.get("radius", 2.4)); var dur := float(e.get("dur", 4.0))
			var it := _new(id, f, Vector3(pos.x, 0, pos.z), dur); it.radius = radius
			kit.decals.add(2, it.pos, radius, dur, f, 1.0)
			kit.decals.add(0, it.pos, radius * 1.3, 0.4, f, 1.0, 1.2, 0.3)
			kit.ring(it.pos + Vector3(0, 0.5, 0), radius * 0.8, 0.28, f, 0.09, 0.3, Vector3.UP)
			for i in 16: _ice_spark(it, f)
			it.light = kit.hold(it.pos + Vector3(0, 0.7, 0.5), col.hot, 6.0, radius * 2.4, 0.1)
		"stance":
			var it := _find(id, f)
			if phase in ["catch", "counter", "trigger", "success", "hit"]:
				var at: Vector3 = v.get_point("chest")
				kit.core(at, 0.55, 0.06, f, 0.0, 0.5)
				kit.ring(at, 1.6, 0.24, f, 0.07, -0.4)
				for i in 2:
					var sl := kit.shots.add(Kit.SLASH, at, 0.2, f)
					sl.box(0.95, 0.4, 1.05, 0.42); sl.alpha = 0.8; sl.ang = 0.6 if i else 2.5; sl.p0 = 0.14 if i else -0.14; sl.pull = 0.7
				for i in 16: kit.piece(Kit.CRYSTAL if i % 2 else Kit.FLAKE, at, kit.screen_dir(TAU * i / 16.0) * (5.0 + randf() * 5.0), 0.12, 0.35, f, 2.0, 4.0)
				kit.flash(at + Vector3(0, 0, 0.6), col.hot, 150.0, 8.0, 0.25)
				if it: _drop(it)
				return
			if closing:
				if it: _drop(it)
				return
			it = _new(id, f, v.get_point("chest"), float(e.get("dur", 1.2)))
			it.light = kit.hold(it.pos + Vector3(0, 0, 0.6), col.hot, 5.0, 4.0, 0.1)
		"extend":
			if closing: return
			var it := _new(id, f, v.get_point("handR"), float(e.get("dur", 0.42))); it.radius = float(e.get("reach", 3.0))
			it.target = it.pos + Vector3(_facing(f) * it.radius, 0, 0)
			kit.star(it.target, 0.65, 0.18, f, 0.0 if _facing(f) > 0 else PI, 11, 1.0)
			kit.ring(it.target, 0.75, 0.2, f, 0.08, 0.4, Vector3(1, 0, 0.55))
			for i in 4:
				var k := kit.shots.add(Kit.CLOUD, it.pos.lerp(it.target, 0.25 + i * 0.22) + Vector3(0, Kit.rnd(0.25), 0), 0.45, f)
				k.delay = i * 0.025; k.box(0.1, 0.08, 0.3, 0.22); k.vel = Vector3(0, 0.3, 0); k.pull = -0.15
			kit.flash(it.target + Vector3(0, 0, 0.6), col.hot, 60.0, 6.0, 0.2)
		"orbs": _orbs(e, f, pos, phase, closing, v)
		"laser":
			if closing:
				var old := _find(id, f)
				if old: _drop(old)
				return
			if phase == "fire":
				var a: Vector3 = e.get("from", pos)
				var b: Vector3 = e.get("to", a + Vector3(_facing(f) * 14.0, 0, 0))
				var dirx := (b - a).normalized()
				var s := kit.shots.add(Kit.NEEDLE, a.lerp(b, 0.5), 0.09, f); s.face = Kit.AXIS; s.dir = dirx; var half := a.distance_to(b) * 0.5; s.box(half, 0.07, half, 0.03)
				kit.core(a, 0.35, 0.05, f)
				return
			var it := _new(id, f, pos, float(e.get("dur", 0.8)))
			it.radius = 1.0 if e.has("from") else 0.0
			if e.has("from"): it.pos = e.from
			it.target = e.get("to", Vector3.ZERO)
			it.light = kit.hold(pos, col.accent, 4.0, 3.0, 0.0)
		"reload":
			var it := _find(id, f)
			if closing or phase in ["done", "ready"]:
				if it:
					it.age = maxf(it.age, it.dur - 0.25); it.stopped = [true, true, true]
					kit.ring(v.get_point("head") + Vector3(0, 0.45, 0), 0.7, 0.2, f, 0.08, 0.5)
				return
			it = _new(id, f, pos, float(e.get("dur", 1.4)))
			var at: Vector3 = v.get_point("weapon")
			for i in 6: kit.piece(Kit.CARTRIDGE, at, Vector3(-_facing(f) * (0.5 + randf()), 1.5 + randf() * 1.5, Kit.rnd(0.8)), 0.05, 0.55, f, 11.0, 0.5).p0 = 0.0
			for i in 5:
				var k := kit.shots.add(Kit.SMOKE, at + Vector3(_facing(f) * 0.2, 0, 0), 0.6, f)
				k.delay = i * 0.07; k.vel = Vector3(_facing(f) * 0.3, 0.8, 0); k.size(0.06, 0.22); k.p0 = 1.0; k.alpha = 0.7
		"reels": _reels(e, f, pos, phase, closing)
		"slam": _slam(e, f, pos, phase, closing)
		"burn": _burn(e, f, pos, phase)
		"cancel": _cancel(f, v)
		"sidestep": _sidestep(f, v)
		"armor": _armor(f, v, pos)
		"escape": _escape(e, f, phase, v)

func _wall(e: Dictionary, f: int, pos: Vector3, phase: String, closing: bool) -> void:
	var it: Item = null
	var best := 1e9
	for i in items:
		if i.id == "wall" and i.f == f and absf(i.pos.x - pos.x) < best: it = i; best = absf(i.pos.x - pos.x)
	var col := Palette.of(f)
	if closing:
		if not it: return
		var at := it.pos + Vector3(0, 0.8, 0)
		if not props.has("stone_wall"): kit.star(at, 1.4, 0.2, f, 0.3, 13)
		for i in (8 if props.has("stone_wall") else 26): kit.piece(Kit.ROCK, it.pos + Vector3(Kit.rnd(0.6), 0.1 + randf() * 1.7, Kit.rnd(0.2)), Vector3(Kit.rnd(4.0), randf() * 4.0, Kit.rnd(2.0)), 0.06 + randf() * 0.13, 0.55 + randf() * 0.3, f, 12.0, 1.0)
		for i in (0 if props.has("stone_wall") else 6):
			var k := kit.shots.add(Kit.SMOKE, it.pos + Vector3(Kit.rnd(0.7), 0.3, 0.2), 0.7, f)
			k.vel = Vector3(Kit.rnd(2.0), 0.7, 0); k.drag = 3.0; k.size(0.25, 0.75); k.p0 = 1.0; k.alpha = 0.75
		kit.flash(at + Vector3(0, 0, 0.6), col.accent, 90.0, 7.0, 0.3)
		_drop(it)
	elif phase in ["hit", "crack", "damage"]:
		if not it: return
		it.damage = minf(1.0, it.damage + 0.6)
		var at := it.pos + Vector3(0, 0.9, 0.25)
		kit.core(at, 0.6, 0.07, f)
		for i in 10: kit.piece(Kit.SHARD, at, Vector3(Kit.rnd(4.0), 1.0 + randf() * 3.0, randf() * 2.0), 0.06, 0.35, f, 11.0, 2.0)
		kit.flash(at, col.accent, 50.0, 5.0, 0.2)
	else:
		it = _new("wall", f, Vector3(pos.x, 0, pos.z), float(e.get("duration", 8.0)))
		kit.decals.add(0, it.pos, 2.0, 0.35, Kit.NEUTRAL, 0.7, 1.2, 0.3)
		kit.decals.add(1, it.pos, 1.6, 3.0, f, 1.0, 1.4)
		for i in 14: kit.piece(Kit.ROCK, it.pos + Vector3(Kit.rnd(0.7), 0.05, 0.2), Vector3(Kit.rnd(3.0), 2.0 + randf() * 4.0, randf() * 1.5), 0.05 + randf() * 0.08, 0.5, f, 14.0, 1.0)
		it.light = kit.hold(it.pos + Vector3(0, 0.25, 0.7), col.accent, 7.0, 3.5, 0.3)

func _clone(e: Dictionary, f: int, pos: Vector3, phase: String, closing: bool, v: Node3D) -> void:
	var col := Palette.of(f)
	var at := Vector3(pos.x, pos.y if pos.y > 0.4 else pos.y + 1.0, pos.z)
	var monkey: bool = Core.fighter_ids[f] == "wukong"
	if phase == "strike":
		var dirx: float = float(e.get("facing", 1.0))
		var s := kit.shots.add(Kit.SWOOSH, at + Vector3(dirx * 0.7, 0.15, 0.1), 0.24, f)
		s.box(0.45 * dirx, 0.5, 0.65 * dirx, 0.7); s.pull = 0.4
		kit.ring(at, 0.9, 0.18, f, 0.07, 0.4)
		kit.needle(at + Vector3(0, 0.15, 0.1), Vector3(dirx * 9.0, 0, 0), 0.9, 0.05, 0.16, f, 7.0)
		return
	if closing or phase in ["hit", "pop"]:
		aura.drop_clones(f)
		var it := _find("clone", f)
		if it: at = it.pos; _drop(it)
		_puff(f, at, monkey, 1.0)
		return
	var it := _new("clone", f, at, float(e.get("dur", 1.2)))
	var pelvis: Vector3 = v.get_point("pelvis")
	aura.clone(f, v, it.dur, Vector3(at.x - pelvis.x, at.y - 1.0 - (pelvis.y - 0.92) * 0.0, at.z - pelvis.z) * Vector3(1, 0, 1) + Vector3(0, at.y - 1.0, 0))
	_puff(f, at, monkey, 0.7)
	it.light = kit.hold(at + Vector3(0, 0, 0.6), col.hot, 5.0, 4.0, 0.3)

## Where a clone appears or pops: a burst of black feathers, or of golden hair and clouds.
func _puff(f: int, at: Vector3, monkey: bool, amount: float) -> void:
	if monkey:
		for i in int(9 * amount):
			var a := i * TAU / (9.0 * amount)
			var k := kit.shots.add(Kit.CLOUD, at + Vector3(cos(a) * 0.15, sin(a) * 0.35, 0.1), 0.45, f)
			k.vel = Vector3(cos(a) * 2.6, sin(a) * 2.2, 0); k.drag = 4.0; k.box(0.14 * signf(cos(a) + 0.01), 0.1, 0.42 * signf(cos(a) + 0.01), 0.31); k.pull = 0.5
		for i in 22: kit.needle(at, kit.screen_dir(randf() * TAU) * (2.0 + randf() * 5.0) + Vector3(0, -0.5, 0), 0.25 + randf() * 0.3, 0.011, 0.4, f, 5.0)
	else:
		for i in int(26 * amount): kit.piece(Kit.FEATHER, at + Vector3(Kit.rnd(0.25), Kit.rnd(0.7), Kit.rnd(0.2)), Vector3(Kit.rnd(3.5), Kit.rnd(2.5) + 1.0, Kit.rnd(1.5)), 0.13 + randf() * 0.14, 0.6 + randf() * 0.4, f, 2.5, 3.5).sy0 *= 0.55; kit.shots.spec.sy1 *= 0.55
		for i in 3:
			var k := kit.shots.add(Kit.SMOKE, at + Vector3(Kit.rnd(0.2), Kit.rnd(0.6), 0), 0.3, f)
			k.size(0.1, 0.26); k.alpha = 0.75
	kit.ring(at, 1.2 * amount + 0.3, 0.22, f, 0.07, 0.4)
	kit.flash(at + Vector3(0, 0, 0.7), Palette.of(f).hot, 60.0 * amount, 6.0, 0.2)

func _orbs(e: Dictionary, f: int, pos: Vector3, phase: String, closing: bool, v: Node3D) -> void:
	var col := Palette.of(f)
	if e.has("p"):
		kit.ring(pos, 0.9, 0.22, f, 0.09, 0.4)
		if phase == "broken":
			for i in 10: kit.piece(Kit.JADE, pos, kit.screen_dir(TAU * i / 10.0) * (2.0 + randf() * 3.0), 0.07, 0.35, f, 5.0, 3.0).p0 = 1.0
		elif phase == "hang":
			kit.core(pos, 0.45, 0.1, f); kit.decals.add(0, pos, 1.1, 0.5, f, 0.7, 1.2, 0.2)
		else:
			for i in 6: kit.needle(pos, kit.screen_dir(TAU * i / 6.0) * 5.0, 0.35, 0.016, 0.18, f, 5.0)
		kit.flash(pos + Vector3(0, 0, 0.5), col.hot, 40.0, 5.0, 0.2)
		return
	if phase in ["return", "recall"]:
		var it := _new("orbs", f, pos, 0.4); it.target = v.get_point("chest"); it.damage = 1.0
		kit.ring(pos, 0.9, 0.2, f, 0.09, 0.4)
		for i in 6: kit.needle(pos, (it.target - pos).normalized() * (6.0 + i) + Vector3(0, Kit.rnd(1.5), 0), 0.5, 0.018, 0.2, f, 3.0)
		kit.flash(pos + Vector3(0, 0, 0.5), col.hot, 40.0, 5.0, 0.2)
		return
	if closing or phase == "hit":
		var it := _find("orbs", f)
		if it: _drop(it)
		kit.ring(pos, 1.0, 0.22, f, 0.1, 0.4)
		for i in 10: kit.piece(Kit.JADE, pos, kit.screen_dir(TAU * i / 10.0) * (2.0 + randf() * 3.0), 0.07, 0.35, f, 5.0, 3.0).p0 = 1.0
		kit.flash(pos + Vector3(0, 0, 0.5), col.hot, 45.0, 5.0, 0.2)
		return
	var it := _new("orbs", f, pos, float(e.get("duration", 1.6)))
	kit.core(pos, 0.45, 0.1, f)
	kit.ring(pos, 0.9, 0.24, f, 0.08, 0.4)
	kit.decals.add(0, pos, 1.1, 0.4, f, 0.6, 1.2, 0.2)
	it.light = kit.hold(pos, col.hot, 6.0, 4.0, 0.15)

func _reels(e: Dictionary, f: int, pos: Vector3, phase: String, closing: bool) -> void:
	var it := _find("reels", f)
	if closing:
		if it: it.age = maxf(it.age, it.dur - 0.2)
		return
	var col := Palette.of(f)
	if phase == "heal": _heal(f); return
	if phase == "dud":
		for i in 8:
			var k := kit.shots.add(Kit.SMOKE, views[f].get_point("head") + Vector3(Kit.rnd(0.6), 0.55 + Kit.rnd(0.15), 0.2), 0.7, f)
			k.vel = Vector3(Kit.rnd(0.5), 0.9, 0); k.size(0.1, 0.3); k.p0 = 1.0
		return
	if not it or phase in ["start", "spin", "pull"]:
		it = _new("reels", f, pos, float(e.get("dur", 2.0)))
		it.symbols = [0, 2, 3]
		it.light = kit.hold(pos + Vector3(0, 0.8, 0.8), col.main, 7.0, 5.0, 0.5)
		for i in 14: kit.needle(views[f].get_point("head"), kit.screen_dir(TAU * i / 14.0) * 6.0, 0.4, 0.018, 0.2, f, 6.0)
	var preset: Variant = e.get("symbols", null)
	if preset is Array:
		for i in mini(3, preset.size()): it.symbols[i] = _symbol(preset[i])
	if phase.begins_with("stop"):
		it.manual = true
		var idx: int = phase.substr(4).to_int() - 1 if phase.length() > 4 else int(e.get("reel", it.stopped.find(false)))
		if idx >= 0 and idx < 3:
			if e.has("symbol"): it.symbols[idx] = _symbol(e.symbol)
			_stop_reel(it, idx)
	if phase in ["result", "payout"]:
		it.stopped = [true, true, true]; it.age = maxf(it.age, it.dur - 0.9)
		if str(e.get("result", "")) != "dud":
			var top: Vector3 = views[f].get_point("head") + Vector3(0, 0.6, 0)
			kit.ring(top, 0.8, 0.3, f, 0.06, 0.5)
			for i in 16: kit.piece(Kit.COIN, top, Vector3(Kit.rnd(4.0), 2.0 + randf() * 4.0, Kit.rnd(1.5)), 0.065, 0.7, f, 11.0, 1.0)
			kit.flash(it.pos + Vector3(0, 0.8, 0.8), col.hot, 110.0, 8.0, 0.4)

static func _symbol(x: Variant) -> int:
	if x is int: return x
	return { seven = 0, cherry = 1, bar = 2, star = 3, miss = 4, coin = 5, coins = 5, desk = 6, slam = 6, heart = 7, heal = 7, skull = 8, dud = 8 }.get(str(x), 3)

func _heal(f: int) -> void:
	var v: Node3D = views[f]
	var at: Vector3 = v.global_position
	kit.decals.add(0, at, 1.6, 0.6, f, 1.0, 1.2, 0.3)
	for i in 3: kit.ring(at + Vector3(0, 0.4 + i * 0.5, 0), 0.75, 0.4, f, 0.08, 0.0, Vector3.UP).delay = i * 0.1
	for i in 18:
		var s := kit.shots.add(Kit.SYMBOL, at + Vector3(Kit.rnd(0.55), 0.2 + randf() * 1.2, Kit.rnd(0.3) + 0.2), 0.6, f)
		s.delay = randf() * 0.25; s.vel = Vector3(0, 1.3, 0); s.size(0.05, 0.09); s.p0 = 7; s.pull = 0.4
	kit.flash(at + Vector3(0, 1.2, 0.8), Palette.of(f).accent, 90.0, 6.0, 0.6)

func _stop_reel(it: Item, i: int) -> void:
	if it.stopped[i]: return
	it.stopped[i] = true
	var at := _reel_pos(it.f, i)
	kit.ring(at, 0.55, 0.18, it.f, 0.12, 0.7)
	kit.star(at, 0.5, 0.14, it.f, 0.0, 10, 0.0, 0.3)

func _reel_pos(f: int, i: int) -> Vector3:
	if props.has("slot_machine"):     # over the machine, which stands behind JACKPOT (props.gd)
		var v: Node3D = views[f]
		return Vector3(v.global_position.x - v.facing * 0.55 + (i - 1) * 0.27, 1.7, -0.6)
	var head: Vector3 = views[f].get_point("head")
	return head + Vector3((i - 1) * 0.44, 0.6 + (0.04 if i == 1 else 0.0), 0.1)

## The desk slam: the spot is marked, a lit sign drops out of the air and breaks the ground. Coins are announced the same way.
func _slam(e: Dictionary, f: int, pos: Vector3, phase: String, closing: bool) -> void:
	if closing: return
	var g := Vector3(pos.x, 0.0, pos.z)
	var col := Palette.of(f)
	if phase == "grab":
		kit.star(pos, 0.8, 0.16, f, 0.0, 9); kit.ring(pos, 1.3, 0.22, f, 0.09, 0.4)
		kit.flash(pos + Vector3(0, 0, 0.6), col.hot, 60.0, 5.0, 0.18)
		return
	if phase == "coins_mark":
		var dur := float(e.get("dur", 0.5)) + 0.6
		var it := _new("rain", f, g, dur); it.radius = float(e.get("radius", 1.5))
		_telegraph(f, g, it.radius, float(e.get("dur", 0.5)))
		return
	var it := _find("slam", f)
	if phase == "hit":
		if it and it.damage > 0.0: return
		if it:
			it.age = it.target.x; it.damage = 1.0; _slam_hit(it)
		else:
			# a command throw ends here too: the ground breaks, nothing drops from the sky
			var tmp := Item.new(); tmp.f = f; tmp.pos = g
			_slam_hit(tmp)
		return
	var mark := float(e.get("dur", 0.16))
	it = _new("slam", f, g, mark + 0.6)
	it.target = Vector3(mark, 0, 0)          # seconds until it lands
	if phase == "mark": _telegraph(f, g, float(e.get("radius", 1.1)), mark)

func _telegraph(f: int, g: Vector3, radius: float, dur: float) -> void:
	for i in 3:
		var s := kit.shots.add(Kit.RING, g + Vector3(0, 0.05, 0), dur / 3.0 + 0.04, f)
		s.face = Kit.FLAT; s.size(radius * 1.1); s.p0 = 0.1; s.delay = i * dur / 3.0
	kit.decals.add(0, g, radius, dur, f, 0.8, 1.2, radius * 0.95)

func _slam_hit(it: Item) -> void:
	var f := it.f; var g := it.pos; var col := Palette.of(f)
	kit.decals.add(0, g, 4.5, 0.5, f, 1.0, 1.2, 0.4)
	kit.decals.add(0, g, 2.8, 0.35, Kit.NEUTRAL, 1.0, 1.2, 0.2, 0.06)
	kit.decals.add(1, g, 2.4, 3.5, f, 1.0, 1.5)
	var s := kit.shots.add(Kit.PETALS, g + Vector3(0, 0.1, 0), 0.4, f)
	s.face = Kit.FLAT; s.size(0.8, 2.4); s.p0 = 14; s.p2 = 0.35
	kit.core(g + Vector3(0, 0.35, 0), 1.1, 0.09, f, 0.0, 0.45)
	kit.heat(g + Vector3(0, 0.5, 0), 2.8, 0.3, 0.035)
	var id: String = Core.fighter_ids[f]
	for i in (8 if props.has("desk") else 18):
		var a := i * TAU / (8.0 if props.has("desk") else 18.0)
		kit.needle(g + Vector3(cos(a) * 0.5, 0.15, sin(a) * 0.3), Vector3(cos(a) * 7.0, 3.0 + randf() * 6.0, sin(a) * 3.0), 0.7, 0.03, 0.28, f, 7.0)
		var kind := Kit.COIN if id == "jackpot" else Kit.ROCK
		kit.piece(kind, g + Vector3(cos(a) * 0.4, 0.1, sin(a) * 0.3), Vector3(cos(a) * (2.0 + randf() * 3.0), 3.0 + randf() * 4.0, sin(a) * 2.0), 0.06 + randf() * 0.07, 0.65, f, 13.0, 1.0)
	kit.flash(g + Vector3(0, 0.8, 0.6), col.hot, 180.0, 9.0, 0.35)

func _ice_spark(it: Item, f: int) -> void:
	var a := randf() * TAU; var r := sqrt(randf()) * it.radius
	var at := it.pos + Vector3(cos(a) * r, 0.05, sin(a) * r * 0.7)
	var k := kit.piece(Kit.FLAKE, at, Vector3(Kit.rnd(0.8), 1.0 + randf() * 2.0, Kit.rnd(0.5)), 0.06 + randf() * 0.09, 0.45 + randf() * 0.4, f, 2.0, 2.0)
	k.spin = Kit.rnd(3.0)

func _live(kind: int, pos: Vector3, pal: int, seed: float) -> Kit.Spec:
	var s := kit.live.add(kind, pos, 1.0, pal); s.seed = seed; s.pull = 0.3
	return s

func update(dt: float) -> void:
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]; var f := it.f
		it.age += dt; it.tick -= dt
		if it.age >= it.dur: _drop(it); continue
		var v: Node3D = views[f]
		var t := it.age / it.dur
		var fade := minf(1.0, (it.dur - it.age) / 0.15)
		match it.id:
			"wall":
				var real := props.has("stone_wall")
				if not real:
					var s := _live(Kit.WALL, it.pos + Vector3(0, 0.95, 0), f, it.seed)
					s.face = Kit.UPRIGHT; s.box(0.85, 0.95, 0.85, 0.95); s.p0 = it.damage; s.p1 = minf(1.0, it.age / 0.14); s.alpha = fade; s.pull = 0.45
				if it.light: it.light.intensity = (2.0 + 4.0 * it.damage) * fade if real else (5.0 + 5.0 * it.damage) * fade
				for k in (0 if real else 7):     # rubble heaped at its foot
					var c := _live(Kit.ROCK, it.pos + Vector3((k - 3) * 0.23, 0.07 + 0.05 * (k % 2), 0.12), f, it.seed + k * 0.13)
					c.size(0.09 + 0.05 * fposmod(k * 0.618, 1.0)); c.alpha = fade; c.pull = 0.55
			"tornado":
				var grow := minf(1.0, 0.2 + it.age * 4.0) * minf(1.0, (it.dur - it.age) / 0.25)
				var s := _live(Kit.TORNADO, it.pos * Vector3(1, 0, 1) + Vector3(0, 1.35, 0), f, it.seed)
				s.face = Kit.UPRIGHT; s.box(1.15, 1.35, 1.15, 1.35); s.p1 = grow; s.alpha = fade; s.pull = 0.6
				for k in 5:
					var a := it.age * (8.0 + k) + k * 1.3
					var y := fposmod(it.age * 1.1 + k * 0.2, 1.0) * 2.3
					var rad := (0.2 + y * 0.35) * grow
					var c := _live(Kit.FEATHER, Vector3(it.pos.x + cos(a) * rad, y + 0.1, it.pos.z + sin(a) * rad), f, it.seed + k * 0.19)
					c.size(0.11, 0.11); c.sy0 = 0.05; c.sy1 = 0.05; c.ang = a * 2.0; c.alpha = fade
				if it.tick <= 0.0:
					it.tick = 0.09
					var a := randf() * TAU
					kit.needle(it.pos + Vector3(cos(a) * 0.7, randf() * 1.8, sin(a) * 0.7), Vector3(-sin(a) * 5.0, 2.5, cos(a) * 5.0), 0.5, 0.018, 0.2, f, 4.0)
			"icefield":
				# a crown of crystals round the rim, grown in, then melting
				var grow := minf(1.0, it.age * 5.0) * minf(1.0, (it.dur - it.age) / 0.8)
				for k in 14:
					var a := k * TAU / 14.0 + it.seed * 3.0
					var r := it.radius * (0.78 + 0.16 * fposmod(k * 0.618, 1.0))
					var h := (0.13 + 0.17 * fposmod(k * 0.381 + it.seed, 1.0)) * grow
					var c := _live(Kit.CRYSTAL, it.pos + Vector3(cos(a) * r, h * 0.75, sin(a) * r * 0.8), f, it.seed + k * 0.07)
					c.face = Kit.AXIS; c.dir = Vector3(cos(a) * 0.5, 1.0, sin(a) * 0.3); c.box(h, h * 0.36, h, h * 0.36)
				if it.light: it.light.intensity = 6.0 * grow
				if it.tick <= 0.0: it.tick = 0.14; _ice_spark(it, f)
			"stance":
				var at: Vector3 = v.get_point("chest") + Vector3(0, -0.12, 0)
				var s := _live(Kit.STANCE, at, f, it.seed)
				s.size(1.0); s.p1 = minf(1.0, it.age / 0.12) * fade; s.pull = 0.5
				if it.light: it.light.pos = at + Vector3(0, 0, 0.6); it.light.intensity = 5.0 * fade
				if it.tick <= 0.0:
					it.tick = 0.1
					var k := kit.piece(Kit.FLAKE, at + kit.screen_dir(randf() * TAU) * 0.9, Vector3(0, -0.3, 0), 0.07, 0.45, f, 0.5, 1.0); k.spin = Kit.rnd(2.0)
			"extend":
				var out := 1.0 - pow(1.0 - minf(1.0, it.age / 0.07), 3.0)
				var back := clampf((it.age - (it.dur - 0.12)) / 0.12, 0.0, 1.0)
				var from: Vector3 = v.get_point("handR")
				var len := it.radius * out * (1.0 - back * 0.75)
				var dir := Vector3(_facing(f), 0, 0)
				var s := _live(Kit.STAFF, from + dir * len * 0.5, f, it.seed)
				s.face = Kit.AXIS; s.dir = dir; s.box(len * 0.5 + 0.3, 0.08, len * 0.5 + 0.3, 0.08); s.pull = 0.5
				if props.ready: s.alpha = 0.0
				var tip: Vector3 = v.get_point("weaponTip") if props.ready else from + dir * (len + 0.3)
				var c := _live(Kit.CORE, tip, f, it.seed); c.size(0.24 * (1.0 - t)); c.pull = 0.7
			"orbs":
				if it.damage > 0.0:      # recall: the orb streaks home
					var u := t * t
					var at := it.pos.lerp(v.get_point("chest"), u)
					var s := _live(Kit.JADE, at, f, it.seed); s.size(0.24 * (1.0 - u * 0.4))
					var pts := PackedVector3Array(); pts.resize(12)
					for j in 12:
						var w := maxf(0.0, u - j * 0.045)
						pts[j] = it.pos.lerp(v.get_point("chest"), w) + Vector3(0, sin(w * PI) * 0.35, 0)
					kit.ribbons.begin(Kit.R_SILK, f, 1.0, it.seed); kit.ribbons.line(kit.eye, pts, 12, 0.18, 0.03)
				else:
					var bob := Vector3(0, sin(it.age * 4.0) * 0.05, 0)
					var s := _live(Kit.JADE, it.pos + bob, f, it.seed); s.size(0.33 * minf(1.0, it.age * 8.0)); s.alpha = fade
					var h := _live(Kit.JADE, it.pos + bob, f, it.seed + 0.4); h.face = Kit.PLANE; h.dir = Vector3(0.2, 1, 0.5); h.ang = it.age * 4.0; h.size(0.55); h.p0 = 1.0; h.alpha = fade
					for k in 2:
						var pts := PackedVector3Array(); pts.resize(14)
						for j in 14:
							var a := it.age * 3.0 + k * PI + j * 0.22
							pts[j] = it.pos + bob + Vector3(cos(a) * 0.48, sin(a * 2.0) * 0.14 + (k - 0.5) * 0.2, sin(a) * 0.48)
						kit.ribbons.begin(Kit.R_SILK, f, 1.0, it.seed + k); kit.ribbons.line(kit.eye, pts, 14, 0.09, 0.02)
			"laser":
				var a: Vector3 = it.pos if it.radius > 0.0 else v.get_point("weaponTip")
				var b := it.target
				if b == Vector3.ZERO: b = a + Vector3(_facing(f) * 14.0, 0, 0)
				var pts := PackedVector3Array(); pts.resize(12)
				for j in 12: pts[j] = a.lerp(b, j / 11.0)
				kit.ribbons.begin(Kit.R_LASER, f, 1.0, it.seed); kit.ribbons.line(kit.eye, pts, 12, 0.055, 0.055, minf(1.0, it.age * 10.0) * fade)
				var dot := _live(Kit.CORE, b, f, it.seed); dot.size(0.17); dot.pull = 0.8; dot.k = 0.8
				# the sight ring closes on the target as the shot gets near
				var sight := _live(Kit.STANCE, b, f, it.seed); sight.size(0.34 - 0.18 * t); sight.p1 = fade; sight.pull = 0.8
				var mz := _live(Kit.CORE, a, f, it.seed + 0.3); mz.size(0.09 + 0.05 * sin(it.age * 30.0)); mz.pull = 0.4
				if it.light: it.light.pos = b + Vector3(0, 0, 0.4)
			"reload":
				var head: Vector3 = v.get_point("head")
				var loaded := int(clampf(it.age / (it.dur - 0.25), 0.0, 1.0) * 6.0)
				if it.stopped[0]: loaded = 6
				for k in 6:
					var at := head + Vector3((k - 2.5) * 0.17, 0.46 + (0.05 if k == loaded - 1 else 0.0), 0.1)
					var c := _live(Kit.CARTRIDGE, at, f, it.seed); c.size(0.085, 0.085); c.sy0 = 0.155; c.sy1 = 0.155; c.p0 = 1.0 if k < loaded else 0.0; c.alpha = fade; c.pull = 0.8
			"reels":
				for k in 3:
					if not it.manual and it.age > 0.45 + 0.35 * k and not it.stopped[k]: _stop_reel(it, k)
					if props.has("slot_machine"):
						if it.stopped[k]:
							var icon := _live(Kit.SYMBOL, _reel_pos(f, k), f, it.seed + k * 0.3)
							icon.size(0.11); icon.p0 = it.symbols[k]; icon.alpha = fade; icon.pull = 0.9
						continue
					var at := _reel_pos(f, k)
					var s := _live(Kit.REEL, at, f, it.seed + k * 0.31)
					var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - it.age * 7.0)
					s.size(0.205 * pop); s.sy0 = 0.25 * pop; s.sy1 = 0.25 * pop; s.p0 = it.symbols[k]; s.p1 = 0.0 if it.stopped[k] else 1.0; s.alpha = fade; s.pull = 0.9
				if it.light: it.light.pos = v.get_point("head") + Vector3(0, 0.5, 0.8); it.light.intensity = 7.0 * fade * Styles.light(Core.fighter_ids[f])
			"rain":
				if it.tick <= 0.0 and it.age < it.dur - 0.4 and not props.has("coin"):
					it.tick = 0.035
					var k := kit.shots.add(Kit.COIN, it.pos + Vector3(Kit.rnd(it.radius * 0.8), 3.4 + randf(), Kit.rnd(0.5)), 0.42, f)
					k.vel = Vector3(0, -7.0, 0); k.size(0.07 + randf() * 0.04); k.pull = 0.3
			"slam":
				var drop: float = it.target.x
				var y := clampf((drop - it.age) / 0.2, 0.0, 1.0)
				if props.has("desk"):
					if it.age >= drop and it.damage == 0.0: it.damage = 1.0; _slam_hit(it)
					continue
				if it.age < drop - 0.2: continue
				var s := _live(Kit.REEL, it.pos + Vector3(0, 0.45 + y * y * 2.6, 0), f, it.seed)
				s.face = Kit.UPRIGHT; var sq := 1.0 + 0.5 * maxf(0.0, 1.0 - absf(it.age - drop) * 14.0)
				s.box(0.7 * sq, 0.45 / sq, 0.7 * sq, 0.45 / sq); s.p0 = 2.0; s.alpha = minf(1.0, (it.dur - it.age) / 0.25)
				for k in 3:
					if y > 0.0:
						kit.ribbons.begin(Kit.R_STREAK, f, 1.0)
						var pts := PackedVector3Array(); pts.resize(2)
						pts[0] = s.pos + Vector3((k - 1) * 0.45, 0.4, 0); pts[1] = pts[0] + Vector3(0, 1.4, 0)
						kit.ribbons.line(kit.eye, pts, 2, 0.08, 0.0)
				if it.age >= drop and it.damage == 0.0: it.damage = 1.0; _slam_hit(it)

## Burning ground: its own decal for as long as the zone lives; a lick of flame on whoever stands in it.
func _burn(e: Dictionary, f: int, pos: Vector3, phase: String) -> void:
	if phase == "start":
		var radius := float(e.get("radius", 0.9)); var dur := float(e.get("dur", 2.0))
		var g := Vector3(pos.x, 0, pos.z)
		kit.decals.add(3, g, radius * 1.35, dur, f, 1.0)
		for i in int(dur * 14.0):
			var t := kit.shots.add(Kit.TONGUE, g + Vector3(Kit.rnd(radius * 0.8), 0.1, Kit.rnd(0.4)), 0.35 + randf() * 0.25, f)
			t.delay = randf() * (dur - 0.3); t.face = Kit.AXIS; t.vel = Vector3(Kit.rnd(0.3), 1.2 + randf(), 0); t.dir = Vector3.UP; t.box(0.12, 0.09, 0.3, 0.06)
		var l := kit.flash(g + Vector3(0, 0.5, 0.4), Palette.of(f).main, 80.0, 6.0, dur, 0.6); l.attack = 0.1
	elif phase == "tick":
		for i in 5: kit.tongue(pos + Vector3(Kit.rnd(0.3), Kit.rnd(0.2), 0.15), Vector3(Kit.rnd(0.6), 2.0 + randf() * 2.0, 0), 0.15, 0.3, 0.12, 0.05, 0.3, f)

## The half-bar cancel: a flash in the fighter's colour that says "this string did not end".
func _cancel(f: int, v: Node3D) -> void:
	var at: Vector3 = v.get_point("chest")
	kit.core(at, 0.8, 0.07, f, 0.0, 1.8)
	kit.ring(at, 1.5, 0.2, f, 0.1, -0.4)
	ghost.call(f)
	for i in 14: kit.needle(at + kit.screen_dir(TAU * i / 14.0) * 0.45, kit.screen_dir(TAU * i / 14.0) * 8.0, 0.35, 0.016, 0.16, f, 9.0)
	kit.flash(at + Vector3(0, 0, 0.6), Palette.of(f).main, 90.0, 6.0, 0.2)

func _sidestep(f: int, v: Node3D) -> void:
	ghost.call(f)
	var at: Vector3 = v.global_position
	kit.decals.add(0, at, 1.0, 0.25, Kit.NEUTRAL, 0.6, 1.2, 0.2)

## Enma's heavy swallows a blow: a plate flashes on him and nothing flies.
func _armor(f: int, v: Node3D, pos: Vector3) -> void:
	var at: Vector3 = v.get_point("chest") + Vector3(0, 0, 0.3)
	var s := kit.shots.add(Kit.PLATE, at, 0.22, f); s.box(0.42, 0.55, 0.5, 0.64); s.alpha = 0.75; s.pull = 0.6
	pass      # the plate alone says it: no ring round it
	kit.flash(at, Palette.of(f).hot, 50.0, 5.0, 0.18)

func _escape(e: Dictionary, f: int, phase: String, v: Node3D) -> void:
	var col := Palette.of(f)
	if phase == "substitute":
		var from: Vector3 = e.get("from", v.global_position)
		_puff(f, from + Vector3(0, 1.0, 0), false, 1.0)
		return
	var at: Vector3 = v.get_point("chest")
	kit.star(at, 1.7, 0.2, f, 0.0, 16, 0.0, -0.8)
	kit.ring(at, 2.4, 0.28, f, 0.12, 0.4)
	kit.ring(at, 1.6, 0.22, Kit.NEUTRAL, 0.08, 0.5)
	kit.decals.add(0, v.global_position, 3.2, 0.4, f, 1.0, 1.2, 0.3)
	kit.heat(at, 3.0, 0.3, 0.035)
	kit.flash(at + Vector3(0, 0, 0.6), col.hot, 160.0, 9.0, 0.3)

## Seiran's wind acting on someone or something: launching a tornado, lifting a body, throwing a shot back.
func _twist(f: int, pos: Vector3, phase: String) -> void:
	var n := 6 if phase == "spawn" else 12
	for i in n:
		var a := i * TAU / n
		var k := kit.shots.add(Kit.WINDBLADE, pos + Vector3(cos(a) * 0.4, (i % 3) * 0.3 - 0.3, sin(a) * 0.4), 0.35, f)
		k.ang = a + PI / 2.0; k.spin = 9.0; k.vel = Vector3(-sin(a) * 3.0, 3.5 if phase == "lift" else 0.6, cos(a) * 3.0); k.drag = 2.0; k.box(0.12, 0.2, 0.26, 0.42); k.pull = 0.4
	kit.ring(pos, 1.6, 0.24, f, 0.08, 0.3, Vector3.UP if phase == "lift" else Vector3.ZERO)
	if phase == "return": kit.star(pos, 0.9, 0.16, f, 0.0, 8); kit.flash(pos + Vector3(0, 0, 0.6), Palette.of(f).hot, 70.0, 6.0, 0.2)
