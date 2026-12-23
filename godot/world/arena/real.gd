extends RefCounted
## python3 tools/lab.py "only=arena,game,vsm,gi,post" @world/arena/real.gd
## The map driven by the real rules: an ultimate, the double ultimate there and back, and a new match.

var seen := {}
var order := []

func run(lab):
	var g = Core.mod.game
	var A = Core.mod.arena
	for type in ["ult:fx", "stage:break", "stage:enter", "world:break", "match:reset"]:
		Core.events.on(type, func(e):
			var key: String = type + (":" + e.name if type == "ult:fx" and e.name == "map" else "") + (":%d" % e.stage if type == "stage:enter" else "")
			seen[key] = seen.get(key, 0) + 1
			if type.begins_with("stage") or type == "match:reset": order.append("%s@%d %s" % [type, Engine.get_process_frames(), e.get("stage", e.get("to", ""))]))
	g.set_mode("versus")
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(40)
	await lab.snap("arena-real-0-start")
	g.input.press(0, "ultimate")
	await lab.until("stage:break", 0, 1.0) if false else null
	await lab.step(420)
	await lab.snap("arena-real-1-after-ultimate")
	var broken: int = A.breakables[0].count_broken()
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	g.input.press(0, "ultimate")
	await lab.step(12)
	g.input.press(1, "ultimate")
	await lab.until("stage:break", 2)
	await lab.sheet("arena-real-2-dual", 12, 14, { cols = 3, width = 480 })
	await lab.step(150)
	await lab.snap("arena-real-3-hollow")
	var there: int = A.stage
	g.skip_intro({ gap = 3.5, meter = 3.0 })
	await lab.step(30)
	g.input.press(0, "ultimate")
	await lab.step(12)
	g.input.press(1, "ultimate")
	await lab.until("stage:enter", 120)
	await lab.snap("arena-real-4-back")
	var back: int = A.stage
	g.start()
	await lab.step(90)
	await lab.snap("arena-real-5-new-match")
	return JSON.stringify({ order = order, seen = seen, broken_after_ultimate = broken, stage_after_dual = there, stage_after_second = back, broken_new_match = A.breakables[0].count_broken(), stage_new_match = A.stage })
