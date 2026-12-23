extends RefCounted
## Paths of hips, fists and feet, frame by frame, as the game plays them, seen from the side. A dot per frame, so spacing
## shows the speed and a kink shows as a corner. Also prints how far planted feet move and how uneven each path is.
##   python3 tools/lab.py "only=fighters size=320x180" @fighters/anim/plots.gd
## Environment: PLOT_ID, PLOT_CLIPS (comma list), PLOT_NAME.

const DT := 1.0 / 60.0
const PARTS := [["pelvis", Color(1, 1, 1)], ["handR", Color(1, 0.35, 0.2)], ["handL", Color(1, 0.8, 0.2)], ["footR", Color(0.2, 0.75, 1)], ["footL", Color(0.35, 1, 0.45)], ["head", Color(0.8, 0.5, 1)]]

func run(lab) -> void:
	var f = Core.mod.fighters
	var game = Core.mod.game
	if "_script" in game: game._script = []
	var id := OS.get_environment("PLOT_ID") if OS.has_environment("PLOT_ID") else "raiken"
	var clips := (OS.get_environment("PLOT_CLIPS") if OS.has_environment("PLOT_CLIPS") else "jab,cross,heavy,uppercut,roundhouse,sweep,walkF,hitHigh").split(",")
	var v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	var cw := 520; var ch := 440
	var out := Image.create(cw * 4, ch * ceili(clips.size() / 4.0), false, Image.FORMAT_RGB8)
	out.fill(Color(0.07, 0.07, 0.09))
	var slide := 0.0
	for n in clips.size():
		f.rebuild(0, id)
		v.position = Vector3.ZERO; v.facing = 1.0
		var tall: float = v.HEIGHTS[id]
		var px := ch / (tall * 1.45)
		var origin := Vector2(n % 4 * cw + cw * 0.42, (n / 4) * ch + ch - 40)
		for x in cw: out.set_pixel(n % 4 * cw + x, int(origin.y), Color(0.3, 0.3, 0.3))
		for y in ch: out.set_pixel(n % 4 * cw, (n / 4) * ch + y, Color(0.4, 0.4, 0.45))
		for i in 30: v.step(DT, DT)
		var clip: String = clips[n]
		var c = v._lib.find(id, clip)
		var args := { restart = true }
		if c.strike > 0.0: args.merge({ startup = c.strike, active = c.recover - c.strike, recovery = c.dur - c.recover })
		v.play(clip, args)
		var walking: bool = c.cycle > 0.0
		var speed: float = c.speed * (-1.0 if clip == "walkB" else 1.0) * v._scale * v._hip_ratio
		var frames := int(c.dur * 60.0) * (2 if walking else 1) + 1
		var paths := {}
		var toes := [null, null]
		var here := 0.0
		for i in frames:
			if walking: v.position.x += speed * DT; v.set_locomotion({ vx = speed, grounded = true })
			v.step(DT, DT)
			for part: Array in PARTS:
				var p: Vector3 = v.get_point(part[0])
				(paths.get_or_add(part[0], []) as Array).append(Vector2(p.x, p.y))
			for k in 2:
				var sk: Skeleton3D = v._skel
				var t: Vector3 = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("toeL" if k == 0 else "toeR")).origin     # the ball: a heel turns about it
				if v.planted[k] and toes[k] != null: here = maxf(here, Vector2(t.x - toes[k].x, t.z - toes[k].z).length())
				toes[k] = t if v.planted[k] else null
		slide = maxf(slide, here)
		var line := "%s: planted feet %.4f |" % [clip, here]
		for part: Array in PARTS:
			var path: Array = paths[part[0]]
			var kink := 0.0
			for i in path.size():
				var q: Vector2 = origin + Vector2(path[i].x * px, -path[i].y * px)
				if i > 0:
					var prev: Vector2 = origin + Vector2(path[i - 1].x * px, -path[i - 1].y * px)
					var steps := maxi(1, int(prev.distance_to(q)))
					for s in steps:
						var m := prev.lerp(q, float(s) / steps)
						out.set_pixelv(Vector2i(m).clamp(Vector2i.ZERO, out.get_size() - Vector2i.ONE), (part[1] as Color).darkened(0.45))
				out.fill_rect(Rect2i(Vector2i(q) - Vector2i(2, 2), Vector2i(4, 4)), part[1])
			# change of velocity from one frame to the next, outside the strike itself
			var strike := int(c.strike * 60.0)
			for i in range(2, path.size()):
				if c.strike > 0.0 and i >= strike - 5 and i <= strike + 6: continue
				kink = maxf(kink, ((path[i] - path[i - 1]) - (path[i - 1] - path[i - 2])).length())
			line += "  %s %.3f" % [part[0], kink]
		print(line, "   (largest change of step per frame, m)")
	var name := OS.get_environment("PLOT_NAME") if OS.has_environment("PLOT_NAME") else id
	out.save_png("res://.snaps/fighters-paths-%s.png" % name)
	print("wrote .snaps/fighters-paths-%s.png   planted feet move at most %.4f m per frame" % [name, slide])
