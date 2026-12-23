extends RefCounted
## Nothing may tremble while a fighter stands: tip speed of every chain in idle, per model, after it has settled.
##   python3 tools/lab.py "only=fighters size=640x360" @fighters/anim/rest_test.gd
## A tremble is motion that reverses: the path length of a tip over two seconds against how far it actually gets.

const DT := 1.0 / 60.0
const Roster := preload("res://game/roster.gd")

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(30, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var v = Core.mod.fighters.views[0]
	v.threaded = false
	Core.mod.fighters.views[1].position = Vector3(30, 0, 0)
	for id: String in Roster.IDS:
		v.position = Vector3.ZERO; v.facing = 1.0
		v.build(0, id)
		if v._cloth.count() == 0: continue
		v.play("idle", { fade = 0.0, restart = true })
		for i in 240: v.step(DT, DT)
		var chains: Array = v._cloth.chains
		# what is seen: the bones, relative to their anchor
		var sk: Skeleton3D = v._skel
		# in the anchor's own frame: a turning head is not a tremble
		var tip := func(c) -> Vector3:
			var last: Transform3D = sk.get_bone_global_pose(c.bones[c.bones.size() - 1])
			return sk.get_bone_global_pose(c.anchor).affine_inverse() * (last * Vector3(0, -0.12, 0))
		var was: Array = chains.map(tip)
		var step: Array = []; step.resize(chains.size()); step.fill(Vector3.ZERO)
		var path := PackedFloat32Array(); path.resize(chains.size())
		var turns := PackedFloat32Array(); turns.resize(chains.size())
		var peak := PackedFloat32Array(); peak.resize(chains.size())
		for i in 180:
			v.step(DT, DT)
			for k in chains.size():
				var c = chains[k]
				var now: Vector3 = tip.call(c)
				var d: Vector3 = now - (was[k] as Vector3)
				path[k] += d.length()
				# a reversal: this step runs against the last one
				if d.dot(step[k]) < 0.0: turns[k] += minf(d.length(), (step[k] as Vector3).length())
				peak[k] = maxf(peak[k], d.length() * 60.0)
				step[k] = d; was[k] = now
		var worst := 0.0; var who := ""; var shake := 0.0; var shaker := ""
		for k in chains.size():
			var speed := path[k] / 3.0
			if speed > worst: worst = speed; who = "%s (%s, peak %.2f)" % [chains[k].name, chains[k].kind, peak[k]]
			var t := turns[k] / 3.0
			if t > shake: shake = t; shaker = "%s (%s)" % [chains[k].name, chains[k].kind]
		lab.check(shake < 0.04, "%s: %s trembles, %.3f m of back and forth a second" % [id, shaker, shake])
		lab.check(worst < 0.35, "%s: %s moves %.2f m/s on average in idle" % [id, who, worst])
		print("%s: fastest tip in idle %.3f m/s  %s | most back-and-forth %.4f m/s %s" % [id, worst, who, shake, shaker])
