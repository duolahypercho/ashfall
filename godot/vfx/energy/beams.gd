extends RefCounted
## The hero effects: beams (charge, fire, end), eruption pillars and the super backdrop.

const Kit := preload("kit.gd")
const Arcs := preload("arcs.gd")
const FLOATS := 16
const MAX := 4

class Ray extends RefCounted:
	var b: Dictionary
	var charge := 0.0; var fire := 0.0; var end := -1.0
	var hit := false; var victim := 0; var hit_along := -1.0
	var seed := 0.0; var tick := 0.0; var len := 0.0
	var origin := Vector3.ZERO; var dir := Vector3.RIGHT
	var light: Registries.Light; var hit_light: Registries.Light; var line: Registries.Light

class Pillar extends RefCounted:
	var pos := Vector3.ZERO; var pal := 0; var age := 0.0; var life := 1.1; var seed := 0.0; var tick := 0.0

var kit: Kit
var arcs: Arcs
var rays: Array[Ray] = []
var pillars: Array[Pillar] = []
var data := PackedFloat32Array()
var buffer := RID()
var count := 0
var back := PackedFloat32Array()
var back_buffer := RID()
var screen_on := false
var quiet := false          # an ultimate is playing: it brings its own sky
var super_on := false
var super_f := 0
var super_age := 0.0
var fade := 0.0
var calm := 0.0
var _time := 0.0

func _init(k: Kit, a: Arcs) -> void:
	kit = k; arcs = a
	data.resize(MAX * FLOATS); back.resize(8)
	buffer = Core.gpu.buffer("energy.beam", data.size() * 4)
	back_buffer = Core.gpu.buffer("energy.backdrop", 32)

static func _fire_like(f: int) -> bool: return Core.fighter_ids[f] in ["enma", "wukong"]

func clear() -> void:
	for r in rays: _drop(r)
	rays.clear(); pillars.clear(); count = 0
	super_on = false; fade = 0.0; screen_on = false

func _drop(r: Ray) -> void:
	for l: Registries.Light in [r.light, r.hit_light, r.line]:
		if l: l.remove()
	r.light = null; r.hit_light = null; r.line = null

func _find(b: Dictionary) -> Ray:
	for r in rays:
		if is_same(r.b, b): return r
	return null

func charge(b: Dictionary) -> void:
	if _find(b): return
	if rays.size() >= 2: _drop(rays.pop_front())
	var r := Ray.new(); r.b = b; r.seed = randf(); r.origin = b.origin; r.dir = b.dir
	rays.append(r)

func hit_at(b: Dictionary, victim: int) -> void:
	var r := _find(b)
	if r: r.hit = true; r.victim = victim

func super_start(f: int) -> void: super_on = true; super_f = f; super_age = 0.0
func super_end() -> void: super_on = false

## A column of the fighter's element under the victim: lightning, fire, or a torrent with the fighter's own debris.
func erupt(pos: Vector3, pal: int) -> void:
	if pillars.size() >= 2: pillars.pop_front()
	var base := Vector3(pos.x, 0, pos.z)
	var p := Pillar.new(); p.pos = base; p.pal = pal; p.seed = randf(); pillars.append(p)
	var fire := _fire_like(pal)
	var mid := base + Vector3(0, 1.2, 0)
	kit.core(mid, 1.3, 0.08, pal, 0.0, 1.0, 0.8, 0.6)
	kit.star(mid, 1.8, 0.18, pal, 0.0, 19, 0.0, -0.6)
	kit.decals.add(0, base, 7.5, 0.6, pal, 1.0, 1.2, 0.5)
	kit.decals.add(0, base, 4.5, 0.45, pal, 1.0, 1.2, 0.3, 0.12)
	kit.decals.add(1, base, 3.6, 4.5, pal, 1.2, 2.0)
	kit.heat(mid, 5.0, 0.5, 0.045)
	var s := kit.shots.add(Kit.PETALS, base + Vector3(0, 0.12, 0), 0.8, pal)
	s.face = Kit.FLAT; s.size(1.0, 2.6 if fire else 2.2); s.p0 = 11 if fire else 16; s.p1 = 2.2 if fire else 0.0; s.p2 = 0.25; s.spin = 1.2 if fire else 0.0
	var l := kit.flash(base + Vector3(0, 2, 0), Palette.of(pal).hot, 190.0, 18.0, 1.1, 0.3)
	l.pos2 = base + Vector3(0, 6, 0); l.size = 0.8
	for i in 9:
		var a := i / 9.0 * TAU + randf() * 0.3; var rr := 0.7 + randf() * 0.9
		var q := base + Vector3(cos(a) * rr, 0.2 + randf() * 0.5, sin(a) * rr * 0.7)
		var v := Vector3(cos(a) * 2.5, 5.0 + randf() * 9.0, sin(a) * 1.5)
		if fire: kit.tongue(q, v * 0.75, 0.22, 0.25 + randf() * 0.45, 0.18, 0.07, 0.35 + randf() * 0.4, pal)
		else: kit.needle(q, v, 0.8 + randf(), 0.05, 0.3 + randf() * 0.3, pal, 4.0)
	if Core.fighter_ids[pal] == "raiken":
		for i in 6:
			arcs.bolt(Vector3(base.x + Kit.rnd(0.6), 8.0 + randf() * 2.0, base.z + Kit.rnd(0.4)), Vector3(base.x + Kit.rnd(1.5), 0.05, base.z + Kit.rnd(1.0)), pal, 0.16, 0.3 + randf() * 0.4, 3, 0.12)

func _push(o: Vector3, len: float, dir: Vector3, radius: float, pal: int, style: int, age: float, end_age: float, flash: float, seed: float, total: float, tip := 1.35) -> void:
	if count >= MAX: return
	var d := data; var i := count * FLOATS
	count += 1
	d[i] = o.x; d[i + 1] = o.y; d[i + 2] = o.z; d[i + 3] = len
	d[i + 4] = dir.x; d[i + 5] = dir.y; d[i + 6] = dir.z; d[i + 7] = radius
	d[i + 8] = pal; d[i + 9] = style; d[i + 10] = age; d[i + 11] = end_age
	d[i + 12] = flash; d[i + 13] = seed; d[i + 14] = total; d[i + 15] = tip

func _glow(glow: Registries.CapGroup, n: int, a: Vector3, b: Vector3, r: float, color: Vector3, emit: float) -> int:
	if n >= glow.items.size() or emit <= 0.01: return n
	glow.put(n, a, b, r, { owner = 2, emit = emit, color = color })
	return n + 1

func update(dt: float, views: Array, beams: Array, glow: Registries.CapGroup, gn: int) -> int:
	_time += dt
	count = 0
	var dark := 0.0
	for i in range(rays.size() - 1, -1, -1):
		var r := rays[i]; var b := r.b
		if b.phase == "end" and r.end < 0.0: r.end = 0.0
		if r.end >= 0.45 or (r.end >= 0.0 and r.fire == 0.0): _drop(r); rays.remove_at(i); continue
		if r.end < 0.0:
			r.origin = b.origin; r.dir = (b.dir as Vector3).normalized()
			if b.phase == "fire": r.len = b.length
		if b.phase == "charge" and r.end < 0.0:
			gn = _charge(r, dt, glow, gn); dark = maxf(dark, minf(0.5, r.charge * 1.2)); r.charge += dt
		else:
			gn = _fire(r, dt, views, beams, glow, gn)
			dark = maxf(dark, 0.34 if r.end < 0.0 else 0.34 * (1.0 - r.end / 0.45))
			r.fire += dt
			if r.end >= 0.0: r.end += dt
	for i in range(pillars.size() - 1, -1, -1):
		var p := pillars[i]
		if p.age >= p.life: pillars.remove_at(i); continue
		var fire := _fire_like(p.pal)
		var radius := 0.33 if fire else 0.4
		var len := minf(10.0, 0.8 + p.age * 90.0)
		var end := p.age - (p.life - 0.45) if p.age > p.life - 0.45 else -1.0
		_push(p.pos + Vector3(0, -0.1, -0.7), len, Vector3.UP, radius, p.pal, 1, p.age, end, maxf(0.0, 1.0 - p.age / 0.09), p.seed, 10.0)
		gn = _glow(glow, gn, p.pos + Vector3(0, 0.45, 0), p.pos + Vector3(0, maxf(0.5, len * 0.6), 0), radius * 0.8, Palette.of(p.pal).main, 9.0 if end < 0.0 else 9.0 * maxf(0.0, 1.0 - end / 0.45))
		p.tick -= dt
		if p.tick <= 0.0 and end < 0.0:
			p.tick = 0.05
			var y := randf() * 3.5; var a := -1.0 if randf() < 0.5 else 1.0
			var q := Vector3(p.pos.x + a * 0.5, y, p.pos.z + 0.3)
			match Core.fighter_ids[p.pal]:
				"raiken": arcs.bolt(q, Vector3(p.pos.x + a * (1.2 + randf()), y + (randf() - 0.3) * 1.5, p.pos.z + 0.4), p.pal, 0.07, 0.12)
				"enma", "wukong": kit.tongue(q, Vector3(a * 1.5, 7, 0), 0.35, 0.8, 0.34, 0.18, 0.3, p.pal, 0.0)
				var id:
					var k := kit.piece(_debris(id), q, Vector3(a * (1.0 + randf() * 2.0), 5.0 + randf() * 3.0, Kit.rnd(1.0)), 0.16, 0.55, p.pal, 4.0, 1.0)
					if k.kind == Kit.CARTRIDGE: k.p0 = 1.0
		p.age += dt
	fade = clampf(fade + (dt * 9.0 if super_on else -dt * 4.0), 0.0, 1.0)
	screen_on = (fade > 0.01 or dark > 0.01) and not quiet
	if screen_on: _backdrop(dark)
	if super_on or fade > 0.0: super_age += dt
	if count: Core.gpu.write(buffer, data.slice(0, count * FLOATS))
	return gn

## RAIKEN's ultimate: no muzzle, no splash dome, nothing laid over the bodies. A bolt behind them, forking where it lands.
func _skybolt(r: Ray, dt: float, views: Array, glow: Registries.CapGroup, gn: int) -> int:
	var b := r.b; var pal: int = b.f; var R: float = b.radius
	var ending := r.end >= 0.0
	var back := minf(views[0].get_point("pelvis").z, views[1].get_point("pelvis").z) - 0.9
	var o := Vector3(r.origin.x, r.origin.y, back)
	var len := maxf(0.3, r.len)
	_push(o, len, r.dir, R, pal, 2, r.fire, r.end, 0.0, r.seed, len, 1.0)
	var base := Vector3(o.x, Core.ground(o.x, back) + 0.06, back)
	if not r.line: r.line = kit.hold(o, Vector3(0.4, 0.3, 1.0), 180.0, 10.0, 0.3); r.line.size = R
	r.line.pos = base + Vector3(0, 0.3, -0.8); r.line.pos2 = base + Vector3(0, 7.0, -0.8)
	r.line.intensity = 26.0 * (maxf(0.0, 1.0 - r.end / 0.35) if ending else 1.0)
	var f := maxf(0.0, 1.0 - r.end / 0.35) if ending else 1.0
	gn = _glow(glow, gn, base, base + Vector3(0, 6.0, 0), R * 0.3, Vector3(0.45, 0.4, 1.0), 9.0 * f)
	r.tick -= dt
	if (r.tick <= 0.0 or r.fire == 0.0) and not ending:
		r.tick = 0.05
		# branches start at the ground and run outward and up, behind everything that fights
		for side in [-1.0, 1.0]:
			arcs.bolt(base, base + Vector3(side * (1.2 + randf() * 2.6), 0.0, Kit.rnd(0.5) - 0.3), pal, 0.035, 0.09, 2, 0.16)
			arcs.bolt(base, base + Vector3(side * (0.6 + randf() * 1.6), 0.5 + randf() * 1.6, -0.3), pal, 0.02, 0.08, 1, 0.22)
	return gn

static func _debris(id: String) -> int:
	return { gozan = Kit.ROCK, kuroha = Kit.FEATHER, seiran = Kit.WINDBLADE, hisame = Kit.CRYSTAL, lingyu = Kit.JADE, hitman = Kit.CARTRIDGE, jackpot = Kit.COIN }.get(id, Kit.SHARD)

func _backdrop(dark: float) -> void:
	var f: int = super_f if fade > 0.0 else (rays[0].b.f if not rays.is_empty() else 0)
	var A := Core.fighter_aura[f]
	var cam := Core.camera
	var at := Vector3(A.x, A.y + 0.35, A.z)
	var v := cam.global_transform.affine_inverse() * at
	var th := tan(deg_to_rad(cam.fov) * 0.5)
	var z := maxf(0.2, -v.z)
	back[0] = 0.5 + 0.5 * v.x / (z * th * Core.size.x / float(Core.size.y)); back[1] = 0.5 - 0.5 * v.y / (z * th)
	var firing := not pillars.is_empty()
	for r in rays:
		if r.fire > 0.0: firing = true
	calm = clampf(calm + (0.12 if firing else -0.05), 0.0, 1.0)
	back[2] = fade * (1.0 - 0.68 * calm); back[3] = maxf(dark, fade * 0.55)
	back[4] = f
	var B := Core.fighter_aura[1 - f]
	back[5] = maxf((Vector3(A.x, A.y, A.z) - kit.eye).dot(kit.fwd), (Vector3(B.x, B.y, B.z) - kit.eye).dot(kit.fwd))
	back[6] = super_age
	# the seal burns in at the start of the super and dissolves before the action
	back[7] = fade * clampf((1.5 - super_age) * 2.5, 0.0, 1.0) * (1.0 - calm)
	Core.gpu.write(back_buffer, back)

func _charge(r: Ray, dt: float, glow: Registries.CapGroup, gn: int) -> int:
	var b := r.b; var pal: int = b.f; var o := r.origin; var t := minf(1.0, r.charge / 0.9); var big: float = b.radius / 0.4
	var pulse := 1.0 + 0.16 * sin(_time * 34.0) * t
	var col := Palette.of(pal)
	var s := kit.live.add(Kit.CONVERGE, o, 1.0, pal)
	s.age = t * 0.99; s.size((1.6 + 0.6 * t) * big); s.p0 = 0.5 + 0.5 * t; s.pull = 0.6; s.seed = r.seed
	var R := (0.14 + 0.28 * t * t) * pulse * big * 1.8
	var orb := kit.live.add(Kit.ORB, o, 1.0, pal); orb.size(R); orb.pull = 0.45; orb.seed = r.seed
	if not r.light: r.light = kit.hold(o, col.hot, 1.0, 9.0)
	r.light.pos = o; r.light.intensity = (3.0 + 22.0 * t * t) * pulse
	gn = _glow(glow, gn, o, o, 0.08 + 0.2 * t, col.main, 6.0 * t)
	r.tick -= dt
	if r.tick <= 0.0:
		r.tick = 0.09 - 0.05 * t
		var q := o + kit.screen_dir(randf() * TAU) * (0.4 + randf() * 0.9 * t)
		if q.y < 0.3 or randf() < 0.25: q.y = 0.04
		match Core.fighter_ids[pal]:
			"raiken": arcs.bolt(o, q, pal, 0.028 + 0.03 * t, 0.09)
			"enma", "wukong":
				var sp := kit.tongue(q, (o - q) * 4.0, 0.3, 0.18, 0.13, 0.06, 0.22, pal, 0.0)
				sp.dir = -(o - q)
			var id:
				var k := kit.shots.add(_debris(id), q, 0.24, pal)
				k.vel = (o - q) * 3.6; k.size(0.11, 0.05); k.spin = Kit.rnd(9.0); k.ang = randf() * TAU; k.p0 = 1.0 if k.kind == Kit.CARTRIDGE else 0.0
	var w := kit.warp_live.add(0, o, 1.0, 0); w.size(1.1); w.p2 = 2.0; w.k = 0.012 * t
	return gn

func _fire(r: Ray, dt: float, views: Array, beams: Array, glow: Registries.CapGroup, gn: int) -> int:
	var b := r.b; var pal: int = b.f; var o := r.origin; var dir := r.dir; var R: float = b.radius; var len := maxf(0.3, r.len)
	var ending := r.end >= 0.0; var flash := 0.0 if ending else maxf(0.0, 1.0 - r.fire / 0.07)
	if b.kind == "ultimate" and Core.fighter_ids[pal] == "raiken": return _skybolt(r, dt, views, glow, gn)
	var S := minf(R, 0.48)              # size of the muzzle and splash dressing
	var col := Palette.of(pal)
	var fire := _fire_like(pal)
	if r.fire == 0.0:
		kit.core(o, R * 4.0, 0.05, pal, 0.0, 0.6, 1.0, 1.2)
		kit.star(o, R * 4.2, 0.13, pal, 0.3, 15, 0.0, 0.3)
		kit.ring(o, R * 8.0, 0.18, pal, 0.035, 0.8)
		kit.heat(o, R * 10.0, 0.3, 0.05)
		kit.decals.add(0, o, 5.5, 0.45, pal, 0.6, 1.2, 0.4)
		kit.decals.add(1, Vector3(o.x, 0, o.z), 2.2, 3.0, pal, 1.0, 1.6)
		kit.flash(o, col.hot, 300.0, 14.0, 0.18)
		if r.light: r.light.remove(); r.light = null
	var clash := false
	for x: Dictionary in beams:
		if x.id != b.id and x.phase == "fire" and x.f != pal: clash = true
	if clash: _push(o, maxf(0.2, len - R * 0.7), dir, R * 0.68, pal, 0, r.fire, r.end, flash * 0.4, r.seed, len, 0.8)
	else: _push(o, len, dir, R, pal, 0, r.fire, r.end, flash, r.seed, len, 3.8)
	if not ending:
		var j := 0.85 + 0.3 * fposmod(sin(floorf(_time * 30.0)) * 437.5, 1.0)
		var m := kit.live.add(Kit.PETALS, o + dir * 0.08, 1.0, pal)
		m.face = Kit.AXIS; m.dir = dir; m.box(S * 0.9 * j, S * 2.7 * j, S * 0.9 * j, S * 2.7 * j); m.age = 0.08; m.p0 = 7 if fire else 11; m.p1 = 1.4 if fire else 0.0; m.p2 = 0.3; m.pull = 0.55; m.seed = fposmod(floorf(_time * 15.0), 7.0) / 7.0
		var orb := kit.live.add(Kit.ORB, o, 1.0, pal); orb.size(S * 1.25 * j); orb.pull = 0.65; orb.seed = r.seed
	# splash dome where it slams into the victim
	if r.hit and not ending and not clash:
		var v: Node3D = views[r.victim]
		var along := clampf((v.get_point("chest") - o).dot(dir), 0.5, maxf(0.5, len))
		var p := o + dir * (along - 0.15)
		var side := dir.cross(kit.eye - p).normalized()
		for k in 2:          # needles leaving the body, the middle stays free
			var out := kit.screen_dir(randf() * TAU)
			kit.needle(p + out * 0.85, out * (6.0 + randf() * 8.0), 0.3 + randf() * 0.4, 0.012, 0.1, pal, 6.0)
		if not r.hit_light: r.hit_light = kit.hold(p, col.hot, 24.0, 9.0, 0.4)
		r.hit_light.pos = p + Vector3(0, 0, -0.4)
		r.hit_along = along
	if ending and r.hit_light: r.hit_light.remove(); r.hit_light = null
	# the beam itself lights the arena
	if not r.line: r.line = kit.hold(o, col.main, 180.0, 9.0, 0.3); r.line.size = R
	r.line.pos = o + dir * 0.4 + Vector3(0, 0, -0.35)
	r.line.pos2 = o + dir * minf(len, 10.0) + Vector3(0, 0, -0.35)
	r.line.intensity = (17.0 * maxf(0.0, 1.0 - r.end / 0.35) if ending else 18.0) * (1.6 if b.kind == "ultimate" else 1.0) * (1.0 + flash)
	var f := maxf(0.0, 1.0 - r.end / 0.35) if ending else 1.0
	gn = _glow(glow, gn, o, o + dir * minf(len, 12.0), R * 0.8 * (0.3 + 0.7 * f), col.main, (11.0 if b.kind == "ultimate" else 8.0) * f * (1.0 + flash))
	# heat along the whole length
	var w := kit.warp_live.add(0, o + dir * len * 0.5, 1.0, 0)
	w.face = Kit.AXIS; w.dir = dir; w.box(len * 0.5 + R, R * 4.5, len * 0.5 + R, R * 4.5); w.p2 = 1.0; w.p0 = len; w.k = 0.008 * maxf(0.0, 1.0 - r.end / 0.45) if ending else 0.016
	r.tick -= dt
	if r.tick <= 0.0 and not ending:
		r.tick = 0.035
		for k in 2:
			var s := randf() * len; var side := -1.0 if randf() < 0.5 else 1.0
			var p := o + dir * s + kit.up * (side * R * 0.7)
			var q := o + dir * (s + 0.3 + randf() * 1.8) + kit.up * (side * R * (1.8 + randf() * 2.2))
			q.y = maxf(q.y, 0.03)
			if Core.fighter_ids[pal] == "raiken": arcs.bolt(p, q, pal, 0.05, 0.09)
			elif fire:
				if k == 0: kit.tongue(p, dir * 9.0 + kit.up * (side * 3.0), 0.35, 0.75, R * 0.55, R * 0.3, 0.22, pal, 0.0)
			elif k == 0:
				var d := kit.piece(_debris(Core.fighter_ids[pal]), p, dir * 8.0 + kit.up * (side * 2.5), 0.11, 0.3, pal, 0.0, 2.0)
				if d.kind == Kit.CARTRIDGE: d.p0 = 1.0
			var a := o + dir * randf() * 1.5 + kit.up * (Kit.rnd(2.5) * R)
			kit.needle(a, dir * 34.0, 0.7 + randf(), 0.022, 0.16, pal, 1.0)
		if r.hit and r.hit_along >= 0.0:
			var p := o + dir * (r.hit_along - 0.9)
			for k in 1:
				var a := Kit.rnd(1.3)
				kit.needle(p, dir * (-cos(a) * 9.0) + kit.up * (sin(a) * 11.0), 0.5 + randf() * 0.9, 0.05, 0.2, pal, 6.0)
	return gn
