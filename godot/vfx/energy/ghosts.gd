extends RefCounted
## Afterimages from the screen itself: the character flag of the G-buffer, cut out inside the fighter's screen rectangle.
## Works with any character mesh and costs one small dispatch per snapshot.

const SLOTS := 8
const FLOATS := 20
const LIFE := 0.26

var data := PackedFloat32Array()
var buffer := RID()
var jobs_buf := RID()
var atlas := RID()
var until := -1.0
var _jobs := PackedInt32Array()
var _cursor := 0
var _live: Array = [[], []]       # per fighter: until when each of its copies lasts
var _p: Gpu.Program
var _set := RID()

func _init() -> void:
	data.resize(SLOTS * FLOATS)
	buffer = Core.gpu.buffer("energy.ghosts", data.size() * 4)
	jobs_buf = Core.gpu.buffer("energy.ghost_jobs", SLOTS * 4)
	atlas = Core.gpu.texture("energy.ghost_atlas", { size = [1024, 512], format = "rgba8unorm" })
	Core.gpu.rd.texture_clear(atlas, Color(0, 0, 0, 0), 0, 1, 0, 1)
	_p = Core.gpu.compute("res://vfx/energy/snap.wgsl")
	Core.on_resize(func(_w, _h): _set = Core.gpu.bind(_p, 1, [buffer, Core.tex.normal, Core.tex.lin_depth, atlas, jobs_buf]))
	Core.add_pass("sim", "energy.snap", _dispatch)

## Call before the fighter moves: the G-buffer still holds the pose of the last frame.
## style 0: the flat energy shell; style 1: a body of golden light (born: when this copy first appeared, game seconds)
func snapshot(f: int, offset := Vector3.ZERO, life := LIFE, style := 0, born := 0.0) -> void:
	if _jobs.size() >= SLOTS: return
	# two copies of one fighter at most, or they become a crowd
	var now := Core.time.game
	_live[f] = (_live[f] as Array).filter(func(u): return u > now + 0.025 and u < now + 2.0)
	if (_live[f] as Array).size() >= 2: return
	var cam := Core.camera
	var t := cam.global_transform
	var lo := Vector2(1e9, 1e9); var hi := Vector2(-1e9, -1e9)
	var th := tan(deg_to_rad(cam.fov) * 0.5); var aspect := Core.size.x / float(Core.size.y)
	var depth := 0.0; var n := 0
	var inv := t.affine_inverse()
	for g: Registries.CapGroup in Core.capsules.groups.values():
		for i in g.count:
			var c := g.items[i]
			if c.owner != f: continue
			for p: Vector3 in [c.a, c.b]:
				var v := inv * p
				if v.z > -0.2: continue
				var ndc := Vector2(v.x / (-v.z * th * aspect), v.y / (-v.z * th))
				var uv := Vector2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5)
				var r := (c.r * 1.3 + 0.05) / (-v.z * th) * 0.5
				lo = lo.min(uv - Vector2(r / aspect, r)); hi = hi.max(uv + Vector2(r / aspect, r))
				depth += -v.z; n += 1
	if n == 0: return
	depth /= n
	var slot := _cursor; _cursor = (_cursor + 1) % SLOTS
	var at := func(uv: Vector2) -> Vector3:
		return t * (Vector3((uv.x * 2.0 - 1.0) * th * aspect, (1.0 - uv.y * 2.0) * th, -1.0) * depth)
	var o: Vector3 = at.call(lo) + offset; var U: Vector3 = at.call(Vector2(hi.x, lo.y)) + offset - o; var V: Vector3 = at.call(Vector2(lo.x, hi.y)) + offset - o
	var k := slot * FLOATS
	var vals := [o.x, o.y, o.z, depth, U.x, U.y, U.z, f, V.x, V.y, V.z, Core.time.game, lo.x, lo.y, hi.x, hi.y, life, float(style), born, 0.0]
	for i in FLOATS: data[k + i] = vals[i]
	_jobs.append(slot)
	_live[f].append(now + life)

func _dispatch() -> void:
	if _jobs.is_empty(): return
	# born on the frame that dispatches it
	for s in _jobs: data[s * FLOATS + 11] = Core.time.game
	for s in _jobs: until = maxf(until, Core.time.game + data[s * FLOATS + 16])
	Core.gpu.write(buffer, data)
	Core.gpu.write(jobs_buf, _jobs)
	Core.gpu.dispatch(_p, [_set], 32, 32, _jobs.size())
	_jobs.clear()

func live() -> bool: return Core.time.game < until
func clear() -> void: _jobs.clear(); until = -1.0; data.fill(0.0); Core.gpu.write(buffer, data)
