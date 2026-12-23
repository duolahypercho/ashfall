extends GameModule
## Energy VFX: every effect with a designed shape, and all dynamic lights. One raw 'transparent' pass, one 'distortion' pass.
##
##   afterimage(f, opts)                          a frozen silhouette of fighter f in its energy colour
##   ring({ pos, radius, life?, f?, type?: "ground"|"air"|"refract", normal?, thick?, strength? })
##   crack({ pos, radius, life?, f?, hot? })      glowing fissures on the ground
##   lightning(a, b, { f?, width?, life?, branches?, jitter? })
## Without f these use the neutral steel-white set.

const Styles := preload("styles.gd")
const Kit := preload("kit.gd")
const Arcs := preload("arcs.gd")
const Aura := preload("aura.gd")
const Ghosts := preload("ghosts.gd")
const Beams := preload("beams.gd")
const Projectiles := preload("projectiles.gd")
const Props := preload("props.gd")
const Signatures := preload("signatures.gd")
const Reactions := preload("reactions.gd")
const Director := preload("ult/director.gd")

var kit: Kit
var arcs: Arcs
var aura: Aura
var ghosts: Ghosts
var beams: Beams
var projectiles: Projectiles
var props: Props
var ults: Director
var sigs: Signatures
var reactions: Reactions
var stats := { shots = 0, live = 0, ribbons = 0, lights = 0 }

var _noise: RID
var _pal := RID()
var _pal_data := PackedFloat32Array()
var _pal_key := ""
var _p := {}
var _s := {}
var _passes: Array[Dictionary] = []
var _on := true
var _built := false
var _volley_at := -9.0
var worst_ms := 0.0          # longest energy.update or event reaction since a test last reset it
var _glow: Registries.CapGroup
var _aura_light: Array[Registries.Light] = [null, null]
var aura_lit := true           # tests switch the charge light off to measure what it does to the ground

func setup() -> void:
	var g := Core.gpu
	_noise = g.texture("energy.noise", { size = [256, 256], format = "rgba8unorm" })
	var np := g.compute("res://vfx/energy/noise.wgsl")
	g.dispatch(np, [g.bind(np, 1, [_noise])], 32, 32)
	_pal_data.resize(3 * 28)
	_pal = g.buffer("energy.palette", 4 * 28 * 4)          # three palettes, then the clock of overBody()
	kit = Kit.new()
	arcs = Arcs.new(kit)
	aura = Aura.new(kit)
	ghosts = Ghosts.new()
	beams = Beams.new(kit, arcs)
	projectiles = Projectiles.new(kit, arcs)
	props = Props.new()
	sigs = Signatures.new(kit, arcs, aura)
	projectiles.props = props; sigs.props = props
	reactions = Reactions.new(kit, arcs, aura, ghosts, beams, sigs)
	reactions.props = props
	_glow = Core.capsules.group("energy.glow", 10)
	ults = Director.new(kit, arcs, aura, ghosts, props)

	var premul := { blend = "premul", depth = "none" }
	_p.ground = g.render("res://vfx/energy/ground.wgsl", "vs", "fs", premul,
		{ SEG = Kit.Decals.SEGMENTS, RINGS = Kit.Decals.RINGS })
	for n in ["sprites", "ribbons", "beam", "aura", "screen", "ghost", "veil"]:
		_p[n] = g.render("res://vfx/energy/%s.wgsl" % n, "vs", "fs", premul)
	_p.distort = g.render("res://vfx/energy/distort.wgsl", "vs", "fs", { blend = "add", depth = "none" })
	Core.on_resize(_bind)
	_passes.append(Core.add_pass("transparent", "energy", _draw, 10))
	_passes.append(Core.add_pass("distortion", "energy.distort", _draw_distort))

func _bind(_w: int, _h: int) -> void:
	var g := Core.gpu; var lin: RID = Core.tex.lin_depth; var nrm: RID = Core.tex.normal
	_s.shots = g.bind(_p.sprites, 1, [kit.shots.buffer, _noise, lin, _pal, nrm])
	_s.live = g.bind(_p.sprites, 1, [kit.live.buffer, _noise, lin, _pal, nrm])
	_s.ribbons = g.bind(_p.ribbons, 1, [kit.ribbons.buffer, _noise, lin, _pal, nrm])
	_s.ground = g.bind(_p.ground, 1, [kit.decals.buffer, _noise, lin, _pal, nrm])
	_s.beam = g.bind(_p.beam, 1, [beams.buffer, _noise, lin, _pal, nrm])
	_s.screen = g.bind(_p.screen, 1, [beams.back_buffer, _noise, lin, _pal])
	_s.aura = g.bind(_p.aura, 1, [aura.buffer, _noise, lin, _pal, nrm])
	_s.ghost = g.bind(_p.ghost, 1, [ghosts.buffer, _noise, lin, _pal, ghosts.atlas, nrm])
	_s.veil = g.bind(_p.veil, 1, [ults.veil_buf, _noise, lin, _pal, nrm])
	_s.warp = g.bind(_p.distort, 1, [kit.warp.buffer, _noise, nrm])
	_s.warp_live = g.bind(_p.distort, 1, [kit.warp_live.buffer, _noise, nrm])

func _on_event(type: String, fn: Callable) -> void:
	Core.events.on(type, func(e: Dictionary):
		if Core.toggles.energy and not reactions.views.is_empty():
			var t := Time.get_ticks_usec()
			fn.call(e)
			worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t) / 1000.0))

func ready_late() -> void:
	var views: Array = Core.mod.fighters.views if Core.mod.has("fighters") else []
	reactions.views = views; sigs.views = views; projectiles.views = views
	props.setup()
	var r := reactions
	_on_event("hit", func(e):
		if ults.hit(e): return
		r.impact(e.pos, e.dir, e.power, e.attacker, str(e.get("kind", "light")), e.get("counter", false))
		if str(e.get("limb", "")) == "weapon": r.weapon_contact(e))
	_on_event("hit", func(e): aura.hurt[e.victim] = 0.35; aura.powered[e.victim] = 0.0)
	_on_event("knockdown", func(e): aura.hurt[e.f] = 0.6)
	_on_event("block", r.block)
	_on_event("guardbreak", r.guardbreak)
	_on_event("whiff", r.whiff)
	_on_event("clash", r.clash)
	_on_event("move:start", r.move_start)
	_on_event("move:active", r.move_active)
	_on_event("move:end", func(e): arcs.stop(e.f))
	_on_event("projectile:hit", _projectile_hit)
	_on_event("beam:charge", func(e): beams.charge(e.b))
	_on_event("beam:start", func(e): beams.charge(e.b))
	_on_event("beam:hit", func(e): beams.hit_at(e.b, e.victim))
	_on_event("super:start", func(e):
		if int(e.get("tier", 1)) == 2 and (e.has("ult") or e.get("dual", false)): ults.start(e, reactions.views)
		else: r.super_start(e))
	_on_event("super:beat", func(e):
		if ults.busy(): ults.beat(e)
		else: r.super_beat(e))
	_on_event("ult:fx", ults.fx)
	_on_event("super:end", func(e): ults.stop(e); beams.super_end())
	_on_event("world:break", ults.world_break)
	_on_event("world:land", ults.world_land)
	_on_event("charge:start", func(e): r.charge_start(e.f))
	_on_event("charge:stop", func(e): r.charge_stop(e.f))
	_on_event("powerup", r.powerup)
	_on_event("dash", func(e):
		if not ults.busy(): r.dash(e))
	_on_event("airdash", func(e):
		if not ults.busy(): r.dash(e, 1.1))
	_on_event("backdash", func(e):
		if not ults.busy(): r.dash(e, 0.75))
	_on_event("teleport", r.teleport)
	_on_event("jump", func(e): r.landing(e, 0.35))
	_on_event("land", func(e): r.landing(e, minf(1.0, float(e.get("speed", 6.0)) / 14.0)))
	_on_event("knockdown", func(e): r.slam(e, 0.9))
	_on_event("groundbounce", func(e): r.slam(e, 1.3))
	_on_event("slide", func(e): r.speed_lines(e.f, e.pos, (e.dir as Vector3).normalized(), 5))
	_on_event("wallbounce", func(e):
		var a: Vector3 = e.pos + Vector3(0, 1, 0); var d: Vector3 = (e.dir as Vector3).normalized()
		r.impact(a, d, 0.7, 1 - int(e.f), "heavy")
		kit.ring(a, 2.2, 0.3, 1 - int(e.f), 0.11, 0.0, Vector3(d.x, 0, 0.35)))
	sigs.ghost = ghosts.snapshot
	_on_event("signature", sigs.event)
	_on_event("teleport:mark", r.teleport_mark)
	# projectiles are tracked even while the effects are off, so switching back on finds them
	Core.events.on("projectile:spawn", func(e): projectiles.spawn(e.p, Core.toggles.energy))
	Core.events.on("projectile:end", func(e): projectiles.remove(e.p))
	Core.events.on("match:reset", func(_e): clear())
	Core.events.on("round:start", func(_e): clear())

func _projectile_hit(e: Dictionary) -> void:
	var p: Dictionary = e.p; var vel: Vector3 = p.vel; var f: int = p.f
	var a := vel.normalized() if vel.length_squared() > 0.01 else Vector3.RIGHT
	var kind := str(p.kind); var pos: Vector3 = e.pos
	if e.get("blocked", false): reactions.block({ pos = pos, dir = a, power = p.power, attacker = f, victim = 1 - f })
	else: reactions.impact(pos, a, maxf(0.55, p.power), f, "special")
	if kind == "rocket":
		# a warhead goes off: its own blast on top of the contact
		kit.star(pos, 1.1, 0.14, f, 0.4, 17, 0.0, 0.7)
		var s := kit.shots.add(Kit.PETALS, pos, 0.28, f); s.size(0.3, 0.9); s.p0 = 13; s.p2 = 0.2; s.pull = 0.6
		for i in 12:
			var d := kit.screen_dir(i * TAU / 12.0 + Kit.rnd(0.2))
			var k := kit.shots.add(Kit.SMOKE, pos + d * 0.35, 0.55 + randf() * 0.3, f)
			k.delay = 0.05; k.vel = d * 3.0 + Vector3(0, 0.6, 0); k.drag = 4.0; k.size(0.2, 0.55); k.p0 = 1.0; k.alpha = 0.85
			kit.piece(Kit.SHARD, pos, d * (5.0 + randf() * 6.0), 0.06, 0.4, f, 12.0, 1.5)
		kit.heat(pos, 3.2, 0.3, 0.04)
		kit.flash(pos + Vector3(0, 0, 0.8), Palette.of(f).core * Vector3(1.0, 0.7, 0.4), 320.0, 13.0, 0.35)
	# a volley lands many times a second: one thin ring for the first, the body stays open for the rest
	if kind != "bullet" and Kit.Batch.clock - _volley_at > 0.8:
		kit.ring(pos, 0.75, 0.14, f, 0.04, 0.0, Vector3(a.x, 0, 0.6))
		kit.decals.add(0, pos, 2.4, 0.35, f, 0.7, 1.0, 0.2)
	if kind != "bullet": _volley_at = Kit.Batch.clock

func afterimage(f: int, _o := {}) -> void:
	if Core.toggles.energy: ghosts.snapshot(f)

func _pal_of(o: Dictionary) -> int: return int(o.f) if o.has("f") else Kit.NEUTRAL

func ring(o: Dictionary) -> void:
	if not Core.toggles.energy: return
	var pal := _pal_of(o); var radius: float = o.get("radius", 3.0); var life: float = o.get("life", 0.35)
	match o.get("type", "ground"):
		"refract": kit.heat(o.pos, radius, life, o.get("strength", 0.03))
		"air": kit.ring(o.pos, radius, life, pal, o.get("thick", 0.12), 0.0, o.get("normal", Vector3.ZERO))
		_: kit.decals.add(0, o.pos, radius, life, pal, o.get("intensity", 1.0), 1.2, 0.2)

func crack(o: Dictionary) -> void:
	if Core.toggles.energy: kit.decals.add(1, o.pos, o.get("radius", 1.8), o.get("life", 4.0), _pal_of(o), o.get("intensity", 1.0), o.get("hot", 1.2))

func lightning(a: Vector3, b: Vector3, o := {}) -> void:
	if Core.toggles.energy: arcs.bolt(a, b, _pal_of(o), o.get("width", 0.06), o.get("life", 0.1), o.get("branches", 2), o.get("jitter", 0.18))

func clear() -> void:
	kit.clear(); arcs.clear(); aura.clear(); ghosts.clear(); beams.clear(); projectiles.clear(); sigs.clear(); reactions.clear()
	_aura_light = [null, null]
	ults.stop_now()
	_glow.clear()

func _palettes() -> void:
	var key := Core.fighter_ids[0] + Core.fighter_ids[1]
	if key == _pal_key: return
	_pal_key = key
	Styles.write(_pal_data, 0, Core.fighter_ids[0])
	Styles.write(_pal_data, 28, Core.fighter_ids[1])
	Styles.write(_pal_data, 56, "")
	Core.gpu.write(_pal, _pal_data)

func update(dt: float, _real_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_update(dt)
	worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t0) / 1000.0)

func _update(dt: float) -> void:
	# the picture's own clock: the age of an effect is how long it has been seen, hitstop included, pauses not
	var gm: Variant = Core.mod.get("game")
	if not (gm and gm.state.get("paused", false)): Kit.Batch.clock += Core.time.real_dt
	Core.gpu.write(_pal, PackedFloat32Array([Kit.Batch.clock, 0.0, 0.0, 0.0]), 3 * 28 * 4)
	var on: bool = Core.toggles.energy
	if not reactions.views.is_empty(): props.update(dt, reactions.views)
	for p in _passes: p.enabled = on
	if not on:
		if _on: _on = false; clear()
		return
	_on = true
	var views := reactions.views
	if views.is_empty(): return
	_palettes()
	kit.view()
	kit.begin_frame()
	aura.cap[0] = 1.0; aura.cap[1] = 1.0
	for r in beams.rays:
		if r.fire > 0.0: aura.cap[r.b.f] = 0.8
	if ults.busy():
		for i in 2: aura.cap[i] = minf(aura.cap[i], ults.aura_cap(i))
	beams.quiet = ults.busy()
	var game: Variant = Core.mod.get("game")
	# emitters first, then the pools, so what they spawn shows up in this same frame
	reactions.update(dt)
	var gn := projectiles.update(dt, _glow, 0)
	var live_beams: Array = game.beams if game else []
	gn = beams.update(dt, views, live_beams, _glow, gn)
	gn = _aura_lights(gn)
	_glow.count = gn
	if ults.busy(): reactions._echo = [0.0, 0.0]
	sigs.update(dt)
	ults.update(dt, Core.time.real_dt)
	var state: Variant = game.state.get("clash") if game else null
	var lock: Variant = game.sim.clash if ults.name == "dual" and game and game.get("sim") != null else null
	reactions.dual_k = lerpf(0.28, 0.56, clampf(float(lock.a + lock.b) / 28.0, 0.0, 1.0)) if lock != null else 0.0
	reactions.update_clash(dt, state)
	arcs.update_trails(dt, views)
	arcs.update_bolts(dt)
	aura.update(dt, views)
	kit.flush()
	stats.shots = kit.shots.count; stats.live = kit.live.count; stats.ribbons = kit.ribbons.count; stats.lights = kit.lights.size()

## A charged body lights what is around it: an unshadowed light for the ground and fighters, an emitting volume for the probes.
func _aura_lights(gn: int) -> int:
	for f in 2:
		var lv: float = aura.level[f] if aura_lit else 0.0
		if lv < 0.3:
			if _aura_light[f]: _aura_light[f].remove(); _aura_light[f] = null
			continue
		var A := Core.fighter_aura[f]; var pel := Vector3(A.x, A.y, A.z); var col: Vector3 = Palette.of(f).main
		if not _aura_light[f] or _aura_light[f].dead: _aura_light[f] = kit.hold(pel, col, 0.0, 5.0, 0.3); _aura_light[f].kind = 2       # world only: the fighters keep their own colours
		var l := _aura_light[f]
		var gain := Styles.light(Core.fighter_ids[f])
		l.pos = pel + (Vector3(0, -0.25, -0.45) if gain >= 1.0 else Vector3(0, -0.35, -0.8)); l.color = col; var lit := (lv - 0.3) / 0.7
		l.intensity = (40.0 * lit * lit + 6.0 * lit) * gain; l.reach = 3.0 + 2.0 * lv; l.size = 0.4
		if gn < _glow.items.size():
			_glow.put(gn, pel + Vector3(0, -0.55, -0.3), pel + Vector3(0, 0.45, -0.3), 0.13, { owner = 2, emit = 5.0 * lit * lit * gain, color = col }); gn += 1
	return gn

func _draw(l: int, fb: RID) -> void:
	if reactions.views.is_empty(): return
	var g := Core.gpu
	if not _built:
		_built = true
		for n in ["sprites", "ribbons", "ground", "beam", "aura", "screen", "ghost", "veil"]: g.pipeline_for(_p[n], fb)
		g.pipeline_for(_p.distort, Core.fb.distortion)
	if ults.veil_on: g.draw(l, _p.veil, fb, [_s.veil], 3)
	if beams.screen_on: g.draw(l, _p.screen, fb, [_s.screen], 3)
	if kit.decals.count and g.use(l, _p.ground, fb, [_s.ground]):
		g.rd.draw_list_bind_index_array(l, kit.decals.indices)
		g.rd.draw_list_draw(l, true, kit.decals.count)
	if ghosts.live(): g.draw(l, _p.ghost, fb, [_s.ghost], 6, ghosts.SLOTS)
	if aura.count: g.draw(l, _p.aura, fb, [_s.aura], 6, aura.count)
	if beams.count: g.draw(l, _p.beam, fb, [_s.beam], 24 * 6, beams.count)
	if kit.ribbons.count: g.draw(l, _p.ribbons, fb, [_s.ribbons], 6, kit.ribbons.count)
	if kit.live.count: g.draw(l, _p.sprites, fb, [_s.live], 6, kit.live.count)
	if kit.shots.count: g.draw(l, _p.sprites, fb, [_s.shots], 6, kit.shots.count)

func _draw_distort(l: int, fb: RID) -> void:
	var g := Core.gpu
	if kit.warp.count: g.draw(l, _p.distort, fb, [_s.warp], 6, kit.warp.count)
	if kit.warp_live.count: g.draw(l, _p.distort, fb, [_s.warp_live], 6, kit.warp_live.count)
