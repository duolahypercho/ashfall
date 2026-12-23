extends RefCounted
## Contact IK (DESIGN_ANIMATION.md section 4): a blow that connects goes onto the victim's real surface, a guard goes to where
## the blow arrives, a thrower's hands close on the body they hold. View only: the clip is sampled afresh every frame and
## this corrects it, so nothing here can move a rule, a position or a frame count.
## Work is done in the fighter's own body space; the other body's measured capsules are brought over into it.

const Collide := preload("collide.gd")

const MAX := 0.25                      # most a blow may be corrected, metres of the model
const DRIFT := 0.25                    # off the ground the whole picture of the attacker may also move this much
const PRESS := 0.012                   # how far the striking surface sinks into the target: touching, not floating
const DEEP := 0.06                     # a blow buried deeper than this is drawn back
const BEND := deg_to_rad(8.0)          # elbows and knees never straighten beyond this
const EASE := 0.12                     # in and out, seconds
## part -> handicap when choosing the nearest place: the trunk and the head are what a blow is meant for
const TARGETS := { head = 0.0, chest = 0.0, spine = 0.0, hips = 0.0, upperArmL = 0.04, upperArmR = 0.04, foreArmL = 0.04, foreArmR = 0.04,
	thighL = 0.02, thighR = 0.02, shinL = 0.04, shinR = 0.04 }
const SOLID := ["head", "chest", "spine", "hips", "upperArmL", "upperArmR", "foreArmL", "foreArmR", "thighL", "thighR", "shinL", "shinR"]
const BLOCKING := ["block", "crouchBlock", "blockHit"]
const GUARD := ["foreArmL", "foreArmR", "handL", "handR"]

var clip_point := Vector3.ZERO         # world: where my clip aims the blow, before any correction (the guard reads it)
var clip_end := Vector3.ZERO           # world: the other end of the striking segment (the guard may meet it anywhere along it)
var clip_radius := 0.05
var has_point := false
var weight := 0.0                      # of the correction of the blow now (tests)
var amount := 0.0                      # metres it moved the striking part (tests)

var _delta := Vector3.ZERO             # smoothed correction of the blow
var _target := ""                      # the part of the other body aimed at, kept while it stays nearly the nearest
var _clip_key := ""
var _pull := 0.0                        # a blow buried in the body: the attacker's picture drawn back, metres
var _go := 0                           # decided at the strike: 1 reach, -1 too far, 0 not yet
var _last_t := 0.0
var _guard := 0.0
var _guard_delta := Vector3.ZERO
var _guard_side := 1
var _guard_bone := "foreArm"
var _guard_at := Vector3.ZERO
var _blocked := false
var _grab := 0.0
var _down := 0.0                       # weight of the downward aim of a jump-in
var _grab_at: Array = [null, null]     # per hand: [part kind, last target in body space]
var _sep: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _back := 0.0                       # the whole body drawn back out of the other one, metres
var _sub := {}                         # bone name -> the bones of its subtree

func setup(v) -> void:
	_sub.clear()
	for name in ["root", "spine", "clavicleL", "clavicleR", "handL", "handR", "thighL", "thighR", "upperArmL", "upperArmR"]:
		var top: int = v._bone.get(name, v._bone.hips) if name != "root" else v._bone.hips
		var inside := { top: true }
		var list := PackedInt32Array([top])
		for b: int in v._base:
			if inside.has(v._parent[b]): inside[b] = true; list.append(b)
		_sub[name] = list
	reset()

func reset() -> void:
	weight = 0.0; amount = 0.0; _delta = Vector3.ZERO; _target = ""; _clip_key = ""; has_point = false; _go = 0; _last_t = 0.0; _pull = 0.0
	_guard = 0.0; _guard_delta = Vector3.ZERO; _blocked = false
	_grab = 0.0; _grab_at = [null, null]; _down = 0.0; _sep = [Vector3.ZERO, Vector3.ZERO]; _back = 0.0

static func _sim() -> Variant:
	var mod: Dictionary = Core.mod
	if not mod.has("game"): return null
	return mod.game.get("sim")

func apply(v, dt: float) -> void:
	has_point = false
	var o: Node3D = v.other
	if o == null or o._collide == null or o._clip == null or v.global_position.distance_squared_to(o.global_position) > 30.0:
		if weight > 0.0 or _guard > 0.0 or _grab > 0.0 or _back > 0.0: reset()
		return
	var sim: Variant = _sim()
	var f: Variant = sim.fighters[v.index] if sim != null else null
	var cine: bool = sim != null and sim.cine != null
	# the other body's space -> mine
	var to_me: Transform3D = v._body.global_transform.affine_inverse() * o._body.global_transform
	var k: float = o._scale / v._scale
	_apply_throw(v, o, f, to_me, k, dt)
	_give_way(v, o, to_me, k)
	_apply_guard(v, o, sim, to_me, dt)
	if not cine: _apply_blow(v, o, sim, f, to_me, k, dt)
	else: weight = 0.0
	var close: bool = v._clip_name == "dualLock" or _grab > 0.05 or weight > 0.05
	_apart(v, o, to_me, k, dt, close, v._clip_name == "dualLock")

# ---- what strikes and what is struck -----------------------------------------------------------------------------------

## The segments that may land a blow with this limb, in v's body space: [a, b, radius, side].
static func strikers(v, limb: String) -> Array:
	var c = v._collide
	var out := []
	var held: Array = c.weapons(v)
	if limb.begins_with("hand"):
		var side := 1 if limb.ends_with("R") else 0
		var s := "R" if side else "L"
		out.append(c.now(v, "hand" + s) + [side])
		out.append(c.now(v, "foreArm" + s, 0.75) + [side])
		var bone: int = v._bone.get("weapon" + s, -1)
		for w: Array in held:                 # whatever is in that hand strikes with it (an open fan reaches far past the fist)
			if w[4] == bone: out.append([w[0], w[1], w[2], "weapon", side])
	elif limb.begins_with("foot"):
		var side := 1 if limb.ends_with("R") else 0
		var s := "R" if side else "L"
		out.append(c.now(v, "foot" + s) + [side])
		out.append(c.now(v, "shin" + s, 0.7) + [side])
	elif limb.begins_with("weapon") and not flying(v).is_empty():
		out.append(flying(v))          # her sword flies by itself: it is what hits, and no arm can move it (side -1)
	elif limb.begins_with("weapon"):
		for w: Array in held:
			var side := 1 if w[4] == v._bone.get("weaponR", -1) else 0
			var from: Vector3 = w[0]
			if limb == "weaponTip": from = from.lerp(w[1], 0.55)
			out.append([from, w[1], w[2], "weapon", side])
			if limb == "weapon": out.append(c.now(v, "handR" if side else "handL") + [side])          # the fist round it
		if out.is_empty():
			for side in 2: out.append(c.now(v, "handR" if side else "handL") + [side])
	else:          # the whole body: whichever part gets there
		for side in 2:
			var s := "R" if side else "L"
			for part: String in ["hand", "foreArm", "shin", "foot"]: out.append(c.now(v, part + s) + [side])
		out.append(c.now(v, "head") + [2])
	return out

## LINGYU's sword while it is in the air, in her body space: [a, b, radius, name, -1], or [].
static func flying(v) -> Array:
	var e: Variant = v._props.get("jian")
	if e == null or not (e.node as Node3D).visible: return []
	var at: Transform3D = (e.node as Node3D).transform
	return [at.origin, at.origin + at.basis.z.normalized() * float(e.point), 0.03, "weapon", -1]

## A capsule of the other fighter in my space.
static func theirs(o, part: String, to_me: Transform3D, k: float) -> Array:
	var c: Array = o._collide.now(o, part)
	return [to_me * (c[0] as Vector3), to_me * (c[1] as Vector3), c[2] * k, part]

## Nearest pair: [gap between the surfaces, point on the striker's axis, point on the target's axis, striker, part].
static func nearest(segments: Array, others: Array, prefer := "", penalties: Dictionary = TARGETS) -> Array:
	var best := []
	var score := INF
	for o: Array in others:
		var handicap: float = penalties.get(o[3], 0.0) - (0.03 if o[3] == prefer else 0.0)
		for s: Array in segments:
			var pts := Geometry3D.get_closest_points_between_segments(s[0], s[1], o[0], o[1])
			var gap: float = pts[0].distance_to(pts[1]) - s[2] - o[2]
			if gap + handicap < score: score = gap + handicap; best = [gap, pts[0], pts[1], s, o[3]]
	return best

## Surface gap in metres of the world between the striking limb and the other body, as both are posed now (tests).
static func gap(v, o, limb: String) -> float:
	var to_me: Transform3D = v._body.global_transform.affine_inverse() * o._body.global_transform
	var k: float = o._scale / v._scale
	var others := []
	for part: String in TARGETS: others.append(theirs(o, part, to_me, k))
	others.append(theirs(o, "handL", to_me, k)); others.append(theirs(o, "handR", to_me, k))
	for w: Array in o._collide.weapons(o): others.append([to_me * (w[0] as Vector3), to_me * (w[1] as Vector3), w[2] * k, "weapon"])
	var got := nearest(strikers(v, limb), others, "", {})
	return got[0] * v._scale if not got.is_empty() else INF

## Game seconds since the move began, and where its strike and the end of its active frames are.
static func _timing(v) -> Vector3:
	return Vector3(v._t * v._speed, v._phase.x, v._phase.x + v._phase.y)

## Will the rules count this blow? Their own boxes, with the step-in they make during the wind-up.
static func _would_hit(sim, f, left: float) -> bool:
	var mv: Variant = f.move
	if mv == null or mv.box == null: return false
	var foe: Variant = sim.fighters[1 - f.i]
	if not sim.can_hit(foe, mv.get("linear", false)): return false
	var dx: float = (foe.x - f.x) * f.facing
	var box: Array = mv.box
	if dx > mv.ideal and dx < box[0] + foe.c.half + 0.55 and mv.id != "extend": dx = maxf(mv.ideal, dx - 10.0 * maxf(0.0, left))
	var b: Array = foe.hurtbox()
	return dx >= -0.4 and dx - foe.c.half <= box[0] and f.y + box[2] >= b[2] - 0.15 and f.y + box[1] <= b[3] + 0.15

# ---- the blow ----------------------------------------------------------------------------------------------------------

func _apply_blow(v, o, sim, f, to_me: Transform3D, k: float, dt: float) -> void:
	var clip = v._clip
	var goal := 0.0
	var back := 0.0
	var limb := ""
	var key := "%s %d" % [clip.name, v._bone.hips]
	if key != _clip_key or v._t < _last_t: _clip_key = key; _target = ""; _go = 0
	_last_t = v._t
	if clip.strike > 0.0 and clip.limb != null:
		var t := _timing(v)
		var mine: bool = f != null and f.state == "attack" and f.move != null and f.move.box != null and f.move.height != "throw" and f.move.clip == v._clip_name
		# the rules name what strikes (a club where the clip says hand); without a move of theirs the clip does
		limb = str(f.move.limb) if mine else str(clip.limb)
		var shaped := smoothstep(t.y - 0.09, t.y - 0.008, t.x) * (1.0 - smoothstep(t.z, t.z + EASE, t.x))
		var counted: bool = mine and (f.contact == "hit" or f.contact == "block")
		var lands: bool = f == null or counted or (mine and f.contact == "" and t.x < t.y + 0.001 and _would_hit(sim, f, t.y - t.x))
		# the freeze of a counted blow shows it arrived, whatever the view's clock reads while time stands still
		if counted and t.x < t.z: shaped = 1.0
		# in the air the whole picture may drift in; so may it onto a guard, or a short defender could never be met
		var most: float = MAX + (DRIFT if v.global_position.y > 0.05 or o._clip_name in BLOCKING else 0.0)
		# a jump-in points down at them: the limb swings down to their head or shoulders and the body leans with it
		var down := 0.0
		if lands and v.global_position.y > o.global_position.y + 0.3:
			down = smoothstep(t.y - 0.17, t.y - 0.01, t.x) * (1.0 - smoothstep(t.z, t.z + EASE, t.x))
			if counted and t.x < t.z: down = 1.0
		_down = clampf(down, _down - dt / EASE, _down + v._real / 0.04)
		if _down > 0.001: _aim_down(v, o, limb, to_me, k, _down)
		if shaped > 0.0 or (t.x > t.y - 0.25 and t.x < t.z):
			var segments := strikers(v, limb)
			var others := []
			var guarding: bool = o._clip_name in BLOCKING
			if guarding:       # a blocked blow lands on the guard: arms, fists or what they hold
				for part: String in GUARD: others.append(theirs(o, part, to_me, k))
				for w: Array in o._collide.weapons(o): others.append([to_me * (w[0] as Vector3), to_me * (w[1] as Vector3), w[2] * k, "weapon"])
			else:
				for part: String in TARGETS: others.append(theirs(o, part, to_me, k))
			# the two trunks never go into each other: the attacker's figure gives way, and the limb reaches from there
			if lands and shaped > 0.3:
				back = _trunk_clear(v, o, limb, to_me, k)
				if back > 0.0: segments = _moved(segments, Vector3(0, 0, -back))
			var got := nearest(segments, others, _target)
			if not got.is_empty():
				var seg: Array = got[3]
				has_point = true
				clip_radius = seg[2] * v._scale
				# the guard goes to where the clip's limb ends up, not to whatever happens to be nearest now
				clip_point = v._body.global_transform * ((seg[0] as Vector3).lerp(seg[1], 0.5) if seg[3] != "weapon" else (seg[1] as Vector3))
				clip_end = v._body.global_transform * (seg[0] as Vector3)
				if lands and shaped > 0.0 and seg[4] != -1:
					var want := Vector3.ZERO
					var space: float = got[0]
					var toward: Vector3 = (got[2] as Vector3) - (got[1] as Vector3)
					if space > -PRESS and toward.length_squared() > 1e-8:
						# (into a body by a finger, up to a guard: the guard is coming the other way)
						want = toward.normalized() * maxf(0.0, space + (-0.02 if guarding else PRESS))
					elif space < -DEEP and not limb.begins_with("weapon"):
						# too deep for the limb to fold out of: the whole picture is drawn back until the striking part
						# meets the surface (the planted foot stays). A weapon is turned at the wrist instead (_stop_weapon)
						back = minf(MAX + DRIFT, back + _clear_by(segments, others, MAX + DRIFT))
					# too far to reach without stretching: the clip stays as it is
					# on the way in the limb is still travelling: whether it can get there is judged once, at the strike,
					# against the body as it stood then (afterwards it may give way, and the blow follows it as far as it can)
					var struck: bool = t.x >= t.y - 0.008
					if _go == 0 and (struck and not guarding or counted and want.length() <= most + PRESS): _go = 1 if want.length() <= most + PRESS else -1
					# (drawing back out of a body is always possible, whatever was decided about reaching)
					if back > 0.0 or _go == 1 or (_go == 0 and want.length() <= (MAX + PRESS if counted else most * 1.6)):
						goal = shaped
						_target = got[4]
						want = want.limit_length(most)
						_delta = want if weight <= 0.001 else _delta.lerp(want, 1.0 - exp(-v._real * 40.0))
					elif _go == -1: weight = maxf(0.0, weight - v._real / 0.05)
	_pull = back if weight <= 0.001 else lerpf(_pull, back, 1.0 - exp(-v._real * 40.0))
	# in on wall time: hitstop holds the blow, not the aim, and a counted one is fully in within two frames
	weight = clampf(goal, weight - dt / EASE, weight + v._real / (0.03 if f != null and f.contact != "" else 0.05))
	if weight <= 0.001 or limb == "":
		if clip.strike <= 0.0: weight = 0.0
		amount = 0.0
		return
	if _pull * weight > 0.005: _draw_back(v, limb, _pull * weight)
	var move := _delta * weight
	if move.length() > MAX:
		# airborne: the whole picture drifts in first, so the limb never has to stretch for it
		var drift := move.normalized() * minf(DRIFT, move.length() - MAX)
		var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
		var standing: bool = v.global_position.y <= 0.05
		_shift(v, _sub.root, Vector3(drift.x, 0.0 if standing else drift.y, drift.z))
		if standing:          # a planted foot stays where it stands
			for i in 2:
				var s := "R" if i else "L"
				if v.planted[i] and limb != "foot" + s: _limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)
		move = (move - drift).limit_length(MAX)
	_correct(v, limb, move)
	if limb.begins_with("weapon"): _stop_weapon(v, o, to_me, k, weight)

static func _moved(segments: Array, by: Vector3) -> Array:
	var out := []
	for s: Array in segments: out.append([(s[0] as Vector3) + by, (s[1] as Vector3) + by] + s.slice(2))
	return out

## How far the attacker has to stand back for head, chest, belly, hips and the arm that is not striking to stay out of the
## other body (0 when they are).
func _trunk_clear(v, o, limb: String, to_me: Transform3D, k: float) -> float:
	var mine := []
	for part: String in ["head", "chest", "spine", "hips"]: mine.append(v._collide.now(v, part) + [-1])
	for side in ["L", "R"]:
		if limb == "hand" + side or limb.begins_with("weapon") or limb == "body": continue
		mine.append(v._collide.now(v, "upperArm" + side) + [-1])
	var others := []
	for part: String in SOLID: others.append(theirs(o, part, to_me, k))
	var got := nearest(mine, others, "", {})
	if got.is_empty() or got[0] > -DEEP * 0.5: return 0.0
	return _clear_by(mine, others, 0.3)

## A blade, a club or a keyboard stops where it lands: turned back at the wrist until it lies on the surface.
func _stop_weapon(v, o, to_me: Transform3D, k: float, w: float) -> void:
	var others := []
	for part: String in SOLID: others.append(theirs(o, part, to_me, k))
	var spent := 0.0
	for turn in 4:
		var held := []
		for seg: Array in v._collide.weapons(v): held.append([seg[0], seg[1], seg[2], "weapon", 1 if seg[4] == v._bone.get("weaponR", -1) else 0])
		var got := nearest(held, others, "", {})
		if got.is_empty() or got[0] > -DEEP * 0.4: return
		var side: String = "R" if got[3][4] == 1 else "L"
		var hand: int = v._bone["hand" + side]
		var out: Vector3 = (got[1] as Vector3) - (got[2] as Vector3)
		out = (out.normalized() if out.length_squared() > 1e-6 else Vector3.UP) + Vector3(0, 0, -0.6)
		var lever: Vector3 = (got[1] as Vector3) - (v._p[hand] as Vector3)
		var depth: float = -got[0] - DEEP * 0.4
		var axis := lever.cross(out)
		if axis.length() < 0.02 or spent >= 1.3:          # turning cannot do it: the hand comes back
			_limb(v, v._bone["upperArm" + side], v._bone["foreArm" + side], hand, v._p[hand] + out.normalized() * depth * w, true)
			continue
		var angle := minf(depth / maxf(lever.length(), 0.12), 0.5) * w
		spent += angle
		var q := Quaternion(axis.normalized(), angle)
		var pivot: Vector3 = v._p[hand]
		for i: int in _sub["hand" + side]:
			v._d[i] = q * v._d[i]
			v._p[i] = pivot + q * (v._p[i] - pivot)

## How far back (towards -z) the striking segments must go for none to be more than a little inside the other body.
static func _clear_by(segments: Array, others: Array, most: float) -> float:
	var low := 0.0
	var high := most
	var cleared := false
	for turn in 5:
		var mid := (low + high) * 0.5
		var moved := []
		var by := Vector3(0, 0, -mid)
		for s: Array in segments: moved.append([(s[0] as Vector3) + by, (s[1] as Vector3) + by, s[2], s[3], s[4]])
		var got := nearest(moved, others, "", {})
		if got.is_empty() or got[0] > -DEEP * 0.5: high = mid; cleared = true
		else: low = mid
	if cleared: return high
	# a long weapon right through them would need the figure gone: better left than a body that jumps for nothing
	var out := []
	for s: Array in segments: out.append([(s[0] as Vector3) + Vector3(0, 0, -most), (s[1] as Vector3) + Vector3(0, 0, -most), s[2], s[3], s[4]])
	var far := nearest(out, others, "", {})
	var now := nearest(segments, others, "", {})
	return most if not far.is_empty() and far[0] - now[0] > 0.1 else 0.0

## The whole figure drawn back, a planted foot that is not the striking one left where it stands.
func _draw_back(v, limb: String, by: float) -> void:
	var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
	var move := Vector3(0, 0, -by)
	_shift(v, _sub.root, move)
	for i in 2:
		var s := "R" if i else "L"
		if not v.planted[i] or limb == "foot" + s: continue
		_limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)

## From above: the whole body tips over the blow, then the leg, the arm or the weapon swings down onto the head or a
## shoulder of the other (nothing here is capped at MAX: without it a kick from height passes over them).
func _aim_down(v, o, limb: String, to_me: Transform3D, k: float, w: float) -> void:
	var side := 1
	var kind := "hand"
	if limb.begins_with("foot"): kind = "foot"; side = 1 if limb.ends_with("R") else 0
	elif limb.begins_with("hand"): side = 1 if limb.ends_with("R") else 0
	elif limb == "body": kind = "body"
	elif v._hands.get("weaponR", "") == "": side = 0
	var letter := "R" if side else "L"
	var root: int = v._bone[("thigh" if kind == "foot" else "upperArm") + letter]
	var segments := strikers(v, limb)
	var from: Vector3 = v._p[root] if kind != "body" else v._p[v._bone.spine]
	var tip := from
	var far := -1.0
	for seg: Array in segments:
		if kind != "body" and seg[4] != side or limb.begins_with("hand") and seg[3] == "weapon": continue
		for point: Vector3 in [seg[0], seg[1]]:
			var d: float = point.distance_to(from) if kind != "body" else -point.y
			if d > far: far = d; tip = point
	# the nearest of head and shoulders
	var target := Vector3.ZERO
	var best := INF
	for part: String in ["head", "upperArmL", "upperArmR", "chest"]:
		var c := theirs(o, part, to_me, k)
		var at: Vector3 = Geometry3D.get_closest_point_to_segment(from, c[0], c[1])
		at += (from - at).normalized() * (c[2] * 0.6)
		var d := from.distance_to(at) + (0.15 if part == "chest" else 0.0)
		if d < best: best = d; target = at
	if target.y > tip.y - 0.1: return          # level with it already: an ordinary blow
	var turn := _arc_vec(tip - from, target - from)
	# the body leans with it
	var lean := (turn * 0.5).limit_length(0.95) * w
	_rotate(v, _sub.root, v._p[v._bone.hips], lean)
	if kind == "body": return
	tip = v._p[v._bone.hips] + _quat_of(lean) * (tip - (v._p[v._bone.hips] as Vector3))
	from = v._p[root]
	var end: int = v._bone[("foot" if kind == "foot" else "hand") + letter]
	var lower: int = v._bone[("shin" if kind == "foot" else "foreArm") + letter]
	_rotate(v, _sub[("thigh" if kind == "foot" else "upperArm") + letter], from, _arc_vec(tip - from, target - from).limit_length(2.0) * w)
	var shoulder: Vector3 = v._p[root]
	var best_tip: Vector3 = v._p[end]
	var reach_far := -1.0
	for seg: Array in strikers(v, limb):
		if seg[4] != side or limb.begins_with("hand") and seg[3] == "weapon": continue
		for point: Vector3 in [seg[0], seg[1]]:
			var d: float = point.distance_to(shoulder)
			if d > reach_far: reach_far = d; best_tip = point
	if limb.begins_with("weapon") and best_tip.distance_to(v._p[end]) > 0.25:
		# a long thing is pointed at them from the wrist: any part of it may be what lands
		var hand_at: Vector3 = v._p[end]
		var point_at := _arc_vec(best_tip - hand_at, target - hand_at).limit_length(1.8) * w
		_rotate(v, _sub["hand" + letter], hand_at, point_at)
		best_tip = hand_at + _quat_of(point_at) * (best_tip - hand_at)
		if best_tip.distance_to(hand_at) > target.distance_to(hand_at): return
	_limb(v, v._bone[("thigh" if kind == "foot" else "upperArm") + letter], lower, end, (v._p[end] as Vector3).lerp(target - (best_tip - (v._p[end] as Vector3)), w), false)

static func _arc_vec(a: Vector3, b: Vector3) -> Vector3:
	var axis := a.cross(b)
	if axis.length_squared() < 1e-10: return Vector3.ZERO
	return axis.normalized() * a.angle_to(b)

static func _quat_of(r: Vector3) -> Quaternion:
	var a := r.length()
	return Quaternion(r / a, a) if a > 1e-5 else Quaternion.IDENTITY

static func _rotate(v, bones: PackedInt32Array, pivot: Vector3, r: Vector3) -> void:
	if r.length_squared() < 1e-8: return
	var q := _quat_of(r)
	for i in bones:
		v._d[i] = q * v._d[i]
		v._p[i] = pivot + q * ((v._p[i] as Vector3) - pivot)

## Spread the correction over hips, spine, shoulder and the striking limb.
func _correct(v, limb: String, move: Vector3) -> void:
	amount = move.length() * v._scale
	if move.length_squared() < 1e-7: return
	var segments := strikers(v, limb)
	var others := [[v._p[v._bone.hips] + Vector3(0, 0.3, 3.0), v._p[v._bone.hips] + Vector3(0, 0.3, 3.0), 0.0, ""]]
	var side := 1
	var kind := "hand"
	if limb.begins_with("foot"): kind = "foot"; side = 1 if limb.ends_with("R") else 0
	else:
		# the striking segment: the one nearest where the blow goes
		var at := Vector3.ZERO
		var best := INF
		for s: Array in segments:
			var d: float = (s[1] as Vector3).distance_to((s[1] as Vector3) + move) - (s[1] as Vector3).z
			if d < best: best = d; side = s[4]; kind = "head" if s[4] == 2 else ("foot" if str(s[3]).begins_with("shin") or str(s[3]).begins_with("foot") else "hand")
		others.clear()
	var letter := "R" if side == 1 else "L"
	var hips: int = v._bone.hips
	var grip_off: Variant = null          # the second hand on the shaft keeps its place
	if v._grip_w > 0.3 and kind == "hand": grip_off = v._p[v._bone.handL] - v._p[v._bone.handR]

	# the point that has to arrive: a place on the striking limb, carried along with the bone it is part of
	var end: int = v._bone.get(("foot" if kind == "foot" else "hand") + letter, v._bone.handR) if kind != "head" else v._bone.head
	var point: Vector3 = v._p[end]
	var sharp := -INF
	for s: Array in segments:
		if s[4] != side: continue
		var tip: Vector3 = s[1]
		if tip.z > sharp: sharp = tip.z; point = tip
	var local: Vector3 = (v._d[end] as Quaternion).inverse() * (point - v._p[end])
	var goal: Vector3 = point + move

	# 1. hips: the weight goes into the blow; planted feet stay where they are
	var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
	var lean := move * 0.32
	lean.y = clampf(move.y * 0.2, -0.06, 0.06)
	lean = lean.limit_length(0.08)
	_shift(v, _sub.root, lean)
	for i in 2:
		if kind == "foot" and i == side: continue
		var s := "R" if i else "L"
		_limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)

	if kind != "foot":
		# 2. spine
		var pivot: Vector3 = v._p[v._bone.spine]
		point = v._p[end] + (v._d[end] as Quaternion) * local
		_aim(v, _sub.spine, pivot, point, point + (goal - point) * 0.45, 0.24)
	if kind == "hand":
		# 3. shoulder
		var clav: int = v._bone.get("clavicle" + letter, -1)
		if clav >= 0:
			point = v._p[end] + (v._d[end] as Quaternion) * local
			_aim(v, _sub["clavicle" + letter], v._p[clav], point, point + (goal - point) * 0.35, 0.2)
		# 4. a long weapon is turned at the wrist first
		point = v._p[end] + (v._d[end] as Quaternion) * local
		if point.distance_to(v._p[end]) > 0.25:
			_aim(v, _sub["hand" + letter], v._p[end], point, point + (goal - point) * 0.55, 0.3)
	if kind != "head":
		point = v._p[end] + (v._d[end] as Quaternion) * local
		var upper: int = v._bone[("thigh" if kind == "foot" else "upperArm") + letter]
		var lower: int = v._bone[("shin" if kind == "foot" else "foreArm") + letter]
		_limb(v, upper, lower, end, v._p[end] + (goal - point), false)
	if grip_off != null:
		_limb(v, v._bone.upperArmL, v._bone.foreArmL, v._bone.handL, v._p[v._bone.handR] + (grip_off as Vector3), false)

## Two-bone IK that keeps at least BEND at the middle joint.
static func _limb(v, upper: int, lower: int, end: int, want: Vector3, keep: bool) -> void:
	var s: Vector3 = v._p[upper]
	var l1: float = s.distance_to(v._p[lower]); var l2: float = v._p[lower].distance_to(v._p[end])
	var longest := maxf(sqrt(l1 * l1 + l2 * l2 + 2.0 * l1 * l2 * cos(BEND)), s.distance_to(v._p[end]))
	var to := want - s
	if to.length() > longest: want = s + to.normalized() * longest
	if want.distance_squared_to(v._p[end]) < 1e-8: return
	Collide._ik(v, upper, lower, end, want, keep)

static func _shift(v, bones: PackedInt32Array, by: Vector3) -> void:
	for b in bones: v._p[b] += by

## Turns a subtree about a joint so that `from` moves towards `to`, at most `limit` radians.
static func _aim(v, bones: PackedInt32Array, pivot: Vector3, from: Vector3, to: Vector3, limit: float) -> void:
	var a := from - pivot; var b := to - pivot
	if a.length_squared() < 1e-6 or b.length_squared() < 1e-6: return
	var axis := a.cross(b)
	if axis.length_squared() < 1e-10: return
	var q := Quaternion(axis.normalized(), minf(a.angle_to(b), limit))
	for i in bones:
		v._d[i] = q * v._d[i]
		v._p[i] = pivot + q * (v._p[i] - pivot)

static func _power(foe) -> float:
	return float(foe.move.get("power", 0.4)) if foe != null and foe.move != null else 0.4

# ---- the guard ---------------------------------------------------------------------------------------------------------

func _apply_guard(v, o, sim, to_me: Transform3D, dt: float) -> void:
	var goal := 0.0
	var theirs_reach: Variant = o._reach
	var foe: Variant = sim.fighters[1 - v.index] if sim != null else null
	if v._clip_name in BLOCKING and theirs_reach != null and theirs_reach.has_point and o._clip.strike > 0.0:
		var t := _timing(o)
		goal = smoothstep(t.y - 0.17, t.y - 0.04, t.x) * (1.0 - smoothstep(t.z, t.z + EASE, t.x))
		# a blow that is not going to be counted needs no guard moving to meet it
		if foe != null and foe.contact != "block" and not (foe.contact == "" and _would_hit(sim, foe, t.y - t.x)): goal = 0.0
	var blocked: bool = foe != null and foe.contact == "block" and v._clip_name in BLOCKING
	if blocked and not _blocked:
		# the blow is seen to arrive on the guard before time stands still, as a hit is
		o.landed()
		# and the body takes the weight of it: springs in the ragdoll layer
		if v._ragdoll != null and Core.toggles.get("anim_ragdoll", true): v._ragdoll.brace(v, _power(foe))
	_blocked = blocked
	var side := "R" if _guard_side == 1 else "L"
	if goal > 0.0:
		var inv: Transform3D = v._body.global_transform.affine_inverse()
		var aim: Vector3 = inv * (theirs_reach.clip_point as Vector3)
		var aim_end: Vector3 = inv * (theirs_reach.clip_end as Vector3)
		var mine := []
		for i in 2:
			var s := "R" if i else "L"
			mine.append(v._collide.now(v, "foreArm" + s, 0.25) + [i, "foreArm"])
			mine.append(v._collide.now(v, "hand" + s) + [i, "hand"])
		for w: Array in v._collide.weapons(v): mine.append([w[0], w[1], w[2], "weapon", 1 if w[4] == v._bone.get("weaponR", -1) else 0, "hand"])
		# the arm that started to meet it goes on meeting it (the other coming nearer later must not freeze it half way)
		if _guard > 0.001: mine = mine.filter(func(seg: Array) -> bool: return seg[4] == _guard_side)
		var got := nearest(mine, [[aim, aim_end, theirs_reach.clip_radius / v._scale, ""]], "", {})
		if _guard <= 0.001: _guard_side = got[3][4]; _guard_bone = got[3][5]
		side = "R" if _guard_side == 1 else "L"
		_guard_bone = got[3][5]
		var way: Vector3 = (got[2] as Vector3) - (got[1] as Vector3)
		# to meet it, not to go into it: the blow comes the last bit
		var want := way.normalized() * clampf(got[0] - 0.02, -0.2, 0.52)
		var bone: int = v._bone[_guard_bone + side]
		var local: Vector3 = (v._d[bone] as Quaternion).inverse() * ((got[1] as Vector3) - (v._p[bone] as Vector3))
		_guard_delta = want if _guard <= 0.001 else _guard_delta.lerp(want, 1.0 - exp(-v._real * 30.0))
		_guard_at = local
	_guard = clampf(goal, _guard - dt / EASE, _guard + v._real / 0.05)
	if _guard <= 0.001: return
	side = "R" if _guard_side == 1 else "L"
	_meet(v, side, v._bone[_guard_bone + side], _guard_at, _guard_delta * _guard)

## The guard goes out to the blow: a little with the hips (feet stay), the back and the shoulder, the arm doing the rest.
func _meet(v, side: String, bone: int, local: Vector3, move: Vector3) -> void:
	var hand: int = v._bone["hand" + side]
	var goal: Vector3 = (v._p[bone] as Vector3) + (v._d[bone] as Quaternion) * local + move
	var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
	var lean := Vector3(move.x, move.y * 0.3, move.z) * 0.3
	_shift(v, _sub.root, lean.limit_length(0.11))
	for i in 2:
		var s := "R" if i else "L"
		if v.planted[i]: _limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)
	var point: Vector3 = (v._p[bone] as Vector3) + (v._d[bone] as Quaternion) * local
	_aim(v, _sub.spine, v._p[v._bone.spine], point, point + (goal - point) * 0.4, 0.3)
	var clav: int = v._bone.get("clavicle" + side, -1)
	if clav >= 0:
		point = (v._p[bone] as Vector3) + (v._d[bone] as Quaternion) * local
		_aim(v, _sub["clavicle" + side], v._p[clav], point, point + (goal - point) * 0.45, 0.35)
	for turn in 3:
		point = (v._p[bone] as Vector3) + (v._d[bone] as Quaternion) * local
		if point.distance_to(goal) < 0.015: break
		_limb(v, v._bone["upperArm" + side], v._bone["foreArm" + side], hand, (v._p[hand] as Vector3) + (goal - point), false)

# ---- the throw ---------------------------------------------------------------------------------------------------------

func _apply_throw(v, o, f, to_me: Transform3D, k: float, dt: float) -> void:
	var holding: bool = f != null and f.thrown != null and f.state == "attack"
	_grab = clampf(1.0 if holding else 0.0, _grab - dt / EASE, _grab + dt / 0.1)
	if _grab <= 0.001: _grab_at = [null, null]; return
	var neck: Vector3 = to_me * (o._p[o._bone.neck] as Vector3)
	var chest := theirs(o, "chest", to_me, k)
	var waist := theirs(o, "hips", to_me, k)
	var w := smoothstep(0.0, 1.0, _grab)
	# the thrower leans in as far as the hands need
	var reach_to: Vector3 = neck + (v._p[v._bone.hips] - neck).normalized() * 0.1
	var arm: float = v._offset[v._bone.foreArmR].length() + v._offset[v._bone.handR].length()
	var short: float = v._p[v._bone.upperArmR].distance_to(reach_to) - arm * 0.85
	if short > 0.0:
		# the hips go in first (the feet stay), the back does the rest; a small body is bent down to
		var step: Vector3 = reach_to - v._p[v._bone.hips]
		step.y = minf(0.0, step.y * 0.3)
		var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
		_shift(v, _sub.root, step.normalized() * minf(short * 0.6, 0.22) * w)
		for i in 2:
			var s := "R" if i else "L"
			_limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)
		short = v._p[v._bone.upperArmR].distance_to(reach_to) - arm * 0.85
		if short > 0.0:
			var head: Vector3 = v._p[v._bone.neck]
			_aim(v, _sub.spine, v._p[v._bone.spine], head, head + (reach_to - v._p[v._bone.upperArmR]).normalized() * short * w, 0.65)
	var armed: Array[bool] = [v._hands.get("weaponL", "") != "", v._hands.get("weaponR", "") != ""]
	var body := []          # the other body with a skin's thickness over the capsules
	for part: String in SOLID:
		var c := theirs(o, part, to_me, k)
		c[2] += 0.015
		body.append(c)
	for i in [1, 0]:
		var s := "R" if i else "L"
		var ua: int = v._bone["upperArm" + s]; var fa: int = v._bone["foreArm" + s]; var hand: int = v._bone["hand" + s]
		if not (armed[i] and not armed[1 - i]):          # the free hand does the holding
			var shoulder: Vector3 = v._p[ua]
			var at: Vector3
			if i == 1 or armed[1 - i]:          # the collar: the front of the body under the throat
				var c: Vector3 = neck.lerp(((chest[0] as Vector3) + (chest[1] as Vector3)) * 0.5, 0.45)
				at = c + (shoulder - c).normalized() * (chest[2] * 1.05)
			else:          # the other hand takes their near wrist, or the waist when the arm is out of reach
				var wrist: Vector3 = to_me * (o._p[o._bone.handR] as Vector3)
				var other_wrist: Vector3 = to_me * (o._p[o._bone.handL] as Vector3)
				if other_wrist.distance_squared_to(shoulder) < wrist.distance_squared_to(shoulder): wrist = other_wrist
				var c: Vector3 = ((waist[0] as Vector3) + (waist[1] as Vector3)) * 0.5
				var belt: Vector3 = c + (shoulder - c).normalized() * (waist[2] * 1.05)
				var kind: int = 0 if wrist.distance_to(shoulder) < arm * 1.05 else 1
				if _grab_at[i] != null: kind = _grab_at[i][0]
				else: _grab_at[i] = [kind, wrist]
				at = wrist if kind == 0 else belt
			# the fist closes there, the wrist stops just short of it
			var want: Vector3 = at - (v._d[hand] as Quaternion) * Vector3(0.075 if i == 0 else -0.075, -0.015, 0)
			_limb(v, ua, fa, hand, (v._p[hand] as Vector3).lerp(want, w), false)
		# the palm lies on whatever it meets first (their arm, their chest), and a hand that holds a weapon stays out too
		for turn in 6:
			var deep: Array = Collide._worst([v._collide.now(v, "hand" + s)], body)
			if deep[0] <= 0.0: break
			# out the way it came as much as straight out: from deep inside, straight out may be through the back
			var way: Vector3 = ((deep[1] as Vector3) + ((v._p[ua] as Vector3) - (v._p[hand] as Vector3)).normalized()).normalized()
			_limb(v, ua, fa, hand, (v._p[hand] as Vector3) + way * (deep[0] + 0.01), false)

## Held by them: my arm makes room for their palm. Their hands were placed on my pose of a frame ago; I am posed after
## them, so I know where their hands are now.
func _give_way(v, o, to_me: Transform3D, k: float) -> void:
	if o._reach == null or o._reach._grab <= 0.05: return
	var hands := [theirs(o, "handL", to_me, k), theirs(o, "handR", to_me, k)]
	for side in ["L", "R"]:
		var shoulder: int = v._bone["upperArm" + side]
		for turn in 3:
			var hit: Array = Collide._worst([v._collide.now(v, "upperArm" + side, 0.35), v._collide.now(v, "foreArm" + side)], hands)
			if hit[0] <= 0.01: break
			var part: Array = v._collide.now(v, hit[4])
			var at: Vector3 = (part[0] as Vector3).lerp(part[1], hit[2])
			_rotate(v, _sub["upperArm" + side], v._p[shoulder], _arc_vec(at - (v._p[shoulder] as Vector3), at + (hit[1] as Vector3) * hit[0] - (v._p[shoulder] as Vector3)).limit_length(0.5))

# ---- never through each other ------------------------------------------------------------------------------------------

## Arms give way out of the other body; when trunks meet, the whole fighter is drawn back a little (each does half).
func _apart(v, o, to_me: Transform3D, k: float, dt: float, close: bool, trunks: bool) -> void:
	if not close and _sep[0] == Vector3.ZERO and _sep[1] == Vector3.ZERO and _back == 0.0: return
	var fade := exp(-dt * 9.0)
	_back *= fade
	for i in 2:
		_sep[i] *= fade
		if _sep[i].length_squared() < 1e-6: _sep[i] = Vector3.ZERO
	if _back < 0.002: _back = 0.0
	var others := []
	if close:
		for part: String in SOLID: others.append(theirs(o, part, to_me, k))
	if close and trunks:
		var trunk := []
		for part: String in ["head", "chest", "spine", "hips", "thighL", "thighR"]: trunk.append(v._collide.now(v, part))
		var hit: Array = Collide._worst(trunk, others)
		if hit[0] > 0.01: _back = minf(0.3, _back + hit[0] * 0.5)
	if _back > 0.0:
		var feet: Array[Vector3] = [v._p[v._bone.footL], v._p[v._bone.footR]]
		_shift(v, _sub.root, Vector3(0, 0, -_back))
		for i in 2:
			var s := "R" if i else "L"
			if v.planted[i]: _limb(v, v._bone["thigh" + s], v._bone["shin" + s], v._bone["foot" + s], feet[i], true)
	for i in 2:
		var s := "R" if i else "L"
		var ua: int = v._bone["upperArm" + s]; var fa: int = v._bone["foreArm" + s]; var hand: int = v._bone["hand" + s]
		if _sep[i] != Vector3.ZERO: _limb(v, ua, fa, hand, v._p[hand] + _sep[i], false)
		if not close or _grab > 0.05: continue          # holding hands are meant to touch
		if weight > 0.05 and str(v._clip.limb) in ["hand" + s, "weapon", "weaponTip", "body"]: continue
		var hit: Array = Collide._worst([v._collide.now(v, "foreArm" + s, 0.3), v._collide.now(v, "hand" + s)], others)
		if hit[0] > 0.015:
			var push: Vector3 = (hit[1] as Vector3) * (hit[0] - 0.01) * 0.8
			_sep[i] = (_sep[i] + push).limit_length(0.25)
			_limb(v, ua, fa, hand, v._p[hand] + push, false)
