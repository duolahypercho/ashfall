extends RefCounted
## Layered blending (DESIGN_ANIMATION.md section 3): the legs may go on stepping under another clip's upper body, and a blow
## adds a flinch on top of whatever is playing. Soft masks, one weight per bone; the upper body keeps pointing where its own
## clip pointed it while the hips turn under it.

const LEGS := ["thighL", "shinL", "footL", "toeL", "thighR", "shinR", "footR", "toeR"]
## bone -> share of a flinch
const UPPER := { spine = 0.7, chest = 1.0, neck = 0.8, head = 1.0, clavicleL = 0.6, clavicleR = 0.6, upperArmL = 0.5, upperArmR = 0.5, foreArmL = 0.35, foreArmR = 0.35 }
## clips whose arms go on while the feet still carry the body
const WALKABLE := ["block", "charge", "taunt", "fireball", "beamCharge", "ultCharge"]

var legs := 0.0                         # weight of the walking legs under the current clip
var _u := 0.0                           # their own cycle
var _src := ""                          # walkF / walkB / run
var _q: Array[Quaternion] = []
var _flinch := 0.0                      # seconds since the blow, < 0 none
var _power := 0.0
var _side := 0.0
var _delta := {}                        # "hitHigh" -> Array[Quaternion]: peak of that reaction over the stance
var _kind := "hitHigh"

func setup(v) -> void:
	_q.resize(v._n)
	_delta.clear()
	var idle = v._lib.find(v.id, "idle")
	if idle == null: return
	var ref: Array[Quaternion] = []; ref.resize(v._n)
	v._sample_clip(idle, 0.0, ref)
	for name: String in ["hitHigh", "hitLow"]:
		var c = v._lib.find(v.id, name)
		if c == null: continue
		var peak: Array[Quaternion] = []; peak.resize(v._n)
		v._sample_clip(c, minf(c.dur, 0.08), peak)
		var out: Array[Quaternion] = []; out.resize(v._n); out.fill(Quaternion.IDENTITY)
		for b in v._base: out[b] = (peak[b] * ref[b].inverse()).normalized()
		_delta[name] = out
	reset()

func reset() -> void:
	legs = 0.0; _src = ""; _flinch = -1.0

## A blow landed. point and dir are in the world.
func hit(v, point: Vector3, dir: Vector3, power: float) -> void:
	_flinch = 0.0; _power = clampf(power, 0.15, 1.0)
	_side = clampf(-dir.z + (0.35 if v.index else -0.35), -1.0, 1.0)
	_kind = "hitLow" if point.y - v.global_position.y < v.HEIGHTS.get(v.id, 1.8) * 0.5 else "hitHigh"

## After the clip and its transition, before breath and feet. Writes v._a, v._hips; returns the floor contact of the legs
## that are actually walking, or -1 to leave the clip's own.
func apply(v, dt: float) -> int:
	var clip = v._clip
	var vx: float = v._vx * v.facing / v._scale
	var moving: bool = absf(vx) > 0.25 and v._grounded and v.global_position.y < 0.05 and clip.cycle <= 0.0
	var name: String = v._clip_name
	var strike: bool = clip.strike > 0.0 and clip.limb != null and not (clip.limb as String).begins_with("foot") and str(clip.limb) != "body"
	var goal := 0.0
	if moving and (strike or name in WALKABLE):
		goal = smoothstep(0.25, 1.4, absf(vx))
		# an attack takes its own legs back for the blow itself
		if strike and v._ct > clip.strike * 0.55: goal *= clampf((clip.strike - v._ct) / maxf(0.01, clip.strike * 0.45), 0.0, 1.0)
	legs += clampf(goal - legs, -dt * 6.0, dt * 10.0)
	var contact := -1
	if legs > 0.001:
		var want := "run" if absf(vx) > 5.0 else ("walkF" if vx >= 0.0 else "walkB")
		var walk = v._lib.find(v.id, want)
		if walk != null and walk.cycle > 0.0:
			if _src == "": _u = 0.02 if want != "walkB" else 0.3
			_src = want
			var speed: float = absf(vx) if absf(vx) > 0.25 else walk.speed * 0.3
			_u = fposmod(_u + speed * (-1.0 if want == "walkB" else 1.0) * dt / (walk.cycle * v._hip_ratio), 1.0)
			var h: Vector3 = v._sample_clip(walk, _u * walk.dur, _q)
			_blend_legs(v, h, legs)
			if legs > 0.5 and not walk.contact.is_empty(): contact = walk.contact[clampi(int(_u * walk.dur * 60.0), 0, walk.contact.size() - 1)]
	else: _src = ""
	_add_flinch(v, dt)
	return contact

## The legs and hips of the walk in _q under the current upper body, which keeps its orientation.
func _blend_legs(v, walk_hips: Vector3, w: float) -> void:
	var a: Array[Quaternion] = v._a
	var hips: int = v._bone.hips; var spine: int = v._bone.spine
	var trunk := a[hips] * a[spine]                 # where the upper clip has the lower back
	a[hips] = a[hips].slerp(_q[hips], w)
	a[spine] = (a[hips].inverse() * trunk).normalized()
	for n: String in LEGS:
		var b: int = v._bone[n]
		a[b] = a[b].slerp(_q[b], w)
	v._hips = (v._hips as Vector3).lerp(walk_hips, w)

func _add_flinch(v, dt: float) -> void:
	if _flinch < 0.0: return
	_flinch += dt
	var t := _flinch
	var env := smoothstep(0.0, 0.05, t) * exp(-maxf(0.0, t - 0.05) * 9.0)
	if t > 0.6: _flinch = -1.0; return
	# a reaction clip already is the flinch
	if v._clip.expr == "hurt" or not _delta.has(_kind): return
	var k := env * _power * 1.1
	var d: Array[Quaternion] = _delta[_kind]
	var a: Array[Quaternion] = v._a
	for n: String in UPPER:
		var b: int = v._bone.get(n, -1)
		if b < 0: continue
		var share: float = UPPER[n]
		a[b] = Quaternion.IDENTITY.slerp(d[b], minf(1.0, k * share)) * a[b]
	var chest: int = v._bone.chest
	a[chest] = Quaternion(Vector3.UP, _side * 0.22 * k) * a[chest]
	v._hips.z -= 0.03 * k
