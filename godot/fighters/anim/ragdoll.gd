extends RefCounted
## The powered ragdoll (DESIGN_ANIMATION.md section 5), fixed 120 Hz, no Godot physics. View only: the root stays where the
## rules put it. Two parts:
## Struck while standing (or in a scripted pose): damped joint springs on top of the clip, kicked by the blow's torque about
## each joint, so they say what the clip cannot: where it landed and from where. Arms go slack and swing for a moment, planted
## feet do not move (hips and knees take it).
## Thrown, knocked down, against the wall, K.O.: 16 points of a body with muscles pulling each towards the animated pose; it
## tumbles and lands on the real ground. What is shown is the difference between the points and the animated ones, turned back
## into bone rotations, so with no difference the clip comes out exactly and every bone keeps its length and twist.

const Collide := preload("collide.gd")

const H := 1.0 / 120.0
const G := 9.8
const ITER := 4
const TETHER := 0.30                 # how far the pelvis may leave the clip's
const ROOT := 0.34                   # and the rules' root, along the ground
## clips during which the body is thrown about
const LOOSE := ["launch", "knockdown", "groundbounce", "wallSplat"]
const HEAVY := { enma = 1.6, gozan = 1.9 }

enum { OFF, FREE = 2, BLEND = 3 }

## the springs: what moves, the joint it turns about, how fast it swings (rad/s), damping, and how far it may ever go
enum { TRUNK, CHEST_J, NECK_J, ARM_L, ARM_R, ELBOW_L, ELBOW_R, CLAV_L, CLAV_R, HIPS_T, PELVIS_R, SKID }
const SPRINGS := 12
const OMEGA := [15.0, 17.0, 13.0, 14.0, 14.0, 14.0, 14.0, 17.0, 17.0, 13.0, 14.0, 11.0]
const ZETA := [0.45, 0.5, 0.4, 0.55, 0.55, 0.55, 0.55, 0.55, 0.55, 0.65, 0.55, 0.75]
const LIMIT := [0.7, 0.6, 0.85, 1.3, 1.3, 0.8, 0.8, 0.5, 0.5, 0.24, 0.3, 0.2]     # radians; metres for hips and the skidding foot

const PELVIS := 0; const CHEST := 1; const NECK := 2; const HEAD := 3
const SH := 4; const EL := 5; const WR := 6          # left; right is + 3
const HIP := 10; const KN := 11; const AN := 12      # left; right is + 3
const N := 16
const BONE := ["hips", "chest", "neck", "head", "upperArmL", "foreArmL", "handL", "upperArmR", "foreArmR", "handR", "thighL", "shinL", "footL", "thighR", "shinR", "footR"]
const PART := ["hips", "chest", "head", "head", "upperArmL", "foreArmL", "handL", "upperArmR", "foreArmR", "handR", "thighL", "shinL", "footL", "thighR", "shinR", "footR"]
const MASS := [9.0, 9.0, 3.0, 4.0, 2.5, 1.5, 1.0, 2.5, 1.5, 1.0, 5.0, 3.0, 1.5, 5.0, 3.0, 1.5]
## bones of the body, kept at the clip's length
const RODS := [[0, 1], [1, 2], [2, 3], [4, 5], [5, 6], [7, 8], [8, 9], [10, 11], [11, 12], [13, 14], [14, 15],
	# the trunk holds its shape
	[0, 10], [0, 13], [10, 13], [1, 4], [1, 7], [4, 7], [2, 4], [2, 7], [1, 10], [1, 13], [4, 10], [7, 13], [4, 0], [7, 0], [2, 0]]
## [a, b]: never closer than their thickness (hands and elbows out of the trunk, legs not through each other, head not into the chest)
const APART := [[6, 1], [9, 1], [6, 0], [9, 0], [5, 1], [8, 1], [6, 3], [9, 3], [11, 14], [12, 15], [11, 1], [14, 1], [12, 14], [15, 11], [3, 0]]
const NEAR := [[0, 1], [1, 2], [2, 3], [2, 4], [2, 7], [4, 5], [5, 6], [7, 8], [8, 9], [0, 10], [0, 13], [10, 11], [11, 12], [13, 14], [14, 15]]

static var _epoch := 0               # a new round or match: every ragdoll starts over
static var _hooked := false

var mode := OFF
var give := 0.0                      # tests: how far the springs have moved a hand, the head or the chest from the clip, cm
var _sx := PackedVector3Array()      # spring offsets (rotation vectors; metres for the hips) and their speeds
var _sv := PackedVector3Array()
var _rest_at := PackedVector3Array() # where a slack arm wants to be
var _sprung := false
var _since_hit := 9.0
var _slack := 0.0                    # how slack the last blow made the arms, 0..2
var _hacc := 0.0
var _turns: Array[PackedInt32Array] = []          # the bones each spring carries
var _all := PackedInt32Array()
var strength := PackedFloat32Array()
var floor_lift := 0.0                # tests: how far the floor pass last had to move something, metres

var _x := PackedVector3Array()       # world
var _vel := PackedVector3Array()
var _t := PackedVector3Array()       # the animated points now and a frame ago
var _t0 := PackedVector3Array()
var _r := PackedFloat32Array()
var _rate := PackedFloat32Array()    # strength regained per second
var _idx := PackedInt32Array()
var _len := PackedFloat32Array()     # rod lengths this frame
var _min := PackedFloat32Array()
var _ground := PackedFloat32Array()
var _acc := 0.0
var _have_t := false
var _pending: Array = []             # blows not yet given to the points: [point, dir, power]
var _mass := 1.0
var _root := Vector3.ZERO
var _facing := 1.0
var _clock := -1.0
var _round := -1
var _calm := 0.0
# the hand-over back to the clip
var _last: Array[Quaternion] = []    # the output of the last frame, body space
var _prev: Array[Quaternion] = []
var _last_hips := Vector3.ZERO
var _prev_hips := Vector3.ZERO
var _last_dt := 1.0 / 60.0
var _off := {}                       # bone -> [rotation vector, its speed]
var _off_body := [Vector3.ZERO, Vector3.ZERO]
var _off_hips := [Vector3.ZERO, Vector3.ZERO]
var _since := 0.0
var _list := PackedInt32Array()      # hips and everything below, parents first
var _main: Array[int] = []           # the bones the points steer

func setup(v) -> void:
	if not _hooked:
		_hooked = true
		for ev in ["match:reset", "round:start"]: Core.events.on(ev, func(_e): _epoch += 1)
	_mass = HEAVY.get(v.id, 1.0)
	_idx.resize(N); strength.resize(N); _r.resize(N); _rate.resize(N)
	_x.resize(N); _vel.resize(N); _t.resize(N); _t0.resize(N); _ground.resize(N)
	_len.resize(RODS.size()); _min.resize(APART.size())
	for i in N:
		_idx[i] = v._bone[BONE[i]]
		var cap: Dictionary = v._collide.caps.get(PART[i], {})
		_r[i] = float(cap.get("r", 0.07)) * v._scale
	_r[NECK] = _r[HEAD] * 0.6
	_r[SH] *= 1.1; _r[SH + 3] *= 1.1
	var inside := { v._bone.hips: true }
	_list = PackedInt32Array([v._bone.hips])
	for b: int in v._base:
		if inside.has(v._parent[b]): inside[b] = true; _list.append(b)
	_main.clear()
	for name: String in BONE:
		if name != "hips": _main.append(v._bone[name])
	_main.append(v._bone.spine)
	_sx.resize(SPRINGS); _sv.resize(SPRINGS); _rest_at.resize(SPRINGS)
	_turns.clear()
	for name: String in ["spine", "chest", "neck", "upperArmL", "upperArmR", "foreArmL", "foreArmR", "clavicleL", "clavicleR", "hips", "hips"]:
		var top: int = v._bone.get(name, v._bone["upperArm" + name.right(1)] if name.begins_with("clavicle") else v._bone.chest)
		var under := { top: true }
		var list := PackedInt32Array([top])
		for b: int in v._base:
			if under.has(v._parent[b]): under[b] = true; list.append(b)
		_turns.append(list)
	_all = _turns[HIPS_T]
	_clear()

func _clear() -> void:
	mode = OFF
	strength.fill(1.0); _rate.fill(2.0)
	_have_t = false; _pending.clear(); _acc = 0.0; _calm = 0.0; _off.clear(); _last.clear(); _prev.clear()
	_still()

func _still() -> void:
	_sx.fill(Vector3.ZERO); _sv.fill(Vector3.ZERO); _rest_at.fill(Vector3.ZERO)
	_sprung = false; _slack = 0.0; _since_hit = 9.0; _hacc = 0.0; give = 0.0

## The view cut. A turn of the fighter mirrors the clip, so the body mirrors with it; anything else (a jump of the root, a
## tool starting a clip afresh) starts over, so nothing is carried from one scene into the next.
func reset() -> void:
	_have_t = false          # blows waiting are kept: the hit that turns a fighter round cuts first
	if mode == OFF and not _sprung: return
	if _node != null and is_instance_valid(_node):
		var at: Vector3 = _node.global_position
		if at.distance_squared_to(_root) <= 1.4 and float(_node.facing) != _facing:
			for i in N:
				_x[i].x = 2.0 * at.x - _x[i].x
				_vel[i].x = -_vel[i].x
			_facing = _node.facing
			return          # the springs are in body space: they turn with the fighter
	_clear()

var _node: Node3D

## A blow landed. point and dir are in the world, power 0..1.
func hit(point: Vector3, dir: Vector3, power: float) -> void:
	_pending.append([point, dir, clampf(power, 0.05, 1.0)])

func done() -> bool:
	return mode == OFF and not _sprung and _pending.is_empty()

# ---- the frame ---------------------------------------------------------------------------------------------------------

func apply(v, dt: float) -> void:
	_node = v
	if _round != _epoch or _clock >= 0.0 and v._clock - _clock > 0.2: _clear()          # a new round, or switched off and on
	_round = _epoch; _clock = v._clock; _root = v.global_position; _facing = v.facing
	var sim: Variant = null
	if Core.mod.has("game"): sim = Core.mod.game.get("sim")
	var cine: bool = sim != null and sim.cine != null
	var loose: bool = not cine and v._clip_name in LOOSE
	var h := maxf(dt, 0.0)
	if not loose and mode != FREE:
		if mode == BLEND: _hand_back(v, dt)
		for p: Array in _pending: _jolt(v, p[0], p[1], p[2], cine)
		_pending.clear()
		if _sprung: _spring(v, h)
		_have_t = false
		return
	if not loose:          # up off the floor, or recovered in the air: hand the body back to the clip
		_begin_blend(v)
		_hand_back(v, dt)
		return
	var xf: Transform3D = v._body.global_transform
	_read(v, xf)
	if not _have_t:
		_t0 = _t.duplicate()
		_have_t = true
	if mode != FREE:
		# the points start where the body is on screen: the clip, a hand-over under way, a blow still swinging
		var clip := _t.duplicate()
		if mode == BLEND or _sprung:
			var d: Array[Quaternion] = v._d.duplicate()
			var p: PackedVector3Array = v._p.duplicate()
			if mode == BLEND: _hand_back(v, 0.0)
			if _sprung: _spring(v, 0.0)
			_read(v, xf)
			_x = _t.duplicate()
			_t = clip; v._d = d; v._p = p
		else: _x = _t.duplicate()
		# the speed the body already has: nothing may stop dead when the muscles let go
		for i in N: _vel[i] = ((_t[i] - _t0[i]) / h).limit_length(12.0) if h > 0.0 else Vector3.ZERO
		strength.fill(1.0)
		mode = FREE; _calm = 0.0; _off.clear(); _still()
	for p: Array in _pending: _blow(v, p[0], p[1], p[2])
	_pending.clear()

	if h > 0.0:
		_simulate(v, h)
		_t0 = _t.duplicate()
		_last_dt = h

	_pose(v, xf)
	v._ground_weapon()
	if h > 0.0 or _last.is_empty():
		_prev = _last; _prev_hips = _last_hips
		_last = v._d.duplicate(); _last_hips = v._p[v._bone.hips]

# ---- struck: springs on the joints -------------------------------------------------------------------------------------

## The rules' point says how high and how far in the blow landed; the striking limb of the other body, when it is known,
## also says on which side.
func _where(v, point: Vector3) -> Vector3:
	var o: Variant = v.other
	if o != null and o._reach != null and o._reach.has_point and (o._reach.clip_point as Vector3).distance_to(point) < 0.7:
		return point.lerp(o._reach.clip_point, 0.7)
	return point

## A velocity kick that would carry the spring to `peak` at its first swing.
func _kick(i: int, peak: Vector3) -> void:
	var z: float = ZETA[i]
	_sv[i] += peak * float(OMEGA[i]) * exp(z / sqrt(1.0 - z * z) * acos(z))

static func _torque(at: Vector3, pivot: Vector3, force: Vector3) -> Vector3:
	var r := (at - pivot).cross(force)
	return r.normalized() if r.length_squared() > 1e-8 else Vector3.ZERO

func _jolt(v, point: Vector3, dir: Vector3, power: float, cine: bool) -> void:
	var inv: Transform3D = v._body.global_transform.affine_inverse()
	var at := inv * _where(v, point)
	var f := inv.basis * dir
	f.y *= 0.4
	f = f.normalized() if f.length_squared() > 1e-8 else Vector3(0, 0, -1)
	# light about 1, heavy about 2; a heavy body gives less, a heavy attacker drives harder
	var k := lerpf(0.95, 1.75, clampf((power - 0.2) / 0.45, 0.0, 1.0)) + maxf(0.0, power - 0.65) * 0.5
	k /= sqrt(_mass)
	if v.other != null: k *= sqrt(float(HEAVY.get(v.other.id, 1.0)))
	if cine: k = minf(k, 0.35)          # the scripted pose wins: a flinch only
	var b: Dictionary = v._bone
	var p: PackedVector3Array = v._p
	var hips: Vector3 = p[b.hips]; var chest: Vector3 = p[b.chest]; var neck: Vector3 = p[b.neck]; var spine: Vector3 = p[b.spine]
	var up := Vector3.UP
	var back := Vector3(f.x, 0, f.z).normalized()
	var swing := [0.55, 0.55]          # how far each arm is left behind, L R
	if at.y > neck.y - 0.05:
		# head: it snaps away, the jaw side first, and drags the rest after it
		var lat := at.x - neck.x
		var turn := signf(lat) if absf(lat) > 0.015 else (1.0 if v.index else -1.0)
		_kick(NECK_J, (_torque(at, neck, f) * 0.6 + up * (-turn * 0.4)) * k)
		_kick(TRUNK, _torque(at, spine, f) * 0.12 * k)
		_kick(CHEST_J, up * (-turn * 0.14) * k)
		_kick(HIPS_T, back * 0.025 * k)
		swing = [0.3, 0.3]
	elif at.y < hips.y - 0.1:
		# leg: the knee gives and the body dips on that side
		var side := 1.0 if at.x > hips.x else -1.0
		_kick(HIPS_T, Vector3(side * 0.045, -0.11, back.z * 0.04) * k)
		_kick(PELVIS_R, Vector3(0, 0, -side * 0.15) * k)
		_kick(TRUNK, Vector3(0.12, 0, -side * 0.1) * k)
		_kick(NECK_J, Vector3(0.1, 0, side * 0.12) * k)
		swing = [0.0, 0.0]
		for i in 2: _kick(ARM_L + i, Vector3(-0.2, 0, (0.55 if i == 0 else -0.55)) * k)          # flung out for balance
	elif at.y > chest.y - 0.02 and absf(at.x - chest.x) > 0.1:
		# shoulder: driven back, the trunk twists round it, the free arm swings
		var side := 1.0 if at.x > chest.x else -1.0
		var i := 0 if side > 0.0 else 1
		_kick(CLAV_L + i, Vector3(0, side * 0.5, side * 0.15) * k)
		_kick(CHEST_J, Vector3(-0.16, side * 0.6, 0) * k)
		_kick(TRUNK, Vector3(-0.14, side * 0.3, side * 0.06) * k)
		_kick(NECK_J, Vector3(0.1, -side * 0.36, 0) * k)
		_kick(HIPS_T, back * 0.04 * k)
		swing[i] = 0.35
		swing[1 - i] = 0.0
		_kick(ARM_L + 1 - i, Vector3(-0.75, side * 0.35, 0) * k)
	elif at.y < chest.y + 0.02:
		# belly: folds over the blow, the hips go back, arms and head come forward
		_kick(TRUNK, Vector3(0.45, 0, 0) * k)
		_kick(CHEST_J, Vector3(0.24, 0, 0) * k)
		_kick(NECK_J, Vector3(0.28, 0, 0) * k)
		_kick(HIPS_T, (back * 0.09 + Vector3(0, -0.035, 0)) * k)
		swing = [0.7, 0.7]
	else:
		# chest: thrown back, the head and the arms left behind for a moment
		_kick(TRUNK, _torque(at, spine, f) * 0.3 * k)
		_kick(CHEST_J, _torque(at, spine, f) * 0.2 * k)
		_kick(NECK_J, Vector3(0.38, 0, 0) * k)
		_kick(HIPS_T, back * 0.07 * k)
		swing = [0.7, 0.7]
	for i in 2:
		var s := "R" if i else "L"
		var arm: Vector3 = (p[b["hand" + s]] as Vector3) - (p[b["upperArm" + s]] as Vector3)
		var lag := arm.cross(-f)
		if lag.length_squared() > 1e-6 and swing[i] > 0.0: _kick(ARM_L + i, lag.normalized() * float(swing[i]) * k)
		_kick(ELBOW_L + i, Vector3(-0.3 * k, 0, 0))
		# slack arms sag: towards hanging straight down
		var down := arm.cross(Vector3.DOWN)
		_rest_at[ARM_L + i] = down.normalized() * minf(0.5, arm.angle_to(Vector3.DOWN) * 0.4) if down.length_squared() > 1e-6 else Vector3.ZERO
	_slack = minf(1.6, k)
	_since_hit = 0.0
	_sprung = true

## A guard taking a blow: driven back into the face, head and upper body rock, the rear foot slides back and catches
## (called by reach.gd on the block). Light is a quick knock, heavy drives the whole figure.
func brace(v, power: float) -> void:
	var heavy := clampf((power - 0.2) / 0.45, 0.0, 1.0)
	var k := lerpf(0.55, 1.05, heavy) / sqrt(_mass)
	var b: Dictionary = v._bone
	var face: Vector3 = v._p[b.head]
	for i in 2:
		var s := "R" if i else "L"
		var shoulder: Vector3 = v._p[b["upperArm" + s]]
		var fore: Vector3 = (v._p[b["hand" + s]] as Vector3) - shoulder
		var toward := fore.cross(face - shoulder)
		if toward.length_squared() > 1e-6: _kick(ARM_L + i, toward.normalized() * 0.24 * k)
		_kick(ELBOW_L + i, Vector3(0.3 * k, 0, 0))
		_kick(CLAV_L + i, Vector3(-0.12, (0.2 if i == 0 else -0.2), 0) * k)
	_kick(TRUNK, Vector3(-0.15, 0, 0) * k)
	_kick(NECK_J, Vector3(0.14, 0, 0) * k)
	_kick(HIPS_T, Vector3(0, -0.02 - 0.015 * heavy, -0.075) * k)
	_kick(SKID, Vector3(-0.11 - 0.01 * heavy, 0, 0) * k)
	_slack = 0.0; _since_hit = 9.0
	_sprung = true

## Advance the springs by dt and lay them over the pose.
func _spring(v, dt: float) -> void:
	_hacc += dt
	var steps := int((_hacc + 1e-6) / H)
	if steps > 0:
		steps = mini(steps, 8)
		_hacc = maxf(0.0, _hacc - steps * H) if steps < 8 else 0.0
		for step in steps:
			_since_hit += H
			# arms let go for a quarter second or so, then take hold again
			var slack := smoothstep(0.0, 0.07, _since_hit) * (1.0 - smoothstep(0.27, 0.55, _since_hit))
			for i in SPRINGS:
				var om: float = OMEGA[i]
				var z: float = ZETA[i]
				var goal := Vector3.ZERO
				if i >= ARM_L and i <= ELBOW_R:
					om = lerpf(om * 1.15, om * 0.55, slack)
					z = lerpf(z + 0.2, z * 0.45, slack)
					if i <= ARM_R: goal = _rest_at[i] * (slack * minf(1.0, _slack))
					else: goal = Vector3(-0.4 * slack * minf(1.0, _slack), 0, 0)
				var vel := (_sv[i] + (goal - _sx[i]) * (om * om * H)) / (1.0 + 2.0 * z * om * H + om * om * H * H)
				var x := _sx[i] + vel * H
				var far: float = LIMIT[i]
				if x.length_squared() > far * far:
					x = x.normalized() * far
					vel -= x.normalized() * maxf(0.0, vel.dot(x.normalized()))
				_sv[i] = vel; _sx[i] = x
		if _since_hit > 0.6:
			var rest := true
			for i in SPRINGS:
				if _sx[i].length_squared() > 1e-5 or _sv[i].length_squared() > 2e-3: rest = false; break
			if rest: _still(); return
	_lay(v)

static func _q(r: Vector3) -> Quaternion:
	var a := r.length()
	return Quaternion(r / a, a) if a > 1e-5 else Quaternion.IDENTITY

## Turns the bones a spring carries about their first joint.
func _twist(v, i: int, r: Vector3) -> void:
	if r.length_squared() < 1e-8: return
	var list := _turns[i]
	var q := _q(r)
	var pivot: Vector3 = v._p[list[0]]
	for b in list:
		v._d[b] = q * (v._d[b] as Quaternion)
		v._p[b] = pivot + q * ((v._p[b] as Vector3) - pivot)

func _lay(v) -> void:
	var b: Dictionary = v._bone
	var head0: Vector3 = v._p[b.head]; var chest0: Vector3 = v._p[b.chest]
	var hand0: Vector3 = v._p[b.handL]; var hand1: Vector3 = v._p[b.handR]
	var neck0 := ((v._d[b.chest] as Quaternion).inverse() * (v._d[b.head] as Quaternion)).normalized().get_angle()
	if neck0 > PI: neck0 = TAU - neck0
	var planted: Array = v.planted
	var feet: Array[Vector3] = [v._p[b.footL], v._p[b.footR]]
	var turned: Array[Quaternion] = [v._d[b.footL], v._d[b.footR]]
	_twist(v, PELVIS_R, _sx[PELVIS_R])
	for i in _all: v._p[i] += _sx[HIPS_T]
	# a blocked blow skids the rear foot back before it catches
	if planted[0] and planted[1] and _sx[SKID].x < -0.002: feet[0 if feet[0].z < feet[1].z else 1].z += _sx[SKID].x
	# planted feet stay where the clip and the floor put them: the hips are held within the legs' reach
	for turn in 2:
		for side in 2:
			if not planted[side]: continue
			var s := "R" if side else "L"
			var hip: Vector3 = v._p[b["thigh" + s]]
			var long: float = (v._offset[b["shin" + s]].length() + v._offset[b["foot" + s]].length()) * 0.993
			var far: float = hip.distance_to(feet[side])
			if far > long:
				var pull: Vector3 = (feet[side] - hip) * ((far - long) / far)
				for i in _all: v._p[i] += pull
	_twist(v, TRUNK, _sx[TRUNK])
	_twist(v, CHEST_J, _sx[CHEST_J])
	_twist(v, CLAV_L, _sx[CLAV_L]); _twist(v, CLAV_R, _sx[CLAV_R])
	_twist(v, ARM_L, _sx[ARM_L]); _twist(v, ARM_R, _sx[ARM_R])
	for side in 2:
		# the elbow is a hinge: it opens or closes, never past straight and never folded flat
		var s := "R" if side else "L"
		var upper: Vector3 = (v._p[b["foreArm" + s]] as Vector3) - (v._p[b["upperArm" + s]] as Vector3)
		var lower: Vector3 = (v._p[b["hand" + s]] as Vector3) - (v._p[b["foreArm" + s]] as Vector3)
		var hinge := upper.cross(lower)
		if hinge.length_squared() < 1e-8: continue
		var bend := upper.angle_to(lower)
		var by := clampf(_sx[ELBOW_L + side].x, minf(0.0, 0.14 - bend), maxf(0.0, 2.5 - bend))
		_twist(v, ELBOW_L + side, hinge.normalized() * by)
	_twist(v, NECK_J, _sx[NECK_J])
	# a neck only goes so far: never past what the clip has it at, or 75 degrees, against the chest
	var turned_by := ((v._d[b.chest] as Quaternion).inverse() * (v._d[b.head] as Quaternion)).normalized()
	var angle := turned_by.get_angle()
	if angle > PI: angle = TAU - angle
	var allowed := maxf(neck0, deg_to_rad(75.0))
	if angle > allowed: _twist(v, NECK_J, -_sx[NECK_J] * clampf((angle - allowed) / maxf(_sx[NECK_J].length(), 1e-4), 0.0, 1.0))
	for side in 2:
		var s := "R" if side else "L"
		if planted[side]:
			Collide._ik(v, b["thigh" + s], b["shin" + s], b["foot" + s], feet[side], true)
			# the sole keeps lying as it lay
			var ft: int = b["foot" + s]
			var keep: Quaternion = turned[side] * (v._d[ft] as Quaternion).inverse()
			var at: Vector3 = v._p[ft]
			var toe: int = b["toe" + s]
			v._d[ft] = turned[side]; v._d[toe] = keep * (v._d[toe] as Quaternion); v._p[toe] = at + keep * ((v._p[toe] as Vector3) - at)
	# a swung arm takes its weapon along: keep it out of the body, and the second hand on the shaft
	if _slack > 0.0 and _since_hit < 0.6: v._collide.clear_weapons(v)
	give = maxf(maxf((v._p[b.head] as Vector3).distance_to(head0), (v._p[b.chest] as Vector3).distance_to(chest0)), maxf((v._p[b.handL] as Vector3).distance_to(hand0), (v._p[b.handR] as Vector3).distance_to(hand1))) * v._scale * 100.0

## The animated pose as 16 points of the world.
func _read(v, xf: Transform3D) -> void:
	var p: PackedVector3Array = v._p
	for i in N: _t[i] = xf * p[_idx[i]]
	_t[HEAD] = xf * (p[_idx[HEAD]] + (v._d[_idx[HEAD]] as Quaternion) * Vector3(0, 0.13, 0.01))

## A blow on a body already tumbling: the points round it take the impulse.
func _blow(v, point: Vector3, dir: Vector3, power: float) -> void:
	var at := 0
	var best := INF
	for i in N:
		var d := _x[i].distance_squared_to(point)
		if d < best: best = d; at = i
	var ring := PackedInt32Array(); ring.resize(N); ring.fill(3)
	ring[at] = 0
	for pass_k in 2:
		for e: Array in NEAR:
			if ring[e[0]] == pass_k and ring[e[1]] > pass_k + 1: ring[e[1]] = pass_k + 1
			if ring[e[1]] == pass_k and ring[e[0]] > pass_k + 1: ring[e[0]] = pass_k + 1
	var push := dir.normalized() * (1.1 + 4.5 * power) / _mass
	var share := [1.0, 0.65, 0.35, 0.12]
	for i in N:
		_vel[i] += push * share[ring[i]]
		strength[i] = minf(strength[i], 0.2 + 0.2 * ring[i])

# ---- the solver --------------------------------------------------------------------------------------------------------

func _simulate(v, dt: float) -> void:
	_acc += dt
	var steps := int((_acc + 1e-6) / H)
	if steps <= 0: return
	steps = mini(steps, 6)
	_acc = maxf(0.0, _acc - steps * H) if steps < 6 else 0.0
	for k in RODS.size():
		var e: Array = RODS[k]
		_len[k] = _t[e[0]].distance_to(_t[e[1]])
	for k in APART.size():
		var e: Array = APART[k]
		# never demand more room than the clip itself leaves
		_min[k] = minf((_r[e[0]] + _r[e[1]]) * 0.85, _t[e[0]].distance_to(_t[e[1]]))
	for i in N: _ground[i] = Core.ground(_x[i].x, _x[i].z)
	var floor_k := 0.13 if _mass > 1.0 else 0.09
	var root_flat := Vector2(_root.x, _root.z)
	var before := PackedVector3Array(); before.resize(N)
	var w := PackedFloat32Array(); w.resize(N)
	for i in N: w[i] = 1.0 / MASS[i]
	var poles := _poles()
	for step in steps:
		var u := float(step + 1) / steps
		var fastest := 0.0
		for i in N:
			var s := strength[i]
			s = maxf(floor_k, s - H * 7.0)
			# the pelvis keeps its grip on the rules' path, the trunk a little of it
			if i == PELVIS: s = maxf(s, 0.42)
			elif i <= NECK or i == HIP or i == HIP + 3 or i == SH or i == SH + 3: s = maxf(s, floor_k + 0.08)
			strength[i] = s
			var om := 3.5 + 42.0 * s * s
			var goal := _t0[i].lerp(_t[i], u)
			var vt := (_t[i] - _t0[i]) / dt
			var vel := _vel[i]
			vel.y -= G * H * (1.0 if i != PELVIS else (1.0 - s) * (1.0 - s))
			vel = (vel + (goal - _x[i]) * (om * om * H) + vt * (2.0 * om * H)) / (1.0 + 2.0 * om * H + om * om * H * H)
			before[i] = _x[i]
			_x[i] += vel * H
		for it in ITER:
			for k in RODS.size():
				var e: Array = RODS[k]
				var a: int = e[0]; var b: int = e[1]
				var d := _x[b] - _x[a]
				var l := d.length()
				if l < 1e-5: continue
				var c := d * ((l - _len[k]) / l / (w[a] + w[b]))
				_x[a] += c * w[a]; _x[b] -= c * w[b]
			if it & 1:
				for k in APART.size():
					var e: Array = APART[k]
					var a: int = e[0]; var b: int = e[1]
					var d := _x[b] - _x[a]
					var l := d.length()
					if l >= _min[k] or l < 1e-5: continue
					var c := d * ((l - _min[k]) / l / (w[a] + w[b]))
					_x[a] += c * w[a]; _x[b] -= c * w[b]
				_hinges(poles)
			for i in N:
				var low: float = _ground[i] + _r[i]
				if _x[i].y < low:
					_x[i].y = low
					before[i].x = lerpf(before[i].x, _x[i].x, 0.22); before[i].z = lerpf(before[i].z, _x[i].z, 0.22)          # friction
		# held to the rules: the whole body is carried back, nothing stretches
		var pull := Vector3.ZERO
		var away := _x[PELVIS] - _t0[PELVIS].lerp(_t[PELVIS], u)
		if away.length() > TETHER: pull = away.normalized() * TETHER - away
		var flat := Vector2(_x[PELVIS].x + pull.x, _x[PELVIS].z + pull.z) - root_flat
		var allow := maxf(ROOT, Vector2(_t[PELVIS].x - _root.x, _t[PELVIS].z - _root.z).length())
		if flat.length() > allow:
			var back := flat.normalized() * allow - flat
			pull.x += back.x; pull.z += back.y
		if pull != Vector3.ZERO:
			for i in N: _x[i] += pull; before[i] += pull
		for i in N:
			var vel := (_x[i] - before[i]) / H
			_vel[i] = vel
		# joints have friction: neighbours do not swing freely against each other (this is what stops the rubber look)
		var damp := 0.06
		for e: Array in NEAR:
			var a: int = e[0]; var b: int = e[1]
			var rel := (_vel[b] - _vel[a]) * (damp / (w[a] + w[b]))
			_vel[a] += rel * w[a]; _vel[b] -= rel * w[b]
		for i in N:
			if _x[i].y - _ground[i] - _r[i] < 0.01: _vel[i] *= 0.9
			fastest = maxf(fastest, _vel[i].length_squared())
		_calm = _calm + H if fastest < 0.004 else 0.0

## Which way each knee and elbow is closed in the clip (world), from the line through its limb.
func _poles() -> PackedVector3Array:
	var out := PackedVector3Array()
	var across := _t[HIP] - _t[HIP + 3]
	var fwd := across.cross(_t[CHEST] - _t[PELVIS]).normalized()
	for limb: Array in [[HIP, KN, AN, 1.0], [HIP + 3, KN + 3, AN + 3, 1.0], [SH, EL, WR, -1.0], [SH + 3, EL + 3, WR + 3, -1.0]]:
		var a := _t[limb[0]]; var m := _t[limb[1]]; var b := _t[limb[2]]
		var axis := (b - a).normalized()
		var pole := (m - a) - axis * (m - a).dot(axis)
		var usual: Vector3 = fwd * float(limb[3])
		usual -= axis * usual.dot(axis)
		out.append((pole + usual * 0.04).normalized())
	return out

## A knee does not fold forwards nor an elbow backwards, and neither folds flat.
func _hinges(poles: PackedVector3Array) -> void:
	var k := 0
	for limb: Array in [[HIP, KN, AN, 0, 1], [HIP + 3, KN + 3, AN + 3, 0, 1], [SH, EL, WR, 1, 0], [SH + 3, EL + 3, WR + 3, 1, 0]]:
		var a: int = limb[0]; var m: int = limb[1]; var b: int = limb[2]
		var axis := _x[b] - _x[a]
		var l := axis.length()
		var l1 := _t[a].distance_to(_t[m]); var l2 := _t[m].distance_to(_t[b])
		var least := minf(l1 + l2, _t[a].distance_to(_t[b]))
		least = minf(least, sqrt(maxf(0.0, l1 * l1 + l2 * l2 + 2.0 * l1 * l2 * -0.8)))          # 143 degrees at most
		if l > 1e-5 and l < least:
			var c := axis * ((least - l) / l * 0.5)
			_x[a] -= c * 0.4; _x[b] += c * 1.6
		if l > 1e-5:
			axis /= l
			var side := (_x[m] - _x[a]) - axis * (_x[m] - _x[a]).dot(axis)
			var want := poles[k] - axis * poles[k].dot(axis)
			var d := side.dot(want.normalized())
			if d < 0.0:
				var c := want.normalized() * (-d)
				_x[m] += c * 0.7; _x[a] -= c * 0.15; _x[b] -= c * 0.15
		k += 1

# ---- points back into bones --------------------------------------------------------------------------------------------

static func _frame(across: Vector3, up: Vector3) -> Basis:
	var y := up.normalized()
	var x := across - y * across.dot(y)
	if x.length_squared() < 1e-8: x = y.cross(Vector3(0, 0, 1))
	x = x.normalized()
	return Basis(x, y, x.cross(y))

static func _arc(a: Vector3, b: Vector3) -> Quaternion:
	if a.length_squared() < 1e-8 or b.length_squared() < 1e-8: return Quaternion.IDENTITY
	return Quaternion(a.normalized(), b.normalized())

func _pose(v, xf: Transform3D) -> void:
	var inv := xf.affine_inverse()
	var s := PackedVector3Array(); s.resize(N)
	var a := PackedVector3Array(); a.resize(N)
	var lead := _acc          # the fraction of a step not yet solved
	for i in N:
		s[i] = inv * (_x[i] + _vel[i] * lead)
		a[i] = inv * _t[i]
	var qh := (_frame(s[HIP] - s[HIP + 3], s[CHEST] - s[PELVIS]) * _frame(a[HIP] - a[HIP + 3], a[CHEST] - a[PELVIS]).transposed()).get_rotation_quaternion()
	var qc := (_frame(s[SH] - s[SH + 3], s[NECK] - s[CHEST]) * _frame(a[SH] - a[SH + 3], a[NECK] - a[CHEST]).transposed()).get_rotation_quaternion()
	var qn := _arc(qc * (a[HEAD] - a[NECK]), s[HEAD] - s[NECK]) * qc
	var q := { PELVIS: qh }
	var turn := {}          # model bone -> rotation on top of the clip
	turn[_idx[PELVIS]] = qh
	turn[v._bone.spine] = qh.slerp(qc, 0.5)
	turn[_idx[CHEST]] = qc
	turn[_idx[NECK]] = qc.slerp(qn, 0.5)
	turn[_idx[HEAD]] = qn
	for side in 2:
		var o := side * 3
		var qu := _arc(qc * (a[EL + o] - a[SH + o]), s[EL + o] - s[SH + o]) * qc
		var qf := _arc(qu * (a[WR + o] - a[EL + o]), s[WR + o] - s[EL + o]) * qu
		turn[_idx[SH + o]] = qu; turn[_idx[EL + o]] = qf; turn[_idx[WR + o]] = qf
		var qt := _arc(qh * (a[KN + o] - a[HIP + o]), s[KN + o] - s[HIP + o]) * qh
		var qs := _arc(qt * (a[AN + o] - a[KN + o]), s[AN + o] - s[KN + o]) * qt
		turn[_idx[HIP + o]] = qt; turn[_idx[KN + o]] = qs; turn[_idx[AN + o]] = qs
	_rebuild(v, turn, s[PELVIS] - a[PELVIS])

## New global rotations for the steered bones, everything else rides its parent; positions from the clip's own offsets.
func _rebuild(v, turn: Dictionary, hips_by: Vector3) -> void:
	var d0: Array[Quaternion] = v._d.duplicate()
	var p0: PackedVector3Array = v._p.duplicate()
	var hips: int = v._bone.hips
	for b in _list:
		var par: int = v._parent[b]
		if turn.has(b): v._d[b] = ((turn[b] as Quaternion) * d0[b]).normalized()
		else: v._d[b] = v._d[par] * (d0[par].inverse() * d0[b])
		if b == hips: v._p[b] = p0[b] + hips_by
		else: v._p[b] = v._p[par] + (v._d[par] as Quaternion) * (d0[par].inverse() * (p0[b] - p0[par]))

# ---- the floor ---------------------------------------------------------------------------------------------------------

## Nothing ends up under the ground: a hand or a foot is lifted by its limb, the head or the trunk lifts the body.
## Runs after the collision pass, which moves the arms last (collide.gd).
func floor_ends(v) -> void:
	floor_lift = 0.0
	if mode == OFF: return
	var xf: Transform3D = v._body.global_transform
	var inv := xf.affine_inverse()
	var lift := 0.0
	var trunk := [[_idx[PELVIS], Vector3.ZERO, _r[PELVIS]], [_idx[CHEST], Vector3.ZERO, _r[CHEST]], [_idx[HEAD], Vector3(0, 0.13, 0.01), _r[HEAD]]]
	for e: Array in trunk:
		var w: Vector3 = xf * ((v._p[e[0]] as Vector3) + (v._d[e[0]] as Quaternion) * (e[1] as Vector3))
		lift = maxf(lift, Core.ground(w.x, w.z) + float(e[2]) * 0.55 - w.y)
	if lift > 0.0:
		var by := inv.basis * Vector3(0, lift, 0)
		for b in _list: v._p[b] += by
		floor_lift = lift
	for side in 2:
		var n := "R" if side else "L"
		var out := 0.075 if side == 0 else -0.075
		for limb: Array in [["thigh", "shin", "foot", v._bone["toe" + n], Vector3.ZERO, _r[AN]], ["upperArm", "foreArm", "hand", v._bone["hand" + n], Vector3(out, -0.015, 0), _r[WR]]]:
			var end: int = v._bone[limb[2] + n]
			var tip: int = limb[3]
			var rise := 0.0
			for pt: Vector3 in [v._p[end], (v._p[tip] as Vector3) + (v._d[tip] as Quaternion) * (limb[4] as Vector3)]:
				var w: Vector3 = xf * pt
				rise = maxf(rise, Core.ground(w.x, w.z) + float(limb[5]) * 0.6 - w.y)
			if rise <= 0.002: continue
			floor_lift = maxf(floor_lift, rise)
			Collide._ik(v, v._bone[limb[0] + n], v._bone[limb[1] + n], end, (v._p[end] as Vector3) + inv.basis * Vector3(0, rise, 0), true)

# ---- back to the clip --------------------------------------------------------------------------------------------------

static func _vec(q: Quaternion) -> Vector3:
	if q.w < 0.0: q = -q
	var v := Vector3(q.x, q.y, q.z)
	var s := v.length()
	return v * (2.0 * atan2(s, q.w) / s) if s > 1e-6 else Vector3.ZERO

static func _quat(r: Vector3) -> Quaternion:
	var a := r.length()
	return Quaternion(r / a, a) if a > 1e-5 else Quaternion.IDENTITY

## Keep the difference between the body as it lies (and how it was moving) and the clip that now takes over: the whole
## body's turn first, then each bone against the trunk, so no limb goes round the other way.
func _begin_blend(v) -> void:
	if _last.is_empty():
		mode = OFF
		return
	var prev: Array[Quaternion] = _prev if not _prev.is_empty() else _last
	var hips: int = v._bone.hips
	var dt := maxf(_last_dt, 1.0 / 120.0)
	var whole := _vec(_last[hips] * (v._d[hips] as Quaternion).inverse())
	var whole0 := _vec(prev[hips] * (v._d[hips] as Quaternion).inverse())
	if whole0.dot(whole) < 0.0: whole0 = whole
	_off_body = [whole, ((whole - whole0) / dt).limit_length(12.0)]
	_off.clear()
	for b in _main:
		var clip: Quaternion = (v._d[hips] as Quaternion).inverse() * v._d[b]
		var now := _vec((_last[hips].inverse() * _last[b]) * clip.inverse())
		var was := _vec((prev[hips].inverse() * prev[b]) * clip.inverse())
		if was.dot(now) < 0.0: was = now
		_off[b] = [now, ((now - was) / dt).limit_length(14.0)]
	var by: Vector3 = _last_hips - v._p[hips]
	var vel := ((_last_hips - (_prev_hips if not _prev.is_empty() else _last_hips)) / dt).limit_length(5.0)
	_off_hips = [by, vel]
	_since = 0.0
	mode = BLEND
	strength.fill(1.0)

## Critically damped: the offset and its speed die away together.
static func _decay(e: Array, t: float, om: float) -> Vector3:
	var x: Vector3 = e[0]; var v: Vector3 = e[1]
	return (x + (v + x * om) * t) * exp(-om * t)

func _hand_back(v, dt: float) -> void:
	if mode != BLEND: return
	_since += dt
	const OM := 12.0
	if _since > 0.62:
		mode = OFF; _off.clear(); _last.clear(); _prev.clear(); _have_t = false
		return
	var d0: Array[Quaternion] = v._d
	var hips: int = v._bone.hips
	var whole := _quat(_decay(_off_body, _since, OM))
	var turn := {}
	turn[hips] = whole
	for b: int in _off:
		var clip: Quaternion = (d0[hips] as Quaternion).inverse() * d0[b]
		turn[b] = whole * d0[hips] * _quat(_decay(_off[b], _since, OM)) * clip * (d0[b] as Quaternion).inverse()
	_rebuild(v, turn, _decay(_off_hips, _since, OM))
	v._ground_weapon()
