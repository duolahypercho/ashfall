extends RefCounted
## Every finished model in fighters/models: does it load, stand on the ground, keep its feet, and what has it got?
##   python3 tools/lab.py "only=fighters size=640x360" @fighters/anim/models_test.gd

const DT := 1.0 / 60.0
const Roster := preload("res://game/roster.gd")

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(30, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var v = Core.mod.fighters.views[0]
	v.threaded = false
	Core.mod.fighters.views[1].position = Vector3(30, 0, 0)
	for id: String in Roster.IDS:
		if not ResourceLoader.exists("res://fighters/models/%s/%s.glb" % [id, id]): continue
		v.position = Vector3.ZERO; v.facing = 1.0
		v.build(0, id)
		var slide := 0.0; var where := ""; var low := 9.0; var high := -9.0; var bad := false; var head_low := 9.0
		for clip in ["idle", "walkF", "jab", "heavy", "sig1", "hitHeavy", "knockdown", "win"]:
			# a winner is on their feet: get up from the knockdown before the win starts
			if clip == "win":
				v.play("idle", { fade = 0.0, restart = true })
				for i in 30: v.step(DT, DT)
			v.play(clip, { restart = true })
			var c = v._clip
			var was := [null, null]
			for i in mini(100, int(c.dur * 60.0) + 1):
				if c.cycle > 0.0: v.position.x += c.speed * v._scale * v._hip_ratio * DT
				v.set_locomotion({ vx = c.speed * v._scale * v._hip_ratio if c.cycle > 0.0 else 0.0, grounded = true })
				v.step(DT, DT)
				var sk: Skeleton3D = v._skel
				for k in 2:
					var t: Vector3 = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("toeL" if k == 0 else "toeR")).origin
					if v.planted[k]:
						var y: float = t.y - Core.ground(t.x, t.z)
						if clip == "idle": low = minf(low, y); high = maxf(high, y)
						if was[k] != null and Vector2(t.x - was[k].x, t.z - was[k].z).length() > slide:
							slide = Vector2(t.x - was[k].x, t.z - was[k].z).length(); where = "%s frame %d foot %d" % [clip, i, k]
					was[k] = t if v.planted[k] else null
				for n: String in v._points:
					var q: Vector3 = v._points[n]
					if not q.is_finite() or q.distance_to(v.global_position) > 6.0: bad = true
			v.position = Vector3.ZERO
		lab.check(not bad, "%s: a point is not finite or far away" % id)
		lab.check(slide < 0.01, "%s: a planted foot slid %.3f m (%s)" % [id, slide, where])
		var sole := _lowest_vertex(v)
		lab.check(sole > -0.08 and sole < 0.08, "%s: the model's feet are %.3f m from its origin" % [id, sole])
		lab.check(low > -0.02 and high < 0.14 * v.HEIGHTS[id] / 1.8, "%s: toe joints %.3f..%.3f m above the ground in idle" % [id, low, high])
		print("%s: %d bones, %d cloth chains (%d links), %d face bones, chest radius %.2f m, toe joints %.3f..%.3f m, sole %.3f m, foot slide %.4f m" % [id, v._n, v._cloth.count(), v._cloth._pairs.size(), v._face.bones.size(), v._collide.caps.chest.r, low, high, sole, slide])

static func _lowest_vertex(v) -> float:
	var y := 9.0
	for e: Dictionary in v._binds:
		var mesh: Mesh = (e.mi as MeshInstance3D).mesh
		y = minf(y, mesh.get_aabb().position.y)
	return y
