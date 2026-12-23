extends RefCounted
## The whole game under load, frame by frame: real fights between two computers, then an ultimate, the double ultimate and the new arena.
## Everything is used for the first time in the first pass, so hitches of first use show there; the second pass repeats it warm.
## SECONDS=20 python3 tools/lab.py "size=2560x1440" @lab/final_bench.gd      (on a quiet Mac, nothing else on the graphics card)
const WATCH := ["round:start", "hit", "block", "projectile:spawn", "projectile:hit", "beam:start", "super:start", "super:beat", "super:end", "ult:fx",
	"dual:start", "dual:result", "stage:break", "stage:switch", "stage:enter", "world:break", "powerup", "charge:start", "signature", "knockdown", "ground:hit", "wallbounce", "guardbreak", "clash"]
const PAIRS := [["raiken", "enma"], ["wukong", "hisame"], ["hitman", "jackpot"], ["lingyu", "gozan"], ["seiran", "kuroha"]]

var now: Array[String] = []
var rows: Array = []        # [wall, gpu, cpu, label, events]

func run(lab: Node):
	Core.quality.auto = lab._opts.has("adaptive")
	for t in WATCH: Core.events.on(t, func(e): now.append(t + (":" + str(e.get("beat", e.get("name", e.get("kind", "")))) if t in ["super:beat", "ult:fx", "world:break"] else "")))
	var secs := maxf(4.0, float(OS.get_environment("SECONDS")))
	lab.fight_timing(true)
	for pass_ in 2:
		rows.clear()
		if not lab._opts.has("dual"):
			for p in PAIRS: await _fight(lab, p, secs, "fight %s-%s" % p)
			await _ult(lab, "raiken", "enma"); await _ult(lab, "wukong", "gozan")
		await _dual(lab)
		_report("FIRST USE" if pass_ == 0 else "WARM")
	lab.fight_timing(false)

func _frame(lab: Node, label: String, last: int) -> int:
	await lab.step()
	var gpu := 0.0
	for n in Core.timings: if n != "godot.window": gpu += Core.timings[n]
	var t := Time.get_ticks_usec()
	rows.append([(t - last) / 1000.0, gpu, Core.perf.last_cpu, label, " ".join(now)])
	now.clear()
	return t

func _fight(lab: Node, p: Array, secs: float, label: String) -> void:
	var g: Node = Core.mod.game
	g.select(0, p[0]); g.select(1, p[1]); g.set_mode("demo"); Core.events.emit("match:reset", {}); g.skip_intro({ meter = 2.0 })
	await lab.step(20)                                    # choosing fighters is a loading moment, not part of the fight
	var before: int = lab.pipeline_count()
	var t := Time.get_ticks_usec()
	for k in int(secs * 60.0): t = await _frame(lab, label, t)
	print("BUILDS ", label, " ", lab.pipeline_count() - before)

func _ult(lab: Node, a: String, b: String) -> void:
	var g: Node = Core.mod.game
	g.select(0, a); g.select(1, b); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = 3.0, meter = 3.0 })
	await lab.step(60)
	g.sim.fighters[1].hp = 100.0                          # the long cut
	var before: int = lab.pipeline_count()
	if not g.sim.start_ultimate(g.sim.fighters[0]): lab.check(false, "ultimate did not start"); return
	var t := Time.get_ticks_usec(); var n := 0
	while g.sim.cine != null and n < 900: t = await _frame(lab, "ultimate " + a, t); n += 1
	lab.check(n > 0 and n < 900, "ultimate did not finish")
	print("BUILDS ultimate ", a, " ", lab.pipeline_count() - before)

func _dual(lab: Node) -> void:
	var g: Node = Core.mod.game
	g.select(0, "seiran"); g.select(1, "kuroha"); g.set_mode("versus"); Core.events.emit("match:reset", {}); g.skip_intro({ gap = 4.0, meter = 3.0 })
	await lab.step(60)
	var before: int = lab.pipeline_count()
	g.input.press(0, "ultimate"); await lab.step(2); g.input.press(1, "ultimate")
	var t := Time.get_ticks_usec(); var n := 0
	while n < 60 or (g.sim.cine != null and n < 900): t = await _frame(lab, "double ultimate", t); n += 1
	lab.check(n > 60 and n < 900, "dual ultimate did not run")
	lab.check(g.sim.stage == 1 and Core.mod.arena.stage == 1, "double ultimate did not reach the Hollow")
	print("BUILDS dual ", lab.pipeline_count() - before)
	before = lab.pipeline_count()
	for k in 300: t = await _frame(lab, "new arena", t)
	print("BUILDS new arena ", lab.pipeline_count() - before)

func _pct(a: Array, q: float) -> float: return a[mini(a.size() - 1, int(a.size() * q))]

func _report(title: String) -> void:
	print("==== ", title, "  ", rows.size(), " frames at ", Core.size)
	var labels := {}
	for r in rows: (labels.get_or_add(r[3], []) as Array).append(r)
	labels["ALL"] = rows
	for l in labels:
		var line := "%-26s" % l
		for c in 3:
			var a: Array = labels[l].map(func(r): return r[c]); a.sort()
			line += "  %s low %5.2f mid %5.2f p95 %5.2f p99 %5.2f max %6.2f" % [["wall", "gpu", "cpu"][c], _pct(a, 0.1), _pct(a, 0.5), _pct(a, 0.95), _pct(a, 0.99), a[-1]]
		var over: int = labels[l].filter(func(r): return r[1] > 10.0).size()
		print(line, "  GPU over 10 ms: ", over, " of ", labels[l].size())
	var worst := rows.duplicate(); worst.sort_custom(func(a, b): return a[2] > b[2])
	for r in worst.slice(0, 5): print("  worst cpu %6.2f  %s  [%s]" % [r[2], r[3], r[4]])
	worst.sort_custom(func(a, b): return a[0] > b[0])
	for r in worst.slice(0, 14): print("  worst wall %6.2f gpu %5.2f cpu %5.2f  %s  [%s]" % [r[0], r[1], r[2], r[3], r[4]])
