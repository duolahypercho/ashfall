extends Node3D
## One fighter: the FighterView of DESIGN.md section 6.
##
## Poses are computed in "body space" (+x the fighter's left, +y up, +z toward the opponent, metres of the model) as one global
## rotation delta from the T-pose and one position per bone. A model may use its own joint positions, rest rotations and extra bones:
## only bone names are matched. facing -1 mirrors the whole body, so limb names stay logical (R is the camera side).
##
## Layers, in order: clip sample (time-warped to the move's frames) -> transition offset -> breathing, lean, hit springs ->
## foot planting and two-bone IK on the ground -> forward kinematics with head look-at, weapon carry and spring bones.

const Library := preload("library.gd")
const Weapons := preload("weapons.gd")
const Cloth := preload("cloth.gd")
const Body := preload("body.gd")
const Face := preload("face.gd")
const Collide := preload("collide.gd")
const Matcher := preload("matcher.gd")
const Layers := preload("layers.gd")

const HEIGHTS := { raiken = 1.80, enma = 2.35, gozan = 2.45, kuroha = 1.95, seiran = 1.74, hisame = 1.90, wukong = 1.65, lingyu = 1.74, hitman = 1.88, jackpot = 1.40 }
const BULK := { enma = 1.2, gozan = 1.4, jackpot = 0.95, seiran = 0.92, lingyu = 0.9, kuroha = 0.95 }
const HELD := ["block", "crouchBlock", "knockdown", "groundbounce", "wallSplat", "win", "lose", "ultCharge", "beamFire"]
const KICKS := { hitHigh = [-2.2, 0.7], hitHeavy = [-2.2, 1.0], hitLow = [1.6, 0.7], blockHit = [-2.2, 0.45], launch = [-2.2, 1.0] }
## name -> [bone, offset in the library's rest frame]
const POINTS := {
	pelvis = ["hips", Vector3.ZERO], chest = ["chest", Vector3(0, 0.09, 0.02)], neck = ["neck", Vector3.ZERO], head = ["head", Vector3(0, 0.12, 0.01)],
	face = ["head", Vector3(0, 0.11, 0.12)], headTop = ["head", Vector3(0, 0.25, 0)],
	shoulderL = ["upperArmL", Vector3.ZERO], elbowL = ["foreArmL", Vector3.ZERO], handL = ["handL", Vector3(0.075, -0.015, 0)],
	shoulderR = ["upperArmR", Vector3.ZERO], elbowR = ["foreArmR", Vector3.ZERO], handR = ["handR", Vector3(-0.075, -0.015, 0)],
	hipL = ["thighL", Vector3.ZERO], kneeL = ["shinL", Vector3(0, 0, 0.03)], footL = ["footL", Vector3(0, -0.04, 0.03)], toeL = ["toeL", Vector3(0, 0, 0.06)],
	hipR = ["thighR", Vector3.ZERO], kneeR = ["shinR", Vector3(0, 0, 0.03)], footR = ["footR", Vector3(0, -0.04, 0.03)], toeR = ["toeR", Vector3(0, 0, 0.06)]
}
## 14 capsules: [point a, point b, radius of the 1.80 m build]
const CAPS := [["head", "headTop", 0.10], ["neck", "chest", 0.065], ["chest", "pelvis", 0.155], ["shoulderL", "elbowL", 0.058], ["elbowL", "handL", 0.047], ["shoulderR", "elbowR", 0.058], ["elbowR", "handR", 0.047],
	["hipL", "kneeL", 0.090], ["kneeL", "footL", 0.064], ["hipR", "kneeR", 0.090], ["kneeR", "footR", 0.064], ["footL", "toeL", 0.048], ["footR", "toeR", 0.048], ["weapon", "weaponTip", 0.022]]
## suit, skin, accent of the mannequin, linear
const COLORS := {
	raiken = [Color(0.05, 0.08, 0.22), Color(0.55, 0.30, 0.19), Color(0.02, 0.32, 0.45)], enma = [Color(0.22, 0.025, 0.02), Color(0.10, 0.035, 0.030), Color(0.45, 0.06, 0.02)],
	gozan = [Color(0.10, 0.10, 0.08), Color(0.17, 0.18, 0.13), Color(0.30, 0.22, 0.10)], kuroha = [Color(0.035, 0.02, 0.07), Color(0.03, 0.028, 0.045), Color(0.12, 0.04, 0.25)],
	seiran = [Color(0.03, 0.16, 0.07), Color(0.45, 0.22, 0.13), Color(0.55, 0.45, 0.28)], hisame = [Color(0.42, 0.45, 0.52), Color(0.52, 0.33, 0.25), Color(0.04, 0.05, 0.09)],
	wukong = [Color(0.45, 0.20, 0.03), Color(0.55, 0.26, 0.10), Color(0.35, 0.03, 0.02)], lingyu = [Color(0.55, 0.62, 0.55), Color(0.60, 0.36, 0.27), Color(0.08, 0.35, 0.24)],
	hitman = [Color(0.022, 0.022, 0.028), Color(0.42, 0.22, 0.15), Color(0.14, 0.008, 0.008)], jackpot = [Color(0.16, 0.025, 0.07), Color(0.22, 0.30, 0.13), Color(0.25, 0.24, 0.20)]
}
static var CARRY := { enma = Vector3(-0.87, 0.5, 0.0), hisame = Vector3(-0.45, 0.77, -0.45), wukong = Vector3(-0.5, 0.78, -0.38), hitman = Vector3(-0.45, -0.55, 0.7) }
## Short things in both hands, when the clip does not aim them: [forward along the forearm (negative = lying back along it), out, ahead]
const GRIPS := { kuroha = [-1.0, 0.45, 0.1], seiran = [0.35, 0.8, 0.35] }

var index := 0
var id := "raiken"
var facing := 1.0                       # set by the game, like position
var time_scale := 1.0                   # 0 during hitstop
var _landed := 0                        # this fighter's hit just landed: the freeze lets the clip reach its strike
var _ahead := 0.0                       # and by how much it ran ahead of the rules, waited out afterwards
var clips := {}                         # name -> { duration, strike, recover, loop, limb }
var posed := {}                         # { meshes, bones, base } for ghosts
var has_model := false

var _lib: Library
var _body: Node3D                       # carries the mirror, the size and the ground height
var _skel: Skeleton3D
var _n := 0
var _order := PackedInt32Array()        # parents before children
var _base := PackedInt32Array()         # the library's bones in that order (the rest belong to the cloth)
var _parent := PackedInt32Array()
var _lib_of := PackedInt32Array()       # library bone or -1
var _bone := {}                         # library bone name -> model bone
var _rest := PackedVector3Array()       # body space rest position
var _offset := PackedVector3Array()     # from the parent, expressed in the library's frame
var _cinv: Array[Quaternion] = []       # model rest frame -> library rest frame
var _pre: Array[Quaternion] = []        # skeleton local = pre * anim local * post
var _post: Array[Quaternion] = []
var _leg: Array = []                    # [thigh, shin, foot, toe] per side
var _scale := 1.0                       # body units -> metres
var _hip_ratio := 1.0
var _a: Array[Quaternion] = []          # animated local rotation (identity rest) this frame
var _from: Array[Quaternion] = []       # transition offsets
var _d: Array[Quaternion] = []          # global rotation delta
var _p := PackedVector3Array()          # body space position
var _hips := Vector3.ZERO               # hips position, body space
var _from_hips := Vector3.ZERO
var _binds: Array = []                  # per mesh: { mi, base, bones: PackedInt32Array, xf: Array[Transform3D] }
var _skin_data := PackedVector4Array()   # 3 rows per skin bind
var _skin_buf := RID()
var _casters: Array[Dictionary] = []
var _weapon_casters: Array[Dictionary] = []
var _materials: Array[ShaderMaterial] = []
var _blend_shapes: Array = []
var _attach: Array = []
var _stowed: Array = []                 # things worn on the body while no hand has them
var _props := {}                        # file name -> a free object the clips move
var _hands := {}                        # weaponR / weaponL -> item, this frame
var _collide: Collide
var _matcher: Matcher                   # which in-between clip, and joins that keep the joints' speed
var _layers: Layers                     # walking legs under other clips, additive flinches
var _shown: Array[Quaternion] = []      # the pose of the frame before (before breath, feet and the rest): its speed
var _shown_hips := Vector3.ZERO
var _shown2: Array[Quaternion] = []     # and the one before that
var _shown2_hips := Vector3.ZERO
var _shown_dt := 0.0
var _entry := 0.0                       # an attack may join its wind-up here; the strike stays where the rules put it
var _contact := -1                      # floor contact of walking legs under another clip, -1: the clip's own
var _dt_last := 1.0 / 60.0
var other: Node3D                       # the opponent's view (fighters.gd sets it); may be null
var _reach: RefCounted                  # reach.gd (contact IK), null while the file does not exist
var _ragdoll: RefCounted                # ragdoll.gd (physics), null while the file does not exist

var _clip: Library.Clip
var _clip_name := ""
var _t := 0.0                           # game seconds since play()
var _ct := 0.0                          # clip seconds
var _speed := 1.0
var _loop := false
var _phase := Vector3.ZERO              # startup, active, recovery asked for
var _fresh_clip := true
var _u := 0.0                           # locomotion cycle 0..1
var _fade_t := 0.0
var _fade_dur := 0.0
var _clock := 0.0
var _vx := 0.0
var _vy := 0.0
var _grounded := true
var _crouch := false
var _loco_set := false
var _vxs := 0.0
var _lean := 0.0
var _lean_v := 0.0
var _spring := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])     # pitch roll yaw push: value, velocity
var _look: Variant = null
var _look_yaw := 0.0
var _look_pitch := 0.0
var _expr_override := ""
var _expr := ""
var _flash := 0.0
var _flash_color := Vector3.ONE
var _damage := 0.0
var _aura := 0.0
var _base_y := 0.0
var _has_base := false
var _drop := 0.0
var _feet: Array = [{}, {}]
var _cloth: Cloth                       # everything that swings
var _bodylife: Body                     # the motion that is this fighter's own
var _face: Face
var _real := 1.0 / 60.0                 # wall time of this frame: faces live through hitstop
var _carry := 0.0
var _points := {}
var _prev_points := {}
var _last_root := Vector3.ZERO
var _last_facing := 0.0
var _reset := true
var _started := false
var _weapon_len := Vector2(0.1, 0.1)
var _caps: Registries.CapGroup
var _idle: Library.Clip
var planted := [false, false]           # is each foot locked to the floor, [L, R]

# ---- build ------------------------------------------------------------------------------------------------------------

# Keep only the current scene in the loader cache for a quick rematch.
var _model_scene: PackedScene

static func path_for(fighter: String) -> String:
	return "res://fighters/models/%s/%s.glb" % [fighter, fighter]

## custom: a scene to use instead of fighters/models/<id>/<id>.glb (tests); is_model: false when it is the mannequin.
func build(fighter_index: int, fighter_id: String, custom: PackedScene = null, is_model := true) -> void:
	index = fighter_index
	_clear()
	id = fighter_id
	_lib = Library.shared()
	if facing == 0.0: facing = -1.0 if index else 1.0
	_body = Node3D.new(); _body.name = "Body"; add_child(_body)
	var path := path_for(id)
	var scene: PackedScene = custom
	if scene == null and ResourceLoader.exists(path): scene = load(path)
	_model_scene = scene if custom == null else null
	has_model = scene != null and (custom == null or is_model)
	if scene == null: scene = _lib.scene
	var root: Node3D = scene.instantiate()
	for a in root.find_children("*", "AnimationPlayer", true, false): a.free()
	_body.add_child(root)
	var found := root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty() or (found[0] as Skeleton3D).find_bone("hips") < 0:
		push_error("fighters: %s has no skeleton with a 'hips' bone, using the mannequin" % path)
		root.free(); has_model = false
		root = _lib.scene.instantiate()
		for a in root.find_children("*", "AnimationPlayer", true, false): a.free()
		_body.add_child(root)
		found = root.find_children("*", "Skeleton3D", true, false)
	_skel = found[0]
	_scale = 1.0 if has_model else HEIGHTS.get(id, 1.8) / 1.8
	_add_twist_bones()
	_setup_bones(root)
	_setup_meshes(root, path if custom == null and has_model else "")
	_setup_weapons()
	_cloth = Cloth.new()
	_cloth.build(self, _skel, _scale)
	_bodylife = Body.new()
	_bodylife.setup(id, index)
	_collide = Collide.new()
	_collide.setup(self)
	_matcher = Matcher.new()
	_matcher.setup(self)
	_layers = Layers.new()
	_layers.setup(self)
	_shown.clear(); _shown2.clear(); _shown_dt = 0.0
	_reach = _optional("reach")
	_ragdoll = _optional("ragdoll")
	_face = Face.new()
	_face.setup(_skel, id, index)
	_caps = Core.capsules.group("fighter%d" % index, CAPS.size())
	clips.clear()
	for full: String in _lib.clips:
		if full.contains("/") and not full.begins_with(id + "/"): continue
		var name := full.get_slice("/", 1) if full.contains("/") else full
		var c: Library.Clip = _lib.find(id, name)
		var limb: Variant = c.limb
		clips[name] = { duration = c.dur, strike = c.strike, recover = c.dur - c.recover if c.strike > 0.0 else 0.0, loop = c.loop, limb = limb }
	for k in POINTS: _points[k] = global_position
	_points.weapon = global_position; _points.weaponTip = global_position
	_prev_points = _points.duplicate()
	var reach := Weapons.tip(id)
	for e: Dictionary in _attach:
		if e.tip != null and e.name != "bazooka": reach = (e.tip as Vector3).z
	_weapon_len = Vector2(reach, reach)
	_idle = _lib.find(id, "idle")
	_clip = null; _clip_name = ""; _started = false; _reset = true
	play("idle", { fade = 0.0 })

## A layer another file provides: built and set up when the file is there, else null and nothing happens.
func _optional(file: String) -> RefCounted:
	var path := "res://fighters/anim/%s.gd" % file
	if not ResourceLoader.exists(path): return null
	var script := load(path) as GDScript
	if script == null or not script.can_instantiate(): return null
	var out: RefCounted = script.new()
	out.setup(self)
	return out

func _clear() -> void:
	join()
	_reach = null; _ragdoll = null; _matcher = null; _layers = null
	for c in _casters + _weapon_casters: Core.casters.remove(c)
	_casters.clear(); _weapon_casters.clear(); _blend_shapes.clear(); _binds.clear(); _attach.clear(); _stowed.clear(); _props.clear(); _hands.clear()
	_bone.clear(); _skinned = false; _solve_due = false
	if _skin_buf.is_valid(): Core.gpu.free_rid(_skin_buf); _skin_buf = RID()
	if _body: _body.free(); _body = null
	_materials.clear()                 # after the meshes that use them

func _exit_tree() -> void:
	join()
	for c in _casters + _weapon_casters: Core.casters.remove(c)

func _setup_bones(root: Node3D) -> void:
	# transform of the skeleton relative to the model root: body space is the model file's own space
	var to_root := Transform3D.IDENTITY
	var node: Node = _skel
	while node != root:
		if node is Node3D: to_root = (node as Node3D).transform * to_root
		node = node.get_parent()
	to_root = root.transform * to_root
	var sq := to_root.basis.get_rotation_quaternion()
	_to_skel = to_root.affine_inverse(); _sq_inv = sq.inverse()
	_n = _skel.get_bone_count()
	_parent.resize(_n); _lib_of.resize(_n); _rest.resize(_n); _offset.resize(_n); _p.resize(_n)
	_cinv.resize(_n); _pre.resize(_n); _post.resize(_n); _a.resize(_n); _from.resize(_n); _d.resize(_n)
	var grest: Array[Quaternion] = []; grest.resize(_n)
	var corr: Array[Quaternion] = []; corr.resize(_n)
	for b in _n:
		var name := _skel.get_bone_name(b)
		_parent[b] = _skel.get_bone_parent(b)
		_lib_of[b] = _lib.index.get(name, -1)
		if _lib_of[b] >= 0: _bone[name] = b
		var g := _skel.get_bone_global_rest(b)
		_rest[b] = to_root * g.origin
		grest[b] = sq * g.basis.get_rotation_quaternion()
		_a[b] = Quaternion.IDENTITY; _from[b] = Quaternion.IDENTITY; _d[b] = Quaternion.IDENTITY
		_p[b] = _rest[b]
	_order.clear()
	var done := {}
	while _order.size() < _n:
		for b in _n:
			if not done.has(b) and (_parent[b] < 0 or done.has(_parent[b])): _order.append(b); done[b] = true
	_hip_ratio = _rest[_bone.hips].y / _lib.hips_height
	# limbs that are not exactly on the T-pose are turned so that a pose points them the same way as the library's
	var aims := {}
	for s in ["L", "R"]:
		aims["clavicle" + s] = ["upperArm" + s]; aims["upperArm" + s] = ["foreArm" + s]; aims["foreArm" + s] = ["hand" + s]
		aims["hand" + s] = ["middle1" + s, "fingersA" + s]; aims["thigh" + s] = ["shin" + s]; aims["shin" + s] = ["foot" + s]
		for f in ["index", "middle", "ring", "pinky", "thumb"]:
			aims[f + "1" + s] = [f + "2" + s]; aims[f + "2" + s] = [f + "3" + s]
	for b in _order:
		var name := _skel.get_bone_name(b)
		var p := _parent[b]
		var c := Quaternion.IDENTITY
		var fixed := false
		for child: String in aims.get(name, []):
			if _bone.has(child):
				var have := _rest[_bone[child]] - _rest[b]
				var want: Vector3 = _lib.rest[_lib.index[child]] - _lib.rest[_lib.index[name]]
				if have.length() > 1e-4: c = Quaternion(want.normalized(), have.normalized()); fixed = true
				break
		if not fixed and p >= 0 and (_lib_of[b] < 0 or name.ends_with("3L") or name.ends_with("3R") or name.begins_with("fingers") or name.begins_with("weapon")): c = corr[p]
		corr[b] = c
		_cinv[b] = c.inverse()
		_post[b] = (c.inverse() * grest[b]).normalized()
		_pre[b] = ((grest[p].inverse() * corr[p]) if p >= 0 else sq.inverse()).normalized()
		_offset[b] = corr[p].inverse() * (_rest[b] - _rest[p]) if p >= 0 else _rest[b]
	_base.clear()
	for b in _order:
		if _lib_of[b] >= 0 or _parent[b] < 0: _base.append(b)
	_leg.clear()
	for s in ["L", "R"]: _leg.append([_bone["thigh" + s], _bone["shin" + s], _bone["foot" + s], _bone["toe" + s]])
	_feet = [_new_foot(), _new_foot()]
func _new_foot() -> Dictionary:
	return { lock = false, has = false, at = Vector2.ZERO, out = Vector2.ZERO, step = 1.0, from = Vector2.ZERO, lift = 0.0, ry = 0.0, rest = Vector2.ZERO, fix = 0.0, err = Vector2.ZERO }

func _setup_meshes(root: Node3D, model_path: String) -> void:
	var total := 0
	var meshes: Array[MeshInstance3D] = []
	var colors: Array = COLORS.get(id, COLORS.raiken)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null: continue
		var key := model_path + "::" + str(root.get_path_to(mi)) if not model_path.is_empty() else ""
		var mesh := _prepare_mesh(mi, key)
		if not key.is_empty(): mi.lod_bias = 0.5
		mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
		for s in mesh.get_surface_count(): _setup_material(mi, s, colors)
		if mi.mesh.get_blend_shape_count(): _blend_shapes.append(mi)
		var skin := mi.skin
		if skin == null: continue
		var bones := PackedInt32Array(); var xf: Array[Transform3D] = []
		for i in skin.get_bind_count():
			var b := skin.get_bind_bone(i)
			if b < 0: b = _skel.find_bone(skin.get_bind_name(i))
			bones.append(maxi(b, 0)); xf.append(skin.get_bind_pose(i))
		_binds.append({ mi = mi, base = total, bones = bones, xf = xf })
		meshes.append(mi)
		total += bones.size()
	_skin_data.resize(maxi(total, 1) * 3)
	_skin_data.fill(Vector4.ZERO)
	_skin_buf = Core.gpu.buffer("fighter%d.skin" % index, _skin_data.size() * 16)
	for e: Dictionary in _binds:
		if String((e.mi as MeshInstance3D).name).begins_with("haircards"): continue      # the locks below already cast the shadow
		for s in (e.mi as MeshInstance3D).mesh.get_surface_count():
			_casters.append(Core.casters.add({ name = "fighter%d" % index, mesh = e.mi.mesh, surface = s, skin = { bones = _skin_buf, base = e.base }, center = global_position, radius = 2.0, dynamic = true, visible = true }))
	posed = { meshes = meshes, bones = _skin_buf, base = 0 }

func _setup_material(mi: MeshInstance3D, surface: int, colors: Array, stand_in := true) -> void:
	var old := mi.get_active_material(surface)
	var m: ShaderMaterial
	if not has_model and stand_in:
		var k := surface
		if old and old.resource_name == "skin": k = 1
		elif old and old.resource_name == "accent": k = 2
		elif old and old.resource_name == "suit": k = 0
		var c: Color = colors[clampi(k, 0, 2)]
		m = ShaderMaterial.new(); m.shader = load("res://core/shading/hero.gdshader")
		m.set_shader_parameter("albedo", c.linear_to_srgb()); m.set_shader_parameter("skin", 1.0 if k == 1 else 0.0); m.set_shader_parameter("roughness", [0.82, 0.55, 0.45][clampi(k, 0, 2)])
	elif old and old.resource_name == "haircards":          # ribbons of fine hair, see fighters/models/source/haircards.py
		m = ShaderMaterial.new(); m.shader = load("res://fighters/anim/hair.gdshader"); m.set_shader_parameter("strands", load("res://fighters/models/hair/strands.png"))
	elif old is BaseMaterial3D:
		# the core has no Godot lights, so an imported material would be black: the same textures under the character lighting
		var b := old as BaseMaterial3D
		m = ShaderMaterial.new(); m.shader = load("res://fighters/anim/model.gdshader")
		m.set_shader_parameter("albedo_color", b.albedo_color)
		if b.albedo_texture: m.set_shader_parameter("albedo_tex", b.albedo_texture)
		if b.normal_enabled and b.normal_texture: m.set_shader_parameter("normal_tex", b.normal_texture); m.set_shader_parameter("normal_amount", b.normal_scale)
		if b.roughness_texture: m.set_shader_parameter("rough_tex", b.roughness_texture); m.set_shader_parameter("rough_channel", _channel(b.roughness_texture_channel))
		m.set_shader_parameter("roughness", b.roughness); m.set_shader_parameter("metallic", b.metallic)
		if b.metallic_texture: m.set_shader_parameter("metal_tex", b.metallic_texture); m.set_shader_parameter("metal_channel", _channel(b.metallic_texture_channel))
		var occ: Texture2D = b.ao_texture if b.ao_enabled and b.ao_texture else b.roughness_texture   # the red channel of an ORM map
		if occ: m.set_shader_parameter("ao_tex", occ); m.set_shader_parameter("ao_on", 1.0)
		var mask := _mask(id)
		if mask: m.set_shader_parameter("mask_tex", mask); m.set_shader_parameter("mask_on", 1.0)
		if b.emission_enabled and b.emission_texture: m.set_shader_parameter("glow_tex", b.emission_texture); m.set_shader_parameter("glow", 1.0)
		m.set_shader_parameter("hair_flow", 1.0 if mi.get_parent().find_child("haircards*", false, false) else 0.0)
		var n := b.resource_name.to_lower()
		m.set_shader_parameter("skin", 1.0 if n.contains("skin") or n.contains("face") else 0.0)
		m.set_shader_parameter("hair", 1.0 if n.contains("hair") else 0.0)
	elif old is ShaderMaterial:
		m = old
	if m:
		mi.set_surface_override_material(surface, m)
		if stand_in or mi.is_inside_tree(): _materials.append(m)

static var _masks := {}

## fighters/models/<id>/<id>_mask.png (R skin, G hair, B eyes), with mipmaps whatever its import settings say.
static func _mask(fighter: String) -> Texture2D:
	if _masks.has(fighter):
		var current: Texture2D = _masks[fighter].get_ref()
		if current: return current
	var path := "res://fighters/models/%s/%s_mask.png" % [fighter, fighter]
	var out: Texture2D = null
	if ResourceLoader.exists(path):
		var img: Image = (load(path) as Texture2D).get_image()
		if img.is_compressed(): img.decompress()
		img.generate_mipmaps()
		out = ImageTexture.create_from_image(img)
	if out: _masks[fighter] = weakref(out)
	return out

static func _channel(c: int) -> Vector4:
	return [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.33, 0.33, 0.34, 0)][c]

## Converting a skin only changes weights or vertex storage. Keep the
## imported index levels so wide attack shots need fewer triangles.
static func _surface_lods(mesh: Mesh, surface: int) -> Dictionary:
	var raw := RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
	var lods := {}
	if not raw.has("lods") or raw.get("index_count", 0) == 0: return lods
	var narrow: bool = raw.index_data.size() == 2 * raw.index_count
	for level: Dictionary in raw.lods:
		var data: PackedByteArray = level.index_data
		var indices := PackedInt32Array()
		if narrow:
			indices.resize(data.size() / 2)
			for i in indices.size(): indices[i] = data.decode_u16(i * 2)
		else:
			indices = data.to_int32_array()
		lods[level.edge_length] = indices
	return lods

## The shadow map reads positions as float3 and four weights per vertex. Imports that compressed them are rebuilt here.
static func _uncompressed(mesh: Mesh) -> Mesh:
	var bad := false
	for s in mesh.get_surface_count():
		var fmt: int = (mesh as ArrayMesh).surface_get_format(s) if mesh is ArrayMesh else RenderingServer.mesh_get_surface(mesh.get_rid(), s).format
		if fmt & (RenderingServer.ARRAY_FLAG_COMPRESS_ATTRIBUTES | RenderingServer.ARRAY_FLAG_USE_8_BONE_WEIGHTS): bad = true
	if not bad: return mesh
	var out := ArrayMesh.new()
	for i in mesh.get_blend_shape_count(): out.add_blend_shape((mesh as ArrayMesh).get_blend_shape_name(i))
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var shapes := mesh.surface_get_blend_shape_arrays(s)
		var verts: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if arrays[Mesh.ARRAY_BONES] != null and (arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size() == verts * 8:
			var b: PackedInt32Array = arrays[Mesh.ARRAY_BONES]; var w: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var b4 := PackedInt32Array(); var w4 := PackedFloat32Array(); b4.resize(verts * 4); w4.resize(verts * 4)
			for v in verts:
				var list := []
				for k in 8: list.append([w[v * 8 + k], b[v * 8 + k]])
				list.sort_custom(func(x, y): return x[0] > y[0])
				var sum := 0.0
				for k in 4: sum += list[k][0]
				for k in 4: w4[v * 4 + k] = list[k][0] / maxf(sum, 1e-6); b4[v * 4 + k] = list[k][1]
			arrays[Mesh.ARRAY_BONES] = b4; arrays[Mesh.ARRAY_WEIGHTS] = w4
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, shapes, _surface_lods(mesh, s))
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, (mesh as ArrayMesh).surface_get_name(s))
	return out

func _setup_weapons() -> void:
	for e: Dictionary in Weapons.attach(id, _skel):
		_attach.append(e)
		# the file is drawn along the shaft the clips aim (and collision, tip points and grip2 use): _d of the weapon bone.
		# A model whose hand is turned off the T-pose has that turn in the bone, so it is undone together with the rest.
		((e.node as Node3D).get_child(0) as Node3D).transform.basis = Basis(_post[_skel.find_bone(e.bone)].inverse())
		_dress(e)
	# one more of each thing that is worn when not held
	var stow: Dictionary = Weapons.STOW.get(id, {})
	for w: Array in Weapons.SETS.get(id, []):
		if not stow.has(w[1]) or _stowed.any(func(e): return e.name == w[1]): continue
		var made := Weapons.make(w)
		var holder := Node3D.new(); holder.name = "worn_" + str(w[1]); holder.add_child(made[0]); _body.add_child(holder)
		var e := Weapons.entry_for(made[0], holder, w, made[1])
		e.place = stow[w[1]]
		_stowed.append(e)
		_dress(e)
	if stow.has("knife"):          # the empty sheath stays where the knife lives
		var w := ["weaponR", "knife_sheath", -0.068, 0.235, 0.012]
		var made := Weapons.make(w)
		if made[1]:
			var holder := Node3D.new(); holder.name = "worn_knife_sheath"; holder.add_child(made[0]); _body.add_child(holder)
			var e := Weapons.entry_for(made[0], holder, w, true)
			e.place = stow.knife; e.always = true; e.point = 0.235; e.butt = -0.068
			_stowed.append(e)
			_dress(e)
	# and every free object this fighter's clips move
	for full: String in _lib.clips:
		if full.contains("/") and not full.begins_with(id + "/"): continue
		for item: String in _lib.clips[full].props.values():
			if _props.has(item): continue
			var w := ["prop", item, -0.3, 0.3, 0.15]
			for all: Array in Weapons.SETS.values():
				for known: Array in all:
					if known[1] == item: w = known
			var made := Weapons.make(w)
			var holder := Node3D.new(); holder.name = "prop_" + item; holder.add_child(made[0]); holder.visible = false; _body.add_child(holder)
			var e := Weapons.entry_for(made[0], holder, w, made[1])
			_props[item] = e
			_dress(e)

## Lighting and shadows for a carried or worn thing.
func _dress(e: Dictionary) -> void:
	for m: MeshInstance3D in e.meshes:
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh := _uncompressed(m.mesh)
		if mesh != m.mesh: m.mesh = mesh
		if e.file:
			for s in mesh.get_surface_count(): _setup_material(m, s, [], false)
		for s in mesh.get_surface_count():
			_weapon_casters.append(Core.casters.add({ name = "weapon%d" % index, mesh = mesh, surface = s, node = m, center = global_position, radius = 2.2, dynamic = true, visible = true }))

## prop1..prop4 under the root, for models exported without them.
func _add_prop_bones() -> void:
	for k in 4:
		var name := "prop%d" % (k + 1)
		if _skel.find_bone(name) >= 0: continue
		var b := _skel.add_bone(name)
		_skel.set_bone_parent(b, _skel.find_bone("root"))
		_skel.set_bone_rest(b, Transform3D.IDENTITY)
		_skel.reset_bone_pose(b)

## What is in the hands now, as the collision pass needs it: [bone, butt, tip, radius, item].
func held_weapons() -> Array:
	var out := []
	for e: Dictionary in _attach:
		if _hands.get(e.bone, "") == e.name: out.append([e.bone, e.butt, e.point, e.radius, e.name])
	return out

## Where the second hand is wanted on the shaft, when the clip holds with both and the weapon has a second grip.
func second_grip() -> Variant:
	if _grip_w < 0.3: return null
	for e: Dictionary in _attach:
		if e.grip2 != null and _hands.get(e.bone, "") == e.name:
			return _grip_point(e)
	return null

## Worn things follow the body, free objects follow the clip.
func _place_things() -> void:
	var out_of_hand := {}
	for item: String in _hands.values(): out_of_hand[item] = true
	for name: String in _props:
		(_props[name].node as Node3D).visible = false
	for bone: String in _clip.props:
		var k := bone.right(1).to_int() - 1
		var tr := _clip.prop_scale[k]
		var e: Variant = _props.get(_clip.props[bone])
		if e == null or tr < 0 or _clip.prop_pos[k] < 0: continue
		var size := _clip.anim.scale_track_interpolate(tr, _ct).x
		if size < 0.01: continue
		var at := _clip.anim.position_track_interpolate(_clip.prop_pos[k], _ct) * _hip_ratio
		var rt := _clip.rot[_lib.index[bone]]
		var q := _clip.anim.rotation_track_interpolate(rt, _ct) if rt >= 0 else Quaternion.IDENTITY
		var node := e.node as Node3D
		node.transform = Transform3D(Basis(q).scaled_local(Vector3.ONE * size), at)
		node.visible = true
		out_of_hand[e.name] = true
	for e: Dictionary in _stowed:
		var node := e.node as Node3D
		node.visible = e.get("always", false) or not out_of_hand.has(e.name)
		if not node.visible: continue
		var place: Array = e.place
		var b: int = _bone[place[0]]
		var trunk: Dictionary = _collide.caps[place[0]]
		var rel: Vector3 = place[1]
		var side: float = ((trunk.b as Vector3) - (trunk.a as Vector3)).length() * 0.5 + trunk.r
		var off := Vector3(rel.x * side, rel.y * _hip_ratio, rel.z * (trunk.r + 0.015) + ((trunk.a as Vector3).z))
		var dir: Vector3 = (place[2] as Vector3).normalized()
		var basis := Basis(Quaternion(Vector3(0, 0, 1), dir))
		if e.name == "jian" and id == "lingyu": off.y += sin(_clock * 2.1) * 0.04
		var d := _d[b]
		node.transform = Transform3D(Basis(d) * basis, _p[b] + d * off - d * (basis * Vector3(0, 0, (e.point + e.butt) * 0.5)))

# ---- the interface ----------------------------------------------------------------------------------------------------

## True when this fighter has a clip of that name, shared or their own.
func has_clip(name: String) -> bool:
	return (_lib if _lib else Library.shared()).find(id, name) != null

func play(clip: String, o := {}) -> void:
	var name := clip
	# the gunman's second signature is the bazooka when it is timed like a move, the reload when it is not
	if clip == "sig2" and not o.has("startup") and _lib.clips.has(id + "/sig2Reload"): name = "sig2Reload"
	var c: Library.Clip = _lib.find(id, name)
	if c == null: return
	var restart: Variant = o.get("restart")
	var matched: bool = _matcher != null and _started and not _reset and o.get("fade", 1.0) > 0.0 and Core.toggles.get("anim_match", true)
	if matched and name in Matcher.LOCO:
		var vx := _vx * facing / _scale
		var got: Variant = _matcher.request(self, name, vx, facing != _last_facing)
		if got == null:
			if _matcher.want == name: _clip_name = clip
			return
		_switch(got[0], clip, got[1], got[2], o)
		return
	if _matcher: _matcher.want = name if name in Matcher.LOCO else ""
	if c == _clip and restart != true and (restart == false or c.loop or o.get("loop", false) or HELD.has(clip) or _t < (_phase.x if c.strike > 0.0 else 0.05)):
		_speed = o.get("speed", _speed)
		return
	var from := _clip
	var entry: float = _matcher.entry(self, c) if matched and c.strike > 0.0 else 0.0
	_clip = c; _clip_name = clip
	_entry = entry
	_speed = o.get("speed", 1.0)
	# a part of an ultimate lasts exactly what the rules ask, whatever length the clip was made at
	if o.has("length") and not c.loop and (c.strike <= 0.0 or not o.has("startup")): _speed = c.dur / maxf(float(o.length), 0.01)
	_loop = o.get("loop", c.loop)
	_t = 0.0; _ct = 0.0; _fresh_clip = true
	_landed = 0; _ahead = 0.0
	var fade: float = o.get("fade", c.fade)
	if c.strike > 0.0:
		_phase = Vector3(maxf(0.02, o.get("startup", c.strike)), maxf(0.01, o.get("active", c.recover - c.strike)), maxf(0.05, o.get("recovery", c.dur - c.recover)))
		fade = minf(fade, _phase.x * 0.8)
	elif from and from.strike == 0.0 and c.expr != "hurt" and (from.name.contains("knockdown") or from.name.contains("launch") or from.name.contains("lose")):
		fade = maxf(fade, 0.22)          # off the floor or out of a tumble: more time to travel
	if from and from.name.contains("launch") and c.name.contains("knockdown"): fade = maxf(fade, 0.16)
	if from and clip == "run" and from != c: fade = maxf(fade, 0.2)        # the lean builds up over the first stride
	if from and c.name.ends_with("land") and from.name.ends_with("fall"): fade = maxf(fade, 0.11)
	if c.cycle > 0.0 and (from == null or from.cycle <= 0.0): _u = 0.3 if clip == "walkB" else 0.02
	# inertialize: keep the difference between the last pose and the new clip, and let it die away
	if matched and fade > 0.0:
		_inertialize(fade, c.strike > 0.0)
	elif _started and fade > 0.0:
		var hips := _hips
		var cur: Array[Quaternion] = _a.duplicate()
		_sample()
		for b in _base: _from[b] = (cur[b] * _a[b].inverse()).normalized()
		_from_hips = hips - _hips
		_a = cur; _hips = hips
		_fade_t = 0.0; _fade_dur = fade
	else: _fade_dur = 0.0
	if _started and (KICKS.has(clip) or clip == "land" or clip == "knockdown"): _bodylife.jolt(1.0 if clip in ["hitHeavy", "knockdown", "launch"] else 0.6)
	if _started and KICKS.has(clip):
		var k: Array = KICKS[clip]
		_kick(k[0] * k[1], 0.0, (1.0 if index else -1.0) * 0.7 * k[1], -0.5 * k[1])

## Carry on in another clip from where the body is (the in-between: chosen by the matcher).
func _switch(c: Library.Clip, asked: String, at: float, fade: float, o: Dictionary) -> void:
	_clip = c; _clip_name = asked
	_speed = o.get("speed", 1.0)
	_loop = c.loop
	_entry = 0.0
	_t = 0.0 if c.cycle > 0.0 else at
	_u = at / c.dur if c.cycle > 0.0 else _u
	_ct = at
	_fresh_clip = true
	if fade > 0.0: _inertialize(fade, false)
	else: _fade_dur = 0.0

## Hand the pose on screen, and how fast it was moving, to the matcher; it dies away into the new clip over `fade`.
func _inertialize(fade: float, strict: bool) -> void:
	var a: Array[Quaternion] = []; a.resize(_n)
	var b: Array[Quaternion] = []; b.resize(_n)
	var t0 := (_u * _clip.dur) if _clip.cycle > 0.0 else (_clip_time() if _clip.strike > 0.0 else _ct)
	var dt := maxf(1.0 / 120.0, _dt_last)
	var t1 := t0 + dt
	if _clip.cycle > 0.0: t1 = fposmod(t1, _clip.dur)
	else: t1 = minf(t1, _clip.dur)
	a.fill(Quaternion.IDENTITY); b.fill(Quaternion.IDENTITY)
	var h0 := _sample_clip(_clip, t0, a)
	var h1 := _sample_clip(_clip, t1, b)
	_matcher.begin(self, a, b, h0, h1, dt, fade, strict)
	# the old, stateless fade is not used for this change
	_fade_dur = 0.0

## A shock wave at pos blows hair and cloth away from it.
func gust(pos: Vector3, power: float, reach := 4.0) -> void:
	var dx := global_position.x - pos.x
	var k := maxf(0.0, 1.0 - absf(dx) / reach)
	if k > 0.0: _cloth.gust(Vector3((-1.0 if dx < 0.0 else 1.0) * power * k * 0.12, power * k * 0.02, 0))

## Cloth and hair back to rest (a cut, a new round).
func settle() -> void:
	if _cloth: _cloth.reset()

## Directional hit impulse on the spine. dir: world direction the fighter is pushed. point: where the blow landed (world),
## the chest when the caller does not know.
func impulse(dir: Vector3, power := 0.5, point: Variant = null) -> void:
	if _ragdoll and Core.toggles.get("anim_ragdoll", true): _ragdoll.hit(point if point != null else get_point("chest"), dir, power)
	if _layers and Core.toggles.get("anim_layers", true): _layers.hit(self, point if point != null else get_point("chest"), dir, power)
	var fwd := dir.x * facing
	var side := -dir.z
	var k := 2.0 + power * 5.0
	_kick(fwd * k - dir.y * power * 2.0, side * k * 0.7, (side + (0.4 if index else -0.4)) * k * 0.5, fwd * power * 1.4)

func set_locomotion(o: Dictionary) -> void:
	_vx = o.get("vx", 0.0); _vy = o.get("vy", 0.0); _grounded = o.get("grounded", true); _crouch = o.get("crouch", false); _loco_set = true

func look_at_point(p: Variant) -> void: _look = p
func set_flash(color: Vector3, amount: float) -> void: _flash_color = color; _flash = amount
func set_aura(level: float) -> void: _aura = level
func set_damage(x: float) -> void: _damage = x
func set_expression(n: String) -> void: _expr_override = "" if n == "neutral" else n
func get_point(name: String) -> Vector3: return _points.get(name, _points.get("pelvis", global_position))
func get_prev_point(name: String) -> Vector3: return _prev_points.get(name, get_point(name))
## Name of the running clip and the seconds into it (tests and tools).
func clip_state() -> Dictionary: return { name = _clip_name, key = _clip.name, time = _ct, played = _t }

func _kick(pitch: float, roll: float, yaw: float, push: float) -> void:
	_spring[1] += pitch * 90.0; _spring[3] += roll * 90.0; _spring[5] += yaw * 90.0; _spring[7] += push

# ---- sampling ---------------------------------------------------------------------------------------------------------

## Game time to clip time: the strike lands exactly at `startup`, the active frames end at startup + active.
func _clip_time() -> float:
	var c := _clip
	if c.strike <= 0.0:
		var t := _t * _speed
		if _loop: return fposmod(t, c.dur)
		return minf(t, c.dur)
	var S := _phase.x; var A := _phase.y; var R := _phase.z
	var t := _t * _speed
	if t <= S: return lerpf(_entry, c.strike, t / S)          # a late start in the wind-up, the strike unmoved
	if _loop:          # a held move (a beam firing): keep repeating the active part
		var lo := c.strike + 0.14
		var x := c.strike + (t - S)
		return x if x < c.recover else lo + fposmod(x - lo, maxf(0.1, c.recover - lo))
	if t <= S + A: return c.strike + (t - S) / A * (c.recover - c.strike)
	return minf(c.dur, c.recover + (t - S - A) / R * (c.dur - c.recover))

func _sample_clip(c: Library.Clip, t: float, q: Array[Quaternion]) -> Vector3:
	var a := c.anim
	var rot := c.rot
	for b in _base:
		var l := _lib_of[b]
		var tr := rot[l] if l >= 0 else -1
		q[b] = a.rotation_track_interpolate(tr, t) if tr >= 0 else Quaternion.IDENTITY
	var h: Vector3 = _rest[_bone.hips]
	if c.hips >= 0: h += (a.position_track_interpolate(c.hips, t) - _lib.rest[_lib.index.hips]) * _hip_ratio
	return h

func _sample() -> void:
	var c := _clip
	_ct = _u * c.dur if c.cycle > 0.0 else _clip_time()
	_hips = _sample_clip(c, _ct, _a)
	# walking slowly, or easing to a stop: less of the stride, more of the stance
	if c.cycle > 0.0 and _loco_set and c.speed < 5.0:
		var w := clampf(absf(_vx) / 1.4, 0.0, 1.0)
		if w < 0.999 and _idle:
			var q: Array[Quaternion] = []; q.resize(_n)
			var h := _sample_clip(_idle, fposmod(_clock, _idle.dur), q)
			for b in _base: _a[b] = q[b].slerp(_a[b], w)
			_hips = h.lerp(_hips, w)

# ---- the frame --------------------------------------------------------------------------------------------------------

## One frame.
func step(dt: float, real_dt: float) -> void:
	pose(dt, real_dt)
	swing()
	finish()

var _now := 0.0                         # the fighter's own dt of this frame
var _xf := Transform3D.IDENTITY

## Called for the attacker when its hit lands (fighters.gd). The rules stop time on the tick of the hit, a tick or two
## before the pose has arrived: only the picture runs on, on wall time, to exactly the strike, and holds there.
func landed() -> void: _landed = 2

func _run_on(real_dt: float) -> float:
	if _landed <= 0 or _clip.strike <= 0.0 or _fresh_clip: return 0.0
	var game: Variant = Core.mod.get("game")
	if game != null:
		var state: Variant = game.get("state"); var sim: Variant = game.get("sim")
		if (state != null and state.paused) or (sim != null and sim.freeze_t > 0): return 0.0
	_landed = 1
	var step := clampf(_phase.x / maxf(_speed, 0.01) - _t, 0.0, real_dt)
	_ahead += step
	return step

## Clips, layers, feet and the body's points.
func pose(dt: float, real_dt: float) -> void:
	if _clip == null: return
	var sdt := dt * time_scale
	if sdt <= 0.0: sdt = _run_on(real_dt)
	elif _landed > 0: _landed -= 1
	_clock += real_dt
	_real = real_dt
	var root := global_position
	if facing != _last_facing or root.distance_squared_to(_last_root) > 1.4:
		_reset = true
	_last_facing = facing; _last_root = root
	if _reset:
		_shown_dt = 0.0; _entry = 0.0; _shown.clear(); _shown2.clear()
		if _matcher and facing == _last_facing: _matcher.reset()
		if _layers: _layers.reset()
		_has_base = false; _drop = 0.0; _grip_w = 0.0; _carry = 0.0 if _clip.weapon else 1.0
		_feet = [_new_foot(), _new_foot()]
		if _reach: _reach.reset()
		if _ragdoll: _ragdoll.reset()

	var c := _clip
	if _fresh_clip: _fresh_clip = false          # the frame that asked for the move shows its first pose
	elif sdt > 0.0:
		var wait := 0.0
		if _ahead > 0.0 and time_scale > 0.0: wait = minf(sdt, _ahead); _ahead -= wait
		_t += sdt - wait
		if c.cycle > 0.0:
			var nominal := c.speed * (-1.0 if _clip_name == "walkB" else 1.0)
			var v := nominal
			if _loco_set: v = _vx / _scale if absf(_vx) > 0.25 else nominal * 0.3
			if c.speed < 5.0 and _clip_name == "walkB": v = -absf(v)
			_u = fposmod(_u + v * sdt / (c.cycle * _hip_ratio) * _speed, 1.0)
		elif _matcher and not c.root.is_empty() and _t * _speed >= c.dur - 0.001 and Core.toggles.get("anim_match", true):
			var got: Variant = _matcher.follow(self, _vx * facing / _scale)
			if got != null:
				_switch(got[0], _clip_name, got[1], got[2], {})
				_fresh_clip = false
				c = _clip
		elif not _loop and c.then != "" and _t * _speed >= (c.dur if c.strike <= 0.0 else _phase.x + _phase.y + _phase.z) + 0.001:
			play(c.then)
			_fresh_clip = false
			c = _clip
	_sample()

	if _fade_dur > 0.0:
		_fade_t += sdt
		var u := _fade_t / _fade_dur
		if u >= 1.0: _fade_dur = 0.0
		else:
			var w := (1.0 - u) * (1.0 - u) * (1.0 + 2.0 * u)
			for b in _base: _a[b] = Quaternion.IDENTITY.slerp(_from[b], w) * _a[b]
			_hips += _from_hips * w

	if _matcher:
		if Core.toggles.get("anim_match", true): _matcher.apply(self, sdt)
		var vx := _vx * facing / _scale
		_matcher._speed_v += ((vx - _matcher._speed) * 196.0 - _matcher._speed_v * 28.0) * minf(sdt, 1.0 / 30.0)
		_matcher._speed += _matcher._speed_v * minf(sdt, 1.0 / 30.0)
	_contact = -1
	if _layers and Core.toggles.get("anim_layers", true): _contact = _layers.apply(self, sdt)
	if sdt > 0.0:
		_shown2.assign(_shown); _shown2_hips = _shown_hips
		_shown.assign(_a); _shown_hips = _hips; _shown_dt = sdt; _dt_last = sdt

	_procedural(sdt, real_dt)

	# the body rides the ground under the root, lightly smoothed; the feet find their own ground
	var gh := Core.ground(root.x, root.z)
	if not _has_base: _base_y = gh; _has_base = true
	else: _base_y += (gh - _base_y) * minf(1.0, real_dt * 30.0)
	_body.position.y = _base_y
	_body.basis = Basis(Vector3(0, 0, -_scale), Vector3(0, _scale, 0), Vector3(facing * _scale, 0, 0))
	var xf := _body.global_transform
	_legs(sdt, xf, root)
	_forward(sdt, xf)
	_hands = Weapons.held(id, _clip, _ct)
	_ground_weapon()
	_level_guns()
	_collide.solve_first(self, sdt)
	_two_hands()
	if _reach and Core.toggles.get("anim_reach", true): _reach.apply(self, sdt)
	if _ragdoll and Core.toggles.get("anim_ragdoll", true): _ragdoll.apply(self, sdt)
	_collide.solve_arms(self)
	_place_things()
	_body_points(xf)
	if _reset: _cloth.reset()
	_now = sdt; _xf = xf

## Cloth and hair. Threaded, the bones show the points the worker finished since the last frame and a new frame is handed
## to it: one frame of lag in the swing, none in the bones' place. Tests call it straight through.
var threaded := false
var _task := -1

func swing() -> void:
	if _clip == null: return
	var on: bool = Core.toggles.get("cloth", true)
	join()
	if not threaded or _reset or not _started or _cloth.count() == 0:
		_cloth.step(self, _now, _xf, on)
		return
	_cloth.apply(self)
	_cloth.prepare(self, _now, _xf, on)
	_solve_due = true          # solved on the worker, together with the shadow skin, at the end of finish()

func join() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

var _solve_due := false
var _skinned := false                   # _skin_bytes holds a finished pose
var _skin_bytes := PackedByteArray()
var _to_skel := Transform3D.IDENTITY    # body space -> skeleton space
var _sq_inv := Quaternion.IDENTITY

func _work(d: Array[Quaternion], p: PackedVector3Array, worlds: Array[Transform3D], solve: bool) -> void:
	if solve: _cloth.solve()
	_skin(d, p, worlds)

## Shadow skin, 3 rows per bind, world space. Worked out from the pose itself, so it can run off the main thread.
func _skin(d: Array[Quaternion], p: PackedVector3Array, worlds: Array[Transform3D]) -> void:
	var at: Array[Transform3D] = []
	at.resize(_n)
	for b in _n: at[b] = Transform3D(Basis((_sq_inv * d[b] * _post[b]).normalized()), _to_skel * p[b])
	var o := 0
	for k in _binds.size():
		var e: Dictionary = _binds[k]
		var world := worlds[k]
		var bones: PackedInt32Array = e.bones
		var binds: Array[Transform3D] = e.xf
		for i in bones.size():
			var m := world * at[bones[i]] * binds[i]
			var bx := m.basis.x; var by := m.basis.y; var bz := m.basis.z; var mo := m.origin
			_skin_data[o] = Vector4(bx.x, by.x, bz.x, mo.x); _skin_data[o + 1] = Vector4(bx.y, by.y, bz.y, mo.y); _skin_data[o + 2] = Vector4(bx.z, by.z, bz.z, mo.z)
			o += 3
	_skin_bytes = _skin_data.to_byte_array()
	_skinned = true

## Bones, shadow skin and casters.
func finish() -> void:
	if _clip == null: return
	_twist()
	_write(_xf)
	# shadow skin: on the worker when there is one (the shadow is then a frame behind, like the swing), else here
	var worlds: Array[Transform3D] = []
	for e: Dictionary in _binds: worlds.append((e.mi as MeshInstance3D).global_transform)
	if threaded and not _reset and _started:
		if _skinned: Core.gpu.write(_skin_buf, _skin_bytes)
		_task = WorkerThreadPool.add_task(_work.bind(_d.duplicate(), _p.duplicate(), worlds, _solve_due), true, "fighter")
	else:
		if _solve_due: _cloth.solve()
		_skin(_d, _p, worlds)
		Core.gpu.write(_skin_buf, _skin_bytes)
	_solve_due = false
	_face.step(self, _real)
	_reset = false
	_started = true

func _procedural(dt: float, real_dt: float) -> void:
	var chest: int = _bone.chest; var spine: int = _bone.spine; var head: int = _bone.head; var neck: int = _bone.neck
	var pitch_c := 0.0; var pitch_s := 0.0; var roll := 0.0; var yaw_c := 0.0
	# breathing, slower and deeper for the big ones
	if _clip_name != "knockdown" and not Core.toggles.get("anim_alive", true):
		var heavy := id == "enma" or id == "gozan"
		var br := sin(_clock * (1.7 if heavy else 2.6))
		pitch_c += br * (-1.2 if heavy else -0.7)
		var ua: int = _bone.upperArmL; var ub: int = _bone.upperArmR
		_a[ua] = Quaternion(Vector3.FORWARD, br * -0.008) * _a[ua]; _a[ub] = Quaternion(Vector3.FORWARD, br * 0.008) * _a[ub]
	if dt > 1e-5:
		var prev := _vxs
		_vxs += (_vx - _vxs) * minf(1.0, dt * 18.0)
		var goal := clampf((_vxs - prev) / dt * 0.28, -13.0, 13.0)
		var h := minf(dt, 1.0 / 30.0)
		_lean_v += ((goal - _lean) * 140.0 - _lean_v * 18.0) * h
		_lean += _lean_v * h
		var steps := ceili(dt * 120.0)
		var s := dt / steps
		for i in steps:
			for k in [0, 2, 4, 6]:
				_spring[k + 1] += (-_spring[k] * 300.0 - _spring[k + 1] * 17.0) * s
				_spring[k] += _spring[k + 1] * s
	if _grounded: pitch_s += _lean * 0.6; pitch_c += _lean * 0.3
	var p := _spring[0]; var r := _spring[2]; var y := _spring[4]
	pitch_s += p * 0.45; pitch_c += p * 0.55; roll += r * 0.5; yaw_c += y * 0.7
	var hd_pitch := p * 0.35; var hd_roll := r * 0.1; var hd_yaw := y * 0.1
	_hips.x += clampf(_spring[6], -0.2, 0.2) * 0.1
	_hips.z += clampf(_spring[6], -0.2, 0.2) * 0.35
	# held at contact: shudder on real time
	if time_scale == 0.0:
		var t := _clock * 190.0
		var hurt := 1.0 if _clip.expr == "hurt" else 0.25
		_hips.x += sin(t) * 0.011 * hurt
		yaw_c += sin(t * 1.31) * 1.8 * hurt
		hd_roll += sin(t * 0.83) * 2.4 * hurt
	_a[spine] = _euler(0.0, pitch_s, roll) * _a[spine]
	_a[chest] = _euler(yaw_c, pitch_c, roll) * _a[chest]
	_a[head] = _euler(hd_yaw, hd_pitch, hd_roll) * _a[head]
	_bodylife.apply(self, dt)

static func _euler(yaw: float, pitch: float, roll: float) -> Quaternion:
	return Quaternion.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), deg_to_rad(roll)))

## Keeps grounded feet where they are in the world (a foot whose target drifts too far takes a small step), puts them on the
## ground, lowers the pelvis until both reach, and re-solves knees.
func _legs(dt: float, xf: Transform3D, root: Vector3) -> void:
	var hips: int = _bone.hips
	var base: int = _parent[hips]
	var bd := Quaternion.IDENTITY
	if base >= 0: bd = _a[base]
	var hd := bd * _a[hips]
	var contact := 0
	if not _clip.contact.is_empty():
		contact = _clip.contact[clampi(int(_ct * 60.0), 0, _clip.contact.size() - 1)]
	if _contact >= 0: contact = _contact
	var on_floor := _grounded and root.y < 0.03 and _clip.plant and not (absf(_vx) > 3.5 and _clip.cycle <= 0.0)
	var walking := _clip.cycle > 0.0 or absf(_vx) > 2.5
	var chain := []
	var need := 0.0                      # pelvis drop that keeps the knees soft, and the one without which a foot would leave its lock
	var must := 0.0
	var inv := xf.affine_inverse()
	for i in 2:
		var leg: Array = _leg[i]
		var th: int = leg[0]; var sh: int = leg[1]; var ft: int = leg[2]; var toe: int = leg[3]
		var td := hd * _a[th]
		var tp: Vector3 = _hips + hd * _offset[th]
		var sd := td * _a[sh]
		var sp := tp + td * _offset[sh]
		var fd := sd * _a[ft]
		var fp := sp + sd * _offset[ft]
		var ball := fp + fd * _offset[toe]
		var w := xf * ball
		var f: Dictionary = _feet[i]
		var want := Vector2(w.x, w.z)
		var out := want
		var lift := 0.0
		var on := on_floor and (contact & (1 << i)) != 0
		if on:
			if f.lock and f.step >= 1.0 and _bodylife.fidget == i and _clip_name == "idle":
				f.step = 0.0; f.from = f.at; f.lift = 0.022; _bodylife.fidget = -1
			if not f.lock:
				# land where the foot already is, then step if that is not where the pose wants it
				f.at = want + (f.rest as Vector2) if f.has else want
				if (f.at as Vector2).distance_to(want) > 0.2: f.at = want
				f.lock = true; f.step = 1.0
			var err := (f.at as Vector2).distance_to(want)
			if f.step >= 1.0:
				var limit := 0.2 if walking else 0.09
				if err > 1.2: f.at = want
				elif err > limit and (_feet[1 - i].step >= 1.0 or err > 0.35):
					f.step = 0.0; f.from = f.at; f.lift = minf(0.09, err * 0.3)
			if f.step < 1.0:
				f.step = minf(1.0, f.step + dt / 0.11)
				var u: float = f.step * f.step * (3.0 - 2.0 * f.step)
				out = (f.from as Vector2).lerp(want, u)
				lift = sin(PI * f.step) * f.lift
				if f.step >= 1.0: f.at = out
			else: out = f.at
			f.rest = Vector2.ZERO
		else:
			# leaving the ground: carry the offset from the lock and let it die away
			if f.lock: f.rest = f.err; f.lock = false; f.step = 1.0
			f.rest = (f.rest as Vector2) * exp(-dt * 20.0)
			if (f.rest as Vector2).length() > 1.0: f.rest = Vector2.ZERO
			out = want + (f.rest as Vector2)
		planted[i] = on and f.step >= 1.0
		f.err = (out - want).limit_length(0.12) if on else f.err
		f.out = out; f.has = true
		var ground := Core.ground(out.x, out.y) - _base_y
		var near := 1.0 if on else 1.0 - clampf((ball.y - 0.08) / 0.35, 0.0, 1.0)     # airborne feet ignore the ground shape
		if root.y > 0.5: near = 0.0
		var goal := ground * near
		f.ry += (goal - f.ry) * (1.0 if on or _reset else minf(1.0, dt * 15.0))
		# the clips put the ball of the foot where the 1.80 m build has its joint: this body's own joint height instead
		f.fix = lerpf(f.fix, clampf(_rest[toe].y - ball.y, -0.09, 0.09) if on else 0.0, 1.0 if on or _reset else minf(1.0, dt * 12.0))
		var delta := inv.basis * Vector3(out.x - w.x, f.ry + lift, out.y - w.z)
		delta.y += f.fix
		var target := fp + delta
		if on:
			var l := _offset[sh].length() + _offset[ft].length()
			var flat := Vector2(target.x - tp.x, target.z - tp.z).length()
			need = maxf(need, maxf(-f.ry / _scale, (tp.y - target.y) - sqrt(maxf(0.01, pow(l * 0.975, 2) - flat * flat))))
			must = maxf(must, (tp.y - target.y) - sqrt(maxf(0.01, pow(l * 0.9925, 2) - flat * flat)))
		chain.append([th, sh, ft, td, tp, sd, sp, fd, fp, target, delta, on, out])
	need = clampf(need, 0.0, 0.35)
	_drop = need if _reset else _drop + (need - _drop) * minf(1.0, dt * (28.0 if need > _drop else 9.0))      # never a notch in the path
	_drop = maxf(_drop, minf(must, 0.35))
	_hips.y -= _drop
	var down := Vector3(0, -_drop, 0)
	for e: Array in chain:
		var delta: Vector3 = e[10]
		if delta.length_squared() < 4e-6 and _drop < 0.002: continue
		var th: int = e[0]; var sh: int = e[1]; var ft: int = e[2]
		var td: Quaternion = e[3]; var sd: Quaternion = e[5]; var fd: Quaternion = e[7]
		var tp: Vector3 = e[4] + down; var sp: Vector3 = e[6] + down
		var target: Vector3 = e[9]
		var l1 := _offset[sh].length(); var l2 := _offset[ft].length()
		var to := target - tp
		var d := clampf(to.length(), absf(l1 - l2) + 0.012, (l1 + l2) * 0.993)
		var dir := to.normalized()
		var pole := sp - tp
		pole -= dir * pole.dot(dir)
		var hinge := td * Vector3(0, 0, 1)          # which way this knee closes, for a leg that was all but straight
		pole += (hinge - dir * hinge.dot(dir)) * (l1 * 0.35)
		if pole.length_squared() < 1e-6: pole = hd * Vector3(0, 0, 1) - dir * (hd * Vector3(0, 0, 1)).dot(dir)
		pole = pole.normalized()
		var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
		var knee := tp + dir * x + pole * sqrt(maxf(0.0, l1 * l1 - x * x))
		var end := tp + dir * d
		var fp: Vector3 = e[8] + down
		var r1 := Quaternion((sp - tp).normalized(), (knee - tp).normalized())
		# the knee closes one way only: turn the thigh about itself until the joint faces the side the knee stands out to
		var along := (knee - tp).normalized()
		var out_to := pole - along * pole.dot(along)
		var faces := r1 * td * Vector3(0, 0, 1)
		faces -= along * faces.dot(along)
		if out_to.length_squared() > 0.01 and faces.length_squared() > 0.01:
			var turn := faces.signed_angle_to(out_to, along)          # mirrored stance and pivots fold a knee backwards: put it right
			r1 = Quaternion(along, turn * clampf((out_to.length() - 0.1) / 0.3, 0.0, 1.0) * (1.0 if id == "wukong" or _clip_name == "turn" or _clip_name == "walkToRun" else 0.0)) * r1
		var shin_now := r1 * (fp - sp)
		var r2 := Quaternion(shin_now.normalized(), (end - knee).normalized())
		var ntd := r1 * td
		var nsd := r2 * r1 * sd
		var nfd := fd
		if e[11]:       # align a planted foot to the slope
			var out: Vector2 = e[12]
			var hx := (Core.ground(out.x + 0.08, out.y) - Core.ground(out.x - 0.08, out.y)) / 0.16
			var hz := (Core.ground(out.x, out.y + 0.08) - Core.ground(out.x, out.y - 0.08)) / 0.16
			if absf(hx) > 0.01 or absf(hz) > 0.01:
				var nb := (inv.basis * Vector3(-hx, 1.0, -hz)).normalized()
				nfd = Quaternion(Vector3.UP, nb) * fd
		_a[th] = (hd.inverse() * ntd).normalized()
		_a[sh] = (ntd.inverse() * nsd).normalized()
		_a[ft] = (nsd.inverse() * nfd).normalized()

func _body_points(xf: Transform3D) -> void:
	# points for effects and hit detection
	var t := _prev_points; _prev_points = _points; _points = t
	for n: String in POINTS:
		var e: Array = POINTS[n]
		var b: int = _bone.get(e[0], _bone.hips)
		_points[n] = xf * (_p[b] + _d[b] * (e[1] as Vector3))
	var wr: int = _bone.get("weaponR", _bone.handR)
	var grip := xf * _p[wr]
	var want_len := _weapon_len.x
	if id == "wukong" and _clip_name == "sig1": want_len = lerpf(_weapon_len.x, 2.6, clampf(1.0 - absf(_ct - _clip.strike - 0.04) / 0.16, 0.0, 1.0))
	_points.weapon = grip
	for e: Array in held_weapons():
		if e[0] == "weaponR" and want_len == _weapon_len.x: want_len = e[2]
	_points.weaponTip = xf * (_p[wr] + _d[wr] * Vector3(0, 0, want_len))
	var sword: Variant = _props.get("jian")
	if sword != null and (sword.node as Node3D).visible:
		var at := (sword.node as Node3D).transform
		_points.weapon = xf * at.origin
		_points.weaponTip = xf * (at.origin + at.basis.z.normalized() * float(sword.point))
	if not _started or _reset:
		for n in _points: _prev_points[n] = _points[n]
	Weapons.update(_attach, id, _clip.name, want_len, _ct, _clip.strike, _hands, Weapons.fans(_clip, _ct))

## The hand's roll is shared with the lower half of the forearm, which would otherwise wring at the wrist. The twist bones
## are added at run time (the model and the bone contract stay as they are) and take over part of the forearm's weights.
var _twists: Array = []                 # [bone, forearm, hand] per arm, model indices
const TWIST_SHARE := 0.65

func _add_twist_bones() -> void:
	_add_prop_bones()
	_twists.clear()
	for side in ["L", "R"]:
		var fa := _skel.find_bone("foreArm" + side)
		if fa < 0 or _skel.find_bone("hand" + side) < 0: continue
		var b := _skel.find_bone("twist_" + side)
		if b < 0:
			b = _skel.add_bone("twist_" + side)
			_skel.set_bone_parent(b, fa)
			# same frame as the forearm: its skin bind is the forearm's
			_skel.set_bone_rest(b, Transform3D.IDENTITY)
			_skel.reset_bone_pose(b)
		_twists.append([b, fa, _skel.find_bone("hand" + side)])

# An imported mesh retains its material and all of its maps. Mirrors may
# share geometry, but only the active views should keep those assets alive.
# Import paths are stable across loads. Custom test scenes bypass the cache.
static var _twisted := {}

func _prepare_mesh(mi: MeshInstance3D, key: String) -> Mesh:
	if _twisted.has(key):
		var mesh: Mesh = _twisted[key][0].get_ref()
		var cached_skin: Skin = _twisted[key][1].get_ref()
		if mesh != null and cached_skin != null:
			mi.skin = cached_skin; mi.mesh = mesh
			return mesh
	var source := _uncompressed(mi.mesh)
	if mi.mesh != source: mi.mesh = source
	var skin := mi.skin
	if skin == null or _twists.is_empty() or mi.mesh.get_blend_shape_count() > 0: return mi.mesh
	var src := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var fresh := skin.duplicate() as Skin
	var map := {}                        # forearm bind -> [twist bind, forearm-space axis to the wrist]
	for t: Array in _twists:
		for i in skin.get_bind_count():
			var bone := skin.get_bind_bone(i)
			if bone < 0: bone = _skel.find_bone(skin.get_bind_name(i))
			if bone == t[1]:
				var at := fresh.get_bind_count()
				fresh.add_bind(t[0], skin.get_bind_pose(i))
				fresh.set_bind_name(at, _skel.get_bone_name(t[0]))
				map[i] = [at, _skel.get_bone_rest(t[2]).origin, skin.get_bind_pose(i)]
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if bones.size() == verts.size() * 4:
			for v in verts.size():
				for k in 4:
					var at := v * 4 + k
					if weights[at] <= 0.001 or not map.has(bones[at]): continue
					var e: Array = map[bones[at]]
					var axis: Vector3 = e[1]
					var t: float = ((e[2] as Transform3D) * verts[v]).dot(axis) / maxf(axis.length_squared(), 1e-9)
					var g := smoothstep(0.3, 0.95, t)
					if g <= 0.0: continue
					var free := -1
					for j in 4:
						if j != k and weights[v * 4 + j] <= 0.001: free = v * 4 + j
					if free >= 0:
						bones[free] = e[0]; weights[free] = weights[at] * g; weights[at] *= 1.0 - g
					elif g > 0.5: bones[at] = e[0]
			arrays[Mesh.ARRAY_BONES] = bones; arrays[Mesh.ARRAY_WEIGHTS] = weights
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), arrays, [], _surface_lods(src, s))
		out.surface_set_material(s, src.surface_get_material(s))
		out.surface_set_name(s, src.surface_get_name(s))
	if not key.is_empty(): _twisted[key] = [weakref(out), weakref(fresh)]
	mi.skin = fresh; mi.mesh = out
	return out

func _twist() -> void:
	for t: Array in _twists:
		var b: int = t[0]; var fa: int = t[1]; var hand: int = t[2]
		var axis := (_offset[hand] as Vector3).normalized()
		var rel := _d[fa].inverse() * _d[hand]
		var along := Vector3(rel.x, rel.y, rel.z).dot(axis)
		var roll := Quaternion(axis.x * along, axis.y * along, axis.z * along, rel.w)
		if roll.length_squared() < 1e-8: roll = Quaternion.IDENTITY
		_d[b] = _d[fa] * Quaternion.IDENTITY.slerp(roll.normalized(), TWIST_SHARE)
		_p[b] = _p[fa]

## A gun has a top: its +Y stays up whatever roll the wrist has.
func _level_guns() -> void:
	if id != "hitman" or not _bone.has("weaponR") or _hands.get("weaponR", "") not in ["rifle", "bazooka", "pistol"]: return
	var w: int = _bone.weaponR
	var z := _d[w] * Vector3(0, 0, 1)
	var y := Vector3.UP - z * z.y
	if y.length_squared() < 0.04: return
	y = y.normalized()
	_d[w] = Basis(y.cross(z), y, z).get_rotation_quaternion()

## Long weapons do not run into the floor: a low hand (knocked down, kneeling) lays them flatter.
func _ground_weapon() -> void:
	if not Weapons.SETS.has(id) or not _bone.has("weaponR"): return
	var w: int = _bone.weaponR
	var back := 0.0
	var reach := 0.0
	for e: Array in held_weapons():
		if e[0] == "weaponR": back = -float(e[1]); reach = e[2]
	if reach < 0.4: return
	var z := _d[w] * Vector3(0, 0, 1)
	var room := _p[w].y - 0.03
	var y := clampf(z.y, clampf(-room / reach, -1.0, 0.0), clampf(room / back, 0.0, 1.0))
	if absf(y - z.y) < 1e-4: return
	var flat := Vector2(z.x, z.z)
	if flat.length_squared() < 1e-5: flat = Vector2(0, 1)
	flat = flat.normalized() * sqrt(maxf(0.0, 1.0 - y * y))
	_d[w] = Quaternion(z.normalized(), Vector3(flat.x, y, flat.y).normalized()) * _d[w]

## A weapon file with a `grip2` node: while the clip has the left hand on the shaft, it closes exactly on that node.
var _grip_w := 0.0
const SLIDE := { kanabo = Vector2(-0.42, 0.30), stone_maul = Vector2(-0.52, 0.60), staff = Vector2(-0.62, 0.78), naginata = Vector2(-0.75, 0.75) }     # metres from the right hand

## Where the second hand holds: the file's grip2 node, or for a sliding grip the point of the shaft nearest the clip's hand.
func _grip_point(e: Dictionary) -> Vector3:
	var w: int = _bone.weaponR
	if not SLIDE.has(e.name): return _p[w] + _d[w] * (e.grip2 as Vector3)
	var span: Vector2 = SLIDE[e.name]
	var axis := _d[w] * Vector3(0, 0, 1)
	var s := clampf((_p[_bone.weaponL] - _p[w]).dot(axis), span.x, span.y)
	if absf(s) < 0.14: s = 0.14 if s > 0.0 else -0.14
	return _p[w] + axis * s

func _two_hands() -> void:
	var goal := 0.0
	var target := Vector3.ZERO
	var found := false
	for e: Dictionary in _attach:
		if e.grip2 == null or _hands.get(e.bone, "") != e.name or not _bone.has("weaponL") or not _bone.has("weaponR"): continue
		var w: int = _bone.weaponR
		target = _grip_point(e)
		found = true
		var axis := _d[w] * Vector3(0, 0, 1)
		var left: Vector3 = _p[_bone.weaponL]
		var off := left.distance_to(_p[w] + axis * clampf((left - _p[w]).dot(axis), -1.1, 1.1))
		if _clip.weapon: goal = clampf((0.26 - off) / 0.12, 0.0, 1.0)
		else: _grip_w = 0.0
	_grip_w += (goal - _grip_w) * minf(1.0, _real * (14.0 if goal > _grip_w else 40.0))      # lets go at once when a punch needs the hand
	if _grip_w < 0.01 or not found: return
	var wrist := _p[_bone.handL]
	Collide._ik(self, _bone.upperArmL, _bone.foreArmL, _bone.handL, wrist.lerp(target - (_p[_bone.weaponL] - wrist), _grip_w), false)

## Forward kinematics over all bones, with the layers that need positions: look-at, weapon carry, springs.
func _forward(dt: float, xf: Transform3D) -> void:
	var hips: int = _bone.hips; var neck: int = _bone.neck; var head: int = _bone.head
	var weapon: int = _bone.get("weaponR", -1)
	# head (and so the eyes) follow the target within what a neck can do
	var ly := 0.0; var lp := 0.0
	if _look != null and _clip.look > 0.0:
		var to: Vector3 = xf.affine_inverse() * (_look as Vector3) - _p[head]
		var yaw := rad_to_deg(atan2(to.x, to.z))
		var w := _clip.look * clampf((140.0 - absf(yaw)) / 50.0, 0.0, 1.0)     # behind us: do not wring the neck after it
		ly = clampf(yaw, -55.0, 55.0) * w
		lp = clampf(-rad_to_deg(atan2(to.y - 0.1, Vector2(to.x, to.z).length())), -32.0, 28.0) * w
	var aim: Vector2 = _bodylife.head_aim(Vector2(ly, lp), dt)
	ly = aim.x; lp = aim.y
	var k := 1.0 - exp(-maxf(dt, 0.0) * _bodylife.head_rate)
	_look_yaw += (ly - _look_yaw) * k; _look_pitch += (lp - _look_pitch) * k
	var look_neck := _euler(_look_yaw * 0.4, _look_pitch * 0.4, 0.0)
	var look_head := _euler(_look_yaw * 0.4, _look_pitch * 0.4, 0.0)
	var carry_dir: Variant = CARRY.get(id)
	_carry += ((0.0 if _clip.weapon else 1.0) - _carry) * minf(1.0, dt * 14.0)
	for b in _base:
		var p := _parent[b]
		var d: Quaternion
		var pos: Vector3
		if p < 0:
			d = _a[b]
			pos = _offset[b]
		else:
			d = _d[p] * _a[b]
			pos = _p[p] + _d[p] * _offset[b]
		if b == hips: pos = _hips
		elif b == neck: d = look_neck * d
		elif b == head: d = look_head * d
		elif b == weapon and carry_dir != null and _carry > 0.01:
			var cur := d * Vector3(0, 0, 1)
			d = Quaternion.IDENTITY.slerp(Quaternion(cur.normalized(), (carry_dir as Vector3).normalized()), _carry) * d
		_p[b] = pos
		_d[b] = d
	# blades lie back along the forearm and fans open outward, away from the face and chest
	var grip: Variant = GRIPS.get(id)
	if grip != null and _carry > 0.01:
		for side in ["R", "L"]:
			if not _bone.has("weapon" + side): continue
			var w: int = _bone["weapon" + side]
			var along: Vector3 = (_p[_bone["hand" + side]] - _p[_bone["foreArm" + side]]).normalized()
			var want: Vector3 = (along * float(grip[0]) + Vector3((1.0 if side == "L" else -1.0) * float(grip[1]), 0.0, float(grip[2]))).normalized()
			var cur := (_d[w] * Vector3(0, 0, 1)).normalized()
			_d[w] = Quaternion.IDENTITY.slerp(Quaternion(cur, want), _carry) * _d[w]

func _write(xf: Transform3D) -> void:
	var hips: int = _bone.hips
	for b in _n:
		var p := _parent[b]
		var local := _d[b] if p < 0 else _d[p].inverse() * _d[b]
		_skel.set_bone_pose_rotation(b, (_pre[b] * local * _post[b]).normalized())
	# the hips are the only bone that moves; its place in the parent's frame
	var hp := _parent[hips]
	var pos: Vector3
	if hp < 0: pos = _skel.get_bone_rest(hips).origin + (_pre[hips] * (_hips - _rest[hips]))
	else:
		var want := _d[hp].inverse() * (_hips - _p[hp])
		pos = _skel.get_bone_rest(hips).origin + _pre[hips] * (want - _offset[hips])
	_skel.set_bone_pose_position(hips, pos)

	var grip: Vector3 = _points.weapon
	var bulk: float = BULK.get(id, 1.0)
	var col: Color = COLORS.get(id, COLORS.raiken)[0]
	for i in CAPS.size():
		var c: Array = CAPS[i]
		_caps.put(i, _points[c[0]], _points[c[1]], c[2] * _scale * bulk, { owner = index, color = Vector3(col.r, col.g, col.b) })
	var pelvis: Vector3 = _points.pelvis
	Core.fighter_aura[index] = Vector4(pelvis.x, pelvis.y, pelvis.z, _aura)

	var shown := is_visible_in_tree()
	for cd in _casters: cd.center = pelvis; cd.radius = 2.0 * _scale + 0.3; cd.visible = shown
	for cd in _weapon_casters: cd.center = grip; cd.visible = shown

	_flash *= exp(-get_process_delta_time() * 0.0)
	var f := Vector4(_flash_color.x, _flash_color.y, _flash_color.z, clampf(_flash, 0.0, 9.0))
	if f != _sent_flash:
		_sent_flash = f
		for m in _materials: m.set_shader_parameter("flash", f)
	var expr := _expr_override if _expr_override != "" else _clip.expr
	if expr != _expr:
		_expr = expr
		for mi: MeshInstance3D in _blend_shapes:
			for i in mi.mesh.get_blend_shape_count():
				var n := String((mi.mesh as ArrayMesh).get_blend_shape_name(i))
				if n in ["neutral", "angry", "shout", "hurt", "smirk", "closed"]: mi.set_blend_shape_value(i, 1.0 if n == expr else 0.0)

var _sent_flash := Vector4(-1, -1, -1, -1)

## Fades the hit flash; on real time, so it also dies during hitstop.
func decay(real_dt: float) -> void: _flash *= exp(-real_dt * 40.0)
