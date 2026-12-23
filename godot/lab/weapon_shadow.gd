extends RefCounted
## Weapons cast shadows, also after many character changes: the same picture with and without the weapon casters.
## CHANGES=20 python3 tools/lab.py "size=1100x620" @lab/weapon_shadow.gd
func run(lab: Node):
	var g: Node = Core.mod.game
	var ids := ["raiken", "enma", "gozan", "kuroha", "seiran", "hisame", "wukong", "lingyu", "hitman", "jackpot"]
	for i in int(OS.get_environment("CHANGES")):
		g.select(0, ids[i % 10]); g.select(1, ids[(i + 3) % 10]); g.skip_intro()
		await lab.step(6)
	g.select(0, "wukong"); g.select(1, "enma"); g.skip_intro({ gap = 3.4 })
	g._ai_on = [false, false]
	for k in 2: g._ai_pads[k] = g._ai_pads[k].get_script().new()
	await lab.step(200)
	var v0 = Core.mod.fighters.views[0]; var v1 = Core.mod.fighters.views[1]
	var m: Vector3 = (v0.global_position + v1.global_position) * 0.5
	lab.cam([m + Vector3(-0.8, 4.6, 5.6), m + Vector3(-0.8, 0.1, 1.2), 46.0])
	await lab.step(6)
	for v in [v0, v1]:
		for c in v._weapon_casters: print("CASTER ", v.id, " ", c.mesh.resource_name, " visible=", c.visible, " radius=", c.radius, " aabb=", c.mesh.get_aabb().size, " node=", c.node.name)
	await lab.snap("weapon-shadow-on")
	for v in [v0, v1]:
		for c in v._weapon_casters: Core.casters.remove(c)
	await lab.step(6)
	await lab.snap("weapon-shadow-off")
	print("SKIPPED ", Core.mod.get("vsm").stats.skipped)
