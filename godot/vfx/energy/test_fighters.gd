extends RefCounted
## Every fighter's projectile, aura, hit, block, whiff and signature, one contact sheet per category.
##   python3 tools/lab.py "only=energy" @vfx/energy/test_fighters.gd
## Environment: ENERGY_SHEETS=proj,aura,hit,sig (default all), ENERGY_IDS=enma,gozan (default all)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const KINDS := { raiken = "orb", enma = "spear", gozan = "boulder", kuroha = "feather", seiran = "tornado", hisame = "ice", wukong = "staff", lingyu = "jade", hitman = "bullet", jackpot = "coin" }
const W := 480
const H := 270

var lab
var game
var _sheet: Image
var _cells := 0
var _cols := 4
var _id := 100

## Stops the stand-in's script and puts both fighters back.
func quiet(a: String, b: String) -> void:
	Core.fighter_ids = [a, b]
	game._script = []; game.projectiles.clear(); game.beams.clear()
	Core.mod.energy.clear()
	for k in 2:
		game._pos[k] = Vector3(-1.6 if k == 0 else 1.6, 0, 0); game._vel[k] = Vector3.ZERO
		var v = Core.mod.fighters.views[k]
		v.position = game._pos[k]; v.facing = 1.0 if k == 0 else -1.0; v.play("idle"); v.set_aura(0.0)

func begin(rows: int, cols := 4) -> void:
	_cols = cols; _cells = 0
	_sheet = Image.create(cols * W, rows * H, false, Image.FORMAT_RGB8)

func cell() -> void:
	var i: Image = await lab.image()
	i.resize(W, H, Image.INTERPOLATE_LANCZOS)
	_sheet.blit_rect(i, Rect2i(0, 0, W, H), Vector2i(_cells % _cols * W, _cells / _cols * H))
	_cells += 1

func save(name: String) -> void:
	_sheet.save_png("res://.snaps/" + name + ".png")
	print("wrote .snaps/%s.png" % name)

func shoot(f: int, kind: String, y := 1.2, speed := 8.0) -> Dictionary:
	var face := 1.0 if f == 0 else -1.0
	var p := { id = _id, f = f, kind = kind, pos = game._pos[f] + Vector3(face * 0.6, y, 0), vel = Vector3(face * speed, 0, 0), radius = 0.22, power = 0.5, alive = true }
	_id += 1
	game.projectiles.append(p)
	lab.fire("projectile:spawn", { p = p })
	return p

func ev_hit(power := 0.65) -> void:
	lab.fire("hit", { attacker = 0, victim = 1, pos = game._pos[1] + Vector3(-0.2, 1.25, 0.15), dir = Vector3(1, 0.12, 0).normalized(), power = power, kind = "heavy", move = "x", launch = false, counter = false, combo = 1, damage = 100.0, limb = "handR" })

func run(l) -> void:
	lab = l
	game = Core.mod.game
	await lab.step(20)
	var want := OS.get_environment("ENERGY_SHEETS")
	if want == "": want = "proj,aura,hit,sig"
	var ids: Array = IDS
	if OS.get_environment("ENERGY_IDS") != "": ids = Array(OS.get_environment("ENERGY_IDS").split(","))
	if "proj" in want: await projectiles(ids)
	if "aura" in want: await auras(ids)
	if "hit" in want: await contacts(ids)
	if "sig" in want: await signatures()

func projectiles(ids: Array) -> void:
	lab.cam([Vector3(0, 1.6, 6.2), Vector3(0, 1.15, 0), 34.0])
	var rows: Array = []
	for id in ids:
		rows.append([id, KINDS[id]])
		if id == "hitman": rows.append([id, "rocket"])
		if id == "gozan": rows.append([id, "wave"])
	var part := 0
	var k := 0
	while k < rows.size():
		var n := mini(6, rows.size() - k)
		begin(n)
		for r in n:
			var id: String = rows[k + r][0]; var kind: String = rows[k + r][1]
			quiet(id, "raiken" if id != "raiken" else "enma")
			await lab.step(3)
			var speed: float = { bullet = 17.0, rocket = 7.0, tornado = 3.2, jade = 5.0, boulder = 6.5 }.get(kind, 8.0)
			var y := 0.55 if kind in ["wave", "tornado"] else 1.2
			var p := shoot(0, kind, y, speed)
			await lab.step(2); await cell()
			await lab.step(6 if kind == "bullet" else 10); await cell()
			await lab.step(2 if kind == "bullet" else 7); await cell()
			for i in 200:
				if not p.alive: break
				await lab.step(1)
			await lab.step(3); await cell()
		save("energy-proj-%d" % part)
		k += n; part += 1

func auras(ids: Array) -> void:
	lab.cam([Vector3(0, 1.45, 4.6), Vector3(0, 1.25, 0), 34.0])
	begin(ids.size() / 2 + ids.size() % 2)
	for i in ids.size():
		if i % 2 != 0: continue
		quiet(ids[i], ids[(i + 1) % ids.size()])
		for f in 2: Core.mod.fighters.views[f].set_aura(1.0)
		await lab.step(45); await cell(); await lab.step(7); await cell()
		for f in 2: lab.fire("charge:start", { f = f })
		await lab.step(40); await cell(); await lab.step(9); await cell()
		for f in 2: lab.fire("charge:stop", { f = f })
	save("energy-aura")

func contacts(ids: Array) -> void:
	lab.cam([Vector3(0.3, 1.5, 4.6), Vector3(0.3, 1.15, 0), 34.0])
	var part := 0
	var k := 0
	while k < ids.size():
		var n := mini(5, ids.size() - k)
		begin(n)
		for r in n:
			var id: String = ids[k + r]
			quiet(id, "raiken" if id != "raiken" else "enma")
			await lab.step(10)
			ev_hit()
			await lab.step(1); await cell()
			await lab.step(4); await cell()
			await lab.step(60)
			lab.fire("block", { attacker = 0, victim = 1, pos = game._pos[1] + Vector3(-0.35, 1.3, 0.1), dir = Vector3.RIGHT, power = 0.6, kind = "heavy" })
			await lab.step(3); await cell()
			await lab.step(60)
			lab.fire("whiff", { f = 0, move = "jab", pos = game._pos[0] + Vector3(0.95, 1.3, 0.1) })
			await lab.step(4); await cell()
		save("energy-hit-%d" % part)
		k += n; part += 1

# ---- signatures -------------------------------------------------------------------------------

func sig(f: int, id: String, phase := "start", pos: Variant = null, more := {}) -> void:
	var e := { f = f, id = id, phase = phase, pos = pos if pos != null else game._pos[f] + Vector3(0, 1.1, 0) }
	e.merge(more)
	lab.fire("signature", e)

## One row: fighter, then four steps of [frames to wait, Callable or null] with a picture after each.
func row(who: String, steps: Array) -> void:
	quiet(who, "raiken" if who != "raiken" else "enma")
	await lab.step(8)
	for s in steps:
		if s[1] != null: s[1].call()
		await lab.step(s[0])
		await cell()
	await lab.step(2)

func signatures() -> void:
	lab.cam([Vector3(0, 1.8, 6.0), Vector3(0, 1.2, 0), 34.0])
	var mid := Vector3(0.2, 0, 0)
	var chest := Vector3(0.3, 1.3, 0)
	begin(6)
	await row("gozan", [[4, func(): sig(0, "wall", "raise", mid)], [30, null], [3, func(): sig(0, "wall", "hit", mid)], [8, func(): sig(0, "wall", "break", mid)]])
	await row("kuroha", [[5, func(): sig(0, "clone", "spawn", Vector3(0.2, 0, 0))], [30, null], [4, func(): sig(0, "clone", "pop", Vector3(0.2, 0, 0))], [12, null]])
	await row("wukong", [[5, func(): sig(0, "clone", "spawn", Vector3(0.2, 0, 0))], [30, null], [5, func(): sig(0, "clone", "pop", Vector3(0.2, 0, 0))], [6, func(): sig(0, "extend")]])
	await row("seiran", [[6, func(): sig(0, "tornado", "spawn", Vector3(0.2, 1.0, 0)); shoot(0, "tornado", 0.55, 1.2)], [20, null], [20, null], [40, null]])
	await row("hisame", [[5, func(): sig(0, "icefield", "start", Vector3(0.6, 0, 0))], [45, null], [8, func(): sig(0, "stance")], [4, func(): sig(0, "stance", "catch")]])
	await row("lingyu", [[10, func(): shoot(0, "jade", 1.4, 1.0)], [30, null], [9, func(): sig(0, "orbs", "return", chest, { p = game.projectiles[0] })], [8, null]])
	save("energy-sig-0")
	begin(7)
	await row("hitman", [[12, func(): sig(0, "laser")], [28, null], [20, func(): sig(0, "laser", "end"); sig(0, "reload")], [45, null]])
	var sym := ["coin", "coin", "coin"]
	await row("jackpot", [[12, func(): sig(0, "reels", "start", null, { result = "coins", symbols = sym })], [14, func(): sig(0, "reels", "stop1", null, { symbol = "coin" })], [16, func(): sig(0, "reels", "stop2", null, { symbol = "desk" }); sig(0, "reels", "stop3", null, { symbol = "skull" })], [10, func(): sig(0, "reels", "result", null, { result = "coins" }); sig(0, "slam", "coins_mark", Vector3(1.6, 0, 0), { radius = 1.5, dur = 0.5 })]])
	await row("jackpot", [[12, func(): sig(0, "slam", "mark", Vector3(1.3, 0, 0), { radius = 1.1, dur = 0.6 })], [20, null], [8, func(): sig(0, "slam", "hit", Vector3(1.3, 0, 0))], [14, null]])
	await row("jackpot", [[18, func(): sig(0, "reels", "start", null, { symbols = ["heart", "heart", "heart"] }); sig(0, "reels", "stop1"); sig(0, "reels", "stop2"); sig(0, "reels", "stop3")], [16, func(): sig(0, "reels", "heal")], [50, null], [18, func(): sig(0, "reels", "dud")]])
	await row("enma", [[4, func(): sig(0, "armor", "absorb")], [20, func(): sig(0, "burn", "start", Vector3(0.4, 0, 0), { radius = 0.9, dur = 2.0 })], [30, null], [6, func(): sig(0, "cancel", "flash")]])
	await row("raiken", [[6, func(): lab.fire("teleport:mark", { f = 0, from = game._pos[0], to = Vector3(0.6, 0, 0), dur = 0.25 })], [2, func(): sig(0, "escape", "burst")], [6, func(): sig(0, "escape", "substitute", null, { from = game._pos[0] + Vector3(1.0, 0, 0), to = game._pos[0] })], [4, func(): sig(0, "tornado", "lift", Vector3(0.6, 1.0, 0))]])
	await row("raiken", [[2, func(): lab.fire("teleport", { f = 0, from = game._pos[0], to = Vector3(0.4, 0, 0) })], [5, null], [2, func(): lab.fire("clash", { pos = Vector3(0, 1.3, 0), power = 0.8 })], [6, null]])
	save("energy-sig-1")
	# beam clash: two beams meeting, held by the game's clash state
	begin(2)
	quiet("wukong", "hisame")
	await lab.step(8)
	var beams: Array = []
	for f in 2:
		var face := 1.0 if f == 0 else -1.0
		var b := { id = 900 + f, f = f, kind = "super", origin = game._pos[f] + Vector3(face * 0.7, 1.2, 0), dir = Vector3(face, 0, 0), length = 0.9, radius = 0.4, power = 1.0, phase = "charge", time = 0.0 }
		beams.append(b); game.beams.append(b); lab.fire("beam:charge", { b = b }); lab.fire("super:start", { f = f, name = "x", title = "x", tier = 1 })
	await lab.step(20); await cell(); await lab.step(25); await cell()
	for b in beams: b.phase = "fire"; lab.fire("beam:start", { b = b })
	game.state.clash = { p = 0.5, flip = false }
	for i in 6:
		for j in 14:
			game.state.clash.p = 0.5 + 0.3 * sin((i * 14 + j) * 0.04)
			var meet: float = (game.state.clash.p - 0.5) * 2.0
			for b in beams: b.length = absf(meet - b.origin.x) - 70.0 / 60.0
			if (i * 14 + j) % 7 == 0: lab.fire("clash", { pos = Vector3(meet, 1.2, 0), power = 1.0, size = 0.8, hold = i + j > 0 })
			await lab.step(1)
		await cell()
	game.state.clash = null
	save("energy-sig-clash")
