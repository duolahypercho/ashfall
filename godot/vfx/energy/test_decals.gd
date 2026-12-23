extends RefCounted
## Check the visible decal instances after overlapping hits, expiry and ring wrap.
## python3 tools/lab.py "only=energy,game size=960x540" @vfx/energy/test_decals.gd
const Kit := preload("kit.gd")

func _ids(d: Kit.Decals) -> Array[int]:
	var rows := Core.gpu.rd.buffer_get_data(d.buffer).to_float32_array()
	var ids: Array[int] = []
	for i in d.count: ids.append(roundi(rows[i * Kit.DECAL]))
	return ids

func run(lab: Node) -> void:
	var d := Kit.Decals.new()
	var game: Node = Core.mod.game
	game.set_mode("versus")
	game.skip_intro({ gap = 3.0 })
	await lab.step(20)
	lab.check(d.indices.is_valid(), "no index array for the ground effects")
	d.add(1, Vector3(1, 0, 0), 3.0, 4.0, 0)
	for i in 12: d.add(0, Vector3(i + 2, 0, 0), 1.0, 0.2, 0)
	d.add(2, Vector3(14, 0, 0), 2.0, 1.0, 1, 1.0, 1.2, 0.1, 0.35)
	d.flush()
	lab.check(_ids(d) == range(1, 15), "wrong draw order at spawn")
	await lab.step(18)
	d.flush()
	lab.check(_ids(d) == [1, 14], "rings still drawing, or a delayed field disappeared")
	await lab.step(68)
	d.flush()
	lab.check(_ids(d) == [1], "only the crack should remain")
	d.clear()
	d.flush()
	lab.check(d.count == 0, "clear kept ground effects")

	# More than one turn of the ring in a single frame. Slots must be stamped once.
	var count := Kit.Decals.MAX
	var now := Core.time.game
	for i in count * 2 + 5:
		d.add(0, Vector3(i, 0, 0), 1.0, 0.3, 0)
	d.flush()
	lab.check(_ids(d) == range(count * 2, count * 2 + 5) + range(count + 5, count * 2), "incorrect ring overwrite order")
	var raw := Core.gpu.rd.buffer_get_data(d.buffer).to_float32_array()
	for i in count: lab.check(absf(raw[i * Kit.DECAL + 4] - now) < 0.0001, "repeated timestamp")
	await lab.step(30)
	d.flush()
	lab.check(d.count == 0, "an expired ring survived")
	d.add(3, Vector3(95, 0, 0), 2.0, 1.0, 1)
	d.flush()
	lab.check(_ids(d) == [95], "old data returned with a new effect")
	print("DECALS grid=", (d.SEGMENTS + 1) * (d.RINGS + 1), " indices=", 6 * d.SEGMENTS * d.RINGS,
		" capacity=", count, " overlapping=14 after 18 frames=2 after 86 frames=1")
