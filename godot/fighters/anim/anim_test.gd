extends RefCounted
## A scripted exchange (walk, jab while walking, hit, block walking back, dash, jump, land, turn, crouch, run and stop) played
## with the animation layers off and on, on the same build.
##   python3 tools/lab.py "only=fighters size=640x640" @fighters/anim/anim_test.gd
## Prints joint speed and acceleration (relative to the root) at the switches, planted-foot slide and CPU per frame of both
## fighters; writes .snaps/fighters-anim-<id>.png (off above, on below, the same moments).
## ANIM_IDS (comma list, default raiken,enma,wukong,jackpot); ANIM_SHEET=0, ANIM_CPU=0 leave those out.

const DT := 1.0 / 60.0
const TOGGLES := ["anim_match", "anim_layers", "anim_reach", "anim_ragdoll", "anim_alive"]
const PARTS := { hands = ["handL", "handR"], elbows = ["elbowL", "elbowR"], head = ["head"], pelvis = ["pelvis"], knees = ["kneeL", "kneeR"], feet = ["footL", "footR"] }
## [time, what, ...]
const EVENTS := [
	[0.0, "loco", "idle", 0.0], [1.0, "loco", "walkF", 3.0], [2.2, "attack", "jab", 7, 4, 12], [2.75, "loco", "walkF", 3.0],
	[3.6, "hit", "hitHigh"], [4.2, "loco", "idle", 0.0], [4.6, "loco", "walkB", -2.5], [5.0, "guard", "block", -2.5], [5.7, "loco", "idle", 0.0],
	[6.6, "dash", "run", 11.0], [6.85, "loco", "idle", 0.0], [7.8, "jump"], [8.2, "air", "fall"], [8.5, "land"], [8.9, "loco", "idle", 0.0],
	[9.6, "turn"], [10.6, "loco", "walkF", 3.0], [11.6, "loco", "idle", 0.0], [12.2, "loco", "crouch", 0.0], [13.2, "loco", "idle", 0.0],
	[14.0, "loco", "run", 7.0], [15.2, "loco", "idle", 0.0], [16.0, "loco", "walkB", -2.5], [17.0, "loco", "idle", 0.0],
	[17.5, "attack", "heavy", 14, 6, 24], [18.6, "loco", "idle", 0.0]]
const END := 19.6
const MOMENTS := [1.12, 2.30, 3.66, 5.2, 6.95, 8.58, 9.68, 15.34]

var _vx := 0.0
var _goal := 0.0
var _x := 0.0
var _y := 0.0
var _jump := -1.0

func run(lab) -> void:
	var ids: PackedStringArray = _env("ANIM_IDS", "raiken,enma,wukong,jackpot").split(",", false)
	var fighters = Core.mod.fighters
	var views: Array = fighters.views
	for v in views: v.threaded = false
	var game = Core.mod.game          # the match stays out of it
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var worst_slide := { false: 0.0, true: 0.0 }
	for id: String in ids:
		var res := {}
		var shots := {}
		for on: bool in [false, true]:
			for t in TOGGLES: Core.toggles[t] = on and t != _env("ANIM_NO", "")
			fighters.rebuild(0, id)
			views[1].position = Vector3(40, 0, 0)
			res[on] = await _play(lab, views[0], on, {})          # measured without pictures: taking one lets the game step the fighters
			if _env("ANIM_SHEET", "1") != "0":
				fighters.rebuild(0, id)
				views[1].position = Vector3(40, 0, 0)
				shots.take = true
				await _play(lab, views[0], on, shots)
		_report(id, res)
		if _env("ANIM_DEBUG", "0") == "1": _spikes(res)
		if _env("ANIM_SHEET", "1") != "0": _sheet(id, shots)
	if _env("ANIM_CPU", "1") != "0": _cpu(fighters)
	for t in TOGGLES: Core.toggles[t] = true

func _event(v, e: Array, facing: float) -> void:
	match e[1]:
		"loco":
			_goal = e[3]
			v.play(e[2], { fade = 0.1, loop = true })
		"guard":
			_goal = e[3]
			v.play(e[2], { fade = 0.05, loop = true })
		"attack":
			_goal = 0.0
			v.play(e[2], { fade = 0.04, restart = true, loop = false, startup = e[3] * DT, active = e[4] * DT, recovery = e[5] * DT })
		"hit":
			_goal = 0.0; _vx = 0.0
			v.impulse(Vector3(-facing, 0, 0), 0.6, v.get_point("head"))
			v.play(e[2], { fade = 0.04, restart = true })
		"dash":
			_goal = e[3]; _vx = e[3]
			v.play(e[2], { fade = 0.05, loop = true })
		"jump":
			_jump = 0.0
			v.play("jump", { fade = 0.05, restart = true })
		"air": v.play(e[2], { fade = 0.15, loop = true })
		"land":
			_jump = -1.0; _y = 0.0
			v.play("land", { fade = 0.04, restart = true })
		"turn":
			v.facing = -v.facing

func _play(lab, v, on: bool, shots: Dictionary) -> Dictionary:
	var pictures := _env("ANIM_SHEET", "1") != "0" and shots.has("take")
	_vx = 0.0; _goal = 0.0; _x = 0.0; _y = 0.0; _jump = -1.0
	v.position = Vector3.ZERO; v.facing = 1.0
	v.settle()
	v.play("idle", { fade = 0.0, restart = true })
	for i in 30: v.step(DT, DT)
	var track := {}
	var switches: Array[int] = []
	var turns := {}
	var next := 0
	var slide := 0.0; var slide_max := 0.0; var planted_frames := 0
	var was := [null, null]
	var images := []
	var names := []
	var frames := int(END / DT)
	for f in frames:
		var t := f * DT
		while next < EVENTS.size() and t >= float(EVENTS[next][0]) - 0.0001:
			switches.append(f)
			if EVENTS[next][1] == "turn": turns[f] = true
			_event(v, EVENTS[next], v.facing)
			next += 1
		_vx += clampf(_goal - _vx, -60.0 * DT, 60.0 * DT)          # the rules change speed within a few frames
		_x += _vx * v.facing * DT
		if _jump >= 0.0:
			_jump += DT
			_y = maxf(0.0, 4.6 * _jump - 6.5 * _jump * _jump)
		v.position = Vector3(_x, _y, 0)
		v.set_locomotion({ vx = _vx * v.facing, vy = 0.0, grounded = _jump < 0.0 })
		v.step(DT, DT)
		for part: String in PARTS:
			for n: String in PARTS[part]:
				var p: Vector3 = v.get_point(n) - v.global_position
				(track.get_or_add(n, []) as Array).append(Vector3(p.x * v.facing, p.y, p.z))
		names.append(v._clip.name.get_slice("/", 1) if v._clip.name.contains("/") else v._clip.name)
		var sk: Skeleton3D = v._skel
		for k in 2:
			var toe: Vector3 = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("toeL" if k == 0 else "toeR")).origin
			if v.planted[k]:
				if was[k] != null and not turns.has(f):
					var d := Vector2(toe.x - was[k].x, toe.z - was[k].z).length() * 100.0
					slide += d; slide_max = maxf(slide_max, d); planted_frames += 1
					if d > 0.6 and OS.has_environment("ANIM_SLIDE"): print("slide ", on, " t ", snappedf(t, 0.01), " foot ", k, " ", snappedf(d, 0.1), " cm ", v._clip.name)
				was[k] = toe
			else: was[k] = null
		for m: float in MOMENTS:
			if f == int(m / DT) and pictures:
				var tall: float = v.HEIGHTS[v.id]
				var at: Vector3 = v.position + Vector3(0, tall * 0.52, 0)
				lab.cam([at + Vector3(0.35, 0.15, 1.0).normalized() * tall * 2.6, at, 26.0])
				var keep: Vector3 = v.position
				var game = Core.mod.game
				if "_pos" in game: game._pos[0] = keep; game._vel[0] = Vector3.ZERO          # the match puts the view where its own state says
				game.hitstop = 10.0
				v.time_scale = 0.0
				var img: Image = await lab.image()
				v.time_scale = 1.0
				v.position = keep
				game.hitstop = 0.0
				img = img.get_region(Rect2i((img.get_width() - img.get_height()) / 2, 0, img.get_height(), img.get_height()))
				img.resize(300, 300, Image.INTERPOLATE_LANCZOS)
				images.append(img)
	shots[on] = images
	return { names = names, track = track, switches = switches, turns = turns, slide = slide, slide_max = slide_max, planted = planted_frames }

## ANIM_DEBUG=1: where the hardest frames are.
func _spikes(res: Dictionary) -> void:
	for on: bool in [false, true]:
		var found := []
		for n: String in res[on].track:
			var p: Array = res[on].track[n]
			for f in range(2, p.size()):
				if res[on].turns.has(f) or res[on].turns.has(f - 1) or res[on].turns.has(f - 2): continue
				var a: float = ((p[f] as Vector3) - 2.0 * (p[f - 1] as Vector3) + (p[f - 2] as Vector3)).length() / (DT * DT)
				found.append([a, f, n])
		found.sort_custom(func(x, y): return x[0] > y[0])
		var shown := {}
		var line := "  on  " if on else "  off "
		var count := 0
		var only := _env("ANIM_PART", "")
		for e: Array in found:
			if only != "" and e[2] != only: continue
			if shown.has(e[1] / 4): continue
			shown[e[1] / 4] = true
			line += "  %.2fs %s %.0f (%s>%s)" % [e[1] * DT, e[2], e[0], res[on].names[maxi(0, e[1] - 3)], res[on].names[e[1]]]
			count += 1
			if count >= 10: break
		print(line)
		var p: Array = res[on].track.head
		var fast := []
		for f in range(1, p.size()):
			if res[on].turns.has(f): continue
			fast.append([(p[f] as Vector3).distance_to(p[f - 1]) / DT, f])
		fast.sort_custom(func(x, y): return x[0] > y[0])
		print("     head speed: ", fast.slice(0, 5).map(func(e): return "%.2fs %.1f d=%s" % [e[1] * DT, e[0], ((p[e[1]] as Vector3) - (p[e[1] - 1] as Vector3)).snappedf(0.01)]))

## Per part: worst speed (m/s) and acceleration (m/s2) within 10 frames of a switch, and the 99th percentile of all frames.
func _report(id: String, res: Dictionary) -> void:
	print("== %s ==   (at switches: worst speed m/s, worst accel m/s2 | all frames: 99th percentile)   off -> on" % id)
	var near := {}
	for f: int in res[true].switches:
		for k in 11: near[f + k] = true
	for part: String in PARTS:
		var line := "  %-7s" % part
		var cells := []
		for on: bool in [false, true]:
			var vmax := 0.0; var amax := 0.0
			var vs := PackedFloat32Array(); var acc := PackedFloat32Array()
			for n: String in PARTS[part]:
				var p: Array = res[on].track[n]
				for f in range(2, p.size()):
					var skip := false
					for k in 3: skip = skip or res[on].turns.has(f - k)     # the rules mirror the body in one frame
					if skip: continue
					var s: float = (p[f] as Vector3).distance_to(p[f - 1]) / DT
					var a: float = ((p[f] as Vector3) - 2.0 * (p[f - 1] as Vector3) + (p[f - 2] as Vector3)).length() / (DT * DT)
					vs.append(s); acc.append(a)
					if near.has(f): vmax = maxf(vmax, s); amax = maxf(amax, a)
			vs.sort(); acc.sort()
			cells.append([vmax, amax, vs[int(vs.size() * 0.99)], acc[int(acc.size() * 0.99)]])
		line += "  speed %5.1f -> %5.1f   accel %6.0f -> %6.0f   |  p99 speed %4.1f -> %4.1f   accel %5.0f -> %5.0f" % [cells[0][0], cells[1][0], cells[0][1], cells[1][1], cells[0][2], cells[1][2], cells[0][3], cells[1][3]]
		print(line)
	for on: bool in [false, true]:
		print("  planted feet %s: slid %.1f cm in all over %d planted frames, at most %.2f cm in one" % ["on " if on else "off", res[on].slide, res[on].planted, res[on].slide_max])

func _sheet(id: String, shots: Dictionary) -> void:
	var out := Image.create(300 * MOMENTS.size(), 600, false, Image.FORMAT_RGB8)
	for row in 2:
		var images: Array = shots[row == 1]
		for i in images.size(): out.blit_rect(images[i], Rect2i(0, 0, 300, 300), Vector2i(i * 300, row * 300))
	for x in out.get_width(): out.set_pixel(x, 300, Color(1, 0.8, 0.2))
	DirAccess.make_dir_recursive_absolute("res://.snaps/")
	out.save_png("res://.snaps/fighters-anim-%s.png" % id)
	print("wrote .snaps/fighters-anim-%s.png" % id)

## Main-thread time of fighters.update for two fighters running the script, cloth and skin on the workers.
func _cpu(fighters) -> void:
	var views: Array = fighters.views
	for on: bool in [false, true, false, true]:
		for t in TOGGLES: Core.toggles[t] = on
		for k in 2: fighters.rebuild(k, ["raiken", "enma"][k])
		for v in views: v.threaded = OS.get_processor_count() > 2
		var times := PackedFloat32Array()
		var next := 0
		_vx = 0.0; _goal = 0.0; _x = 0.0; _y = 0.0; _jump = -1.0
		for f in int(END / DT):
			while next < EVENTS.size() and f * DT >= float(EVENTS[next][0]) - 0.0001:
				for v in views: _event(v, EVENTS[next], v.facing)
				next += 1
			_vx += clampf(_goal - _vx, -60.0 * DT, 60.0 * DT)
			_x += _vx * DT
			for k in 2:
				views[k].position = Vector3(_x * (1.0 if k == 0 else -1.0) + (k * 2.8 - 1.4), 0, 0)
				views[k].set_locomotion({ vx = _vx * views[k].facing, grounded = true })
			var t0 := Time.get_ticks_usec()
			fighters.update(DT, DT)
			times.append((Time.get_ticks_usec() - t0) / 1000.0)
			OS.delay_usec(1500)
		for v in views: v.join(); v.threaded = false
		times.sort()
		print("cpu both fighters, layers %s: lowest %.3f ms, median %.3f, 95th %.3f" % ["on " if on else "off", times[0], times[times.size() / 2], times[int(times.size() * 0.95)]])

static func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.has_environment(k) else d
