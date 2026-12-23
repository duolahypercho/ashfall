extends GameModule
## The two fighters: DESIGN.md section 6. Each view is anim/view.gd; the clips come from anim/library.glb.

const View := preload("anim/view.gd")

var views: Array = []

# A held scene keeps its loader entry alive until build() claims it. Queue at
# most one disk read, so sweeping across the grid never loads the whole roster.
var _wanted: Array[String] = []
var _staged := {}
var _reading := ""

func prepare_selection(first := "", second := "") -> bool:
	_wanted.clear()
	if first != "": _wanted.append(first)
	if second != "" and second != first: _wanted.append(second)
	for id in _staged.keys():
		if not id in _wanted: _staged.erase(id)
	_request_next()
	return selection_ready()

func selection_ready() -> bool:
	# Drain the last hover request before a match, even if both picks are warm.
	return _reading.is_empty() and _staged.size() == _wanted.size()

func _request_next() -> void:
	if not _reading.is_empty(): return
	for id in _wanted:
		if _staged.has(id): continue
		var path := View.path_for(id)
		if ResourceLoader.has_cached(path):
			_staged[id] = load(path)
		elif ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
			_reading = id
			set_process(true)
			return
		else:
			_staged[id] = null # build() can fall back to the training model
	set_process(false)

func _process(_delta: float) -> void:
	var path := View.path_for(_reading)
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
	var scene := ResourceLoader.load_threaded_get(path)
	if _reading in _wanted: _staged[_reading] = scene
	_reading = ""
	_request_next()

func setup() -> void:
	set_process(false)
	Core.toggles.cloth = true                 # switch: off = every cloth and hair bone rides its parent rigidly
	# the animation layers of DESIGN_ANIMATION.md, each off = as before
	for name in ["anim_match", "anim_layers", "anim_reach", "anim_ragdoll", "anim_alive"]: Core.toggles[name] = true
	for i in 2:
		var v := View.new(); v.name = "Fighter%d" % i; v.facing = -1.0 if i else 1.0
		Core.world.add_child(v)
		v.threaded = OS.get_processor_count() > 2
		v.position.x = 1.4 if i else -1.4
		v.build(i, Core.fighter_ids[i])
		views.append(v)
	views[0].other = views[1]; views[1].other = views[0]

func ready_late() -> void:
	Core.events.on("hit", func(e):
		var v: Variant = views[e.victim] if e.get("victim", -1) >= 0 else null
		if v: v.impulse(e.dir, e.power, e.get("pos"))
		var a: Variant = views[e.attacker] if e.get("attacker", -1) >= 0 else null
		if a and a != v: a.landed()
		if e.power > 0.45: _gust(e.pos, 90.0 * e.power, 3.2))
	Core.events.on("beam:hit", func(e): _gust(e.pos, 34.0, 5.0))
	Core.events.on("super:beat", func(e): if e.has("pos"): _gust(e.pos, 150.0 if e.get("beat") == "finish" else 60.0, 6.0))
	for ev in ["match:reset", "round:start", "camera:cut"]:
		Core.events.on(ev, func(_e):
			for v in views: v.settle())

func _gust(pos: Vector3, power: float, reach: float) -> void:
	for v in views: v.gust(pos, power, reach)

## A prop from fighters/weapons (spear, boulder, coin, feather_blade, stone_wall, slot_machine, desk, jade_orb) with the
## characters' lighting on it, for whoever throws or places it. The caller owns the node (add it under Core.world) and, if
## it should cast a shadow, adds its meshes to Core.casters. null when there is no such file.
func prop(name: String) -> Node3D:
	var path := "res://fighters/weapons/%s.glb" % name
	if not ResourceLoader.exists(path): return null
	var node: Node3D = (load(path) as PackedScene).instantiate()
	var meshes: Array = node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D: meshes.append(node)
	for m: MeshInstance3D in meshes:
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fixed := View._uncompressed(m.mesh)
		if fixed != m.mesh: m.mesh = fixed
		for s in m.mesh.get_surface_count(): views[0]._setup_material(m, s, [], false)
	return node

## Swap player f to another fighter. The view object stays, so whoever holds it keeps working.
func rebuild(f: int, id: String) -> void:
	views[f].build(f, id)

func update(dt: float, real_dt: float) -> void:
	for v in views:
		v.decay(real_dt)
		v.step(dt, real_dt)
