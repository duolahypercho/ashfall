class_name Registries
## CPU-side lists that are uploaded once per frame into group 0 (lights, capsules) or consumed by the shadow map and the GI tracer.

const MAX_LIGHTS := 64
const MAX_CAPS := 64

static func rgb(c: Variant) -> Vector3:
	if c is Vector3: return c
	if c is Color: return Vector3(c.r, c.g, c.b)
	return Vector3(c[0], c[1], c[2])

## One dynamic light. Change the fields while it lives; remove() ends it.
class Light extends RefCounted:
	var pos := Vector3.ZERO
	var pos2: Variant = null              # Vector3: the light is a capsule from pos to pos2
	var color := Vector3.ONE              # linear
	var intensity := 10.0                 # HDR radiant intensity: a punch flash is ~40, a super beam ~400
	var reach := 10.0                     # no effect beyond this many metres
	var size := 0.15                      # emitter radius (m), widens the highlight
	var kind := 0                         # 0 = everything, 1 = characters only, 2 = world only
	var life := INF                       # seconds until it has faded out and removed itself
	var attack := 0.0
	var flicker := 0.0
	var follow := Callable()              # () -> Vector3, called every frame
	var age := 0.0
	var dead := false
	var phase := randf() * 100.0
	func remove() -> void: dead = true

## Dynamic lights: they light the world, the characters and the smoke, and feed the GI probes.
##   var l := Core.lights.add({ pos = p, color = Color(1, .5, .2), intensity = 40.0, reach = 6.0, life = 0.2 })
class Lights extends RefCounted:
	var list: Array[Light] = []
	var data := PackedFloat32Array()
	var count := 0

	func _init() -> void: data.resize(MAX_LIGHTS * 12)

	func add(o: Dictionary) -> Light:
		var l := Light.new()
		for k in o: l.set(k, Registries.rgb(o[k]) if k == "color" else o[k])
		list.append(l)
		return l

	func update(dt: float, time: float) -> void:
		var keep: Array[Light] = []
		for l in list:
			l.age += dt
			if not l.dead and l.age < l.life: keep.append(l)
		list = keep
		if list.size() > MAX_LIGHTS: list.sort_custom(func(a, b): return a.intensity * a.reach > b.intensity * b.reach)   # overflow drops the least visible lights
		count = mini(list.size(), MAX_LIGHTS)
		for i in count:
			var l := list[i]; var o := i * 12
			if l.follow.is_valid():
				var p: Variant = l.follow.call()
				if p != null: l.pos = p
			var k := l.intensity
			if l.life != INF: var t := l.age / l.life; k *= (1.0 - t) * (1.0 - t)
			if l.attack > 0.0: k *= minf(1.0, l.age / l.attack)
			if l.flicker > 0.0: k *= 1.0 - l.flicker * (0.5 + 0.5 * sin(time * 47.0 + l.phase) * sin(time * 83.0 + l.phase * 1.7))
			var q: Vector3 = l.pos2 if l.pos2 != null else l.pos
			data[o] = l.pos.x; data[o + 1] = l.pos.y; data[o + 2] = l.pos.z; data[o + 3] = l.reach
			data[o + 4] = q.x; data[o + 5] = q.y; data[o + 6] = q.z; data[o + 7] = l.size
			data[o + 8] = l.color.x * k; data[o + 9] = l.color.y * k; data[o + 10] = l.color.z * k; data[o + 11] = l.kind

class Cap extends RefCounted:
	var a := Vector3.ZERO; var b := Vector3.ZERO; var pa := Vector3.ZERO; var pb := Vector3.ZERO
	var r := 0.1; var owner := 2; var emit := 0.0; var color := Vector3(0.5, 0.4, 0.35); var fresh := true

class CapGroup extends RefCounted:
	var items: Array[Cap] = []
	var count := 0
	## o: owner (0/1 fighter, 2+ other), emit (> 0 glows, the GI picks it up), color
	func put(i: int, a: Vector3, b: Vector3, r: float, o := {}) -> void:
		var c := items[i]
		c.a = a; c.b = b; c.r = r
		if o.has("owner"): c.owner = o.owner
		if o.has("emit"): c.emit = o.emit
		if o.has("color"): c.color = Registries.rgb(o.color)
		if i >= count: count = i + 1; c.fresh = true
	func clear() -> void:
		count = 0
		for c in items: c.fresh = true

## Body parts and energy volumes: dirt collides with them, the GI traces them. Every module refreshes its own named group each frame.
##   var g := Core.capsules.group("fighter0", 14);   g.put(i, a, b, radius, { owner = 0 });   g.count = n
class Capsules extends RefCounted:
	var groups := {}
	var data := PackedFloat32Array()
	var count := 0

	func _init() -> void: data.resize(MAX_CAPS * 20)

	func group(name: String, size: int) -> CapGroup:
		if groups.has(name): return groups[name]
		var g := CapGroup.new()
		for i in size: g.items.append(Cap.new())
		groups[name] = g
		return g

	func update(dt: float) -> void:
		var n := 0; var inv := 1.0 / dt if dt > 1e-5 else 0.0
		for g: CapGroup in groups.values():
			for i in g.count:
				if n >= MAX_CAPS: break
				var c := g.items[i]; var o := n * 20
				if c.fresh or c.a.distance_squared_to(c.pa) > 9.0: c.pa = c.a; c.pb = c.b; c.fresh = false   # no velocity spike on spawn or teleport
				var va := (c.a - c.pa) * inv; var vb := (c.b - c.pb) * inv
				data[o] = c.a.x; data[o + 1] = c.a.y; data[o + 2] = c.a.z; data[o + 3] = c.r
				data[o + 4] = c.b.x; data[o + 5] = c.b.y; data[o + 6] = c.b.z; data[o + 7] = c.owner
				data[o + 8] = va.x; data[o + 9] = va.y; data[o + 10] = va.z; data[o + 11] = c.emit
				data[o + 12] = vb.x; data[o + 13] = vb.y; data[o + 14] = vb.z; data[o + 15] = 0.0
				data[o + 16] = c.color.x; data[o + 17] = c.color.y; data[o + 18] = c.color.z; data[o + 19] = 1.0
				c.pa = c.a; c.pb = c.b
				n += 1
		count = n

## Shadow casters (Core.casters), consumed by the virtual shadow map. Entries are Dictionaries, live: change them in place.
##   { name, mesh: Mesh, surface = 0,             float3 positions: build ArrayMesh without compression, import with "force disable compression"
##     node: Node3D,                              world transform read every frame, or   xform: Transform3D  for something that never moves
##     instances: RID, count: int | Callable, indirect: RID (optional draw count), instance_radius: float     storage buffer, 3 vec4 rows per instance (row-major 3x4)
##     skin: { bones: RID, base: int },           storage buffer, 3 vec4 rows per skin bind, world space; the mesh carries 4 bones per vertex
##     center: Vector3, radius: float,            world bounding sphere, kept up to date by the owner for moving casters
##     stamp: int (optional)                      increment when the instance buffer changes, so VSM can track each shadow
##     dynamic: bool, visible: bool }             dynamic = redrawn every frame, static = cached pages
##   Core.casters.invalidate(center, radius)      static geometry or the ground changed here
## GI proxies (Core.proxies), consumed by the probe tracer: static, analytic.
##   { shape = "box" | "ellipsoid" | "cylinder" | "capsule", xform: Transform3D (unit shape, half extent 1), round = 0.0, albedo: Vector3, emissive: Vector3 }
class Registry extends RefCounted:
	var list: Array[Dictionary] = []
	var version := 0
	var dirty: Array[Vector4] = []        # xyz centre, w radius; cleared at the end of the frame
	func add(o: Dictionary) -> Dictionary: list.append(o); version += 1; return o
	func remove(o: Dictionary) -> void:
		var i := list.find(o)
		if i >= 0: list.remove_at(i); version += 1
	func invalidate(center: Vector3, radius: float) -> void: dirty.append(Vector4(center.x, center.y, center.z, radius))
