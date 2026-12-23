extends RefCounted
## TAA and motion blur on fast things: a naginata swing with soil thrown under it. The same scripted moment twice.
## post-motion-soil.png: left without the soil's motion vectors, right with them (TAA and motion blur on both).
## post-motion-taa.png: left TAA and motion blur off, right on. post-motion-seq.png: eight frames with everything on.
## python3 tools/lab.py "size=1600x900 off=ui" @render/post/motion_test.gd

var lab: Node

func take(vectors: bool, filters: bool, seq: bool) -> Array[Image]:
	var g: Node = Core.mod.game
	Core.events.emit("match:reset", {})
	g.select(0, "hisame"); g.select(1, "hitman"); g.set_mode("versus")
	await lab.step(3)
	g.skip_intro({ gap = 2.0, meter = 0.0 })
	g._ai_on = [false, false]
	Core.mod.dirt.motion_vectors = vectors
	Core.toggles.taa = filters; Core.toggles.motion_blur = filters
	await lab.step(80)
	var a: Variant = g.sim.fighters[0]
	var x: float = a.x + a.facing * 1.2
	lab.cam([Vector3(x, 1.25, 3.6), Vector3(x, 0.95, 0), 34.0])
	await lab.step(30)
	a.start_move("heavy")
	await lab.step(7)
	Core.mod.dirt.impulse({ type = "blast", pos = Vector3(x, Core.ground(x, 0.3), 0.3), radius = 0.9, strength = 1.2, up = 3.0 })
	await lab.step(8)
	var out: Array[Image] = []
	for k in (8 if seq else 1):
		out.append(await lab.image())
		if seq: await lab.step(1)
	return out

func pair(name: String, a: Image, b: Image, r: Rect2) -> void:
	var rect := Rect2i(r.position * Vector2(a.get_size()), r.size * Vector2(a.get_size()))
	var l := a.get_region(rect); var right := b.get_region(rect)
	l.resize(l.get_width() * 2, l.get_height() * 2, Image.INTERPOLATE_NEAREST); right.resize(l.get_width(), l.get_height(), Image.INTERPOLATE_NEAREST)
	var out := Image.create(l.get_width() * 2 + 6, l.get_height(), false, Image.FORMAT_RGB8); out.fill(Color.WHITE)
	out.blit_rect(l, Rect2i(Vector2i.ZERO, l.get_size()), Vector2i.ZERO); out.blit_rect(right, Rect2i(Vector2i.ZERO, l.get_size()), Vector2i(l.get_width() + 6, 0))
	out.save_png("res://.snaps/%s.png" % name)
	print("wrote .snaps/%s.png" % name)

func run(l: Node) -> void:
	lab = l
	await lab.step(30)
	var on := await take(true, true, false)
	var no_vectors := await take(false, true, false)
	var raw := await take(true, false, false)
	on[0].save_png("res://.snaps/post-motion-full.png")
	pair("post-motion-soil", no_vectors[0], on[0], Rect2(0.25, 0.3, 0.4, 0.6))
	pair("post-motion-taa", raw[0], on[0], Rect2(0.25, 0.1, 0.4, 0.6))
	var seq := await take(true, true, true)
	var w := 560; var h := 420; var sheet := Image.create(w * 4, h * 2, false, Image.FORMAT_RGB8)
	for k in seq.size():
		var i := seq[k].get_region(Rect2i(440, 220, 720, 540)); i.resize(w, h, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(i, Rect2i(0, 0, w, h), Vector2i(k % 4 * w, k / 4 * h))
	sheet.save_png("res://.snaps/post-motion-seq.png")
	Core.mod.dirt.motion_vectors = true; Core.toggles.taa = true; Core.toggles.motion_blur = true
