extends RefCounted
## Nothing passes through anything: capsules measured from this model's own mesh, and a per-frame pass that swivels elbows
## and knees, then moves hands and free feet (or turns a held weapon) until they are out. Contact frames of a strike keep
## the hand where the clip put it. Corrections appear as fast as the pose asks and die away smoothly, so nothing pops.
## All positions are body space (the view's _p / _d); lengths are metres of the model.

const LIMIT := 0.015                   # what the test allows
const MARGIN := 0.004                  # deeper than this is pushed out

const TORSO := ["hips", "spine", "chest"]
## part -> [bone, the joint it points at, fallback radius at 1.80 m]
const LIMBS := {
	upperArmL = ["upperArmL", "foreArmL", 0.055], foreArmL = ["foreArmL", "handL", 0.042], handL = ["handL", "weaponL", 0.042],
	upperArmR = ["upperArmR", "foreArmR", 0.055], foreArmR = ["foreArmR", "handR", 0.042], handR = ["handR", "weaponR", 0.042],
	thighL = ["thighL", "shinL", 0.085], shinL = ["shinL", "footL", 0.060], footL = ["footL", "toeL", 0.048],
	thighR = ["thighR", "shinR", 0.085], shinR = ["shinR", "footR", 0.060], footR = ["footR", "toeR", 0.048]
}

var off := false                        # tests: leave the pose as the clip has it
var caps := {}                          # part -> { bone: int, a: Vector3, b: Vector3, r: float }
var _arm := [Vector3.ZERO, Vector3.ZERO]      # stored wrist corrections
var _swing := [0.0, 0.0]                      # stored elbow swivels
var _foot := [Vector3.ZERO, Vector3.ZERO]
var _knee := [0.0, 0.0]
var _turn := {}                              # weapon bone -> stored turn, axis * angle
var _touch := {}                             # which corrections were still needed last frame

static var _measured := {}

func setup(v) -> void:
	var key: String = "%s/%s/%d" % [v.id, v.has_model, v._n]
	if not _measured.has(key): _measured[key] = _measure(v)
	caps = _measured[key]
	reset()

func reset() -> void:
	_arm = [Vector3.ZERO, Vector3.ZERO]; _swing = [0.0, 0.0]; _foot = [Vector3.ZERO, Vector3.ZERO]; _knee = [0.0, 0.0]; _turn.clear(); _touch.clear()

# ---- measuring --------------------------------------------------------------------------------------------------------

static func _pct(a: PackedFloat32Array, k: float) -> float:
	return a[clampi(int(a.size() * k), 0, a.size() - 1)]

## Which part a bone's vertices belong to; "" for cloth and hair, which may touch anything.
static func _part_of(v, b: int) -> String:
	var name: String = v._skel.get_bone_name(b)
	if name.begins_with("twist"): return "foreArm" + name.right(1)
	while b >= 0:
		name = v._skel.get_bone_name(b)
		if v._lib_of[b] >= 0:
			if name.begins_with("index") or name.begins_with("middle") or name.begins_with("ring") or name.begins_with("pinky") or name.begins_with("thumb") or name.begins_with("fingers") or name.begins_with("weapon"): return "hand" + name.right(1)
			if name.begins_with("toe"): return "foot" + name.right(1)
			return name
		if not name.begins_with("face_"): return ""
		b = v._parent[b]
	return ""

func _measure(v) -> Dictionary:
	var points := {}
	for e: Dictionary in v._binds:
		var mesh: Mesh = (e.mi as MeshInstance3D).mesh
		var bones: PackedInt32Array = e.bones
		var part_of := {}
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var vb: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var vw: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for i in range(0, verts.size(), maxi(1, verts.size() / 9000)):
				var best := 0
				for k in range(1, 4):
					if vw[i * 4 + k] > vw[i * 4 + best]: best = k
				if vw[i * 4 + best] < 0.5: continue
				var b: int = bones[vb[i * 4 + best]]
				if not part_of.has(b): part_of[b] = _part_of(v, b)
				var part: String = part_of[b]
				if part != "": (points.get_or_add(part, []) as Array).append(verts[i])
	var out := {}
	var k: float = v._rest[v._bone.hips].y / 0.93          # fallbacks for this build
	for part: String in LIMBS:
		var e: Array = LIMBS[part]
		var b: int = v._bone[e[0]]
		var from: Vector3 = v._rest[b]
		var to: Vector3 = v._rest[v._bone[e[1]]]
		if part.begins_with("hand"): to = from + (to - from) * 1.6
		if part.begins_with("foot"): to = from + (to - from) * 1.35
		var axis := to - from
		var radius: float = e[2] * k
		var d := PackedFloat32Array()
		for p: Vector3 in points.get(part, []):
			var t := (p - from).dot(axis) / axis.length_squared()
			if t > 0.15 and t < 0.85: d.append((p - from - axis * t).length())
		if d.size() > 20:
			d.sort()
			radius = clampf(_pct(d, 0.6), radius * 0.6, radius * 2.6)
		out[part] = { bone = b, a = v._cinv[b] * Vector3.ZERO, b = v._cinv[b] * axis, r = radius }
	for part: String in TORSO:
		var b: int = v._bone[part]
		var from: Vector3 = v._rest[b]
		var shoulder: float = absf(v._rest[v._bone.upperArmL].x)
		var xs := PackedFloat32Array(); var zs := PackedFloat32Array(); var ys := PackedFloat32Array()
		for p: Vector3 in points.get(part, []):
			if absf(p.x) > shoulder * 0.9: continue
			xs.append(absf(p.x)); zs.append(p.z); ys.append(p.y)
		var half := 0.15 * k; var z0 := from.z - 0.10 * k; var z1 := from.z + 0.10 * k; var y := from.y + 0.06 * k
		if xs.size() > 20:
			xs.sort(); zs.sort(); ys.sort()
			half = _pct(xs, 0.82); z0 = _pct(zs, 0.12); z1 = _pct(zs, 0.88); y = _pct(ys, 0.5)
		var r := clampf(minf((z1 - z0) * 0.5, half), 0.06 * k, 0.34 * k)
		var side := maxf(0.0, half - r)
		var mid := Vector3(0, y, (z0 + z1) * 0.5) - from
		out[part] = { bone = b, a = v._cinv[b] * (mid - Vector3(side, 0, 0)), b = v._cinv[b] * (mid + Vector3(side, 0, 0)), r = r }
	var head: int = v._bone.head
	var c: Vector3 = v._rest[head] + Vector3(0, 0.11, 0.01) * k
	var radius := 0.11 * k
	var list: Array = points.get("head", [])
	if list.size() > 40:
		var xs := PackedFloat32Array(); var ys := PackedFloat32Array(); var zs := PackedFloat32Array()
		for p: Vector3 in list: xs.append(p.x); ys.append(p.y); zs.append(p.z)
		xs.sort(); ys.sort(); zs.sort()
		c = Vector3(_pct(xs, 0.5), (_pct(ys, 0.08) + _pct(ys, 0.92)) * 0.5, (_pct(zs, 0.08) + _pct(zs, 0.92)) * 0.5)
		var d := PackedFloat32Array()
		for p: Vector3 in list: d.append(p.distance_to(c))
		d.sort()
		radius = clampf(_pct(d, 0.5), 0.08 * k, 0.45 * k)
	out.head = { bone = head, a = v._cinv[head] * (c - v._rest[head]), b = v._cinv[head] * (c - v._rest[head]), r = radius }
	return out

# ---- geometry ---------------------------------------------------------------------------------------------------------

## A capsule as it is now: [a, b, radius, name].
func now(v, part: String, from := 0.0) -> Array:
	var c: Dictionary = caps[part]
	var b: int = c.bone
	var a: Vector3 = v._p[b] + v._d[b] * (c.a as Vector3)
	var e: Vector3 = v._p[b] + v._d[b] * (c.b as Vector3)
	return [a.lerp(e, from), e, c.r, part]

## Held weapon segments in body space: the shaft without the stretch in the fist, both ways from the grip.
func weapons(v) -> Array:
	var out := []
	for w: Array in v.held_weapons():          # [bone name, butt, tip, radius, item]
		var b: int = v._bone[w[0]]
		var axis: Vector3 = v._d[b] * Vector3(0, 0, 1)
		var grip: Vector3 = v._p[b]
		if w[2] > 0.2: out.append([grip + axis * 0.16, grip + axis * w[2], w[3], w[4], b])
		if w[1] < -0.2: out.append([grip - axis * 0.16, grip + axis * w[1], w[3], w[4], b])
	return out

## Deepest overlap of segment s with capsule o: [depth, push direction for s, place along s 0..1, o's name].
static func overlap(s: Array, o: Array) -> Array:
	var pts := Geometry3D.get_closest_points_between_segments(s[0], s[1], o[0], o[1])
	var diff: Vector3 = pts[0] - pts[1]
	var d := diff.length()
	var depth: float = s[2] + o[2] - d
	if depth <= 0.0: return [0.0, Vector3.ZERO, 0.0, ""]
	var along: Vector3 = s[1] - s[0]
	var t := clampf((pts[0] - s[0]).dot(along) / maxf(along.length_squared(), 1e-8), 0.0, 1.0)
	var n := diff / d if d > 1e-4 else Vector3(0, 0, 1)
	return [depth, n, t, o[3]]

static func _worst(segments: Array, others: Array) -> Array:
	var best := [0.0, Vector3.ZERO, 0.0, "", ""]
	for s: Array in segments:
		var a: Vector3 = s[0]; var b: Vector3 = s[1]
		var mid := (a + b) * 0.5
		var half: float = a.distance_to(b) * 0.5 + s[2]
		for o: Array in others:
			# most pairs are nowhere near: say so without any further work
			var oa: Vector3 = o[0]; var ob: Vector3 = o[1]
			var reach: float = half + oa.distance_to(ob) * 0.5 + o[2]
			if mid.distance_squared_to((oa + ob) * 0.5) > reach * reach: continue
			var r := overlap(s, o)
			if r[0] > best[0]: best = [r[0], r[1], r[2], r[3], s[3]]
	return best

## Every pair the rules forbid, for the test: [[depth, part, other part]], deepest of each group. joined: the hands may touch.
func report(v, joined: bool) -> Array:
	var out := []
	var torso := [now(v, "hips"), now(v, "spine"), now(v, "chest"), now(v, "head")]
	var arm := [[now(v, "foreArmL", 0.3), now(v, "handL")], [now(v, "foreArmR", 0.3), now(v, "handR")]]
	for i in 2:
		out.append(_worst(arm[i], torso))
	if not joined:
		out.append(_worst(arm[0], arm[1]))
		out.append(_worst(arm[0], [now(v, "upperArmR")]))
		out.append(_worst(arm[1], [now(v, "upperArmL")]))
	var leg_l := [now(v, "shinL"), now(v, "footL")]
	var leg_r := [now(v, "shinR"), now(v, "footR")]
	out.append(_worst(leg_l, leg_r + [now(v, "thighR", 0.35)]))
	out.append(_worst(leg_r, [now(v, "thighL", 0.35)]))
	out.append(_worst(leg_l + leg_r, torso))
	var solid := torso + [now(v, "thighL", 0.2), now(v, "thighR", 0.2)]
	for w: Array in weapons(v):
		out.append(_worst([w], solid))
	return out.filter(func(e): return e[0] > 0.0).map(func(e): return [e[0], e[4], e[3]])

# ---- the pass ---------------------------------------------------------------------------------------------------------

## Before the second hand takes hold: legs, then the weapon and the hand that carries it, so that both hands of a two-handed
## grip end up outside the body.
func solve_first(v, dt: float) -> void:
	if v._reset: reset()
	if off: return
	var fade := exp(-dt * 7.0)
	var clip = v._clip
	var contact: bool = clip.strike > 0.0 and v._ct > clip.strike - 0.035 and v._ct < clip.recover + 0.02
	var limb: String = str(clip.limb) if clip.limb != null else ""
	_solve_legs(v, fade, contact, limb)
	for i in 2:
		if not _touch.get(i, false): _arm[i] *= fade; _swing[i] *= fade
		# a hand about to strike is given back to the clip before it gets there
		var hand_limb: bool = limb == ("handR" if i else "handL") or (i == 1 and limb.begins_with("weapon"))
		if hand_limb and clip.strike > 0.0 and v._ct > clip.strike - 0.12 and v._ct < clip.recover: _arm[i] *= exp(-dt * 40.0)
	if (_arm[1] as Vector3).length_squared() > 1e-6: _ik(v, v._bone.upperArmR, v._bone.foreArmR, v._bone.handR, v._p[v._bone.handR] + _arm[1], clip.weapon)
	_solve_weapon(v, fade, contact and clip.weapon)

## After it: each arm out of the body and out of the other arm.
func solve_arms(v) -> void:
	# the skeleton is written from the hips' position, not from _p: a layer that moved the whole body has to hand it on
	v._hips = v._p[v._bone.hips]
	if off: return
	var clip = v._clip
	var contact: bool = clip.strike > 0.0 and v._ct > clip.strike - 0.035 and v._ct < clip.recover + 0.02
	var limb: String = str(clip.limb) if clip.limb != null else ""
	var torso := [now(v, "hips"), now(v, "spine"), now(v, "chest"), now(v, "head"), now(v, "thighL", 0.3), now(v, "thighR", 0.3)]
	var gripping: bool = v._grip_w > 0.5
	var joined: bool = clip.join or gripping
	# the camera-side arm first; the far arm then gives way to it (unless it is the one striking)
	for i in [1, 0]:
		var side: String = "R" if i else "L"
		var ua: int = v._bone["upperArm" + side]; var fa: int = v._bone["foreArm" + side]; var hand: int = v._bone["hand" + side]
		if absf(_swing[i]) > 0.002: _swivel(v, ua, fa, hand, _swing[i])
		if i == 0 and (_arm[i] as Vector3).length_squared() > 1e-6: _ik(v, ua, fa, hand, v._p[hand] + _arm[i], clip.weapon)
		# the clip's hand stays on its mark at contact; a hand on a two-handed grip stays on the grip
		var striking: bool = contact and (limb == "hand" + side or (limb.begins_with("weapon") and (i == 1 or clip.weapon)))
		var others := torso
		var striking_left: bool = contact and limb == "handL"
		if not joined:
			var other: String = "L" if i else "R"
			# the far arm gives way to the near one (the near one to the far one only when that is the one striking)
			others = torso + [now(v, "upperArm" + other)]
			if i == (1 if striking_left else 0): others += [now(v, "foreArm" + other, 0.1), now(v, "hand" + other)]
		for turn in 4:
			var hit := _worst([now(v, "foreArm" + side, 0.3), now(v, "hand" + side)], others)
			if turn == 0: _touch[i] = hit[0] > 0.001
			if hit[0] <= MARGIN: break
			var depth: float = hit[0]
			var n: Vector3 = hit[1]
			# deep inside the trunk the nearest way out is often through the back: a hand leaves by the front
			if depth > 0.045 and hit[3] in TORSO:
				var fwd: Vector3 = v._d[v._bone.chest] * Vector3(0, 0, 1)
				if (v._p[hand] - v._p[v._bone.chest]).dot(fwd) > -0.04 and n.dot(fwd) < 0.5: n = (n + fwd * 1.2).normalized()
			# a second hand lets go of the shaft before it goes through the body
			var locked: bool = striking or (gripping and (i == 1 or depth < 0.035))
			var lever: float = 0.3 + 0.7 * float(hit[2]) if hit[4] == "foreArm" + side else 1.0
			var axis: Vector3 = (v._p[hand] - v._p[ua]).normalized()
			var out: Vector3 = v._p[fa] - v._p[ua]
			out -= axis * out.dot(axis)
			var along := axis.cross(out.normalized()).dot(n)
			if (lever < 0.85 and absf(along) > 0.3 and out.length() > 0.04 and turn == 0) or locked:
				if out.length() < 0.02 or absf(along) < 0.1: break
				var angle := clampf(depth / (out.length() * along * maxf(lever, 0.35)), -0.6, 0.6)
				angle = clampf(_swing[i] + angle, -1.3, 1.3) - _swing[i]
				if absf(angle) < 0.01: break
				_swing[i] += angle
				_swivel(v, ua, fa, hand, angle)
			else:
				var push := n * (depth - MARGIN * 0.5) / maxf(lever, 0.5)
				var total: Vector3 = (_arm[i] as Vector3) + push
				total = total.limit_length(0.32)
				var step: Vector3 = total - (_arm[i] as Vector3)
				if step.length_squared() < 1e-7: break
				_arm[i] = total
				_ik(v, ua, fa, hand, v._p[hand] + step, clip.weapon)
	# the arms have just moved: a body lying down must not be left with a hand in the floor
	if v._ragdoll != null and v._ragdoll.mode != 0 and Core.toggles.get("anim_ragdoll", true):
		v._ragdoll.floor_ends(v)
		clear_weapons(v)
		v._hips = v._p[v._bone.hips]

func _solve_legs(v, fade: float, contact: bool, limb: String) -> void:
	for i in [1, 0]:
		var side: String = "R" if i else "L"
		var other: String = "L" if i else "R"
		var th: int = v._bone["thigh" + side]; var sh: int = v._bone["shin" + side]; var ft: int = v._bone["foot" + side]
		if not _touch.get(2 + i, false): _foot[i] *= fade; _knee[i] *= fade
		var planted: bool = v.planted[0 if i == 0 else 1]
		if planted: _foot[i] = Vector3.ZERO
		if absf(_knee[i]) > 0.002: _swivel(v, th, sh, ft, _knee[i])
		if (_foot[i] as Vector3).length_squared() > 1e-6: _ik(v, th, sh, ft, v._p[ft] + _foot[i], false)
		var locked: bool = planted or (contact and limb == "foot" + side)
		var others := [now(v, "hips"), now(v, "spine"), now(v, "chest"), now(v, "head")]
		if i == (0 if not (contact and limb == "footL") else 1):
			others += [now(v, "thigh" + other, 0.35), now(v, "shin" + other), now(v, "foot" + other)]
		for turn in 3:
			var hit := _worst([now(v, "shin" + side), now(v, "foot" + side)], others)
			if turn == 0: _touch[2 + i] = hit[0] > 0.001
			if hit[0] <= MARGIN: break
			var depth: float = hit[0]
			var n: Vector3 = hit[1]
			var axis: Vector3 = (v._p[ft] - v._p[th]).normalized()
			var out: Vector3 = v._p[sh] - v._p[th]
			out -= axis * out.dot(axis)
			var along := axis.cross(out.normalized()).dot(n)
			var lever: float = maxf(0.35, float(hit[2])) if hit[4] == "shin" + side else 0.35
			if locked or (turn == 0 and hit[4] == "shin" + side and hit[2] < 0.6 and absf(along) > 0.35):
				if out.length() < 0.02 or absf(along) < 0.12: break
				var angle := clampf(depth / (out.length() * along * (1.0 if hit[2] < 0.5 else 0.5)), -0.5, 0.5)
				angle = clampf(_knee[i] + angle, -0.9, 0.9) - _knee[i]
				if absf(angle) < 0.01: break
				_knee[i] += angle
				_swivel(v, th, sh, ft, angle)
			else:
				var total: Vector3 = ((_foot[i] as Vector3) + n * (depth - MARGIN * 0.5) / maxf(lever, 0.6)).limit_length(0.3)
				var step: Vector3 = total - (_foot[i] as Vector3)
				if step.length_squared() < 1e-7: break
				_foot[i] = total
				_ik(v, th, sh, ft, v._p[ft] + step, false)

func _solve_weapon(v, fade: float, locked: bool) -> void:
	var bones := {}
	for seg: Array in weapons(v): bones[seg[4]] = true
	for w: int in _turn.keys():
		if not bones.has(w): _turn.erase(w)
	if bones.is_empty(): return
	var solid := [now(v, "hips"), now(v, "spine"), now(v, "chest"), now(v, "head"), now(v, "thighL", 0.2), now(v, "thighR", 0.2)]
	for w: int in bones:
		var right: bool = w == v._bone.get("weaponR", -1)
		var turned: Vector3 = (_turn.get(w, Vector3.ZERO) as Vector3) * (1.0 if _touch.get(w + 10, false) else fade)
		_turn[w] = turned
		if turned.length() > 0.002: v._d[w] = Quaternion(turned.normalized(), turned.length()) * v._d[w]
		if locked and right: continue
		for turn in 3:
			var best := [0.0, Vector3.ZERO, 0.0]
			var at := Vector3.ZERO
			var segments := weapons(v)
			var second: Variant = v.second_grip() if right else null
			if second != null: segments.append([second, second, caps.handL.r, w])
			for seg: Array in segments:
				if seg.size() > 4 and seg[4] != w: continue
				for o: Array in solid:
					var r := overlap([seg[0], seg[1], seg[2], "weapon"], o)
					if r[0] > best[0]: best = r; at = (seg[0] as Vector3).lerp(seg[1], r[2])
			if turn == 0: _touch[w + 10] = best[0] > 0.001
			if best[0] <= MARGIN: break
			var lever: Vector3 = at - v._p[w]
			var axis := lever.cross(best[1])
			if turn == 2 or axis.length() < 0.01:
				# turning is not enough: the carrying hand moves out
				var side: int = 1 if right else 0
				var letter: String = "R" if right else "L"
				var total_arm: Vector3 = ((_arm[side] as Vector3) + (best[1] as Vector3) * float(best[0])).limit_length(0.3)
				var move: Vector3 = total_arm - (_arm[side] as Vector3)
				_arm[side] = total_arm
				var hand: int = v._bone["hand" + letter]
				_ik(v, v._bone["upperArm" + letter], v._bone["foreArm" + letter], hand, v._p[hand] + move, true)
				break
			var angle := clampf(float(best[0]) / maxf(lever.length(), 0.08), 0.0, 0.5)
			var total: Vector3 = ((_turn[w] as Vector3) + axis.normalized() * angle).limit_length(1.4)
			var step: Vector3 = total - (_turn[w] as Vector3)
			if step.length() < 0.005: break
			_turn[w] = total
			v._d[w] = Quaternion(step.normalized(), step.length()) * v._d[w]

## A body thrown about by the ragdoll carries its weapon into new places: turn it about the fist until it is outside the
## trunk again, and put the second hand back on the shaft. Keeps nothing from frame to frame.
func clear_weapons(v) -> void:
	if off: return
	var held := weapons(v)
	if held.is_empty(): return
	var solid := [now(v, "hips"), now(v, "spine"), now(v, "chest"), now(v, "head"), now(v, "thighL", 0.2), now(v, "thighR", 0.2)]
	for turn in 8:
		var best := [0.0, Vector3.ZERO, 0.0]
		var at := Vector3.ZERO
		var bone := -1
		for seg: Array in weapons(v):
			for o: Array in solid:
				var r := overlap([seg[0], seg[1], seg[2], "weapon"], o)
				if r[0] > best[0]: best = r; at = (seg[0] as Vector3).lerp(seg[1], r[2]); bone = seg[4]
		if best[0] <= MARGIN: break
		var lever: Vector3 = at - v._p[bone]
		var axis := lever.cross(best[1])
		if turn < 4 and axis.length() >= 0.01:
			v._d[bone] = Quaternion(axis.normalized(), clampf(float(best[0]) / maxf(lever.length(), 0.08), 0.0, 0.6)) * v._d[bone]
		else:          # turning is not enough (the fist itself lies against the body): the carrying hand moves out
			var s := "R" if bone == v._bone.get("weaponR", -1) else "L"
			var hand: int = v._bone["hand" + s]
			_ik(v, v._bone["upperArm" + s], v._bone["foreArm" + s], hand, v._p[hand] + (best[1] as Vector3) * float(best[0]), true)
	if v._grip_w > 0.5:
		var at: Variant = v.second_grip()
		if at != null: _ik(v, v._bone.upperArmL, v._bone.foreArmL, v._bone.handL, v._p[v._bone.handL] + ((at as Vector3) - v._p[v._bone.weaponL]), false)

# ---- moving limbs -----------------------------------------------------------------------------------------------------

## Turns the middle joint about the line from the root to the end: both stay where they are.
static func _swivel(v, upper: int, lower: int, end: int, angle: float) -> void:
	var axis: Vector3 = (v._p[end] - v._p[upper]).normalized()
	if axis.length_squared() < 0.5: return
	var q := Quaternion(axis, angle)
	v._d[upper] = q * v._d[upper]
	v._d[lower] = q * v._d[lower]
	v._p[lower] = v._p[upper] + q * (v._p[lower] - v._p[upper])

## +1 for a thigh (the knee points ahead in its frame), -1 for an upper arm.
static func knee_side(v, upper: int) -> float:
	return 1.0 if upper == v._leg[0][0] or upper == v._leg[1][0] else -1.0

## Two-bone IK towards a place for the end joint, the middle joint staying on its side; everything below rides along.
## keep: the end keeps its own orientation (a hand aiming a weapon).
static func _ik(v, upper: int, lower: int, end: int, want: Vector3, keep: bool) -> void:
	var s: Vector3 = v._p[upper]; var mid: Vector3 = v._p[lower]; var old: Vector3 = v._p[end]
	var l1 := s.distance_to(mid); var l2 := mid.distance_to(old)
	var to := want - s
	var d := clampf(to.length(), absf(l1 - l2) + 0.02, maxf((l1 + l2) * 0.993, s.distance_to(old)))
	var dir := to.normalized()
	var pole := mid - s
	pole -= dir * pole.dot(dir)
	# a nearly straight limb has no side of its own: the upper bone knows which way the joint closes (knee ahead, elbow behind)
	var hinge: Vector3 = v._d[upper] * Vector3(0, 0, knee_side(v, upper))
	pole += (hinge - dir * hinge.dot(dir)) * (l1 * (0.35 if knee_side(v, upper) > 0.0 else 0.12))
	if pole.length_squared() < 1e-8: return
	pole = pole.normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var knee := s + dir * x + pole * sqrt(maxf(0.0, l1 * l1 - x * x))
	var r1 := Quaternion((mid - s).normalized(), (knee - s).normalized())
	var r2 := Quaternion((r1 * (old - mid)).normalized(), (s + dir * d - knee).normalized())
	v._d[upper] = r1 * v._d[upper]
	v._d[lower] = r2 * r1 * v._d[lower]
	v._p[lower] = knee
	var here := s + dir * d
	var turn := Quaternion.IDENTITY if keep else r2 * r1
	v._d[end] = turn * v._d[end]
	v._p[end] = here
	var moved := { end: true }
	for b: int in v._base:
		var p: int = v._parent[b]
		if moved.has(p):
			v._d[b] = turn * v._d[b]
			v._p[b] = here + turn * (v._p[b] - old)
			moved[b] = true
