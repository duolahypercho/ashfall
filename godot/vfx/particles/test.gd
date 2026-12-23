extends RefCounted
## Smoke test: main moments, every emit kind, every signature move for every fighter, match reset, the kill switch.
## python3 tools/lab.py "only=particles" @vfx/particles/test.gd

const FIGHTERS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]

const SIGNATURES := { cancel = ["flash", "dash"], escape = ["burst", "substitute"], sidestep = ["start"], armor = ["absorb"], burn = ["start", "tick", "end"], wall = ["raise", "hit", "break", "crumble"],
	clone = ["spawn", "strike", "pop"], tornado = ["spawn", "lift", "return"], icefield = ["start", "end"], stance = ["start", "catch", "end"], extend = ["start", "end"], orbs = ["hang", "return", "broken"],
	laser = ["aim", "fire", "end"], reload = ["start", "done"], reels = ["start", "stop1", "stop2", "stop3", "result", "heal", "dud"], slam = ["mark", "hit", "grab", "coins_mark"] }

## Number of smoke, spark and solid particles the GPU counted as alive in the last simulated frame: [smoke, sparks, solids].
func _alive(args: RID) -> Array:
	var a := Core.gpu.rd.buffer_get_data(args).to_int32_array()
	return [a[1], a[5], a[9]]

func run(lab) -> Variant:
	var p = Core.mod.particles
	await lab.until("hit", 3)
	await lab.snap("particles-test-jab")
	var n := _alive(p._b.args)
	lab.check(n[1] > 0, "a hit throws sparks")
	await lab.until("powerup", 14)
	await lab.snap("particles-test-powerup")
	lab.check(_alive(p._b.args)[0] > 0, "a power-up raises dust")
	await lab.until("beam:start", 40)
	await lab.snap("particles-test-beam")

	for kind in p.kinds:
		lab.fire("match:reset")
		await lab.step(2)
		p.emit(kind, { pos = Vector3(0, 1, 0), color = 1 })
		await lab.step(3)
		var c := _alive(p._b.args)
		lab.check(c[0] + c[1] + c[2] > 0, "emit %s makes particles" % kind)

	var was: Array = Core.fighter_ids.duplicate()
	for id in FIGHTERS:
		Core.fighter_ids[0] = id
		for f in 2:
			lab.fire("hit", { attacker = f, victim = 1 - f, pos = Vector3(0, 1.2, 0), dir = Vector3.RIGHT, power = 0.8, kind = "heavy", move = "heavy" })
		lab.fire("teleport", { f = 0, from = Vector3(-1, 0, 0), to = Vector3(1, 0, 0) })
		lab.fire("charge:start", { f = 0 })
		await lab.step(4)
		lab.fire("charge:stop", { f = 0 })
		# every signature event of game/roster.gd, with the fields the game sends
		var ball := { id = 9, f = 0, kind = "jade", pos = Vector3(0, 1, 0), vel = Vector3(1, 0, 0), radius = 0.2, power = 0.5, alive = true }
		for sig in SIGNATURES:
			for phase in SIGNATURES[sig]:
				lab.fire("signature", { f = 0, id = sig, phase = phase, pos = Vector3(0, 0, 0), x = 0.0, radius = 1.0, dur = 0.3, height = 2.0, reach = 3.0, from = Vector3(0, 1.3, 0), to = Vector3(3, 1.3, 0), p = ball })
		for kind in ["orb", "spear", "boulder", "feather", "tornado", "ice", "staff", "jade", "bullet", "rocket", "coin"]:
			var shot := { id = 10, f = 0, kind = kind, pos = Vector3(-1, 1.2, 0), vel = Vector3(9, 0, 0), radius = 0.2, power = 0.5, alive = true }
			lab.fire("projectile:spawn", { p = shot })
			for k in 3:
				shot.pos += Vector3(0.3, 0, 0)
				await lab.step(1)
			shot.alive = false
			lab.fire("projectile:hit", { p = shot, pos = shot.pos, victim = 1, blocked = false })
		await lab.step(2)
	Core.fighter_ids.assign(was)

	lab.fire("match:reset")
	await lab.step(3)
	var r := _alive(p._b.args)
	lab.check(r[2] == 0, "match reset removes the solid particles")
	await lab.snap("particles-test-reset")

	Core.toggles.particles = false
	p.emit("explosion", { pos = Vector3(0, 1, 0) })
	await lab.step(5)
	lab.check(p.fx.smoke_list.is_empty() and p._passes.all(func(x): return not x.enabled), "switched off: nothing queued, no pass runs")
	await lab.snap("particles-test-off")
	Core.toggles.particles = true
	await lab.step(5)
	p.emit("explosion", { pos = Vector3(0, 1, 0) })
	await lab.step(3)
	lab.check(_alive(p._b.args)[0] > 0, "switched on again: it works")
	# Exercise the GPU compaction and all sort sizes, especially either side
	# of a power of two. The tests are the only place that reads keys back.
	Core.mod.game.hitstop = 1e9
	lab.cam([Vector3(0, 1.5, 7), Vector3(0, 1, 0), 40.0])
	for count in [0, 1, 2, 3, 17, 255, 256, 257, 1025, 1536, 1800]:
		p.reset()
		var left: int = count
		while left > 0:
			p.fx.smoke({pos = Vector3.UP, count = mini(400, left), radius = 0.65, size = Vector2(0.05, 0.06)})
			left -= 400
		if count == 0: p.fx.smoke({pos = Vector3(100, 1, 0), count = 10})
		await lab.step(2)
		var visible: int = _alive(p._b.args)[0]
		lab.check(visible == mini(count, p.SMOKE_RING), "visible smoke at %d was %d" % [count, visible])
		var keys := Core.gpu.rd.buffer_get_data(p._b.keys)
		var ids := {}
		var prev := -1
		var ordered := true
		for j in visible:
			var key := keys.decode_u32(j * 4)
			if key <= prev or (key & 2047) >= p.SMOKE_RING: ordered = false
			prev = key
			ids[key & 2047] = true
		lab.check(ordered and ids.size() == visible, "depth order or duplicate smoke at %d" % count)
		if count == 0:
			lab.cam([Vector3(100, 1.5, 7), Vector3(100, 1, 0), 40.0])
			await lab.step(2)
			lab.check(_alive(p._b.args)[0] == 10, "offscreen particles failed to reappear")
			lab.cam([Vector3(0, 1.5, 7), Vector3(0, 1, 0), 40.0])
	return { kinds = p.kinds, bake_ms = p.bake_ms }
