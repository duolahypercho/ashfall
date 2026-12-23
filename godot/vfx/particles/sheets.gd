extends RefCounted
## Contact sheets for judging the particles by eye: python3 tools/lab.py "only=particles [part=fight|kinds|sig]" @vfx/particles/sheets.gd

const MID := { cols = 3, width = 640 }

func run(lab) -> void:
	var part := "fight"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("part="): part = a.substr(5)
	await call("_" + part, lab)

## The stand-in game's script: the contact moments as the player sees them.
func _fight(lab) -> void:
	await lab.until("hit"); await lab.sheet("particles-hit-light", 9, 3, MID)
	# the uppercut, 2.66 s in: skip to it, so an earlier sheet cannot eat it
	await lab.skip(maxf(0.0, 2.45 - Core.mod.game.t))
	await lab.until("hit"); await lab.sheet("particles-hit-heavy", 9, 4, MID)
	await lab.until("land"); await lab.sheet("particles-landing", 9, 6, MID)
	await lab.until("block"); await lab.sheet("particles-block", 9, 3, MID)
	await lab.until("backdash"); await lab.sheet("particles-dash", 9, 5, MID)

func _late(lab) -> void:
	await lab.skip(9.6)
	await lab.until("beam:start", 2); await lab.sheet("particles-beam", 12, 8, MID)
	await lab.until("groundbounce", 2, 60.0); await lab.sheet("particles-slam", 12, 7, MID)

## Aura charge of several fighters, close.
func _charge(lab) -> void:
	_hold(lab)
	lab.cam([Vector3(-1.45, 1.4, 5.0), Vector3(-1.0, 1.0, 0), 34.0])
	await lab.step(20)
	var shots: Array[Image] = []
	for id in ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]:
		Core.fighter_ids[0] = id
		await _clean(lab)
		lab.fire("charge:start", { f = 0 })
		await lab.step(55)
		var i: Image = await lab.image()
		i = i.get_region(Rect2i(int(0.18 * i.get_width()), 0, int(0.64 * i.get_width()), i.get_height()))
		i.resize(400, int(400.0 * i.get_height() / i.get_width()), Image.INTERPOLATE_LANCZOS)
		shots.append(i)
		lab.fire("charge:stop", { f = 0 })
	_save("particles-charge", shots, 5)

## Holds the stand-in game still, so one effect can be looked at.
func _hold(lab) -> void:
	Core.mod.game.t = -1.0e9
	lab.cam([Vector3(0, 1.45, 5.4), Vector3(0, 0.95, 0), 34.0])
	Core.mod.game._pos = [Vector3(-1.45, 0, 0), Vector3(1.45, 0, 0)]

func _clean(lab) -> void:
	lab.fire("match:reset")
	await lab.step(3)

func _kinds(lab) -> void:
	_hold(lab)
	await lab.step(20)
	var at := Vector3(0, 1.3, 0)
	var list := ["feather", "leaf", "petal", "ice", "coin", "chips", "casing", "gunsmoke", "cloud", "frost", "smoke", "dust", "dustRing", "embers", "motes", "explosion", "column", "sparks", "flakes"]
	var shots: Array[Image] = []
	for k in list:
		await _clean(lab)
		var pos := at if not k in ["frost", "dustRing", "column"] else Vector3(0, 0.1, 0)
		Core.mod.particles.emit(k, { pos = pos, color = 0, dir = Vector3(0.3, 1, 0).normalized() })
		for frames in [8, 40]:
			await lab.step(frames - (8 if frames > 8 else 0))
			var i: Image = await lab.image()
			i = i.get_region(Rect2i(int(0.2 * i.get_width()), int(0.1 * i.get_height()), int(0.6 * i.get_width()), int(0.88 * i.get_height())))
			i.resize(400, int(400.0 * i.get_height() / i.get_width()), Image.INTERPOLATE_LANCZOS)
			shots.append(i)
	_save("particles-kinds-a", shots.slice(0, 16), 4)
	_save("particles-kinds-b", shots.slice(16), 4)

func _sig(lab) -> void:
	_hold(lab)
	await lab.step(20)
	var cases := [["gozan", "wall", "raise"], ["kuroha", "clone", "spawn"], ["wukong", "clone", "pop"], ["seiran", "tornado", "spawn"], ["hisame", "icefield", "start"], ["hisame", "stance", "start"], ["wukong", "extend", "start"],
		["lingyu", "orbs", "broken"], ["hitman", "laser", "fire"], ["hitman", "reload", "start"], ["jackpot", "slam", "coins_mark"], ["jackpot", "slam", "hit"]]
	var shots: Array[Image] = []
	for c in cases:
		Core.fighter_ids[0] = c[0]
		await _clean(lab)
		var x := 0.0 if c[1] in ["wall", "tornado", "icefield", "slam", "reels", "clone"] else -1.0
		lab.fire("signature", { f = 0, id = c[1], phase = c[2], x = x, pos = Vector3(x, 0, 0) if c[1] not in ["laser", "extend", "orbs"] else Vector3(x, 1.25, 0) })
		var done := 0
		for frames in [10, 45]:
			await lab.step(frames - done); done = frames
			var i: Image = await lab.image()
			i = i.get_region(Rect2i(int(0.15 * i.get_width()), int(0.08 * i.get_height()), int(0.7 * i.get_width()), int(0.9 * i.get_height())))
			i.resize(400, int(400.0 * i.get_height() / i.get_width()), Image.INTERPOLATE_LANCZOS)
			shots.append(i)
	_save("particles-sig-a", shots.slice(0, 12), 4)
	_save("particles-sig-b", shots.slice(12), 4)

## Every fighter's projectile: trail in flight, then the impact.
func _trail(lab) -> void:
	_hold(lab)
	await lab.step(20)
	var shots: Array[Image] = []
	for id in ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]:
		Core.fighter_ids[0] = id
		await _clean(lab)
		var p := { id = 1, f = 0, kind = "orb", pos = Vector3(-1.2, 1.2, 0), vel = Vector3(8, 0, 0), radius = 0.2, power = 0.5, alive = true }
		lab.fire("projectile:spawn", { p = p })
		for k in 18:
			p.pos += p.vel / 60.0
			await lab.step(1)
		shots.append(await _crop(lab))
		p.alive = false
		lab.fire("projectile:hit", { p = p, pos = p.pos, victim = 1, blocked = false })
		await lab.step(12)
		shots.append(await _crop(lab))
	_save("particles-trails", shots, 4)

func _crop(lab) -> Image:
	var i: Image = await lab.image()
	i = i.get_region(Rect2i(int(0.18 * i.get_width()), int(0.1 * i.get_height()), int(0.64 * i.get_width()), int(0.85 * i.get_height())))
	i.resize(440, int(440.0 * i.get_height() / i.get_width()), Image.INTERPOLATE_LANCZOS)
	return i

func _save(name: String, shots: Array, cols: int) -> void:
	if shots.is_empty(): return
	var w: int = shots[0].get_width(); var h: int = shots[0].get_height()
	var out := Image.create(cols * w, ceili(shots.size() / float(cols)) * h, false, Image.FORMAT_RGB8)
	for k in shots.size(): out.blit_rect(shots[k], Rect2i(0, 0, w, h), Vector2i(k % cols * w, k / cols * h))
	out.save_png("res://.snaps/%s.png" % name)
	print("wrote .snaps/%s.png" % name)
