extends RefCounted
## A copy of lab/cover.gd that hides ONLY the particles for the comparison: what this module alone covers. Events are seeded.
## How much of each fighter can still be seen through the effects? A fight between two computers is stopped at chosen ticks after a
## blow, a block, a knockdown and an ultimate's strikes. The same instant is taken three times: as it is, without effects (energy, particles, screen
## effects off), and with the two fighters painted in two colours, which gives their outline. SEEN = the share of a fighter's
## outline whose picture is still close to the one without effects, or whose edge against the background is still there.
##   COVER_PAIRS=0,1,2,3,4  COVER_SECS=25  COVER_KEEP=6 (saves the worst pictures as .snaps/cover-<rank>.png)  COVER_TAG=x
##   LAB_TIMEOUT=900 python3 tools/lab.py "size=1280x720" @lab/cover.gd
## Goal: two ticks after contact at least 50 % of both; from 8 ticks on at least 75 %; someone lying on the ground at least 60 %.
const PAIRS := [["raiken", "enma"], ["wukong", "hisame"], ["hitman", "jackpot"], ["lingyu", "gozan"], ["seiran", "kuroha"]]
const AFTER := { hit = [2, 8, 20], block = [2, 8, 20], knockdown = [4, 16, 34], "projectile:spawn" = [6], powerup = [6, 30] }
const W := 320
const H := 180
const OFF := []                                           # energy, screen effects and motion blur are off the whole time

var rows: Array = []          # [kind+tick, seen attacker, seen victim, height share, image, label]
var due: Array = []

func run(lab: Node):
	var g: Node = Core.mod.game
	var env := OS.get_environment("COVER_PAIRS"); var secs := float(OS.get_environment("COVER_SECS")) if OS.has_environment("COVER_SECS") else 25.0
	var which: Array = Array(env.split(",")).map(func(s): return int(s)) if env != "" else range(PAIRS.size())
	for k: String in AFTER: Core.events.on(k, func(e): _mark(k, e))
	seed(11)
	for t in ["energy", "screen_fx", "motion_blur"]: Core.toggles[t] = false
	for n: int in which:
		var p: Array = PAIRS[n]
		g.select(0, p[0]); g.select(1, p[1]); g.set_mode("demo"); Core.events.emit("match:reset", {}); g.skip_intro({ meter = 1.0 })
		await lab.step(40); due.clear()
		for k in int(secs * 60.0):
			await lab.step()
			var now: Array = due.filter(func(d): return d[0] <= g.sim.tick)
			due = due.filter(func(d): return d[0] > g.sim.tick)
			if not now.is_empty() and g.state.phase in ["fight", "roundEnd"]: await _take(lab, g, str(now[0][1]), int(now[0][2]), "%s-%s" % p)
	_report(OS.get_environment("COVER_TAG"))

func _mark(kind: String, e: Dictionary) -> void:
	var g: Node = Core.mod.game
	# one of every four is enough, or long combos drown everything else
	if kind in ["hit", "projectile:spawn"] and randi() % 3 != 0: return
	for t: int in AFTER[kind]: due.append([g.sim.tick + t, "%s+%d" % [kind, t], int(e.get("attacker", e.get("f", 0)))])

func _grab(lab: Node) -> Image:
	var i: Image = await lab.image()
	return i

func _take(lab: Node, g: Node, kind: String, by: int, label: String) -> void:
	g.state.paused = true
	await lab.step(2)
	var full := await _grab(lab)
	Core.mod.particles.hidden = true
	var was := {}
	for t in OFF: was[t] = Core.toggles.get(t, true); Core.toggles[t] = false
	await lab.step(7)
	var bare := await _grab(lab)
	var views: Array = Core.mod.fighters.views
	for k in 8:
		views[0].set_flash(Vector3(1, 0, 1), 9.0); views[1].set_flash(Vector3(0, 1, 0), 9.0)
		await lab.step()
	var mask := await _grab(lab)
	for v in views: v.set_flash(Vector3.ONE, 0.0)
	Core.mod.particles.hidden = false
	await lab.step(5)
	g.state.paused = false
	var small := [full.duplicate(), bare, mask]
	for i: Image in small: i.resize(W, H, Image.INTERPOLATE_LANCZOS)
	var area := [0, 0]; var seen := [0.0, 0.0]; var low := [H, H]; var high := [0, 0]
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			var m: Color = small[2].get_pixel(x, y)
			var who := 0 if m.r > 0.55 and m.b > 0.55 and m.g < 0.5 * m.r else 1 if m.g > 0.55 and m.r < 0.6 * m.g and m.b < 0.6 * m.g else -1
			if who < 0: continue
			area[who] += 1; low[who] = mini(low[who], y); high[who] = maxi(high[who], y)
			var a: Color = small[0].get_pixel(x, y); var b: Color = small[1].get_pixel(x, y)
			var d := absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			seen[who] += 1.0 - smoothstep(0.18, 0.6, d)
	for who in 2:
		if area[who] < 60: continue                          # outside the picture, or paint lost
		rows.append([kind, seen[who] / area[who], who == by, (high[who] - low[who]) / float(H), full, "%s %s fighter %d" % [label, kind, who]])

func _report(tag: String) -> void:
	var kinds := {}
	for r in rows: (kinds.get_or_add(r[0] + (" attacker" if r[2] else " victim"), []) as Array).append(r)
	var names: Array = kinds.keys(); names.sort()
	print("SEEN  share of a fighter still visible (1 = all)     n   worst   p10    median   height of the figure on screen")
	for n: String in names:
		var a: Array = kinds[n].map(func(r): return r[1]); a.sort()
		var h: Array = kinds[n].map(func(r): return r[3]); h.sort()
		print("%-34s %4d   %.2f    %.2f    %.2f     %.2f" % [n, a.size(), a[0], a[a.size() / 10], a[a.size() / 2], h[h.size() / 2]])
	rows.sort_custom(func(a, b): return a[1] < b[1])
	for k in mini(rows.size(), int(OS.get_environment("COVER_KEEP")) if OS.has_environment("COVER_KEEP") else 6):
		(rows[k][4] as Image).save_png("res://.snaps/particles-cover%s-%d.png" % ["-" + tag if tag != "" else "", k])
		print("  worst %d  seen %.2f  %s" % [k, rows[k][1], rows[k][5]])
