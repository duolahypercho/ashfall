extends RefCounted
## library.glb + library.json, loaded once and shared by both views: the base skeleton, the mannequin and the clips.

const GLB := "res://fighters/anim/library.glb"
const META := "res://fighters/anim/library.json"
const Roster := preload("res://game/roster.gd")

class Clip extends RefCounted:
	var name := ""
	var anim: Animation
	var rot := PackedInt32Array()          # per library bone: rotation track, -1 when the bone keeps its rest
	var hips := -1                          # position track of the hips
	var dur := 0.0
	var loop := false
	var then := ""
	var plant := true
	var look := 1.0
	var expr := "neutral"
	var limb: Variant = null
	var fade := 0.12
	var strike := 0.0                       # seconds into the clip; 0 when the clip has no phases
	var recover := 0.0                      # end of the active frames
	var speed := 0.0                        # locomotion: ground speed the cycle was made for
	var cycle := 0.0                        # locomotion: metres per cycle (1.80 m build)
	var weapon := false                     # the clip aims the weapon itself
	var contact := PackedByteArray()        # per frame: bit 0 left foot on the floor, bit 1 right
	var hold: Array = []                    # [[seconds, { weaponR = item, weaponL = item }]], empty: the fighter's usual
	var props := {}                         # "prop1" -> model file name
	var prop_pos := PackedInt32Array()      # tracks of prop1..prop4
	var prop_scale := PackedInt32Array()
	var join := false                       # the hands are meant to touch
	var root := PackedFloat32Array()        # in-between clips: ground speed per frame they were made for
	var fan: Array = []                     # [[seconds, openR, openL]]
	var tail: Array = []                    # [[seconds, yaw, pitch]] degrees

var scene: PackedScene
var names: Array[String] = []              # library bones, parents first
var index := {}
var parent := PackedInt32Array()
var rest := PackedVector3Array()           # body space: +x left, +y up, +z forward
var clips := {}                            # "idle", "enma/idle" -> Clip
var hips_height := 0.93

static var _cache: RefCounted

static func shared() -> RefCounted:
	if _cache == null:
		_cache = (load("res://fighters/anim/library.gd") as GDScript).new()
		_cache.load_all()
	return _cache

func load_all() -> void:
	scene = load(GLB)
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(META))
	var root := scene.instantiate()
	var sk: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i)
		index[n] = i; names.append(n); parent.append(sk.get_bone_parent(i))
		rest.append(sk.get_bone_global_rest(i).origin)
	hips_height = rest[index.hips].y
	_read(root, meta, "")
	root.free()
	# the clips between standing and moving (source/locomotion.py), one set per fighter
	var moves_glb := "res://fighters/anim/locomotion.glb"
	if ResourceLoader.exists(moves_glb) and FileAccess.file_exists("res://fighters/anim/locomotion.json"):
		var loco: Node = (load(moves_glb) as PackedScene).instantiate()
		_read(loco, JSON.parse_string(FileAccess.get_file_as_string("res://fighters/anim/locomotion.json")), "", true)          # an animator's own wins
		loco.free()
	# each fighter's own moves, built one by one; a clip here replaces the library's of the same name
	for id: String in Roster.IDS:
		var glb := "res://fighters/anim/moves/%s.glb" % id
		var json := "res://fighters/anim/moves/%s.json" % id
		if not ResourceLoader.exists(glb) or not FileAccess.file_exists(json): continue
		var own: Node = (load(glb) as PackedScene).instantiate()
		_read(own, JSON.parse_string(FileAccess.get_file_as_string(json)), id + "/")
		own.free()

func _read(root: Node, meta: Dictionary, prefix: String, keep := false) -> void:
	var player: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	var found := {}
	for lib in player.get_animation_library_list():
		var al := player.get_animation_library(lib)
		for a in al.get_animation_list(): found[String(a).replace("__", "/")] = al.get_animation(a)
	var missing := PackedStringArray()
	var info: Dictionary = meta.clips
	for short: String in info:
		var n := prefix + short
		if keep and clips.has(n): continue
		if not found.has(short):
			missing.append(n)          # the rules have a stand-in; say it once, below
			continue
		var m: Dictionary = info[short]
		var c := Clip.new()
		c.name = n; c.anim = found[short]; c.dur = float(m.frames) / float(meta.fps)
		c.loop = m.loop; c.then = m.then if m.then != null else ""; c.plant = m.plant; c.look = m.look; c.limb = m.limb; c.expr = m.expr; c.fade = m.fade
		c.strike = m.strike; c.recover = m.recover; c.speed = m.speed; c.cycle = m.cycle; c.weapon = m.weapon
		c.join = m.get("join", false)
		c.root = PackedFloat32Array(m.get("root", []))
		c.fan = m.get("fan", [])
		c.tail = m.get("tail", [])
		c.props = m.get("props", {})
		var hold: Variant = m.get("hold")
		if hold is Dictionary: c.hold = [[0.0, hold]]
		elif hold is Array: c.hold = hold
		var s: String = m.contact
		c.contact.resize(s.length())
		for i in s.length(): c.contact[i] = s.unicode_at(i) - 48
		c.rot.resize(names.size()); c.rot.fill(-1)
		c.prop_pos.resize(4); c.prop_pos.fill(-1); c.prop_scale.resize(4); c.prop_scale.fill(-1)
		for t in c.anim.get_track_count():
			var path := c.anim.track_get_path(t)
			var bone: String = path.get_subname(0) if path.get_subname_count() else ""
			if not index.has(bone): continue
			var type := c.anim.track_get_type(t)
			if type == Animation.TYPE_ROTATION_3D: c.rot[index[bone]] = t
			elif type == Animation.TYPE_POSITION_3D and bone == "hips": c.hips = t
			elif bone.begins_with("prop"):
				if type == Animation.TYPE_POSITION_3D: c.prop_pos[bone.right(1).to_int() - 1] = t
				elif type == Animation.TYPE_SCALE_3D: c.prop_scale[bone.right(1).to_int() - 1] = t
		clips[n] = c
	if not missing.is_empty(): print("fighters: not imported yet (run lab.py with --import): ", ", ".join(missing))

## The clip a fighter plays for a shared name. gozan falls back to the heavy set of enma before the shared one.
func find(id: String, name: String) -> Clip:
	var c: Clip = clips.get(id + "/" + name)
	if c == null and id == "gozan": c = clips.get("enma/" + name)
	if c == null: c = clips.get(name)
	return c
