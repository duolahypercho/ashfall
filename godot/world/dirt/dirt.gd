extends GameModule
## ASHFALL dirt: a GPU ground that gets dug, thrown, piles up and stays dug, plus every solid grain, clod and rock.
##
## For other modules (through Core.mod.dirt):
##   impulse({ type = "crater"|"trench"|"blast"|"scuff"|"lift", pos, pos2?, dir?, radius, depth?, strength, up?, duration? })
##   mark({ kind, pos, pos2?, radius, amount = 1, shape?, reach = 1, seed? })      a lasting mark in Core.tex.mark
##       kind   "char" (r)  "frost" (g, melts to wet)  "ice" (g, held until the next round)  "glass" (b)  "wet" (b)  "jade"/"gold" (a; `gold` says which was last)
##       shape  "disc" (default)  "ring"  "line" (default with pos2; radius = half width)  "branches" (forked lightning)
##              "spiral" (three arms, two turns)  "lotus" (eight petals)        reach 0..1 draws a spiral or lotus from the middle outwards
##   fissure(pos, pos2, { width = 0.12, depth = 0.35, heat = 0, branches = 3, open = 0.25 })   a real crack; heat 1 = molten rock cooling over 30 s
##   plates(pos, radius, count, heat = 0)     slabs of broken crust standing up in a ring
##   ground_height(x, z), reset(), stats()
## The toggle `dirt` off: no passes, no draws, no casters, and tex.height shows the untouched rest shape.

const Sim := preload("sim.gd")
const Effects := preload("effects.gd")
const Reactions := preload("reactions.gd")
const Stats := preload("stats.gd")

var sim: Sim
var fx: Effects
var _reactions: Reactions
var _draw_pass := {}
var _motion_pass := {}
var _motion_ready := false
var motion_vectors := true            # off only for matched pictures (motion_shots.gd)
var _lift_id := 0

func setup() -> void:
	sim = Sim.new()
	sim.setup()
	fx = Effects.new(sim)
	_reactions = Reactions.new(sim, fx)
	# early: feet and other effects may read this frame's ground
	Core.add_pass("sim", "dirt.sim", sim.run, -10)
	_draw_pass = Core.add_pass("opaque", "dirt.draw", func(l: int, fb: RID) -> void:
		sim.gpu.draw(l, fb)
		sim.pieces.draw(l, fb))
	_motion_pass = Core.add_pass("motion", "dirt.motion", func(l: int, fb: RID) -> void:
		sim.gpu.draw_motion(l, fb)
		sim.pieces.draw_motion(l, fb)
		_motion_ready = true)
	# Exercise debris motion with the real framebuffer once before the first
	# strike, then skip the entire pass when the simulation is at rest.
	Core.add_pass("shadow", "dirt.motion_switch", func() -> void:
		_motion_pass.enabled = motion_vectors and Core.toggles.dirt and (not _motion_ready or sim.in_motion()))

func ready_late() -> void:
	sim.gpu.setup_draws()
	sim.pieces.setup_draws()

func update(dt: float, _real_dt: float) -> void:
	# a disabled pass lets the core skip opening the raw render pass at all
	_draw_pass.enabled = Core.toggles.dirt
	if not Core.toggles.dirt: return
	_reactions.update(dt)
	fx.update(dt)

func impulse(o: Dictionary) -> void:
	if not Core.toggles.dirt: return
	var pos: Vector3 = o.pos
	var radius: float = o.get("radius", 1.0)
	var strength: float = o.get("strength", 1.0)
	var dir: Vector3 = o.dir if o.get("dir") != null else Vector3.RIGHT
	var end: Vector3 = o.pos2 if o.get("pos2") != null else pos + dir.normalized() * radius * 3.0
	match o.type:
		"crater": fx.crater(pos, radius, o.get("depth", minf(0.45, 0.14 * radius)), 3.0 + 2.5 * minf(1.5, strength), o.get("depth", 0.0) > 0.22, 0.0, o.get("dir"))
		"trench": fx.trench(pos, end, radius, o.get("depth", 0.22), o.get("depth", 0.22), o.get("duration", 0.3), minf(1.0, strength * 0.6))
		"blast": fx.blast(pos, radius, 4.0 * strength, o.get("up", 2.2), o.get("depth", 0.02))
		"scuff": fx.scuff(pos, end, radius, o.get("depth", 0.05), 4.0 * strength, 800.0 * strength)
		"lift":
			_lift_id += 1
			fx.levitate("impulse%d" % (_lift_id % 4), func() -> Variant: return pos, radius, o.get("up", 1.0), o.get("duration", 1.5))

func mark(o: Dictionary) -> void:
	if Core.toggles.dirt: fx.mark(o)

func fissure(pos: Vector3, pos2: Vector3, o := {}) -> void:
	if Core.toggles.dirt: fx.fissure(pos, pos2, o.get("width", 0.12), o.get("depth", 0.35), o.get("heat", 0.0), o.get("branches", 3), o.get("open", 0.25))

func plates(pos: Vector3, radius: float, count: int, heat := 0.0) -> void:
	if Core.toggles.dirt: sim.pieces.plates(pos, radius, count, heat)

## Which of the two dusts the alpha channel of the marks was last: 1 gold, 0 jade.
var gold: float:
	get: return sim.gpu.marks.gold

func ground_height(x: float, z: float) -> float: return sim.ground_height(x, z)

func reset() -> void: _reactions.reset()

## Test support: volumes, extremes and NaNs read back from the GPU. Slow.
func stats() -> Dictionary: return Stats.read(sim)
