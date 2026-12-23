extends RefCounted
## Ribbon effects built on the CPU: branching lightning (re-seeded every two frames so it crackles on twos) and the
## sword-like arcs behind a striking limb or weapon.

const Kit := preload("kit.gd")
const N := 17            # 2^k + 1, for the midpoint displacement
const BN := 9
const MAX := 40
const BRANCHES := 3
const LIMBS := ["handL", "handR", "footL", "footR", "weaponTip"]
const PARENT := { handL = "elbowL", handR = "elbowR", footL = "kneeL", footR = "kneeR", weaponTip = "weapon" }
const ROOT := { handL = "shoulderL", handR = "shoulderR", footL = "hipL", footR = "hipR", weaponTip = "chest" }
const HIST := 14
const SUB := 4
const KEEP := 0.17          # seconds of swing the ribbon holds

class Bolt extends RefCounted:
	var on := false
	var a := Vector3.ZERO; var b := Vector3.ZERO
	var pts := PackedVector3Array()
	var br: Array[PackedVector3Array] = []
	var key := -1; var age := 0.0; var life := 0.1; var width := 0.05; var jitter := 0.18; var branches := 2
	var pal := 0; var seed := 0.0

class Limb extends RefCounted:
	var pts := PackedVector3Array()
	var age := PackedFloat32Array()
	var head := 0; var n := 0

var kit: Kit
var bolts: Array[Bolt] = []
var limbs: Array = []
var strike: Array = []
var _len := PackedFloat32Array()
var _serial := 0
var _time := 0.0

func _init(k: Kit) -> void:
	kit = k
	for i in MAX:
		var s := Bolt.new(); s.pts.resize(N)
		for j in BRANCHES:
			var p := PackedVector3Array(); p.resize(BN); s.br.append(p)
		bolts.append(s)
	for f in 2:
		var d := {}
		for name: String in LIMBS:
			var l := Limb.new(); l.pts.resize(HIST); l.age.resize(HIST); d[name] = l
		limbs.append(d)
		strike.append({ limb = "", t = 0.0, heavy = false })
	_len.resize(HIST)

func bolt(a: Vector3, b: Vector3, pal: int, width := 0.05, life := 0.1, branches := 1, jitter := 0.18) -> void:
	for s in bolts:
		if s.on: continue
		_serial += 1
		s.on = true; s.a = a; s.b = b; s.age = 0.0; s.key = -1; s.pal = pal; s.width = width; s.life = life; s.jitter = jitter
		s.branches = mini(BRANCHES, branches); s.seed = _serial
		return

func _fractal(pts: PackedVector3Array, n: int, jitter: float) -> PackedVector3Array:
	var len := pts[0].distance_to(pts[n - 1])
	var step := (n - 1) >> 1
	while step >= 1:
		var amp := len * jitter * pow(step / float(n - 1) * 2.0, 0.8)
		var i := step
		while i < n - 1:
			pts[i] = (pts[i - step] + pts[i + step]) * 0.5 + Vector3(randf() - 0.5, randf() - 0.5, (randf() - 0.5) * 0.6) * amp
			i += step * 2
		step >>= 1
	return pts

func _build(s: Bolt) -> void:
	# packed arrays are values: build a local copy and store it back
	var p := s.pts
	p[0] = s.a; p[N - 1] = s.b
	p = _fractal(p, N, s.jitter * 1.6)
	s.pts = p
	var len := s.a.distance_to(s.b)
	for j in s.branches:
		var br := s.br[j]; var at := 3 + randi() % (N - 10)
		br[0] = p[at]
		br[BN - 1] = p[at] + (s.b - s.a) * 0.28 + Vector3(randf() - 0.5, randf() - 0.5, (randf() - 0.5) * 0.5) * (len * 0.55)
		br = _fractal(br, BN, s.jitter * 1.8)
		s.br[j] = br

func update_bolts(dt: float) -> void:
	_time += dt
	var rb := kit.ribbons
	for s in bolts:
		if not s.on: continue
		var t := s.age / s.life
		if t >= 1.0: s.on = false; continue
		var key := int(_time * 26.0 + s.seed * 0.37)
		if key != s.key: s.key = key; _build(s)
		# thins and breaks rather than fading
		var w := s.width * (1.0 - t * t * 0.75) * (0.55 if (key + int(s.seed)) % 5 == 0 else 1.0)
		rb.begin(Kit.R_BOLT, s.pal, 1.0, s.seed)
		rb.line(kit.eye, s.pts, N, w * 0.5, w * 0.5, 1.0, 1.0)
		for j in s.branches:
			if fposmod(sin(float(key + j * 7) * 12.9898 + s.seed) * 43758.5, 1.0) > t: rb.line(kit.eye, s.br[j], BN, w * 0.55, w * 0.06)
		s.age += dt

# ---- limb arcs ------------------------------------------------------------------------------

func start(f: int, limb: String, kind: String) -> void:
	var key := limb
	if limb == "weapon": key = "weaponTip"
	if not PARENT.has(key): return
	strike[f].limb = key; strike[f].t = 0.2; strike[f].heavy = kind != "light"

func stop(f: int) -> void: strike[f].t = minf(strike[f].t, 0.1)

static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	return p1.cubic_interpolate(p2, p0, p3, t)

func update_trails(dt: float, views: Array) -> void:
	for f in 2:
		var v: Node3D = views[f]
		var frozen: bool = v.time_scale == 0.0
		var st: Dictionary = strike[f]
		if not frozen:
			for name: String in LIMBS:
				var l: Limb = limbs[f][name]
				var a: Vector3 = v.get_point(name)
				if name != "weaponTip": a += (a - (v.get_point(PARENT[name]) as Vector3)) * 0.28   # past the knuckles / the heel
				# while the strike is live the swing lingers, so the arc is still there on the contact frames
				var rate := 0.45 if st.limb == name and st.t > 0.05 else 1.0
				for i in HIST: l.age[i] += dt * rate
				# only real movement makes new samples: a limb that stops does not collapse its own arc
				if l.n == 0 or a.distance_squared_to(l.pts[l.head]) > 0.0016:
					l.head = (l.head + 1) % HIST; l.pts[l.head] = a; l.age[l.head] = 0.0; l.n = mini(HIST, l.n + 1)
		if st.limb == "": continue
		if not frozen: st.t -= dt
		if st.t <= 0.0: st.limb = ""; continue
		_draw(f, st, limbs[f][st.limb], v)

func _draw(f: int, st: Dictionary, l: Limb, v: Node3D) -> void:
	var count := 0
	while count < l.n and l.age[(l.head - count + HIST) % HIST] <= KEEP: count += 1
	if count < 2: return
	var root: Vector3 = v.get_point(ROOT[st.limb])
	var kick: bool = st.limb.begins_with("foot")
	var width: float = (0.66 if kick else 0.3 if st.limb == "weaponTip" else 0.44) * (1.35 if st.heavy else 1.0) * minf(1.0, st.t / 0.09)
	var rb := kit.ribbons
	rb.begin(Kit.R_TRAIL, int(st.get("pal", f)), 1.0, f * 0.37 + 0.11)
	_len[0] = 0.0
	for i in range(1, count): _len[i] = _len[i - 1] + l.pts[(l.head - i + HIST) % HIST].distance_to(l.pts[(l.head - i + 1 + HIST) % HIST])
	var total := maxf(1e-3, _len[count - 1])
	var prev := Vector3.ZERO
	var segs := (count - 1) * SUB
	for s in segs + 1:
		var i := mini(count - 2, s / SUB); var t := s / float(SUB) - i
		var p0 := l.pts[(l.head - maxi(0, i - 1) + HIST) % HIST]
		var p1 := l.pts[(l.head - i + HIST) % HIST]
		var p2 := l.pts[(l.head - mini(count - 1, i + 1) + HIST) % HIST]
		var p3 := l.pts[(l.head - mini(count - 1, i + 2) + HIST) % HIST]
		var p := _catmull(p0, p1, p2, p3, t)
		var q := _catmull(p0, p1, p2, p3, t + 0.08)
		# width runs across the motion in screen space, the razor edge on the far side from the joint
		var side := (q - p).cross(kit.eye - p).normalized()
		if side.dot(p - root) < 0.0: side = -side
		if s > 0 and side.dot(prev) < 0.0: side = -side          # a thrust has no far side: keep the orientation, never twist
		prev = side
		var u := (_len[i] + (_len[i + 1] - _len[i]) * t) / total
		var taper := minf(1.0, u * 5.0 + 0.08) * (1.0 - u * 0.55)
		rb.edge(p - side * (width * 0.75 * taper), p + side * (width * 0.40 * taper), u)

func clear() -> void:
	for s in bolts: s.on = false
	for f in 2:
		strike[f].limb = ""; strike[f].t = 0.0
		for name: String in LIMBS: limbs[f][name].n = 0
