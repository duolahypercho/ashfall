extends RefCounted
## One stage's breakable things. Every shape is cut into pieces once, at load. A whole thing is one MultiMesh instance; from the
## first real damage on, its pieces take its place (held still, with cracks), and at the break the loose ones become small
## rigid bodies on the CPU until they come to rest. Nothing is created after load.

const G := preload("geom.gd")
const Cut := preload("cut.gd")
const STEP := 1.0 / 60.0
const GRAVITY := 9.8
const NONE := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3(0, -50, 0))

class Piece extends RefCounted:
	var def: Dictionary          # the shared cut piece
	var state := 0               # 0 held in place, 1 moving, 2 at rest
	var p := Vector3.ZERO        # world position of its centre
	var q := Quaternion.IDENTITY
	var v := Vector3.ZERO
	var w := Vector3.ZERO
	var calm := 0
	var age := 0.0
	var thud := 0.0

class Thing extends RefCounted:
	var name := ""
	var kind := ""               # lantern block pillar drum monolith torii rock crystal
	var slot := 0
	var xf: Transform3D
	var scale := Vector3.ONE
	var inst: Dictionary
	var damage := 0.0
	var level := 0
	var lo := Vector3.ZERO       # world bounds while whole
	var hi := Vector3.ZERO
	var pieces: Array[Piece] = []
	var proxies: Array[Dictionary] = []
	var removed := false         # its proxies are gone
	var rubble: Dictionary = {}
	var light: Variant = null
	var burning := 0.0
	var hover := 0.0             # hanging things bob around their place until hit

var things: Array[Thing] = []
var ground := Callable()         # (x, z) -> height, or far below where there is no floor
var awake := 0
var active := true
var _types := {}                 # name -> { pieces, whole: set, sets: [set per piece], things: [] }
var _land_budget := 0
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _rubble_due: Array[Thing] = []

static var _cuts := {}           # name -> piece definitions, shared by both stages

# ---- cutting ----------------------------------------------------------------------------------------

static func kind_of(name: String) -> String:
	for k: String in ["lantern", "block", "pillar", "drum", "monolith", "torii", "rock", "stone", "crystal"]:
		if name.begins_with(k): return "rock" if k == "stone" else k
	return "rock"

static func _plane(n: Vector3, at: Vector3) -> Plane: return Plane(n.normalized(), at)

## A piece: its mesh in the thing's own space (so texture and place match the whole), centre, contact points, release level.
static func _piece(m: G.Msh, level := 2, o := {}) -> Dictionary:
	var lo := Vector3.ONE * 1e9; var hi := -lo
	for v in m.p: lo = lo.min(v); hi = hi.max(v)
	var c := (lo + hi) / 2.0
	var pts := PackedVector3Array()
	for dx: int in [-1, 0, 1]:
		for dy: int in [-1, 0, 1]:
			for dz: int in [-1, 0, 1]:
				var d := Vector3(dx, dy, dz)
				if d == Vector3.ZERO or (absi(dx) + absi(dy) + absi(dz)) == 2: continue
				var best := c; var score := -1e9
				for v in m.p:
					var s := v.dot(d)
					if s > score: score = s; best = v
				if not pts.has(best): pts.append(best)
	var radius := 0.0
	for v in m.p: radius = maxf(radius, v.length())
	var d := { mesh = G.finish(m).mesh, c = c, half = (hi - lo) / 2.0, pts = pts, radius = radius, level = level, fixed = false, hide = false, shadow = ((hi - lo) / 2.0).length() > 0.3 }
	d.merge(o, true)
	return d

static func _define(name: String, data: Dictionary) -> Array:
	if _cuts.has(name): return _cuts[name]
	var out := []
	var src: G.Msh = data.src
	var parts: Dictionary = data.parts
	match kind_of(name):
		"lantern":
			var post: Array = Cut.split(parts.post, _plane(Vector3(0.3, 1, 0.2), Vector3(0, 0.66, 0)), 0.03)
			var roof: Array = Cut.split(parts.roof, _plane(Vector3(1, 0.15, 0.35), Vector3(0.03, 1.83, 0)), 0.04)
			out = [_piece(parts.base, 9, { fixed = true }), _piece(post[0], 9, { fixed = true }), _piece(post[1]), _piece(parts.table),
				_piece(parts.sticksL, 2, { shadow = false }), _piece(parts.sticksR, 2, { shadow = false }), _piece(parts.flame, 2, { hide = true }), _piece(parts.lid, 2, { top = true }),
				_piece(roof[0], 2, { top = true }), _piece(roof[1], 2, { top = true }), _piece(parts.knob, 2, { top = true })]
		"block":
			var n := int(name.substr(5))
			var a: Array = Cut.split(src, _plane(Vector3(1, 0.35 - n * 0.22, 0.15 * (n - 1)), Vector3(-0.18 + 0.09 * n, 0, 0)), 0.07)
			if n % 2 == 1:
				var b: Array = Cut.split(a[1], _plane(Vector3(1, -0.4, 0.5), Vector3(0.28, 0, 0)), 0.06)
				out = [_piece(a[0]), _piece(b[0]), _piece(b[1])]
			else: out = [_piece(a[0]), _piece(a[1])]
		"pillar":
			var a: Array = Cut.split(src, _plane(Vector3(0.45, 1, 0.2), Vector3(0, 1.25, 0)), 0.14)
			var b: Array = Cut.split(a[1], _plane(Vector3(-0.3, 1, 0.35), Vector3(0, 2.35, 0)), 0.12)
			out = [_piece(a[0], 9, { fixed = true }), _piece(b[0]), _piece(b[1])]
		"drum":
			var a: Array = Cut.split(src, _plane(Vector3(0.35, 1, 0.15), Vector3(0, 0.66, 0)), 0.12)
			out = [_piece(a[0]), _piece(a[1])]
		"monolith":
			var a: Array = Cut.split(parts.body, _plane(Vector3(0.55, 1, 0.12), Vector3(0, 1.9, 0)), 0.16)
			var b: Array = Cut.split(a[1], _plane(Vector3(-0.35, 1, -0.2), Vector3(0, 3.45, 0)), 0.15)
			out = [_piece(a[0], 9, { fixed = true }), _piece(b[0]), _piece(b[1]), _piece(parts.rope, 1, { soft = true, shadow = false }), _piece(parts.papers, 1, { paper = true, shadow = false })]
		"torii":
			out = [_piece(parts.post0, 9, { fixed = true }), _piece(parts.post1, 9, { fixed = true }), _piece(parts.foot0, 9, { fixed = true }), _piece(parts.foot1, 9, { fixed = true })]
			for key: String in ["kasagi", "cap"]:
				var a: Array = Cut.split(parts[key], _plane(Vector3(1, 0.25, 0), Vector3(-1.5, 9.4, 0)), 0.18)
				var b: Array = Cut.split(a[1], _plane(Vector3(1, -0.3, 0.1), Vector3(1.6, 9.4, 0)), 0.18)
				out.append_array([_piece(a[0], 3), _piece(b[0], 3), _piece(b[1], 2)])
			var nuki: Array = Cut.split(parts.nuki, _plane(Vector3(1, 0.4, 0), Vector3(0.6, 7.35, 0)), 0.09)
			out.append_array([_piece(nuki[0], 3), _piece(nuki[1], 2), _piece(parts.hub, 3), _piece(parts.rope, 2, { soft = true, shadow = false }), _piece(parts.papers, 2, { paper = true, shadow = false })])
		"crystal":
			var a: Array = Cut.split(src, _plane(Vector3(0.3, 1, 0.1), Vector3(0, 0.55, 0)), 0.04)
			var b: Array = Cut.split(a[1], _plane(Vector3(-0.45, 1, 0.3), Vector3(0, 1.3, 0)), 0.04)
			out = [_piece(a[0], 9, { fixed = true }), _piece(b[0]), _piece(b[1])]
		_:
			var a: Array = Cut.split(src, _plane(Vector3(0.25, 1, -0.2), Vector3(0, 0.12, 0)), 0.11)
			out = [_piece(a[0], 9, { fixed = true }), _piece(a[1])]
	_cuts[name] = out
	return out

# ---- building ---------------------------------------------------------------------------------------

## meshes: layout entries by name. list: [{ name, inst }] with inst = { xform layer paint ground seed tint }.
## mats: name of a material slot -> ShaderMaterial, pick(name) says which slot a mesh uses.
func build(meshes: Dictionary, list: Array, parent: Node3D, pick: Callable) -> void:
	_rng.seed = 991
	var by_name := {}
	for e: Dictionary in list: by_name.get_or_add(e.name, []).append(e)
	for name: String in by_name:
		var data: Dictionary = meshes[name]
		var defs := _define(name, data)
		var n: int = by_name[name].size()
		var mid := Vector3.ZERO
		for e: Dictionary in by_name[name]: mid += e.inst.xform.origin / n
		var spread := 0.0
		for e: Dictionary in by_name[name]: spread = maxf(spread, mid.distance_to(e.inst.xform.origin) + data.radius * _max_scale(e.inst.xform.basis))
		var T := { sets = [], things = [], whole = null }
		T.whole = _make_set(data.mesh, data.radius, n, name, mid, spread + 1.0, parent, pick.call(name), true)
		for i in defs.size(): T.sets.append(_make_set(defs[i].mesh, defs[i].radius, n, "%s#%d" % [name, i], mid, spread + 9.0, parent, pick.call(name), defs[i].shadow))
		_types[name] = T
		for slot in n:
			var e: Dictionary = by_name[name][slot]
			var t := Thing.new()
			t.name = name; t.kind = kind_of(name); t.slot = slot; t.inst = e.inst; t.xf = e.inst.xform; t.scale = t.xf.basis.get_scale()
			t.hover = e.inst.get("hover", 0.0)
			var bb: AABB = t.xf * (data.mesh as Mesh).get_aabb()
			t.lo = bb.position; t.hi = bb.end
			for d: Dictionary in defs:
				var pc := Piece.new(); pc.def = d; t.pieces.append(pc)
			var albedo: Vector3 = Vector3(0.2, 0.075, 0.05) if e.inst.paint > 0.5 else Palette.SOIL.rock * e.inst.tint * 0.85
			if t.kind == "crystal": albedo = Vector3(0.02, 0.02, 0.03)
			if t.lo.length() < 60.0:
				for pr: Array in data.proxy:
					t.proxies.append({ shape = pr[0], xform = t.xf * Transform3D(Basis.from_scale(pr[2]), pr[1]), albedo = albedo, emissive = Vector3.ZERO })
			if t.kind == "lantern" and e.inst.get("lit", true):
				t.proxies.append({ shape = "ellipsoid", xform = t.xf * Transform3D(Basis.from_scale(Vector3.ONE * 0.2), Vector3(0, 1.4, 0)), albedo = Vector3.ZERO, emissive = Vector3(4, 1.5, 0.35) })
			T.things.append(t)
			things.append(t)
			_show_whole(t)
	_visibility()

func _make_set(mesh: Mesh, mradius: float, n: int, label: String, mid: Vector3, spread: float, parent: Node3D, mat: ShaderMaterial, shadow: bool) -> Dictionary:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true
	mm.mesh = mesh; mm.instance_count = n
	# pieces fly far from their start: a fixed generous box keeps them from being culled
	mm.custom_aabb = AABB(mid - Vector3.ONE * (spread + 3.0), Vector3.ONE * (spread + 3.0) * 2.0)
	for i in n: mm.set_instance_transform(i, NONE)
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.name = label.replace("#", "_")
	parent.add_child(mi)
	var caster := {}
	var buf := RID()
	if shadow:
		caster = { name = "arena." + label, mesh = mesh, surface = 0, center = mid, radius = spread, dynamic = false, visible = false }
		if n == 1: caster.merge({ xform = NONE, radius = mradius })
		else:
			var rows := PackedFloat32Array(); rows.resize(n * 12)
			buf = Core.gpu.buffer("arena rows " + label, rows)
			caster.merge({ instances = buf, count = n, instance_radius = mradius, xform = Transform3D.IDENTITY, stamp = 0 })      # stamp: tells the shadow map that rows changed
		Core.casters.add(caster)
	return { mm = mm, node = mi, caster = caster, buf = buf, n = n }

static func _max_scale(b: Basis) -> float:
	var s := b.get_scale().abs()
	return maxf(s.x, maxf(s.y, s.z))

# ---- placing ----------------------------------------------------------------------------------------

func _put(s: Dictionary, slot: int, x: Transform3D) -> void:
	s.mm.set_instance_transform(slot, x)
	if s.caster.is_empty(): return
	if s.n == 1:
		s.caster.xform = x
		# a single caster is culled by its own sphere, so it moves along
		var m: Mesh = s.mm.mesh
		var box := x * m.get_aabb()
		s.caster.center = box.get_center(); s.caster.radius = maxf(0.05, box.size.length() * 0.5)
	else:
		var b := x.basis; var o := x.origin
		Core.gpu.write(s.buf, PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]), slot * 48)
		s.caster.stamp += 1

func _data(s: Dictionary, t: Thing) -> void:
	var dmg := clampf(t.damage / _thresholds(t.kind)[0], 0.0, 2.0) if t.level > 0 else 0.0
	var i := t.inst
	s.mm.set_instance_color(t.slot, Color(i.tint.x, i.tint.y, i.tint.z, (t.hi - t.lo).length() * 0.5))
	s.mm.set_instance_custom_data(t.slot, Color(i.layer + minf(0.95, dmg * 0.45), i.paint + t.burning * 2.0, i.ground, i.seed))

func _piece_xf(t: Thing, pc: Piece) -> Transform3D:
	var b := Basis(pc.q) * Basis.from_scale(t.scale)
	return Transform3D(b, pc.p - b * (pc.def.c as Vector3))

func _hold(t: Thing, pc: Piece) -> void:
	pc.state = 0; pc.v = Vector3.ZERO; pc.w = Vector3.ZERO; pc.calm = 0; pc.age = 0.0
	pc.q = t.xf.basis.orthonormalized().get_rotation_quaternion()
	pc.p = t.xf * (pc.def.c as Vector3)

func _show_whole(t: Thing) -> void:
	var T: Dictionary = _types[t.name]
	_put(T.whole, t.slot, t.xf)
	_data(T.whole, t)
	for i in t.pieces.size():
		_hold(t, t.pieces[i])
		_put(T.sets[i], t.slot, NONE)

func _show_pieces(t: Thing) -> void:
	var T: Dictionary = _types[t.name]
	_put(T.whole, t.slot, NONE)
	for i in t.pieces.size():
		var pc := t.pieces[i]
		var gone: bool = pc.def.hide and t.level >= 2
		_put(T.sets[i], t.slot, NONE if gone else _piece_xf(t, pc))
		_data(T.sets[i], t)

func _shown(s: Dictionary, on: bool) -> void:
	s.node.visible = on
	if not s.caster.is_empty(): s.caster.visible = on and active

## The whole stage appears or disappears (the nodes follow their parent, the shadow casters are told here).
func set_active(on: bool) -> void:
	active = on
	_visibility()

func _visibility() -> void:
	for name: String in _types:
		var T: Dictionary = _types[name]
		var whole := false; var broken := false
		for t: Thing in T.things:
			if t.level == 0: whole = true
			else: broken = true
		_shown(T.whole, whole)
		for s: Dictionary in T.sets: _shown(s, broken)

# ---- damage -----------------------------------------------------------------------------------------

static func _thresholds(kind: String) -> Array:
	match kind:
		"torii": return [0.25, 0.9, 1.7]
		"monolith": return [0.3, 1.0]
		"rock": return [0.35, 0.95]
		"crystal": return [0.15, 0.45]
	return [0.22, 0.7]

## Distance from a point to a thing's bounds.
func distance(t: Thing, p: Vector3) -> float: return p.distance_to(p.clamp(t.lo, t.hi))

## strength: what the blow delivers right at the thing. Returns true when the thing reacted.
func hurt(t: Thing, strength: float, from: Vector3, dir: Vector3, power: float) -> bool:
	if strength <= 0.03: return false
	var was := t.level
	t.damage += strength
	var th := _thresholds(t.kind)
	var level := 0
	for k: float in th:
		if t.damage >= k: level += 1
	t.level = maxi(t.level, level)
	if t.level == 0: return false
	if was == 0:
		_crack(t)
		_show_pieces(t)
		_visibility()
	else:
		_show_pieces(t)
	if t.level >= 2: _release(t, from, dir, power)
	elif t.level >= 1: _release(t, from, dir, power * 0.6)        # ropes and papers go first
	if t.level != was:
		var mid := (t.lo + t.hi) / 2.0
		Core.events.emit("world:break", { kind = t.kind, pos = mid, size = (t.hi - t.lo).length() * 0.5, dir = dir, power = power })
		Core.casters.invalidate(mid, (t.hi - t.lo).length() * 0.6 + 0.3)
	return true

# the state between whole and broken: blocks slide out of true, a lantern's roof tips
func _crack(t: Thing) -> void:
	if t.level >= 2: return
	if t.kind == "block":
		var yaw := Quaternion(Vector3.UP, _rng.randf_range(0.08, 0.2) * (1.0 if _rng.randf() < 0.5 else -1.0))
		var shift := Vector3(_rng.randf_range(-0.07, 0.07), 0, _rng.randf_range(-0.07, 0.07))
		var mid := (t.lo + t.hi) / 2.0
		for pc in t.pieces:
			pc.p = mid + yaw * (pc.p - mid) + shift
			pc.q = yaw * pc.q
	elif t.kind == "lantern":
		var tip := Quaternion(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), 0.17)
		var pivot := t.xf * Vector3(0, 1.6, 0)
		for pc in t.pieces:
			if pc.def.get("top", false):
				pc.p = pivot + tip * (pc.p - pivot)
				pc.q = tip * pc.q

func _release(t: Thing, from: Vector3, dir: Vector3, power: float) -> void:
	var T: Dictionary = _types[t.name]
	var d := dir.normalized() if dir.length_squared() > 1e-4 else Vector3.ZERO
	var fresh := false
	for i in t.pieces.size():
		var pc := t.pieces[i]
		var def := pc.def
		if def.fixed or t.level < def.level: continue
		if def.hide:
			_put(T.sets[i], t.slot, NONE)
			continue
		var away := pc.p - from
		away.y *= 0.3
		away = away.normalized() if away.length_squared() > 1e-4 else d
		var kick := 0.6 + power * _rng.randf_range(1.6, 3.4)
		if pc.state != 0: kick *= 0.55
		else: fresh = true
		var height := maxf(0.0, pc.p.y - t.lo.y)
		pc.v += (d * 0.8 + away * 0.55) * kick + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.4, 1.6) * power + height * 0.12, _rng.randf_range(-0.5, 0.5))
		if def.get("paper", false): pc.v = away * 1.5 + Vector3(_rng.randf_range(-1, 1), 2.6, _rng.randf_range(-1, 1))
		# topple away from the blow, then tumble
		pc.w += Vector3.UP.cross(d + away * 0.5) * kick * 0.6 + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * power * 2.0
		if pc.state != 1: awake += 1
		pc.state = 1; pc.calm = 0; pc.age = 0.0
	if t.level >= 2 and fresh:
		if t.light != null: t.light.remove(); t.light = null
		if not t.removed:
			t.removed = true
			for p in t.proxies: Core.proxies.remove(p)
		if not t.rubble.is_empty(): Core.proxies.remove(t.rubble); t.rubble = {}

# ---- simulation -------------------------------------------------------------------------------------

func step(dt: float) -> void:
	_time += dt
	_land_budget = 3
	if awake == 0:
		return
	var n := clampi(ceili(dt / STEP), 0, 4)
	var h := dt / maxf(1.0, n)
	for t in things:
		if t.level == 0: continue
		var moved := false
		var T: Dictionary = _types[t.name]
		var still := true
		for i in t.pieces.size():
			var pc := t.pieces[i]
			if pc.state != 1: continue
			for k in n:
				_integrate(t, pc, h)
				if pc.state != 1: break
			_put(T.sets[i], t.slot, _piece_xf(t, pc))
			moved = true
			if pc.state == 1: still = false
		if moved and still: _rubble_due.append(t)
	# one rubble proxy per settled thing, at most one rebake of the light volume per frame
	for t in _rubble_due: _add_rubble(t)
	_rubble_due.clear()

func _integrate(t: Thing, pc: Piece, h: float) -> void:
	var def := pc.def
	var R := Basis(pc.q)
	var half: Vector3 = (def.half as Vector3) * t.scale
	var soft: bool = def.get("paper", false) or def.get("soft", false)
	var drag := 3.5 if def.get("paper", false) else (0.6 if soft else 0.05)
	pc.v.y -= GRAVITY * h * (0.35 if def.get("paper", false) else 1.0)
	pc.v -= pc.v * drag * h
	# nothing bulky may end up lying in the fight lane
	var bulky := maxf(half.x, maxf(half.y, half.z)) > 0.18
	if bulky and absf(pc.p.x) < 13.0 and absf(pc.p.z) < 1.7:
		var side := 1.0 if pc.p.z > 0.4 else -1.0
		pc.v.z += side * 9.0 * h
	pc.p += pc.v * h
	var wl := pc.w.length()
	if wl > 1e-4: pc.q = (Quaternion(pc.w / wl, wl * h) * pc.q).normalized()
	var inv_i := 2.5 / maxf(0.02, half.length_squared() * 0.45)
	var deep := 0.0
	var contacts := 0
	var hit := 0.0
	# one look at the ground under the piece (asking per contact point cost more than the rest of the step)
	var floor_y: float = ground.call(pc.p.x, pc.p.z)
	var near: bool = pc.p.y - floor_y < half.x + half.y + half.z
	for pt: Vector3 in (def.pts if near else PackedVector3Array()):
		var r: Vector3 = R * ((pt - (def.c as Vector3)) * t.scale)
		var at := pc.p + r
		var pen := floor_y - at.y
		if pen <= 0.0: continue
		deep = maxf(deep, pen)
		contacts += 1
		var vc := pc.v + pc.w.cross(r)
		if vc.y >= 0.0: continue
		var rn := r.cross(Vector3.UP)
		var j := -(1.0 + (0.22 if vc.y < -1.0 else 0.0)) * vc.y / (1.0 + inv_i * rn.length_squared())
		hit = maxf(hit, -vc.y)
		pc.v.y += j
		pc.w += rn * j * inv_i
		var vt := Vector3(vc.x, 0, vc.z)
		var s := vt.length()
		if s > 1e-4:
			var tv := vt / s
			var rt := r.cross(tv)
			var jt := minf(j * 0.7, s / (1.0 + inv_i * rt.length_squared()))
			pc.v -= tv * jt
			pc.w -= rt * jt * inv_i
	pc.p.y += deep * 0.8
	pc.age += h
	if contacts:
		pc.w -= pc.w * (6.0 if soft else 1.2) * h
		pc.v.x -= pc.v.x * 1.5 * h; pc.v.z -= pc.v.z * 1.5 * h
	if hit > 2.0 and _land_budget > 0 and _time - pc.thud > 0.35:
		_land_budget -= 1; pc.thud = _time
		Core.events.emit("world:land", { kind = t.kind, pos = Vector3(pc.p.x, floor_y, pc.p.z), size = half.length(), speed = hit })
	var quiet := contacts > 0 and pc.v.length_squared() < 0.09 and pc.w.length_squared() < 0.36
	pc.calm = pc.calm + 1 if quiet else 0
	if pc.calm > 12 or pc.age > 7.0 or pc.p.y < -30.0:
		pc.state = 2; pc.v = Vector3.ZERO; pc.w = Vector3.ZERO
		awake -= 1

func _add_rubble(t: Thing) -> void:
	if not t.removed: return
	var lo := Vector3.ONE * 1e9; var hi := -lo
	var n := 0
	for pc in t.pieces:
		if pc.state != 2 or pc.p.y < -5.0 or pc.def.get("paper", false): continue
		lo = lo.min(pc.p); hi = hi.max(pc.p); n += 1
	var fixed := false
	for pc in t.pieces:
		if pc.def.fixed: fixed = true; lo = lo.min(pc.p - Vector3.ONE * 0.2); hi = hi.max(pc.p + Vector3.ONE * 0.2)
	if n == 0 and not fixed: return
	if not t.rubble.is_empty(): Core.proxies.remove(t.rubble)
	var half := ((hi - lo) / 2.0).clamp(Vector3(0.15, 0.1, 0.15), Vector3(1.2, 1.2, 1.2)) * Vector3(0.8, 1.0, 0.8)
	t.rubble = { shape = "ellipsoid", xform = Transform3D(Basis.from_scale(half), (lo + hi) / 2.0), albedo = Palette.SOIL.rock * t.inst.tint * 0.85, emissive = Vector3.ZERO }
	Core.proxies.add(t.rubble)

## Hanging things bob and turn slowly until something hits them.
func hover(time: float) -> void:
	for t in things:
		if t.hover <= 0.0 or t.level != 0: continue
		var home: Transform3D = t.inst.xform
		var a: float = t.inst.seed * 40.0
		t.xf = Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), time * 0.13 + a) * home.basis, home.origin + Vector3(0, sin(time * 0.5 + a) * t.hover, 0))
		t.lo = t.xf.origin - Vector3.ONE * 0.8; t.hi = t.xf.origin + Vector3.ONE * 0.8
		var T: Dictionary = _types[t.name]
		_put(T.whole, t.slot, t.xf)

## Burns or smoulders: the shader lights embers on it.
func ignite(t: Thing, amount := 1.0) -> void:
	if t.burning >= amount: return
	t.burning = amount
	if t.level == 0: _data(_types[t.name].whole, t)
	else: _show_pieces(t)

## Lights and proxies of the whole things (also called again after a reset).
func restore_extras() -> void:
	for t in things:
		if not t.rubble.is_empty() and not Core.proxies.list.has(t.rubble): Core.proxies.add(t.rubble)
		if t.removed or t.proxies.is_empty(): continue
		for p in t.proxies:
			if not Core.proxies.list.has(p): Core.proxies.add(p)

func light_up() -> void:
	for t in things:
		if t.kind == "lantern" and t.level < 2 and t.inst.get("lit", true) and t.light == null and absf(t.xf.origin.x) < 22.0 and t.xf.origin.z > -20.0:
			t.light = Core.lights.add({ pos = t.xf * Vector3(0, 1.42, 0), color = Vector3(1.0, 0.5, 0.18), intensity = 2.4, reach = 4.5, size = 0.16, flicker = 0.22 })

func drop_extras() -> void:
	for t in things:
		if t.light != null: t.light.remove(); t.light = null
		for p in t.proxies: Core.proxies.remove(p)
		if not t.rubble.is_empty(): Core.proxies.remove(t.rubble)

func reset() -> void:
	awake = 0
	for t in things:
		if t.light != null: t.light.remove(); t.light = null
		if not t.rubble.is_empty(): Core.proxies.remove(t.rubble); t.rubble = {}
		var changed := t.level > 0 or t.damage > 0.0 or t.burning > 0.0
		t.damage = 0.0; t.level = 0; t.burning = 0.0; t.removed = false
		if changed:
			t.xf = t.inst.xform
			_show_whole(t)
			Core.casters.invalidate((t.lo + t.hi) / 2.0, (t.hi - t.lo).length() * 0.6 + 4.0)
	_visibility()

func count_broken() -> int:
	var n := 0
	for t in things:
		if t.level >= 2: n += 1
	return n
