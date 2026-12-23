extends RefCounted
## Puts the strike frames of strike_shots.gd side by side, before | after, one fighter per row.
## python3 tools/lab.py "only=game" @vfx/particles/join_sheet.gd

const CELL := Vector2i(480, 270)

func run(_lab) -> void:
	var out := Image.create(2 * CELL.x, 10 * CELL.y, false, Image.FORMAT_RGB8)
	var tags := ["before", "after"]
	for c in 2:
		for half in 2:
			var i := Image.load_from_file("res://.snaps/particles-strike-ult-%s-%s.png" % [tags[c], ["a", "b"][half]])
			i.convert(Image.FORMAT_RGB8)
			for r in 5:
				out.blit_rect(i, Rect2i(0, r * CELL.y, CELL.x, CELL.y), Vector2i(c * CELL.x, (half * 5 + r) * CELL.y))
	out.fill_rect(Rect2i(CELL.x - 2, 0, 4, 10 * CELL.y), Color.WHITE)
	out.save_png("res://.snaps/particles-strikes-before-after.png")
	print("wrote .snaps/particles-strikes-before-after.png")
