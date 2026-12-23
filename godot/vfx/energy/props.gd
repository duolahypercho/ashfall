extends RefCounted
## The real objects (fighters/weapons, through Core.mod.fighters.prop): thrown things, GOZAN's wall, JACKPOT's machine and desk.
## Everything is built once and reused. These are objects of the game, not energy, so they follow it even with `energy` off.
## Without the fighters module (stand-ins) `has()` is false and the drawn shapes stay.

## pool sizes: coin rain is eight coins on top of the flicks, a feather shot is three blades
const POOL := { spear = 3, boulder = 3, coin = 16, feather_blade = 15, jade_orb = 5, stone_wall = 5, slot_machine = 2, desk = 2, rocket = 3, jian = 13 }
const CHUNKS := 18
const KIND := { spear = "spear", boulder = "boulder", coin = "coin", feather = "feather_blade", jade = "jade_orb", rocket = "rocket" }
const CASINGS := 28
const CHIPS := 28
const KEYS := 36
const WALL_YAW := 1.0          # the slab is 0.5 along the fight line: turned, and drawn 1.2 times longer, its flank is 1.6 m wide on screen: a wall, not a post. The rules keep their 0.5 m box

class Prop extends RefCounted:
	var name := ""
	var node: Node3D
	var meshes: Array[MeshInstance3D] = []
	var parts := {}
	var used := false

class Shot extends RefCounted:
	var p: Dictionary
	var age := 0.0; var seed := 0.0
	var props: Array[Prop] = []

class Chunk extends RefCounted:
	var prop: Prop
	var pos := Vector3.ZERO; var vel := Vector3.ZERO; var axis := Vector3.UP; var spin := 0.0; var age := 0.0; var life := 1.0; var size := 0.3

class Wall extends RefCounted:
	var prop: Prop
	var f := 0; var x := 0.0; var age := 0.0; var shake := 0.0; var sink := -1.0; var dur := 8.0

class Machine extends RefCounted:
	var prop: Prop
	var f := 0; var age := 0.0; var dur := 2.0; var out := -1.0
	var target := [-1.0, -1.0, -1.0]; var from := [0.0, 0.0, 0.0]; var since := [0.0, 0.0, 0.0]; var angle := [0.0, 0.0, 0.0]

class Desk extends RefCounted:
	var prop: Prop
	var x := 0.0; var age := 0.0; var land := 0.6

var ready := false
var _all := {}                  # name -> Array[Prop]
var _shots: Array[Shot] = []
var _chunks: Array[Chunk] = []
var _walls: Array[Wall] = []
var _machines: Array[Machine] = []
var _desks: Array[Desk] = []
var _warm := 0
var _casings: Array[Dictionary] = []
var _next_casing := 0
var _keys: Array[Dictionary] = []
var _next_key := 0
var _chips: Array[Dictionary] = []
var _next_chip := 0
var _kept: Array[Prop] = []

func setup() -> void:
	var fighters: Variant = Core.mod.get("fighters")
	if fighters == null or not fighters.has_method("prop"): return
	for name: String in POOL:
		var proto: Node3D = _rocket(fighters) if name == "rocket" else fighters.prop(name)
		if proto == null: continue
		var list: Array[Prop] = []
		for i in POOL[name]:
			list.append(_make(name, proto if i == 0 else proto.duplicate()))
		_all[name] = list
	ready = not _all.is_empty()
	Core.events.on("projectile:spawn", func(e): _spawn(e.p))
	Core.events.on("projectile:end", func(e): _end(e.p))
	Core.events.on("signature", _signature)
	Core.events.on("match:reset", func(_e): clear(true))
	Core.events.on("round:start", func(_e): clear(false))
	_make_casings()
	_make_chunks()
	_make_pillar()
	_make_groups()
	_warm = 4

## The bazooka's own rocket, taken out of a copy of the weapon. The one on the weapon is hidden by the fighters after the shot.
static func _rocket(fighters: Node) -> Node3D:
	var whole: Node3D = fighters.prop("bazooka")
	if whole == null: return null
	var part := whole.find_child("rocket", true, false) as Node3D
	if part: part.get_parent().remove_child(part); part.owner = null; part.transform = Transform3D.IDENTITY
	whole.free()
	return part

## WUKONG's grown staff: along +Z from 0 to 1, radius 1 at the far end and 0.18 where the hands are, so a node scaled
## (R, R, length) is a pillar that swells evenly. Red lacquer, a gold sleeve near each end with a rounded lip and cut bands.
func _make_pillar() -> void:
	var hero: Shader = load("res://core/shading/hero.gdshader")
	var lacquer := ShaderMaterial.new(); lacquer.shader = hero
	lacquer.set_shader_parameter("albedo", Color(0.36, 0.022, 0.016)); lacquer.set_shader_parameter("metallic", 0.0); lacquer.set_shader_parameter("roughness", 0.14)
	var gold := ShaderMaterial.new(); gold.shader = hero
	gold.set_shader_parameter("albedo", Color(0.74, 0.47, 0.13)); gold.set_shader_parameter("metallic", 1.0); gold.set_shader_parameter("roughness", 0.36)
	var sleeve := func(a: float, b: float) -> Array:
		var out := [Vector2(a, 1.0), Vector2(a + 0.004, 1.1), Vector2(a + 0.011, 1.13), Vector2(a + 0.018, 1.07)]
		for k in 3:          # engraved bands
			var u := lerpf(a + 0.028, b - 0.032, k / 2.0)
			out.append_array([Vector2(u - 0.004, 1.07), Vector2(u - 0.002, 1.035), Vector2(u + 0.002, 1.035), Vector2(u + 0.004, 1.07)])
		out.append_array([Vector2(b - 0.018, 1.07), Vector2(b - 0.011, 1.13), Vector2(b - 0.004, 1.1), Vector2(b, 1.0)])
		return out
	var end: Array = sleeve.call(0.86, 0.995)
	end.append_array([Vector2(1.003, 0.86), Vector2(1.006, 0.0)])
	var node := Node3D.new()
	for part: Array in [[[Vector2(0.0, 0.0), Vector2(0.0, 1.0), Vector2(0.99, 1.0), Vector2(0.99, 0.0)], lacquer], [sleeve.call(0.055, 0.16), gold], [end, gold]]:
		var m := MeshInstance3D.new(); m.mesh = _lathe(part[0]); m.material_override = part[1]
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(m)
	var list: Array[Prop] = [_make("pillar", node)]
	_all.pillar = list

## A solid of revolution round +Z from a profile of (along, radius factor) points; each step keeps its own normals.
static func _lathe(profile: Array) -> ArrayMesh:
	var verts := PackedVector3Array(); var normals := PackedVector3Array(); var index := PackedInt32Array()
	const SEG := 36
	for k in profile.size() - 1:
		var u0: float = profile[k].x; var u1: float = profile[k + 1].x
		var r0: float = profile[k].y * lerpf(0.18, 1.0, u0); var r1: float = profile[k + 1].y * lerpf(0.18, 1.0, u1)
		var base := verts.size()
		for j in SEG + 1:
			var c := cos(j * TAU / SEG); var s := sin(j * TAU / SEG)
			var n := Vector3(c * (u1 - u0), s * (u1 - u0), r0 - r1).normalized()
			verts.append(Vector3(c * r0, s * r0, u0)); normals.append(n)
			verts.append(Vector3(c * r1, s * r1, u1)); normals.append(n)
		for j in SEG:
			var a := base + j * 2
			index.append_array(PackedInt32Array([a, a + 1, a + 2, a + 2, a + 1, a + 3]))
	var out := []; out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts; out[Mesh.ARRAY_NORMAL] = normals; out[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return mesh

## Spent brass: too small for a model file or a shadow page of its own.
func _make_casings() -> void:
	var mesh := CylinderMesh.new(); mesh.top_radius = 0.022; mesh.bottom_radius = 0.026; mesh.height = 0.105; mesh.radial_segments = 10; mesh.rings = 1
	var mat := ShaderMaterial.new(); mat.shader = load("res://core/shading/hero.gdshader")
	mat.set_shader_parameter("albedo", Color(0.86, 0.62, 0.24)); mat.set_shader_parameter("metallic", 0.9); mat.set_shader_parameter("roughness", 0.3)
	for i in CASINGS:
		var m := MeshInstance3D.new(); m.mesh = mesh; m.material_override = mat; m.visible = false
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Core.world.add_child(m)
		_casings.append({ node = m, pos = Vector3.ZERO, vel = Vector3.ZERO, age = 999.0 })
	var cap := BoxMesh.new(); cap.size = Vector3(0.055, 0.03, 0.055)
	var tints := [Color(0.9, 0.9, 0.94), Color(0.12, 0.1, 0.16), Color(0.95, 0.15, 0.65)]
	var mats: Array = []
	for c: Color in tints:
		var k := ShaderMaterial.new(); k.shader = mat.shader
		k.set_shader_parameter("albedo", c); k.set_shader_parameter("roughness", 0.45)
		mats.append(k)
	for i in KEYS:
		var m := MeshInstance3D.new(); m.mesh = cap; m.material_override = mats[0 if i % 7 else (1 if i % 2 else 2)]; m.visible = false
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Core.world.add_child(m)
		_keys.append({ node = m, pos = Vector3.ZERO, vel = Vector3.ZERO, age = 999.0 })
	var disc := CylinderMesh.new(); disc.top_radius = 0.064; disc.bottom_radius = 0.064; disc.height = 0.022; disc.radial_segments = 20; disc.rings = 1
	var inks: Array = []
	for c: Color in [Color(0.75, 0.06, 0.08), Color(0.08, 0.16, 0.6), Color(0.05, 0.05, 0.06), Color(0.06, 0.45, 0.2)]:
		var k := ShaderMaterial.new(); k.shader = mat.shader
		k.set_shader_parameter("albedo", c); k.set_shader_parameter("roughness", 0.35)
		inks.append(k)
	for i in CHIPS:
		var m := MeshInstance3D.new(); m.mesh = disc; m.material_override = inks[i % 4]; m.visible = false
		m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Core.world.add_child(m)
		_chips.append({ node = m, pos = Vector3.ZERO, vel = Vector3.ZERO, age = 999.0, flat = true })

## A poker chip that bounces and stays.
func chip(at: Vector3, vel: Vector3) -> void:
	if _chips.is_empty(): return
	var c: Dictionary = _chips[_next_chip]
	_next_chip = (_next_chip + 1) % _chips.size()
	c.pos = at; c.vel = vel; c.age = 0.0

## A key cap torn off the keyboard.
func key(at: Vector3, vel: Vector3) -> void:
	if _keys.is_empty(): return
	var c: Dictionary = _keys[_next_key]
	_next_key = (_next_key + 1) % _keys.size()
	c.pos = at; c.vel = vel; c.age = 0.0

func _fly(list: Array, dt: float, life: float) -> void:
	for c: Dictionary in list:
		if c.age > life: c.node.visible = false; continue
		c.age += dt
		c.vel.y -= 9.8 * dt
		c.pos += c.vel * dt
		var floor_y := Core.ground(c.pos.x, c.pos.z) + 0.02
		if c.pos.y < floor_y and c.vel.y < 0.0: c.pos.y = floor_y; c.vel = Vector3(c.vel.x * 0.4, -c.vel.y * 0.3, c.vel.z * 0.4)
		c.node.visible = true
		c.node.global_transform = Transform3D(Basis(Vector3(0.4, 0.3, 0.86).normalized(), c.age * 19.0 if c.pos.y > floor_y + 0.02 else (0.0 if c.has("flat") else PI / 2.0)), c.pos)

## A prop that stays on the map until the match is reset.
func keep(p: Prop) -> void:
	if p and not _kept.has(p): _kept.append(p)

func _eject(at: Vector3, dir: Vector3) -> void:
	if _casings.is_empty(): return
	var c: Dictionary = _casings[_next_casing]
	_next_casing = (_next_casing + 1) % _casings.size()
	c.pos = at; c.vel = Vector3(-dir.x * (0.6 + randf() * 0.5), 1.8 + randf(), 0.5); c.age = 0.0

func _make(name: String, node: Node3D) -> Prop:
	var p := Prop.new(); p.name = name; p.node = node
	Core.world.add_child(node)
	var meshes: Array = node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D: meshes.append(node)
	for m: MeshInstance3D in meshes:
		p.meshes.append(m)
		for k in m.mesh.get_surface_count():
			# the shared character material takes a fighter's skin and hair mask with it: a prop has neither
			var mat := m.get_surface_override_material(k) as ShaderMaterial
			if mat: mat.set_shader_parameter("mask_on", 0.0)
	for part in ["reel_1", "reel_2", "reel_3", "lever"]:
		var n := node.find_child(part, true, false)
		if n: p.parts[part] = n
	node.visible = false
	return p

## Menu parking and match:reset can cancel a setup-time warmup before anything
## renders. Exercise each vertex layout under the live camera at subpixel size.
func _warm_up() -> void:
	var t := Core.camera.global_transform
	var xf := Transform3D(Basis.from_scale(Vector3.ONE * 0.00007), t.origin - t.basis.z)
	for name: String in _all:
		var p: Prop = _all[name][0]
		if p.used: continue
		if _warm: _show(p, xf)
		else: _give(p)
	for pool: Array in [_casings, _keys, _chips]:
		if pool[0].age < 60.0: continue
		var node: Node3D = pool[0].node
		node.visible = _warm > 0
		if _warm: node.global_transform = xf

func has(name: String) -> bool: return _all.has(name)
func draws(kind: String) -> bool: return KIND.has(kind) and _all.has(KIND[kind])

func _take(name: String) -> Prop:
	if not _all.has(name): return null
	for p: Prop in _all[name]:
		if not p.used: p.used = true; return p
	for p in _kept:
		if p.name == name: _kept.erase(p); return p
	return null

func _show(p: Prop, xf: Transform3D) -> void:
	p.node.visible = true
	p.node.global_transform = xf

func _give(p: Prop) -> void:
	if p == null: return
	p.used = false; p.node.visible = false

# ---- shadows -----------------------------------------------------------------------------------

class Group extends RefCounted:
	var props: Array[Prop] = []
	var data := PackedFloat32Array()     # per copy: 3 rows of its world transform
	var buffer := RID()
	var shown := false
	var radius := 1.0
	var caster: Dictionary

var _groups: Array[Group] = []

## One skinned caster per kind: a mesh holding every pooled copy, each copy bound to its own bone. The shadow map has room for
## a fixed number of casters and of (instance, page) pairs, and the arena uses most of both: a dozen small entries is what fits.
func _make_groups() -> void:
	var by := {}
	var every: Array = []
	for name: String in _all: every.append_array(_all[name])
	every.append_array(_chunk_pool)
	for p: Prop in every:
		# two groups only: thrown and held things, and the heavy ones that may be left standing
		var key := "big" if p.name in ["boulder", "stone_wall", "slot_machine", "desk", "pillar"] else "small"
		if not by.has(key): by[key] = Group.new()
		(by[key] as Group).props.append(p)
	for name: String in by:
		var g: Group = by[name]
		var verts := PackedVector3Array(); var index := PackedInt32Array(); var bones := PackedInt32Array(); var weights := PackedFloat32Array()
		var cache := {}
		g.radius = 0.0
		for c in g.props.size():
			var p := g.props[c]
			if not cache.has(p.name): cache[p.name] = _merged(p)
			var v: PackedVector3Array = cache[p.name][0]; var ix: PackedInt32Array = cache[p.name][1]
			var base := verts.size()
			verts.append_array(v)
			for i in ix: index.append(base + i)
			bones.resize(verts.size() * 4); weights.resize(verts.size() * 4)
			for i in v.size():
				var k := (base + i) * 4
				bones[k] = c; bones[k + 1] = 0; bones[k + 2] = 0; bones[k + 3] = 0
				weights[k] = 1.0; weights[k + 1] = 0.0; weights[k + 2] = 0.0; weights[k + 3] = 0.0
				g.radius = maxf(g.radius, v[i].length())
		var out := []; out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = verts; out[Mesh.ARRAY_INDEX] = index; out[Mesh.ARRAY_BONES] = bones; out[Mesh.ARRAY_WEIGHTS] = weights
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		g.data.resize(g.props.size() * 12)
		g.buffer = Core.gpu.buffer("props.bones", g.data.size() * 4)
		g.caster = Core.casters.add({ name = "prop_" + name, mesh = mesh, surface = 0, skin = { bones = g.buffer, base = 0 }, center = Vector3.ZERO, radius = 2.0, dynamic = true, visible = false })
		_groups.append(g)

## All meshes of a prop in its node's own space: positions and triangles.
static func _merged(p: Prop) -> Array:
	var verts := PackedVector3Array(); var index := PackedInt32Array()
	for m in p.meshes:
		var xf := Transform3D.IDENTITY
		var at: Node = m
		while at != p.node: xf = (at as Node3D).transform * xf; at = at.get_parent()
		for k in m.mesh.get_surface_count():
			var arrays := m.mesh.surface_get_arrays(k)
			var base := verts.size()
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			verts.append_array(xf * v)
			if arrays[Mesh.ARRAY_INDEX] != null:
				for i: int in arrays[Mesh.ARRAY_INDEX]: index.append(base + i)
			else:
				for i in v.size(): index.append(base + i)
	return _coarse(verts, index)

## The shadow map needs a silhouette, not the model: vertices snapped to a grid of a twentieth of the object, lost triangles
## dropped. A few hundred vertices per copy instead of tens of thousands, skinned every frame something is shown.
static func _coarse(verts: PackedVector3Array, index: PackedInt32Array) -> Array:
	var lo := Vector3.INF; var hi := -Vector3.INF
	for v in verts: lo = lo.min(v); hi = hi.max(v)
	var size := hi - lo
	var cell := maxf(0.004, maxf(size.x, maxf(size.y, size.z)) / 20.0)
	var ids := {}; var out := PackedVector3Array(); var map := PackedInt32Array(); map.resize(verts.size())
	for i in verts.size():
		var key := Vector3i(((verts[i] - lo) / cell).round())
		var id: int = ids.get(key, -1)
		if id < 0: id = out.size(); ids[key] = id; out.append(verts[i])
		map[i] = id
	var tris := PackedInt32Array(); var seen := {}
	for t in range(0, index.size(), 3):
		var a := map[index[t]]; var b := map[index[t + 1]]; var c := map[index[t + 2]]
		if a == b or b == c or a == c: continue
		var key := Vector3i(mini(a, mini(b, c)), maxi(a, maxi(b, c)), a + b + c)
		if seen.has(key): continue
		seen[key] = true
		tris.append(a); tris.append(b); tris.append(c)
	return [out, tris]

func _shadows() -> void:
	for g in _groups:
		var n := 0; var lo := Vector3.INF; var hi := -Vector3.INF; var big := 1.0
		for i in g.props.size():
			var p := g.props[i]; var k := i * 12
			if not p.node.visible:
				for j in 12: g.data[k + j] = 0.0
				continue
			var t := p.node.global_transform
			var b := t.basis; var o := t.origin
			g.data[k] = b.x.x; g.data[k + 1] = b.y.x; g.data[k + 2] = b.z.x; g.data[k + 3] = o.x
			g.data[k + 4] = b.x.y; g.data[k + 5] = b.y.y; g.data[k + 6] = b.z.y; g.data[k + 7] = o.y
			g.data[k + 8] = b.x.z; g.data[k + 9] = b.y.z; g.data[k + 10] = b.z.z; g.data[k + 11] = o.z
			lo = lo.min(o); hi = hi.max(o); big = maxf(big, maxf(b.x.length(), maxf(b.y.length(), b.z.length())))
			n += 1
		if n == 0 and not g.shown: continue
		g.shown = n > 0
		g.caster.visible = g.shown
		if n:
			Core.gpu.write(g.buffer, g.data)
			g.caster.center = (lo + hi) * 0.5; g.caster.radius = maxf(2.0, (hi - lo).length() * 0.5 + g.radius * big)

## Round changes keep what was left on the map; a new match removes it.
func clear(all := true) -> void:
	if all: _kept.clear()
	_shots.clear(); _chunks.clear(); _walls.clear(); _machines.clear(); _desks.clear()
	for name: String in _all:
		for p: Prop in _all[name]:
			if not _kept.has(p): _give(p)
	for p in _chunk_pool: _give(p)
	for c in _casings + _keys + _chips: c.age = 999.0; c.node.visible = false

# ---- thrown things ----------------------------------------------------------------------------

func _spawn(p: Dictionary) -> void:
	var kind := str(p.kind)
	if kind == "bullet":
		var d: Vector3 = (p.vel as Vector3).normalized()
		var grip: Vector3 = Core.mod.fighters.views[p.f].get_point("weapon")     # the ejection port sits just ahead of and above the grip
		_eject(grip + d * 0.07 + Vector3(0, 0.09, 0.05), d)
	if not draws(kind): return
	var s := Shot.new(); s.p = p; s.seed = randf()
	for i in (3 if kind == "feather" else 1):
		var prop := _take(KIND[kind])
		if prop: s.props.append(prop)
	_shots.append(s)
	_place(s)

func _end(p: Dictionary) -> void:
	for i in range(_shots.size() - 1, -1, -1):
		if is_same(_shots[i].p, p): _retire(i)

func _retire(i: int) -> void:
	var s := _shots[i]
	# a boulder that hits something comes apart
	if str(s.p.kind) == "boulder": burst(s.p.pos, 9, 0.32, 4.0)
	for prop in s.props: _give(prop)
	_shots.remove_at(i)

## +Z of the model along `dir`, up as near to world up as it can be.
static func _aim(dir: Vector3) -> Basis:
	return Basis.looking_at(-dir, Vector3.RIGHT if absf(dir.y) > 0.97 else Vector3.UP)

func _place(s: Shot) -> void:
	var p := s.p; var pos: Vector3 = p.pos; var vel: Vector3 = p.vel
	var still := vel.length_squared() < 0.6
	var dir := Vector3.RIGHT if still else vel.normalized()
	var sx := -1.0 if dir.x < 0.0 else 1.0
	for i in s.props.size():
		var prop := s.props[i]; var xf := Transform3D(Basis(), pos)
		match str(p.kind):
			"rocket":
				xf.basis = _aim(dir) * Basis(Vector3.BACK, s.age * 5.0) * Basis.from_scale(Vector3.ONE * 1.35)
			"spear":
				xf.basis = _aim(dir) * Basis(Vector3.BACK, s.age * 9.0)
			"boulder":
				xf.basis = Basis(Vector3.BACK, -s.age * 7.5 * sx) * Basis(Vector3.RIGHT, s.seed * TAU)
			"coin":
				# drawn at double size (0.28 m) to be seen from the fight camera; flips about its upright axis
				xf.basis = Basis(Vector3.UP, s.age * 13.0 + s.seed * 6.0) * Basis(Vector3.BACK, sin(s.age * 7.0) * 0.35) * Basis(Vector3.UP, PI / 2.0) * Basis.from_scale(Vector3.ONE * 2.7)
			"feather":
				var side := dir.cross(Vector3.BACK).normalized()
				xf.origin = pos + side * ((i - 1) * 0.2) - dir * (0.24 * absf(i - 1.0)) + side * sin(s.age * 17.0 + i * 2.0) * 0.015
				xf.basis = _aim((dir + side * (i - 1) * 0.08).normalized()) * Basis(Vector3.BACK, s.age * 6.0 * (1.0 if i != 2 else -1.0) + i) * Basis.from_scale(Vector3.ONE * (2.1 if i == 1 else 1.6))
			"jade":
				var bob := Vector3(0, sin(s.age * 4.0 + s.seed * 6.0) * 0.05, 0) if still else Vector3.ZERO
				xf.origin = pos + bob
				xf.basis = Basis(Vector3.UP, s.age * 2.6) * Basis(Vector3.RIGHT, 0.35) * Basis.from_scale(Vector3.ONE * 1.6)
		_show(prop, xf)

# ---- pieces -------------------------------------------------------------------------------------

## Lumps of rock thrown from a point (the boulder model, small).
func burst(at: Vector3, n: int, size: float, speed: float, spread := Vector3(0.3, 0.3, 0.2)) -> void:
	for i in n:
		var c: Chunk = null
		if _chunks.size() < CHUNKS:
			var prop := _take_chunk()
			if prop == null: return
			c = Chunk.new(); c.prop = prop; _chunks.append(c)
		else: c = _chunks[randi() % _chunks.size()]
		c.pos = at + Vector3((randf() - 0.5) * 2.0 * spread.x, (randf() - 0.5) * 2.0 * spread.y, (randf() - 0.5) * 2.0 * spread.z)
		var a := randf() * TAU
		c.vel = Vector3(cos(a) * speed * (0.3 + randf() * 0.7), 1.0 + randf() * speed * 0.8, sin(a) * speed * 0.4)
		c.axis = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized(); c.spin = 4.0 + randf() * 9.0
		c.size = size * (0.55 + randf() * 0.8); c.age = 0.0; c.life = 0.9 + randf() * 0.7

var _chunk_pool: Array[Prop] = []
func _take_chunk() -> Prop:
	if not _all.has("boulder"): return null
	for p in _chunk_pool:
		if not p.used: p.used = true; return p
	return null

## Chunks are their own copies of the boulder, so a flying boulder is never short of one.
func _make_chunks() -> void:
	if not _all.has("boulder"): return
	for i in CHUNKS:
		var p := _make("boulder", (_all.boulder[0] as Prop).node.duplicate())
		_chunk_pool.append(p)

# ---- signatures ---------------------------------------------------------------------------------

func _signature(e: Dictionary) -> void:
	var id := str(e.get("id", "")); var phase := str(e.get("phase", "")); var f: int = e.get("f", 0)
	var pos: Vector3 = e.get("pos", Vector3.ZERO)
	match id:
		"wall": _wall(e, f, pos, phase)
		"reels": _reels(e, f, phase)
		"slam":
			if phase == "mark" or phase == "start":
				var d := _desk_new()
				if d: d.x = pos.x; d.age = 0.0; d.land = float(e.get("dur", 0.3))
			elif phase == "hit":
				# the landing the mark announced: put the desk on the ground now if it is still on its way
				for d in _desks:
					if absf(d.x - pos.x) < 0.3 and d.age < d.land: d.age = d.land

func _nearest_wall(f: int, x: float) -> Wall:
	var best: Wall = null
	for w in _walls:
		if w.f == f and w.sink < 0.0 and (best == null or absf(w.x - x) < absf(best.x - x)): best = w
	return best

func _wall(e: Dictionary, f: int, pos: Vector3, phase: String) -> void:
	if phase in ["raise", "start"]:
		var prop := _take("stone_wall")
		if prop == null and not _walls.is_empty():
			prop = _walls[0].prop; _walls.remove_at(0)
		if prop == null: return
		var w := Wall.new(); w.prop = prop; w.f = f; w.x = pos.x; w.dur = float(e.get("duration", 8.0))
		_walls.append(w)
		burst(Vector3(w.x, 0.15, 0.3), 8, 0.2, 3.5, Vector3(0.5, 0.05, 0.5))
		return
	var w := _nearest_wall(f, pos.x)
	if w == null: return
	if phase in ["hit", "crack", "damage"]:
		w.shake = 0.22
		burst(Vector3(w.x, 1.1, 0.4), 5, 0.14, 3.0)
	elif phase in ["break", "end"]:
		for k in 3: burst(Vector3(w.x, 0.35 + k * 0.62, 0.1), 5, 0.34, 4.5, Vector3(0.25, 0.3, 0.4))
		_give(w.prop); _walls.erase(w)
	elif phase == "crumble":
		w.sink = 0.0
		burst(Vector3(w.x, 0.5, 0.3), 5, 0.18, 1.5)

func _reels(e: Dictionary, f: int, phase: String) -> void:
	var m: Machine = null
	for x in _machines:
		if x.f == f: m = x
	if phase in ["start", "spin", "pull"]:
		if m: _give(m.prop); _machines.erase(m)
		var prop := _take("slot_machine")
		if prop == null: return
		m = Machine.new(); m.prop = prop; m.f = f; m.dur = float(e.get("dur", 1.9))
		_machines.append(m)
		return
	if m == null: return
	if phase.begins_with("stop"):
		var i: int = phase.substr(4).to_int() - 1 if phase.length() > 4 else m.target.find(-1.0)
		if i >= 0 and i < 3: _stop(m, i, e.get("symbol", "coin"))
	elif phase == "result":
		m.dur = m.age + 0.9

## Faces about X: coin, desk, heart, skull, twice. The reel runs on to the next place where that face is at the front.
func _stop(m: Machine, i: int, symbol: Variant) -> void:
	var s: int = symbol if symbol is int else { coin = 0, coins = 0, desk = 1, slam = 1, heart = 2, heal = 2, skull = 3, dud = 3 }.get(str(symbol), 0)
	var want := fposmod(float(s) * PI / 4.0, PI)
	m.from[i] = m.angle[i]; m.since[i] = 0.0
	m.target[i] = m.angle[i] + fposmod(want - fposmod(m.angle[i], PI), PI) + PI

func _desk_new() -> Desk:
	var prop := _take("desk")
	if prop == null and not _desks.is_empty():
		prop = _desks[0].prop; _desks.remove_at(0)
	if prop == null: return null
	var d := Desk.new(); d.prop = prop; _desks.append(d)
	return d

# ---- every frame --------------------------------------------------------------------------------

func update(dt: float, views: Array) -> void:
	if not ready: return
	_move(dt, views)
	_shadows()

func _move(dt: float, views: Array) -> void:
	if _warm > 0:
		_warm -= 1
		_warm_up()
		return
	_fly(_casings, dt, 60.0)
	_fly(_keys, dt, 60.0)
	_fly(_chips, dt, 60.0)
	for i in range(_shots.size() - 1, -1, -1):
		var s := _shots[i]
		s.age += dt
		if not s.p.alive: _retire(i)
		else: _place(s)
	for i in range(_chunks.size() - 1, -1, -1):
		var c := _chunks[i]
		c.age += dt
		if c.age >= c.life: _give(c.prop); _chunks.remove_at(i); continue
		c.vel.y -= 14.0 * dt
		c.pos += c.vel * dt
		var floor_y := c.size * 0.3
		if c.pos.y < floor_y and c.vel.y < 0.0: c.pos.y = floor_y; c.vel = Vector3(c.vel.x * 0.5, -c.vel.y * 0.25, c.vel.z * 0.5); c.spin *= 0.4
		var k := c.size * minf(1.0, (c.life - c.age) / 0.25)
		_show(c.prop, Transform3D(Basis(c.axis, c.spin * c.age) * Basis.from_scale(Vector3.ONE * k), c.pos))
	for i in range(_walls.size() - 1, -1, -1):
		var w := _walls[i]
		w.age += dt
		if w.sink >= 0.0: w.sink += dt
		if w.sink > 0.45 or w.age > w.dur + 1.0: _give(w.prop); _walls.remove_at(i); continue
		var u := minf(1.0, w.age / 0.2)
		var rise := 1.0 + 2.2 * pow(u - 1.0, 3.0) + 1.2 * pow(u - 1.0, 2.0)     # shoots out and settles back
		var y := -2.15 * (1.0 - rise) - (pow(w.sink / 0.45, 2.0) * 2.2 if w.sink > 0.0 else 0.0)
		var jit := 0.0
		if w.shake > 0.0: w.shake = maxf(0.0, w.shake - dt); jit = sin(w.shake * 90.0) * w.shake * 0.25
		elif u < 1.0: jit = sin(w.age * 80.0) * 0.025
		var side := -1.0 if w.f == 1 else 1.0
		_show(w.prop, Transform3D(Basis(Vector3.UP, WALL_YAW * side) * Basis(Vector3.BACK, jit * 0.3) * Basis.from_scale(Vector3(1.0, 0.94, 1.2)), Vector3(w.x + jit, y, -0.05)))
	for i in range(_machines.size() - 1, -1, -1):
		var m := _machines[i]
		m.age += dt
		if m.age > m.dur + 0.25: _give(m.prop); _machines.remove_at(i); continue
		for k in 3:
			if m.target[k] < 0.0: m.angle[k] += dt * (17.0 + k)
			else:
				m.since[k] += dt
				var u := minf(1.0, m.since[k] / 0.22)
				m.angle[k] = lerpf(m.from[k], m.target[k], 1.0 - pow(1.0 - u, 3.0)) + sin(u * PI) * 0.12 * u
			var reel: Node3D = m.prop.parts.get("reel_%d" % (k + 1))
			if reel: reel.rotation.x = m.angle[k]
		var lever: Node3D = m.prop.parts.get("lever")
		if lever: lever.rotation.x = 1.1 * sin(PI * clampf((m.age - 0.08) / 0.4, 0.0, 1.0))
		var v: Node3D = views[m.f]
		var pop := 1.0 + 2.2 * pow(minf(1.0, m.age / 0.16) - 1.0, 3.0) + 1.2 * pow(minf(1.0, m.age / 0.16) - 1.0, 2.0)
		var gone := clampf((m.age - m.dur) / 0.25, 0.0, 1.0)
		var at := Vector3(clampf(v.global_position.x - v.facing * 0.55, -12.0, 12.0), 0.0, -0.75)
		_show(m.prop, Transform3D(Basis.from_scale(Vector3(1.0, maxf(0.02, pop * (1.0 - gone)), 1.0) * 1.15), at))
	for i in range(_desks.size() - 1, -1, -1):
		var d := _desks[i]
		d.age += dt
		if d.age > d.land + 1.0: _give(d.prop); _desks.remove_at(i); continue
		var fall := clampf((d.land - d.age) / 0.3, 0.0, 1.0)
		if d.age < d.land - 0.3: d.prop.node.visible = false; continue
		var after := d.age - d.land
		var squash := 1.0 - 0.28 * maxf(0.0, 1.0 - after / 0.12) if after >= 0.0 else 1.0
		var out := clampf((after - 0.7) / 0.3, 0.0, 1.0)
		var bounce := absf(sin(after * 22.0)) * 0.14 * maxf(0.0, 1.0 - after / 0.25) if after >= 0.0 else 0.0
		var basis := Basis(Vector3.BACK, fall * 0.5) * Basis.from_scale(Vector3(2.0 - squash, squash * (1.0 - out), 2.0 - squash) * 0.95)
		_show(d.prop, Transform3D(basis, Vector3(d.x, fall * fall * 4.5 + bounce, 0.05)))
