extends GameModule
## Stand-in energy effects: only the lights, so the lighting can be judged.
var _l := {}
func afterimage(_f: int, _o := {}) -> void: pass
func ring(_o: Dictionary) -> void: pass
func crack(_o: Dictionary) -> void: pass
func lightning(_a: Vector3, _b: Vector3, _o := {}) -> void: pass
func ready_late() -> void:
	var ev := Core.events
	ev.on("hit", func(e): Core.lights.add({ pos = e.pos, color = Palette.of(e.attacker).hot, intensity = 60.0 * e.power, reach = 7.0, life = 0.25 }))
	ev.on("projectile:spawn", func(e): _l[e.p.id] = Core.lights.add({ pos = e.p.pos, color = Palette.of(e.p.f).main, intensity = 40.0, reach = 8.0, flicker = 0.3, follow = func(): return e.p.pos }))
	ev.on("projectile:end", func(e): if _l.has(e.p.id): _l[e.p.id].remove(); _l.erase(e.p.id))
	ev.on("beam:start", func(e): _l[e.b.id] = Core.lights.add({ pos = e.b.origin, pos2 = e.b.origin, color = Palette.of(e.b.f).main, intensity = 260.0, reach = 16.0, size = 0.4 }))
	ev.on("beam:end", func(e): if _l.has(e.b.id): _l[e.b.id].remove(); _l.erase(e.b.id))
func update(_dt: float, _real_dt: float) -> void:
	for b in Core.mod.game.beams:
		if _l.has(b.id): _l[b.id].pos = b.origin; _l[b.id].pos2 = b.origin + b.dir * b.length
