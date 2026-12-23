extends RefCounted
## Pictures for the blind critique: two computers fight, a picture at chosen moments, nothing staged.   python3 tools/lab.py "size=1920x1080" @lab/final_shots.gd
## TOGGLES=1: one frozen moment with each rendering feature off in turn, for the on/off evidence.
const PAIRS := [["raiken", "enma"], ["wukong", "hisame"], ["hitman", "jackpot"], ["lingyu", "gozan"], ["seiran", "kuroha"]]
func run(lab: Node):
	var g: Node = Core.mod.game
	if OS.get_environment("TOGGLES") == "1": await _toggles(lab); return
	var n := 0
	for p in PAIRS:
		g.select(0, p[0]); g.select(1, p[1]); g.set_mode("demo"); Core.events.emit("match:reset", {}); g.skip_intro({ meter = 2.0 })
		for w in [["", 150], ["hit", 2], ["", 90], ["knockdown", 20], ["projectile:spawn", 14], ["block", 3], ["", 200]]:
			if w[0] != "": await lab.until(w[0], w[1], 12.0)
			else: await lab.step(w[1])
			await lab.snap("crit-%02d" % n); n += 1
func _toggles(lab: Node) -> void:
	var g: Node = Core.mod.game
	g.select(0, "hisame"); g.select(1, "raiken"); g.skip_intro({ gap = 2.6 })
	g._ai_on = [false, false]
	for k in 2: g._ai_pads[k] = g._ai_pads[k].get_script().new()
	await lab.step(240)
	g.state.paused = true
	for shot in [["wide", null], ["ground", [Vector3(0.6, 0.55, 3.4), Vector3(0.0, 0.25, 0.0), 34.0]]]:
		lab.cam(shot[1])
		for t in ["", "gi", "ssgi", "vsm", "pom", "contact"]:
			if t != "": Core.toggles[t] = false
			await lab.step(90)
			await lab.snap("toggle-%s-%s" % [shot[0], t if t != "" else "all"])
			if t != "": Core.toggles[t] = true
			await lab.step(30)
