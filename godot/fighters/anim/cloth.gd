extends RefCounted
## Cloth, hair and everything else that swings: every bone the library does not know belongs to a chain of points.
## World-space Verlet at a fixed 120 Hz; neighbouring chains of one sheet are tied together; bone rotations come from the points.
##
## A chain is parent -> child bones hanging from a base bone. Its last bone may carry a glTF extra "tip" [x, y, z]
## (bone space, metres): without it the last segment is extended.

const Wind := preload("res://world/wind.gd")

const STEP := 1.0 / 120.0
const MAX_STEPS := 4

## per name prefix. pull: share of the way back to the rest shape per step. damp: velocity kept per step. drag: how fast it
## takes the air's speed, per second (high = light cloth that streams). gravity and wind: factors. hit: which capsules.
const KINDS := {
	scarf = { carry = 0.62, bend = 0.20, pull = 0.0060, damp = 0.965, drag = 2.4, gravity = 0.75, wind = 1.15, width = 0.022, cone = [75.0, 40.0], hit = ["torso", "chest", "neck", "shoulders", "head", "upperArmL", "upperArmR"] },
	cloth = { carry = 0.80, bend = 0.08, pull = 0.0300, damp = 0.925, drag = 1.4, gravity = 0.90, wind = 0.45, width = 0.022, cone = [], hit = ["thighL", "thighR", "shinL", "shinR"] },
	pants = { carry = 0.90, bend = 0.20, pull = 0.1100, damp = 0.900, drag = 1.0, gravity = 0.20, wind = 0.20, width = 0.0, cone = [20.0, 20.0], hit = [] },
	hair = { carry = 0.85, bend = 0.20, pull = 0.0550, damp = 0.930, drag = 1.2, gravity = 0.30, wind = 0.45, width = 0.0, cone = [40.0, 30.0], hit = ["head"] },
	braid = { carry = 0.75, bend = 0.14, pull = 0.0100, damp = 0.950, drag = 1.2, gravity = 1.00, wind = 0.35, width = 0.030, far = 55.0, cone = [40.0, 18.0], hit = ["torso", "chest", "neck", "shoulders", "head"] },
	# long hair: the weight of a braid, but it keeps near its own shape so it never flips over the head
	mane = { carry = 0.75, bend = 0.18, pull = 0.0140, damp = 0.945, drag = 1.2, gravity = 0.95, wind = 0.35, width = 0.030, far = 50.0, cone = [32.0, 18.0], hit = ["torso", "chest", "neck", "shoulders", "head"] },
	# drawcords, chains and straps: thin but weighted, so they hang and lag, and do not stream like silk
	cord = { carry = 0.78, bend = 0.05, pull = 0.0075, damp = 0.940, drag = 0.7, gravity = 1.15, wind = 0.12, width = 0.012, far = 55.0, cone = [35.0, 25.0], hit = ["torso", "chest", "thighL", "thighR"] },
	tail = { carry = 0.70, bend = 0.12, pull = 0.0350, damp = 0.945, drag = 0.8, gravity = 0.35, wind = 0.15, width = 0.035, cone = [60.0, 35.0], hit = ["thighL", "thighR", "shinL", "shinR"] },
	wing = { carry = 0.90, bend = 0.20, pull = 0.1300, damp = 0.900, drag = 0.8, gravity = 0.15, wind = 0.35, width = 0.0, cone = [30.0, 25.0], hit = ["torso"] },
	ribbon = { carry = 0.50, bend = 0.06, pull = 0.0020, damp = 0.950, drag = 4.0, gravity = 0.35, wind = 1.40, width = 0.010, cone = [90.0, 45.0], hit = ["torso", "chest", "thighL", "thighR"] },
	sleeve = { carry = 0.70, bend = 0.10, pull = 0.0250, damp = 0.950, drag = 2.0, gravity = 0.80, wind = 0.60, width = 0.020, cone = [60.0, 40.0], hit = ["torso"] },
	other = { carry = 0.70, bend = 0.10, pull = 0.0200, damp = 0.950, drag = 1.5, gravity = 0.60, wind = 0.50, width = 0.015, cone = [60.0, 40.0], hit = ["torso"] }
}
const FLARE := 50.0
const FOLD := 5.0
const SIDEWAYS := 28.0
const GUST_MAX := 2.5                  # metres per second of air a shock wave may add
## the world's wind (switch anim_alive): how hard a gust takes hold compared with the breeze, how often a chain asks for the
## wind where it is (every so many frames, in turns)
const GUST_FULL := 3.5                 # metres per second of gust that counts as all of it
## per kind (_add turns it down for heavy wearers), when a gust passes: [m/s2 of push per m/s of gust, share of the pull toward the sculpted shape that lets go]
const SAIL := { scarf = [1.4, 0.88], ribbon = [1.0, 0.7], cloth = [2.6, 0.92], mane = [2.3, 0.9], braid = [2.2, 0.9], hair = [1.6, 0.55],
	cord = [1.1, 0.45], tail = [0.9, 0.5], sleeve = [1.4, 0.6], wing = [0.5, 0.3], pants = [0.6, 0.3], other = [1.2, 0.5] }
const AIR_MOST := 3.6                    # a chain never feels more wind than this: past it light cloth flails
const WIND_EVERY := 4
## a shock wave is a blow of air, not a wind: it kicks far harder than its speed alone would
const KICK := 3.0
const KICK_MOST := 6.0
## capsule name -> [point a, point b, radius of the 1.80 m build]
const BODY := {
	torso = ["pelvis", "chestLow", 0.125], chest = ["chestLow", "neck", 0.135], head = ["head", "headUp", 0.115],
	neck = ["neck", "head", 0.070], shoulders = ["shoulderL", "shoulderR", 0.085],
	upperArmL = ["shoulderL", "elbowL", 0.062], upperArmR = ["shoulderR", "elbowR", 0.062],
	thighL = ["hipL", "kneeL", 0.105], thighR = ["hipR", "kneeR", 0.105], shinL = ["kneeL", "footL", 0.075], shinR = ["kneeR", "footR", 0.075]
}

class Chain extends RefCounted:
	var name := ""
	var kind := "other"
	var set_: Dictionary
	var bones := PackedInt32Array()
	var anchor := 0                        # the base bone it hangs from
	var rel := PackedVector3Array()        # joints from the anchor, library frame: the rigid shape
	var seg := PackedVector3Array()        # segments, library frame
	var len := PackedFloat32Array()
	var span := PackedFloat32Array()       # joint to the joint two before, at rest
	var pos := PackedVector3Array()
	var prev := PackedVector3Array()
	var goal := PackedVector3Array()
	var way := PackedVector3Array()         # rest direction of each segment, world, this frame
	var outward := Vector3.ZERO            # skirt: away from the body, world
	var root_was := Vector3.ZERO
	var goal_was := Vector3.ZERO          # last frame's root and tip of the rigid shape: how much the body moves
	var tip_was := Vector3.ZERO
	var lean := Quaternion.IDENTITY       # a clip can carry a tail this way or that
	var calm := 0.0                        # 0 while the body carries the chain about, 1 when it stands
	var limit := {}                        # capsule -> radius per joint
	var joints := PackedVector3Array()     # rest
	var at := Vector3.ZERO                 # the anchor of the frame handed to the solver: position and rotation
	var q := Quaternion.IDENTITY
	var off := PackedVector3Array()        # bone offsets
	var out: Array[Quaternion] = []        # solver result: bone rotations relative to the anchor's frame
	var first := ""                        # name of the first bone
	var tie := ""                          # first bone of the neighbouring chain of the same sheet
	var pull := 0.0
	var bend := 0.0
	var cone := PackedFloat32Array()       # radians: first joint, each one after; empty = skirt limits
	var far := -1.0                        # cosine of the most any segment may stray from its rest direction
	var long := 0.0                        # rest length, body metres
	var chin := false                      # hangs from the head: a beard or long hair that comes to rest on the chest
	var sail := 0.0                        # what a gust does to it (SAIL, the wearer and the piece taken into account)
	var give := 0.0
	var gust := Vector3.ZERO               # gusts and blasts where this chain is, as it feels them now
	var gust_to := Vector3.ZERO            # as last asked
	var wave := Vector3.ZERO               # the shock wave passing over it
	var gust_was := Vector3.ZERO           # the same, followed slowly: what is left over is the air CHANGING
	var stir := 0.0                        # 0 .. 1 how much the air is stirring it, dies away in a second or two
	var eased := 0.0                       # calm, unless the air is stirring it

var chains: Array[Chain] = []          # parents before children
var _pairs: Array = []                 # [chain a, chain b, point, rest distance]
var _accum := 0.0
var _fresh := true
var _clock := 0.0
var _gust := Vector3.ZERO
var _scale := 1.0
var _turn := 0
var _heft := 1.0                       # heavy bodies wear heavy things: a gust moves them less

var _in := {}                          # this frame's inputs, copied on the main thread

func count() -> int: return chains.size()
func reset() -> void: _fresh = true
## A shock wave: metres per second added to the air, dies away quickly.
func gust(v: Vector3) -> void: _gust = (_gust + v).limit_length(GUST_MAX)

## view fields used: the skeleton, parents, rest positions and the frame corrections of view.gd.
func build(view, skel: Skeleton3D, scale: float) -> void:
	chains.clear(); _pairs.clear(); _fresh = true
	_scale = scale
	var bulk: float = view.BULK.get(view.id, 1.0)
	_heft = 1.0 / (bulk * bulk)
	var n: int = view._n
	var kids := {}
	for b in n:
		var p: int = view._parent[b]
		if view._lib_of[b] < 0 and p >= 0: (kids.get_or_add(p, []) as Array).append(b)
	var starts := []
	for b: int in view._order:
		var p: int = view._parent[b]
		if view._lib_of[b] < 0 and p >= 0 and view._lib_of[p] >= 0 and not _posed(skel.get_bone_name(b)): starts.append(b)      # faces and twist bones are posed in code
	var i := 0
	while i < starts.size():
		var bones := PackedInt32Array([starts[i]])
		var at: int = starts[i]
		while kids.has(at):
			var list: Array = kids[at]
			for k in range(1, list.size()): starts.append(list[k])      # a branch is a chain of its own
			at = list[0]
			bones.append(at)
		_add(view, skel, bones)
		i += 1
	_tie()

func _add(view, skel: Skeleton3D, bones: PackedInt32Array) -> void:
	var first := bones[0]
	var anchor: int = view._parent[first]
	var name := skel.get_bone_name(first)
	var kind := "other"
	for k: String in KINDS:
		if name.to_lower().begins_with(k): kind = k
	var rest: PackedVector3Array = view._rest
	var joints := PackedVector3Array()
	for b in bones: joints.append(rest[b])
	var last := bones[bones.size() - 1]
	var tip: Variant = _extra_tip(skel, last)
	var end: Vector3
	if tip != null: end = rest[last] + skel.get_bone_global_rest(last).basis.get_rotation_quaternion() * (tip as Vector3)
	elif bones.size() > 1: end = rest[last] * 2.0 - rest[bones[bones.size() - 2]]
	else:
		var from := rest[last] - rest[anchor]
		end = rest[last] + (from.normalized() if from.length() > 0.01 else Vector3.DOWN) * 0.10
	if end.distance_to(rest[last]) < 0.01: end = rest[last] + Vector3(0, -0.08, 0)
	joints.append(end)
	var cinv: Quaternion = view._cinv[anchor]
	var long := 0.0
	for j in joints.size() - 1: long += joints[j + 1].distance_to(joints[j])
	# a tuft growing out of an ear stands where it grows: as a mane against the head and shoulders it never came to rest
	var ear := name.to_lower().contains("ear")
	if kind == "hair" and long > 0.3 and not ear: kind = "mane"
	# a rag hanging from the waist is a skirt whatever it is called: the legs must push it
	if kind == "sleeve" and (anchor == view._bone.hips or anchor == view._bone.spine or anchor == view._bone.thighL or anchor == view._bone.thighR): kind = "cloth"
	if kind == "ribbon" and (name.contains("cord") or name.contains("chain") or name.contains("strap")): kind = "cord"
	var rel := PackedVector3Array()          # joint from the anchor, in the library frame: rigid with the anchor
	var seg := PackedVector3Array()          # segment, library frame
	var lengths := PackedFloat32Array()
	var span := PackedFloat32Array()          # joint to the joint two before it, at rest
	for j in joints.size(): rel.append(cinv * (joints[j] - rest[anchor]))
	for j in joints.size() - 1:
		seg.append(rel[j + 1] - rel[j])
		lengths.append((joints[j + 1] - joints[j]).length() * _scale)
	for j in joints.size(): span.append(joints[j].distance_to(joints[j - 2]) * _scale if j >= 2 else 0.0)
	var key := name.rstrip("0123456789").rstrip("_.")
	var c := Chain.new()
	c.long = long
	c.chin = anchor == view._bone.head and long > 0.4 and name.to_lower().begins_with("hair")
	var in_wind: Array = SAIL[kind]
	c.sail = in_wind[0]; c.give = in_wind[1]
	# the big ones wear hide and rope, not silk; an ear's tuft grows where it grows
	if _heft < 0.8 and kind in ["cloth", "ribbon", "braid"]: c.sail *= 0.55; c.give *= 0.75
	else: c.sail *= maxf(_heft, 0.85)
	if ear: c.sail *= 0.3; c.give *= 0.3
	if kind == "ribbon" and long > 0.5: c.sail *= 0.55; c.give *= 0.7          # a long one has its whole length to the wind
	c.name = key; c.kind = kind; c.set_ = KINDS[kind]; c.bones = bones; c.anchor = anchor; c.rel = rel; c.seg = seg; c.len = lengths; c.span = span; c.joints = joints
	c.first = name
	c.tie = str(_extra(skel, first, "tie")) if _extra(skel, first, "tie") != null else ""
	# stiff: 0 loose .. 1 nearly rigid, 0.3 is the material as it comes
	var stiff: float = _extra(skel, first, "stiff") if _extra(skel, first, "stiff") != null else 0.3
	var set_: Dictionary = KINDS[kind]
	if ear: c.set_ = set_.merged({ carry = 0.98, damp = 0.86 }, true); stiff = maxf(stiff, 0.6)
	elif kind == "ribbon" and long < 0.3: c.set_ = set_.merged({ damp = 0.930, pull = 0.009 }, true)          # a short end of a sash has no air to float on
	var firm := clampf((stiff - 0.3) / 0.7, 0.0, 1.0)
	c.pull = lerpf(set_.pull * clampf(0.4 + 2.0 * stiff, 0.4, 1.0), 0.3, firm * firm)
	c.bend = lerpf(set_.bend, 0.45, firm)
	for deg: float in set_.cone: c.cone.append(deg_to_rad(deg * (1.0 - 0.8 * firm)))
	for b in bones: c.off.append(view._offset[b])
	c.out.resize(bones.size()); c.out.fill(Quaternion.IDENTITY)
	c.far = cos(deg_to_rad(set_.get("far", 180.0)))
	c.way.resize(joints.size()); c.pos.resize(joints.size()); c.prev.resize(joints.size()); c.goal.resize(joints.size())
	# a capsule never pushes harder than the rest shape allows
	var rp := {}
	# short tufts cannot reach through anything: colliding them only makes them fidget against their own head
	# (chains and drawcords are short, but they are metal and knot: they knock against the body)
	var names: Array = KINDS[kind].hit if long > (0.1 if kind == "cord" else 0.2) and not ear else []
	for cap: String in names: rp[cap] = _rest_capsule(view, cap)
	for cap: String in names:
		var lim := PackedFloat32Array()
		var e: Array = rp[cap]
		var bulk: float = BODY[cap][2] * view.BULK.get(view.id, 1.0)
		for j in joints.size():
			var d := _away(joints[j], e[0], e[1]).length()
			lim.append(clampf(d, bulk * (0.6 if kind == "cloth" else 0.0), bulk + KINDS[kind].width) * _scale)
		c.limit[cap] = lim
	chains.append(c)

func _rest_capsule(view, cap: String) -> Array:
	var names := { pelvis = "hips", chestLow = "chest", neck = "neck", head = "head", headUp = "head", shoulderL = "upperArmL", elbowL = "foreArmL", shoulderR = "upperArmR", elbowR = "foreArmR",
		hipL = "thighL", kneeL = "shinL", footL = "footL", hipR = "thighR", kneeR = "shinR", footR = "footR" }
	var up := { headUp = Vector3(0, 0.16, 0), head = Vector3(0, 0.08, 0), chestLow = Vector3(0, 0.04, 0) }
	var out := []
	for k in 2:
		var p: String = BODY[cap][k]
		var b: int = view._bone.get(names[p], view._bone.hips)
		out.append((view._rest[b] as Vector3) + (up.get(p, Vector3.ZERO) as Vector3))
	return out

static func _posed(name: String) -> bool: return name.begins_with("face_") or name.begins_with("twist_")

## A glTF extra of a bone, or null.
static func _extra(skel: Skeleton3D, b: int, key: String) -> Variant:
	for meta in skel.get_bone_meta_list(b):
		var v: Variant = skel.get_bone_meta(b, meta)
		if v is Dictionary and v.has(key): return v[key]
		if String(meta) == key: return v
	return null

static func _extra_tip(skel: Skeleton3D, b: int) -> Variant:
	var v: Variant = _extra(skel, b, "tip")
	if v is Vector3: return v
	if (v is Array or v is PackedFloat32Array or v is PackedFloat64Array) and v.size() == 3: return Vector3(v[0], v[1], v[2])
	return null

## Sheets: cloth chains in order around the body (A..H, closed), scarf tails in twos (A-B, C-D), other lettered sets in a row.
func _tie() -> void:
	# a model that says how its sheets hold together is taken at its word
	var by_first := {}
	var said := false
	for c: Chain in chains: by_first[c.first] = c; said = said or c.tie != ""
	if said:
		for c: Chain in chains:
			if by_first.has(c.tie): _link(c, by_first[c.tie], c.kind == "scarf")
		return
	var by := {}
	for c: Chain in chains:
		var name: String = c.name
		if name.length() < 2: continue
		var letter := name.substr(name.length() - 1)
		if letter < "A" or letter > "Z": continue
		(by.get_or_add(name.substr(0, name.length() - 1).rstrip("_."), {}) as Dictionary)[letter] = c
	for prefix: String in by:
		var set_: Dictionary = by[prefix]
		var letters := set_.keys(); letters.sort()
		var links := []
		if prefix.to_lower().begins_with("scarf"):
			for i in range(0, letters.size() - 1, 2): links.append([letters[i], letters[i + 1]])
		elif prefix.to_lower().begins_with("cloth"):
			# the coat is open at the front, between D and E; H and A join at the back
			for i in letters.size() - 1:
				if letters[i] != "D": links.append([letters[i], letters[i + 1]])
			if letters.size() > 3: links.append([letters[letters.size() - 1], letters[0]])
		elif prefix.to_lower().begins_with("sleeve") or prefix.to_lower().begins_with("wing"):
			for i in letters.size() - 1: links.append([letters[i], letters[i + 1]])
		for l: Array in links:
			var a: Chain = set_[l[0]]; var b: Chain = set_[l[1]]
			_link(a, b, prefix.to_lower().begins_with("scarf"))

func _link(a: Chain, b: Chain, twist: bool) -> void:
	var aj := a.joints; var bj := b.joints
	var m := mini(aj.size(), bj.size())
	for j in range(1, m):
		_pairs.append([a, b, j, j, aj[j].distance_to(bj[j]) * _scale])
		if twist and j + 1 < m:          # diagonals keep a tail from twisting on itself
			_pairs.append([a, b, j, j + 1, aj[j].distance_to(bj[j + 1]) * _scale])
			_pairs.append([b, a, j, j + 1, bj[j].distance_to(aj[j + 1]) * _scale])

static func _away(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	return p - (a + ab * clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0))

## One frame in one go (tests and the first frame).
func step(view, dt: float, xf: Transform3D, on: bool) -> void:
	prepare(view, dt, xf, on)
	solve()
	apply(view)

## Main thread: copies everything the solver needs out of the view. The solver may still be running on the last copy
## only if the caller has not waited for it.
func prepare(view, dt: float, xf: Transform3D, on: bool) -> void:
	var d: Array[Quaternion] = view._d
	var p: PackedVector3Array = view._p
	if not on: _fresh = true
	else:
		_clock += dt
		_accum = minf(_accum + dt, STEP * MAX_STEPS)
	var steps := int(_accum / STEP) if on else 0
	if on: _accum -= steps * STEP
	var facing: float = view.facing
	var lift: float = view._aura
	var alive: bool = Core.toggles.get("anim_alive", true)
	var air: Vector3
	if alive:          # one wind for the world (world/wind.gd); the aura still lifts, view.gust() still pushes
		air = Wind.breeze() + Vector3(0, 0.12 + lift * 1.6, 0) + _gust
		_turn = (_turn + 1) % WIND_EVERY
		var k := 1.0 - exp(-maxf(dt, 0.0) * 14.0)
		var blasts := Wind.busy()
		for i in chains.size():
			var c := chains[i]
			var due: bool = _fresh or i % WIND_EVERY == _turn
			if due or blasts:
				var at: Vector3 = xf * (p[c.anchor] + d[c.anchor] * (c.rel[0] + c.seg[0]))
				if due: c.gust_to = Wind.gusts(at)
				c.wave = Wind.waves(at).limit_length(KICK_MOST) if blasts else Vector3.ZERO
			else: c.wave = Vector3.ZERO
			c.gust = c.gust.lerp(c.gust_to, k)
			# only air that changes wakes a chain that has come to rest: a steady push would set it trembling for ever
			c.gust_was = c.gust_was.lerp(c.gust_to, 1.0 - exp(-maxf(dt, 0.0) * 1.4))
			c.stir = maxf(c.stir * exp(-maxf(dt, 0.0) * 0.7), smoothstep(0.2, 0.9, (c.gust - c.gust_was).length() + (c.wave + _gust).length()))
	else: air = Vector3(-facing * (0.9 + 0.35 * sin(_clock * 2.3) + 0.2 * sin(_clock * 5.9)), 0.12 + lift * 1.6, 0.35 + 0.2 * sin(_clock * 3.7)) + _gust
	_gust *= exp(-dt * 7.0)
	var floor_y: float = view._base_y + 0.04
	# body capsules of this frame, in the world
	var caps := {}
	if on:
		var pts: Dictionary = view._points
		var scale := _scale * float(view.BULK.get(view.id, 1.0))
		var head: Vector3 = pts.head
		var neck: Vector3 = pts.neck
		var up := (head - neck).normalized() * 0.09 * _scale
		var named := { pelvis = pts.pelvis, chestLow = pts.chest, neck = neck, head = head - up * 0.3, headUp = head + up, shoulderL = pts.shoulderL, elbowL = pts.elbowL, shoulderR = pts.shoulderR, elbowR = pts.elbowR,
			hipL = pts.hipL, kneeL = pts.kneeL, footL = pts.footL, hipR = pts.hipR, kneeR = pts.kneeR, footR = pts.footR }
		for k: String in BODY: caps[k] = [named[BODY[k][0]], named[BODY[k][1]], BODY[k][2] * scale]
	for c: Chain in chains:
		c.at = p[c.anchor]; c.q = d[c.anchor]
		if c.kind == "tail": c.lean = c.lean.slerp(_lean_of(view._clip.tail, view._ct), 1.0 - exp(-dt * 14.0))
	_in = { on = on, steps = steps, air = air, lift = lift, floor_y = floor_y, caps = caps, xf = xf, fresh = _fresh, alive = alive, clock = _clock }
	if on: _fresh = false

## Where the running clip wants the tail: keys [seconds, yaw (+ left), pitch (+ up)], blended.
static func _lean_of(keys: Array, t: float) -> Quaternion:
	if keys.is_empty(): return Quaternion.IDENTITY
	var a: Array = keys[0]; var b: Array = keys[0]
	for e: Array in keys:
		b = e
		if float(e[0]) > t: break
		a = e
	var span := float(b[0]) - float(a[0])
	var k := clampf((t - float(a[0])) / span, 0.0, 1.0) if span > 0.0 else 0.0
	return Quaternion(Vector3.UP, deg_to_rad(-lerpf(a[1], b[1], k))) * Quaternion(Vector3.RIGHT, deg_to_rad(lerpf(a[2], b[2], k)))

## Pure arithmetic on this object's own arrays: safe on a worker thread.
func solve() -> void:
	if _in.is_empty() or not _in.on: return
	var steps: int = _in.steps
	var air: Vector3 = _in.air
	var lift: float = _in.lift
	var floor_y: float = _in.floor_y
	var caps: Dictionary = _in.caps
	var flare := deg_to_rad(FLARE); var fold := deg_to_rad(FOLD); var sideways := deg_to_rad(SIDEWAYS)
	var xf: Transform3D = _in.xf
	var inv := xf.basis.inverse()
	var fresh: bool = _in.fresh
	var alive: bool = _in.alive
	var clock: float = _in.clock
	# where the rigid shape would be
	for c: Chain in chains:
		var goal := c.goal
		var rel := c.rel
		var held := c.q * c.lean
		for j in goal.size(): goal[j] = xf * (c.at + held * rel[j])
		c.goal = goal
		for j in range(1, goal.size()): c.way[j] = (goal[j] - goal[j - 1]).normalized()
		if c.kind == "cloth":
			var mid: Vector3 = caps.torso[0]
			var spine: Vector3 = ((caps.torso[1] as Vector3) - mid).normalized()
			var out := goal[0] - mid
			c.outward = (out - spine * out.dot(spine)).normalized()
		# at rest the chain goes to sleep: a standing figure must not shiver
		var speed := maxf(goal[0].distance_to(c.goal_was), goal[goal.size() - 1].distance_to(c.tip_was)) / maxf(float(steps) * STEP, STEP)
		c.goal_was = goal[0]; c.tip_was = goal[goal.size() - 1]
		var still := clampf((0.8 - speed) / 0.45, 0.0, 1.0)
		c.calm = minf(still, c.calm + 0.04) if steps > 0 else c.calm
		if fresh or goal[0].distance_squared_to(c.root_was) > 1.4:
			c.pos = goal.duplicate(); c.prev = goal.duplicate(); c.root_was = goal[0]
		elif steps > 0:
			var moved: Vector3 = (goal[0] - c.root_was) * (c.set_.carry as float)
			var pos := c.pos
			var prev := c.prev
			for j in range(1, pos.size()): pos[j] += moved; prev[j] += moved
			c.pos = pos; c.prev = prev
			c.root_was += moved
	if true:
		for s in steps:
			var f := float(s + 1) / steps
			var shape := s == steps - 1          # limits, folding and ties once per frame, gravity and air every step
			for c: Chain in chains:
				var set_: Dictionary = c.set_
				var pos: PackedVector3Array = c.pos
				var prev: PackedVector3Array = c.prev
				var goal: PackedVector3Array = c.goal
				var lengths: PackedFloat32Array = c.len
				var spans: PackedFloat32Array = c.span
				var bend := c.bend
				var calm := c.calm
				var pull := c.pull
				var weight: float = set_.gravity
				var loose := 0.0                # 0 upright .. 1 lying or upside down: gravity wins over the sculpted shape
				var gusty := Vector3.ZERO
				if alive:
					gusty = c.gust
					calm *= 1.0 - 0.8 * c.stir
					if c.long > 0.2 and c.kind != "pants" and c.kind != "wing":
						loose = clampf((0.65 - (c.q * Vector3.UP).y) / 0.5, 0.0, 1.0)
						pull *= 1.0 - (1.0 if c.chin else 0.9) * loose
						weight = lerpf(weight, maxf(weight, 1.0), loose)
				c.eased = calm
				var damp: float = set_.damp * (1.0 - 0.22 * c.calm)
				var push := Vector3.ZERO
				if alive:
					var strong := minf(1.0, gusty.length() / GUST_FULL)
					pull *= 1.0 - c.give * strong
					# it flaps in the gust, each chain in its own time, and swings on past when the gust has gone
					push = gusty * (c.sail * (1.0 + 0.35 * sin(clock * 11.0 + float(c.anchor) * 1.7 + c.rel[0].x * 40.0)) * STEP * STEP)
					damp = lerpf(damp, maxf(set_.damp, 0.982), c.stir)
				var drag: float = set_.drag * STEP
				var fall := Vector3(0, -9.8 * weight * (1.0 - lift * 0.8) * STEP * STEP, 0)
				var wind: Vector3 = (air * (1.0 - 0.8 * calm)).limit_length(AIR_MOST) * (set_.wind * STEP * drag) + push
				if alive: wind += c.wave * (KICK * (0.5 + set_.wind) * STEP * STEP)
				var last := (c.root_was as Vector3).lerp(goal[0], f)
				pos[0] = last
				var way: PackedVector3Array = c.way
				var cone := c.cone
				# a beard on a fighter who lies on his back: the head is tipped back, so nothing but this brings it to the chest
				var to_chest := 0.0
				var chest_top := Vector3.ZERO
				if loose > 0.0 and c.chin:
					var e: Array = caps.chest
					chest_top = ((e[0] as Vector3) + (e[1] as Vector3)) * 0.5 + Vector3(0, (e[2] as float) * 1.1, 0)
					to_chest = 15.0 * loose * STEP * STEP
				var skirt: bool = cone.is_empty()
				var outward: Vector3 = c.outward
				var before := Vector3.ZERO
				for j in range(1, pos.size()):
					var x := pos[j]
					var v := (x - prev[j]) * damp
					prev[j] = x
					if calm >= 1.0 and v.length_squared() < 2.5e-7: v = Vector3.ZERO
					x += v - v * drag + wind + fall + (goal[j] - x) * pull
					if to_chest > 0.0: x += (chest_top - x).limit_length(0.2) * (to_chest * 5.0)
					if j >= 2 and shape:
						var back := x - pos[j - 2]
						var bl := back.length()
						if bl > 1e-6: x += back * ((spans[j] - bl) / bl * bend)
					var off := x - last
					var l := off.length()
					var g := way[j]
					var dir := off / l if l > 1e-6 else g
					if not shape: pass
					elif skirt:
						# flares out up to FLARE, hardly folds in, slides sideways a little; only a leg may push it further
						var o := (outward - g * outward.dot(g)).normalized()
						var side := g.cross(o)
						var lift_ := atan2(dir.dot(o), dir.dot(g))
						var slide := asin(clampf(dir.dot(side), -1.0, 1.0))
						var out_most := flare + loose * 0.9; var in_most := fold + loose * 1.2; var side_most := sideways + loose * 0.9
						if lift_ > out_most or lift_ < -in_most or absf(slide) > side_most:
							lift_ = clampf(lift_, -in_most, out_most); slide = clampf(slide, -side_most, side_most)
							dir = (g * cos(lift_) + o * sin(lift_)) * cos(slide) + side * sin(slide)
					else:
						# a cone around the direction the rest shape would continue in
						var want := g if j == 1 else Quaternion(way[j - 1], before) * g
						var most := lerpf(cone[0] if j == 1 else cone[1], PI, loose)          # lying, the sculpted shape lets go
						var dot := clampf(dir.dot(want), -1.0, 1.0)
						if dot < cos(most): dir = want.slerp(dir, most / acos(dot)).normalized() if dot > -0.999 else want
						# joint after joint adds up: long hair also has a limit against the rest shape, so it never flips over the head
						var from_rest := dir.dot(g)
						if loose <= 0.0 and from_rest < c.far: dir = g.slerp(dir, acos(c.far) / acos(clampf(from_rest, -1.0, 1.0))).normalized() if from_rest > -0.999 else g
					x = last + dir * lengths[j - 1]
					before = dir
					pos[j] = x
					last = x
				c.pos = pos; c.prev = prev
			for pair: Array in (_pairs if shape else []):
				var a: Chain = pair[0]; var b: Chain = pair[1]; var ja: int = pair[2]; var jb: int = pair[3]; var want: float = pair[4]
				var pa: Vector3 = a.pos[ja]; var pb: Vector3 = b.pos[jb]
				var off := pb - pa
				var l := off.length()
				if l < 1e-6: continue
				var fix := off * ((l - want) / l * 0.4)
				a.pos[ja] = pa + fix; b.pos[jb] = pb - fix
		if steps > 0:
			for c: Chain in chains:
				_collide(c, caps, floor_y, c.kind != "cloth")      # the skirt: the leg has the last word
				c.root_was = c.goal[0]


	# bone rotations from the points, kept relative to the anchor so they can be shown on a later frame
	for c: Chain in chains:
		var seg := c.seg
		var pos := c.pos
		var q := c.q
		var back := c.q.inverse()
		for j in c.bones.size():
			var want := (inv * (pos[j + 1] - pos[j])).normalized()
			if want.length_squared() > 0.5: q = Quaternion((q * seg[j]).normalized(), want) * q
			# (a skirt squeezed between a leg and its own length is smoothed a little even while moving)
			c.out[j] = c.out[j].slerp((back * q).normalized(), lerpf(0.9 if c.kind == "cloth" else 1.0, 0.05, c.eased if steps > 0 else c.calm))

## Main thread: the solver's rotations on top of the anchors as they are now.
func apply(view) -> void:
	if _in.is_empty(): return
	var d: Array[Quaternion] = view._d
	var p: PackedVector3Array = view._p
	var parent: PackedInt32Array = view._parent
	var on: bool = _in.on
	for c: Chain in chains:
		var anchor := d[c.anchor]
		var bones := c.bones
		var off := c.off
		for j in bones.size():
			var b := bones[j]
			var up := parent[b]
			p[b] = p[up] + d[up] * off[j]
			d[b] = anchor * c.out[j] if on else d[up]
	view._p = p

## Out of the legs, arms, head and torso, and above the ground. Skirt panels are kept on their own side of a leg.
func _collide(c: Chain, caps: Dictionary, floor_y: float, rigid := true) -> void:
	var pos: PackedVector3Array = c.pos
	var prev: PackedVector3Array = c.prev
	var lengths: PackedFloat32Array = c.len
	var skirt: bool = c.kind == "cloth"
	var limits: Dictionary = c.limit
	var outward: Vector3 = c.outward
	var root := pos[0]
	var reach := 0.0
	for l in lengths: reach += l
	for cap: String in limits:
		var e: Array = caps[cap]
		var a: Vector3 = e[0]
		var ab: Vector3 = (e[1] as Vector3) - a
		# too far from the whole chain to ever touch it
		if root.distance_to(a + ab * 0.5) > reach + ab.length() * 0.5 + (e[2] as float) + 0.1: continue
		var inv := 1.0 / maxf(ab.length_squared(), 1e-9)
		var lim: PackedFloat32Array = limits[cap]
		for j in range(1, pos.size()):
			# the joint, then the middle of the segment above it: a knee can pass between two joints
			for k in (2 if skirt else 1):
				var x := pos[j] if k == 0 else (pos[j] + pos[j - 1]) * 0.5
				var near := a + ab * clampf((x - a).dot(ab) * inv, 0.0, 1.0)
				var away := x - near
				var r := lim[j]
				var dist := away.length()
				if skirt and cap != "torso" and dist < r * 2.2:
					var side := away.dot(outward)
					if side < 0.0 and (away - outward * side).length() < r:
						away -= outward * side          # behind the leg: come round to the outside of it
						var flat := away.length()
						var push := near + away + outward * sqrt(maxf(0.0, r * r - flat * flat)) - x
						pos[j] += push; prev[j] = pos[j] if c.calm > 0.5 else prev[j] + push * 0.9
						continue
				if dist < r and dist > 1e-5:
					var push := away * (r / dist - 1.0)
					if k == 1 and j > 1: pos[j - 1] += push; prev[j - 1] += push * 0.9
					pos[j] += push; prev[j] = pos[j] if c.calm > 0.5 else prev[j] + push * 0.9
	for j in range(1, pos.size()):
		var off := pos[j] - pos[j - 1]
		var l := off.length()
		if rigid and l > 1e-6: pos[j] = pos[j - 1] + off * (lengths[j - 1] / l)
		if pos[j].y < floor_y: pos[j].y = floor_y; prev[j] = prev[j].lerp(pos[j], 0.5)          # last: nothing goes under the ground
	c.pos = pos; c.prev = prev
