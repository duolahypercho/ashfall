extends RefCounted
## Breathing in numbers and pictures: how far the breastbone and the shoulders travel, calm and spent, per fighter.
##   python3 tools/lab.py "only=fighters,arena,vsm,gi,post size=600x600 off=motion_blur,taa" @fighters/anim/alive_breath.gd
## Writes .snaps/alive-breath-<id>.png: calm out / in, spent out / in. ALIVE_IDS: comma list (pictures: raiken, enma).

const DT := 1.0 / 60.0
const CELL := 450
const Roster := preload("res://game/roster.gd")

var v

func run(lab) -> void:
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var f = Core.mod.fighters
	v = f.views[0]
	f.views[1].position = Vector3(40, 0, 0)
	v.threaded = false
	var ids: Array = Array(OS.get_environment("ALIVE_IDS").split(",")) if OS.has_environment("ALIVE_IDS") else Roster.IDS.duplicate()
	for id: String in ids:
		f.rebuild(0, id)
		v.other = null
		v.position = Vector3.ZERO; v.look_at_point(null)
		v.play("idle", { fade = 0.0, restart = true })
		var pics := id in ["raiken", "enma"]
		var out := Image.create(CELL * 4, CELL, false, Image.FORMAT_RGB8)
		var line := id + ":"
		for spent in 2:
			v.set_damage(0.95 if spent else 0.0)
			_run(240)
			var lo := Vector3(1e9, 1e9, 1e9); var hi := -lo
			var breaths := 0; var was := 0.0
			var frames := 900
			for i in frames:
				_run(1)
				var p := _points()
				lo = lo.min(p); hi = hi.max(p)
				if was < 0.0 and v._bodylife.breath >= 0.0: breaths += 1
				was = v._bodylife.breath
			# bone turns as breathing alone makes them (measured positions would carry the idle clip and habits too)
			var br: Array = v._bodylife._p.breath
			var deep: float = 1.0 + v._bodylife.DEEPER * v._bodylife.effort
			var tall: float = v.HEIGHTS[id] / 1.8
			var turn := 2.0 * sin(deg_to_rad(float(br[1]) * deep)) * 0.12 * tall * 1000.0
			var clav: float = (v._p[v._bone.upperArmL] - v._p[v._bone.clavicleL]).length() * v._scale
			var up := 2.0 * sin(deg_to_rad(float(br[2]) * deep)) * clav * 1000.0
			line += "  %s: chest rise %.1f mm (skin %.1f + ribcage %.1f), shoulders %.1f mm, %.0f breaths/min" % ["spent" if spent else "calm", (hi.z - lo.z) * 1000.0 + turn, (hi.z - lo.z) * 1000.0, turn, up, breaths * 60.0 / (frames * DT)]
			if pics:
				for half in 2:
					var want := -0.92 if half == 0 else 0.92
					for i in 600:
						_run(1)
						if absf(v._bodylife.breath - want) < 0.08: break
					var chest: Vector3 = v.get_point("chest")
					lab.cam([chest + Vector3(0.25, 0.05, 1.0).normalized() * tall * 1.53, chest, 22.0])
					var img: Image = await lab.image()
					img.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
					out.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i((spent * 2 + half) * CELL, 0))
		print(line)
		if pics:
			out.save_png("res://.snaps/alive-breath-%s.png" % id)
			print("wrote .snaps/alive-breath-%s.png" % id)

func _run(n: int) -> void:
	for i in n: v.step(DT, DT)

## Breastbone forward (bone turn plus skin), shoulder height over the chest joint, and the skin alone. World metres.
func _points() -> Vector3:
	var chest: int = v._bone.chest
	var tall: float = v.HEIGHTS[v.id] / 1.8
	var skin: float = v._bodylife.swell * tall
	var front: Vector3 = v._d[chest] * Vector3(0, 0.12, 0.13) * v._scale
	var shoulder: float = ((v._p[v._bone.upperArmL] - v._p[chest]).y + (v._p[v._bone.upperArmR] - v._p[chest]).y) * 0.5 * v._scale
	return Vector3(front.z + skin, shoulder, skin)
