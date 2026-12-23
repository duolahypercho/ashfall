extends RefCounted
## Core.casters on the GPU. Every instance of every caster has a slot in one table (a 3x4 row, its caster, its state);
## cull.wgsl decides per instance whether it is moving (drawn into the dynamic pages) or at rest (drawn once into the cached
## static pages), lists (instance, page) pairs for exactly the pages that are redrawn, and hands the places out in the order
## fighters and weapons, large world pieces, small ones. Skinned casters keep a draw of their own, all others share one.

const Meshes := preload("meshes.gd")
const MAX_ENTRIES := 1024
const MAX_INST := 16384
const MAX_SKIN := 64
const SKIN_RUN := 96        # 32 triangles per conservative bound
const SKIN_COPIES := 24    # more overlapping pages fall back to a full draw
const MD_ARGS := Meshes.MAX_MD * 2                        # static and dynamic draw of each (mesh, lod)
const ARGS := 16 + (MD_ARGS + MAX_SKIN) * 5
const SKIN_AT := 16 + MD_ARGS * 5
const PLACES := 1 << 19                                   # (instance, page) pairs
const PRIORITY := 2
const SKINNED := 4
const STARTS_STILL := 8
const NONE := 0xffffffff

class Entry extends RefCounted:
	var c: Dictionary
	var id := 0
	var mesh: Mesh
	var surface := 0
	var mesh_id := 0
	var instances: RID
	var dynamic := false
	var priority := false
	var first := 0                   # slots in the instance table
	var room := 0
	var seen := -1                   # instance count last frame
	var stamp: Variant = null
	var gen := 0
	var xf: Transform3D
	var sphere := Vector4()
	var changed := false
	# skinned only
	var skin := false
	var bones: RID
	var bone_base := 0
	var s := -1                      # its draw and bounds slot
	var verts := 0
	var indices := 0
	var vb: RID
	var index_data: RID
	var pairs: RID
	var bin_set: RID
	var draw_set: RID
	var skin_ubo: RID
	var projected: RID
	var skin_set: RID

	func on_mesh_changed() -> void: changed = true

var meshes := Meshes.new()
var list: Array[Entry] = []
var skinned: Array[Entry] = []
var high := 0                                             # slots in use lie below this
var skipped := 0
var rows: RID; var owner: RID; var table: RID; var mesh_table: RID; var state: RID; var md_info: RID
var skin_draws: RID
var args: RID; var cursor: RID; var visible: RID; var params: RID; var slot_dirty: RID

var _gpu: Gpu
var _known := {}
var _version := -1
var _next := 0
var _ids: Array[int] = []
var _skin_ids: Array[int] = []
var _holes: Array = []                                    # free slot ranges [first, size]
var _retired: Array = []                                  # [entry, frames left]: hidden first, so the GPU dirties its pages
var _skin_program: Gpu.Program
var _vertex_format := 0
var _bin_program: Gpu.Program
var _skin_draw_layout: Gpu.Program
var _template := PackedInt32Array()
var _draws_written := -1
var _turn := 0
var _ids_made := 0

func setup(gpu: Gpu, skin_program: Gpu.Program, bin_program: Gpu.Program, skin_raster: Gpu.Program, mesh_raster: Gpu.Program) -> void:
	_gpu = gpu
	_skin_program = skin_program
	_vertex_format = gpu.vertex_format(mesh_raster.opts.vertex)
	_bin_program = bin_program
	_skin_draw_layout = skin_raster
	skin_draws = gpu.buffer("vsm.skin_draws", MAX_SKIN * 16, "indirect")
	rows = gpu.buffer("vsm.rows", MAX_INST * 48)
	var none := PackedInt32Array(); none.resize(MAX_INST); none.fill(-1)
	owner = gpu.buffer("vsm.owner", none)
	table = gpu.buffer("vsm.casters", MAX_ENTRIES * 32)
	mesh_table = gpu.buffer("vsm.meshes", Meshes.MAX_MESH * 48)
	md_info = gpu.buffer("vsm.md", Meshes.MAX_MD * 4)
	state = gpu.buffer("vsm.state", MAX_INST * 64)
	args = gpu.buffer("vsm.args", ARGS * 4, "indirect")
	cursor = gpu.buffer("vsm.cursor", (MD_ARGS + MAX_SKIN) * 4)
	visible = gpu.buffer("vsm.visible", PLACES * 8)
	slot_dirty = gpu.buffer("vsm.slotdirty", 6144 * 4)
	params = gpu.buffer("vsm.cull.u", 16, "uniform")
	for i in range(MAX_SKIN - 1, -1, -1): _skin_ids.append(i)

# ---- slots --------------------------------------------------------------------------------------------

func _take(n: int) -> int:
	for k in _holes.size():
		var h: Array = _holes[k]
		if h[1] >= n:
			var at: int = h[0]
			h[0] += n; h[1] -= n
			if h[1] == 0: _holes.remove_at(k)
			return at
	if high + n > MAX_INST: return -1
	high += n
	return high - n

func _give(first: int, n: int) -> void:
	if n <= 0: return
	var none := PackedInt32Array(); none.resize(n); none.fill(-1)
	_gpu.write(owner, none, first * 4)
	_holes.append([first, n])
	_holes.sort_custom(func(a, b): return a[0] < b[0])
	for k in range(_holes.size() - 1, 0, -1):
		if _holes[k - 1][0] + _holes[k - 1][1] == _holes[k][0]:
			_holes[k - 1][1] += _holes[k][1]; _holes.remove_at(k)
	if not _holes.is_empty() and _holes[-1][0] + _holes[-1][1] == high: high = _holes.pop_back()[0]

func _claim(e: Entry, n: int) -> bool:
	var at := _take(n)
	if at < 0: return false
	e.first = at; e.room = n
	var mine := PackedInt32Array(); mine.resize(n); mine.fill(e.id)
	_gpu.write(owner, mine, at * 4)
	return true

# ---- entries ------------------------------------------------------------------------------------------

func _count(c: Dictionary) -> int:
	var n: Variant = c.get("count", 0)
	return int(n.call()) if n is Callable else int(n)

static func _is_priority(c: Dictionary) -> bool:
	return c.get("priority", c.get("skin") != null or (c.get("dynamic", false) and not c.has("instances")))

func _refuse(c: Dictionary, why: String) -> Entry:
	push_warning("vsm: caster \"%s\" skipped: %s" % [c.get("name", "?"), why])
	return null

func _make(c: Dictionary) -> Entry:
	var e := Entry.new()
	e.c = c
	e.mesh = c.get("mesh")
	e.surface = c.get("surface", 0)
	e.dynamic = c.get("dynamic", false)
	e.instances = c.get("instances", RID())
	e.priority = _is_priority(c)
	if e.mesh == null or e.surface >= e.mesh.get_surface_count() or not c.has("center"): return _refuse(c, "needs mesh, surface and center")
	if _ids.is_empty() and _ids_made >= MAX_ENTRIES: return _refuse(c, "more than %d casters" % MAX_ENTRIES)
	var skin: Variant = c.get("skin")
	if skin != null:
		e.skin = true; e.priority = true
		e.bones = skin.bones; e.bone_base = skin.base
		if _skin_ids.is_empty(): return _refuse(c, "more than %d skinned casters" % MAX_SKIN)
		if not _make_skin(e): return null
	else:
		e.mesh_id = meshes.add(e.mesh, e.surface, e.priority)
		if e.mesh_id < 0 and meshes.full() and _compact(): e.mesh_id = meshes.add(e.mesh, e.surface, e.priority)
		if e.mesh_id < 0: return _refuse(c, "mesh table full or mesh empty")
	if _ids.is_empty(): e.id = _ids_made; _ids_made += 1
	else: e.id = _ids.pop_back()
	var n := maxi(1, _count(c)) if e.instances.is_valid() else 1
	if not _claim(e, n):
		_ids.append(e.id); _free_skin(e)
		return _refuse(c, "instance table full")
	e.mesh.changed.connect(e.on_mesh_changed)
	return e

## Fighters and arena pieces come and go; the mesh table only grows until it is full, then what nobody uses any more leaves it.
func _compact() -> bool:
	var live := {}
	for e: Entry in _known.values():
		if not e.skin: live[e.mesh_id] = true
	for r in _retired:                       # the GPU still needs their size, to renew the pages they were in
		if not r[0].skin: live[r[0].mesh_id] = true
	if live.size() >= meshes.count: return false
	var map := meshes.compact(live)
	for e: Entry in _known.values():
		if e.skin: continue
		e.mesh_id = map[e.mesh_id]
		_record(e, maxi(e.seen, 0))
	for r in _retired:
		if r[0].skin: continue
		r[0].mesh_id = map[r[0].mesh_id]
		_record(r[0], 0)
	_draws_written = -1
	return true

func _make_skin(e: Entry) -> bool:
	var rid := e.mesh.get_rid()
	var d := RenderingServer.mesh_get_surface(rid, e.surface)
	var fmt: int = d.format
	e.verts = d.vertex_count
	e.indices = d.get("index_count", 0)
	var problem := ""
	if fmt & RenderingServer.ARRAY_FLAG_COMPRESS_ATTRIBUTES: problem = "compressed skinned mesh"
	elif fmt & RenderingServer.ARRAY_FLAG_USE_8_BONE_WEIGHTS: problem = "8 bone weights are not supported"
	elif e.indices == 0 or e.indices % 3 != 0: problem = "skinned caster needs indexed triangles"
	e.vb = RenderingServer.mesh_surface_get_vertex_buffer_rd_rid(rid, e.surface)
	var sk := RenderingServer.mesh_surface_get_skin_buffer_rd_rid(rid, e.surface)
	if problem == "" and (not sk.is_valid() or not e.bones.is_valid()): problem = "skinned caster without skin buffer or bones"
	if problem != "": _refuse(e.c, problem); return false
	# Large imports are already uint32. Expand 16-bit surfaces once on load.
	var ix: PackedByteArray = d.index_data
	if ix.size() != e.indices * 4:
		ix = (e.mesh.surface_get_arrays(e.surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).to_byte_array()
	e.index_data = _gpu.buffer("vsm.indices", ix)
	e.projected = _gpu.buffer("vsm.projected", e.verts * 16)
	e.pairs = _gpu.buffer("vsm.runs", ceili(e.indices / float(SKIN_RUN)) * SKIN_COPIES * 8)
	e.s = _skin_ids.pop_back()
	e.skin_ubo = _gpu.buffer("vsm.skin", PackedInt32Array([e.verts, e.bone_base, e.s, e.indices]), "uniform")
	e.skin_set = _gpu.bind(_skin_program, 2, [e.skin_ubo, e.vb, sk, e.bones, e.projected])
	var geometry := [e.skin_ubo, e.projected, e.index_data, e.pairs]
	e.bin_set = _gpu.bind(_bin_program, 2, geometry)
	e.draw_set = _gpu.bind(_skin_draw_layout, 2, geometry)
	return true

## Godot releases uniform sets automatically if any of the source buffers go away.
func _free_skin(e: Entry) -> void:
	if not e.skin or e.s < 0: return
	for s in [e.skin_set, e.draw_set, e.bin_set]:
		if s.is_valid() and _gpu.rd.uniform_set_is_valid(s): _gpu.rd.free_rid(s)
	for buffer in [e.projected, e.index_data, e.pairs, e.skin_ubo]: _gpu.free_rid(buffer)
	_skin_ids.append(e.s); e.s = -1

func _retire(e: Entry) -> void:
	_known.erase(e.c.get("_vsm_id"))
	if e.mesh.changed.is_connected(e.on_mesh_changed): e.mesh.changed.disconnect(e.on_mesh_changed)
	_record(e, 0)
	_free_skin(e)      # its bones may be gone by next frame, and the GPU does not need them to forget it
	_retired.append([e, 2])

func _record(e: Entry, n: int) -> void:
	var flags := (PRIORITY if e.priority else 0) | (SKINNED if e.skin else 0) | (0 if e.dynamic and e.instances.is_valid() else STARTS_STILL)
	_gpu.write(table, PackedInt32Array([n, e.mesh_id, flags, e.gen, e.first, maxi(e.s, 0), 0, 0]), e.id * 32)

func _rebuild() -> void:
	_version = Core.casters.version
	var want := {}
	for c in Core.casters.list:
		if not c.has("_vsm_id"): _next += 1; c._vsm_id = _next
		want[c._vsm_id] = c
	for id in _known.keys():
		if not want.has(id): _retire(_known[id])
	list.clear(); skinned.clear()
	skipped = 0
	for id: int in want:
		var e: Entry = _known.get(id)
		if e == null:
			e = _make(want[id])
			if e == null: skipped += 1; continue
			_known[id] = e
		list.append(e)
		if e.skin: skinned.append(e)

func _stale(e: Entry) -> bool:
	var c := e.c
	if e.changed or c.get("mesh") != e.mesh or c.get("surface", 0) != e.surface or c.get("instances", RID()) != e.instances or c.get("dynamic", false) != e.dynamic: return true
	if not e.skin: return c.has("skin")
	var skin: Variant = c.get("skin")
	return skin == null or skin.bones != e.bones or skin.base != e.bone_base

# ---- per frame ----------------------------------------------------------------------------------------

## Brings the GPU tables up to date. `changed`: the spheres invalidated this frame.
func update(changed: Array[Vector4]) -> void:
	for k in range(_retired.size() - 1, -1, -1):
		var r: Array = _retired[k]
		r[1] -= 1
		if r[1] <= 0:
			var old: Entry = r[0]
			_give(old.first, old.room); _ids.append(old.id); _retired.remove_at(k)

	var rebuild := Core.casters.version != _version
	for e in list:
		if _stale(e): _retire(e); rebuild = true
	if rebuild: _rebuild()

	var rd := _gpu.rd
	_turn = (_turn + 1) % maxi(1, list.size())
	for k in list.size():
		var e := list[k]
		var c := e.c
		var on: bool = c.get("visible", true)
		var xf := Transform3D.IDENTITY
		if not e.instances.is_valid():
			var node: Variant = c.get("node")
			if node != null:
				if is_instance_valid(node): xf = (node as Node3D).global_transform
				else: on = false
			elif c.has("xform"): xf = c.xform
			if xf.basis.x == Vector3.ZERO and xf.basis.y == Vector3.ZERO: on = false      # parked with zero scale
		var n := 0
		if on: n = _count(c) if e.instances.is_valid() else 1
		var center: Vector3 = c.center
		var sphere := Vector4(center.x, center.y, center.z, c.get("radius", 1.0))

		var appeared := n > 0 and e.seen <= 0
		if n > e.room:
			_give(e.first, e.room)
			if not _claim(e, maxi(n, e.room * 2)): _claim(e, 1); n = 0; skipped += 1
			appeared = true
		if appeared: e.gen += 1                    # its state starts over: what is declared static is cached at once

		if n > 0:
			if e.instances.is_valid():
				# a copy when the owner says the rows changed (stamp or an invalidated sphere), every frame for moving casters,
				# and one caster per frame regardless
				var stamp: Variant = c.get("stamp")
				var copy: bool = appeared or n != e.seen or e.dynamic or k == _turn or stamp != e.stamp
				e.stamp = stamp
				if not copy and stamp == null:      # an owner that keeps a stamp says exactly when, spheres need not be guessed from
					for d in changed:
						var reach := d.w + sphere.w
						if Vector3(d.x - sphere.x, d.y - sphere.y, d.z - sphere.z).length_squared() < reach * reach: copy = true; break
				if copy: rd.buffer_copy(e.instances, rows, 0, e.first * 48, n * 48)
			elif not e.skin and (appeared or xf != e.xf):
				var b := xf.basis; var o := xf.origin
				_gpu.write(rows, PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]), e.first * 48)
				e.xf = xf

		if n != e.seen or appeared: _record(e, n); e.seen = n
		e.sphere = sphere
		if n > 0:
			var indirect: RID = c.get("indirect", RID())
			if indirect.is_valid(): rd.buffer_copy(indirect, table, 0, e.id * 32, 4)      # an instance count that only the GPU knows

	if meshes.dirty:
		meshes.upload(_gpu, _vertex_format)
		_gpu.write(mesh_table, meshes.records)
		var groups := PackedInt32Array()
		for d in meshes.draws: groups.append(d[3])
		_gpu.write(md_info, groups)
	_write_args()

func _write_args() -> void:
	var n := meshes.draws.size()
	if n != _draws_written:
		_draws_written = n
		_template.resize(n * 10)
		_template.fill(0)
		for i in n:
			var d: Array = meshes.draws[i]
			for p in 2:
				var at := (i * 2 + p) * 5
				_template[at] = d[0]; _template[at + 2] = d[1]; _template[at + 3] = d[2]
	if n: _gpu.write(args, _template, 64)
	var skin := PackedInt32Array(); skin.resize(MAX_SKIN * 5)
	for e in skinned: skin[e.s * 5] = e.indices
	_gpu.write(args, skin, SKIN_AT * 4)
	_gpu.write(params, PackedInt32Array([high, n, PLACES, 0]))
