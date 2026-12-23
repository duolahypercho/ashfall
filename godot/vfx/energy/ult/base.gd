extends RefCounted
## What every ultimate's effect file builds on: who is who, the clock of the running part, and short ways to the shared
## shapes, objects, dust and light. One instance per fighter file is made at load and reused.

const Kit := preload("../kit.gd")
const Arcs := preload("../arcs.gd")
const Aura := preload("../aura.gd")
const Ghosts := preload("../ghosts.gd")
const Props := preload("../props.gd")

var kit: Kit
var arcs: Arcs
var aura: Aura
var ghosts: Ghosts
var props: Props
var views: Array = []

var f := 0                  # attacker
var part := ""
var index := 0
var t := 0.0                # ticks into the part, from the choreography's own clock (hitstop holds it)
var age := 0.0              # seconds since the ultimate began
var d := 1.0                # from the attacker toward the victim
var _last := -1.0
var _held: Array = []       # props of this ultimate
var _lights: Array[Registries.Light] = []
var _glows := {}

## Look of the sky behind this ultimate: [top colour, world dim], [low colour, figure dim], pattern, pattern amount.
func sky() -> Array: return [Vector3(0.02, 0.02, 0.04), 0.4, Vector3(0.05, 0.04, 0.06), 0.15, 0, 0.0]
## How much of the body aura shows (0 = none).
func mood() -> Array: return []
func figure_dim() -> float: return -1.0       # how dark the fighters are right now; -1: the sky's own value
func pattern_scale() -> float: return 1.0      # how much of the sky's pattern shows right now
func aura_level() -> float: return 0.0

func a() -> Node3D: return views[f]
func v() -> Node3D: return views[1 - f]
func ap(name := "chest") -> Vector3: return views[f].get_point(name)
func vp(name := "chest") -> Vector3: return views[1 - f].get_point(name)
func ground(p: Vector3, lift := 0.0) -> Vector3: return Vector3(p.x, Core.ground(p.x, p.z) + lift, p.z)
func afoot() -> Vector3: return ground(a().global_position, 0.05)
func vfoot() -> Vector3: return ground(v().global_position, 0.05)
func col() -> Dictionary: return Palette.of(f)

## True once, on the frame the part's clock passes `tick`.
func at(tick: float) -> bool: return _last < tick and t >= tick
## True on every `every` ticks between from and to.
func beat_every(every: float, from := 0.0, to := 1e9) -> bool:
	return t >= from and t <= to and floorf(t / every) != floorf(maxf(_last, -1.0) / every)

# ---- hooks ----------------------------------------------------------------------------------------
## Ticks since the moment marked with mark(): game time may stand still inside an ultimate, its own clock does not.
func mark() -> Array: return [part, t]
func since(m: Array) -> float:
	if m.is_empty(): return 1e9
	return t - float(m[1]) if part == m[0] else t + 8.0

func begin() -> void: pass
func beat(_name: String) -> void: pass
func fx(_name: String, _e: Dictionary) -> void: pass
## A blow of the ultimate landed. The default composition of hits is not drawn during an ultimate: draw it here.
func hit(_e: Dictionary) -> void: pass
func tick(_dt: float) -> void: pass
func end() -> void: pass
## Every frame while no ultimate runs: for things that are left behind and still settle.
func rest(_dt: float) -> void: pass

func finish() -> void:
	end()
	for p in _held: props._give(p)
	_held.clear()
	for l in _lights:
		if l: l.remove()
	_lights.clear(); _glows.clear()

# ---- objects --------------------------------------------------------------------------------------

## A pooled real object, given back when the ultimate ends.
func take(name: String) -> Props.Prop:
	var p := props._take(name)
	if p: _held.append(p)
	return p

func place(p: Props.Prop, pos: Vector3, basis := Basis()) -> void:
	if p: props._show(p, Transform3D(basis, pos))

## Leaves the object where it is until the match is reset.
func leave(p: Props.Prop) -> void:
	if p == null: return
	_held.erase(p)
	props.keep(p)

static func aim(dir: Vector3) -> Basis: return Props._aim(dir.normalized())

# ---- matter (lit particles of the particle module) -------------------------------------------------

func emit(kind: String, o: Dictionary) -> void:
	var p: Variant = Core.mod.get("particles")
	if p and Core.toggles.get("particles", true): p.emit(kind, o)

func dust(pos: Vector3, count := 10.0, size := 0.4, speed := 2.5, life := 1.2) -> void:
	emit("dust", { pos = pos, count = count, radius = size, speed = speed, life = life })

func chips(pos: Vector3, count := 20.0, speed := 6.0, dir := Vector3.UP) -> void:
	emit("chips", { pos = pos, count = count, speed = speed, dir = dir, spread = 0.8 })

func sparks(pos: Vector3, dir: Vector3, count := 60.0, speed := 10.0) -> void:
	emit("sparks", { pos = pos, dir = dir, count = count, speed = speed, spread = 0.45 })

func rubble(pos: Vector3, n: int, size: float, speed: float, spread := Vector3(0.3, 0.3, 0.2)) -> void:
	props.burst(pos, n, size, speed, spread)

# ---- light and drawn shapes ------------------------------------------------------------------------

func flash(pos: Vector3, color: Vector3, intensity: float, reach := 8.0, life := 0.2) -> void:
	kit.flash(pos, color, intensity, reach, life)

## A light that stays: the same key moves it, intensity 0 switches it off.
func glow(key: String, pos: Vector3, color: Vector3, intensity: float, reach := 6.0, flicker := 0.15) -> void:
	var l: Registries.Light = _glows.get(key)
	if l == null or l.dead:
		l = kit.hold(pos, color, intensity, reach, flicker); _glows[key] = l; _lights.append(l)
	l.pos = pos; l.color = color; l.intensity = intensity; l.reach = reach

## A shape that follows something: rewritten every frame by the caller.
func live(kind: int, pos: Vector3, pal := -1, seed := 0.0) -> Kit.Spec:
	var s := kit.live.add(kind, pos, 1.0, f if pal < 0 else pal)
	s.seed = seed; s.pull = 0.3
	return s

func shot(kind: int, pos: Vector3, life: float, pal := -1) -> Kit.Spec:
	return kit.shots.add(kind, pos, life, f if pal < 0 else pal)

## A polyline ribbon through `pts`, camera facing.
func ribbon(style: int, pts: PackedVector3Array, w0: float, w1: float, alpha := 1.0, seed := 0.0, pal := -1) -> void:
	kit.ribbons.begin(style, f if pal < 0 else pal, 1.0, seed)
	kit.ribbons.line(kit.eye, pts, pts.size(), w0, w1, alpha)

## A straight stroke of light from a to b that draws itself and thins away.
func line(a0: Vector3, a1: Vector3, width: float, life: float, pal := -1) -> void:
	var s := shot(Kit.NEEDLE, (a0 + a1) * 0.5, life, pal)
	var half := a0.distance_to(a1) * 0.5
	s.face = Kit.AXIS; s.dir = (a1 - a0).normalized(); s.box(half * 0.9, width, half, width * 0.4); s.pull = 0.5

func silhouette(who: int, life: float, offset: Vector3) -> void:
	aura.clone(who, views[who], life, offset)
