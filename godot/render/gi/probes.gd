extends RefCounted
## World-space layer: the baked static volume (from the GI proxies) and the DDGI probe field of ONE arena. gi.gd keeps one
## per stage, both made at load. A change of proxies is rebaked over several frames into a second volume while the old one
## stays in use, then swapped; only the probes near the change forget their history faster.
## Probe lattice and volume constants live here, for GDScript and (through the <gi_grid> chunk) for WGSL.

const NX := 25
const NY := 8
const NZ := 18
const PROBES := NX * NY * NZ
const MAX_RAYS := 96
const ORIGIN := Vector3(-20, 0.3, -18)      # the lowest layer sits just above the fight floor: a layer below ground would be 450 wasted probes
const SPACING := Vector3(40.0 / (NX - 1), 1.5, 28.0 / (NZ - 1))
const IRR := 8
const DEP := 16                             # texels per probe, border included
const IRR_SIZE := Vector2i(NX * NY * IRR, NZ * IRR)
const DEP_SIZE := Vector2i(NX * NY * DEP, NZ * DEP)
const VOXEL := 0.25
const VOL_MIN := Vector3(-21, -1, -19)
const VOL_DIM := Vector3i(168, 48, 120)
const PROXY_FLOATS := 24
const MAX_PROXIES := 1024
const SHAPES := { box = 0, ellipsoid = 1, cylinder = 2, capsule = 3 }
const DIR := "res://render/gi/wgsl/"
const SLICES := 10                          # frames one volume bake is spread over (12 voxel layers each)
const PACK_BUDGET_US := 300                 # CPU time per frame for turning proxies into GPU records
const BLEND_SECONDS := 0.45                 # how long probes near a change forget faster

## What the sets have in common: pipelines, the ray buffer and the proxy buffer (one bake runs at a time).
class Shared extends RefCounted:
	var rays: RID
	var proxy_buf: RID
	var proxy_count: RID
	var bake: Gpu.Program; var reloc: Gpu.Program; var trace: Gpu.Program; var irr: Gpu.Program; var dep: Gpu.Program; var sh: Gpu.Program
	var records := PackedFloat32Array()

	func _init() -> void:
		var g := Core.gpu
		rays = g.buffer("gi.rays", PROBES * MAX_RAYS * 16)
		proxy_buf = g.buffer("gi.proxies", MAX_PROXIES * PROXY_FLOATS * 4)
		proxy_count = g.buffer("gi.proxyCount", 16, "uniform")
		bake = g.compute(DIR + "bake.wgsl"); reloc = g.compute(DIR + "relocate.wgsl"); trace = g.compute(DIR + "trace.wgsl")
		irr = g.compute(DIR + "blend.wgsl", "irradiance"); dep = g.compute(DIR + "blend.wgsl", "depth"); sh = g.compute(DIR + "sh.wgsl")
		records.resize(MAX_PROXIES * PROXY_FLOATS)

var sh: Array[RID] = []
var probe_data: RID
var irr: Array[RID] = []
var dep: Array[RID] = []
var front := 0
var depth_front := 0
var age := 0
var version := -1                 # of Core.proxies, as of the volume in use
var busy := false                 # a rebake is under way
var box := AABB()                 # what the last rebake changed
var blend_left := 0.0
var bakes := 0
var _s: Shared
var _vol: Array[RID] = []
var _emissive: Array[RID] = []
var _vi := 0                      # volume in use
var _staging: RID
var _s_bake: Array[RID] = []; var _s_reloc: Array[RID] = []; var _s_trace: Array[RID] = []
var _s_irr: Array[RID] = []; var _s_dep: Array[RID] = []; var _s_sh: Array[RID] = []
var _ticks := 0
var _fresh := 0
var _keys := {}                   # record -> count, of the volume in use
var _new_keys := {}
var _list: Array = []
var _next := 0
var _n := 0
var _slice := -1
var _want := -1
var _new_box := AABB()

static func grid_chunk() -> String:
	var v := func(a: Vector3) -> String: return "vec3f(%f, %f, %f)" % [a.x, a.y, a.z]
	return "\n".join([
		"const GI_N : vec3i = vec3i(%d, %d, %d);" % [NX, NY, NZ],
		"const GI_COUNT : u32 = %du;" % PROBES,
		"const GI_ORIGIN : vec3f = %s;" % v.call(ORIGIN),
		"const GI_SPACING : vec3f = %s;" % v.call(SPACING),
		"const GI_IRR_SIZE : vec2f = vec2f(%d.0, %d.0);" % [IRR_SIZE.x, IRR_SIZE.y],
		"const GI_DEP_SIZE : vec2f = vec2f(%d.0, %d.0);" % [DEP_SIZE.x, DEP_SIZE.y],
		"const GI_VOL_MIN : vec3f = %s;" % v.call(VOL_MIN),
		"const GI_VOL_SIZE : vec3f = %s;" % v.call(Vector3(VOL_DIM) * VOXEL),
		"const GI_VOL_DIM : vec3u = vec3u(%du, %du, %du);" % [VOL_DIM.x, VOL_DIM.y, VOL_DIM.z],
		"const GI_VOXEL : f32 = %f;" % VOXEL,
	])

func _init(shared: Shared, params: RID) -> void:
	_s = shared
	var g := Core.gpu
	var volume := func(label: String) -> RID: return g.texture(label, { size = [VOL_DIM.x, VOL_DIM.y, VOL_DIM.z], dim = 3 })
	for i in 2:
		_vol.append(volume.call("gi.volume%d" % i)); _emissive.append(volume.call("gi.emissive%d" % i))
		irr.append(g.texture("gi.irr%d" % i, { size = IRR_SIZE }))
		dep.append(g.texture("gi.dep%d" % i, { size = DEP_SIZE }))
		for t in [irr[i], dep[i]]: g.rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1)
	for c in ["R", "G", "B"]:
		sh.append(g.texture("gi.sh" + c, { size = [NX, NY, NZ], dim = 3 }))
		g.rd.texture_clear(sh[-1], Color(0, 0, 0, 0), 0, 1, 0, 1)
	probe_data = g.buffer("gi.probeData", PROBES * 16)
	_staging = g.buffer("gi.probeStaging", PROBES * 16)

	for v in 2:
		_s_bake.append(g.bind(_s.bake, 1, [_s.proxy_buf, _s.proxy_count, _vol[v], _emissive[v]]))
		_s_reloc.append(g.bind(_s.reloc, 1, [_vol[v], _staging]))
	for k in 8: _s_trace.append(g.bind(_s.trace, 1, [params, probe_data, _s.rays, _vol[k >> 2], _emissive[k >> 2], irr[k & 1], dep[(k >> 1) & 1], Core.tex.sky]))   # index = atlases read, volume
	for i in 2:
		_s_irr.append(g.bind(_s.irr, 1, [params, probe_data, _s.rays, irr[i], irr[1 - i]]))
		_s_dep.append(g.bind(_s.dep, 1, [params, probe_data, _s.rays, dep[i], dep[1 - i]]))
		_s_sh.append(g.bind(_s.sh, 1, [probe_data, irr[i], dep[0], sh[0], sh[1], sh[2]]))

## Drops a rebake that is under way (the arena changed). The volume in use is untouched.
func abort() -> void:
	busy = false
	_list = []

func _pack(p: Dictionary, o: int) -> void:
	var d := _s.records
	var x: Transform3D = p.xform
	d[o] = x.origin.x; d[o + 1] = x.origin.y; d[o + 2] = x.origin.z; d[o + 3] = SHAPES.get(p.get("shape", "box"), 0)
	for a in 3:
		var axis: Vector3 = x.basis[a]
		var l := axis.length()
		var u := axis / l if l > 1e-6 else Vector3(1 if a == 0 else 0, 1 if a == 1 else 0, 1 if a == 2 else 0)
		var k := o + 4 + a * 4
		d[k] = u.x; d[k + 1] = u.y; d[k + 2] = u.z; d[k + 3] = l
	var al: Vector3 = Registries.rgb(p.get("albedo", Vector3(0.3, 0.25, 0.2)))
	var em: Vector3 = Registries.rgb(p.get("emissive", Vector3.ZERO))
	d[o + 16] = al.x; d[o + 17] = al.y; d[o + 18] = al.z; d[o + 19] = p.get("round", 0.0)
	d[o + 20] = em.x; d[o + 21] = em.y; d[o + 22] = em.z; d[o + 23] = 0.0

static func _bounds(k: PackedFloat32Array) -> AABB:
	var half := Vector3.ZERO
	for a in 3: half += Vector3(absf(k[4 + a * 4]), absf(k[5 + a * 4]), absf(k[6 + a * 4])) * k[7 + a * 4]
	return AABB(Vector3(k[0], k[1], k[2]) - half, half * 2.0)

func _grow(k: PackedFloat32Array) -> void:
	_new_box = _bounds(k) if not _new_box.has_surface() else _new_box.merge(_bounds(k))

## One frame's share of a rebake of `list` (registry version `v`); `all` does the whole thing at once (load time).
func rebake(list: Array, v: int, all := false) -> void:
	var g := Core.gpu
	while true:
		if not busy:
			if v == version: return
			busy = true
			_want = v
			_list = list.duplicate()
			_n = mini(_list.size(), MAX_PROXIES)
			_next = 0
			_slice = -1
			_new_keys = {}
			_new_box = AABB()
		if _slice < 0:
			# pack the records, a few per frame
			var t0 := Time.get_ticks_usec()
			while _next < _n:
				var o := _next * PROXY_FLOATS
				_pack(_list[_next], o)
				var key := _s.records.slice(o, o + PROXY_FLOATS)
				_new_keys[key] = _new_keys.get(key, 0) + 1
				_next += 1
				if not all and Time.get_ticks_usec() - t0 > PACK_BUDGET_US: break
			if _next < _n: return
			for k in _new_keys:
				if _new_keys[k] != _keys.get(k, 0): _grow(k)
			for k in _keys:
				if not _new_keys.has(k): _grow(k)
			if not _new_box.has_surface() and bakes > 0:      # same geometry as the volume in use
				version = _want
				abort()
				return
			g.write(_s.proxy_buf, _s.records.slice(0, maxi(1, _n) * PROXY_FLOATS))
			_slice = 0
			if not all: return
		if _slice < SLICES:
			var layers := VOL_DIM.z / SLICES
			g.write(_s.proxy_count, PackedInt32Array([_n, _slice * layers, 0, 0]))
			g.mark("gi.bake")
			g.dispatch(_s.bake, [_s_bake[1 - _vi]], VOL_DIM.x / 4, VOL_DIM.y / 4, layers / 4)
			_slice += 1
			if not all: return
			continue
		# the new volume is complete: move the probes out of it and take it into use
		g.mark("gi.relocate")
		g.dispatch(_s.reloc, [_s_reloc[1 - _vi]], ceili(PROBES / 64.0))
		g.rd.buffer_copy(_staging, probe_data, 0, 0, PROBES * 16)
		_vi = 1 - _vi
		version = _want
		_keys = _new_keys
		_fresh = _ticks
		if bakes > 0 and _new_box.has_surface():
			box = box.merge(_new_box) if blend_left > 0.0 else _new_box
			blend_left = BLEND_SECONDS
		bakes += 1
		abort()
		return

func update(ray_count: int) -> void:
	var g := Core.gpu
	g.mark("gi.trace")
	g.dispatch(_s.trace, [_s_trace[front + depth_front * 2 + _vi * 4]], ray_count / 16, PROBES)
	g.mark("gi.blend")
	g.dispatch(_s.irr, [_s_irr[front]], NX * NY, NZ)
	# the moments only see static geometry: after they settle, a slow refresh is enough for craters
	if _ticks - _fresh < 90 or _ticks % 8 == 0:
		g.dispatch(_s.dep, [_s_dep[depth_front]], NX * NY, NZ)
		depth_front = 1 - depth_front
	_ticks += 1
	front = 1 - front
	g.mark("gi.sh")
	g.dispatch(_s.sh, [_s_sh[front]], ceili(PROBES / 64.0))
	age += 1
