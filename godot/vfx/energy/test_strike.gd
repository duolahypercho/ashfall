extends RefCounted
## Frames of the strike itself: RAIKEN's sky bolt and KUROHA's violet star (ticks of the hit: +1 +3 +6 +12), and the first
## two frames of a heavy blow for four fighters. ENERGY_TAG names the output (before / after).
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_strike.gd

const CELL := Vector2i(640, 360)
const STRIKES := [["raiken", "ult3", 38], ["kuroha", "ult3", -1]]
const HEAVY := ["raiken", "kuroha", "hisame", "seiran"]

var lab
var game
var sheet: Image

func put(x: int, y: int) -> void:
	var i: Image = await lab.image()
	i.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(i, Rect2i(Vector2i.ZERO, CELL), Vector2i(x * CELL.x, y * CELL.y))

func stand(a: String, gap: float, meter: float) -> void:
	Core.events.emit("match:reset", {})
	game.select(0, a); game.select(1, "enma" if a == "raiken" else "raiken"); game.set_mode("versus")
	await lab.step(3)
	game.skip_intro({ gap = gap, meter = meter })
	await lab.step(70)

func run(l) -> void:
	lab = l; game = Core.mod.game
	await lab.step(30)
	var tag := OS.get_environment("ENERGY_TAG")
	if OS.get_environment("ENERGY_MB") == "0": Core.toggles.motion_blur = false
	if tag == "compare": compare(); return
	if tag == "cost": await cost(); return
	sheet = Image.create(4 * CELL.x, 3 * CELL.y, false, Image.FORMAT_RGB8)
	for r in STRIKES.size():
		await stand(STRIKES[r][0], 3.4, 3.0)
		var sim = game.sim
		sim.fighters[1].hp = 100.0
		var seen := [0]
		var fn := func(e: Dictionary):
			if str(e.get("kind", "")) == "super" and float(e.power) >= 0.99 and seen[0] == 0: seen[0] = 1
		Core.events.on("hit", fn)
		sim.start_ultimate(sim.fighters[0])
		var guard := 0; var after := 0; var k := 0
		while sim.cine != null and guard < 900 and k < 4:
			guard += 1
			await lab.step(1)
			if seen[0] == 1:
				after += 1
				if after in [1, 3, 6, 12]: await put(k, r); k += 1
		seen[0] = 2
		while sim.cine != null and guard < 900: guard += 1; await lab.step(1)
		await lab.step(20)
	# heavy: the first frame of the blow
	for n in HEAVY.size():
		await stand(HEAVY[n], 1.3, 0.0)
		var got := [false]
		var fn := func(e: Dictionary):
			if e.attacker == 0 and not got[0]: got[0] = true
		Core.events.on("hit", fn)
		game.input.press(0, "heavy")
		var guard := 0
		while not got[0] and guard < 90: guard += 1; await lab.step(1)
		await lab.step(1)
		await put(n, 2)
		got[0] = true
		await lab.step(50)
	sheet.save_png("res://.snaps/energy-strike-%s.png" % tag)
	print("wrote .snaps/energy-strike-%s.png" % tag)

## Rows: raiken before, after, kuroha before, after, heavy before, after.
func compare() -> void:
	var out := Image.create(4 * 480, 6 * 270, false, Image.FORMAT_RGB8)
	var sides := ["before", "after"]
	for s in 2:
		var img := Image.load_from_file("res://.snaps/energy-strike-%s.png" % sides[s])
		img.convert(Image.FORMAT_RGB8)
		for r in 3:
			var row := img.get_region(Rect2i(0, r * CELL.y, 4 * CELL.x, CELL.y))
			row.resize(4 * 480, 270, Image.INTERPOLATE_LANCZOS)
			out.blit_rect(row, Rect2i(0, 0, 4 * 480, 270), Vector2i(0, (r * 2 + s) * 270))
	out.save_png("res://.snaps/energy-strike-compare.png")
	print("wrote .snaps/energy-strike-compare.png")

## Energy's share of the passes it draws in, over the 16 ticks after RAIKEN's hit: frame by frame, the lowest of three plays
## with the module on minus the same with it off (particles off both times: they share the pass).
func cost() -> void:
	Core.gpu.timing = true
	Core.toggles.particles = false
	var best := { true: [], false: [] }
	for k in 3:
		for on in [true, false]:
			Core.toggles.energy = on
			await stand("raiken", 3.4, 3.0)
			var sim = game.sim
			sim.fighters[1].hp = 100.0
			sim.start_ultimate(sim.fighters[0])
			var guard := 0; var n := 0
			while sim.cine != null and guard < 900 and n < 16:
				guard += 1
				await lab.step(1)
				if sim.cine != null and sim.cine.part_name() == "ult3" and sim.cine.pt >= 39:
					var v := 0.0
					for key in ["transparent", "distortion", "energy.snap"]: v += Core.timings.get(key, 0.0)
					if best[on].size() <= n: best[on].append(v)
					else: best[on][n] = minf(best[on][n], v)
					n += 1
			while sim.cine != null and guard < 900: guard += 1; await lab.step(1)
	var d: Array = []
	for i in mini(best[true].size(), best[false].size()): d.append(best[true][i] - best[false][i])
	d.sort()
	print("strike GPU, energy share over %d ticks at %s: lowest %.3f ms, median %.3f ms, highest %.3f ms" % [d.size(), str(Core.size), d[0], d[d.size() / 2], d[-1]])
