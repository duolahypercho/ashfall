extends RefCounted
## Numbers for everything that swings, per fighter: how still it stands, how long it takes to settle after a run stops, and
## what sticks out or floats when the body lies on the ground.
##   python3 tools/lab.py "only=fighters size=640x360" @fighters/anim/loose_test.gd
##   LOOSE_IDS=raiken,hisame   LOOSE_ALIVE=0 (the old behaviour)   LOOSE_CHAINS=1 (list the chains)

const DT := 1.0 / 60.0
const Roster := preload("res://game/roster.gd")
const Wind := preload("res://world/wind.gd")

var v
var _body := []

func run(lab) -> void:
	Wind._next = 1e9             # no gusts while measuring: the breeze alone
	Wind._born = Vector2(-99.0, -99.0)
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(30, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	v = Core.mod.fighters.views[0]
	v.threaded = false
	Core.mod.fighters.views[1].position = Vector3(30, 0, 0)
	v.other = null
	Core.toggles.anim_alive = OS.get_environment("LOOSE_ALIVE") != "0"
	var ids: Array = Array(OS.get_environment("LOOSE_IDS").split(",")) if OS.has_environment("LOOSE_IDS") else Roster.IDS.duplicate()
	for id: String in ids:
		_fresh(id)
		if v._cloth.count() == 0: continue
		var chains: Array = v._cloth.chains
		if OS.get_environment("LOOSE_CHAINS") == "1":
			var list := []
			for c in chains: list.append("%s:%s %.2f/%d%s" % [c.first, c.kind, c.long, c.bones.size(), " tie" if c.tie != "" else ""])
			print(id, " chains: ", ", ".join(PackedStringArray(list)))
		_step(240)
		var still := _measure(180)
		# run, then stop dead: how long until every tip is within 4 cm of where it would be had it never run (the stance goes on
		# moving by itself, so it is held against a twin that stood all along)
		var trail := _after(id, OS.get_environment("LOOSE_TWINS") != "1")          # LOOSE_TWINS=1: two that never ran, the noise floor
		var ran := _body
		var twin := _after(id, false)
		# the body itself after the stop: when head, hips and chest point as the twin's do again (3 degrees)
		var late := 0
		for i in trail.size():
			for k in 3:
				if rad_to_deg((ran[i][k] as Quaternion).angle_to(_body[i][k])) > 3.0: late = i
		chains = v._cloth.chains
		var worst := 0.0; var mean := 0.0; var who := ""; var swing := 0.0; var soft := 0.0; var soft_who := "-"
		for k in chains.size():
			var last := 0
			for i in trail.size():
				var off: Vector3 = trail[i][k] - twin[i][k]
				# (it may come to rest a little elsewhere, the other side of a fold: that is not still swinging)
				if off.distance_to((trail[149][k] as Vector3) - (twin[149][k] as Vector3)) > 0.04: last = i
				swing = maxf(swing, off.length())
			var t := last * DT
			mean += t
			if t > worst: worst = t; who = "%s (%s)" % [chains[k].first, chains[k].kind]
			if (chains[k].kind == "ribbon" or String(chains[k].first).contains("ear")) and t > soft: soft = t; soft_who = chains[k].first
		mean /= chains.size()
		# the same stop with the body held still from then on: the chains' own swing, nothing else moving
		_fresh(id)
		_step(240)
		v.play("run", { fade = 0.1, restart = true })
		for i in 90:
			v.set_locomotion({ vx = 5.0, vy = 0.0, grounded = true, crouch = false })
			v.position.x += 5.0 * DT
			v.step(DT, DT)
		chains = v._cloth.chains
		var held := []
		for i in 150:
			v._cloth.step(v, DT, v._xf, true)
			v._write(v._xf)
			held.append(chains.map(_tip))
		var alone := 0.0; var alone_who := "-"; var alone_soft := 0.0
		for k in chains.size():
			var last := 0
			for i in held.size():
				if (held[i][k] as Vector3).distance_to(held[149][k]) > 0.04: last = i
			if last * DT > alone: alone = last * DT; alone_who = chains[k].first
			if chains[k].kind == "ribbon" or String(chains[k].first).contains("ear"): alone_soft = maxf(alone_soft, last * DT)
		print("%s: chains alone settle in %.2f s (%s), ribbons and ears %.2f s" % [id, alone, alone_who, alone_soft])
		# lying on the back, long after: what stands up off the body
		v.position = Vector3.ZERO
		v.play("knockdown", { fade = 0.1, restart = true })
		_step(180)
		var up := 0.0; var upper := ""; var low := 1e9
		var sk: Skeleton3D = v._skel
		var floor_y: float = v._base_y
		for c in chains:
			if c.long < 0.2 or c.kind == "pants" or c.kind == "wing": continue
			var root: Vector3 = sk.global_transform * sk.get_bone_global_pose(c.bones[0]).origin
			var tip: Vector3 = _world_tip(c)
			low = minf(low, tip.y - floor_y)
			var rise := tip.y - root.y
			if rise > up: up = rise; upper = "%s (%s, %.2f m long)" % [c.first, c.kind, c.long]
		print("%s: idle %.3f m/s (%s), back-and-forth %.4f | stop: swing %.2f m, settles mean %.2f s, last %.2f s %s, ribbons and ears %.2f s %s | lying: highest tip %.2f m above its root %s, lowest %.2f" % [id + " (body itself %.2f s)" % (late * DT), still[0], still[1], still[2], swing, mean, worst, who, soft, soft_who, up, upper, low])

## 2.5 s of tips from the moment of the stop (or, without the run, from the same moment of an untroubled stance).
func _after(id: String, ran: bool) -> Array:
	_fresh(id)
	_step(240)
	if ran:
		v.play("run", { fade = 0.1, restart = true })
		for i in 90:
			v.set_locomotion({ vx = 5.0, vy = 0.0, grounded = true, crouch = false })
			v.position.x += 5.0 * DT
			v.step(DT, DT)
	else: _step(90)
	v.play("idle", { fade = 0.12, restart = true })
	var trail := []
	_body = []
	for i in 150:
		_step(1)
		trail.append(v._cloth.chains.map(_tip))
		_body.append([v._d[v._bone.head], v._d[v._bone.hips], v._d[v._bone.chest]])
	return trail

func _fresh(id: String) -> void:
	v.position = Vector3.ZERO; v.facing = 1.0
	v.build(0, id)
	v.other = null
	v.play("idle", { fade = 0.0, restart = true })

func _step(n: int) -> void:
	for i in n:
		v.set_locomotion({ vx = 0.0, vy = 0.0, grounded = true, crouch = false })
		v.step(DT, DT)

func _world_tip(c) -> Vector3:
	var sk: Skeleton3D = v._skel
	return sk.global_transform * (sk.get_bone_global_pose(c.bones[c.bones.size() - 1]) * Vector3(0, -0.12, 0))

## In the anchor's own frame: a turning head is not a tremble.
func _tip(c) -> Vector3:
	var sk: Skeleton3D = v._skel
	return sk.get_bone_global_pose(c.anchor).affine_inverse() * (sk.get_bone_global_pose(c.bones[c.bones.size() - 1]) * Vector3(0, -0.12, 0))

## [fastest mean tip speed, its chain, most back-and-forth per second]
func _measure(frames: int) -> Array:
	var chains: Array = v._cloth.chains
	var was: Array = chains.map(_tip)
	var step: Array = []; step.resize(chains.size()); step.fill(Vector3.ZERO)
	var path := PackedFloat32Array(); path.resize(chains.size())
	var turns := PackedFloat32Array(); turns.resize(chains.size())
	for i in frames:
		_step(1)
		for k in chains.size():
			var now := _tip(chains[k])
			var d: Vector3 = now - (was[k] as Vector3)
			path[k] += d.length()
			if d.dot(step[k]) < 0.0: turns[k] += minf(d.length(), (step[k] as Vector3).length())
			step[k] = d; was[k] = now
	var worst := 0.0; var who := ""; var shake := 0.0
	for k in chains.size():
		var speed := path[k] / (frames * DT)
		if speed > worst: worst = speed; who = "%s %s" % [chains[k].first, chains[k].kind]
		shake = maxf(shake, turns[k] / (frames * DT))
	return [worst, who, shake]
