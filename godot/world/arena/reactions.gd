extends RefCounted
## What the fight does to the map. Presentation only: it listens and never talks back to the rules.

# effects of an ultimate that hit hard enough to shake what stands around (radius in metres)
const HEAVY := { walls_clap = 4.0, slab_land = 5.0, air_collapse = 6.0, ice_burst = 6.0, staff_slam = 6.0, explosion = 7.0, desk_slam = 4.0, slot_land = 7.0, sword_fall = 3.0 }

var arena: Node
var _spared := {}       # projectile ids that hit somebody: their end is not a miss
var _blast := {}        # attacker -> when their super last shook the ruins
var _beams := {}        # id -> { b, done: { thing: true }, t }

func _init(a: Node) -> void:
	arena = a
	var ev: EventBus = Core.events
	ev.on("hit", _on_hit)
	ev.on("block", func(e):
		if e.power >= 0.8: arena.damage(e.pos, 2.2, e.power * 0.4, e.dir))
	ev.on("round:start", func(_e): arena.round_breaks = 0)
	ev.on("groundbounce", func(e): arena.damage(e.pos, 2.6, clampf(e.speed / 55.0, 0.15, 0.55), Vector3.ZERO))
	ev.on("knockdown", func(e):
		if e.speed > 12.0: arena.damage(e.pos, 2.4, clampf(e.speed / 60.0, 0.15, 0.45), Vector3.ZERO))
	ev.on("wallbounce", func(e):
		# the wall is at the end of the lane: what stands beyond it takes the blow
		var side := signf(e.pos.x)
		arena.damage(e.pos + Vector3(side * 1.6, 0.2, -0.6), 3.4, clampf(e.speed / 26.0, 0.35, 0.75), Vector3(side, 0.2, -0.3)))
	ev.on("clash", func(e):
		if e.power >= 0.7 and not e.get("hold", false): arena.damage(e.pos, 3.5, 0.4 * e.get("size", 1.0), Vector3.ZERO))
	ev.on("projectile:hit", func(e):
		if e.victim >= 0: _spared[e.p.id] = true
		else: arena.damage(e.pos, 2.4 + e.p.radius, 0.2 + e.p.power * 0.65, e.p.vel))
	ev.on("projectile:end", func(e):
		if not _spared.has(e.p.id): arena.damage(e.p.pos, 2.6 + e.p.radius, 0.18 + e.p.power * 0.6, e.p.vel)
		_spared.erase(e.p.id))
	ev.on("beam:start", func(e): _beams[e.b.id] = { b = e.b, done = {}, t = 0.0 })
	ev.on("beam:end", func(e):
		var b: Dictionary = e.b
		_beams.erase(b.id)
		if b.length > 1.0:
			var end: Vector3 = b.origin + b.dir * minf(b.length, 30.0)
			arena.damage(end, 4.5 if b.kind == "super" else 10.0, 0.5 if b.kind == "super" else 1.0, b.dir))
	# ultimates announce their own lasting change ("map") and their heavy effects
	ev.on("ult:fx", func(e):
		if e.name == "map": arena.ultimate(Core.fighter_ids[e.f], e.pos + Vector3(0, 1.0, 0))
		elif HEAVY.has(e.name): arena.damage(e.pos + Vector3(0, 0.8, 0), HEAVY[e.name], 0.55, Vector3.ZERO))
	ev.on("stage:break", func(e): arena.begin_break(e.pos, e.dur, e.from, e.to))
	ev.on("stage:enter", func(e): arena.enter_stage(e.stage))
	ev.on("match:reset", func(_e):
		_spared.clear(); _beams.clear(); _blast.clear()
		arena.reset())

func _on_hit(e: Dictionary) -> void:
	if e.kind == "super":
		# supers scar the lane and ruin what stands behind the victim: one blast, however many times they hit
		if e.power >= 0.55 and Core.time.game - _blast.get(e.attacker, -9.0) > 1.2:
			_blast[e.attacker] = Core.time.game
			arena.damage(e.pos + e.dir * 2.5, 4.6, e.power * 0.6, e.dir)
	elif e.power >= 0.55: arena.damage(e.pos + e.dir * 0.8, 2.4, e.power * 0.5, e.dir)

func update(dt: float) -> void:
	for id: int in _beams:
		var s: Dictionary = _beams[id]
		var b: Dictionary = s.b
		s.t -= dt
		if s.t > 0.0 or b.phase != "fire" or b.length < 0.5: continue
		s.t = 0.1
		arena.damage_line(b.origin, b.origin + b.dir * minf(b.length, 40.0), b.radius + 1.8, 0.4 if b.kind == "super" else 1.0, b.dir, s.done)
