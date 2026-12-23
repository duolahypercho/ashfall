extends RefCounted
## The same minute of standing with the switch off and on: how far each fighter's loose things travel, what the wind there was
## doing, how far a blast throws them, and how far the baggy tops swing when a run stops.
##   python3 tools/lab.py "only=fighters size=640x360" @fighters/anim/alive_wind.gd

const DT := 1.0 / 60.0
const Wind := preload("res://world/wind.gd")
const Roster := preload("res://game/roster.gd")

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	print("toggle at start ", Core.toggles.get("anim_alive"), ", time ", Core.time.dt)
	for id: String in Roster.IDS:
		var line := id + ":"
		for on in [false, true]:
			Core.toggles.anim_alive = on
			f.rebuild(0, id)
			v.other = null
			v.threaded = false
			v.position = Vector3.ZERO; v.look_at_point(null)
			v.play("idle", { fade = 0.0, restart = true })
			await lab.step(90)
			var sk: Skeleton3D = v._skel
			var tips := func() -> Array:
				return v._cloth.chains.map(func(c): return sk.get_bone_global_pose(c.anchor).affine_inverse() * (sk.get_bone_global_pose(c.bones[c.bones.size() - 1]) * Vector3(0, -0.12, 0)))
			var mean: Array = tips.call()
			var samples := []
			var air := 0.0
			for i in 360:
				await lab.step(1)
				samples.append(tips.call())
				air = maxf(air, Wind.at(Vector3(0, 1.2, 0)).length())
			var far := 0.0
			for k in mean.size():
				var lo := Vector3(1e9, 1e9, 1e9); var hi := -lo
				for s: Array in samples: lo = lo.min(s[k]); hi = hi.max(s[k])
				far = maxf(far, lo.distance_to(hi))
			var before: Array = tips.call()
			Wind.blast(Vector3(1.6, 1.0, 0.5), 7.0, 6.0)
			v.gust(Vector3(1.6, 1.0, 0.5), 90.0, 4.0)
			var thrown := 0.0
			for i in 45:
				await lab.step(1)
				var now: Array = tips.call()
				for k in now.size(): thrown = maxf(thrown, (now[k] as Vector3).distance_to(before[k]))
			line += "  %s: tips wander %.1f cm in 6 s (wind up to %.1f m/s), blast moves %.1f cm" % ["on" if on else "off", far * 100.0, air if on else 0.0, thrown * 100.0]
			if on and f.views[0]._face.LOOSE_TOPS.has(id):
				v.play("run", { fade = 0.1, restart = true })
				for i in 50:
					v.set_locomotion({ vx = 5.0, vy = 0.0, grounded = true, crouch = false }); v.position.x += 5.0 * DT
					await lab.step(1)
				v.play("idle", { fade = 0.12, restart = true })
				var most := 0.0
				for i in 60:
					v.set_locomotion({ vx = 0.0, vy = 0.0, grounded = true, crouch = false })
					await lab.step(1)
					most = maxf(most, v._face._sway.length())
				line += ", top swings %.1f cm after a run" % (most * 100.0)
		print(line)
	Core.toggles.anim_alive = true
