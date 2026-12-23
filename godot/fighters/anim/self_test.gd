extends RefCounted
## Nothing through anything: every clip x every model, every frame.
##   python3 tools/lab.py "only=fighters size=640x640" @fighters/anim/self_test.gd
##   SELF_IDS=hisame,wukong  SELF_CLIPS=jab,heavy  narrow it (seconds instead of minutes; use this while writing moves)
##   SELF_SHEET=0            no pictures
## Prints the 40 deepest overlaps (one per clip, model and pair of parts: its worst frame), feet above the own head, and
## joints bent the wrong way. Writes .snaps/fighters-self.png: the worst 12, two views each, in the order printed.
## Hands meant to touch (a two-hand grip, or clip option join=True) are not counted. Capsules come from each model's mesh.

const Roster := preload("res://game/roster.gd")
const Collide := preload("collide.gd")
const AIR := ["jump", "fall", "airdash", "airPunch", "airKick", "airSpike", "dualFall"]
const THROWN := ["launch", "knockdown", "groundbounce", "wallSplat", "lose", "getup", "dualFall"]
const DT := 1.0 / 60.0

var _v

func run(lab) -> void:
	_v = Core.mod.fighters.views[0]
	_v.threaded = false
	Core.mod.fighters.views[1].position = Vector3(40, 0, 0)
	var game = Core.mod.game
	if "_script" in game: game._script = []; game._pos = [Vector3.ZERO, Vector3(40, 0, 0)]; game._vel = [Vector3.ZERO, Vector3.ZERO]
	var ids: PackedStringArray = _env("SELF_IDS", ",".join(PackedStringArray(Roster.IDS))).split(",", false)
	var only: PackedStringArray = _env("SELF_CLIPS", "").split(",", false)
	var found := {}          # "clip|id|a|b" -> { cm, frame, clip, id, parts }
	var feet := {}
	var joints := {}
	var count := 0
	for off: String in _env("SELF_OFF", "").split(",", false): Core.toggles[off] = false          # which layer adds an overlap
	var cloth_was: bool = Core.toggles.get("cloth", true)
	Core.toggles.cloth = false
	for id: String in ids:
		_v.position = Vector3.ZERO; _v.facing = 1.0
		_v.build(0, id)
		var names: Array = _v.clips.keys()
		names.sort()
		for name: String in names:
			if not only.is_empty() and name not in only: continue
			if name in _env("SELF_SKIP", "").split(",", false): continue
			var frames := _start(name)
			for f in frames:
				_advance(name)
				count += 1
				var clip = _v._clip
				var joined: bool = clip.join or _v._grip_w > 0.5
				for e: Array in _v._collide.report(_v, joined):
					var cm: float = e[0] * _v._scale * 100.0
					if cm < 0.3: continue
					var key := "%s|%s|%s|%s" % [name, id, e[1], e[2]]
					if not found.has(key) or cm > found[key].cm: found[key] = { cm = cm, frame = f, clip = name, id = id, parts = "%s in %s" % [e[1], e[2]] }
				_limbs(name, id, f, feet, joints)
	Core.toggles.cloth = cloth_was
	var list := found.values()
	list.sort_custom(func(a, b): return a.cm > b.cm)
	var limit := Collide.LIMIT * 100.0
	var over := list.filter(func(e): return e.cm > limit)
	print("%d frames of %d models; %d clip x model x pair overlaps deeper than %.1f cm" % [count, ids.size(), over.size(), limit])
	var per := {}
	for e: Dictionary in over: per[e.id] = per.get(e.id, 0) + 1
	print("per model: ", per)
	var show: int = over.size() if _env("SELF_ALL", "0") == "1" else mini(40, list.size())
	for i in show:
		var e: Dictionary = list[i]
		print("%2d  %5.1f cm  %-14s %-8s frame %3d  %s" % [i + 1, e.cm, e.clip, e.id, e.frame, e.parts])
	for what: Array in [["foot above the own head", feet], ["joint past its limit", joints]]:
		var l: Array = (what[1] as Dictionary).values()
		l.sort_custom(func(a, b): return a.by > b.by)
		print("%s: %d clip x model cases" % [what[0], l.size()])
		for i in (l.size() if _env("SELF_ALL", "0") == "1" else mini(10, l.size())): print("     %-14s %-8s frame %3d  %s" % [l[i].clip, l[i].id, l[i].frame, l[i].text])
	if _env("SELF_SHEET", "1") != "0" and not list.is_empty(): await _sheet(lab, list.slice(0, 12))
	lab.check(over.is_empty() and feet.is_empty() and joints.is_empty(), "self_test: %d overlaps over %.1f cm, %d high feet, %d bad joints" % [over.size(), limit, feet.size(), joints.size()])

func _start(name: String) -> int:
	_v.position = Vector3.ZERO
	_v._started = false            # no blend out of the clip before
	_v._last_facing = 0.0          # a fresh figure: nothing carried over from the clip before (feet, corrections, swing)
	_v._spring.fill(0.0); _v._lean = 0.0; _v._lean_v = 0.0; _v._vxs = 0.0
	_v._shown.clear(); _v._shown2.clear(); _v._shown_dt = 0.0          # and no joins, flinches or physics either
	if _v._matcher: _v._matcher.reset()
	if _v._layers: _v._layers.reset()
	if _v._ragdoll: _v._ragdoll._clear()
	_v.play("idle", { fade = 0.0, restart = true })
	_v.set_locomotion({ vx = 0.0, grounded = true })
	_v.step(DT, DT)
	_v.play(name, { fade = 0.0, restart = true })
	var c = _v._clip
	return mini(150, int(c.dur * 60.0) + 1)

func _advance(name: String) -> void:
	var c = _v._clip
	var air := name in AIR or name.begins_with("air")
	var vx: float = c.speed * (-1.0 if name == "walkB" else 1.0) * _v._scale * _v._hip_ratio if c.cycle > 0.0 else 0.0
	_v.position.x += vx * DT
	_v.position.y = 0.7 if air else 0.0
	_v.set_locomotion({ vx = vx, grounded = not air })
	_v.step(DT, DT)

## Feet above the head of an upright body, and elbows, knees, wrists and neck past what they can do.
func _limbs(name: String, id: String, f: int, feet: Dictionary, joints: Dictionary) -> void:
	var p: PackedVector3Array = _v._p
	var d: Array[Quaternion] = _v._d
	var b: Dictionary = _v._bone
	var head: Vector3 = p[b.head]
	if head.y > p[b.hips].y + 0.3 and THROWN.all(func(t): return not name.contains(t)):
		for side in ["L", "R"]:
			var by: float = (p[b["foot" + side]].y - head.y) * _v._scale * 100.0
			if by > 0.0: _note(feet, name + id, by, { clip = name, id = id, frame = f, text = "foot%s %.0f cm above the head" % [side, by] })
	for side in ["L", "R"]:
		for limb: Array in [["upperArm", "foreArm", "hand", 1.0, "elbow"], ["thigh", "shin", "foot", -1.0, "knee"]]:
			var up: int = b[limb[0] + side]; var mid: int = b[limb[1] + side]; var end: int = b[limb[2] + side]
			var lower: Vector3 = (d[up].inverse() * (p[end] - p[mid])).normalized()
			var upper: Vector3 = (d[up].inverse() * (p[mid] - p[up])).normalized()
			var bend := rad_to_deg(upper.angle_to(lower))
			# in the upper bone's frame an elbow closes forwards and a knee backwards
			var wrong: float = -lower.z * limb[3]
			if wrong > 0.26 and bend > 20.0: _note(joints, name + id + side + limb[4], wrong * 100.0, { clip = name, id = id, frame = f, text = "%s%s bends the wrong way (%.0f deg)" % [limb[4], side, bend] })
			if bend > 168.0: _note(joints, name + id + side + limb[4] + "f", bend - 168.0, { clip = name, id = id, frame = f, text = "%s%s folded to %.0f deg" % [limb[4], side, bend] })
		var fa: int = b["foreArm" + side]; var hand: int = b["hand" + side]
		var axis: Vector3 = (_v._offset[hand] as Vector3).normalized()
		var rel: Quaternion = d[fa].inverse() * d[hand]
		var twist := absf(rad_to_deg(2.0 * atan2(Vector3(rel.x, rel.y, rel.z).dot(axis), rel.w)))
		if twist > 180.0: twist = 360.0 - twist
		if twist > 125.0: _note(joints, name + id + side + "w", twist - 125.0, { clip = name, id = id, frame = f, text = "wrist%s twisted %.0f deg" % [side, twist] })
	var neck := rad_to_deg((d[b.chest].inverse() * d[b.head]).get_angle())
	if neck > 180.0: neck = 360.0 - neck
	if neck > 95.0 and THROWN.all(func(t): return not name.contains(t)): _note(joints, name + id + "n", neck - 95.0, { clip = name, id = id, frame = f, text = "neck turned %.0f deg" % neck })

static func _note(into: Dictionary, key: String, by: float, e: Dictionary) -> void:
	if not into.has(key) or by > into[key].by:
		e.by = by; into[key] = e

func _sheet(lab, worst: Array) -> void:
	var size := 320
	var out := Image.create(size * 4, size * ceili(worst.size() / 2.0), false, Image.FORMAT_RGB8)
	for i in worst.size():
		var e: Dictionary = worst[i]
		_v.position = Vector3.ZERO
		_v.build(0, e.id)
		_start(e.clip)
		for f in int(e.frame) + 1: _advance(e.clip)
		_v.time_scale = 0.0
		var tall: float = _v.HEIGHTS[e.id]
		var at: Vector3 = _v.get_point("chest") + Vector3(0, -0.1 * tall, 0)
		for k in 2:
			var from := Vector3(1.0, 0.25, 0.25) if k == 0 else Vector3(0.2, 0.35, 1.0)
			lab.cam([at + from.normalized() * tall * 2.3, at, 28.0])
			var img: Image = await lab.image()
			img = img.get_region(Rect2i((img.get_width() - img.get_height()) / 2, 0, img.get_height(), img.get_height()))
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
			out.blit_rect(img, Rect2i(0, 0, size, size), Vector2i((i % 2 * 2 + k) * size, i / 2 * size))
		_v.time_scale = 1.0
	DirAccess.make_dir_recursive_absolute("res://.snaps/")
	out.save_png("res://.snaps/fighters-self.png")
	print("wrote .snaps/fighters-self.png (row by row: 1 2, 3 4, ... each from the side and the front)")

static func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.has_environment(k) else d
