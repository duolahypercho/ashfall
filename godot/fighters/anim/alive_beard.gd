extends RefCounted
## GOZAN on his back: where the beard's joints are, against his chest and the floor. Writes .snaps/alive-beard.png.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=900x600 off=motion_blur,taa" @fighters/anim/alive_beard.gd

const DT := 1.0 / 60.0
const Wind := preload("res://world/wind.gd")

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	f.rebuild(0, "gozan")
	v.other = null
	v.position = Vector3.ZERO; v.facing = 1.0; v.look_at_point(null)
	Wind._next = 1e9
	v.play("idle", { fade = 0.0, restart = true }); await lab.step(60)
	v.play("knockdown", { fade = 0.1, restart = true })
	await lab.step(220)
	var sk: Skeleton3D = v._skel
	var to: Transform3D = sk.global_transform
	print("floor %.2f, chest %v, neck %v, head %v, chest front %v" % [v._base_y, v.get_point("chest"), v._body.global_transform * v._p[v._bone.neck], v.get_point("head"),
		(v._body.global_transform.basis * (v._d[v._bone.chest] * Vector3(0, 0, 1))).normalized()])
	for c in v._cloth.chains:
		if c.long < 0.4 or not c.kind in ["mane", "hair", "braid"]: continue
		var line := "%s (%s) from %s:" % [c.first, c.kind, sk.get_bone_name(c.anchor)]
		for j in c.pos.size(): line += "  [%.2f %.2f %.2f]" % [c.pos[j].x, c.pos[j].y, c.pos[j].z]
		line += " | sculpted:"
		for j in c.goal.size(): line += "  [%.2f %.2f %.2f]" % [c.goal[j].x, c.goal[j].y, c.goal[j].z]
		print(line)
		for cap: String in c.limit: print("    keeps %s from %s" % [", ".join(PackedStringArray(Array(c.limit[cap]).map(func(x): return "%.2f" % x))), cap])
	var chest: Vector3 = v.get_point("chest")
	lab.cam([chest + Vector3(0.2, 0.9, 3.0), chest, 34.0])
	await lab.snap("alive-beard")
