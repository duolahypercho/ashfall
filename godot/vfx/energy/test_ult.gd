extends RefCounted
## One contact sheet per ultimate, from the rules themselves (the real choreography, cameras, clips and events).
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_ult.gd          ENERGY_IDS=raiken,hitman (default all)
##   ENERGY_SHORT=1 the short cut, ENERGY_DUAL=1 a double ultimate (first two ids), ENERGY_BARE=1 hides the fighters (who is it?)

const IDS := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
const CELL := Vector2i(640, 360)

var lab
var game
var sheet: Image
var cells := 0
var cpu_worst := 0.0
var gpu_worst := {}

func cell(cols: int) -> void:
	var i: Image = await lab.image()
	i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
	if cells < cols * 4: sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i(cells % cols * CELL.x, cells / cols * CELL.y))
	cells += 1

## Which ticks of each part get a picture: 16 in all, the strikes first.
func plan(parts: Array) -> Dictionary:
	var out := {}
	var per := maxi(2, 16 / maxi(1, parts.size()))
	var left := 16
	for k in parts.size():
		var p: Dictionary = parts[k]; var n: int = p.t; var want: Array = []
		var hits: Array = p.get("hits", [])
		var share := mini(left, per if k < parts.size() - 1 else left)
		if not hits.is_empty():
			want.append(mini(n - 1, int(hits[-1]) + 3))
			if share > 2: want.append(maxi(1, int(hits[0]) + 1))
		while want.size() < share: want.append(clampi(int(n * (0.35 + 0.55 * want.size() / float(share))), 1, n - 1))
		want.sort()
		var uniq: Array = []
		for x in want:
			while uniq.has(x) and x < n - 1: x += 2
			if not uniq.has(x): uniq.append(x)
		out[p.n] = uniq; left -= uniq.size()
	return out

func stand(a: String, b: String) -> void:
	Core.events.emit("match:reset", {})
	game.select(0, a); game.select(1, b); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = 3.4, meter = 3.0 })
	await lab.step(90)

func bare(on: bool) -> void:
	for v in Core.mod.fighters.views: v.visible = not on

func run(l) -> void:
	lab = l; game = Core.mod.game
	await lab.step(30)
	var ids: Array = IDS
	if OS.get_environment("ENERGY_IDS") != "": ids = Array(OS.get_environment("ENERGY_IDS").split(","))
	if OS.get_environment("ENERGY_DUAL") == "1": await dual(ids); return
	var short := OS.get_environment("ENERGY_SHORT") == "1"
	for id: String in ids:
		await stand(id, "raiken" if id != "raiken" else "enma")
		var sim = game.sim
		if not short: sim.fighters[1].hp = 100.0
		sheet = Image.create(4 * CELL.x, 4 * CELL.y, false, Image.FORMAT_RGB8); cells = 0
		Core.mod.energy.worst_ms = 0.0
		if not sim.start_ultimate(sim.fighters[0]): lab.check(false, id + ": the ultimate did not start"); continue
		var p := plan(sim.cine.parts)
		var done := {}
		var guard := 0
		var want_fx := OS.get_environment("ENERGY_FX")
		var seen := [0]
		var fresh := [false]
		if want_fx != "":
			p = {}
			Core.events.on("ult:fx", func(e): fresh[0] = str(e.name) == want_fx)
		while sim.cine != null and guard < 900:
			guard += 1
			var c = sim.cine
			var name: String = c.part_name()
			if fresh[0] and cells < 16:
				fresh[0] = false; await lab.step(2); await cell(4)
				if sim.cine == null: break
			for t: int in p.get(name, []):
				if c.pt >= t and not done.has(name + str(t)):
					done[name + str(t)] = true
					if OS.get_environment("ENERGY_BARE") == "1": bare(true); await cell(4); bare(false)
					else: await cell(4)
					break
			await lab.step(1)
		sheet.save_png("res://.snaps/energy-ult-%s%s.png" % [id, "-bare" if OS.get_environment("ENERGY_BARE") == "1" else ("-short" if short else "")])
		print("wrote .snaps/energy-ult-%s.png   cells %d   energy cpu worst %.2f ms" % [id, cells, Core.mod.energy.worst_ms])
		await lab.step(60)

func dual(ids: Array) -> void:
	await stand(ids[0], ids[1])
	var sim = game.sim
	sheet = Image.create(4 * CELL.x, 4 * CELL.y, false, Image.FORMAT_RGB8); cells = 0
	sim.start_ultimate(sim.fighters[0])
	await lab.step(4)
	game.input.press(1, "ultimate")
	await lab.step(4)
	var marks := { dualCharge = [30], dualMeet = [10], dualLock = [10, 45, 80, 125], dualBreak = [4, 14, 30, 46], dualFall = [6, 35, 66], dualLand = [20, 36] }
	var done := {}
	var guard := 0
	while sim.cine != null and guard < 900:
		guard += 1
		var c = sim.cine
		if c.dual:
			var name: String = c.part_name()
			if name == "dualLock" and c.pt % 5 == 0: game.input.press(0, "light")
			for t: int in marks.get(name, []):
				if c.pt >= t and not done.has(name + str(t)): done[name + str(t)] = true; await cell(4); break
		await lab.step(1)
	await lab.step(30); await cell(4)
	sheet.save_png("res://.snaps/energy-ult-dual-%s-%s.png" % [ids[0], ids[1]])
	print("wrote .snaps/energy-ult-dual-%s-%s.png  cells %d  stage %d" % [ids[0], ids[1], cells, sim.stage])
