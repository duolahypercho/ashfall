extends GameModule
## Stand-in game: a looping 22 s script that emits every gameplay event with realistic timing, so effects, dirt, post, HUD and sound
## can be built without the combat rules. Same public fields as the real module (DESIGN.md, "game").

const LOOP := 22.0
## Camera presets for pictures: position, target, fov. null = scripted camera.
const PRESETS := {
	side = [Vector3(0, 1.7, 7.6), Vector3(0, 1.15, 0), 34.0], close = [Vector3(0.4, 1.35, 3.2), Vector3(0.1, 1.2, 0), 34.0], low = [Vector3(-2.6, 0.35, 4.6), Vector3(0.4, 0.8, 0), 40.0], top = [Vector3(0, 9, 8), Vector3.ZERO, 36.0],
	wide = [Vector3(0, 3.2, 17), Vector3(0, 2.2, 0), 36.0], ground = [Vector3(0.6, 0.42, 1.9), Vector3.ZERO, 36.0], face = [Vector3(0.4, 1.55, 1.3), Vector3(-1.4, 1.5, 0), 28.0]
}

var state := {}
var projectiles: Array[Dictionary] = []
var beams: Array[Dictionary] = []
var cam_preset: Variant = null
var hitstop := 0.0
var slow := 0.0
var t := 0.0
var _i := 0; var _id := 1; var _shake := 0.0
var _pos := [Vector3(-3.2, 0, 0), Vector3(3.2, 0, 0)]; var _vel := [Vector3.ZERO, Vector3.ZERO]
var _hit := Callable(); var _b := {}
var _script: Array = []

func _f(k: int) -> Node3D: return Core.mod.fighters.views[k]
func _at(k: int, y := 1.2, dx := 0.0) -> Vector3: return _pos[k] + Vector3(dx * _f(k).facing, y, 0)
func _ev(type: String, p := {}) -> void: Core.events.emit(type, p)
func _player(id: String, title: String) -> Dictionary: return { id = id, name = id.to_upper(), title = title, hp = 1000.0, max_hp = 1000.0, recover = 1000.0, meter = 1.4, max_meter = 3.0, combo = 0, combo_damage = 0.0, wins = 0, state = "idle", move = null }

func set_mode(_m: String) -> void: pass
func start() -> void: pass
func pause(_on: bool) -> void: pass

func _strike(a: int, clip: String, limb: String, power: float, kind: String, launch := false) -> void:
	var b := 1 - a
	_f(a).play(clip); _ev("move:start", { f = a, move = clip, kind = kind })
	_hit = func() -> void:
		_ev("move:active", { f = a, move = clip, limb = limb })
		var dir := Vector3(_f(a).facing, 0.9 if launch else 0.12, 0).normalized(); var p := state.players as Array
		p[a].combo += 1; p[a].combo_damage += power * 160.0; p[b].hp = maxf(60.0, p[b].hp - power * 160.0); p[a].meter = minf(3.0, p[a].meter + 0.12)
		_f(b).play("launch" if launch else "hitHigh"); _f(b).set_flash(Vector3.ONE, 1.0)
		_vel[b] = dir * (2.0 + power * 9.0); hitstop = 0.03 + power * 0.12; _shake = maxf(_shake, power * 0.6)
		_ev("hit", { attacker = a, victim = b, pos = _at(b, 1.25, 0.18), dir = dir, power = power, kind = kind, move = clip, launch = launch, counter = false, combo = p[a].combo, damage = power * 160.0, limb = limb })
		_ev("hitstop", { ms = hitstop * 1000.0 })

func _orb(a: int) -> void:
	var p := { id = _id, f = a, kind = "spear" if a else "orb", pos = _at(a, 1.25, 0.7), vel = Vector3(_f(a).facing * 11.0, 0, 0), radius = 0.22, power = 0.5, alive = true }
	_id += 1; projectiles.append(p); _ev("projectile:spawn", { p = p })

func _beam(a: int, kind: String) -> Dictionary:
	var b := { id = _id, f = a, kind = kind, origin = _at(a, 1.2, 0.75), dir = Vector3(_f(a).facing, 0, 0), length = 0.0, radius = 0.75 if kind == "ultimate" else 0.4, power = 1.0, phase = "charge", time = 0.0 }
	_id += 1; beams.append(b); return b

func setup() -> void:
	state = { phase = "fight", mode = "demo", round = 1, timer = 99, players = [_player("raiken", "STORM FIST"), _player("enma", "CRIMSON ONI")], paused = false, announce = null, clash = null }
	_script = [
		[0.0, func(): _pos = [Vector3(-3.2, 0, 0), Vector3(3.2, 0, 0)]; _vel = [Vector3.ZERO, Vector3.ZERO]; _f(0).play("idle"); _f(1).play("idle"); for p in state.players: p.hp = 1000.0; p.combo = 0; p.combo_damage = 0.0
			],
		[0.02, func(): _ev("round:start", { round = 1 })],
		[0.8, func(): _ev("round:fight", { round = 1 })],
		[1.0, func(): _f(0).play("run"); _ev("dash", { f = 0, pos = _pos[0], dir = Vector3.RIGHT }); _vel[0].x = 15.0],
		[1.12, func(): _ev("footstep", { f = 0, pos = _pos[0], speed = 12.0 })],
		[1.3, func(): _vel[0].x = 0.0; _strike(0, "jab", "handR", 0.18, "light")], [1.38, func(): _hit.call()],
		[1.62, func(): _strike(0, "cross", "handL", 0.22, "light")], [1.7, func(): _hit.call()],
		[1.95, func(): _strike(0, "roundhouse", "footR", 0.38, "medium")], [2.08, func(): _hit.call()],
		[2.5, func(): _strike(0, "uppercut", "handR", 0.62, "heavy", true)], [2.66, func(): _hit.call()],
		[3.2, func(): _ev("jump", { f = 0, pos = _pos[0] }); _vel[0].y = 7.0; _f(0).play("jump")],
		[4.3, func(): state.players[0].combo = 0; state.players[0].combo_damage = 0.0; _f(0).play("idle"); _f(1).play("idle")],
		[4.6, func(): var from: Vector3 = _pos[1]; _pos[1].x = _pos[0].x - 1.3; _f(1).facing = 1.0; _f(0).facing = -1.0; _ev("teleport", { f = 1, from = from, to = _pos[1] })],
		[4.8, func(): _f(1).play("heavy"); _f(0).play("block"); _ev("move:start", { f = 1, move = "heavy", kind = "heavy" })],
		[4.95, func(): _ev("block", { attacker = 1, victim = 0, pos = _at(0, 1.3, 0.3), dir = Vector3.RIGHT, power = 0.6, kind = "heavy" }); _vel[0].x = 6.0; _f(0).play("blockHit"); _shake = 0.25],
		[5.4, func(): _f(1).play("idle"); _f(0).play("idle"); _ev("backdash", { f = 0, pos = _pos[0], dir = Vector3.RIGHT }); _vel[0].x = 13.0],
		[6.0, func(): _vel[0].x = 0.0; _f(0).play("charge"); _f(0).set_aura(1.0); _ev("charge:start", { f = 0 })],
		[7.6, func(): _ev("charge:stop", { f = 0 }); _ev("powerup", { f = 0, pos = _pos[0] }); _f(0).set_aura(0.35); _shake = 0.7],
		[8.2, func(): _f(0).play("fireball"); _ev("move:start", { f = 0, move = "fireball", kind = "special" }); _orb(0)],
		[8.5, func(): _f(1).play("fireball"); _orb(1)],
		[9.4, func(): _f(0).play("idle"); _f(1).play("idle")],
		[9.9, func(): _ev("super:start", { f = 0, name = "raikouha", title = "雷光破", tier = 1 }); _f(0).play("beamCharge"); _f(0).set_aura(1.0); _b = _beam(0, "super"); _ev("beam:charge", { b = _b }); _ev("slowmo", { scale = 0.35, ms = 500.0 }); slow = 0.5],
		[10.9, func(): _f(0).play("beamFire"); _b.phase = "fire"; _b.time = 0.0; _b.origin = _at(0, 1.2, 0.8); _ev("beam:start", { b = _b }); _shake = 1.0],
		[11.05, func(): _f(1).play("hitHeavy"); _ev("beam:hit", { b = _b, pos = _at(1, 1.2, 0.2), victim = 1 }); _ev("hit", { attacker = 0, victim = 1, pos = _at(1, 1.2, 0.2), dir = Vector3(_f(0).facing, 0.2, 0).normalized(), power = 1.0, kind = "super", move = "raikouha", launch = true, counter = false, combo = 6, damage = 320.0, limb = "body" })],
		[12.6, func(): _b.phase = "end"; _b.time = 0.0; _ev("beam:end", { b = _b }); _ev("super:end", { f = 0 }); _f(0).play("idle"); _f(0).set_aura(0.2); _vel[1] = Vector3(_f(0).facing * 9.0, 5, 0); _f(1).play("launch")],
		[12.9, func(): beams.clear()],
		[14.4, func(): _f(1).play("idle"); _f(1).set_aura(1.0); _ev("charge:start", { f = 1 }); _f(1).play("charge")],
		[15.4, func(): _ev("charge:stop", { f = 1 }); _ev("super:start", { f = 1, name = "jigoku", title = "地獄門", tier = 2 }); _ev("super:beat", { f = 1, beat = "charge", pos = _pos[1] })],
		[16.2, func(): _ev("jump", { f = 1, pos = _pos[1] }); _vel[1] = Vector3(_pos[0].x - _pos[1].x, 9.8, 0); _f(1).play("jump"); _ev("super:beat", { f = 1, beat = "launch", pos = _pos[1] })],
		[18.0, func(): _ev("super:beat", { f = 1, beat = "slam", pos = _pos[1] }); _ev("hit", { attacker = 1, victim = 0, pos = _at(0, 0.8), dir = Vector3.DOWN, power = 1.0, kind = "super", move = "jigoku", launch = true, counter = false, combo = 12, damage = 420.0, limb = "body" }); _ev("groundbounce", { f = 0, pos = _pos[0], speed = 22.0 }); _shake = 1.2; hitstop = 0.18; _f(0).play("knockdown")],
		[19.0, func(): _ev("super:end", { f = 1 }); _f(1).set_aura(0.0); _f(1).play("idle"); _ev("round:end", { winner = 1, perfect = false, ko = true })],
		[21.0, func(): _f(0).facing = 1.0; _f(1).facing = -1.0; _f(0).play("idle"); _f(0).set_aura(0.0)]
	]

func update(_dt: float, real_dt: float) -> void:
	Core.time.scale = 0.35 if slow > 0.0 else 1.0
	slow = maxf(0.0, slow - real_dt)
	var dt := real_dt * Core.time.scale
	hitstop = maxf(0.0, hitstop - real_dt)
	for v in Core.mod.fighters.views: v.time_scale = 0.0 if hitstop > 0.0 else 1.0
	if hitstop <= 0.0:
		t += dt
		while _i < _script.size() and t >= _script[_i][0]: _script[_i][1].call(); _i += 1
		if t > LOOP: t = 0.0; _i = 0
		for k in 2:
			var p: Vector3 = _pos[k]; var w: Vector3 = _vel[k]
			if p.y > 0.001 or w.y > 0.0: w.y -= 22.0 * dt
			else: w.x *= exp(-dt * 5.0)
			p += w * dt
			if p.y <= 0.0 and w.y < 0.0:
				var s := -w.y; p.y = 0.0; w.y = 0.0
				_ev("knockdown" if k == 1 and s > 6.0 and t < 13.0 else "land", { f = k, pos = p, speed = s })
			p.x = clampf(p.x, -12.0, 12.0); _pos[k] = p; _vel[k] = w; _f(k).position = p
		for p in projectiles:
			p.pos += p.vel * dt
			var victim: int = 1 - p.f; var other := {}
			for q in projectiles:
				if q != p and q.alive and q.pos.distance_to(p.pos) < 0.5: other = q
			if p.alive and (not other.is_empty() or p.pos.distance_to(_at(victim)) < 0.5 or absf(p.pos.x) > 14.0):
				p.alive = false
				_ev("projectile:hit", { p = p, pos = p.pos, victim = -1 if not other.is_empty() else victim, blocked = false })
				if not other.is_empty(): other.alive = false; _ev("clash", { pos = p.pos, power = 0.8 }); _shake = 0.6; _ev("projectile:end", { p = other })
				_ev("projectile:end", { p = p })
		projectiles = projectiles.filter(func(p): return p.alive)
		for b in beams:
			b.time += dt
			if b.phase == "fire": b.length = minf(16.0, b.length + dt * 70.0)
	state.timer = maxi(0, 99 - int(t))
	_shake *= exp(-real_dt * 6.0)
	var cam := Core.camera
	if cam_preset != null:
		var pr: Array = PRESETS[cam_preset] if cam_preset is String else cam_preset
		cam.look_at_from_position(pr[0], pr[1]); cam.fov = pr[2]
	else:
		var mid: float = (_pos[0].x + _pos[1].x) / 2.0; var gap := absf(_pos[0].x - _pos[1].x); var hi := maxf(_pos[0].y, _pos[1].y); var s := Core.time.real * 31.0
		cam.fov = 34.0
		cam.look_at_from_position(Vector3(mid + sin(s) * _shake * 0.12, 1.55 + hi * 0.35 + sin(s * 1.3) * _shake * 0.12, 4.9 + gap * 0.62 + hi * 0.5), Vector3(mid, 1.1 + hi * 0.45, 0))
