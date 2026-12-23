extends RefCounted
## Two fighters facing each other (the right one is a mirrored body): where both pairs of eyes point while they stand and
## while one throws a heavy blow, and a picture of both faces and of the pair at fight distance.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=1600x900 off=motion_blur,taa" @fighters/anim/alive_vs.gd

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3(-1.2, 0, 0), Vector3(1.2, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var ids := (OS.get_environment("ALIVE_PAIR") if OS.has_environment("ALIVE_PAIR") else "gozan:jackpot").split(":")
	for i in 2:
		f.rebuild(i, ids[i])
		f.views[i].position = Vector3(-1.2 + 2.4 * i, 0, 0)
		f.views[i].facing = -1.0 if i else 1.0
		f.views[i].play("idle", { fade = 0.0, restart = true })
	var look := func(n: int) -> void:
		for k in n:
			for i in 2: f.views[i].look_at_point(f.views[1 - i].get_point("face"))
			await lab.step(1)
	await look.call(90)
	for i in 2:
		var v = f.views[i]
		var fwd: Vector3 = v._d[v._bone.head] * Vector3(0, 0, 1)
		var to: Vector3 = v._body.global_transform.affine_inverse() * f.views[1 - i].get_point("face") - v._p[v._bone.head]
		print("%s stands: eyes %.0f / %.0f degrees, head turned %.0f; the head points %.0f, the opponent is at %.0f, clip %s look %.2f, stance %s" % [ids[i], v._face.gaze.x, v._face.gaze.y, v._look_yaw, rad_to_deg(atan2(fwd.x, fwd.z)), rad_to_deg(atan2(to.x, to.z)), v._clip_name, v._clip.look, v._bodylife._off])
	lab.cam([Vector3(0, 1.4, 6.0), Vector3(0, 1.1, 0), 30.0])
	await lab.snap("alive-vs-far")
	for i in 2:
		var v = f.views[i]
		var head: Vector3 = v.get_point("face")
		var tall: float = v.HEIGHTS[ids[i]] / 1.8
		lab.cam([head + Vector3(0.45 * v.facing, 0.0, 0.8).normalized() * 0.9 * tall, head, 16.0])
		v._face._next = 30.0; v._face._blink = 0.0
		print("%s: eyes %.0f / %.0f, lids shut %.2f" % [ids[i], v._face.gaze.x, v._face.gaze.y, v._face._now[3]])
		await lab.snap("alive-vs-face%d" % i)
	f.views[0].play("heavy", { restart = true, fade = 0.05 })
	for k in 8:
		await look.call(4)
		print("frame %d: %s throws, %s eyes %.0f / %.0f, watching %s" % [(k + 1) * 4, ids[0], ids[1], f.views[1]._face.gaze.x, f.views[1]._face.gaze.y, "the face" if f.views[1]._face._fix.distance_to(f.views[0].get_point("face")) < 0.15 else "the striking hand or weapon"])
