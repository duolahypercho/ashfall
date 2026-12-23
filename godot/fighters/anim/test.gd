extends RefCounted
## Checks of the fighter module:   python3 tools/lab.py "only=fighters size=640x360" @fighters/anim/test.gd
## Strike timing, full extension, feet on the ground and not sliding, mirroring, bone lengths, blends, cloth, CPU time.

const DT := 1.0 / 60.0
const Roster := preload("res://game/roster.gd")
const DUMMY := "res://fighters/anim/cloth_dummy.glb"
const HEAVY := "res://fighters/anim/cloth_dummy40.glb"       # 40 chains, `tie` and `stiff` extras
const RAIKEN := "res://fighters/models/raiken/raiken.glb"

var lab: Node
var v

func run(l) -> void:
	lab = l
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(30, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	v = Core.mod.fighters.views[0]
	await lab.step(2)
	for w in Core.mod.fighters.views: w.threaded = false       # the checks want this frame's points
	_timing()
	_ground()
	_sliding()
	_mirror()
	_lengths()
	_blends()
	_planted()
	_cloth()
	_face()
	_cpu()

## Everything here runs on the mannequin unless a model is given: a finished character in fighters/models must not change it.
func _use(id: String, model: PackedScene = null) -> void:
	v.position = Vector3.ZERO; v.facing = 1.0; v.time_scale = 1.0
	v.build(0, id, model if model else v.Library.shared().scene, model != null)
	v.look_at_point(null)
	_still(10)

func _still(n: int, vx := 0.0, grounded := true) -> void:
	for i in n:
		v.set_locomotion({ vx = vx, grounded = grounded })
		v.decay(DT); v.step(DT, DT)

func _bone_at(name: String) -> Vector3:
	var sk: Skeleton3D = v._skel
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(name)).origin

## The strike pose arrives exactly on the move's startup frame, for every fighter's real frame data.
func _timing() -> void:
	var worst := 0.0
	var lowest := 1.0; var lowest_at := ""
	for id: String in Roster.IDS:
		_use(id)
		var moves: Dictionary = Roster.moves_of(id)
		for mid: String in moves:
			var m: Dictionary = moves[mid]
			if v._lib.find(id, m.clip) == null: continue          # not written yet
			v.play("idle", { fade = 0.0, restart = true }); _still(4)
			v.play(m.clip, { restart = true, fade = 0.04, startup = m.startup / 60.0, active = m.active / 60.0, recovery = m.recovery / 60.0 })
			for i in m.startup + 1: _still(1, 0.0, not m.air)
			var c: Dictionary = v.clip_state()
			var want: float = v._clip.strike
			worst = maxf(worst, absf(c.time - want))
			lab.check(absf(c.time - want) < 0.009, "%s %s (%s): strike at %.3f s, clip is at %.3f s" % [id, mid, c.key, want, c.time])
			var limb: Variant = v._clip.limb
			var ratio := -1.0
			if limb != null and (limb as String).begins_with("hand") and mid in ["jab", "cross", "heavy", "uppercut", "airPunch"]:
				var s: String = (limb as String).right(1)
				var a := _bone_at("upperArm" + s); var b := _bone_at("foreArm" + s); var h := _bone_at("hand" + s)
				ratio = a.distance_to(h) / (a.distance_to(b) + b.distance_to(h))
			elif limb != null and (limb as String).begins_with("foot") and mid in ["roundhouse", "airKick"]:
				var s: String = (limb as String).right(1)
				var a := _bone_at("thigh" + s); var b := _bone_at("shin" + s); var h := _bone_at("foot" + s)
				ratio = a.distance_to(h) / (a.distance_to(b) + b.distance_to(h))
			if ratio >= 0.0:
				if ratio < lowest: lowest = ratio; lowest_at = "%s %s" % [id, mid]
				lab.check(ratio > 0.93, "%s %s: limb only %.0f %% extended at the hit" % [id, mid, ratio * 100.0])
	print("timing: worst strike error %.4f s over 10 fighters x %d moves; least extended striking limb %.1f %% (%s)" % [worst, Roster.moves_of("raiken").size(), lowest * 100.0, lowest_at])

func _ground() -> void:
	var lo := 9.0; var hi := -9.0
	for id: String in Roster.IDS:
		_use(id)
		for clip in ["idle", "block", "crouch", "charge", "walkF"]:
			v.play(clip, { restart = true, fade = 0.1 })
			for i in 90:
				_still(1, 0.0)
				if i < 30: continue
				for k in 2:
					if v.planted[k]:
						var p: Vector3 = v.get_point("toeL" if k == 0 else "toeR")
						var y: float = (p.y - Core.ground(p.x, p.z)) / v._scale
						lo = minf(lo, y); hi = maxf(hi, y)
						lab.check(y > -0.03 and y < 0.11, "%s %s: planted toe at %.3f m" % [id, clip, y])
	print("ground: planted toe joints %.3f to %.3f m above the ground (1.80 m build; the joint sits 0.03 m above the sole)" % [lo, hi])

func _sliding() -> void:
	var worst := 0.0; var frames := 0
	for id: String in Roster.IDS:
		_use(id)
		for dir in [1.0, -1.0]:
			var c: Dictionary = Roster.CHARACTERS[id]
			var speed: float = c.walk_f if dir > 0.0 else -c.walk_b
			v.position = Vector3.ZERO
			v.play("walkF" if dir > 0.0 else "walkB", { restart = true, fade = 0.0 })
			var was := [null, null]
			for i in 80:
				v.position.x += speed * DT
				_still(1, speed)
				for k in 2:
					var p := _bone_at("toeL" if k == 0 else "toeR")
					if i > 15 and v.planted[k] and was[k] != null:
						worst = maxf(worst, Vector2(p.x - was[k].x, p.z - was[k].z).length()); frames += 1
					was[k] = p if v.planted[k] else null
	lab.check(worst < 0.01, "a planted foot moved %.3f m in one frame while walking" % worst)
	lab.check(frames > 400, "feet were hardly ever planted while walking (%d frames)" % frames)
	print("sliding: planted feet move at most %.4f m per frame over %d planted frames" % [worst, frames])

func _mirror() -> void:
	var worst := 0.0
	for id in ["raiken", "hisame", "jackpot"]:
		var shots := []
		for facing in [1.0, -1.0]:
			_use(id)
			v.facing = facing
			v._collide.off = true          # this checks the mirroring; the collision pass works in body space, and its held corrections depend on history
			v.position.y = 1.0          # clear of the ground, which is not the same on both sides
			v.play("idle", { fade = 0.0, restart = true }); _still(30, 0.0, false)
			v._clock = 0.0
			v.play("jab", { restart = true, fade = 0.0, startup = 0.1, active = 0.1, recovery = 0.2 })
			_still(7, 0.0, false)
			shots.append(v._points.duplicate())
		for n: String in shots[0]:
			var a: Vector3 = shots[0][n]; var b: Vector3 = shots[1][n]
			var err := Vector3(a.x + b.x, a.y - b.y, a.z - b.z).length()
			worst = maxf(worst, err)
			lab.check(err < 0.02, "%s: point %s is not mirrored (%.3f m)" % [id, n, err])
		for s in shots:
			lab.check((s.shoulderR as Vector3).z > (s.shoulderL as Vector3).z - 0.05, "%s: side R is not the camera side" % id)
	print("mirror: worst error %.4f m" % worst)

func _lengths() -> void:
	var worst := 0.0
	var models := [null, load(DUMMY)]
	if ResourceLoader.exists(RAIKEN): models.append(load(RAIKEN))
	for model in models:
		_use("raiken", model)
		var sk: Skeleton3D = v._skel
		for clip: String in v._lib.clips:
			if clip.contains("/"): continue
			v.play(clip, { restart = true, fade = 0.08 })
			for i in 6:
				_still(11)
				for b in sk.get_bone_count():
					var p := sk.get_bone_parent(b)
					if p < 0 or sk.get_bone_name(b) == "hips" or sk.get_bone_name(b).begins_with("face_"): continue      # faces move on purpose
					var now := sk.get_bone_global_pose(b).origin.distance_to(sk.get_bone_global_pose(p).origin)
					var rest := sk.get_bone_global_rest(b).origin.distance_to(sk.get_bone_global_rest(p).origin)
					worst = maxf(worst, absf(now - rest))
	lab.check(worst < 0.002, "a bone changed length by %.4f m" % worst)
	print("lengths: worst change %.5f m over all shared clips on %d skeletons" % [worst, models.size()])

## Every clip in place: a locked ball of the foot stays put while heels turn and weight moves.
func _planted() -> void:
	var worst := 0.0; var what := ""
	_use("raiken")
	for clip: String in v._lib.clips:
		if clip.contains("/"): continue
		var c = v._lib.clips[clip]
		if c.cycle > 0.0: continue
		v.play("idle", { fade = 0.0, restart = true }); _still(10)
		v.play(clip, { restart = true })
		var was := [null, null]
		for i in mini(90, int(c.dur * 60.0)):
			_still(1)
			for k in 2:
				var p := _bone_at("toeL" if k == 0 else "toeR")
				if v.planted[k] and was[k] != null:
					var d := Vector2(p.x - was[k].x, p.z - was[k].z).length()
					if d > worst: worst = d; what = "%s frame %d" % [clip, i]
				was[k] = p if v.planted[k] else null
	lab.check(worst < 0.01, "a planted foot slid %.4f m (%s)" % [worst, what])
	print("planted: in all shared clips a locked foot moves at most %.4f m per frame (%s)" % [worst, what])

## No popping: the first two frames of a transition move nothing further than a fast strike would.
func _blends() -> void:
	_use("raiken")
	var worst := 0.0; var what := ""
	for pair in [["idle", "block"], ["block", "idle"], ["idle", "crouch"], ["run", "idle"], ["walkF", "walkB"], ["knockdown", "getup"], ["fall", "land"], ["launch", "knockdown"], ["heavy", "idle"], ["charge", "idle"], ["jab", "cross"], ["idle", "hitHigh"]]:
		v.play(pair[0], { restart = true, fade = 0.0 }); _still(30)
		var before: Dictionary = v._points.duplicate()
		v.play(pair[1], { restart = true })
		_still(2)
		for n in ["head", "pelvis", "handL", "handR", "footL", "footR"]:
			var d: float = (v._points[n] as Vector3).distance_to(before[n])
			if (pair[1] as String).begins_with("hit"): d *= 0.75          # a blow is meant to snap: allowed to 0.6 m
			if d > worst: worst = d; what = "%s -> %s, %s" % [pair[0], pair[1], n]
	lab.check(worst < 0.45, "a blend jumps %.2f m on its first frame (%s)" % [worst, what])
	print("blends: largest move on the first frame of a transition %.3f m (%s)" % [worst, what])

func _cloth() -> void:
	var cases := [[load(DUMMY), 16, "scarfA5"]]
	if ResourceLoader.exists(RAIKEN): cases.append([load(RAIKEN), 26, ""])
	for case: Array in cases:
		_use("raiken", case[0])
		lab.check(v._cloth.count() == case[1], "cloth: %d chains found, %d expected" % [v._cloth.count(), case[1]])
		var scarf = null
		for c in v._cloth.chains:
			if c.kind == "scarf": scarf = c; break
		var tip := func() -> Vector3: return scarf.pos[scarf.pos.size() - 1] - v.global_position
		var rest: Vector3 = tip.call()
		v.play("run", { fade = 0.0 })
		var moved := 0.0
		for i in 60:
			v.position.x += 7.0 * DT
			_still(1, 7.0)
			moved = maxf(moved, rest.distance_to(tip.call()))
		lab.check(moved > 0.15, "cloth: the scarf does not react to running (%.3f m)" % moved)
		v.time_scale = 0.0
		var frozen: Array = v._cloth.chains.map(func(c): return c.pos.duplicate())
		_still(5)
		v.time_scale = 1.0
		for i in frozen.size(): lab.check(frozen[i] == v._cloth.chains[i].pos, "cloth: points moved during hitstop")
		Core.toggles.cloth = false
		v.play("idle", { fade = 0.0, restart = true }); _still(5)
		var sk: Skeleton3D = v._skel
		var off := 0.0
		for c in v._cloth.chains:
			for b: int in c.bones: off = maxf(off, sk.get_bone_pose_rotation(b).angle_to(sk.get_bone_rest(b).basis.get_rotation_quaternion()))
		lab.check(off < 0.01, "cloth: switched off, bones are not rigid (%.3f rad)" % off)
		Core.toggles.cloth = true
		# knees through the coat: deepest a skirt point sits inside a thigh while kicking and crouching
		var deep := 0.0; var nan := false; var where := ""
		for clip in ["idle", "roundhouse", "crouch", "axekick", "run", "sweep", "knockdown"]:
			v.position = Vector3.ZERO
			v.play(clip, { restart = true })
			for i in 45:
				_still(1)
				for c in v._cloth.chains:
					for x: Vector3 in c.pos: nan = nan or not x.is_finite() or x.distance_to(v.global_position) > 4.0
					if c.kind != "cloth": continue
					for j in range(1, c.bones.size()):          # where the bones really are
						for s in ["L", "R"]:
							var a: Vector3 = v.get_point("hip" + s); var b: Vector3 = v.get_point("knee" + s)
							var x := _bone_at(v._skel.get_bone_name(c.bones[j]))
							var t := (x - a).dot(b - a) / (b - a).length_squared()
							if t > 0.15 and t < 1.0 and 0.070 - x.distance_to(a.lerp(b, t)) > deep:
								deep = 0.070 - x.distance_to(a.lerp(b, t)); where = "%s %s frame %d" % [c.name, clip, i]
		lab.check(not nan, "cloth: a point flew off")
		# the coat roots sit on the hips, beside the thigh joint: a few centimetres of a 7 cm core are under the cloth there
		lab.check(deep < 0.065, "cloth: a coat point is %.3f m inside the thigh (%s)" % [deep, where])
		print("cloth (%d chains): scarf tip swings %.2f m when running; deepest coat point inside a 7 cm thigh %.3f m" % [v._cloth.count(), moved, maxf(0.0, deep)])

## Face bones: not swung by the cloth, jaw open on a shout, blinking at rest.
func _face() -> void:
	if not ResourceLoader.exists(RAIKEN): return
	_use("raiken", load(RAIKEN))
	var sk: Skeleton3D = v._skel
	for c in v._cloth.chains:
		for b: int in c.bones: lab.check(not sk.get_bone_name(b).begins_with("face_"), "face bone %s is in a cloth chain" % sk.get_bone_name(b))
	if v._face.bones.is_empty():
		print("face: raiken.glb has no face_ bones yet, nothing to check (and nothing broke)")
		return
	var shut := 0.0
	for i in 600:
		_still(1)
		if v._face.bones.has("lidL"):
			var b: int = v._face.bones.lidL
			shut = maxf(shut, sk.get_bone_rest(b).origin.distance_to(sk.get_bone_pose_position(b)))
	lab.check(not v._face.bones.has("lidL") or shut > 0.004, "face: no blink in 10 s")
	if v._face.bones.has("jaw"):
		var j: int = v._face.bones.jaw
		v.play("beamFire", { restart = true }); _still(30)
		var open := sk.get_bone_pose_rotation(j).angle_to(sk.get_bone_rest(j).basis.get_rotation_quaternion())
		lab.check(open > 0.15, "face: jaw closed while firing (%.2f rad)" % open)
	print("face: %d face bones driven, blink travel %.4f m" % [v._face.bones.size(), shut])

func _cpu() -> void:
	var kinds := [["mannequins", null], ["cloth dummies (16 chains)", load(DUMMY)], ["cloth dummies (40 chains)", load(HEAVY)]]
	_use("raiken", load(HEAVY))
	lab.check(v._cloth.count() == 40, "cloth: %d chains on the heavy dummy, 40 expected" % v._cloth.count())
	var said := 0
	var firm := 0.0
	for c in v._cloth.chains:
		if c.tie != "": said += 1
		if c.first == "hairL1": firm = c.pull
	lab.check(said == 2 + 7 + 24, "cloth: %d `tie` extras read, 33 expected" % said)
	lab.check(firm > 0.1, "cloth: the `stiff` extra was not read")
	print("extras: %d ties, stiff hair pull %.3f, %d links" % [said, firm, v._cloth._pairs.size()])
	if ResourceLoader.exists(RAIKEN): kinds.append(["raiken models (26 chains)", load(RAIKEN)])
	for kind: Array in kinds:
		for k in 2:
			var w = Core.mod.fighters.views[k]
			w.position = Vector3(k * 3.0, 0, 0)
			w.build(k, "raiken", kind[1] if kind[1] else w.Library.shared().scene, kind[1] != null)
			w.play("idle", { restart = true })
		var views: Array = Core.mod.fighters.views
		for threaded in [false, true]:
			var best := 9.9
			for w in views: w.threaded = threaded
			for pass_ in 4:
				var spent := 0.0
				for i in 100:
					var t0 := Time.get_ticks_usec()
					Core.mod.fighters.update(DT, DT)
					spent += Time.get_ticks_usec() - t0
					# the rest of a real frame: the worker finishes while the main thread does other things
					if threaded: OS.delay_usec(1500)
				best = minf(best, spent / 100000.0)
			for w in views: w.join(); w.threaded = false
			print("cpu: %.3f ms main thread per frame for two %s, cloth %s" % [best, kind[0], "on workers" if threaded else "on the main thread"])
