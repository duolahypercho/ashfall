extends RefCounted
## The face bones under `head` (face_jaw, face_browL/R, face_lidL/R, face_mouthL/R), driven from what the fighter is doing.
## Any of them may be missing. Jaw: opens by turning about the head's sideways axis. Brows, upper lids and mouth corners:
## moved by a few millimetres (brows also tilt).
## And the eyes (switch anim_alive): the painted iris moves in the shader. They watch the opponent's face or striking hand,
## jump and then hold still, glance at loud things nearby, and blink with the jumps and the blasts. The head follows them
## about a tenth of a second late (body.gd head_aim). This also sends the breathing to the skin (body.gd works it out).

## per fighter: jaw, brow, lid, mouth strength (1 = a human face), blink: seconds between blinks on average
const STRENGTH := {
	raiken = { jaw = 1.0, brow = 1.0, lid = 1.0, mouth = 1.0, blink = 3.2 },
	enma = { jaw = 1.6, brow = 1.3, lid = 0.8, mouth = 1.3, blink = 4.5 },
	gozan = { jaw = 0.8, brow = 0.7, lid = 0.7, mouth = 0.5, blink = 7.0 },
	kuroha = { jaw = 1.3, brow = 0.6, lid = 0.7, mouth = 0.0, blink = 2.4 },
	seiran = { jaw = 0.9, brow = 1.0, lid = 1.0, mouth = 1.1, blink = 3.0 },
	hisame = { jaw = 0.7, brow = 0.7, lid = 1.0, mouth = 0.6, blink = 4.5 },
	wukong = { jaw = 1.4, brow = 1.2, lid = 0.9, mouth = 1.3, blink = 2.2 },
	lingyu = { jaw = 0.7, brow = 0.8, lid = 1.0, mouth = 0.8, blink = 3.4 },
	hitman = { jaw = 0.6, brow = 0.6, lid = 1.0, mouth = 0.4, blink = 5.0 },
	jackpot = { jaw = 1.5, brow = 2.8, lid = 1.1, mouth = 2.4, blink = 1.6, gape = 9.0 }      # a sculpted grin: anger and pain need more to read
}
## jaw (degrees), brow lift (m), brow inner end down (degrees), lids closed (0..1), corners up (m), corners out (m), one corner only
const LOOKS := {
	neutral = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	angry = [1.5, -0.0035, 8.0, 0.11, -0.0020, 0.0, 0.0],
	shout = [19.0, -0.0030, 8.0, -0.11, 0.0020, 0.0010, 0.0],
	hurt = [9.0, 0.0030, -8.0, 0.58, -0.0020, 0.0030, 0.0],
	smirk = [0.0, 0.0010, 3.0, 0.15, 0.0040, 0.0012, 1.0],
	closed = [6.0, 0.0, -2.0, 1.0, -0.0010, 0.0, 0.0]
}
const Wind := preload("res://world/wind.gd")
const SHOUTING := ["beamFire", "ultSlam", "powerup", "charge", "ultCharge", "flurry", "rushDash"]
const LID_TRAVEL := 0.0095             # metres from open to shut; the lid also comes forward a fifth of that, over the eye
## baggy tops with no chain bones: the most they swing, metres
const LOOSE_TOPS := { hitman = 0.06, jackpot = 0.06 }
const FULL := Vector2(28.0, 18.0)      # degrees of gaze (sideways, up and down) that take the iris as far as it goes
## things loud enough to look at: how loud close by
const LOUD := { "world:break" = 0.8, "world:land" = 0.35, "super:start" = 1.6, clash = 1.5, "projectile:hit" = 1.0, "beam:hit" = 1.0, "stage:break" = 3.0, "round:fight" = 0.8 }

var bones := {}                        # "jaw", "browL" ... -> model bone
var travel := {}                       # "lidL" -> metres from open to shut, when the head says (extra )
var gaze := Vector2.ZERO               # where the eyes point against the head, degrees: + to the fighter's left, + up
var glancing := 0.0                    # seconds left of looking at something loud
var glance_at := Vector3.ZERO          # that thing, world
var force: Variant = null              # tests: hold the eyes at these degrees
var hold_lids := -1.0                  # tests: hold the lids this far shut
var _s: Dictionary
var _now := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
var _blink := 0.0                      # seconds into a blink, 0 = none
var _next := 2.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _id := ""
var _index := 0
var _mats: Array[ShaderMaterial] = []
var _max := Vector2.ZERO               # the iris' furthest shift on the flat picture of an eye
var _fix := Vector3.ZERO               # the point the eyes hold, world
var _had_fix := false
var _from := Vector2.ZERO              # a jump under way: where it began, seconds into it
var _jump := 1.0
var _hold := 0.0                       # seconds before the next small jump
var _spot := Vector3.ZERO              # offset on the face being watched
var _sent := Vector4(9, 9, 9, 9)
var _heard := 0                        # events already looked at
var _rest_for := 0.0                   # no new glance for a while
var _breath_on := false
var _drawn_lids := false               # the shader shuts these eyes; the lid bones tear this face
var _fill_lids := false                # the lid bones leave the eye a slit open: the shader closes the rest
var _shut := 0.0
var _sway := Vector3.ZERO              # the loose top: where it hangs off its place, and how fast it moves
var _sway_vel := Vector3.ZERO
var _chest_was := Vector3.ZERO
var _chest_vel := Vector3.ZERO

static var _bus: EventBus = null
static var _events: Array = []         # the last loud things: [serial, type, payload]
static var _serial := 0
static var _eyes := {}                 # fighter -> { map, iris, glow, max, lit, lash, bones } or {} when there is nothing to move

## One subscription for all faces, kept as long as the bus: a face that is thrown away leaves nothing behind.
static func _listen() -> void:
	if _bus == Core.events: return
	_bus = Core.events
	for type: String in LOUD:
		_bus.on(type, func(p: Dictionary) -> void:
			_serial += 1
			_events.append([_serial, type, p])
			if _events.size() > 16: _events.remove_at(0))

static func _eye_data(id: String) -> Dictionary:
	if _eyes.has(id): return _eyes[id]
	var out := {}
	var base := "res://fighters/anim/eyes/%s" % id
	if FileAccess.file_exists(base + ".json") and ResourceLoader.exists(base + "_map.png"):
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		out = { map = load(base + "_map.png"), iris = load(base + "_iris.png"), max = Vector2(info.max[0], info.max[1]), lit = bool(info.glow),
			lash = float(info.get("lash", 0.0)), bones = bool(info.get("geometry_lids", false)), fill = bool(info.get("fill_lids", false)) }
		if out.lit: out.glow = load(base + "_glow.png")
	_eyes[id] = out
	return out

func setup(skel: Skeleton3D, id: String, index: int) -> void:
	bones.clear(); travel.clear(); _mats.clear()
	_id = id; _index = index
	_s = STRENGTH.get(id, STRENGTH.raiken)
	_rng.seed = id.hash() * 31 + index
	_next = _rng.randf_range(0.5, float(_s.blink))
	for n in ["jaw", "browL", "browR", "lidL", "lidR", "mouthL", "mouthR"]:
		var b := skel.find_bone("face_" + n)
		if b < 0: continue
		bones[n] = b
		for meta in skel.get_bone_meta_list(b):
			var x: Variant = skel.get_bone_meta(b, meta)
			if x is Dictionary and x.has("travel"): travel[n] = float(x.travel)
	_listen()
	_heard = _serial
	# the body's own materials (the view made fresh ones for this build)
	var eyes := _eye_data(id)
	_max = eyes.get("max", Vector2.ZERO)
	_drawn_lids = not eyes.is_empty() and not eyes.get("bones", false)
	_fill_lids = eyes.get("fill", false)
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s) as ShaderMaterial
			if m == null or not m.shader.resource_path.ends_with("model.gdshader"): continue
			_mats.append(m)
			if eyes.is_empty(): continue
			m.set_shader_parameter("eye_map", eyes.map); m.set_shader_parameter("eye_iris", eyes.iris); m.set_shader_parameter("eye_on", 1.0)
			if eyes.lit: m.set_shader_parameter("eye_glow", eyes.glow); m.set_shader_parameter("eye_lit", 1.0)
			m.set_shader_parameter("eye_lash", eyes.lash)
	_shut = 0.0

## What the face should show. v: the view.
func _look(v) -> Array:
	var clip = v._clip
	var name: String = v._clip_name
	var look := "neutral"
	if v._expr_override != "": look = v._expr_override
	elif clip.expr != "neutral": look = clip.expr
	# knocked out: lids shut, mouth slack
	if name == "knockdown" and v._t > 0.45 or name == "lose" and v._t > 1.2: return LOOKS.closed
	if clip.expr == "hurt": return LOOKS.hurt
	if name in SHOUTING and v._expr_override == "": return LOOKS.shout
	# effort: the jaw sets for the wind-up and lets the shout out on the blow
	if clip.strike > 0.0:
		var t: float = v._ct - clip.strike
		if t > -0.035 and t < 0.16: return LOOKS.shout
		if t <= -0.035: return LOOKS.angry
	return LOOKS.get(look, LOOKS.neutral)

func step(v, dt: float) -> void:
	var alive: bool = Core.toggles.get("anim_alive", true)
	_t += dt
	_breathe(v, alive)
	if LOOSE_TOPS.has(_id): _swing_top(v, dt, alive)
	_see(v, dt, alive)
	if bones.is_empty(): return
	var want := _look(v)
	# blend over a few frames; a blow registers faster than a mood
	var k := minf(1.0, dt * (30.0 if v._clip.expr == "hurt" else 18.0))
	for i in _now.size(): _now[i] += (float(want[i]) - _now[i]) * k
	# tired: breathing through the mouth
	# gape: extra jaw for the moods a fixed grin would otherwise swallow
	var jaw: float = _now[0]
	if want == LOOKS.angry or want == LOOKS.hurt: jaw += float(_s.get("gape", 0.0))
	var tired := clampf((v._damage - 0.55) / 0.35, 0.0, 1.0)
	# (with the breath shown, the mouth opens with that same breath)
	if tired > 0.0 and v._clip.expr != "hurt": jaw = maxf(jaw, tired * (3.5 + 3.5 * (v._bodylife.breath if alive else sin(_t * TAU * 0.9))))
	# blinking: irregular, a tenth of a second, sometimes twice; badly hurt they are slower and the lids hang
	var long := 0.1 + (0.09 * tired if alive else 0.0)
	_next -= dt
	if _next <= 0.0:
		_blink = 0.0001
		_next = 0.22 if _rng.randf() < 0.12 else float(_s.blink) * _rng.randf_range(0.35, 1.7)
	var shut := 0.0
	if _blink > 0.0:
		_blink += dt
		if _blink >= long: _blink = 0.0
		else: shut = sin(PI * _blink / long)
	var lids: float = _now[3]
	if alive and lids < 0.9:
		# the lids go a little with the eyes, and hang when tired
		lids += clampf(-gaze.y / FULL.y, -0.5, 1.0) * 0.14 + 0.16 * tired
	lids = maxf(lids, shut)
	if hold_lids >= 0.0: lids = hold_lids
	var drawn := 0.0
	if alive and _drawn_lids: drawn = clampf(lids, 0.0, 1.0); lids = 0.0
	elif alive and _fill_lids: drawn = smoothstep(0.45, 1.0, lids)
	if drawn != _shut:
		_shut = drawn
		for m in _mats: m.set_shader_parameter("eye_shut", drawn)
	_pose(v, "jaw", Quaternion(Vector3.RIGHT, deg_to_rad(jaw * _s.jaw)), Vector3.ZERO)
	for side in ["L", "R"]:
		var sign := 1.0 if side == "L" else -1.0
		_pose(v, "brow" + side, Quaternion(Vector3.BACK, deg_to_rad(_now[2] * _s.brow) * sign), Vector3(0, _now[1] * _s.brow, 0))
		# a head that measured its own lids is taken at its word; otherwise the usual travel, by the fighter's strength
		var way: float = travel.get("lid" + side, LID_TRAVEL * _s.lid)
		_pose(v, "lid" + side, Quaternion.IDENTITY, Vector3(0, -way * lids, way * 0.2 * maxf(0.0, lids)))
		var one := 1.0 - float(_now[6]) * (0.0 if side == "R" else 0.85)          # a smirk lifts the near corner
		_pose(v, "mouth" + side, Quaternion.IDENTITY, Vector3(_now[5] * sign * _s.mouth, _now[4] * _s.mouth * one, 0))

## Shut the eyes for a moment (a blast, dust, a big jump of the eyes).
func blink() -> void:
	if _blink == 0.0: _blink = 0.0001

## The chest and belly: body.gd knows how full the lungs are, the shader swells the skin around this point.
func _breathe(v, alive: bool) -> void:
	if not alive and not _breath_on: return
	_breath_on = alive
	var at := Vector4.ZERO
	var size := Vector3.ONE
	if alive and not _mats.is_empty():
		var b: int = v._bone.chest
		var tall: float = v.HEIGHTS.get(_id, 1.8) / 1.8
		var bulk: float = v.BULK.get(_id, 1.0)
		# between breastbone and navel, a little forward of the spine
		var p: Vector3 = v._body.global_transform * (v._p[b] + v._d[b] * (Vector3(0, -0.02, 0.05) * v._scale))
		at = Vector4(p.x, p.y, p.z, v._bodylife.swell * tall)
		size = Vector3(0.27 * bulk, 0.32, 0.27 * bulk) * tall
	for m in _mats:
		m.set_shader_parameter("breath_at", at)
		m.set_shader_parameter("breath_size", size)

## A spring behind the front of the chest: it stays where it was when the body sets off, swings past when it stops, and the
## wind pushes it.
func _swing_top(v, dt: float, alive: bool) -> void:
	var b: int = v._bone.chest
	var at: Vector3 = v._body.global_transform * (v._p[b] + v._d[b] * (Vector3(0, -0.06, 0.12) * v._scale))
	var h := clampf(dt, 0.0, 1.0 / 30.0)
	if h > 1e-5:
		if at.distance_squared_to(_chest_was) > 0.25 or not alive: _chest_was = at; _chest_vel = Vector3.ZERO; _sway = Vector3.ZERO; _sway_vel = Vector3.ZERO
		var vel := (at - _chest_was) / h
		var acc := (vel - _chest_vel).limit_length(40.0 * h)
		_chest_was = at; _chest_vel = vel
		if alive:
			var push := (Wind.gusts(at) * (1.0 + 0.5 * sin(_t * 17.0)) + Wind.breeze() * 0.3) * 2.6
			_sway_vel += -acc * 0.55 + (push - _sway * 170.0 - _sway_vel * 11.0) * h
			_sway = (_sway + _sway_vel * h).limit_length(float(LOOSE_TOPS[_id]))
	var tall: float = v.HEIGHTS.get(_id, 1.8) / 1.8
	var waist: Vector3 = v.get_point("pelvis")
	for m in _mats:
		m.set_shader_parameter("loose_at", Vector4(waist.x, waist.y + 0.10 * tall, waist.z, 0.42 * tall if alive else 0.0))
		m.set_shader_parameter("loose_move", _sway)

# ---- the eyes ---------------------------------------------------------------------------------------------------------

## Degrees from straight ahead of the head to a world point.
func _angles(v, point: Vector3) -> Vector2:
	var head: int = v._bone.head
	var d: Quaternion = v._d[head]
	var from: Vector3 = v._p[head] + d * Vector3(0, 0.08, 0.08)
	var to: Vector3 = d.inverse() * ((v._body.global_transform.affine_inverse() * point) - from)
	return Vector2(rad_to_deg(atan2(to.x, to.z)), rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length())))

## What deserves a look right now, world; null = nothing.
func _watch(v) -> Variant:
	if v._look == null: return null
	var o = v.other
	if o == null or o._clip == null: return v._look
	var clip = o._clip
	# a blow is starting: the hand (foot, blade) that carries it
	if clip.strike > 0.0 and o._ct < clip.strike + 0.08 and o.global_position.distance_to(v.global_position) < 4.0:
		var limb: String = str(clip.limb) if clip.limb != null else ""
		if limb == "weapon": return o.get_point("weaponTip")
		if limb.begins_with("hand") or limb.begins_with("foot"): return o.get_point(limb)
	return o.get_point("face") + _spot

## Takes in what has happened since last frame: a glance, a blink.
func _hear(v) -> void:
	for e: Array in _events:
		if e[0] <= _heard: continue
		_heard = e[0]
		var type: String = e[1]
		var p: Dictionary = e[2]
		var at: Variant = p.get("pos")
		if type == "super:start":
			var who: int = p.get("f", -1)
			if who == _index or v.other == null: continue
			at = v.other.get_point("face")
		elif type == "round:fight": at = v.global_position + Vector3(v.facing * 1.5, 3.2, -4.0)      # the bell, up and behind
		if not at is Vector3: continue
		var far: float = v.get_point("face").distance_to(at)
		var size := clampf(float(p.get("size", p.get("power", 1.0))), 0.3, 2.0)
		var loud: float = float(LOUD[type]) * size / (1.0 + far * far / 20.0)
		# blasts and falling stone close by shut the eyes
		if loud > 0.3 and far < 4.0 and type != "super:start" and type != "round:fight": blink()
		if loud < 0.12 or _rest_for > 0.0 or glancing > 0.0 or _threatened(v): continue
		glancing = lerpf(0.3, 0.8, clampf(loud, 0.0, 1.0))
		glance_at = at
		_rest_for = glancing + _rng.randf_range(0.5, 1.4)

## Attacking, being hit, or the opponent's blow is on its way: the eyes stay on the fight.
func _threatened(v) -> bool:
	if v._clip.strike > 0.0 or v._clip.expr == "hurt": return true
	var o = v.other
	return o != null and o._clip != null and o._clip.strike > 0.0 and o._ct < o._clip.strike + 0.1 and o.global_position.distance_to(v.global_position) < 2.6

func _see(v, dt: float, alive: bool) -> void:
	_rest_for = maxf(0.0, _rest_for - dt)
	if alive: _hear(v)
	else: glancing = 0.0
	_heard = _serial
	if glancing > 0.0:
		glancing -= dt
		if glancing <= 0.0 or _threatened(v): glancing = 0.0
	var point: Variant = null
	if alive: point = glance_at if glancing > 0.0 else _watch(v)
	_hold -= dt
	if _hold <= 0.0:          # small jumps over the face being watched: eyes, mouth, now and then the chest
		_hold = _rng.randf_range(0.5, 1.6)
		var r := _rng.randf()
		_spot = Vector3(_rng.randf_range(-0.05, 0.05), _rng.randf_range(-0.03, 0.03), 0.0) if r < 0.85 else Vector3(0, -0.3, 0)
	var want := Vector2.ZERO
	if point != null:
		var p: Vector3 = point
		if not _had_fix: _fix = p; _had_fix = true
		# the eyes hold a point; when what they watch has moved off it they jump, and hold again
		var off := _angles(v, p) - _angles(v, _fix)
		if off.length() > 3.0 or _fix.distance_squared_to(p) > 0.09:
			if off.length() > 16.0 and _rng.randf() < 0.6: blink()
			_from = gaze; _jump = 0.0; _fix = p
		want = _angles(v, _fix)
	else: _had_fix = false
	# never far enough to look lost: behind the head means the eyes simply rest ahead
	if absf(want.x) > 100.0: want = Vector2.ZERO
	# (and not into the very corner: the far end of the travel reads as looking past)
	want = Vector2(clampf(want.x, -FULL.x * 0.85, FULL.x * 0.85), clampf(want.y, -FULL.y * 0.7, FULL.y * 0.85))
	_jump = minf(1.0, _jump + dt / 0.045)
	gaze = want if _jump >= 1.0 else _from.lerp(want, _jump * _jump * (3.0 - 2.0 * _jump))
	if force != null: gaze = force
	# where the head should go for a glance, in the terms of view.gd's look-at (yaw + left, pitch + down, how much)
	var turn := Vector3.ZERO
	if glancing > 0.0:
		var to: Vector3 = v._body.global_transform.affine_inverse() * glance_at - v._p[v._bone.head]
		var yaw := rad_to_deg(atan2(to.x, to.z))
		turn = Vector3(clampf(yaw, -55.0, 55.0), clampf(-rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length())), -30.0, 26.0), clampf((140.0 - absf(yaw)) / 50.0, 0.0, 1.0))
	v._bodylife.glance = turn
	_show()

## Sends the gaze to the shader; the flat picture's y runs down.
func _show() -> void:
	var x := gaze.x / FULL.x * _max.x
	var y := -gaze.y / FULL.y * _max.y
	var now := Vector4(x, y, x, y)
	if now.distance_squared_to(_sent) < 1e-7: return
	_sent = now
	for m in _mats: m.set_shader_parameter("eye_gaze", now)

## delta: rotation in the body's axes; move: offset in the body's axes, model metres.
func _pose(v, name: String, delta: Quaternion, move: Vector3) -> void:
	var b: int = bones.get(name, -1)
	if b < 0: return
	var p: int = v._parent[b]
	v._d[b] = v._d[p] * delta
	v._p[b] = v._p[p] + v._d[p] * ((v._offset[b] as Vector3) + move)
	var skel: Skeleton3D = v._skel
	skel.set_bone_pose_position(b, skel.get_bone_rest(b).origin + (v._pre[b] as Quaternion) * move)
