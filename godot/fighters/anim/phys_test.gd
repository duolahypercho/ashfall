extends RefCounted
## Contact IK and ragdoll, measured in real matches with scripted buttons (fighters/anim/reach.gd, ragdoll.gd).
##   python3 tools/lab.py "only=game,fighters size=640x360" @fighters/anim/phys_test.gd
##   PHYS=gap      surface gap from the striking part to the body at the hit, every normal, anim_reach off and on (cm)
##   PHYS=ragdoll  joint speed at the hand-overs, hands / feet / head under ground, distance from the rules' root
##   PHYS=cpu      milliseconds of reach and ragdoll for both fighters
##   PHYS=air      jump-ins at 0.6 m, 1.2 m and the highest height the rules still count, against RAIKEN and JACKPOT
##   PHYS=hits     the same hit to head, shoulder, belly and leg, ragdoll off above on (.snaps/phys-hits-<who>-<power>.png)
##   PHYS=guard    gap from the guard to the striking limb at a block
##   PHYS=reset    a round reset while a body lies, and the knockdown story at 120 Hz
##   PHYS=ults     the ultimates (HITMAN, HISAME, JACKPOT): largest joint step, lowest joint, state left after
##   PHYS=seq      .snaps/phys-<who>-<story>.png: eight moments, both layers off (top row) and on (bottom row)
##   PHYS_IDS=seiran,lingyu   PHYS_MOVES=cross,uppercut   narrow it

const Reach := preload("reach.gd")
const Pad := preload("res://game/pad.gd")
const Roster := preload("res://game/roster.gd")

const NORMALS := ["jab", "jabC", "cross", "crossC", "roundhouse", "heavy", "sweep", "uppercut", "axekick", "airPunch", "airKick", "airSpike", "throw"]

var lab
var g
var A
var B
var events: Array = []

func run(l) -> Variant:
	lab = l
	g = Core.mod.game
	for type in ["hit", "block", "knockdown", "wallbounce", "whiff"]:
		Core.events.on(type, func(p): events.append([type, p.duplicate()]))
	match _env("PHYS", "gap"):
		"gap": await _gaps()
		"ragdoll": await _ragdolls()
		"cpu": return await _cpu()
		"air": await _air()
		"push": await _push()
		"ultpics": await _ultpics()
		"prof": await _prof()
		"reset": await _resets()
		"ults": await _ults()
		"hits": await _hits()
		"guard": await _guard()
		"need": await _need()
		"cine": await _cine()
		"same": await _same()
		"self":
			# self_test.gd with the two layers off or on (PHYS_ON=0/1), to compare
			Core.toggles.anim_ragdoll = _env("PHYS_ON", "1") == "1"; Core.toggles.anim_reach = Core.toggles.anim_ragdoll
			for name in _env("PHYS_OFF", "").split(",", false): Core.toggles[name] = false          # one layer at a time, to find a fault
			await load("res://fighters/anim/self_test.gd").new().run(lab)
		"seq": await _sequences()
		"why": await _why()
	return null

static func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.has_environment(k) else d

func views() -> Array: return Core.mod.fighters.views

# ---- the stage ----------------------------------------------------------------------------------------------------------

func pair(a: String, b: String) -> void:
	for v in views(): v.threaded = false
	if g.sim.fighters[0].id != a: g.select(0, a)
	if g.sim.fighters[1].id != b: g.select(1, b)
	g.skip_intro()
	g._ai_on = [false, false]
	await lab.step(2)

## Both on their marks, standing, pads empty.
func place(gap: float, x := 0.0, settle := 40) -> void:
	g.sim.clear_actions()
	g.sim.reset(gap, x)
	g.sim.hitstop = 0.0; g.sim.slow_t = 0.0
	for i in 2:
		g.sim.pads[i] = Pad.new()
		g.sim.fighters[i].meter = 0.0
	A = g.sim.fighters[0]; B = g.sim.fighters[1]
	for v in views(): v._last_facing = 0.0; v._started = false
	await lab.step(settle)
	events.clear()

func attack(mid: String, f = null) -> void:
	if f == null: f = A
	if mid.begins_with("air"):
		f.y = 0.9; f.py = 0.9; f.vy = 2.0; f.go("air")
	f.start_move(mid)
	# in the game a move starts inside a rules tick, so the frame that shows its first pose is the tick before mf = 1
	views()[f.i]._fresh_clip = false

## Frames until an event of this type has fired, or -1.
func until(type: String, limit := 60) -> int:
	for i in limit:
		for e: Array in events:
			if e[0] == type: return i
		await lab.step(1)
	return -1

# ---- (a) gaps -----------------------------------------------------------------------------------------------------------

## Deepest overlap between the two bodies, metres: every part of one against every part of the other, but the striking side.
func overlap_between(limb: String) -> float:
	var va = views()[0]; var vb = views()[1]
	var worst := 0.0
	var ta: Transform3D = va._body.global_transform; var tb: Transform3D = vb._body.global_transform
	var mine := []
	for part: String in Reach.SOLID + ["footL", "footR", "handL", "handR"]:
		if limb.begins_with("hand") and part.ends_with(limb.right(1)) and (part.begins_with("hand") or part.begins_with("foreArm")): continue
		if limb.begins_with("foot") and part.ends_with(limb.right(1)) and (part.begins_with("foot") or part.begins_with("shin")): continue
		if limb.begins_with("weapon") and (part.begins_with("hand") or part.begins_with("foreArm")): continue
		var c: Array = va._collide.now(va, part)
		mine.append([ta * (c[0] as Vector3), ta * (c[1] as Vector3), c[2] * va._scale, part])
	for part: String in Reach.SOLID:
		var c: Array = vb._collide.now(vb, part)
		var other := [tb * (c[0] as Vector3), tb * (c[1] as Vector3), c[2] * vb._scale, part]
		for s: Array in mine:
			var pts := Geometry3D.get_closest_points_between_segments(s[0], s[1], other[0], other[1])
			worst = maxf(worst, s[2] + other[2] - pts[0].distance_to(pts[1]))
	return worst

## [gap cm at the held contact frame, depth of the other parts cm] or [] when nothing landed.
func contact(mid: String, guard := false) -> Array:
	await place(1.0 if mid.ends_with("C") else (1.1 if mid == "throw" else 1.45))
	if guard: B.pad().hold("guard")
	var limb: String = A.moves[mid].limb
	attack(mid)
	if mid == "throw":
		await lab.step(int(A.moves[mid].startup) + 16)
		if A.thrown == null: return []
		var va = views()[0]; var vb = views()[1]
		var best := INF
		# the palm alone (not what the hand happens to hold), against the body and the arms of the other
		var to_me: Transform3D = va._body.global_transform.affine_inverse() * vb._body.global_transform
		var others := []
		for part: String in Reach.SOLID: others.append(Reach.theirs(vb, part, to_me, vb._scale / va._scale))
		for side in ["handL", "handR"]:
			best = minf(best, Reach.nearest([va._collide.now(va, side)], others, "", {})[0] * va._scale)
		if _env("PHYS_PALM", "") != "":
			for side in ["handL", "handR"]:
				var deep := Reach.nearest([va._collide.now(va, side)], others, "", {})
				print("   palm %s %.1f on %s; grabbing %s armed %s t %d" % [side, deep[0] * va._scale * 100.0, deep[4], str(va._reach._grab), str(va._hands), A.thrown.t])
		return [best * 100.0, overlap_between("hand") * 100.0]
	if await until("block" if guard else "hit", 45) < 0: return []
	await lab.step(2)
	var va = views()[0]; var vb = views()[1]
	return [Reach.gap(va, vb, limb) * 100.0, overlap_between(limb) * 100.0]

func _gaps() -> void:
	var ids: PackedStringArray = _env("PHYS_IDS", ",".join(PackedStringArray(Roster.IDS))).split(",", false)
	var moves: PackedStringArray = _env("PHYS_MOVES", ",".join(PackedStringArray(NORMALS))).split(",", false)
	var guard := _env("PHYS_GUARD", "0") == "1"
	print("gap from striking part to body at contact, cm, reach off / on (negative = into the body)   [deepest overlap of the other parts off / on]")
	for id: String in ids:
		await pair(id, _env("PHYS_VS", "enma" if id == "raiken" else "raiken"))
		var line := ""
		for mid: String in moves:
			var got := []
			for on in [false, true]:
				Core.toggles.anim_reach = on
				got.append(await contact(mid, guard))
			if got[0].is_empty() or got[1].is_empty(): line += "  %s: no hit" % mid
			else: line += "  %s(%s) %.0f/%.0f [%.0f/%.0f]" % [mid, A.moves[mid].limb.replace("weapon", "wpn"), got[0][0], got[1][0], got[0][1], got[1][1]]
		print("%-8s%s" % [id, line])
	Core.toggles.anim_reach = true

## One move frame by frame: the clock, what the reach does, the gap.
func _why() -> void:
	for id: String in _env("PHYS_IDS", "lingyu").split(",", false):
		await pair(id, _env("PHYS_VS", "enma" if id == "raiken" else "raiken"))
		for mid: String in _env("PHYS_MOVES", "cross").split(",", false):
			await place(1.45)
			if _env("PHYS_BLOCK", "") != "": B.pad().hold("guard")
			var limb: String = A.moves[mid].limb
			Core.toggles.anim_reach = _env("PHYS_ON", "1") == "1"
			attack(mid)
			var va = views()[0]; var vb = views()[1]
			for f in 40:
				await lab.step(1)
				var r = va._reach
				print("%s %s f%d t=%.3f S=%.3f mf=%d contact=%s w=%.2f moved=%.0f gap=%.0f delta=%.0f,%.0f,%.0f dx=%.2f %s" % [id, mid, f, va._t, va._phase.x, A.mf, A.contact, r.weight, r.amount * 100.0, Reach.gap(va, vb, limb) * 100.0, r._delta.x * 100.0, r._delta.y * 100.0, r._delta.z * 100.0, absf(B.x - A.x), r._target + " pull %.2f go %d" % [r._pull, r._go]])
				if _env("PHYS_BLOCK", "") != "":
					var q = vb._reach
					print("   guard %.2f side %d %s delta %v blocked %s aim %v bclip %s bt %.3f" % [q._guard, q._guard_side, q._guard_bone, q._guard_delta * 100.0, q._blocked, vb._body.global_transform.affine_inverse() * r.clip_point, vb._clip_name, vb._t])
				if A.contact != "":
					var to_me: Transform3D = va._body.global_transform.affine_inverse() * vb._body.global_transform
					var others := []
					for part: String in Reach.SOLID: others.append(Reach.theirs(vb, part, to_me, vb._scale / va._scale))
					var got := Reach.nearest(Reach.strikers(va, limb), others, "", {})
					var mine := []
					for part: String in Reach.SOLID: mine.append(va._collide.now(va, part))
					var worst: Array = va._collide._worst(mine, others)
					print("   strike %s on %s gap %.0f s=%v t=%v; worst body %s in %s %.0f cm" % [got[3][3], got[4], got[0] * 100.0, got[1], got[2], worst[4], worst[3], worst[0] * 100.0])
				if va._t > va._phase.x + 0.04: break

# ---- (b) pictures --------------------------------------------------------------------------------------------------------

const MOMENTS := {
	light = [3, 6, 8, 10, 13, 16, 20, 28], heavy = [8, 12, 15, 17, 20, 24, 30, 42], block = [8, 12, 14, 16, 19, 23, 28, 36],
	throw = [4, 9, 14, 20, 25, 30, 38, 52], launch = [11, 16, 24, 34, 48, 64, 84, 118], wall = [12, 22, 30, 38, 48, 60, 76, 100],
	ko = [14, 18, 24, 34, 48, 70, 100, 140]
}
var _shots: Array[Image] = []

var _eye := Vector3.ZERO

func _aim(snap: bool) -> void:
	var v = views()[1]
	var tall: float = v.HEIGHTS[v.id]
	var mid: Vector3 = v.get_point("pelvis")
	mid.x = lerpf(mid.x, views()[0].get_point("pelvis").x, 0.3)
	mid.y = maxf(mid.y - 0.15, 0.6)
	_eye = mid if snap else _eye.lerp(mid, 0.5)
	var at := _eye - Vector3((views()[0].global_position.x + views()[1].global_position.x) * 0.5, 0, 0)          # presets ride the middle of the two
	lab.cam([at + Vector3(0.5, 0.45, 2.3 * maxf(tall, 1.7)), at, 36.0])
	if snap: g.director.fresh = true

func _shoot() -> void:
	var img: Image = await lab.image()
	var side := img.get_height()
	img = img.get_region(Rect2i((img.get_width() - side) / 2, 0, side, side))
	img.resize(360, 360, Image.INTERPOLATE_LANCZOS)
	_shots.append(img)

func _sequences() -> void:
	for id: String in _env("PHYS_IDS", "raiken,enma,jackpot").split(",", false):
		await pair("raiken" if id != "raiken" else "kuroha", id)
		for kind: String in _env("PHYS_MOVES", "light,heavy,block,throw,launch,wall,ko").split(",", false):
			var out := Image.create(360 * 8, 360 * 2, false, Image.FORMAT_RGB8)
			for row in 2:
				Core.toggles.anim_ragdoll = row == 1; Core.toggles.anim_reach = row == 1
				await story(kind, int(MOMENTS[kind][-1]) + 1, MOMENTS[kind])
				for i in _shots.size(): out.blit_rect(_shots[i], Rect2i(0, 0, 360, 360), Vector2i(i * 360, row * 360))
			out.save_png("res://.snaps/phys-%s-%s.png" % [id, kind])
			print("wrote .snaps/phys-%s-%s.png" % [id, kind])

func g_restart() -> void:
	g.skip_intro()
	g._ai_on = [false, false]
	await lab.step(5)

## What the clip itself is short by (reach off): the way from the striking part to the nearest of the other body, metres of the
## attacker's model (x left, y up, z ahead), for tuning contact poses.
func _need() -> void:
	for pairs: String in _env("PHYS_LIST", "kuroha:sweep").split(",", false):
		var id := pairs.get_slice(":", 0); var mid := pairs.get_slice(":", 1)
		await pair(id, _env("PHYS_VS", "enma" if id == "raiken" else "raiken"))
		Core.toggles.anim_reach = false
		await place(1.45)
		var limb: String = A.moves[mid].limb
		attack(mid)
		if await until("hit", 45) < 0: print(id, " ", mid, ": no hit"); continue
		await lab.step(2)
		var va = views()[0]; var vb = views()[1]
		if _env("PHYS_FEET", "") != "": print("   ct %.3f strike %.3f footR %v hips %v drop %.2f" % [va._ct, va._clip.strike, va._p[va._bone.footR], va._p[va._bone.hips], va._drop])
		var to_me: Transform3D = va._body.global_transform.affine_inverse() * vb._body.global_transform
		var others := []
		for part: String in Reach.TARGETS: others.append(Reach.theirs(vb, part, to_me, vb._scale / va._scale))
		var segments := Reach.strikers(va, limb)
		var got := Reach.nearest(segments, others, "", {})
		var way: Vector3 = ((got[2] as Vector3) - (got[1] as Vector3)).normalized() * float(got[0])
		var trunk := Reach.nearest(segments, [others[1], others[2], others[3], others[0]], "", {})
		var way2: Vector3 = ((trunk[2] as Vector3) - (trunk[1] as Vector3)).normalized() * float(trunk[0])
		print("%-7s %-9s %-7s gap %.0f cm to %-9s way x %.2f y %.2f z %.2f  (striker at %.2f,%.2f,%.2f, t %.3f S %.3f)  to trunk: %s %.0f cm  x %.2f y %.2f z %.2f" % [id, mid, limb, got[0] * va._scale * 100.0, got[4], way.x, way.y, way.z, got[1].x, got[1].y, got[1].z, va._t, va._phase.x, trunk[4], trunk[0] * va._scale * 100.0, way2.x, way2.y, way2.z])
	Core.toggles.anim_reach = true

# ---- the flinch, on its own ----------------------------------------------------------------------------------------------

const REGIONS := [["head", "face", Vector3(0, 0.02, 0), "hitHigh"], ["shoulder", "shoulderR", Vector3(0, 0.03, 0.02), "hitHigh"], ["belly", "pelvis", Vector3(0, 0.16, 0), "hitHigh"], ["leg", "kneeR", Vector3(0, 0.08, 0), "hitLow"]]
const WHEN := [3, 7, 11, 18, 30]

func _bends(v) -> Array:
	var out := []
	for side in ["L", "R"]:
		for limb: Array in [["upperArm", "foreArm", "hand"], ["thigh", "shin", "foot"]]:
			var a: Vector3 = v._p[v._bone[limb[0] + side]]; var m: Vector3 = v._p[v._bone[limb[1] + side]]; var e: Vector3 = v._p[v._bone[limb[2] + side]]
			out.append(rad_to_deg((m - a).angle_to(e - m)))
	out.append(rad_to_deg((v._d[v._bone.chest].inverse() * v._d[v._bone.head]).get_angle()))
	return out

func _hits() -> void:
	Core.toggles.motion_blur = false; Core.toggles.taa = false; Core.toggles.screen_fx = false
	var pictures := _env("PHYS_SHEET", "1") == "1"
	var power := float(_env("PHYS_POWER", "0.2"))
	for id: String in _env("PHYS_IDS", "raiken").split(",", false):
		await pair("kuroha" if id == "raiken" else "raiken", id)
		var out := Image.create(360 * WHEN.size(), 360 * 8, false, Image.FORMAT_RGB8)
		for r in REGIONS.size():
			var reg: Array = REGIONS[r]
			var tracks := []
			for on in 2:
				Core.toggles.anim_ragdoll = on == 1
				if g.state.phase != "fight": await g_restart()
				await place(3.2, 0.0, 70)
				var v = views()[1]
				var mid: float = (views()[0].global_position.x + v.global_position.x) * 0.5
				var at: Vector3 = v.get_point("pelvis") + Vector3(-0.1, 0.12 * v.HEIGHTS[v.id] / 1.8, 0) - Vector3(mid, 0, 0)
				lab.cam([at + Vector3(-0.55, 0.25, 2.2) * maxf(1.0, v.HEIGHTS[v.id] / 1.8), at, 42.0])
				g.director.fresh = true
				await lab.step(3)
				var point: Vector3 = v.get_point(reg[1]) + reg[2]
				g.sim.fighters[1].play(reg[3], { fade = 0.02, restart = true })
				v.impulse(Vector3(-v.facing, 0.08, 0), power, point)
				var track := []
				var k := 0
				for f in 48:
					if pictures and f in WHEN:
						var img: Image = await lab.image()
						var side := img.get_height()
						img = img.get_region(Rect2i((img.get_width() - side) / 2, 0, side, side))
						img.resize(360, 360, Image.INTERPOLATE_LANCZOS)
						out.blit_rect(img, Rect2i(0, 0, 360, 360), Vector2i(k * 360, (r * 2 + on) * 360)); k += 1
					else: await lab.step(1)
					var pts := {}
					for n: String in ["head", "shoulderL", "shoulderR", "chest", "pelvis", "handL", "handR", "kneeL", "kneeR", "footL", "footR"]: pts[n] = v.get_point(n)
					track.append([pts, _bends(v), v.planted.duplicate()])
				tracks.append(track)
			var most := {}
			var step := [0.0, 0.0]
			var bend := [999.0, 0.0, 0.0]
			var slide := [0.0, 0.0]
			for f in 48:
				for n: String in tracks[0][f][0]:
					most[n] = maxf(most.get(n, 0.0), (tracks[0][f][0][n] as Vector3).distance_to(tracks[1][f][0][n]) * 100.0)
					for on in 2:
						if f > 1: step[on] = maxf(step[on], (tracks[on][f][0][n] as Vector3).distance_to(tracks[on][f - 1][0][n]) * 100.0)
				for on in 2:
					for i in 2:
						if f > 0 and tracks[on][f][2][i] and tracks[on][f - 1][2][i]:
							var n := "footL" if i == 0 else "footR"
							slide[on] += (tracks[on][f][0][n] as Vector3).distance_to(tracks[on][f - 1][0][n]) * 100.0
				var b: Array = tracks[1][f][1]
				for i in 4: bend[0] = minf(bend[0], b[i]); bend[1] = maxf(bend[1], b[i])
				bend[2] = maxf(bend[2], b[4])
			var line := ""
			for n: String in ["head", "shoulderL", "shoulderR", "chest", "pelvis", "handL", "handR", "kneeR", "footR"]: line += " %s %.0f" % [n, most[n]]
			print("%-7s %-8s power %.2f moved against off (cm):%s | step off %.0f on %.0f cm/frame, elbows and knees %.0f..%.0f deg, neck %.0f, planted feet slid off %.1f on %.1f cm" % [id, reg[0], power, line, step[0], step[1], bend[0], bend[1], bend[2], slide[0], slide[1]])
		if pictures:
			out.save_png("res://.snaps/phys-hits-%s-%d.png" % [id, roundi(power * 100)])
			print("wrote .snaps/phys-hits-%s-%d.png" % [id, roundi(power * 100)])
	Core.toggles.anim_ragdoll = true

## The defender's forearms, fists and held things against the striking limb, at the held contact frame.
func _guard() -> void:
	for id: String in _env("PHYS_IDS", "raiken,enma,jackpot,seiran,gozan").split(",", false):
		await pair("kuroha" if id != "kuroha" else "raiken", id)
		var line := ""
		for mid: String in _env("PHYS_MOVES", "jab,cross,roundhouse,heavy").split(",", false):
			var got := []
			for on in [false, true]:
				Core.toggles.anim_reach = on; Core.toggles.anim_ragdoll = on
				await place(1.45)
				B.pad().hold("guard")
				attack(mid)
				if await until("block", 45) < 0: got.append(INF); continue
				await lab.step(2)
				var va = views()[0]; var vb = views()[1]
				var to_me: Transform3D = va._body.global_transform.affine_inverse() * vb._body.global_transform
				var others := []
				for part: String in ["foreArmL", "foreArmR", "handL", "handR"]: others.append(Reach.theirs(vb, part, to_me, vb._scale / va._scale))
				for w: Array in vb._collide.weapons(vb): others.append([to_me * (w[0] as Vector3), to_me * (w[1] as Vector3), w[2] * vb._scale / va._scale, "weapon"])
				got.append(Reach.nearest(Reach.strikers(va, A.moves[mid].limb), others, "", {})[0] * va._scale * 100.0)
			line += "  %s %.0f/%.0f" % [mid, got[0], got[1]]
		print("%-8s guard to blow, cm, off/on:%s" % [id, line])
	Core.toggles.anim_reach = true; Core.toggles.anim_ragdoll = true

# ---- (c) the ragdoll in numbers -------------------------------------------------------------------------------------------

const TRACK := ["hips", "chest", "head", "handL", "handR", "footL", "footR", "foreArmL", "foreArmR", "shinL", "shinR"]

var trace: Array = []            # per frame: { at: joints in body space, ground: lowest below ground cm, root: pelvis-root cm, clip, mode }

func sample(i: int) -> void:
	var v = views()[i]
	var at := []
	for n: String in TRACK: at.append((v._p[v._bone[n]] as Vector3) * v._scale)
	var under := 0.0
	var xf: Transform3D = v._body.global_transform
	for n: String in ["head", "handL", "handR", "footL", "footR"]:
		var w: Vector3 = xf * (v._p[v._bone[n]] as Vector3)
		under = minf(under, w.y - Core.ground(w.x, w.z))
	var pel: Vector3 = v.get_point("pelvis")
	var mode: int = 0
	if v._ragdoll != null and Core.toggles.anim_ragdoll: mode = v._ragdoll.mode if v._ragdoll.mode != 0 else (1 if v._ragdoll._sprung else 0)
	var gives := 0.0
	if mode == 1: gives = v._ragdoll.give
	elif mode == 2:
		for k in 16: gives = maxf(gives, v._ragdoll._x[k].distance_to(v._ragdoll._t[k]) * 100.0)
	trace.append({ gives = gives, at = at, under = -under * 100.0, root = Vector2(pel.x - v.global_position.x, pel.z - v.global_position.z).length() * 100.0, clip = v._clip_name, mode = mode, frozen = v.time_scale == 0.0 })

## Largest joint step between two frames, cm relative to the body, over frames from..to; where it was.
func fastest(from: int, to: int) -> Array:
	var best := [0.0, "", 0]
	for f in range(maxi(1, from), mini(trace.size(), to)):
		for j in TRACK.size():
			var step: float = (trace[f].at[j] as Vector3).distance_to(trace[f - 1].at[j]) * 100.0
			if step > best[0]: best = [step, TRACK[j], f]
	return best

## One knockdown story on the victim (player 2), returns the trace.
func story(kind: String, frames := 150, shots: Array = []) -> void:
	if g.state.phase != "fight" or g._flow.step != "fight": await g_restart()
	await place(1.2, 9.9 if kind == "wall" else 0.0)
	if Core.mod.has("dirt"): Core.mod.dirt.reset()
	_shots.clear()
	Core.toggles.motion_blur = false; Core.toggles.taa = false; Core.toggles.screen_fx = false
	_aim(true)
	trace.clear()
	var crater := func():
		if Core.mod.has("dirt"): Core.mod.dirt.impulse({ type = "crater", pos = Vector3(B.x + 0.7 * A.facing, 0, 0), radius = 1.1, depth = 0.3, strength = 1.0 })
	match kind:
		"light": attack("jab")
		"heavy": attack("heavy")
		"block": B.pad().hold("guard"); attack("heavy")
		"throw": attack("throw")
		"launch": crater.call(); attack("uppercut")
		"sweep": attack("sweep")
		"wall": attack("uppercut")
		"ko": B.hp = 1.0; attack("heavy")
		"air": attack("uppercut")
		"juggle": attack("uppercut")
	for f in frames:
		if kind == "wall" and f == 20: B.vx = A.facing * 9.0
		if kind == "air" and f == 34: B.pad().press("light")
		if kind == "juggle":
			if f == 34: B.pad().press("light")
			if f == 40: views()[1].impulse(Vector3(A.facing, 0.3, 0), 0.6)          # struck again during the hand-over
		if not shots.is_empty(): _aim(false)
		if f in shots: await _shoot()
		else: await lab.step(1)
		sample(1)

func _ragdolls() -> void:
	var ids: PackedStringArray = _env("PHYS_IDS", "raiken,enma,jackpot").split(",", false)
	for id: String in ids:
		await pair("raiken" if id != "raiken" else "kuroha", id)
		for kind: String in _env("PHYS_MOVES", "light,heavy,throw,launch,sweep,wall,ko,air").split(",", false):
			var rows := []
			for on in [false, true]:
				Core.toggles.anim_ragdoll = on
				await story(kind)
				var under := 0.0; var root := 0.0; var modes := {}; var give := 0.0; var curve := ""
				for f in range(0, trace.size(), 6): curve += "%.0f " % trace[f].gives
				for t: Dictionary in trace: give = maxf(give, t.gives)
				if on: print("         %s %s gives (cm, every 6th frame): %s max %.0f" % [id, kind, curve, give])
				for t: Dictionary in trace:
					under = maxf(under, t.under); root = maxf(root, t.root); modes[t.mode] = true
				# into the ragdoll: the first frames of a new mode; back to the clip: from the frame it is left
				var into := []; var out := []
				var all := fastest(1, trace.size())
				for f in range(1, trace.size()):
					var was: int = trace[f - 1].mode; var now: int = trace[f].mode
					if now == 2 and was != 2 or now == 1 and was == 0: into.append(fastest(f, f + 4))
					if was == 2 and now != 2: out.append(fastest(f, f + 36))
				into.sort_custom(func(a, b): return a[0] > b[0]); out.sort_custom(func(a, b): return a[0] > b[0])
				var line := "max step %.0f cm (%s f%d %s)" % [all[0], all[1], all[2], trace[all[2]].clip]
				if not into.is_empty(): line += ", into %.0f (%s)" % [into[0][0], into[0][1]]
				if not out.is_empty(): line += ", back %.0f (%s)" % [out[0][0], out[0][1]]
				rows.append("%s: %s, under ground %.1f cm, pelvis from root %.0f cm" % ["on " if on else "off", line, under, root])
			print("%-8s %-7s %s | %s" % [id, kind, rows[0], rows[1]])
			if _env("PHYS_TRACE", "") != "":
				for f in range(17, mini(30, trace.size())):
					var steps := ""
					for n: String in ["handL", "handR", "head", "hips", "footL"]:
						var j := TRACK.find(n)
						steps += " %s %.0f" % [n, (trace[f].at[j] as Vector3).distance_to(trace[f - 1].at[j]) * 100.0]
					print("   f", f, " ", trace[f].clip, " frozen ", trace[f].frozen, steps)
	Core.toggles.anim_ragdoll = true

# ---- round reset, 120 Hz, ultimates --------------------------------------------------------------------------------------

func _state(i: int) -> String:
	var v = views()[i]
	var head: Vector3 = v.get_point("head")
	return "%s ragdoll mode %d sprung %s reach %.2f, head %.2f m above the ground" % [v._clip_name, v._ragdoll.mode, v._ragdoll._sprung, v._reach.weight, head.y - Core.ground(head.x, head.z)]

func _resets() -> void:
	await pair("raiken", "enma")
	await story("sweep", 40)
	print("lying:           ", _state(1))
	g.skip_intro(); g._ai_on = [false, false]
	await lab.step(1); print("1 frame after:   ", _state(1))
	await lab.step(10); print("11 frames after: ", _state(1))
	# the same knockdown story, and a flinch, at 120 frames a second
	for hz in [60, 120]:
		Core.fixed_dt = 1.0 / hz
		for kind: String in ["heavy", "sweep", "wall"]:
			await story(kind, int(150 * hz / 60.0))
			var worst := fastest(1, trace.size()); var under := 0.0; var root := 0.0
			for t: Dictionary in trace: under = maxf(under, t.under); root = maxf(root, t.root)
			print("%3d Hz %-6s largest joint step %.0f cm per 1/60 s (%s, %s), under ground %.1f cm, pelvis from root %.0f cm, ends: %s" % [hz, kind, worst[0] * hz / 60.0, worst[1], trace[worst[2]].clip, under, root, _state(1)])
	Core.fixed_dt = 1.0 / 60.0

func _ults() -> void:
	for id: String in ["hitman", "hisame", "jackpot"]:
		await pair(id, "raiken")
		for on in [false, true]:
			Core.toggles.anim_ragdoll = on; Core.toggles.anim_reach = on
			await place(2.0)
			A.meter = 3.0
			A.pad().press("ultimate")
			trace.clear()
			var other: Array = []
			var loose := 0
			var seen := false
			for f in 600:
				await lab.step(1)
				sample(0); other.append(null)
				var keep: Dictionary = trace.pop_back()
				sample(1); var b: Dictionary = trace.pop_back()
				trace.append(keep); other[-1] = b
				if g.sim.cine != null: seen = true
				if g.sim.cine != null and views()[1]._ragdoll.mode == 2: loose += 1
				if seen and g.sim.cine == null and f > 60: break
			await lab.step(150)
			var a_worst := fastest(1, trace.size())
			var mine := trace.duplicate(); trace = other
			var v_worst := fastest(1, trace.size()); var under := 0.0
			for t: Dictionary in trace + mine: under = maxf(under, t.under)
			trace = mine
			print("%-7s ultimate, layers %s: ran %s, largest step attacker %.0f victim %.0f cm/frame, under ground %.1f cm, loose ragdoll frames in the scene %d; 150 frames after: %s | %s" % [id, "on " if on else "off", seen, a_worst[0], v_worst[0], under, loose, _state(0), _state(1)])
			await g_restart()

# ---- the double ultimate, and the same input twice -----------------------------------------------------------------------

func _cine() -> void:
	for ids: Array in [["raiken", "enma"], ["gozan", "jackpot"], ["seiran", "hitman"]]:
		await pair(ids[0], ids[1])
		for on in [false, true]:
			Core.toggles.anim_ragdoll = on; Core.toggles.anim_reach = on
			await place(3.0)
			A.meter = 3.0; B.meter = 3.0
			A.pad().press("ultimate")
			await lab.step(6)
			B.pad().press("ultimate")
			var worst := 0.0; var sum := 0.0; var n := 0; var free := 0; var parts := {}
			for f in 900:
				await lab.step(1)
				if g.sim.cine == null and f > 60: break
				for v in views():
					if v._ragdoll.mode == 2: free += 1
				if views()[0]._clip_name == "dualLock":
					var d := overlap_between("")
					worst = maxf(worst, d); sum += d; n += 1
			print("%s v %s layers %s: dualLock %d frames, deepest overlap %.1f cm, mean %.1f cm; frames of loose ragdoll during the scene: %d" % [ids[0], ids[1], "on " if on else "off", n, worst * 100.0, sum / maxf(1, n) * 100.0, free])
			await g_restart()

func _same() -> void:
	await pair("raiken", "enma")
	# (the clips breathe and sway on the view's own clock, so each run starts from freshly built figures)
	for on in [false, true]:
		Core.toggles.anim_ragdoll = on; Core.toggles.anim_reach = on
		var runs := []
		for k in 2:
			await g_restart()
			for v in views(): v.build(v.index, v.id); v.threaded = false
			await story("sweep", 110)
			runs.append(trace.duplicate())
		var most := 0.0
		for f in mini(runs[0].size(), runs[1].size()):
			for j in TRACK.size(): most = maxf(most, (runs[0][f].at[j] as Vector3).distance_to(runs[1][f].at[j]))
		print("same buttons twice, layers %s: largest difference %.3f cm over %d frames" % ["on" if on else "off", most * 100.0, runs[0].size()])
	# the solver alone, fed exactly the same poses and the same blow twice
	var v = views()[1]
	v.time_scale = 1.0
	var d0: Array = v._d.duplicate(); var p0: PackedVector3Array = v._p.duplicate()
	var outs := []
	for k in 2:
		var doll = load("res://fighters/anim/ragdoll.gd").new()
		doll.setup(v)
		var out := PackedVector3Array()
		var clip: String = v._clip_name
		doll.hit(v.get_point("chest"), Vector3(1, 0.5, 0), 0.7)
		for f in 120:
			v._d = d0.duplicate(); v._p = p0.duplicate()
			v._clip_name = "launch" if f < 80 else clip
			doll.apply(v, 1.0 / 60.0)
			out.append_array(v._p)
		v._clip_name = clip
		outs.append(out)
	var worst := 0.0
	for i in outs[0].size(): worst = maxf(worst, (outs[0][i] as Vector3).distance_to(outs[1][i]))
	print("the solver alone, same poses and blow twice: largest difference %.6f cm" % (worst * 100.0))

# ---- (e) CPU ------------------------------------------------------------------------------------------------------------

## Calls the layers again and times them, on the pose of the frame, then puts the pose back. "floor" is the floor and weapon
## pass that collide.gd runs for a thrown body. A fixed piece of busy work is timed beside them: when it spikes too, the
## machine did, not us.
func _cpu() -> Variant:
	await pair(_env("PHYS_A", "raiken"), _env("PHYS_B", "enma"))
	const STEPS := ["reach", "ragdoll", "floor"]
	var times := { reach = [], ragdoll = [], floor = [], all = [], control = [] }
	var active := { reach = [], ragdoll = [], floor = [] }
	var worst := { us = 0.0 }
	for round_k in 6:
		for kind: String in ["jab", "heavy", "throw", "launch", "sweep", "block"]:
			await place(1.2)
			events.clear()
			if kind == "block": B.pad().hold("guard")
			attack("heavy" if kind == "block" else ("uppercut" if kind == "launch" else kind))
			for f in 90:
				await lab.step(1)
				var total := 0.0
				for name: String in STEPS:
					var us := 0.0
					var busy := false
					for v in views():
						var layer = v._ragdoll if name != "reach" else v._reach
						var d: Array = v._d.duplicate(); var p: PackedVector3Array = v._p.duplicate()
						var hips: Vector3 = v._hips
						var keep := _save(layer)
						var t0 := Time.get_ticks_usec()
						if name != "floor": layer.apply(v, 1.0 / 60.0)
						elif layer.mode != 0: layer.floor_ends(v); v._collide.clear_weapons(v)
						var one := float(Time.get_ticks_usec() - t0)
						us += one
						var working: bool = layer.weight > 0.01 or layer._guard > 0.01 or layer._grab > 0.01 if name == "reach" else (layer.mode != 0 or name == "ragdoll" and layer._sprung)
						busy = busy or working
						if one > worst.us: worst = { us = one, step = name, move = kind, frame = f, id = v.id, mode = v._ragdoll.mode, clip = v._clip_name, round = round_k }
						_load(layer, keep)
						v._d = d; v._p = p; v._hips = hips
					times[name].append(us / 1000.0); total += us
					if busy: active[name].append(us / 1000.0)
				times.all.append(total / 1000.0)
				var c0 := Time.get_ticks_usec()
				var x := 0.0
				for n in 3000: x += sin(n * 0.01)
				times.control.append((Time.get_ticks_usec() - c0) / 1000.0)
	var out := []
	var line := func(a: Array) -> String:
		if a.is_empty(): return "none"
		a.sort()
		return "lowest %.3f  median %.3f  p99 %.3f  max %.3f ms (%d frames)" % [a[0], a[a.size() / 2], a[a.size() * 99 / 100], a[-1], a.size()]
	for name: String in STEPS:
		out.append("%-8s both fighters, all frames: %s" % [name, line.call(times[name])])
		out.append("%-8s both fighters, while working: %s" % [name, line.call(active[name])])
	out.append("together, all frames: " + line.call(times.all))
	out.append("control (fixed busy work), all frames: " + line.call(times.control))
	out.append("largest single call: %.3f ms in %s, %s frame %d round %d, %s (%s, ragdoll mode %d)" % [worst.us / 1000.0, worst.step, worst.move, worst.frame, worst.round, worst.id, worst.clip, worst.mode])
	print("\n".join(PackedStringArray(out)))
	return null

## One launch and its landing, many times over: the lowest time of each frame is what the work costs (the rest is the
## machine), so the dearest of those lows is the step that is really heavy.
func _prof() -> void:
	await pair("raiken", _env("PHYS_B", "enma"))
	var low := []
	var high := []
	var what := []
	for rep in 8:
		await place(1.2)
		attack("uppercut")
		var v = views()[1]
		for f in 80:
			await lab.step(1)
			var doll = v._ragdoll
			var d: Array = v._d.duplicate(); var p: PackedVector3Array = v._p.duplicate(); var hips: Vector3 = v._hips
			var keep := _save(doll)
			var t0 := Time.get_ticks_usec()
			doll.apply(v, 1.0 / 60.0)
			var us := Time.get_ticks_usec() - t0
			var mode: int = doll.mode
			_load(doll, keep)
			v._d = d; v._p = p; v._hips = hips
			if rep == 0: low.append(us); high.append(us); what.append("%s mode %d" % [v._clip_name, mode])
			else: low[f] = mini(low[f], us); high[f] = maxi(high[f], us)
	var at := 0
	var entry := 0
	for f in low.size():
		if low[f] > low[at]: at = f
	for f in range(1, low.size()):
		if what[f].ends_with("mode 2") and not what[f - 1].ends_with("mode 2"): entry = f
	var sorted := low.duplicate(); sorted.sort()
	print("ragdoll.apply, ENMA launched, best of 8 per frame: median %.3f ms, dearest %.3f ms (frame %d, %s), entry frame %d %.3f ms; worst seen any time %.3f ms" % [sorted[sorted.size() / 2] / 1000.0, low[at] / 1000.0, at, what[at], entry, low[entry] / 1000.0, high.max() / 1000.0])

## A blocked light and a blocked heavy from the fight camera, layers off above on (.snaps/phys-push-<who>.png), and how far
## the guard, the head and the rear foot are driven back by the block.
func _push() -> void:
	Core.toggles.motion_blur = false; Core.toggles.taa = false; Core.toggles.screen_fx = false
	for id: String in _env("PHYS_IDS", "raiken,enma,jackpot").split(",", false):
		await pair("kuroha" if id == "raiken" else "raiken", id)
		var out := Image.create(360 * 6, 360 * 4, false, Image.FORMAT_RGB8)
		var row := 0
		for mid: String in ["jab", "heavy"]:
			var tracks := []
			for on in 2:
				Core.toggles.anim_ragdoll = on == 1; Core.toggles.anim_reach = on == 1
				await place(1.45, 0.0, 70)
				g.cam_preset = null; g.director.fresh = true
				B.pad().hold("guard")
				attack(mid)
				if await until("block", 45) < 0: break
				var v = views()[1]
				var track := []
				var k := 0
				for f in 30:
					if f in [0, 6, 9, 12, 16, 24]:
						var img: Image = await lab.image()
						var side := int(img.get_height() * 0.72)
						var at: Vector2 = Core.camera.unproject_position(v.get_point("chest")) * (img.get_width() / float(Core.size.x))
						var x := clampi(int(img.get_width() * 0.5) - side / 2, 0, img.get_width() - side)
						img = img.get_region(Rect2i(x, img.get_height() - side, side, side))
						img.resize(360, 360, Image.INTERPOLATE_LANCZOS)
						out.blit_rect(img, Rect2i(0, 0, 360, 360), Vector2i(k * 360, (row * 2 + on) * 360)); k += 1
					else: await lab.step(1)
					var rear := "footL" if (v.get_point("footL").x - v.get_point("footR").x) * v.facing < 0.0 else "footR"
					track.append({ hand = (v.get_point("handL") + v.get_point("handR")) * 0.5, head = v.get_point("head"), foot = v.get_point(rear), root = v.global_position.x, facing = v.facing })
				tracks.append(track)
			if tracks.size() == 2:
				var most := { hand = 0.0, head = 0.0, foot = 0.0 }
				for f in 30:
					for key in most: most[key] = maxf(most[key], -((tracks[1][f][key].x - tracks[1][f].root) - (tracks[0][f][key].x - tracks[0][f].root)) * tracks[1][f].facing * 100.0)
				print("%-8s blocked %-6s driven back beyond the clip: guard %.0f cm, head %.0f cm, rear foot %.0f cm" % [id, mid, most.hand, most.head, most.foot])
			row += 1
		out.save_png("res://.snaps/phys-push-%s.png" % id)
		print("wrote .snaps/phys-push-%s.png" % id)
	Core.toggles.anim_ragdoll = true; Core.toggles.anim_reach = true

## The ultimates through the game's own camera: ten moments, layers off above on (.snaps/phys-ult-<who>.png).
func _ultpics() -> void:
	for id: String in _env("PHYS_IDS", "hitman,hisame,jackpot").split(",", false):
		await pair(id, "raiken")
		var out := Image.create(480 * 6, 270 * 8, false, Image.FORMAT_RGB8)
		for on in 2:
			Core.toggles.anim_ragdoll = on == 1; Core.toggles.anim_reach = on == 1
			await place(2.0, 0.0, 60)
			g.cam_preset = null; g.director.fresh = true
			A.meter = 3.0
			A.pad().press("ultimate")
			var k := 0
			for f in 520:
				if f % 22 == 14 and k < 24:
					var img: Image = await lab.image()
					img.resize(480, 270, Image.INTERPOLATE_LANCZOS)
					out.blit_rect(img, Rect2i(0, 0, 480, 270), Vector2i(k % 6 * 480, (on * 4 + k / 6) * 270)); k += 1
				else: await lab.step(1)
			await g_restart()
		out.save_png("res://.snaps/phys-ult-%s.png" % id)
		print("wrote .snaps/phys-ult-%s.png" % id)
	Core.toggles.anim_ragdoll = true; Core.toggles.anim_reach = true

## The gap at the hit of an air move with the attacker held at this height; [off, on] cm, or [] when the rules miss.
func _air_at(mid: String, height: float) -> Array:
	var got := []
	for on in [false, true]:
		Core.toggles.anim_reach = on
		await place(1.3, 0.0, 30)
		A.y = height; A.py = height; A.vy = 0.0; A.go("air")
		A.start_move(mid)
		views()[0]._fresh_clip = false
		var hit := false
		for f in 40:
			A.y = height; A.py = height; A.vy = 0.0
			await lab.step(1)
			for e: Array in events:
				if e[0] == "hit": hit = true
			if hit: break
		if not hit: return []
		for f in 2:
			A.y = height; A.py = height; A.vy = 0.0
			await lab.step(1)
		got.append(Reach.gap(views()[0], views()[1], A.moves[mid].limb) * 100.0)
	return got

func _air() -> void:
	var ids: PackedStringArray = _env("PHYS_IDS", ",".join(PackedStringArray(Roster.IDS))).split(",", false)
	for foe: String in _env("PHYS_FOES", "raiken,jackpot").split(",", false):
		print("air moves against a standing %s, gap cm reach off/on at attacker heights 0.6, 1.2 and the highest the rules hit (m); 'bottom' = box bottom (roster STRIKES box[1], before yscale) that would leave at most 10 cm" % foe)
		for id: String in ids:
			if id == foe: continue
			await pair(id, foe)
			var line := ""
			for mid: String in _env("PHYS_MOVES", "airPunch,airKick,airSpike").split(",", false):
				var box: Array = A.moves[mid].box if A != null else g.sim.fighters[0].moves[mid].box
				var tall: float = g.sim.fighters[1].c.height
				var highest: float = tall - box[1] - 0.02
				var parts := []
				var last := []
				for h: float in [0.6, 1.2, highest]:
					var got := await _air_at(mid, h)
					parts.append("miss" if got.is_empty() else "%.0f/%.0f" % [got[0], got[1]])
					last = got
				line += "  %s(%s) %s %s %s@%.2f" % [mid, str(A.moves[mid].limb).replace("weapon", "wpn"), parts[0], parts[1], parts[2], highest]
				if not last.is_empty() and last[1] > 10.0:
					# the highest height that still arrives, by halving
					var low := 0.6; var high: float = highest
					for turn in 5:
						var mid_h: float = (low + high) * 0.5
						var got := await _air_at(mid, mid_h)
						if not got.is_empty() and got[1] <= 10.0: low = mid_h
						else: high = mid_h
					var ys: float = g.sim.fighters[0].c.yscale
					line += " [ok to %.2f m: bottom %.2f]" % [low, (tall - low) / ys]
			print("%-8s%s" % [id, line])
	Core.toggles.anim_reach = true

static func _save(layer: RefCounted) -> Dictionary:
	var out := {}
	for p: Dictionary in layer.get_script().get_script_property_list():
		var value: Variant = layer.get(p.name)
		if value is Array or value is Dictionary: value = value.duplicate(true)
		out[p.name] = value
	return out

static func _load(layer: RefCounted, from: Dictionary) -> void:
	for k: String in from:
		if k != "": layer.set(k, from[k])
