extends RefCounted
## python3 tools/lab.py "only=arena" @world/arena/shots.gd
## The six camera presets through the same tone curve as the web stand-in post, so both can be compared side by side.

func web_snap(lab, name: String) -> void:
	await lab.step()
	var d := Core.gpu.rd.texture_get_data(Core.tex.prev_color, 0)
	var i := Image.create_from_data(Core.size.x, Core.size.y, false, Image.FORMAT_RGBAH, d)
	i.convert(Image.FORMAT_RGBF)
	var f := i.get_data().to_float32_array()
	for k in f.size():
		var c := f[k] * Core.exposure
		f[k] = c * (1.0 + c / 6.0) / (1.0 + c * 0.85)
	i = Image.create_from_data(Core.size.x, Core.size.y, false, Image.FORMAT_RGBF, f.to_byte_array())
	i.linear_to_srgb() if false else null
	i.convert(Image.FORMAT_RGBAH); i.linear_to_srgb(); i.convert(Image.FORMAT_RGB8)
	i.save_png(lab.DIR + name + ".png")
	print("wrote .snaps/%s.png" % name)

func run(lab):
	for c in ["side", "low", "ground", "wide", "top", "close"]:
		lab.cam(c); await lab.step(30)
		await web_snap(lab, "arena-" + c)
