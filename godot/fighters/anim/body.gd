extends RefCounted
## What makes each body move like itself, added on top of the clips: breathing, micro sway that never repeats, weight that
## lags and overshoots when the body accelerates, and a few habits. Strike timing is never touched; during an attack most of
## it fades out.

## breath: [per second, chest degrees, shoulder degrees]   sway: [degrees, per second]
## follow: [spring stiffness, damping, gain] of the loose upper body (low stiffness = heavy, slow to stop)
## head: turn rate (1/s)   fidget: seconds between small weight shifts
const PROFILES := {
	raiken = { breath = [0.42, 1.0, 0.9], sway = [1.0, 0.55], follow = [150.0, 17.0, 1.0], head = 14.0, fidget = 3.1 },
	enma = { breath = [0.26, 2.4, 2.6], sway = [1.3, 0.32], follow = [55.0, 9.0, 2.0], head = 8.0, fidget = 4.6 },
	gozan = { breath = [0.17, 1.6, 1.2], sway = [0.7, 0.20], follow = [42.0, 8.5, 1.7], head = 5.0, fidget = 6.5, tremor = 1.0 },
	kuroha = { breath = [0.55, 0.9, 0.8], sway = [0.9, 0.45], follow = [170.0, 15.0, 1.0], head = 16.0, fidget = 2.6, snaps = true, wings = 1.0 },
	seiran = { breath = [0.36, 1.1, 1.0], sway = [1.4, 0.40], follow = [80.0, 9.0, 1.3], head = 10.0, fidget = 3.4, hips = 1.0, wrists = [9.0, 0.55] },
	hisame = { breath = [0.22, 0.8, 0.5], sway = [0.35, 0.25], follow = [190.0, 26.0, 0.6], head = 9.0, fidget = 7.0 },
	wukong = { breath = [0.45, 0.9, 0.9], sway = [1.1, 0.40], follow = [110.0, 14.0, 1.2], head = 10.0, fidget = 1.7, bounce = 1.0 },
	lingyu = { breath = [0.20, 1.2, 0.8], sway = [1.2, 0.24], follow = [65.0, 11.0, 1.1], head = 8.0, fidget = 5.0, hips = 0.6, wrists = [14.0, 0.28] },
	hitman = { breath = [0.24, 0.6, 0.4], sway = [0.25, 0.30], follow = [220.0, 30.0, 0.5], head = 11.0, fidget = 8.0 },
	jackpot = { breath = [0.85, 1.3, 1.6], sway = [2.4, 1.10], follow = [130.0, 8.0, 1.8], head = 30.0, fidget = 0.9, jitter = 1.0 }
}
const ARMED := ["hisame", "wukong", "hitman"]
## breathing (switch anim_alive): the skin's swell at the chest at rest and full lungs, metres on a 1.80 m body;
## effort raises rate and depth by up to these shares; the head starts after the eyes by this many seconds
const SWELL := 0.0040
const FASTER := 1.1
const DEEPER := 0.9
const EYES_LEAD := 0.09
## a stance that holds the face away from the opponent: the neck takes back this share of it, the eyes do the rest
const FACE_UP := Vector2(0.65, 0.5)     # sideways, up and down

var head_rate := 12.0
var breath := 0.0                       # -1 empty .. 1 full
var swell := 0.0                        # metres the skin of the chest stands out now
var effort := 0.0                       # 0 calm .. 1 spent: from blows thrown, dashes, running and damage
var glance := Vector3.ZERO              # face.gd: a look at something loud (yaw + left, pitch + down, how much)
var fidget := -1                       # foot that should lift and settle, -1 none
var _p: Dictionary
var _id := ""
var _t := 0.0
var _seed := 0.0
var _next_fidget := 2.0
var _side := 0
var _spring := Vector2.ZERO            # pitch, roll of the loose upper body (radians)
var _vel := Vector2.ZERO
var _was := Vector3.ZERO
var _speed := Vector3.ZERO
var _jolt := 0.0
var _calm := 1.0
var _snap := Vector2.ZERO
var _snap_at := 0.0
var _eased := Vector2.ZERO            # a snap starts and ends softly, or the crest whips
var _phase := 0.0
var _puff := 0.0                        # what the last blows cost, dies away over a few seconds
var _index := 0
var _past := PackedVector2Array()       # what the head was asked to do, to do it a moment later
var _past_t := PackedFloat32Array()
var _past_n := 0
var _clock := 0.0
var _off := Vector2.ZERO                # where the clip itself points the face (yaw + left, pitch + down, degrees)
var _rng := RandomNumberGenerator.new()

func setup(id: String, index: int) -> void:
	_id = id
	_p = PROFILES.get(id, PROFILES.raiken)
	_seed = index * 17.3 + absf(float(id.hash() % 997)) * 0.01
	_rng.seed = id.hash() + index
	_index = index
	_phase = _seed
	_past.resize(32); _past_t.resize(32); _past_t.fill(-1.0)
	head_rate = _p.head
	_next_fidget = _p.fidget

func jolt(power: float) -> void: _jolt = maxf(_jolt, power)

## Birds do not turn their heads smoothly: they hold, then snap. Everyone else follows the target.
func head_aim(target: Vector2, dt: float) -> Vector2:
	if Core.toggles.get("anim_alive", true):
		target = target.lerp(Vector2(glance.x, glance.y) * 0.75, glance.z)
		target = _late((target - _off * FACE_UP).clamp(Vector2(-55.0, -32.0), Vector2(55.0, 28.0)), dt)
	if not _p.has("snaps"): return target
	_snap_at -= dt
	if _snap_at <= 0.0:
		_snap_at = _rng.randf_range(0.28, 0.95)
		_snap = target + Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-5.0, 5.0))
	_eased += (_snap - _eased) * (1.0 - exp(-maxf(dt, 0.0) * 16.0))
	return _eased

## The same wish EYES_LEAD seconds ago.
func _late(now: Vector2, dt: float) -> Vector2:
	_clock += dt
	_past_n = (_past_n + 1) % 32
	_past[_past_n] = now; _past_t[_past_n] = _clock
	for k in 32:
		var i := posmod(_past_n - k, 32)
		if _past_t[i] < 0.0: break
		if _clock - _past_t[i] >= EYES_LEAD: return _past[i]
	return now

## Rate and depth follow effort. Held through a blow's strike frames: nobody breathes into a punch.
func _breathe(v, dt: float) -> void:
	var clip = v._clip
	var name: String = clip.name
	if clip.strike > 0.0: _puff = minf(1.0, _puff + dt * 0.45)
	elif name.contains("dash") or name.contains("Dash"): _puff = minf(1.0, _puff + dt * 0.7)
	elif clip.cycle > 0.0 and name.ends_with("run"): _puff = minf(1.0, _puff + dt * 0.12)
	_puff *= exp(-dt / 7.0)
	var hurt := clampf((v._damage - 0.45) / 0.45, 0.0, 1.0)
	effort += (maxf(_puff, hurt) - effort) * minf(1.0, dt * 1.5)
	var br: Array = _p.breath
	# the second fighter a shade faster: the two never stay in step
	var rate: float = minf(float(br[0]) * (1.0 + FASTER * effort), 1.2) * (1.09 if _index == 1 else 1.0)
	var held: bool = clip.strike > 0.0 and v._ct > clip.strike - 0.16 and v._ct < clip.strike + 0.14
	if not held: _phase = fposmod(_phase + dt * TAU * rate, TAU)
	breath = (sin(_phase) + 0.25 * sin(_phase * 2.0)) / 1.1
	swell = SWELL * (1.0 + DEEPER * effort) * (0.5 + 0.5 * breath)

## Two sines that never line up again: a sway without a loop.
func _noise(rate: float, k: float) -> float:
	return sin(_t * TAU * rate + _seed + k * 1.7) * 0.65 + sin(_t * TAU * rate * 1.618 + _seed * 2.3 + k * 4.1) * 0.35

func apply(v, dt: float) -> void:
	_t += dt
	var clip = v._clip
	var busy: bool = clip.strike > 0.0 or clip.expr == "hurt" or clip.cycle > 0.0
	_calm = move_toward(_calm, 0.2 if busy else 1.0, dt * 5.0)
	var down: bool = clip.name.contains("knockdown") or clip.name.contains("launch") or clip.name.contains("getup")
	var calm := 0.0 if down else _calm
	var bone: Dictionary = v._bone
	var a: Array[Quaternion] = v._a
	_off = Vector2.ZERO
	if v._look != null and clip.look > 0.0 and not down and Core.toggles.get("anim_alive", true):
		var q: Quaternion = a[bone.head]
		var up_to: int = v._parent[bone.head]
		while up_to >= 0: q = a[up_to] * q; up_to = v._parent[up_to]
		var face := q * Vector3(0, 0, 1)
		var turned := Vector2(rad_to_deg(atan2(face.x, face.z)), rad_to_deg(asin(clampf(-face.y, -1.0, 1.0))))
		if absf(turned.x) < 100.0: _off = turned * minf(1.0, clip.look * 2.0)        # (turned right round: that is the move, leave it)
	var sway: float = deg_to_rad(_p.sway[0]) * calm
	var rate: float = _p.sway[1]

	# breathing: the chest opens, the shoulders rise a little after it
	var br: Array = _p.breath
	var phase: float = _t * TAU * float(br[0]) + _seed
	var lift := sin(phase) + 0.25 * sin(phase * 2.0)
	var deep := 1.0
	if Core.toggles.get("anim_alive", true):
		_breathe(v, dt)
		phase = _phase
		lift = breath * 1.1
		deep = 1.0 + DEEPER * effort
	else: swell = 0.0; effort = 0.0; _puff = 0.0
	if calm > 0.0:
		_turn(a, bone.chest, Vector3.RIGHT, -deg_to_rad(br[1]) * lift * deep * calm)
		_turn(a, bone.neck, Vector3.RIGHT, deg_to_rad(br[1]) * 0.6 * lift * deep * calm)
		var up: float = deg_to_rad(br[2]) * sin(phase - 0.7) * (0.5 + 0.5 * deep) * calm      # the arms hang from these: less
		_turn(a, bone.clavicleL, Vector3.BACK, up)
		_turn(a, bone.clavicleR, Vector3.BACK, -up)
		# weight drifts over the feet, which stay planted; spine, chest and head answer each other late
		v._hips.x += _noise(rate * 0.55, 0.0) * sway * 0.55
		v._hips.z += _noise(rate * 0.43, 1.0) * sway * 0.45
		_turn(a, bone.spine, Vector3.UP, _noise(rate, 2.0) * sway * 0.8)
		_turn(a, bone.chest, Vector3.BACK, _noise(rate, 3.0) * sway * 0.7)
		_turn(a, bone.head, Vector3.UP, _noise(rate * 1.7, 4.0) * sway * 0.9)
		_turn(a, bone.head, Vector3.BACK, _noise(rate * 1.3, 5.0) * sway * 0.6)
		_turn(a, bone.upperArmL, Vector3.RIGHT, _noise(rate * 1.2, 6.0) * sway)
		_turn(a, bone.upperArmR, Vector3.RIGHT, _noise(rate * 1.1, 7.0) * sway)
		_turn(a, bone.foreArmL, Vector3.UP, _noise(rate * 1.4, 8.0) * sway)
		_turn(a, bone.foreArmR, Vector3.UP, _noise(rate * 1.6, 9.0) * sway)

	# the upper body lags behind the hips and overshoots when they stop: heavy bodies longer
	var at: Vector3 = v.global_position + Vector3(v._hips.z * v.facing, v._hips.y, -v._hips.x) * v._scale
	if dt > 1e-5 and not v._reset and at.distance_squared_to(_was) < 1.0:
		var speed := (at - _was) / dt
		var acc := (speed - _speed) / dt
		_speed = speed
		var h := minf(dt, 1.0 / 30.0)
		var f: Array = _p.follow
		var push: Vector2 = Vector2(clampf(-acc.x * v.facing, -60.0, 60.0) * 0.008 + clampf(acc.y, -60.0, 60.0) * 0.003, clampf(acc.z, -60.0, 60.0) * 0.004) * f[2]
		for i in 2:
			_vel += ((push - _spring) * f[0] - _vel * f[1]) * (h * 0.5)
			_spring += _vel * (h * 0.5)
		_spring = _spring.limit_length(0.22)
	else: _speed = Vector3.ZERO
	_was = at
	if not down:
		_turn(a, bone.chest, Vector3.RIGHT, _spring.x * 0.6)
		_turn(a, bone.head, Vector3.RIGHT, _spring.x * 0.45)
		_turn(a, bone.upperArmL, Vector3.RIGHT, -_spring.x * 0.55)
		_turn(a, bone.upperArmR, Vector3.RIGHT, -_spring.x * 0.55)
		_turn(a, bone.chest, Vector3.BACK, _spring.y * 0.5)

	# thrown: nothing holds still in the air, and no two limbs move together
	if clip.name.ends_with("launch"):
		var t: float = v._t
		var loose := clampf((t - 0.15) / 0.3, 0.0, 1.0)
		var k := 0.0
		for n: String in ["upperArmL", "upperArmR", "thighL", "thighR", "foreArmL", "foreArmR", "shinL", "shinR", "head", "chest"]:
			var amp := 0.3 if n.begins_with("upperArm") else (0.22 if n.begins_with("thigh") else (0.3 if n.begins_with("foreArm") or n.begins_with("shin") else 0.09))
			var w := t * TAU * (1.15 + 0.17 * fmod(k * 2.3, 3.0)) + k * 2.1 + _seed
			# about the axis that really swings that limb: an arm along the side axis would only twist
			var main := Vector3.BACK if n.begins_with("upperArm") else (Vector3.UP if n.begins_with("foreArm") else Vector3.RIGHT)
			var other := Vector3.UP if main == Vector3.BACK else Vector3.BACK
			_turn(a, bone[n], main, sin(w) * amp * 1.3 * loose)
			_turn(a, bone[n], other, sin(w * 0.7 + 1.0) * amp * 0.6 * loose)
			k += 1.0

	# setting off: a short drop and push before the body goes down into its full lean
	if clip.name.ends_with("run") and v._t < 0.3:
		var push := sin(PI * v._t / 0.3)
		v._hips.y -= 0.085 * push
		v._hips.z -= 0.05 * push
		_turn(a, bone.spine, Vector3.RIGHT, -0.14 * push)

	# habits
	if _p.has("hips") and calm > 0.0:       # a figure of eight in the hips, the chest staying on the opponent
		var w := _t * TAU * 0.38 + _seed
		var k: float = _p.hips * calm
		v._hips.x += sin(w) * 0.022 * k
		_turn(a, bone.hips, Vector3.BACK, sin(w) * 0.06 * k); _turn(a, bone.spine, Vector3.BACK, -sin(w - 0.5) * 0.07 * k)
		_turn(a, bone.hips, Vector3.UP, sin(w * 2.0) * 0.035 * k); _turn(a, bone.spine, Vector3.UP, -sin(w * 2.0 - 0.6) * 0.035 * k)
	if _p.has("wrists") and calm > 0.0:     # the wrists draw small circles, never stopping
		var w: float = _t * TAU * float(_p.wrists[1]) + _seed
		var k: float = deg_to_rad(_p.wrists[0]) * calm
		_turn(a, bone.handL, Vector3.UP, sin(w) * k); _turn(a, bone.handL, Vector3.BACK, cos(w) * k)
		_turn(a, bone.handR, Vector3.UP, sin(w + 2.4) * k); _turn(a, bone.handR, Vector3.BACK, cos(w + 2.4) * k)
		_turn(a, bone.foreArmL, Vector3.RIGHT, sin(w - 0.8) * k * 0.4); _turn(a, bone.foreArmR, Vector3.RIGHT, sin(w + 1.6) * k * 0.4)
	if _p.has("bounce") and calm > 0.5:     # low and springy, never quite still
		var w := _t * TAU * 0.85 + _seed
		v._hips.y -= (0.5 + 0.5 * sin(w)) * 0.012 * calm
		_turn(a, bone.head, Vector3.BACK, sin(w * 0.5) * 0.025)
	if _p.has("jitter") and calm > 0.0:     # off balance on purpose, with sudden twitches
		var twitch := pow(maxf(0.0, _noise(1.7, 11.0)), 6.0) * 0.5
		_turn(a, bone.head, Vector3.BACK, (_noise(2.9, 12.0) * 0.05 + twitch * 0.5) * calm)
		_turn(a, bone.clavicleL, Vector3.BACK, twitch * calm); _turn(a, bone.chest, Vector3.UP, _noise(2.3, 13.0) * 0.045 * calm)
		v._hips.x += _noise(1.4, 14.0) * 0.018 * calm
	if _p.has("wings") and not down:        # the arms are wings: they open against a lean and beat once when it lands
		var open: float = absf(_spring.x) * 1.4 + _jolt * 0.35
		_turn(a, bone.upperArmL, Vector3.BACK, open); _turn(a, bone.upperArmR, Vector3.BACK, -open)
	if _p.has("tremor") and _jolt > 0.01:   # stone settling after an impact
		var w := _t * TAU * 13.0
		var k := _jolt * _jolt * 0.035
		_turn(a, bone.chest, Vector3.RIGHT, sin(w) * k); _turn(a, bone.head, Vector3.BACK, sin(w * 1.13) * k)
		_turn(a, bone.upperArmL, Vector3.BACK, sin(w * 0.91) * k); _turn(a, bone.upperArmR, Vector3.BACK, sin(w * 1.07) * k)
	_jolt *= exp(-dt * 3.2)

	_next_fidget -= dt
	if _next_fidget <= 0.0:
		_next_fidget = float(_p.fidget) * _rng.randf_range(0.7, 1.45)
		_side = 1 - _side
		fidget = _side

static func _turn(a: Array[Quaternion], b: int, axis: Vector3, angle: float) -> void:
	a[b] = Quaternion(axis, angle) * a[b]
