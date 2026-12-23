extends RefCounted
## The cross-section of a beam trench and of a slam crater under a fighter: height against the rest shape, camera side positive z.
##   python3 tools/lab.py "only=dirt size=640x360" @world/dirt/profile.gd

func _cut(x: float) -> String:
	var h := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGBAH, Core.gpu.rd.texture_get_data(Core.tex.height, 0))
	var out := ""
	for z: float in [-2.0, -1.4, -0.9, -0.5, -0.2, 0.0, 0.2, 0.5, 0.8, 1.1, 1.5, 2.0, 2.6]:
		out += " %.1f:%+.2f" % [z, h.get_pixel(int((x + 24.0) / 48.0 * 1024.0), int((z + 24.0) / 48.0 * 1024.0)).r - Terrain.base_height(x, z)]
	return out

func run(lab) -> String:
	Core.mod.game.t = -1e9
	await lab.step(3)
	var out := ""
	for i in 60:
		Core.mod.dirt.impulse({ type = "trench", pos = Vector3(-6, 0, 0), pos2 = Vector3(6, 0, 0), radius = 0.62, depth = 0.45, duration = 1.0 / 60.0 })
		await lab.step(1)
	await lab.step(90)
	out += "trench x=2.3 " + _cut(2.3)
	Core.mod.dirt.reset()
	await lab.step(5)
	Core.mod.dirt.impulse({ type = "crater", pos = Vector3(0, 0, 0), radius = 2.2, depth = 0.35, strength = 1.0 })
	await lab.step(120)
	out += "\ncrater x=0   " + _cut(0.0)
	return out
