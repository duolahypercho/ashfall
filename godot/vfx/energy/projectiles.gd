extends RefCounted
## Every projectile kind, following the live projectile Dictionaries of the game: a body, a trail and what it sheds.

const Kit := preload("kit.gd")
const Arcs := preload("arcs.gd")
const Props := preload("props.gd")
const N := 14

class Rec extends RefCounted:
	var p: Dictionary
	var age := 0.0; var tick := 0.0; var seed := 0.0
	var start := Vector3.ZERO
	var light: Registries.Light

var kit: Kit
var arcs: Arcs
var props: Props
var views: Array = []
var list: Array[Rec] = []
var _pts := PackedVector3Array()
var _time := 0.0

func _init(k: Kit, a: Arcs) -> void:
	kit = k; arcs = a; _pts.resize(N)

## Always tracked, drawn only while the effects are on.
func spawn(p: Dictionary, show: bool) -> void:
	var r := Rec.new(); r.p = p; r.seed = randf(); r.start = p.pos
	list.append(r)
	if show: _launch(r)

func _launch(r: Rec) -> void:
	var p := r.p; var f: int = p.f; var pos: Vector3 = p.pos
	var vel: Vector3 = p.vel
	var dir := vel.normalized() if vel.length_squared() > 0.01 else Vector3(1, 0, 0)
	var col: Vector3 = Palette.of(f).hot
	match str(p.kind):
		"bullet", "rocket":
			var big: bool = p.kind == "rocket"
			# the flash belongs at the end of the barrel, not where the rules start the shot
			if props.ready: pos = (views[f].get_point("weaponTip") as Vector3) + dir * (0.05 if big else 0.03)
			var s := kit.shots.add(Kit.MUZZLE, pos + dir * (0.34 if big else 0.22), 0.09 if big else 0.07, f)
			s.face = Kit.AXIS; s.dir = dir; s.box(0.34, 0.22, 0.6 if big else 0.42, 0.42 if big else 0.3); s.pull = 0.3
			for i in (6 if big else 3):
				var k := kit.shots.add(Kit.SMOKE, pos - dir * 0.1 * i, 0.3 + 0.05 * i, f)
				k.vel = -dir * (1.0 + i * 0.7 if big else 0.5) + Vector3(0, 0.5 + randf(), 0); k.drag = 3.0; k.size(0.08, 0.3 if big else 0.16); k.p0 = 1.0; k.p1 = 1.0; k.alpha = 0.8
			var side := dir.cross(Vector3.UP)
			if not big and not props.ready: kit.piece(Kit.CARTRIDGE, pos - dir * 0.3, side * 0.6 + Vector3(-dir.x, 2.4, 0), 0.045, 0.45, f, 11.0, 1.0).p0 = 1.0
			kit.flash(pos, col, 90.0 if big else 55.0, 7.0, 0.09)
		"coin":
			kit.star(pos, 0.3, 0.14, f, 0.0, 6)
			for i in 6: kit.needle(pos, kit.screen_dir(TAU * i / 6.0) * 4.0, 0.22, 0.014, 0.16, f)
		"tornado":
			kit.decals.add(0, pos, 2.2, 0.35, f, 0.7, 1.2, 0.2)
		"boulder":
			kit.decals.add(1, pos, 1.3, 2.6, f, 0.9, 1.0)
			for i in 8: kit.piece(Kit.SHARD if i % 2 else Kit.ROCK, Vector3(pos.x, 0.1, pos.z), Vector3(Kit.rnd(3.0), 2.0 + randf() * 3.0, Kit.rnd(1.5)), 0.07, 0.5, f, 12.0, 1.0)
		_:
			kit.core(pos, 0.22, 0.06, f, 0.0, 1.0, 1.0, 0.9)
			kit.ring(pos, 0.62, 0.09, f, 0.05, 0.0, Vector3(dir.x, 0, 0.55))
			for i in 8:
				var a := Kit.rnd(1.2)
				kit.needle(pos + (dir * -cos(a) + Vector3(0, sin(a), 0)) * 0.55, dir * (-cos(a) * 6.0) + Vector3(0, sin(a) * 6.0, 0), 0.25 + randf() * 0.35, 0.016, 0.12, f, 9.0)
			kit.flash(pos, col, 70.0, 8.0, 0.14)
	if not str(p.kind) in ["bullet"]:
		r.light = kit.hold(pos, _light_color(p), _light_power(str(p.kind)) * (0.55 if props.draws(str(p.kind)) else 1.0) * (0.4 if p.kind == "coin" else 1.0), 7.0, 0.25)

func _light_color(p: Dictionary) -> Vector3:
	var c := Palette.of(p.f)
	match str(p.kind):
		"boulder": return c.accent
		"rocket": return c.core * Vector3(1.0, 0.7, 0.4)
		"coin": return c.hot
		"feather": return c.main
		_: return c.hot

func _light_power(kind: String) -> float:
	return { boulder = 5.0, feather = 7.0, tornado = 8.0, staff = 9.0, coin = 6.0, rocket = 14.0, jade = 9.0, ice = 9.0 }.get(kind, 13.0)

func remove(p: Dictionary) -> void:
	for i in range(list.size() - 1, -1, -1):
		if is_same(list[i].p, p):
			if list[i].light: list[i].light.remove()
			list.remove_at(i)

func clear() -> void:
	for r in list:
		if r.light: r.light.remove()
	list.clear()

## An upright-to-flight frame: the direction of travel and the screen-plane side of it.
func _side(dir: Vector3, pos: Vector3) -> Vector3: return dir.cross(kit.eye - pos).normalized()

func _body(kind: int, pos: Vector3, pal: int, seed: float) -> Kit.Spec:
	var s := kit.live.add(kind, pos, 1.0, pal)
	s.seed = seed; s.pull = 0.25
	return s

func _glow(n: int, glow: Registries.CapGroup, a: Vector3, b: Vector3, r: float, color: Vector3, emit: float) -> int:
	if n >= glow.items.size(): return n
	glow.put(n, a, b, r, { owner = 2, emit = emit, color = color })
	return n + 1

func update(dt: float, glow: Registries.CapGroup, gn: int) -> int:
	_time += dt
	for i in range(list.size() - 1, -1, -1):
		var r := list[i]; var p := r.p
		if not p.alive: remove(p); continue
		var f: int = p.f; var pos: Vector3 = p.pos; var vel: Vector3 = p.vel; var kind := str(p.kind)
		var size: float = maxf(0.6, float(p.radius) / 0.22)
		var still := vel.length_squared() < 0.6
		var dir := vel.normalized() if not still else Vector3(1 if vel.x >= 0 else -1, 0, 0)
		var side := _side(dir, pos)
		var born := minf(1.0, r.age / 0.08)
		var travelled := pos.distance_to(r.start)
		if r.light: r.light.pos = pos
		r.tick -= dt
		var tick := r.tick <= 0.0
		match kind:
			"spear": _spear(r, f, pos, dir, side, size, born, travelled, tick)
			"wave": _wave(r, f, pos, dir, size, born, tick)
			"boulder": _boulder(r, f, pos, dir, size, born, tick)
			"feather": _feather(r, f, pos, dir, side, size, born, travelled, tick)
			"tornado": _tornado(r, f, pos, size, born, tick)
			"ice": _ice(r, f, pos, dir, side, size, born, travelled, tick)
			"staff": _staff(r, f, pos, dir, size, born, tick)
			"jade": _jade(r, f, pos, dir, side, size, born, travelled, still, tick)
			"bullet": _bullet(r, f, pos, dir, size, travelled)
			"rocket": _rocket(r, f, pos, dir, side, size, travelled, tick)
			"coin": _coin(r, f, pos, dir, size, born, tick)
			_: _orb(r, f, pos, dir, side, size, born, travelled, tick)
		if kind != "bullet": gn = _glow(gn, glow, pos, pos - dir * 0.35, float(p.radius) * 0.8, Palette.of(f).main, 2.5 if kind in ["boulder", "feather"] else 6.0)
		if kind != "bullet" and kind != "boulder" and kind != "coin":
			var w := kit.warp_live.add(0, pos, 1.0, 0)
			w.size(0.7 * size); w.p2 = 2.0; w.k = 0.011
		r.age += dt
	return gn

func _orb(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, born: float, travelled: float, tick: bool) -> void:
	var R := 0.72 * size * (0.4 + 0.6 * born)
	var s := _body(Kit.ORB, pos, f, r.seed)
	s.face = Kit.AXIS; s.dir = dir; s.box(R * 1.12, R * 0.94, R * 1.12, R * 0.94)
	var storm: bool = Core.fighter_ids[f] == "raiken"
	var len := minf(travelled + 0.15, 2.2)
	for k in 3:
		for j in N:
			var u := j / float(N - 1); var a := u * 7.0 - _time * 26.0 + k * 2.094
			var kink := (fposmod(sin(float(j + k * 31) * 12.9898 + floorf(_time * 30.0)) * 43758.5, 1.0) - 0.5) * (0.22 if storm else 0.0) * minf(1.0, u * 4.0)
			_pts[j] = pos - dir * (0.1 + u * len * (1.0 - k * 0.24)) + side * ((sin(a) * (0.12 + 0.09 * k) * (1.0 - u * 0.4) + kink + (k - 1) * 0.1) * size) + Vector3(0, 0, cos(a) * 0.16 * size)
		kit.ribbons.begin(Kit.R_ENERGY, f, 1.0, k * 0.31)
		kit.ribbons.line(kit.eye, _pts, N, (0.23 - k * 0.07) * size, 0.008)
	if tick:
		r.tick = 0.055
		var a := randf() * TAU
		if storm: arcs.bolt(pos + kit.screen_dir(a) * 0.18, pos + kit.screen_dir(a) * (0.45 + randf() * 0.45) - dir * 0.3, f, 0.035, 0.085)
		else: kit.needle(pos + kit.screen_dir(a) * 0.3, -dir * 3.0, 0.4, 0.02, 0.14, f, 4.0)

func _spear(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, born: float, travelled: float, tick: bool) -> void:
	var real := props.draws("spear")
	var L := 1.0 * size * (0.55 + 0.45 * born)
	if real:     # only the blade burns: the shaft stays readable
		var s := _body(Kit.SPEAR, pos + dir * 1.05, f, r.seed)
		s.face = Kit.AXIS; s.dir = dir; s.box(0.42, 0.13, 0.42, 0.13); s.alpha = 0.85
	else:
		var s := _body(Kit.SPEAR, pos - dir * L * 0.55, f, r.seed)
		s.face = Kit.AXIS; s.dir = dir; s.box(L, 0.42 * size, L, 0.42 * size)
	var len := minf(travelled + 0.2, 2.4)
	for k in 2:
		for j in N:
			var u := j / float(N - 1)
			_pts[j] = pos - dir * ((1.1 if real else 0.5) + u * len) + side * (sin(u * 8.0 - _time * 30.0 + k * PI) * (0.02 + u * 0.06 if real else 0.06 + u * 0.3)) + Vector3(0, 0.0 if real else u * u * 0.3, 0)
		kit.ribbons.begin(Kit.R_FIRE, f, 1.0, k * 0.43)
		kit.ribbons.line(kit.eye, _pts, N, (0.09 if real else 0.3) * size, 0.01)
	if tick:
		r.tick = 0.045
		if not real: kit.tongue(pos - dir * 0.7 + side * Kit.rnd(0.2), Vector3(-dir.x * 1.5, 1.6 + randf(), 0), 0.3, 0.45, 0.16, 0.08, 0.28, f)
		var k := kit.shots.add(Kit.SMOKE, pos - dir * (0.9 + randf() * 0.4), 0.42, f)
		k.vel = Vector3(Kit.rnd(0.4), 0.8 + randf(), 0); k.size(0.08, 0.22); k.alpha = 0.85

## A tall crescent of force running along the ground.
func _wave(r: Rec, f: int, pos: Vector3, dir: Vector3, size: float, born: float, tick: bool) -> void:
	var sx := signf(dir.x) if dir.x != 0.0 else 1.0
	for k in 2:
		var s := _body(Kit.WINDBLADE, pos - dir * (0.35 * k), f, r.seed + k * 0.3)
		s.face = Kit.AXIS; s.dir = Vector3(sx, 0, 0); var h := (0.8 - k * 0.22) * size * (0.4 + 0.6 * born)
		s.box(h * 0.8, h, h * 0.8, h); s.alpha = 1.0 - k * 0.35; s.k = 1.3
	if tick:
		r.tick = 0.05
		var g := Vector3(pos.x, 0.06, pos.z)
		kit.decals.add(0, g, 0.8, 0.3, f, 0.6, 1.2, 0.1)
		for i in 3: kit.needle(g + Vector3(0, randf() * 1.2, Kit.rnd(0.3)), -dir * (3.0 + randf() * 4.0), 0.5, 0.02, 0.18, f, 5.0)
		var id: String = Core.fighter_ids[f]
		for i in 3:
			var at := g + Vector3(-dir.x * randf() * 0.4, 0.05, Kit.rnd(0.4))
			var v := Vector3(-dir.x * (0.5 + randf()), 2.0 + randf() * 3.0, Kit.rnd(0.8))
			if id in ["enma", "wukong"]: kit.tongue(at, v, 0.16, 0.34, 0.1, 0.04, 0.3, f)
			else: kit.piece(Kit.ROCK if id == "gozan" else Kit.SHARD, at, v, 0.06 + randf() * 0.06, 0.4, f, 12.0, 1.0)

func _boulder(r: Rec, f: int, pos: Vector3, dir: Vector3, size: float, born: float, tick: bool) -> void:
	var R := 0.36 * size * (0.6 + 0.4 * born)
	var real := props.draws("boulder")
	var s := _body(Kit.ROCK, pos, f, r.seed)
	if real: s.alpha = 0.0
	s.size(R * 1.3); s.ang = -r.age * 9.0 * (signf(dir.x) if dir.x != 0.0 else 1.0); s.p0 = 0.6; s.pull = 0.35
	# chips orbiting the mass, and the air it pushes
	for i in (0 if real else 4):
		var a := r.age * 7.0 + i * TAU / 4.0
		var c := _body(Kit.ROCK, pos + Vector3(cos(a) * R * 1.7, sin(a) * R * 1.1, sin(a) * R), f, r.seed + 0.17 * (i + 1))
		c.size(R * 0.24); c.ang = a * 2.0
	for i in 3:
		var o := (i - 1) * R * 0.9
		for j in N:
			var u := j / float(N - 1)
			_pts[j] = pos + Vector3(-dir.x * (0.2 + u * 1.4), o + u * u * 0.1 * i, 0.05)
		kit.ribbons.begin(Kit.R_STREAK, Kit.NEUTRAL, 0.8)
		kit.ribbons.line(kit.eye, _pts, N, 0.04, 0.004, 0.7)
	if tick:
		r.tick = 0.05
		var k := kit.shots.add(Kit.SMOKE, pos - dir * (R + 0.2) + Vector3(0, -R * 0.5, 0), 0.45, f)
		k.vel = -dir * 1.5 + Vector3(0, 0.5, 0); k.drag = 2.0; k.size(0.15, 0.42); k.p0 = 1.0; k.alpha = 0.65
		kit.piece(Kit.SHARD, Vector3(pos.x, 0.08, pos.z), Vector3(-dir.x * 2.0 + Kit.rnd(1.5), 2.0 + randf() * 2.0, Kit.rnd(1.0)), 0.035, 0.4, f, 12.0, 1.0)

func _feather(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, born: float, travelled: float, tick: bool) -> void:
	var L := 0.36 * size * (0.5 + 0.5 * born)
	var real := props.draws("feather")
	if real:     # a violet edge of light so the black blade reads against the ground
		var g := _body(Kit.NEEDLE, pos + Vector3(0, 0.05, 0.05), f, r.seed)
		g.face = Kit.AXIS; g.dir = dir; g.box(0.42, 0.028, 0.42, 0.028)
	for i in (0 if real else 3):
		var o := side * ((i - 1) * 0.2 * size + sin(r.age * 18.0 + i * 2.0) * 0.02) - dir * (0.22 * absf(i - 1.0))
		var s := _body(Kit.FEATHER, pos + o, f, r.seed + i * 0.21)
		s.face = Kit.AXIS; s.dir = dir + side * ((i - 1) * 0.1); s.box(L, L * 0.42, L, L * 0.42)
	var len := minf(travelled + 0.1, 1.7)
	for i in 3:
		for j in N:
			var u := j / float(N - 1)
			_pts[j] = pos - dir * (0.25 + u * len) + side * ((i - 1) * 0.2 * size * (1.0 + u) + sin(u * 9.0 - _time * 20.0 + i) * 0.05 * u)
		kit.ribbons.begin(Kit.R_WIND, f, 0.9, i * 0.37)
		kit.ribbons.line(kit.eye, _pts, N, 0.045 if real else 0.08, 0.0)
	if tick:
		r.tick = 0.06
		var k := kit.piece(Kit.FEATHER, pos - dir * 0.3 + side * Kit.rnd(0.25), -dir * 1.5 + Vector3(Kit.rnd(0.5), 0.4 + randf(), Kit.rnd(0.4)), 0.11, 0.55, f, 2.5, 2.0)
		k.sy0 *= 0.55; k.sy1 *= 0.55

func _tornado(r: Rec, f: int, pos: Vector3, size: float, born: float, tick: bool) -> void:
	var h := 1.25 * sqrt(size)
	var grow := minf(1.0, 0.25 + r.age * 3.5)
	var base := Vector3(pos.x, maxf(0.0, pos.y - 1.1), pos.z)
	var s := _body(Kit.TORNADO, base + Vector3(0, h, 0), f, r.seed)
	s.face = Kit.UPRIGHT; s.box(h * 0.85, h, h * 0.85, h); s.p1 = grow; s.pull = 0.4
	for k in 3:
		var a0 := r.age * (11.0 + k * 2.0) + k * 2.1
		var y := 0.3 + fposmod(r.age * 1.6 + k * 0.33, 1.0) * h * 1.7
		var rad := (0.2 + y / (h * 2.0) * 0.75) * h * 0.85 * grow
		for j in N:
			var a := a0 - j * 0.22
			_pts[j] = base + Vector3(cos(a) * rad, y - j * 0.016, sin(a) * rad)
		kit.ribbons.begin(Kit.R_WIND, f, 1.0, k * 0.29)
		kit.ribbons.line(kit.eye, _pts, N, 0.11, 0.0)
	if tick:
		r.tick = 0.07
		var a := randf() * TAU
		var k := kit.piece(Kit.FEATHER, base + Vector3(cos(a) * 0.5, randf() * 0.5, sin(a) * 0.5), Vector3(-sin(a) * 3.0, 2.0 + randf() * 2.0, cos(a) * 3.0), 0.09, 0.45, f, -1.0, 2.0)
		k.sy0 *= 0.45; k.sy1 *= 0.45
		kit.decals.add(0, base, 1.2, 0.3, f, 0.45, 1.2, 0.2)

func _ice(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, born: float, travelled: float, tick: bool) -> void:
	var L := 0.62 * size * (0.5 + 0.5 * born)
	var s := _body(Kit.CRYSTAL, pos - dir * L * 0.3, f, r.seed)
	s.face = Kit.AXIS; s.dir = dir; s.box(L, L * 0.34, L, L * 0.34)
	for i in 4:
		var o := side * ((-1.0 if i % 2 else 1.0) * (0.17 + 0.05 * i)) * size - dir * (0.35 + 0.2 * i)
		var c := _body(Kit.CRYSTAL, pos + o, f, r.seed + i * 0.13)
		c.face = Kit.AXIS; c.dir = dir + side * (-0.12 if i % 2 else 0.12); c.box(L * 0.42, L * 0.16, L * 0.42, L * 0.16)
	var len := minf(travelled + 0.1, 1.9)
	for j in N:
		var u := j / float(N - 1)
		_pts[j] = pos - dir * (0.4 + u * len)
	kit.ribbons.begin(Kit.R_ENERGY, f, 0.75, r.seed)
	kit.ribbons.line(kit.eye, _pts, N, 0.3 * size, 0.04, 0.8)
	if tick:
		r.tick = 0.05
		var k := kit.piece(Kit.FLAKE, pos - dir * 0.5 + side * Kit.rnd(0.3), Vector3(Kit.rnd(0.6), 0.3 + randf() * 0.6, 0), 0.09 + randf() * 0.07, 0.5, f, 1.5, 2.0)
		k.spin = Kit.rnd(3.0)

func _staff(r: Rec, f: int, pos: Vector3, dir: Vector3, size: float, born: float, tick: bool) -> void:
	var sx := signf(dir.x) if dir.x != 0.0 else 1.0
	var L := 0.72 * sqrt(size) * (0.5 + 0.5 * born)
	# a spinning staff: the solid one plus two ghosts of where it just was
	for i in 3:
		var s := _body(Kit.STAFF, pos - dir * 0.05 * i, f, r.seed)
		s.ang = -(r.age - i * 0.018) * 24.0 * sx; s.box(L, L * 0.09, L, L * 0.09); s.alpha = 1.0 - i * 0.36
	for k in 2:
		for j in N:
			var a := -r.age * 24.0 * sx + j * 0.17 * sx + k * PI
			_pts[j] = pos + kit.screen_dir(a) * (L * 0.93)
		kit.ribbons.begin(Kit.R_ENERGY, f, 0.9, k * 0.5)
		kit.ribbons.line(kit.eye, _pts, N, 0.13, 0.01)
	if tick:
		r.tick = 0.07
		var k := kit.shots.add(Kit.CLOUD, pos - dir * (0.55 + randf() * 0.2) + Vector3(0, Kit.rnd(0.25), 0), 0.38, f)
		k.vel = -dir * 1.2; k.drag = 2.0; k.box(0.14 * sx, 0.1, 0.32 * sx, 0.23); k.pull = -0.1

func _jade(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, born: float, travelled: float, still: bool, tick: bool) -> void:
	var R := 0.3 * size * (0.45 + 0.55 * born)
	var bob := Vector3(0, sin(r.age * 4.0 + r.seed * 6.0) * 0.05, 0) if still else Vector3.ZERO
	var real := props.draws("jade")
	if not real:
		var s := _body(Kit.JADE, pos + bob, f, r.seed); s.size(R)
		var h := _body(Kit.JADE, pos + bob, f, r.seed + 0.5); h.face = Kit.PLANE; h.dir = Vector3(sin(r.age * 3.0) * 0.6, 1.0, 0.45); h.ang = r.age * 5.0; h.size(R * 1.45); h.p0 = 1.0
	for k in 2:
		for j in N:
			var u := j / float(N - 1)
			if still:   # a held orb: two silk loops circling it
				var a := r.age * 3.4 + k * PI + u * 3.0
				_pts[j] = pos + bob + Vector3(cos(a) * R * 1.75, sin(a * 1.7) * R * 0.6 + (k - 0.5) * 0.12, sin(a) * R * 1.75)
			else:
				var len := minf(travelled + 0.15, 2.1)
				_pts[j] = pos - dir * (0.1 + u * len) + side * (sin(u * 7.5 - _time * 14.0 + k * PI) * (0.06 + 0.3 * u) * size) + Vector3(0, (k - 0.5) * 0.14, 0)
		kit.ribbons.begin(Kit.R_SILK, f, 1.0, k * 0.41 + r.seed)
		kit.ribbons.line(kit.eye, _pts, N, (0.065 if real else 0.13) * size, 0.02 if real else 0.04, 1.0)
	if tick:
		r.tick = 0.1
		var k := kit.piece(Kit.JADE, pos + Vector3(Kit.rnd(0.25), Kit.rnd(0.25), 0), Vector3(0, 0.35, 0), 0.05, 0.4, f, -0.6, 2.0)
		k.p0 = 1.0

func _bullet(r: Rec, f: int, pos: Vector3, dir: Vector3, size: float, travelled: float) -> void:
	var L := minf(travelled + 0.1, 0.55)
	var s := _body(Kit.BULLET, pos - dir * L * 0.8, f, r.seed)
	s.face = Kit.AXIS; s.dir = dir; s.box(L, 0.045, L, 0.045)
	var len := minf(travelled, 3.2)
	for j in N:
		var u := j / float(N - 1)
		_pts[j] = pos - dir * (L + u * len)
	kit.ribbons.begin(Kit.R_STREAK, f, 0.85)
	kit.ribbons.line(kit.eye, _pts, N, 0.022, 0.004, 0.75)

func _rocket(r: Rec, f: int, pos: Vector3, dir: Vector3, side: Vector3, size: float, travelled: float, tick: bool) -> void:
	var L := 0.34 * sqrt(size)
	if not props.draws("rocket"):
		var s := _body(Kit.ROCKET, pos, f, r.seed)
		s.face = Kit.AXIS; s.dir = dir; s.box(L, L * 0.5, L, L * 0.5); s.pull = 0.35
	var flame := _body(Kit.TONGUE, pos - dir * (L + 0.24), f, r.seed)
	flame.face = Kit.AXIS; flame.dir = -dir; flame.box(0.3 + randf() * 0.08, 0.17, 0.3, 0.17)
	var len := minf(travelled, 3.6)
	for j in N:
		var u := j / float(N - 1)
		_pts[j] = pos - dir * (L + 0.15 + u * len) + side * (sin(u * 11.0 + r.seed * 9.0) * 0.07 * u) + Vector3(0, u * u * 0.22, 0)
	kit.ribbons.begin(Kit.R_SMOKE, f, 1.0, r.seed)
	kit.ribbons.line(kit.eye, _pts, N, 0.2, 0.55)
	if tick:
		r.tick = 0.05
		var k := kit.shots.add(Kit.SMOKE, pos - dir * (0.7 + randf() * 0.5), 0.5, f)
		k.vel = Vector3(Kit.rnd(0.5), 0.3 + randf() * 0.5, Kit.rnd(0.3)); k.drag = 2.0; k.size(0.1, 0.3); k.p0 = 1.0; k.alpha = 0.6
		kit.needle(pos - dir * L, -dir * 8.0 + side * Kit.rnd(3.0), 0.35, 0.018, 0.14, f, 6.0)

func _coin(r: Rec, f: int, pos: Vector3, dir: Vector3, size: float, born: float, tick: bool) -> void:
	var R := 0.2 * size * (0.5 + 0.5 * born)
	var real := props.draws("coin")
	if not real:
		var s := _body(Kit.COIN, pos, f, r.seed); s.size(R); s.ang = sin(r.age * 9.0) * 0.25; s.pull = 0.35
	for i in (0 if real else 3):
		var a := r.age * 9.0 + i * TAU / 3.0
		var c := _body(Kit.COIN, pos - dir * (0.28 + i * 0.22) + Vector3(0, sin(a) * 0.14, 0), f, r.seed + 0.29 * (i + 1))
		c.size(R * (0.55 - i * 0.09))
	for j in N:
		var u := j / float(N - 1)
		_pts[j] = pos - dir * (0.1 + u * 1.1)
	kit.ribbons.begin(Kit.R_STREAK, f, 0.8)
	kit.ribbons.line(kit.eye, _pts, N, 0.05 if real else 0.09, 0.005, 0.8)
	if tick:
		r.tick = 0.06
		var g := kit.shots.add(Kit.CORE, pos - dir * randf() * 0.7 + Vector3(0, Kit.rnd(0.22), 0), 0.16, f)
		g.size(0.11, 0.05); g.pull = 0.4
