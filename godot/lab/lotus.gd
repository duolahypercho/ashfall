extends RefCounted
## python3 tools/lab.py "size=1280x720 only=arena,dirt,vsm,gi,post" @lab/lotus.gd      LINGYU jade marks and gold marks on the ground
func run(lab: Node):
	var d = Core.mod.dirt; var a = Core.mod.arena
	lab.cam([Vector3(0, 3.2, 5.0), Vector3(0, 0, 0), 45.0])
	await lab.step(20)
	var put = func(o): d.mark(o) if d.has_method("mark") else d.fx.mark(o)
	var said := {}
	for k in ["jade", "gold", "jade"]:
		put.call({ kind = k, pos = Vector3(0, 0, 0.2), radius = 2.4, shape = "lotus" })
		for i in 40:
			await lab.step(1)
			var now := "%s %s %s" % [k, d.gold, a._dust_gold]
			if not said.has(now): said[now] = i; print(now, " at ", i)
		print(a._pom_mats.map(func(p): return [p[0].shader.resource_path.get_file(), p[0].get_shader_parameter("mark_dust"), p[1].get_shader_parameter("mark_dust")]))
		await lab.snap("lotus-%s%d" % [k, said.size()])
