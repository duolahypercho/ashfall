extends RefCounted
## Motion matching for the in-between: which clip, and where in it, answers what the rules ask for, and a change that keeps
## the speed every joint already has (inertialization). DESIGN_ANIMATION.md section 2.
##
## The rules only ever ask for idle / walkF / walkB / run / crouch. Each request has its own set of allowed clips (a start
## can never answer "stand still"), and the frame inside them is found by comparing feet, hips and where the root is going
## with the pose on screen. Attacks may enter their wind-up late, never past it: the strike stays on the rules' frame.

const RATE := 30.0                      # database frames a second
const LOCO := ["idle", "walkF", "walkB", "run", "crouch"]
## request -> what may answer it, by what was asked before
const NEXT := {
	idle = { idle = ["idle"], walkF = ["stopF", "idle"], walkB = ["stopB", "idle"], run = ["runStop"], crouch = ["crouchOut"], other = ["idle"] },
	walkF = { idle = ["startF"], walkF = ["walkF"], walkB = ["startF", "walkF"], run = ["walkF"], crouch = ["crouchOut", "startF"], other = ["walkF", "startF"] },
	walkB = { idle = ["startB"], walkF = ["startB", "walkB"], walkB = ["walkB"], run = ["startB"], crouch = ["crouchOut", "startB"], other = ["walkB", "startB"] },
	run = { idle = ["startF", "run"], walkF = ["walkToRun"], walkB = ["run"], run = ["run"], crouch = ["startF", "run"], other = ["run"] },
	crouch = { idle = ["crouchIn"], walkF = ["crouchIn"], walkB = ["crouchIn"], run = ["crouchIn"], crouch = ["crouch"], other = ["crouchIn", "crouch"] }
}
## clips that run into another when they end
const THEN := { startF = "walkF", startB = "walkB", stopF = "idle", stopB = "idle", runStop = "idle", crouchIn = "crouch", crouchOut = "idle", walkToRun = "run", turn = "idle", shuffle = "idle" }
## feature weights: feet where (2x3), feet speed (2x3), hip height, hip speed, root speed now and at +0.1 +0.2 +0.35
const WEIGHTS := [1.4, 0.8, 1.4, 1.4, 0.8, 1.4, 0.5, 0.3, 0.5, 0.5, 0.3, 0.5, 1.0, 0.4, 1.2, 1.0, 1.0, 1.2]
const DIM := 18

var want := ""                          # the last locomotion request
var _db := {}                           # clip name -> PackedFloat32Array, DIM a frame
var _clips := {}                        # clip name -> Library.Clip
var _mean := PackedFloat32Array()
var _inv := PackedFloat32Array()        # weight / spread
var _q: Array[Quaternion] = []
var _bones := PackedInt32Array()        # model bones: hips, thighL, shinL, footL, thighR, shinR, footR
var _speed := 0.0                       # the root speed, smoothed: what the body has got up to
var _speed_v := 0.0

# inertialization
var _off := PackedVector3Array()        # per bone: rotation offset as a vector
var _vel := PackedVector3Array()
var _rate := PackedFloat32Array()       # per bone: how fast it settles (1/s)
var _hip_off := Vector3.ZERO
var _hip_vel := Vector3.ZERO
var _age := 0.0
var _window := 0.0                      # 0 = nothing to settle
var _part := PackedFloat32Array()       # per bone: share of the window (legs first, arms and head last)

func setup(v) -> void:
	_q.resize(v._n)
	_off.resize(v._n); _vel.resize(v._n); _rate.resize(v._n); _part.resize(v._n)
	for b in v._n:
		var n: String = v._skel.get_bone_name(b)
		var k := 1.0
		if n.begins_with("thigh") or n.begins_with("shin") or n.begins_with("foot") or n.begins_with("toe") or n == "hips": k = 0.75
		elif n == "spine" or n == "chest": k = 0.95
		elif n == "neck" or n == "head": k = 1.25
		else: k = 1.15          # arms, hands, fingers
		_part[b] = k
	_bones = PackedInt32Array([v._bone.hips, v._bone.thighL, v._bone.shinL, v._bone.footL, v._bone.thighR, v._bone.shinR, v._bone.footR])
	_build(v)
	reset()

func reset() -> void:
	want = ""; _window = 0.0; _speed = 0.0; _speed_v = 0.0

# ---- the database -----------------------------------------------------------------------------------------------------

## Feet relative to the hips and the hip height for a pose of local rotations (library skeleton proportions of this body).
func _pose_feet(v, a: Array[Quaternion], hips: Vector3) -> Array:
	var out := []
	var hd: Quaternion = a[_bones[0]]
	for side in 2:
		var th := _bones[1 + side * 3]; var sh := _bones[2 + side * 3]; var ft := _bones[3 + side * 3]
		var d := hd * a[th]
		var p: Vector3 = hd * v._offset[th] + d * v._offset[sh]
		d = d * a[sh]
		p += d * v._offset[ft]
		out.append(p)
	out.append(hips.y)
	return out

func _build(v) -> void:
	_db.clear(); _clips.clear()
	var names := ["idle", "walkF", "walkB", "run", "crouch", "startF", "startB", "stopF", "stopB", "turn", "walkToRun", "runStop", "crouchIn", "crouchOut", "shuffle"]
	var all := PackedFloat32Array()
	for name: String in names:
		var c = v._lib.find(v.id, name)
		if c == null: continue
		_clips[name] = c
		var n := maxi(2, int(c.dur * RATE) + 1)
		var poses := []
		for i in n:
			var t := minf(c.dur - 0.001, i / RATE)
			var h: Vector3 = v._sample_clip(c, t, _q)
			poses.append(_pose_feet(v, _q, h))
		var rows := PackedFloat32Array(); rows.resize(n * DIM)
		for i in n:
			var now: Array = poses[i]
			var nxt: Array = poses[(i + 1) % n] if c.loop else poses[mini(n - 1, i + 1)]
			var fl: Vector3 = now[0]; var fr: Vector3 = now[1]
			var vl: Vector3 = ((nxt[0] as Vector3) - fl) * RATE; var vr: Vector3 = ((nxt[1] as Vector3) - fr) * RATE
			var o := i * DIM
			var row := [fl.x, fl.y, fl.z, fr.x, fr.y, fr.z, vl.x, vl.y, vl.z, vr.x, vr.y, vr.z, now[2], (float(nxt[2]) - float(now[2])) * RATE,
				_root(c, name, i / RATE), _root(c, name, i / RATE + 0.1), _root(c, name, i / RATE + 0.2), _root(c, name, i / RATE + 0.35)]
			for k in DIM: rows[o + k] = row[k]
		_db[name] = rows
		all.append_array(rows)
	# each feature divided by how much it varies over the whole database
	var count := all.size() / DIM
	_mean.resize(DIM); _inv.resize(DIM)
	for k in DIM:
		var m := 0.0
		for i in count: m += all[i * DIM + k]
		m /= maxi(1, count)
		var s := 0.0
		for i in count: s += pow(all[i * DIM + k] - m, 2.0)
		_mean[k] = m
		_inv[k] = WEIGHTS[k] / maxf(0.05, sqrt(s / maxi(1, count)))

## Ground speed (m/s of the 1.80 m build, + forward) the clip is at t: its own list, or its gait speed.
static func _root(c, name: String, t: float) -> float:
	if not c.root.is_empty():
		var i := int(t * 60.0)
		return c.root[mini(i, c.root.size() - 1)]
	if c.cycle > 0.0: return -c.speed if name == "walkB" else c.speed
	return 0.0

# ---- choosing ---------------------------------------------------------------------------------------------------------

## The best place to carry on from. v._a / v._hips hold the pose on screen; vx is forward speed (1.80 m build).
## Returns [name, clip, seconds into it].
func search(v, names: Array, vx: float) -> Array:
	# the pose as the clips had it last frame, without breath, feet on the ground and the rest: those come on top again
	var have: bool = v._shown.size() == v._n
	var feet := _pose_feet(v, v._shown, v._shown_hips) if have else _pose_feet(v, v._a, v._hips)
	var fl: Vector3 = feet[0]; var fr: Vector3 = feet[1]
	var vl := Vector3.ZERO; var vr := Vector3.ZERO; var hv := 0.0
	if v._shown_dt > 0.0 and have and v._shown2.size() == v._n:
		var was := _pose_feet(v, v._shown2, v._shown2_hips)
		vl = (fl - (was[0] as Vector3)) / v._shown_dt; vr = (fr - (was[1] as Vector3)) / v._shown_dt
		hv = (float(feet[2]) - float(was[2])) / v._shown_dt
		vl = vl.limit_length(6.0); vr = vr.limit_length(6.0)
	# where the root is going: from what it does now towards what the rules say, as a critically damped spring would
	var y := 14.0
	var ahead := PackedFloat32Array([_speed, 0.0, 0.0, 0.0])
	var j0 := _speed - vx; var j1 := _speed_v + j0 * y
	var at := [0.1, 0.2, 0.35]
	for i in 3: ahead[i + 1] = vx + exp(-y * at[i]) * (j0 + j1 * at[i])
	var query := PackedFloat32Array([fl.x, fl.y, fl.z, fr.x, fr.y, fr.z, vl.x, vl.y, vl.z, vr.x, vr.y, vr.z, feet[2], hv, ahead[0], ahead[1], ahead[2], ahead[3]])
	var best := 1e20; var found := ""; var frame := 0
	for name: String in names:
		if not _db.has(name): continue
		var rows: PackedFloat32Array = _db[name]
		var n := rows.size() / DIM
		var c = _clips[name]
		var last := n if c.loop else maxi(1, int(n * 0.6))       # never enter a transition near its end
		var bonus := 0.9 if c == v._clip else 1.0
		for i in last:
			var o := i * DIM
			var cost := 0.0
			for k in DIM:
				var e := (rows[o + k] - query[k]) * _inv[k]
				cost += e * e
			cost *= bonus
			if cost < best: best = cost; found = name; frame = i
	if found == "": return []
	return [found, _clips[found], frame / RATE]

## A request from the rules. null: keep playing. Else [clip, seconds, fade].
func request(v, asked: String, vx: float, flipped: bool) -> Variant:
	var before := want if want != "" else ("idle" if asked != "idle" else "other")
	var turned := flipped and _clips.has("turn") and (asked == "idle" or asked == "walkF" or asked == "walkB")
	if asked == want and not turned: return null
	want = asked
	if turned: return [_clips.turn, 0.0, 0.0]
	var table: Dictionary = NEXT[asked]
	var names: Array = table.get(before, table.other)
	# a tiny change of place while standing is a shuffle, not a start
	if asked == "idle" and before == "other" and absf(vx) > 0.3: names = ["shuffle", "idle"]
	# still carrying speed: it has to be stopped, standing still has nothing to stop
	if asked == "idle" and names.size() > 1:
		var moving := absf(_speed) > 0.8
		names = names.filter(func(n): return (n != "idle") if moving else (n == "idle" or n == "crouchOut"))
		if names.is_empty(): names = ["idle"]
	var found := search(v, names, vx)
	if found.is_empty(): return null
	var fade := 0.3 if asked == "idle" else (0.22 if asked == "crouch" else 0.2)          # in-betweens can afford to settle softly
	return [found[1], found[2], fade]

## The end of a transition clip: what it runs into, at the frame that fits best.
func follow(v, vx: float) -> Variant:
	var name: String = v._clip.name.get_slice("/", 1)
	if not THEN.has(name): return null
	var to: String = THEN[name]
	if want != "" and want != to and to in LOCO: to = want
	var found := search(v, [to], vx)
	if found.is_empty(): return null
	return [found[1], found[2], 0.28]

## Entering an attack from wherever the body is: the start inside its wind-up (never past 45 % of it) nearest the pose.
func entry(v, c) -> float:
	if c.strike <= 0.05 or v._shown.size() != v._n: return 0.0
	var best := 1e20; var at := 0.0
	var key := [v._bone.upperArmL, v._bone.foreArmL, v._bone.upperArmR, v._bone.foreArmR, v._bone.chest, v._bone.hips]
	var t := 0.0
	while t <= c.strike * 0.45:
		v._sample_clip(c, t, _q)
		var cost: float = t / c.strike * 0.4          # an early start is worth a little: the whole wind-up reads better
		for b: int in key: cost += absf(_q[b].angle_to(v._shown[b]))
		if cost < best: best = cost; at = t
		t += 1.0 / RATE
	return at

# ---- inertialization --------------------------------------------------------------------------------------------------

static func _vector(q: Quaternion) -> Vector3:
	if q.w < 0.0: q = -q
	var s := sqrt(maxf(0.0, 1.0 - q.w * q.w))
	if s < 1e-5: return Vector3(q.x, q.y, q.z) * 2.0
	return Vector3(q.x, q.y, q.z) * (2.0 * acos(clampf(q.w, -1.0, 1.0)) / s)

static func _quat(r: Vector3) -> Quaternion:
	var a := r.length()
	if a < 1e-5: return Quaternion.IDENTITY
	return Quaternion(r / a, a)

## The pose on screen becomes the start of a new one. now / next: the new clip's first pose and the one dt later.
## The offset and its speed (old minus new) then die away over `window` seconds, per body part.
func begin(v, now: Array[Quaternion], next: Array[Quaternion], now_hips: Vector3, next_hips: Vector3, dt: float, window: float, strict: bool) -> void:
	# too short a window turns a pop into a whip: a change needs a few frames whatever the caller asked
	if not strict: window = maxf(window, 0.19 if v._clip_name == "land" else 0.14)          # arms fly furthest coming out of a fall
	_age = 0.0; _window = window
	var have: bool = v._shown.size() == v._n
	var from: Array[Quaternion] = v._shown if have else v._a
	var from_hips: Vector3 = v._shown_hips if have else v._hips
	var moving: bool = have and v._shown_dt > 0.0 and v._shown2.size() == v._n and dt > 0.0
	for b in v._n:
		var shown: Quaternion = from[b]
		var off := _vector(shown * now[b].inverse())
		var vel := Vector3.ZERO
		if moving:
			var old: Vector3 = _vector(shown * (v._shown2[b] as Quaternion).inverse()) / v._shown_dt
			var new := _vector(next[b] * now[b].inverse()) / dt
			vel = (old - new).limit_length(6.0 if _part[b] > 1.0 else 3.5)          # the trunk carries everything above it: less
		_off[b] = off; _vel[b] = vel
		# strict (an attack): nothing may linger past the window, arms included
		_rate[b] = 5.0 / maxf(0.02, window * (minf(1.0, _part[b]) if strict else _part[b]))
	_hip_off = from_hips - now_hips
	_hip_vel = Vector3.ZERO
	if moving: _hip_vel = ((from_hips - v._shown2_hips) / v._shown_dt - (next_hips - now_hips) / dt).limit_length(2.5)

func settling() -> bool: return _window > 0.0

## Adds what is left of the offsets to the sampled pose in v._a / v._hips.
func apply(v, dt: float) -> void:
	if _window <= 0.0: return
	_age += dt
	var end := _window * 1.3
	if _age >= end: _window = 0.0; return
	# the tail is closed smoothly, so that the clip is exactly itself at the end of the window
	var k := clampf((_age - _window * 0.7) / (end - _window * 0.7), 0.0, 1.0)
	var close := 1.0 - k * k * (3.0 - 2.0 * k)
	for b: int in v._base:
		var x: Vector3 = _off[b]; var s: Vector3 = _vel[b]
		if x == Vector3.ZERO and s == Vector3.ZERO: continue
		var y := _rate[b]
		var j := s + x * y
		var e := exp(-y * _age)
		v._a[b] = _quat((x + j * _age) * e * close) * v._a[b]
	var y := 5.0 / maxf(0.02, _window * 0.75)
	var j := _hip_vel + _hip_off * y
	v._hips += (_hip_off + j * _age) * exp(-y * _age) * close
