extends RefCounted
## Every real prop in the complete game, as pictures over time, from hand-fired events with the fighters standing still.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_props.gd        ENERGY_PROPS=shots,wall,reels,desk (default all)

var lab
var game
var _sheet: Image
var _cells := 0
var _id := 500

func begin(rows: int) -> void:
	_sheet = Image.create(4 * 640, rows * 360, false, Image.FORMAT_RGB8); _cells = 0

func cell() -> void:
	var i: Image = await lab.image()
	i.resize(640, 360, Image.INTERPOLATE_LANCZOS)
	_sheet.blit_rect(i, Rect2i(0, 0, 640, 360), Vector2i(_cells % 4 * 640, _cells / 4 * 360))
	_cells += 1

func save(name: String) -> void:
	_sheet.save_png("res://.snaps/" + name + ".png")
	print("wrote .snaps/%s.png" % name)

func stand(a: String, b: String) -> void:
	game.select(0, a); game.select(1, b)
	game.set_mode("training")
	await lab.step(3)
	game.skip_intro({ gap = 4.4, meter = 0.0 })
	Core.mod.energy.clear(); Core.mod.energy.props.clear()
	await lab.step(50)

func shoot(kind: String, speed: float, y := 1.25, g := 0.0, up := 0.0) -> Dictionary:
	var a = game.sim.fighters[0]
	var p := { id = _id, f = 0, kind = kind, pos = Vector3(a.x + 0.7, y, 0), vel = Vector3(speed, up, 0), radius = 0.24, power = 0.5, alive = true }
	_id += 1; lab.fire("projectile:spawn", { p = p })
	return p

## Moves the hand-made projectile the way the rules would, then takes a picture after each of the given frame counts.
func fly(p: Dictionary, steps: Array, g := 0.0, stop_x := 99.0) -> void:
	for n in steps:
		for i in n:
			if p.alive:
				p.vel.y -= g / 60.0; p.pos += p.vel / 60.0
				if p.pos.x > stop_x:
					p.alive = false
					lab.fire("projectile:hit", { p = p, pos = p.pos, victim = 1, blocked = false }); lab.fire("projectile:end", { p = p })
			await lab.step(1)
		await cell()

func sig(id: String, phase: String, pos: Vector3, more := {}) -> void:
	var e := { f = 0, id = id, phase = phase, pos = pos }
	e.merge(more)
	lab.fire("signature", e)

func run(l) -> void:
	lab = l; game = Core.mod.game
	var want := OS.get_environment("ENERGY_PROPS")
	if want == "": want = "shots,wall,reels,desk"
	await lab.step(30)
	print("real props: ", Core.mod.energy.props._all.keys())
	lab.cam([Vector3(0, 1.5, 6.0), Vector3(0, 1.1, 0), 34.0])
	if "shots" in want:
		begin(5)
		for row in [["enma", "spear", 7.0, 2.0, 7.5, 1.5], ["gozan", "boulder", 6.5, 2.6, 9.0, 1.4], ["kuroha", "feather", 8.0, 0.0, 0.0, 1.3], ["lingyu", "jade", 4.0, 0.0, 0.0, 1.25], ["jackpot", "coin", 6.5, 1.4, 5.0, 1.0]]:
			await stand(row[0], "raiken")
			var p := shoot(row[1], row[2], row[5], row[4], row[3])
			await fly(p, [6, 10, 11, 14], row[4], 1.7)
		save("energy-prop-shots")
	if "wall" in want:
		begin(3)
		await stand("gozan", "raiken")
		sig("wall", "raise", Vector3(-0.3, 0, 0), { x = -0.3, height = 2.0 })
		for n in [3, 6, 14, 50]: await lab.step(n); await cell()
		sig("wall", "hit", Vector3(-0.3, 1.0, 0), { hp = 1 })
		for n in [2, 8]: await lab.step(n); await cell()
		sig("wall", "break", Vector3(-0.3, 1.0, 0))
		for n in [4, 10, 18, 30]: await lab.step(n); await cell()
		sig("wall", "raise", Vector3(0.6, 0, 0), { x = 0.6 }); await lab.step(40)
		lab.cam([Vector3(-2.5, 1.6, 4.5), Vector3(0.4, 1.0, 0), 34.0]); await lab.step(3); await cell()
		lab.cam([Vector3(0, 1.5, 6.0), Vector3(0, 1.1, 0), 34.0]); await lab.step(3); await cell()
		save("energy-prop-wall")
	if "reels" in want:
		begin(2)
		await stand("jackpot", "raiken")
		var a = game.sim.fighters[0]
		var at := Vector3(a.x, 2.0, 0)
		sig("reels", "start", at, { result = "coins", symbols = ["coin", "coin", "coin"] })
		await lab.step(6); await cell(); await lab.step(10); await cell()
		sig("reels", "stop1", at, { symbol = "coin" }); await lab.step(15); await cell()
		sig("reels", "stop2", at, { symbol = "desk" }); await lab.step(15); await cell()
		sig("reels", "stop3", at, { symbol = "skull" }); await lab.step(20); await cell()
		sig("reels", "result", at, { result = "slam", dur = 0.6 }); await lab.step(8); await cell()
		lab.cam([Vector3(a.x - 0.4, 1.3, 3.2), Vector3(a.x - 0.5, 0.95, 0), 34.0]); await lab.step(3); await cell()
		await lab.step(60); await cell()
		lab.cam([Vector3(0, 1.5, 6.0), Vector3(0, 1.1, 0), 34.0])
		save("energy-prop-reels")
	if "desk" in want:
		begin(2)
		await stand("jackpot", "raiken")
		var x := 1.6
		sig("slam", "mark", Vector3(x, 0, 0), { x = x, radius = 1.1, dur = 0.6 })
		for n in [12, 14, 6, 4]: await lab.step(n); await cell()
		sig("slam", "hit", Vector3(x, 0, 0))
		for n in [2, 6, 18, 30]: await lab.step(n); await cell()
		save("energy-prop-desk")
