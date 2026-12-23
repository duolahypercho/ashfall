extends RefCounted
## Pictures of the camera with the stand-in fighters: normal play, a super, an ultimate.
##   python3 tools/lab.py "only=game size=1280x720" @game/shots.gd

func run(lab):
	var g = Core.mod.game
	g.set_mode("versus")
	g.skip_intro({ gap = 4.2 })
	await lab.step(40)
	await lab.snap("game-neutral")
	g.input.press(0, "up")
	await lab.step(22)
	await lab.snap("game-jump")
	g.skip_intro({ gap = 4.2, meter = 1.5 })
	await lab.step(30)
	g.input.press(0, "super")
	await lab.step(20)
	await lab.snap("game-super-charge")
	await lab.until("beam:start", 24)
	await lab.snap("game-super-fire")
	await lab.step(60)
	await lab.snap("game-super-wide")
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	g.input.press(0, "ultimate")
	await lab.step(14)
	await lab.sheet("game-ultimate", 12, 24, { cols = 3, width = 426 })
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	g.sim.fighters[1].hp = 100.0
	await lab.step(30)
	g.input.press(0, "ultimate")
	await lab.step(20)
	await lab.sheet("game-ultimate-ko", 16, 27, { cols = 4, width = 320 })
	# the double ultimate
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	g.input.press(0, "ultimate")
	await lab.step(12)
	g.input.press(1, "ultimate")
	await lab.step(20)
	await lab.sheet("game-dual", 16, 26, { cols = 4, width = 320 })
