extends RefCounted
## The second arena, cold moonlight, two dark fighters: exposure, blacks, the moon, sparks, SDR and forced-HDR values.
## python3 tools/lab.py "size=1600x900 off=ui who=hitman vs=kuroha" @render/post/hollow_test.gd

var lab: Node

func _decode(rid: RID) -> Image:
	var d := Core.gpu.rd.texture_get_data(rid, 0)
	var s := Core.out_size if rid == Core.tex.out else Core.size
	return Image.create_from_data(s.x, s.y, false, Image.FORMAT_RGBAH, d)

## share of pixels above paper white / near black, brightest value, inside r (fractions of the picture)
func stats(r: Rect2) -> Dictionary:
	await lab.step()
	var i := _decode(Core.tex.out)
	var size := Vector2(i.get_size()); var a := Vector2i(r.position * size); var b := Vector2i(r.end * size)
	var n := 0; var white := 0; var over := 0; var black := 0; var top := 0.0
	for y in range(a.y, b.y, 2):
		for x in range(a.x, b.x, 2):
			var c := i.get_pixel(x, y); var m := maxf(c.r, maxf(c.g, c.b))
			n += 1; top = maxf(top, m)
			if m > 1.001: over += 1
			elif m > 0.985: white += 1
			if m < 0.0015: black += 1            # under 5/255
	return { max = snappedf(top, 0.001), over_paper_pct = snappedf(100.0 * over / n, 0.001), at_white_pct = snappedf(100.0 * white / n, 0.001), under_5_of_255_pct = snappedf(100.0 * black / n, 0.01) }

## the moon's face: median and 99th percentile of the brightest channel, on a disc in the picture
func disc(centre: Vector2, radius: float) -> Dictionary:
	var i := _decode(Core.tex.out); var w := float(i.get_width()); var v: Array[float] = []
	for y in range(int(centre.y * i.get_height() - radius * w), int(centre.y * i.get_height() + radius * w), 3):
		for x in range(int((centre.x - radius) * w), int((centre.x + radius) * w), 3):
			if x >= 0 and y >= 0 and Vector2(x - centre.x * w, y - centre.y * i.get_height()).length() < radius * w:
				var c := i.get_pixel(x, y); v.append(maxf(c.r, maxf(c.g, c.b)))
	v.sort()
	return { median = snappedf(v[v.size() / 2], 0.001), p90 = snappedf(v[v.size() * 9 / 10], 0.001), p99 = snappedf(v[v.size() * 99 / 100], 0.001) }

## brightest scene-linear value (before bloom and the tone curve)
func scene_max(r: Rect2) -> float:
	var i := _decode(Core.tex.prev_color)
	var size := Vector2(i.get_size()); var a := Vector2i(r.position * size); var b := Vector2i(r.end * size); var top := 0.0
	for y in range(a.y, b.y):
		for x in range(a.x, b.x):
			var c := i.get_pixel(x, y); top = maxf(top, maxf(c.r, maxf(c.g, c.b)))
	return snappedf(top, 0.01)

func run(l: Node) -> Variant:
	lab = l
	var g: Node = Core.mod.game; g.select(0, str(lab._opts.get("who", "hitman"))); g.select(1, str(lab._opts.get("vs", "kuroha")))
	g.skip_intro(); g._ai_on = [false, false]
	for i in 2: g._ai_pads[i] = g._ai_pads[i].get_script().new()
	await lab.step(60); Core.events.emit("stage:enter", { stage = 1 }); await lab.step(150)
	var full := Rect2(0, 0, 1, 1); var moon := Rect2(0.06, 0.0, 0.3, 0.46)
	var post: Node = Core.mod.post
	var r := {}
	r.sdr_full = await stats(full); r.sdr_moon = await stats(moon)
	r.scene_linear_max = { moon = scene_max(moon), ground = scene_max(Rect2(0, 0.55, 1, 0.45)) }
	r.sdr_moon_face = disc(Vector2(0.206, 0.21), 0.12)
	await lab.snap("post-hollow-sdr")
	post.force_peak = 4.0; post.set_hdr(true); await lab.step(20)
	r.hdr4_full = await stats(full); r.hdr4_moon = await stats(moon)
	r.hdr4_moon_face = disc(Vector2(0.206, 0.21), 0.12)
	r.hdr4_before_sparks = await stats(Rect2(0.3, 0.2, 0.4, 0.5))
	# sparks of a heavy strike between the two
	var mid: Vector3 = (Core.mod.fighters.views[0].get_point("chest") + Core.mod.fighters.views[1].get_point("chest")) / 2.0
	Core.lights.add({ pos = mid, color = Color(1, 0.7, 0.4), intensity = 30.0, reach = 5.0, life = 0.4 })
	Core.mod.particles.emit("sparks", { pos = mid, dir = Vector3(0.3, 1, 0), count = 80, power = 1.0 })
	await lab.step(6)
	r.hdr4_sparks = await stats(Rect2(0.3, 0.2, 0.4, 0.5))
	await lab.snap("post-hollow-sparks")
	post.set_hdr(false); post.force_peak = 0.0; post.set_hdr(true); await lab.step(40)
	# from near, where the glare of a bright spot could cross a dark fighter
	var p: Vector3 = Core.mod.fighters.views[0].get_point("chest")
	lab.cam([p + Vector3(1.6, 0.05, 1.9), p + Vector3(0.25, 0.1, 0), 40.0]); await lab.step(40)
	r.near_scene_linear_max = { behind_fighter = scene_max(Rect2(0.42, 0.55, 0.16, 0.25)), all_ground = scene_max(Rect2(0, 0.6, 1, 0.4)) }
	await lab.snap("post-hollow-near")
	p = Core.mod.fighters.views[1].get_point("chest"); lab.cam([p + Vector3(-1.6, 0.05, 1.9), p + Vector3(-0.25, 0.1, 0), 40.0]); await lab.step(40)
	await lab.snap("post-hollow-near2")
	return r
