extends RefCounted
## CPU side of the effects: turns a request into a handful of emitter records. Particles themselves live on the GPU.

const SMOKE := 0
const SPARKS := 1
const PROPS := 2
const EMITTER_BYTES := 128
const MAX_EM := 192
# flipbook variants
const PUFF := 0
const BALL := 1
const WISP := 2
const ROLL := 3
# birth shapes
const S_BALL := 0
const S_RING := 1
const S_LINE := 2
const S_SHELL := 3
const S_FAN := 4
const S_SPIRAL := 5
# spark types
const SPARK := 0
const FLAKE := 1
const EMBER := 2
const MOTE := 3
const ARC := 4
const COAL := 5
const SNOW := 6
const STREAK := 7
# spark colour ids
const HOT := 0
const P0 := 1
const P1 := 2
const BLOCK := 3
const MOLTEN := 4
# solid particle types
const FEATHER := 0
const LEAF := 1
const PETAL := 2
const ICE := 3
const COIN := 4
const CHIP := 5
const CASING := 6
const NEEDLE := 7
const HAIR := 8
const CONFETTI := 9
const TOKEN := 10

const DUST := Vector3(0.56, 0.40, 0.275)
const DUST_PALE := Vector3(0.64, 0.49, 0.36)
const DUST_DARK := Vector3(0.36, 0.25, 0.17)
const SOOT := Vector3(0.21, 0.17, 0.155)
const HELL_SMOKE := Vector3(0.17, 0.095, 0.08)
const FROST := Vector3(0.50, 0.72, 0.98)
const GUNSMOKE := Vector3(0.24, 0.26, 0.31)
const CLOUD := Vector3(0.92, 0.89, 0.84)

var smoke_list: Array = []
var spark_list: Array = []
var prop_list: Array = []
var smoke_until := 0.0
var spark_until := 0.0
var prop_until := 0.0
var sim_time := 0.0
var attract := PackedFloat32Array()
var push_data := PackedFloat32Array()
var push_count := 0
var lines: Array = []          # lingering effects

func _init() -> void:
	attract.resize(16)
	push_data.resize(64)

func clear() -> void:
	smoke_list.clear(); spark_list.clear(); prop_list.clear(); lines.clear()
	smoke_until = 0.0; spark_until = 0.0; prop_until = 0.0; push_count = 0
	attract.fill(0.0)

# ---- the one primitive: an emitter ------------------------------------------------------------

func _emit(pool: int, o: Dictionary) -> void:
	var count := mini(roundi(o.get("count", 0.0)), 400 if pool != SPARKS else 8000)
	if count <= 0 or not Core.toggles.particles: return
	var p: Vector3 = o.pos
	var d: Vector3 = o.get("dir", Vector3.UP)
	var l: Vector3 = o.get("line", Vector3.ZERO)
	var c: Vector3 = o.get("color", DUST)
	var sp: Vector2 = o.get("speed", Vector2.ZERO)
	var life: Vector2 = o.get("life", Vector2.ONE)
	var size: Vector2 = o.get("size", Vector2(0.1, 0.3))
	var tint_id := float(o.get("tint", 0))
	if pool == SMOKE and o.get("heat", 0.0) <= 0.0:
		# cold smoke of the soil's colour is dust: it stays below the knee unless a slam asks for more
		var top: float = o.get("ceil", 0.5 if c.is_equal_approx(DUST) or c.is_equal_approx(DUST_PALE) or c.is_equal_approx(DUST_DARK) else 0.0)
		tint_id = roundf(top * 100.0)
	var rec := PackedFloat32Array([p.x, p.y, p.z, o.get("radius", 0.0), d.x, d.y, d.z, o.get("spread", 0.0), l.x, l.y, l.z, o.get("up", 0.0),
		sp.x, sp.y, life.x, life.y, size.x, size.y, o.get("drag", 2.0), o.get("buoy", 0.0), c.x, c.y, c.z, o.get("density", 1.0),
		o.get("heat", 0.0), float(o.get("variant", 0)), float(o.get("shape", 0)), tint_id])
	var bytes := rec.to_byte_array()
	bytes.resize(EMITTER_BYTES)
	bytes.encode_u32(116, count); bytes.encode_u32(120, o.get("type", 0))
	var rec_o := { b = bytes, count = count }
	var until := sim_time + life.y + 0.2
	if pool == SMOKE: smoke_list.append(rec_o); smoke_until = maxf(smoke_until, until)
	elif pool == SPARKS: spark_list.append(rec_o); spark_until = maxf(spark_until, until + 0.6)
	else: prop_list.append(rec_o); prop_until = maxf(prop_until, until)

func smoke(o: Dictionary) -> void: _emit(SMOKE, o)
func sparks(o: Dictionary) -> void: _emit(SPARKS, o)
func props(o: Dictionary) -> void: _emit(PROPS, o)

## One frame of impulse on everything that floats: dashes and blasts push ash, embers and dust away.
func push(pos: Vector3, radius: float, radial: float, dir := Vector3.ZERO) -> void:
	if push_count >= 8: return
	var i := push_count * 8
	push_data[i] = pos.x; push_data[i + 1] = pos.y; push_data[i + 2] = pos.z; push_data[i + 3] = radius
	push_data[i + 4] = dir.x; push_data[i + 5] = dir.y; push_data[i + 6] = dir.z; push_data[i + 7] = radial
	push_count += 1

## Where the motes of attractor i are drawn to.
func attractor(i: int, pos: Vector3, strength: float) -> void:
	var k := i * 4
	attract[k] = pos.x; attract[k + 1] = pos.y; attract[k + 2] = pos.z; attract[k + 3] = strength

## The ground where something lands or starts, h metres above it.
static func ground(pos: Vector3, h := 0.14) -> Vector3:
	return Vector3(pos.x, Core.ground(pos.x, pos.z) + h, pos.z)

# ---- colours per fighter ----------------------------------------------------------------------

## Dark smoke of player f's energy.
static func soot(f: int) -> Vector3:
	if Core.fighter_ids[f] == "enma": return HELL_SMOKE
	return SOOT.lerp(Palette.of(f).main * 0.3, 0.35)

static func tint(f: int) -> int: return P1 if f == 1 else P0

# ---- building blocks --------------------------------------------------------------------------

## Dust racing outward along the ground with a rolling leading edge.
func dust_ring(pos: Vector3, o := {}) -> void:
	var radius: float = o.get("radius", 0.3); var speed: float = o.get("speed", 7.0); var size: float = o.get("size", 0.45)
	var count: float = o.get("count", 40.0); var life: float = o.get("life", 1.3); var density: float = o.get("density", 1.0); var color: Vector3 = o.get("color", DUST)
	var p := ground(pos, maxf(0.06, size * 0.28))
	# only the heavy ones rise above the knee, and those go behind the fighters
	var top: float = o.get("ceil", 1.8 if speed >= 8.5 or size >= 0.45 else 0.5)
	if top > 0.8: count *= 1.25; size *= 1.15; density *= 1.15
	# a tight leading front so the ring reads as one wave, not a field of puffs
	smoke({ pos = p, shape = S_RING, radius = radius, count = count * 0.55, speed = Vector2(speed * 0.92, speed * 1.1), life = Vector2(life * 0.7, life * 1.15), size = Vector2(size * 0.45, size * 1.2), drag = 4.2, buoy = 0.12, variant = ROLL, color = color, density = density * 0.85, spread = 0.02, ceil = top })
	smoke({ pos = p, shape = S_RING, radius = radius * 1.1, count = count * 0.25, speed = Vector2(speed * 0.7, speed * 1.0), life = Vector2(life * 0.5, life), size = Vector2(size * 0.3, size * 0.75), drag = 4.0, buoy = 0.3, variant = WISP, color = color, density = density, spread = 0.1, ceil = top })
	# thin haze left behind, rising
	smoke({ pos = p, shape = S_RING, radius = radius * 0.8, count = count * 0.3, speed = Vector2(speed * 0.3, speed * 0.75), life = Vector2(life * 0.8, life * 1.4), size = Vector2(size * 0.3, size * 0.95), drag = 3.6, buoy = 0.45, variant = PUFF, color = color.lerp(DUST_PALE, 0.6), density = density * 0.42, spread = 0.18, up = speed * 0.08, ceil = top })
	sparks({ pos = p, shape = S_RING, radius = radius, count = count * 0.7, type = EMBER, tint = HOT, speed = Vector2(speed * 0.3, speed * 0.8), life = Vector2(0.5, 1.4), size = Vector2(0.006, 0), spread = 0.6, up = 0.6 })
	push(p, radius + speed * 0.3, speed * 0.55)

func puff(pos: Vector3, o := {}) -> void:
	var speed: float = o.get("speed", 2.0); var size: float = o.get("size", 0.35); var life: float = o.get("life", 0.9)
	smoke({ pos = pos, dir = o.get("dir", Vector3.UP), spread = o.get("spread", 0.8), count = o.get("count", 8.0), radius = o.get("radius", 0.1), speed = Vector2(speed * 0.35, speed), life = Vector2(life * 0.65, life * 1.25),
		size = Vector2(size * 0.4, size), drag = o.get("drag", 4.0), buoy = o.get("buoy", 0.25), variant = o.get("variant", PUFF), color = o.get("color", DUST), density = o.get("density", 1.0), up = o.get("up", 0.0) }.merged({ ceil = o.ceil } if o.has("ceil") else {}))

func spark_cone(pos: Vector3, dir: Vector3, o := {}) -> void:
	var speed: float = o.get("speed", 12.0); var life: float = o.get("life", 0.55)
	sparks({ pos = pos, dir = dir, spread = o.get("spread", 0.35), count = o.get("count", 80.0), radius = 0.04, speed = Vector2(speed * 0.25, speed), life = Vector2(life * 0.35, life * 1.2), size = Vector2(o.get("size", 0.008), 0), type = SPARK, tint = o.get("tint", HOT), up = o.get("up", 0.5) })

func flakes(pos: Vector3, dir: Vector3, count := 18.0, speed := 7.0, t := HOT) -> void:
	sparks({ pos = pos, dir = dir, spread = 0.55, count = count, radius = 0.05, speed = Vector2(speed * 0.3, speed), life = Vector2(0.5, 1.2), size = Vector2(0.022, 0), type = FLAKE, tint = t, up = 1.8 })

func embers(pos: Vector3, o := {}) -> void:
	var speed: float = o.get("speed", 3.0); var life: float = o.get("life", 1.8)
	sparks({ pos = pos, dir = o.get("dir", Vector3.UP), spread = o.get("spread", 0.9), count = o.get("count", 40.0), radius = o.get("radius", 0.3), speed = Vector2(speed * 0.15, speed), life = Vector2(life * 0.4, life * 1.4), size = Vector2(0.011, 0), type = EMBER, tint = o.get("tint", HOT), up = o.get("up", 0.8) })

## f: player whose energy burns, -1 = natural fire.
func explosion(pos: Vector3, power := 0.6, f := -1) -> void:
	var s := 0.55 + power * 0.9
	var st := MOLTEN if f < 0 else tint(f)
	var c := SOOT if f < 0 else soot(f)
	var glow := 0 if f < 0 else f + 1
	# fireball: hot cores that cool into dark smoke, thrown outward around a dense heart (without it the puffs read as a ring)
	smoke({ pos = pos, spread = 1.0, count = 3 + power * 2, radius = 0.16 * s, speed = Vector2(0, 1.4), life = Vector2(0.7, 1.25), size = Vector2(0.40 * s, 0.90 * s), drag = 5.0, buoy = 0.9, variant = BALL, color = c, heat = 1.25, tint = glow })
	smoke({ pos = pos, spread = 1.0, count = 9 + power * 11, radius = 0.26 * s, speed = Vector2(0.6, 5.6 * s), life = Vector2(0.55, 1.2), size = Vector2(0.24 * s, 0.58 * s), drag = 5.5, buoy = 0.95, variant = BALL, color = c, heat = 1.15, tint = glow })
	smoke({ pos = pos, spread = 1.0, count = 5 + power * 6, radius = 0.3 * s, speed = Vector2(1.2, 7.4 * s), life = Vector2(0.6, 1.3), size = Vector2(0.16 * s, 0.46 * s), drag = 4.6, buoy = 0.8, variant = PUFF, color = c, density = 0.6, heat = 0.25, tint = glow })
	if pos.y < 1.8: dust_ring(pos, { radius = 0.3 * s, speed = 5 * s + 2, size = 0.34 * s, count = 20 + power * 20, life = 1.3 })
	sparks({ pos = pos, spread = 1.0, count = 40 + power * 90, radius = 0.1, speed = Vector2(1.5, 11 + power * 9), life = Vector2(0.2, 1.1), size = Vector2(0.007, 0), type = SPARK, tint = st, up = 1.5 })
	flakes(pos, Vector3.UP, 8 + power * 26, 6 + power * 4, st)
	embers(pos, { count = 40 + power * 120, speed = 5 * s, radius = 0.3 * s, tint = st })
	push(pos, 2.5 + power * 3, 5 + power * 9)

## A towering dust and fire column that lingers.
func column(pos: Vector3, power := 1.0, duration := 1.6, f := 1) -> void:
	var base := ground(pos + Vector3(0, 0, -0.9), 0.2)
	var st := HOT if f < 0 else tint(f)
	var c := SOOT if f < 0 else soot(f)
	var glow := 0 if f < 0 else f + 1
	explosion(base, power, f)
	dust_ring(base, { radius = 0.7, speed = 13 * power, size = 0.55, count = 36, life = 1.4, density = 0.65 })
	linger(duration, func(_dt: float, t: float, l: Dictionary):
		var k := 1.0 - t * 0.75
		# narrow and dense, so it stacks into one trunk that billows out at the top
		smoke({ pos = base, spread = 0.07, radius = 0.35 * power, count = take(l, "fire", 46 * k), speed = Vector2(2, 8 * power), life = Vector2(1.0, 2.0), size = Vector2(0.4, 1.0 * power), drag = 1.8, buoy = 1.6, variant = BALL, color = c, heat = 1.35 * k, tint = glow })
		smoke({ pos = base, spread = 0.1, radius = 0.55 * power, count = take(l, "smoke", 28 * k), speed = Vector2(1.5, 6.5 * power), life = Vector2(1.0, 1.6), size = Vector2(0.5, 1.4 * power), drag = 1.5, buoy = 1.1, variant = PUFF, color = DUST_DARK, density = 0.8, heat = 0.12, tint = glow })

		smoke({ pos = base, shape = S_RING, radius = 0.8, count = take(l, "skirt", 16 * k), speed = Vector2(3, 7), life = Vector2(1, 1.8), size = Vector2(0.25, 0.65), drag = 3.0, buoy = 0.2, variant = ROLL, color = DUST, density = 0.85 })
		embers(base, { count = take(l, "ember", 260 * k), speed = 9.0, radius = 0.7, life = 2.2, tint = st, spread = 0.35, up = 3.0 })
		spark_cone(base, Vector3.UP, { count = take(l, "spark", 180 * k), speed = 16.0, spread = 0.55, tint = st, life = 0.8 })
		push(base, 4, 3, Vector3(0, 3, 0)))

# ---- the small things -------------------------------------------------------------------------

## Colour of a solid particle when the caller gives none.
static func prop_color(type: int, f := -1) -> Vector3:
	match type:
		FEATHER: return Vector3(0.020, 0.016, 0.034)
		LEAF: return Vector3(0.10, 0.34, 0.06)
		PETAL: return Vector3(0.95, 0.30, 0.46)
		ICE: return Vector3(0.22, 0.55, 0.92)
		COIN: return Vector3(1.0, 0.68, 0.22)
		CHIP: return Palette.SOIL.rock * 1.35
		CASING: return Vector3(0.82, 0.55, 0.24)
		NEEDLE: return Vector3(0.45, 0.72, 0.98)
		HAIR: return Vector3(1.0, 0.66, 0.14)
		CONFETTI: return Vector3(0.95, 0.10, 0.55)
		TOKEN: return Vector3(0.55, 0.03, 0.04)
	return Vector3.ONE if f < 0 else Palette.of(f).main

## A handful of solid things. o: dir spread speed(Vector2) life(Vector2) size radius up color swirl(seconds)
func scatter(type: int, pos: Vector3, count: float, o := {}) -> void:
	const SIZE := [0.11, 0.088, 0.064, 0.09, 0.048, 0.055, 0.046, 0.12, 0.09, 0.032, 0.055]
	const LIFE := [2.6, 2.6, 2.8, 1.8, 3.5, 4.0, 4.5, 1.4, 1.8, 2.4, 3.0]
	var life: float = LIFE[type]
	if type in [LEAF, PETAL, FEATHER, CONFETTI, HAIR]: count *= 0.4
	props({ pos = pos, dir = o.get("dir", Vector3.UP), spread = o.get("spread", 0.7), count = count, radius = o.get("radius", 0.15), speed = o.get("speed", Vector2(1.0, 3.5)), life = o.get("life", Vector2(life * 0.6, life * 1.2)),
		size = Vector2(o.get("size", SIZE[type]), 0), up = o.get("up", 1.0), color = o.get("color", prop_color(type)), variant = type, heat = o.get("swirl", 0.0), shape = o.get("shape", S_BALL), line = o.get("line", Vector3.ZERO) })

func frost(pos: Vector3, count: float, radius := 0.6, speed := 1.2) -> void:
	# heavy cold air: pours out low and sinks
	smoke({ pos = ground(pos, 0.12), shape = S_RING, radius = radius, count = count, speed = Vector2(speed * 0.4, speed), life = Vector2(0.9, 1.7), size = Vector2(0.16, 0.44), drag = 2.2, buoy = -0.12, variant = ROLL, color = FROST, density = 0.34, spread = 0.02 })
	smoke({ pos = ground(pos, 0.25), dir = Vector3.UP, spread = 1.0, radius = radius, count = count * 0.4, speed = Vector2(0.1, 0.5), life = Vector2(0.8, 1.5), size = Vector2(0.12, 0.36), drag = 2.0, buoy = -0.15, variant = WISP, color = FROST, density = 0.55 })
	sparks({ pos = pos, shape = S_SHELL, radius = radius + 0.2, count = count * 3, type = EMBER, tint = BLOCK, speed = Vector2(0.1, 0.6), life = Vector2(0.4, 1.2), size = Vector2(0.006, 0) })

func gunsmoke(pos: Vector3, dir: Vector3, count := 8.0) -> void:
	smoke({ pos = pos, dir = dir, spread = 0.2, count = count * 0.6, radius = 0.05, speed = Vector2(0.6, 4.2), life = Vector2(0.6, 1.3), size = Vector2(0.06, 0.28), drag = 4.0, buoy = 0.35, variant = PUFF, color = GUNSMOKE, density = 0.38 })
	smoke({ pos = pos, dir = dir.lerp(Vector3.UP, 0.5), spread = 0.3, count = count * 0.5, radius = 0.05, speed = Vector2(0.2, 1.0), life = Vector2(1.0, 2.0), size = Vector2(0.08, 0.34), drag = 2.0, buoy = 0.45, variant = WISP, color = GUNSMOKE, density = 0.85 })

## A round, bright, cartoon-solid cloud.
func cloud(pos: Vector3, count := 9.0, size := 0.34, speed := 1.8) -> void:
	smoke({ pos = pos, dir = Vector3.UP, spread = 1.0, count = count, radius = 0.22, speed = Vector2(speed * 0.3, speed), life = Vector2(0.45, 0.85), size = Vector2(size * 0.7, size), drag = 6.0, buoy = 0.3, variant = BALL, color = CLOUD, density = 1.6 })
	sparks({ pos = pos, spread = 1.0, count = count * 3, radius = 0.25, speed = Vector2(0.8, 3.0), life = Vector2(0.25, 0.7), size = Vector2(0.007, 0), type = EMBER, tint = HOT, up = 0.6 })

## A flat round burst in the plane of the picture (the fight plane), for things that fly all ways round a blow.
func around(pos: Vector3, type: int, count: float, speed: Vector2, life: Vector2, size: float, t: int, radius := 0.08) -> void:
	sparks({ pos = pos, dir = Vector3(0, 0, 1), shape = S_FAN, spread = 0.3, radius = radius, count = count, type = type, tint = t, speed = speed, life = life, size = Vector2(size, 0) })

# ---- lingering --------------------------------------------------------------------------------

## Runs tick(dt, t01, record) every frame for `duration` sim seconds. take(record, key, rate) turns a rate into whole particles.
## A key replaces any earlier effect with the same key.
func linger(duration: float, tick: Callable, key := "") -> void:
	if key != "": stop(key)
	lines.append({ t = 0.0, dur = duration, tick = tick, acc = {}, dt = 0.0, key = key })

func stop(key: String) -> void:
	for i in range(lines.size() - 1, -1, -1):
		if lines[i].key == key: lines.remove_at(i)

static func take(l: Dictionary, key: String, rate: float) -> float:
	var v: float = l.acc.get(key, randf()) + rate * l.dt
	var n := floorf(v)
	l.acc[key] = v - n
	return n

func update(dt: float) -> void:
	for l in lines.duplicate():
		l.dt = dt; l.t += dt
		l.tick.call(dt, minf(1.0, l.t / l.dur), l)
		if l.t >= l.dur: lines.erase(l)

# ---- public emit ------------------------------------------------------------------------------

const KINDS: Array[String] = ["sparks", "flakes", "smoke", "dust", "dustRing", "embers", "motes", "explosion", "column", "feather", "leaf", "petal", "ice", "frost", "coin", "chips", "casing", "gunsmoke", "cloud"]

## opts: pos, dir, power, color (fighter 0|1, or a Vector3 / [r, g, b] for smoke, sparks and the solid kinds), count, radius, speed, life, duration
func emit(kind: String, o := {}) -> void:
	var pos: Vector3 = o.get("pos", Vector3(0, 1, 0))
	var c: Variant = o.get("color", null)
	var f: int = c if c is int else -1
	var rgb: Variant = null
	if c is Vector3: rgb = c
	elif c is Array: rgb = Vector3(c[0], c[1], c[2])
	var power: float = o.get("power", 0.5)
	var dir: Vector3 = o.get("dir", Vector3.UP)
	var st := HOT if f < 0 else tint(f)
	# sparks asked for by colour (weapon contacts, broken scenery): cool steel is blue-white, everything else orange metal, never a cream fan
	var metal := st if f >= 0 else (BLOCK if rgb != null and (rgb as Vector3).z > (rgb as Vector3).x else MOLTEN)
	match kind:
		"sparks": spark_cone(pos, dir, { count = o.get("count", 60 + power * 300), speed = o.get("speed", 8 + power * 12), spread = o.get("spread", 0.4), tint = metal, size = 0.006 })
		"flakes": flakes(pos, dir, o.get("count", 20), o.get("speed", 7.0), st)
		"smoke": puff(pos, { dir = dir, count = o.get("count", 10), size = o.get("radius", 0.45), speed = o.get("speed", 1.5), color = rgb if rgb != null else SOOT, life = o.get("life", 1.6) })
		"dust": puff(pos, { dir = dir, count = o.get("count", 10), size = o.get("radius", 0.4), speed = o.get("speed", 2.5), life = o.get("life", 1.2) })
		"dustRing": dust_ring(pos, { radius = o.get("radius", 0.3), speed = o.get("speed", 4 + power * 8), size = o.get("size", 0.3 + power * 0.4), count = o.get("count", 40) })
		"embers": embers(pos, { count = o.get("count", 60), speed = o.get("speed", 3.0), radius = o.get("radius", 0.4), tint = st })
		"motes": sparks({ pos = pos, shape = S_SHELL, radius = o.get("radius", 1.4), count = o.get("count", 60), type = MOTE | (int(o.get("attractor", 3)) << 8), tint = st, speed = Vector2(0.6, 2), life = Vector2(0.5, 1.1), size = Vector2(0.008, 0) })
		"explosion": explosion(pos, o.get("power", 0.6), f)
		"column": column(pos, o.get("power", 1.0), o.get("duration", 1.6), f)
		"frost": frost(pos, o.get("count", 14), o.get("radius", 0.6))
		"gunsmoke": gunsmoke(pos, dir, o.get("count", 10))
		"cloud": cloud(pos, o.get("count", 10))
		"feather", "leaf", "petal", "ice", "coin", "chips", "casing":
			var type: int = { feather = FEATHER, leaf = LEAF, petal = PETAL, ice = ICE, coin = COIN, chips = CHIP, casing = CASING }[kind]
			var args := { dir = dir, spread = o.get("spread", 0.7), color = rgb if rgb != null else prop_color(type) }
			if o.has("speed"): args.speed = Vector2(float(o.speed) * 0.3, o.speed)
			scatter(type, pos, o.get("count", 14), args)
