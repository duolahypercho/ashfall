extends RefCounted
## python3 tools/lab.py "only=arena" @world/arena/fight.gd        (add vsm,gi,post to only= for the finished look)
## The map taking part: the ruins before and after a round of blows, the change of stage with the timing of
## DESIGN_MOVES.md section 5, the Hollow from the fight and ultimate cameras, broken there too, and the reset.

const CAMS := {
	side = "side", wide = "wide", low = "low",
	ruinsL = [Vector3(-7.5, 2.4, 4.5), Vector3(-9.5, 0.8, -4), 40.0],
	ruinsR = [Vector3(8, 2.4, 4.5), Vector3(10, 0.8, -4), 40.0],
	ult = [Vector3(-4.8, 0.45, 4.2), Vector3(0.5, 1.6, 0), 44.0],          # low, looking up past a fighter
	sky = [Vector3(-2.0, 0.5, 6.5), Vector3(-1.2, 2.6, 0), 42.0],
	high = [Vector3(6, 7.0, 11), Vector3(0, -0.5, -3), 40.0]
}

func shot(lab, name: String, cam := "side", wait := 20) -> void:
	lab.cam(CAMS[cam]); await lab.step(wait)
	await lab.snap(name)

func hit(lab, pos: Vector3, power: float, kind := "heavy") -> void:
	Core.events.emit("hit", { attacker = 0, victim = 1, pos = pos, dir = Vector3(signf(pos.x), 0.1, -0.5).normalized(), power = power, kind = kind, move = "heavy", launch = false, counter = false, combo = 1, damage = 100.0, limb = "body" })

func run(lab):
	var A = Core.mod.arena
	lab.cam("side"); await lab.step(40)
	await shot(lab, "arena-fight-0-before", "side")
	await shot(lab, "arena-fight-0-ruinsL", "ruinsL")
	await shot(lab, "arena-fight-0-ruinsR", "ruinsR")
	# one heavy hit: things crack, shift, tip
	A.damage(Vector3(-8.3, 0.8, -3.1), 3.0, 0.45, Vector3(-1, 0, -0.5))
	A.damage(Vector3(8.6, 0.8, -3.4), 3.0, 0.45, Vector3(1, 0, -0.5))
	await shot(lab, "arena-fight-1-damaged", "ruinsL", 30)
	# the heavy rounds: hits, a super at each end, the torii
	lab.cam(CAMS.ruinsL); await lab.step(5)
	A.damage(Vector3(-8.5, 0.8, -3.2), 5.0, 0.9, Vector3(-1, 0.1, -0.6))
	await lab.sheet("arena-fight-2-falling", 8, 5, { cols = 4, width = 480 })
	await lab.step(150)
	await shot(lab, "arena-fight-3-brokenL", "ruinsL")
	A.damage(Vector3(9.5, 1.0, -3.8), 7.0, 1.0, Vector3(1, 0.1, -0.6))
	await lab.step(20)
	A.ultimate("raiken", Vector3(-6, 1, -20))
	await lab.step(200)
	await shot(lab, "arena-fight-3-brokenR", "ruinsR")
	await shot(lab, "arena-fight-3-broken-side", "side")
	await shot(lab, "arena-fight-3-broken-wide", "wide")
	A.ultimate("gozan", Vector3(2, 1, 0))
	await lab.step(60)
	await shot(lab, "arena-fight-3-slabs", "side")
	# the double ultimate: break 50 ticks, white and fall 70 ticks, then they fight on
	lab.cam("side"); await lab.step(20)
	Core.events.emit("stage:break", { pos = Vector3(0, 1.3, 0), from = 0, to = 1, dur = 50.0 / 60.0 })
	await lab.sheet("arena-fight-4-break", 9, 6, { cols = 3, width = 640 })
	Core.events.emit("stage:enter", { stage = 1 })
	await lab.sheet("arena-fight-4-enter", 9, 8, { cols = 3, width = 640 })
	await lab.step(60)
	for c: String in ["side", "wide", "low", "ult", "sky", "high", "ruinsL"]:
		await shot(lab, "arena-hollow-" + c, c, 15)
	lab.cam("side")
	A.damage(Vector3(-9, 1.0, -3.2), 6.0, 1.0, Vector3(-1, 0.1, -0.5))
	A.damage(Vector3(11, 3.0, -6.0), 6.0, 1.0, Vector3(1, 0.1, -0.5))
	await lab.step(220)
	await shot(lab, "arena-hollow-broken", "side")
	await shot(lab, "arena-hollow-brokenL", "ruinsL")
	# back: the caldera keeps its damage
	Core.events.emit("stage:break", { pos = Vector3(0, 1.3, 0), from = 1, to = 0, dur = 50.0 / 60.0 })
	await lab.step(50)
	Core.events.emit("stage:enter", { stage = 0 })
	await lab.step(90)
	await shot(lab, "arena-fight-5-back", "ruinsL")
	Core.events.emit("match:reset", {})
	await lab.step(40)
	await shot(lab, "arena-fight-6-reset", "side")
	await shot(lab, "arena-fight-6-reset-ruinsL", "ruinsL")
	return "vsm: %s\nawake %d, broken %d" % [JSON.stringify(Core.mod.vsm.stats), A.breakables[0].awake, A.breakables[0].count_broken()]
