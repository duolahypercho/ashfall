extends RefCounted
## Emits every ultimate's events at their ticks, from the data the rules play (game/ultdata.gd), and pictures what stays.
##   python3 tools/lab.py "only=dirt,arena,vsm,gi size=1600x900" @world/dirt/ult_shots.gd        sheet: .snaps/dirt-ults.png

const Shots := preload("shots.gd")
const U := preload("res://game/ultdata.gd")
const NAMES := { raiken = "tenrai", enma = "jigoku", gozan = "daisango", kuroha = "yamiyo", seiran = "tenpu", hisame = "zettai", wukong = "seiten", lingyu = "houou", hitman = "shuen", jackpot = "allin" }
var long := true                        # false: the SHORT cut of a round that goes on

func run(lab) -> String:
	var shots := Shots.new()
	shots._bind_marks(Core.world)
	Core.mod.game.t = -1e9
	await lab.step(3)
	var sheet: Image
	var out := ""
	var k := 0
	for id: String in NAMES:
		Core.mod.dirt.reset()
		Core.fighter_ids[0] = id; Core.fighter_ids[1] = "raiken" if id != "raiken" else "enma"
		Core.mod.game._pos = [Vector3(-1.4, 0, 0), Vector3(1.0, 0, 0)]
		lab.cam([Vector3(0.4, 4.6, 7.4), Vector3(0.4, 0.0, -0.8), 44.0])
		await lab.step(5)
		var parts: Array = U.parts_of(id, long)
		var last := {}
		for p: Dictionary in parts:
			if p.has("hits"): last = p
		var i := 0
		for p: Dictionary in parts:
			var e := { f = 0, ult = NAMES[id], i = i, long = long, pos = Vector3(1.0, 0, 0), from = Vector3(-1.4, 1.2, 0), to = Vector3(1.0, 1.0, 0), dur = 0.0 }
			lab.fire("super:beat", { f = 0, ult = NAMES[id], beat = p.n, i = i, pos = Vector3(-1.4, 1.2, 0) })
			for t in range(1, int(p.t) + 1):
				for f: Array in p.get("fx", []):
					if int(f[0]) == t: lab.fire("ult:fx", e.merged({ name = f[1] }))
				if p == last and t == int(p.hits[-1]): lab.fire("ult:fx", e.merged({ name = "map" }))
				await lab.step(1)
			i += 1
		# the fighters step aside, the dust settles
		Core.mod.game._pos = [Vector3(-9, 0, 0), Vector3(9, 0, 0)]
		await lab.step(240)
		var img: Image = await lab.image()
		img.resize(800, 450, Image.INTERPOLATE_LANCZOS)
		if sheet == null: sheet = Image.create(1600, 2250, false, Image.FORMAT_RGB8)
		sheet.blit_rect(img, Rect2i(0, 0, 800, 450), Vector2i(k % 2 * 800, k / 2 * 450))
		var low := 0.0
		for x in range(-24, 25): low = minf(low, Core.mod.dirt.ground_height(x * 0.5, 0.0) - Terrain.base_height(x * 0.5, 0.0))
		out += "%s: deepest at the fighters' feet %.3f m, %s\n" % [id, low, str(Core.mod.dirt.sim.pieces.count())]
		k += 1
	sheet.save_png("res://.snaps/dirt-ults%s.png" % ("" if long else "-short"))
	return out
