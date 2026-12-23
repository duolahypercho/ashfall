extends RefCounted
## "Whose ultimate is it?": one still of each with the fighters hidden, cut from the ENERGY_BARE=1 sheets of test_ult.gd.
## Order, left to right, top to bottom: raiken enma / gozan kuroha / seiran hisame / wukong lingyu / hitman jackpot

const PICK := [["raiken", 9], ["enma", 13], ["gozan", 3], ["kuroha", 10], ["seiran", 5], ["hisame", 11], ["wukong", 9], ["lingyu", 2], ["hitman", 9], ["jackpot", 9]]

func run(_lab) -> void:
	var out := Image.create(1280, 1800, false, Image.FORMAT_RGB8)
	for n in PICK.size():
		var s := Image.load_from_file("res://.snaps/energy-ult-%s-bare.png" % PICK[n][0])
		var i: int = PICK[n][1]
		s.convert(Image.FORMAT_RGB8)
		out.blit_rect(s, Rect2i(i % 4 * 640, i / 4 * 360, 640, 360), Vector2i(n % 2 * 640, n / 2 * 360))
	out.save_png("res://.snaps/energy-ult-who.png")
	print("wrote .snaps/energy-ult-who.png")
