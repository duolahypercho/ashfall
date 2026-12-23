extends RefCounted
## Aura tiers in the complete game: neutral with one bar, meter full, charging, a hit while charging, a super.
##   python3 tools/lab.py "size=1600x900" @vfx/energy/test_aura.gd        ENERGY_OPP=enma|hisame|gozan (default enma)

var lab

func shot(name: String) -> void:
	await lab.snap("energy-a-%s" % name, 0.6)

func run(l) -> void:
	lab = l
	var opp := OS.get_environment("ENERGY_OPP")
	if opp == "": opp = "enma"
	var game = Core.mod.game
	game.select(0, "raiken"); game.select(1, opp)
	game.set_mode("versus")
	await lab.step(5)
	game.skip_intro({ gap = 3.2, meter = 1.2 })
	lab.cam([Vector3(0, 1.5, 5.6), Vector3(0, 1.15, 0), 34.0])
	await lab.step(100)
	await shot(opp + "-1neutral"); print("neutral raw ", Core.fighter_aura[0].w, " ", Core.fighter_aura[1].w)
	for f in game.sim.fighters: f.meter = 3.0
	await lab.step(60)
	await shot(opp + "-2full")
	# charging: hold the button for both
	for f in game.sim.fighters: f.meter = 1.2; f.neutral()
	await lab.step(10)
	for i in 2: game.input.hold(i, "charge")
	await lab.step(45)
	if Core.fighter_aura[0].w < 0.9:
		for i in 2: game.input.release(i, "charge")
		for f in game.sim.fighters: f.meter = 1.2; f.neutral()
		await lab.step(10)
		for i in 2: game.input.hold(i, "charge")
		await lab.step(45)
	await shot(opp + "-3charge")
	print("levels ", Core.mod.energy.aura.level, " raw ", Core.fighter_aura[0].w, " ", Core.fighter_aura[1].w)
	# the same frame without the energy lights: the tint on the ground is the difference
	var on: Image = await lab.image()
	game.pause(true)
	await lab.step(20)
	on = await lab.image()
	var lights: Array = Core.mod.energy._aura_light.filter(func(x): return x != null)
	Core.mod.energy.aura_lit = false
	await lab.step(30)
	var off: Image = await lab.image()
	# signed mean over the ground, so grain and drifting dust cancel; a second dark frame gives the noise floor
	await lab.step(30)
	var off2: Image = await lab.image()
	for side in [["left feet", 0.14, 0.40], ["right feet", 0.60, 0.86]]:
		var d := Vector3.ZERO; var floor_ := Vector3.ZERO; var n := 0
		for y in range(int(on.get_height() * 0.72), int(on.get_height() * 0.88), 3):
			for x in range(int(on.get_width() * side[1]), int(on.get_width() * side[2]), 3):
				var a := on.get_pixel(x, y); var b := off.get_pixel(x, y); var c := off2.get_pixel(x, y)
				d += Vector3(a.r - b.r, a.g - b.g, a.b - b.b); floor_ += Vector3(c.r - b.r, c.g - b.g, c.b - b.b); n += 1
		print("charge light, ground at the ", side[0], ": rgb gain of 255 ", d / n * 255.0, "  noise floor ", floor_ / n * 255.0)
	off.save_png("res://.snaps/energy-a-%s-nolight.png" % opp); on.save_png("res://.snaps/energy-a-%s-light.png" % opp)
	Core.mod.energy.aura_lit = true
	for i in 2: game.input.release(i, "charge")
	game.pause(false)
	await lab.step(10)
	# struck while glowing: gone within 0.2 s
	var v = game.sim.fighters[1]
	lab.fire("hit", { attacker = 0, victim = 1, pos = Vector3(v.x, 1.3, 0.2), dir = Vector3.RIGHT, power = 0.5, kind = "medium", move = "x", launch = false, counter = false, combo = 1, damage = 40.0, limb = "handR" })
	await lab.step(12)
	print("level 0.2 s after a hit ", Core.mod.energy.aura.level[1])
	# one real super
	for f in game.sim.fighters: f.neutral()
	await lab.step(40)
	game.sim.fighters[0].meter = 3.0
	lab.cam(null)
	var seen := []
	Core.events.on("super:start", func(e): seen.append(e.f))
	await lab.step(20)
	game.input.press(0, "super")
	for i in 90:
		if not seen.is_empty(): break
		await lab.step(1)
	print("super started: ", not seen.is_empty())
	if not seen.is_empty():
		await lab.step(14); await shot(opp + "-4super")
		await lab.step(45); await shot(opp + "-5super-fire")
