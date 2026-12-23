extends RefCounted
## Gameplay events to effects: impact compositions, movement lines, charge and power-up states.
## Hit, block and whiff are three different pictures: a star burst with the attacker's element, a hexagonal plate in the
## defender's colour, and a pale empty arc with no flash and no light.

const Kit := preload("kit.gd")
const Arcs := preload("arcs.gd")
const Aura := preload("aura.gd")
const Styles := preload("styles.gd")
const Ghosts := preload("ghosts.gd")
const Beams := preload("beams.gd")
const Signatures := preload("signatures.gd")
const POINTS := ["head", "handL", "handR", "elbowL", "elbowR", "footL", "footR", "kneeL", "kneeR", "chest", "pelvis"]

class Stroke extends RefCounted:
	var a := Vector3.ZERO; var mid := Vector3.ZERO; var b := Vector3.ZERO
	var age := 0.0; var life := 0.25; var width := 0.1; var pal := 0; var style := 0; var seed := 0.0

var kit: Kit
var arcs: Arcs
var aura: Aura
var ghosts: Ghosts
var beams: Beams
var sigs: Signatures
var views: Array = []
var strokes: Array[Stroke] = []
var charging := [0.0, 0.0]
var _charge_tick := [0.0, 0.0]
var _arc_tick := [0.0, 0.0]
var _echo := [0.0, 0.0]
var _echo_tick := [0.0, 0.0]
var _charge_light: Array[Registries.Light] = [null, null]
var _kinds := {}
var _clash_pos := Vector3.ZERO
var _clash_t := 1.0
var _clash_light: Registries.Light
var _spts := PackedVector3Array()

func _init(k: Kit, a: Arcs, au: Aura, g: Ghosts, b: Beams, s: Signatures) -> void:
	kit = k; arcs = a; aura = au; ghosts = g; beams = b; sigs = s
	_spts.resize(12)

func clear() -> void:
	strokes.clear()
	charging = [0.0, 0.0]; _echo = [0.0, 0.0]
	_charge_light = [null, null]; _clash_light = null; _clash_t = 1.0

static func _id(f: int) -> String: return Core.fighter_ids[f]

## A curved brush stroke that draws itself and runs out: silk, wind or smoke.
func stroke(a: Vector3, mid: Vector3, b: Vector3, pal: int, width: float, life: float, style: int) -> void:
	if strokes.size() >= 24: strokes.pop_front()
	var s := Stroke.new(); s.a = a; s.mid = mid; s.b = b; s.pal = pal; s.width = width; s.life = life; s.style = style; s.seed = randf()
	strokes.append(s)

# ---- contact ---------------------------------------------------------------------------------

## The hit burst: one big star, a small white glint, a fast ring, needles biased along the blow and the fighter's own debris.
var _sup_at := [-9.0, -9.0]      # when each fighter's super last drew its burst

func impact(pos: Vector3, dir: Vector3, power: float, f: int, kind := "light", counter := false) -> void:
	var sup := kind == "super" or kind == "ultimate"
	# a super, a flurry or a volley strikes many times a second: only the first blow of it is a burst, the rest only throw
	# needles outward from a ring round the body, so the one being struck stays in view
	var again: bool = Kit.Batch.clock - _sup_at[f] < (1.2 if sup else 0.16) and (sup or power < 0.98)
	_sup_at[f] = Kit.Batch.clock
	if again:
		for i in 3:
			var out := kit.screen_dir(randf() * TAU)
			kit.needle(pos + out * 0.75, out * (7.0 + randf() * 7.0), 0.25 + randf() * 0.4, 0.012, 0.1, f, 8.0, 0.0)
		return
	var heavy := power > 0.5 or sup
	var S := (0.4 + power * 0.6) * (1.3 if counter else 1.0) * (1.12 if sup else 1.0) * (0.77 if kind == "heavy" else 1.0)
	var life := 0.13 + power * 0.1
	var ang := kit.angle(dir)
	var id := _id(f)
	kit.core(pos, S * (0.34 if sup else 0.42), 0.045 + power * 0.025, f, ang + PI / 2.0, 0.5, 0.75 + power * 0.25)
	kit.star(pos, S, life, f, ang, 14 if heavy else 10, 1.1)
	if counter and not sup: kit.ring(pos, S * 0.9, 0.1, f, 0.022, 0.5, Vector3.ZERO, 0.82, ang + PI / 2.0)
	var count := int(round(2.0 + power * 4.0))
	for i in count:
		var back := i % 4 == 3
		var t := ang + (PI if back else 0.0) + Kit.rnd(0.7 if back else 0.55)
		var d := kit.screen_dir(t)
		kit.needle(pos + d * (S * 0.8), d * ((7.0 + randf() * 10.0) * (0.6 + power) * (0.55 if back else 1.0)), S * (0.35 + randf() * (0.3 if back else 0.75)), 0.014 + power * 0.022, life * (0.8 + randf() * 0.5), f, 11.0, 0.5)
	_flavour(id, pos, dir, power, f, S, life, ang, heavy)
	if heavy:
		kit.heat(pos, S * 2.2, 0.24, 0.022 + power * 0.018)
	else: kit.heat(pos, S * 1.5, 0.14, 0.012)
	if sup:
		kit.decals.add(0, pos, 5.0, 0.4, f, 1.0, 1.2, 0.3)
	kit.flash(pos + Vector3(0, 0, 0.6), Palette.of(f).hot, 45.0 + power * 120.0 * (1.3 if counter else 1.0), 6.0 + power * 5.0, 0.14 + power * 0.14)

## What flies out of a hit is the attacker's element.
func _flavour(id: String, pos: Vector3, dir: Vector3, power: float, f: int, S: float, life: float, ang: float, heavy: bool) -> void:
	var n := int(1 + power * 2.5)
	var out := func(spread: float) -> Vector3: return kit.screen_dir(ang + Kit.rnd(spread))
	match id:
		"raiken":
			for i in int(2 + power * 3):
				var d: Vector3 = out.call(2.2)
				var a := pos - kit.fwd * 0.45
				arcs.bolt(a, a + d * (S * (0.9 + randf() * 0.8)), f, 0.028 + power * 0.028, life * 0.75, 1)
		"enma":
			for i in n:
				var d: Vector3 = out.call(2.0)
				kit.tongue(pos + d * (S * 0.35), d * (4.0 + power * 4.0), S * 0.3, S * 0.62, S * 0.22, S * 0.11, life * 1.3, f, 7.0, 0.45)
			for i in int(2 + power * 4):
				var d: Vector3 = out.call(2.6)
				var k := kit.shots.add(Kit.SMOKE, pos + d * (S * 0.55), 0.3 + power * 0.22, f)
				k.delay = 0.04; k.vel = d * 2.4 + Vector3(0, 0.8, 0); k.drag = 3.0; k.size(S * 0.08, S * 0.24); k.pull = 0.2
		"gozan":
			for i in n + 2:
				var d: Vector3 = out.call(1.6)
				kit.piece(Kit.ROCK, pos, d * (3.0 + randf() * 5.0 * (0.5 + power)) + Vector3(0, randf() * 2.0, Kit.rnd(1.0)), 0.04 + randf() * 0.07 * (0.5 + power), 0.3 + randf() * 0.25, f, 12.0, 2.0)
			for i in 3:
				var k := kit.shots.add(Kit.SMOKE, pos + out.call(2.5) * S * 0.4, 0.4, f)
				k.size(S * 0.15, S * 0.42); k.p0 = 1.0; k.alpha = 0.7; k.delay = 0.03
			if heavy: kit.decals.add(1, pos, 1.2 + power, 2.6, f, 1.0, 1.0)
		"kuroha":
			for i in n:
				var d: Vector3 = out.call(2.4)
				var k := kit.piece(Kit.FEATHER, pos + d * 0.12, d * (2.5 + randf() * 4.5), 0.1 + randf() * 0.1, 0.35 + randf() * 0.35, f, 2.5, 5.0)
				k.sy0 *= 0.55; k.sy1 *= 0.55
			for i in 2:
				var s := kit.shots.add(Kit.SLASH, pos, life * 1.2, f)
				s.ang = ang + (0.7 if i else -0.7); s.box(S * 1.25, S * 0.4, S * 1.25, S * 0.4); s.p0 = 0.1 if i else -0.1; s.pull = 0.7
		"seiran":
			for i in int(3 + power * 3):
				var a := ang + Kit.rnd(1.9)
				var s := kit.shots.add(Kit.WINDBLADE, pos + kit.screen_dir(a) * S * 0.25, life * 1.2 + randf() * 0.05, f)
				s.ang = a; s.vel = kit.screen_dir(a) * (5.0 + power * 6.0); s.drag = 9.0; s.box(S * 0.2, S * 0.34, S * 0.46, S * 0.66); s.delay = i * 0.012; s.pull = 0.6
		"hisame":
			for i in n + 1:
				var d: Vector3 = out.call(1.8)
				var k := kit.shots.add(Kit.CRYSTAL, pos + d * (S * 0.3), 0.2 + randf() * 0.18, f)
				k.face = Kit.AXIS; k.vel = d * (3.0 + randf() * 5.0); k.dir = d; k.drag = 8.0; k.box(S * 0.2, S * 0.07, S * (0.3 + randf() * 0.2), S * 0.11); k.pull = 0.5
			for i in int(1 + power * 2): kit.piece(Kit.FLAKE, pos + out.call(3.1) * S * 0.6, out.call(3.1) * 2.0, 0.045 + randf() * 0.07, 0.35 + randf() * 0.3, f, 1.5, 5.0).spin = 3.0
		"wukong":
			for i in int(3 + power * 3):
				var a := ang + Kit.rnd(2.2)
				var k := kit.shots.add(Kit.CLOUD, pos + kit.screen_dir(a) * (S * 0.5), life * 1.7, f)
				var sx := 1.0 if cos(a) >= 0.0 else -1.0
				k.vel = kit.screen_dir(a) * 2.6; k.drag = 5.0; k.box(S * 0.14 * sx, S * 0.1, S * 0.36 * sx, S * 0.27); k.delay = 0.02; k.pull = 0.3
			for i in n:
				var d: Vector3 = out.call(1.5)
				kit.tongue(pos + d * (S * 0.3), d * (5.0 + power * 3.0), S * 0.3, S * 0.6, S * 0.15, S * 0.06, life, f, 7.0, 0.5)
		"lingyu":
			var r := kit.shots.add(Kit.JADE, pos, life * 1.5, f); r.size(S * 0.3, S * 0.78); r.p0 = 1.0; r.pull = 0.5; r.fade = 0.5
			var r2 := kit.shots.add(Kit.JADE, pos + dir * 0.3, life * 1.3, f); r2.face = Kit.PLANE; r2.dir = Vector3(dir.x, dir.y + 0.2, 0.55); r2.size(S * 0.2, S * 0.9); r2.p0 = 1.0; r2.delay = 0.03
			for i in int(3 + power * 2):
				var a := ang + (i - 1.5) * 0.9 + Kit.rnd(0.3)
				var d := kit.screen_dir(a)
				stroke(pos, pos + kit.screen_dir(a + 0.7) * S * 0.9, pos + d * S * (1.3 + randf() * 0.5), f, 0.07 + power * 0.05, life * 1.8, Kit.R_SILK)
		"hitman":
			var m := kit.shots.add(Kit.MUZZLE, pos, 0.08, f)
			m.face = Kit.AXIS; m.dir = dir; m.box(S * 0.55, S * 0.4, S * 0.9, S * 0.65); m.pull = 0.6
			for i in n:
				var d: Vector3 = out.call(0.9)
				var k := kit.shots.add(Kit.BULLET, pos + d * S * 0.4, life * (0.7 + randf() * 0.5), f)
				k.face = Kit.AXIS; k.vel = d * (8.0 + randf() * 12.0); k.dir = d; k.drag = 9.0; k.box(S * 0.2, 0.022, S * 0.42, 0.014); k.pull = 0.5
			for i in int(2 + power * 3):
				var k := kit.shots.add(Kit.SMOKE, pos + out.call(2.0) * S * 0.25, 0.4 + randf() * 0.2, f)
				k.delay = 0.05; k.vel = dir * 0.8 + Vector3(0, 0.6, 0); k.size(S * 0.1, S * 0.3); k.p0 = 1.0; k.alpha = 0.65
		"jackpot":
			for i in int(2 + power * 3):
				var d: Vector3 = out.call(1.8)
				kit.piece(Kit.COIN, pos, d * (3.0 + randf() * 4.0) + Vector3(0, 1.0 + randf() * 2.0, Kit.rnd(1.0)), 0.045 + randf() * 0.035, 0.35 + randf() * 0.3, f, 11.0, 2.0)
			for i in 1:
				var a := PI / 2.0 + (i - (1.0 if heavy else 0.5)) * 0.95
				var k := kit.shots.add(Kit.SYMBOL, pos + kit.screen_dir(a) * S * 0.45, 0.34, f)
				k.delay = i * 0.035; k.vel = kit.screen_dir(a) * 2.6; k.drag = 6.0; k.size(S * 0.1, S * 0.25); k.p0 = 0 if heavy else [3, 1][i % 2]; k.pull = 0.8

## A barrier plate in the defender's colour, sparks of the attacker's thrown back off it.
func block(e: Dictionary) -> void:
	var att: int = e.get("attacker", 0); var vic: int = e.get("victim", 1 - att); var power: float = e.get("power", 0.5)
	var dir: Vector3 = e.dir; var a: Vector3 = e.pos - dir * 0.16
	var n := ((kit.eye - a).normalized() - dir * 0.85).normalized()
	# one plate, no more than half a body high, open in the middle
	var s := kit.shots.add(Kit.PLATE, a, 0.24, vic)
	s.face = Kit.PLANE; s.dir = n; s.box(0.3, 0.37, 0.38, 0.45); s.pull = 0.5; s.ang = Kit.rnd(0.15); s.p0 = 1.0
	var ang := kit.angle(dir) + PI
	for i in 5:
		var out := kit.screen_dir(ang + Kit.rnd(1.25))
		kit.needle(a + out * 0.4, out * (8.0 + randf() * 8.0), 0.2 + randf() * 0.3, 0.014, 0.12, att, 12.0, 0.55)
	for i in 3: kit.piece(Kit.SHARD, a, Vector3(-dir.x * 3.0 + Kit.rnd(2.0), 1.5 + Kit.rnd(2.0), Kit.rnd(1.5)), 0.03, 0.3, vic)
	kit.heat(a, 0.8, 0.16, 0.015)
	kit.flash(a + Vector3(0, 0, 0.6), Palette.of(vic).hot, 55.0 + power * 55.0, 7.0, 0.16)

## The guard gives way: the plate of a block, drawn once more at full size, bursts into slivers of the defender (theirs, not the
## attacker's: it was their shield) that fly on past them and drop.
func guardbreak(e: Dictionary) -> void:
	var att: int = e.get("attacker", 0); var vic: int = e.get("victim", 1 - att)
	var dir: Vector3 = e.dir; var a: Vector3 = e.pos - dir * 0.1
	var n := ((kit.eye - a).normalized() - dir * 0.85).normalized()
	var side := n.cross(Vector3.UP).normalized()
	var s := kit.shots.add(Kit.PLATE, a, 0.12, vic)
	s.face = Kit.PLANE; s.dir = n; s.box(0.8, 0.95, 1.05, 1.25); s.pull = 0.5; s.ang = Kit.rnd(0.2)
	kit.core(a, 0.42, 0.05, Kit.NEUTRAL, 0.0, 1.0, 0.8, 0.7)
	for i in 2: kit.ring(a, 1.5 + i * 0.7, 0.24 + i * 0.08, vic, 0.05, 0.45, n)
	# the slivers start where the plate was, the outer ones fastest
	for i in 34:
		var an := randf() * TAU; var r := sqrt(randf())
		var out := side * cos(an) + Vector3.UP * sin(an)
		kit.piece(Kit.SHARD, a + out * r * 0.5, out * (1.5 + r * 4.0) + dir * (1.5 + randf() * 4.0) + Vector3(0, 1.4, 0), 0.03 + randf() * 0.07, 0.5 + randf() * 0.35, vic, 11.0, 1.6)
	var ang := kit.angle(dir)
	for i in 14: kit.needle(a, kit.screen_dir(ang + Kit.rnd(0.9)) * (9.0 + randf() * 9.0), 0.3 + randf() * 0.5, 0.016, 0.18, vic, 11.0, 0.55)
	kit.heat(a, 1.8, 0.26, 0.03)
	kit.flash(a + Vector3(0, 0, 0.6), Palette.of(vic).hot, 150.0, 9.0, 0.24)

## Nothing was touched: a hollow arc of pushed air where the limb went through.
func whiff(e: Dictionary) -> void:
	var f: int = e.get("f", 0); var pos: Vector3 = e.pos
	var face: float = views[f].facing
	for i in 2:
		var s := kit.shots.add(Kit.SWOOSH, pos - Vector3(face * 0.2, i * 0.04, 0), 0.24 + i * 0.05, f)
		var sx := 0.6 - i * 0.14
		s.box(sx * face * 0.8, sx * 0.85, sx * face, sx * 1.05); s.ang = 0.0; s.pull = 0.4; s.delay = i * 0.03
	for i in 4: kit.needle(pos + Vector3(-face * (0.35 + randf() * 0.3), Kit.rnd(0.35), 0.05), Vector3(face * (3.0 + randf() * 3.0), 0, 0), 0.45, 0.007, 0.18, Kit.NEUTRAL, 5.0).alpha = 0.55

func clash(e: Dictionary) -> void:
	var pos: Vector3 = e.pos; var P: float = e.get("power", 0.8); var hold: bool = e.get("hold", false)
	var k: float = float(e.get("size", 1.0)) * (0.55 if hold else 1.0)
	if hold and dual_k > 0.0:
		# the double's beats: sparks and short cuts between the hands, not the whole emblem again
		_clash_pos = pos; _clash_t = 0.0
		var c := pos + Vector3(0, -0.34, 0)
		for i in 2:
			var cut := kit.shots.add(Kit.SLASH, c, 0.14, i)
			cut.ang = PI * 0.27 if i else PI * 0.73; cut.size(1.1 * dual_k); cut.sy0 = 0.14 * dual_k; cut.sy1 = cut.sy0; cut.p0 = 0.14 if i else -0.14; cut.pull = 0.9
		for i in 10: kit.needle(c, kit.screen_dir(randf() * TAU) * (10.0 * dual_k), 0.7 * dual_k, 0.018, 0.2, i & 1, 9.0)
		kit.heat(c, 2.0 * dual_k, 0.25, 0.025)
		kit.flash(c + Vector3(0, 0, 0.8), Vector3(0.8, 0.85, 1.0), 30.0, 8.0, 0.2)
		return
	_clash_pos = pos; _clash_t = 0.0
	if not hold: kit.core(pos, 0.9 * P + 0.3, 0.07, Kit.NEUTRAL, 0.0, 0.7)
	for i in 2:
		var s := kit.shots.add(Kit.SLASH, pos, 0.22, i)
		s.ang = PI * 0.27 if i else PI * 0.73; s.size((2.0 * P + 0.5) * k); s.sy0 = (0.75 * P + 0.2) * k; s.sy1 = s.sy0; s.p0 = 0.14 if i else -0.14; s.pull = 0.9
		kit.ring(pos, (1.3 + i * 0.9) * k, 0.2 + i * 0.07, i, 0.08, 0.5)
	if not hold:
		kit.star(pos, 1.1 * P + 0.3, 0.2, 0, 0.5, 9, 0.0, 0.4)
		kit.star(pos, 0.85 * P + 0.2, 0.2, 1, 0.1, 8, 0.0, 0.45)
	for i in (10 if hold else 22):
		kit.needle(pos, kit.screen_dir(randf() * TAU) * ((9.0 + randf() * 12.0) * k), (0.4 + randf()) * k, 0.03, 0.24, i & 1, 9.0)
	kit.heat(pos, 4.0 * k, 0.35, 0.04)
	if not hold: kit.decals.add(0, pos, 4.5, 0.45, Kit.NEUTRAL, 1.0, 1.2, 0.3)
	kit.flash(pos + Vector3(0, 0, 0.8), Vector3(0.8, 0.85, 1.0), 60.0 if hold else 260.0, 12.0, 0.25)

# ---- movement ------------------------------------------------------------------------------

func speed_lines(f: int, pos: Vector3, dir: Vector3, count := 14) -> void:
	for i in (count + 1) / 2:
		var a := Vector3(pos.x - dir.x * (0.1 + randf() * 0.9), pos.y + 0.12 + randf() * 1.7, pos.z + Kit.rnd(0.35))
		var s := kit.needle(a, dir * (3.0 + randf() * 5.0), 0.5 + randf() * 1.1, 0.01 + randf() * 0.018, 0.16 + randf() * 0.12, Kit.NEUTRAL if i % 3 else f, 7.0)
		s.alpha = 0.8; s.delay = randf() * 0.07

func dash(e: Dictionary, strength := 1.0) -> void:
	var f: int = e.f; var dir: Vector3 = (e.get("dir", Vector3.RIGHT) as Vector3).normalized(); var pos: Vector3 = e.pos
	speed_lines(f, pos, dir, int(13 * strength))
	var a := pos + Vector3(0, 0.95, 0)
	for i in 2:
		var s := kit.ring(a + dir * (i * 0.35 - 0.15), 1.0 - i * 0.35, 0.16 + i * 0.04, f if i else Kit.NEUTRAL, 0.06, 0.0, Vector3(dir.x, 0, 0.45))
		s.alpha = 0.7; s.delay = i * 0.03
	if pos.y < 0.3: kit.decals.add(0, pos, 1.6 * strength, 0.3, Kit.NEUTRAL, 0.8, 1.2, 0.2)
	kit.flash(a, Palette.of(f).main, 18.0, 5.0, 0.18)
	_echo[f] = 0.2 * strength; _echo_tick[f] = 0.0

func teleport(e: Dictionary) -> void:
	var f: int = e.f
	ghosts.snapshot(f)     # the view has not moved yet: this is the pose it left behind
	var k := 0
	for at: Vector3 in [e.from, e.to]:
		var delay := 0.045 * k
		var a := at + Vector3(0, 1.0, 0)
		var s := kit.shots.add(Kit.SLICES, a, 0.2, f)
		s.box(0.75, 1.7, 0.55 if k else 1.05, 1.3); s.p0 = -1.0 if k else 1.0; s.delay = delay; s.pull = 0.4
		kit.ring(at + Vector3(0, 0.9, 0), 1.2, 0.18, f, 0.09, 0.0, Vector3(0, 1, 0.22)).delay = delay
		kit.core(a, 0.55, 0.06, f, 0.0, 2.2).delay = delay
		kit.decals.add(0, at, 1.6, 0.3, f, 1.0, 1.2, 0.2, delay)
		if _id(f) == "kuroha":
			for i in 14: kit.piece(Kit.FEATHER, a + Vector3(Kit.rnd(0.2), Kit.rnd(0.6), 0), Vector3(Kit.rnd(3.0), Kit.rnd(2.0) + 0.5, Kit.rnd(1.0)), 0.12, 0.5, f, 2.5, 4.0).delay = delay
		k += 1
	kit.flash(e.to + Vector3(0, 1, 0.5), Palette.of(f).hot, 60.0, 7.0, 0.22)
	_echo[f] = 0.0

## The real destination, shown before the fighter arrives there.
func teleport_mark(e: Dictionary) -> void:
	var f: int = e.f; var to: Vector3 = e.to; var dur := float(e.get("dur", 0.25))
	var g := Vector3(to.x, 0.04, to.z)
	var s := kit.shots.add(Kit.RING, g, dur + 0.05, f); s.face = Kit.FLAT; s.size(0.9); s.p0 = 0.09
	kit.decals.add(0, g, 0.75, dur + 0.05, f, 1.0, 1.2, 0.7)
	for i in 6:
		kit.needle(to + Vector3((i - 2.5) * 0.13, 0.1, 0), Vector3(0, 3.0 + randf() * 3.0, 0), 0.5, 0.014, dur, f, 2.0, 0.2)
	var c := kit.shots.add(Kit.CORE, to + Vector3(0, 1.0, 0), dur, f); c.box(0.08, 0.5, 0.28, 1.0); c.pull = 0.5

func landing(e: Dictionary, scale: float) -> void:
	var f: int = e.f; var pos: Vector3 = e.pos
	kit.decals.add(0, pos, 1.0 + scale * 1.5, 0.28 + scale * 0.12, Kit.NEUTRAL, 0.55 + scale * 0.3, 1.2, 0.15)
	if scale > 0.8: kit.decals.add(1, pos, 0.7 + scale * 0.7, 2.6, f, 0.7, 0.5)

## The ground breaks in the colour of whoever did the slamming.
func slam(e: Dictionary, scale: float) -> void:
	var pal: int = 1 - int(e.get("f", 0)); var pos: Vector3 = e.pos
	kit.decals.add(0, pos, 3.5 * scale, 0.45, pal, 1.0, 1.2, 0.3)
	kit.decals.add(1, pos, 1.4 + scale * 0.9, 4.0, pal, 1.0, 1.3)
	var a := Vector3(pos.x, 0.5, pos.z + 0.4)
	kit.heat(a, 2.6 * scale, 0.3, 0.025)
	kit.flash(a, Palette.of(pal).hot, 80.0 * scale, 8.0, 0.3)
	for i in 10:
		kit.piece(Kit.ROCK if _id(pal) == "gozan" else Kit.SHARD, a, Vector3(Kit.rnd(7.0), 2.0 + randf() * 6.0, Kit.rnd(3.0)), 0.05, 0.3 + randf() * 0.25, pal)

func powerup(e: Dictionary) -> void:
	var f: int = e.f; var pos: Vector3 = e.pos; var a := pos + Vector3(0, 1.0, 0)
	var id := _id(f)
	aura.powered[f] = 2.0
	kit.core(a, 1.2, 0.08, f, 0.0, 1.4)
	kit.star(a, 1.9, 0.26, f, 0.0, 18, 0.0, -0.8)
	kit.ring(a, 2.9, 0.3, f, 0.08, 0.4)
	kit.heat(a, 4.5, 0.45, 0.04)
	kit.decals.add(0, pos, 6.0, 0.55, f, 1.0, 1.2, 0.4)
	kit.decals.add(1, pos, 2.6, 4.0, f, 1.0, 1.6)
	for i in 24:
		var d := kit.screen_dir(i / 24.0 * TAU + Kit.rnd(0.1))
		kit.needle(a + d * 0.6, d * (10.0 + randf() * 8.0), 0.7 + randf(), 0.028, 0.26, f, 7.0)
	if id == "raiken":
		for i in 7:
			arcs.bolt(a, Vector3(pos.x + Kit.rnd(2.2), 0.04 if randf() < 0.6 else 1.0 + randf() * 1.8, pos.z + Kit.rnd(1.0)), f, 0.07, 0.12 + randf() * 0.18, 2)
	else:
		for i in 14:
			var ang := i / 14.0 * TAU
			_mote(id, f, a + kit.screen_dir(ang) * 0.5, kit.screen_dir(ang) * (3.5 + randf() * 3.0), 1.5, 0.55)
	kit.flash(a, Palette.of(f).hot, 230.0, 13.0, 0.55, 0.35)

## A lick rises from an edge of the body, set just behind it so the character stays in front of its own energy.
func _lick(f: int, id: String, v: Node3D, lv: float) -> void:
	var names := ["shoulderL", "shoulderR", "elbowL", "elbowR", "handL", "handR", "head", "head"]
	var i := randi() % names.size()
	var at: Vector3 = v.get_point(names[i])
	var out := signf(at.x - (v.get_point("chest") as Vector3).x + Kit.rnd(0.02))
	at += Vector3(out * 0.1, 0.16 if names[i] == "head" else 0.08, -0.14)
	var up := Vector3(out * (0.15 + randf() * 0.35), 1.0, 0.0)
	var size := 1.0 + 0.4 * lv
	if id == "raiken":
		arcs.bolt(at, at + up * (0.3 + randf() * 0.3) * size + Vector3(Kit.rnd(0.12), 0, 0), f, 0.034, 0.11 + randf() * 0.06, 1 if randf() < 0.35 else 0, 0.3)
		return
	var t := kit.tongue(at + up * 0.08, up * (0.8 + randf() * 0.8), 0.13 * size, (0.21 + randf() * 0.14) * size, 0.07 * size, 0.028, 0.18 + randf() * 0.04, f, 2.0, 0.0)
	t.k = 0.9
	if randf() < 0.16 and not id in ["enma", "wukong"]: _mote(id, f, at, up * 0.8, 0.6, 0.15)

## One piece of the fighter's own matter, for auras, charging and power-ups.
func _mote(id: String, f: int, pos: Vector3, vel: Vector3, size := 1.0, life := 0.45) -> void:
	match id:
		"raiken": arcs.bolt(pos, pos + vel.normalized() * 0.35 * size, f, 0.02 * size, 0.09, 0)
		"enma": kit.tongue(pos, vel + Vector3(0, 2.4, 0), 0.12 * size, 0.24 * size, 0.09 * size, 0.04, life * 0.8, f, 1.5, -0.25)
		"gozan":
			var k := kit.piece(Kit.ROCK, pos, vel * 0.4 + Vector3(0, 1.2, 0), 0.055 * size, life * 1.4, f, -1.5, 2.0); k.spin = Kit.rnd(3.0)
		"kuroha":
			var k := kit.piece(Kit.FEATHER, pos, vel * 0.5 + Vector3(Kit.rnd(0.5), 0.9, 0), 0.09 * size, life * 1.5, f, -0.3, 2.0); k.sy0 *= 0.55; k.sy1 *= 0.55; k.spin = Kit.rnd(3.0)
		"seiran":
			var a := kit.angle(vel) + PI / 2.0
			var k := kit.shots.add(Kit.WINDBLADE, pos, life * 0.7, f); k.ang = a; k.vel = vel * 0.5 + Vector3(0, 1.6, 0); k.drag = 2.0; k.spin = 5.0; k.box(0.08 * size, 0.13 * size, 0.15 * size, 0.22 * size); k.pull = 0.4
		"hisame":
			if randf() < 0.55: kit.piece(Kit.FLAKE, pos, vel * 0.35 + Vector3(0, 0.3, 0), 0.05 * size, life * 1.4, f, 0.6, 2.0).spin = Kit.rnd(2.0)
			else:
				var k := kit.shots.add(Kit.CRYSTAL, pos, life * 1.3, f); k.face = Kit.AXIS; k.vel = Vector3(0, 0.8 + randf(), 0); k.dir = Vector3.UP; k.box(0.07 * size, 0.026 * size, 0.09 * size, 0.034 * size); k.pull = 0.3
		"wukong":
			if randf() < 0.45:
				var sx := signf(vel.x + 0.001)
				var k := kit.shots.add(Kit.CLOUD, pos, life * 1.3, f); k.vel = vel * 0.25 + Vector3(0, 0.7, 0); k.box(0.07 * sx * size, 0.05 * size, 0.17 * sx * size, 0.13 * size); k.pull = -0.1
			else: kit.tongue(pos, vel + Vector3(0, 2.4, 0), 0.1 * size, 0.2 * size, 0.05 * size, 0.02, life * 0.7, f, 1.5, -0.2)
		"lingyu":
			if randf() < 0.45:
				var k := kit.piece(Kit.JADE, pos, Vector3(0, 0.7, 0), 0.055 * size, life * 1.3, f, -0.2, 2.0); k.p0 = 1.0
			else: stroke(pos, pos + Vector3(Kit.rnd(0.5), 0.45, Kit.rnd(0.2)), pos + Vector3(Kit.rnd(0.3), 0.95, 0), f, 0.05 * size, life * 1.3, Kit.R_SILK)
		"hitman":
			if randf() < 0.4:
				var k := kit.shots.add(Kit.SMOKE, pos, life, f); k.vel = Vector3(Kit.rnd(0.2), 0.7, 0); k.size(0.03 * size, 0.12 * size); k.p0 = 1.0; k.alpha = 0.5
			else: kit.needle(pos, Vector3(0, 2.0 + randf() * 2.0, 0), 0.16 * size, 0.008, 0.25, f, 1.0)
		"jackpot":
			var r := randf()
			if r < 0.55: kit.piece(Kit.COIN, pos, vel * 0.3 + Vector3(0, 1.8, 0), 0.05 * size, life * 1.3, f, 4.0, 1.0)
			else:
				var k := kit.shots.add(Kit.SYMBOL, pos, life * 1.3, f); k.vel = Vector3(Kit.rnd(0.2), 0.8, 0); k.size(0.04 * size, 0.075 * size); k.p0 = randi() % 4; k.pull = 0.3

# ---- super ---------------------------------------------------------------------------------

func super_start(e: Dictionary) -> void:
	var f: int = e.f
	beams.super_start(f)
	var v: Node3D = views[f]
	var head: Vector3 = v.get_point("head")
	# the glint before the storm
	kit.core(head, 0.8, 0.12, f, 0.0, 0.12, 1.2, 1.0)
	kit.core(head, 0.4, 0.12, f, PI / 2.0, 0.14, 1.2, 1.05)
	var chest: Vector3 = v.get_point("chest")
	kit.ring(chest, 2.6, 0.3, f, 0.025, 0.3)
	kit.flash(chest, Palette.of(f).hot, 110.0, 10.0, 0.45)

func super_beat(e: Dictionary) -> void:
	var f: int = e.f; var beat := str(e.beat)
	var v: Node3D = views[f]
	var chest: Vector3 = v.get_point("chest")
	if beat == "slam": beams.erupt(views[1 - f].global_position, f)
	elif beat == "launch" or beat == "rush":
		kit.decals.add(0, e.pos, 3.5, 0.4, f, 1.0, 1.2, 0.3)
		kit.ring(chest, 2.0, 0.25, f, 0.11)
		_echo[f] = 0.55; _echo_tick[f] = 0.0
	else:
		kit.ring(chest, 2.2, 0.3, f, 0.055)
		var id := _id(f)
		for i in 12:
			var d := kit.screen_dir(i * TAU / 12.0)
			_mote(id, f, chest + d * 1.1, -d * 2.5, 1.4, 0.45)

# ---- what each weapon leaves at the contact ---------------------------------------------------------

var props: RefCounted

func _part(kind: String, o: Dictionary) -> void:
	var p: Variant = Core.mod.get("particles")
	if p and Core.toggles.get("particles", true): p.emit(kind, o)

## Which thing is in the hand for this blow.
func _weapon(id: String, move: String) -> String:
	match id:
		"raiken": return "vajra"
		"enma": return "iron"
		"gozan": return "maul"
		"kuroha": return "claw"
		"seiran": return "fan"
		"hisame": return "steel"
		"wukong": return "wood"
		"lingyu": return "jade"
		"hitman": return "knife" if move in ["jabC", "crossC", "uppercut", "airSpike"] else "gunmetal"
		"jackpot": return "chair" if move == "heavy" else "keyboard"
	return ""

## Small and short, at the point of contact: the material of the weapon, not another energy burst.
func weapon_contact(e: Dictionary) -> void:
	var f: int = e.attacker
	var pos: Vector3 = e.pos; var dir: Vector3 = e.dir
	var p: float = e.power
	var an := kit.angle(dir)
	var out := func(spread: float) -> Vector3: return kit.screen_dir(an + Kit.rnd(spread))
	match _weapon(_id(f), str(e.get("move", ""))):
		"vajra":
			_part("sparks", { pos = pos, dir = dir, count = 20.0 + p * 30.0, speed = 7.0, spread = 0.8, color = Vector3(1.0, 0.72, 0.2) })
		"iron":
			_part("sparks", { pos = pos, dir = dir, count = 26.0 + p * 34.0, speed = 8.0, spread = 0.7 })
			_part("chips", { pos = pos, count = 4.0 + p * 8.0, speed = 4.0 })
		"maul":
			_part("chips", { pos = pos, dir = dir, count = 16.0 + p * 30.0, speed = 6.0, spread = 0.9 })
			_part("dust", { pos = pos, count = 3.0 + p * 4.0, radius = 0.25, speed = 2.5, life = 0.8 })
		"claw":
			for i in 2:
				var d: Vector3 = out.call(0.5)
				var s := kit.needle(pos - d * 0.3, d * 3.0, 0.55, 0.012, 0.12, f, 4.0); s.delay = i * 0.02
			_part("feather", { pos = pos, count = 3.0 + p * 4.0, speed = 2.5 })
		"fan":
			_part("leaf", { pos = pos, count = 4.0 + p * 5.0, speed = 4.0 })
			for i in 4:
				var d: Vector3 = out.call(1.2)
				kit.needle(pos, d * 7.0, 0.45, 0.008, 0.14, f, 7.0)
		"steel":
			_part("sparks", { pos = pos, dir = dir, count = 18.0 + p * 24.0, speed = 8.0, spread = 0.6, color = Vector3(0.75, 0.85, 1.0) })
			for i in int(3 + p * 4): kit.piece(Kit.FLAKE, pos, out.call(2.5) * (1.0 + randf() * 2.0), 0.03 + randf() * 0.03, 0.4, f, 2.0, 4.0)
		"wood":
			_part("chips", { pos = pos, dir = dir, count = 6.0 + p * 12.0, speed = 5.0, spread = 0.8, color = Vector3(0.22, 0.11, 0.035) })
			_part("dust", { pos = pos, count = 1.0 + p * 2.0, radius = 0.12, speed = 1.5, life = 0.5, color = Vector3(0.3, 0.18, 0.08) })
		"jade":
			for i in int(5 + p * 6):
				var d: Vector3 = out.call(1.6)
				var s := kit.piece(Kit.CRYSTAL, pos, d * (2.0 + randf() * 4.0), 0.04, 0.3 + randf() * 0.2, f, 4.0, 4.0)
				s.face = Kit.AXIS; s.dir = d; s.box(0.07, 0.022, 0.05, 0.015)
		"knife":
			_part("sparks", { pos = pos, dir = dir, count = 22.0 + p * 24.0, speed = 9.0, spread = 0.5 })
		"gunmetal":
			_part("sparks", { pos = pos, dir = dir, count = 12.0 + p * 16.0, speed = 6.0, spread = 0.7 })
		"keyboard":
			if props:
				for i in int(3 + p * 8): props.key(pos, Vector3(dir.x * 2.0 + Kit.rnd(2.0), 1.5 + randf() * 3.0, Kit.rnd(1.5)))
		"chair":
			_part("chips", { pos = pos, dir = dir, count = 8.0 + p * 10.0, speed = 5.0, color = Vector3(0.06, 0.05, 0.08) })
			if props:
				for i in 4: props.key(pos, Vector3(Kit.rnd(3.0), 2.0 + randf() * 2.0, Kit.rnd(1.5)))

func move_start(e: Dictionary) -> void: _kinds[e.get("move", "")] = e.get("kind", "light")

func move_active(e: Dictionary) -> void:
	# a gun is not swung: no blade arc off a barrel or a trigger hand
	var limb := str(e.get("limb", "")); var move := str(e.get("move", "")); var id := _id(e.f)
	if id == "hitman" and str(_kinds.get(move, "")) == "special": return
	if limb == "weapon":
		var w := _weapon(id, move)
		if w in ["gunmetal", "maul"]: return          # a gun is not swung, and stone does not glow
		arcs.strike[e.f].pal = Kit.NEUTRAL if w == "knife" else e.f
	else: arcs.strike[e.f].pal = e.f
	arcs.start(e.f, limb, str(_kinds.get(move, "light")))

func charge_start(f: int) -> void:
	charging[f] = 0.001
	kit.decals.add(1, views[f].global_position, 2.0, 5.0, f, 0.85, 2.6)

func charge_stop(f: int) -> void:
	charging[f] = 0.0
	if _charge_light[f]: _charge_light[f].remove(); _charge_light[f] = null

# ---- continuous states ----------------------------------------------------------------------

func update(dt: float) -> void:
	for f in 2:
		var v: Node3D = views[f]; var lv: float = aura.level[f]; var id := _id(f)
		if _echo[f] > 0.0:
			_echo[f] -= dt; _echo_tick[f] -= dt
			if _echo_tick[f] <= 0.0: _echo_tick[f] = 0.055; ghosts.snapshot(f)
		# meter full or powered up: thin broken licks off shoulders, forearms and hair. Bars alone: a mote now and then
		_arc_tick[f] -= dt
		if _arc_tick[f] <= 0.0:
			if lv > 0.25 and not aura.down[f]:
				_arc_tick[f] = 0.028 + randf() * 0.03
				_lick(f, id, v, lv)
			elif aura.motes[f]:
				_arc_tick[f] = 0.35 + randf() * 0.35
				var at: Vector3 = v.get_point(["handL", "handR", "footL", "footR"][randi() % 4])
				var m := kit.needle(at + Vector3(Kit.rnd(0.05), 0.04, -0.06), Vector3(Kit.rnd(0.12), 0.5 + randf() * 0.4, 0), 0.07, 0.007, 0.2, f, 1.0, 0.0)
				m.alpha = 0.6; m.k = 0.6
		if charging[f] > 0.0:
			charging[f] += dt
			var t := minf(1.0, charging[f] / 1.2)
			var A := Core.fighter_aura[f]; var pel := Vector3(A.x, A.y, A.z)
			if not _charge_light[f]: _charge_light[f] = kit.hold(pel, Palette.of(f).hot, 1.0, 9.0, 0.35)
			_charge_light[f].pos = pel + Vector3(0, 0.6, -0.7); _charge_light[f].intensity = (3.0 + 8.0 * t) * Styles.light(id)
			_charge_tick[f] -= dt
			if _charge_tick[f] <= 0.0:
				_charge_tick[f] = 0.07
				var base: Vector3 = v.global_position
				for i in 2:
					kit.needle(Vector3(base.x + Kit.rnd(1.0), randf() * 0.9, base.z + Kit.rnd(0.6)), Vector3(0, 5.0 + randf() * 7.0, 0), 0.3 + randf() * 0.7 * t, 0.012, 0.22, f, 2.0, 0.0)
				if randf() < 0.3: kit.decals.add(0, base, 2.6, 0.35, f, 0.5, 1.2, 0.2)
				if randf() < 0.65 * t + 0.2:
					_mote(id, f, Vector3(base.x + Kit.rnd(1.1), 0.08 + randf() * 0.3, base.z + Kit.rnd(0.6)), Vector3(Kit.rnd(0.4), 2.0 + randf() * 2.0, 0), 1.2)
				var w := kit.warp.add(0, pel, 0.2, 0); w.size(1.8); w.k = 0.012 * t; w.p2 = 2.0
	for i in range(strokes.size() - 1, -1, -1):
		var s := strokes[i]
		s.age += dt
		if s.age >= s.life: strokes.remove_at(i); continue
		var t := s.age / s.life
		var head := minf(1.0, t * 2.4); var tail := maxf(0.0, t * 1.7 - 0.7)
		if head - tail < 0.02: continue
		for j in 12:
			var u := lerpf(head, tail, j / 11.0)
			_spts[j] = s.a.lerp(s.mid, u).lerp(s.mid.lerp(s.b, u), u)
		kit.ribbons.begin(s.style, s.pal, 1.0, s.seed)
		kit.ribbons.line(kit.eye, _spts, 12, s.width, 0.008, 1.0, 0.5)

## The beam clash: a knot of both colours at the meeting point, squeezed toward the side that is losing, with a ring that
## closes on it at every beat.
## > 0 while the two ultimates push against each other: the emblem's scale, which the mashing feeds.
var dual_k := 0.0

func update_clash(dt: float, state: Variant) -> void:
	_clash_t += dt
	if state == null or _clash_t > 0.5:
		if _clash_light: _clash_light.remove(); _clash_light = null
		return
	if dual_k > 0.0:
		# between their hands, under the faces, and nothing filling the middle: two thin rings and the frame
		var c := _clash_pos + Vector3(0, -0.34, 0)
		for f in 2:
			var share: float = state.get("p", 0.5) if f == 0 else 1.0 - float(state.get("p", 0.5))
			var ring := kit.live.add(Kit.RING, c, 1.0, f); ring.size(dual_k * (0.45 + 0.6 * share) * (1.0 + 0.1 * float(f))); ring.p0 = 0.045; ring.age = 0.2; ring.pull = 0.6 + 0.1 * f
		var hex := kit.live.add(Kit.STANCE, c, 1.0, Kit.NEUTRAL)
		var beat2 := fposmod(_clash_t / (7.0 / 60.0), 1.0)
		hex.size((1.5 - 0.85 * beat2) * dual_k); hex.p1 = beat2; hex.pull = 1.1; hex.alpha = 0.7
		if not _clash_light: _clash_light = kit.hold(c, Vector3(0.8, 0.85, 1.0), 30.0, 9.0, 0.5)
		_clash_light.pos = c + Vector3(0, 0, 0.9); _clash_light.intensity = (20.0 + 30.0 * (1.0 - beat2)) * (0.4 + dual_k)
		return
	var p: float = state.get("p", 0.5); var flip: bool = state.get("flip", false)
	var share := [p, 1.0 - p]
	var beat := fposmod(_clash_t / (7.0 / 60.0), 1.0)
	for f in 2:
		var side := (-1.0 if f == 0 else 1.0) * (-1.0 if flip else 1.0)
		var R := 0.3 + 0.45 * float(share[f])
		var at := _clash_pos + Vector3(side * 0.22, 0, 0.05 * f)
		var o := kit.live.add(Kit.ORB, at, 1.0, f); o.size(R * (1.0 + 0.12 * (1.0 - beat))); o.pull = 0.7 + 0.1 * f; o.seed = f * 0.4
		var m := kit.live.add(Kit.PETALS, at, 1.0, f)
		m.face = Kit.AXIS; m.dir = Vector3(side, 0, 0); m.box(R * 0.55, R * 1.5, R * 0.55, R * 1.5); m.p0 = 9; m.p2 = 0.35; m.age = 0.1; m.pull = 0.8; m.seed = fposmod(floorf(Core.time.game * 20.0) * 0.21 + f * 0.5, 1.0)
	var r := kit.live.add(Kit.STANCE, _clash_pos, 1.0, Kit.NEUTRAL)
	r.size(1.5 - 0.85 * beat); r.p1 = beat; r.pull = 1.1
	if not _clash_light: _clash_light = kit.hold(_clash_pos, Vector3(0.8, 0.85, 1.0), 60.0, 12.0, 0.5)
	_clash_light.pos = _clash_pos + Vector3(0, 0, 0.9); _clash_light.intensity = 30.0 + 45.0 * (1.0 - beat)
