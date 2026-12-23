extends RefCounted
## One sheet, four frames per ultimate, cut from the sheets test_ult.gd wrote (hitman's second frame from its ENERGY_FX=shot
## sheet, saved as energy-ult-hitman-shot.png). Rows, top to bottom: raiken enma gozan kuroha seiran hisame wukong lingyu
## hitman jackpot.
##   python3 tools/lab.py "size=640x360" @vfx/energy/test_best.gd

const ROWS := [["raiken", [2, 4, 9, 12]], ["enma", [3, 8, 9, 10]], ["gozan", [3, 8, 9, 12]], ["kuroha", [2, 7, 8, 10]], ["seiran", [1, 3, 8, 11]],
	["hisame", [6, 8, 9, 11]], ["wukong", [2, 7, 9, 12]], ["lingyu", [2, 5, 8, 11]], ["hitman", [2, -1, 8, 9]], ["jackpot", [2, 4, 9, 11]]]
const CELL := Vector2i(640, 360)
const OUT := Vector2i(480, 270)

func run(_lab) -> void:
	var out := Image.create(4 * OUT.x, ROWS.size() * OUT.y, false, Image.FORMAT_RGB8)
	for r in ROWS.size():
		var id: String = ROWS[r][0]
		for k in 4:
			var i: int = ROWS[r][1][k]
			var path := "res://.snaps/energy-ult-%s.png" % id
			if i < 0: path = "res://.snaps/energy-ult-hitman-shot.png"; i = 5
			var s := Image.load_from_file(path)
			s.convert(Image.FORMAT_RGB8)
			var c := s.get_region(Rect2i(i % 4 * CELL.x, i / 4 * CELL.y, CELL.x, CELL.y))
			c.resize(OUT.x, OUT.y, Image.INTERPOLATE_LANCZOS)
			out.blit_rect(c, Rect2i(Vector2i.ZERO, OUT), Vector2i(k * OUT.x, r * OUT.y))
	out.save_png("res://.snaps/energy-ult-best.png")
	print("wrote .snaps/energy-ult-best.png")
