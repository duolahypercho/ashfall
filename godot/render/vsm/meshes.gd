extends RefCounted
## Every rigid caster mesh, copied once into one vertex and one index buffer of our own, with coarser versions of it, so that
## all of them are drawn by one multi-draw: no per-caster draw call, however many casters there are.

const MAX_MESH := 512
const MAX_MD := 1024               # (mesh, level of detail) pairs

var verts := PackedVector3Array()
var index := PackedInt32Array()
var draws: Array = []              # per (mesh, lod): [index count, first index, base vertex, group]
var count := 0
var records := PackedByteArray()   # per mesh, what the cull shader needs: 48 bytes
var dirty := true
var vbuf: RID; var ibuf: RID; var varray: RID; var iarray: RID
var _known := {}

## Returns the mesh id, or -1. group: 0 fighters and weapons, 1 large world pieces, 2 small ones (dropped first when full).
func add(mesh: Mesh, surface: int, priority: bool) -> int:
	var rid := mesh.get_rid()
	var key := [rid, surface, RenderingServer.mesh_surface_get_vertex_buffer_rd_rid(rid, surface), priority]
	if _known.has(key): return _known[key]
	if full(): return -1
	var a := mesh.surface_get_arrays(surface)        # decompressed positions, whatever the mesh stores
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ix := PackedInt32Array()
	if a[Mesh.ARRAY_INDEX] != null: ix = a[Mesh.ARRAY_INDEX]
	if ix.is_empty():
		ix.resize(v.size())
		for i in v.size(): ix[i] = i
	if v.is_empty(): return -1
	var lo := v[0]; var hi := v[0]
	for p in v: lo = lo.min(p); hi = hi.max(p)
	var centre := (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	var radius := half.length()
	var group := 0 if priority else (1 if radius >= 0.5 else 2)

	var md := draws.size()
	_append(v, ix, group)
	var cells := [0.0, 0.0]
	var lods := 1
	if not priority:
		var cell := clampf(radius * 0.09, 0.015, 0.22)
		var tris := ix.size()
		for k in 2:
			if tris < 180 or draws.size() >= MAX_MD: break
			var out := _cluster(v, ix, cell)
			var fewer: PackedInt32Array = out[1]
			if fewer.size() < 12 or fewer.size() > tris * 0.7: cell *= 2.0; continue
			_append(out[0], fewer, group)
			cells[lods - 1] = cell; lods += 1; tris = fewer.size(); cell *= 2.6

	records.resize((count + 1) * 48)
	var at := count * 48
	for i in 3: records.encode_float(at + i * 4, centre[i]); records.encode_float(at + 16 + i * 4, half[i])
	records.encode_float(at + 12, radius); records.encode_float(at + 28, cells[0])
	records.encode_u32(at + 32, md); records.encode_u32(at + 36, lods); records.encode_u32(at + 40, group); records.encode_float(at + 44, cells[1])
	_known[key] = count
	count += 1
	dirty = true
	return count - 1

func _append(v: PackedVector3Array, ix: PackedInt32Array, group: int) -> void:
	draws.append([ix.size(), index.size(), verts.size(), group])
	verts.append_array(v)
	index.append_array(ix)

func full() -> bool: return count >= MAX_MESH or draws.size() >= MAX_MD

## Keeps only the meshes in `live` (ids as keys) and returns the new id of each old one, -1 for those that are gone.
func compact(live: Dictionary) -> PackedInt32Array:
	var map := PackedInt32Array(); map.resize(count); map.fill(-1)
	var v := PackedVector3Array(); var ix := PackedInt32Array(); var d: Array = []; var rec := PackedByteArray()
	var n := 0
	for id in count:
		if not live.has(id): continue
		var at := id * 48
		var md := records.decode_u32(at + 32)
		rec.append_array(records.slice(at, at + 48))
		rec.encode_u32(n * 48 + 32, d.size())
		for k in range(md, md + records.decode_u32(at + 36)):
			var from: Array = draws[k]
			var end: int = draws[k + 1][2] if k + 1 < draws.size() else verts.size()
			d.append([from[0], ix.size(), v.size(), from[3]])
			v.append_array(verts.slice(from[2], end))
			ix.append_array(index.slice(from[1], from[1] + from[0]))
		map[id] = n
		n += 1
	for key in _known.keys():
		if map[_known[key]] < 0: _known.erase(key)
		else: _known[key] = map[_known[key]]
	verts = v; index = ix; draws = d; records = rec; count = n
	dirty = true
	return map

## Vertex clustering: one vertex per grid cell (the mean), triangles that collapse are gone.
static func _cluster(v: PackedVector3Array, ix: PackedInt32Array, cell: float) -> Array:
	var of := {}
	var map := PackedInt32Array(); map.resize(v.size())
	var sum := PackedVector3Array(); var n := PackedInt32Array()
	var inv := 1.0 / cell
	for i in v.size():
		var key := Vector3i((v[i] * inv).floor())
		var j: int = of.get(key, -1)
		if j < 0:
			j = sum.size(); of[key] = j; sum.append(v[i]); n.append(1)
		else:
			sum[j] += v[i]; n[j] += 1
		map[i] = j
	for j in sum.size(): sum[j] /= n[j]
	var out := PackedInt32Array()
	var seen := {}
	for t in range(0, ix.size() - 2, 3):
		var a := map[ix[t]]; var b := map[ix[t + 1]]; var c := map[ix[t + 2]]
		if a == b or b == c or a == c: continue
		var lo := mini(a, mini(b, c)); var hi := maxi(a, maxi(b, c))
		var key := Vector3i(lo, a + b + c - lo - hi, hi)
		if seen.has(key): continue
		seen[key] = true
		out.append(a); out.append(b); out.append(c)
	return [sum, out]

## Meshes only ever arrive while something loads, so the buffers are simply made again, exactly as large as needed.
func upload(gpu: Gpu, vertex_format: int) -> void:
	if not dirty or verts.is_empty(): return
	dirty = false
	for r in [vbuf, ibuf]: gpu.free_rid(r)      # the arrays on them go with them
	vbuf = gpu.buffer("vsm.verts", verts.to_byte_array(), "vertex")
	ibuf = gpu.buffer("vsm.index", index, "index")
	varray = gpu.rd.vertex_array_create(verts.size(), vertex_format, [vbuf])
	iarray = gpu.rd.index_array_create(ibuf, 0, index.size())
