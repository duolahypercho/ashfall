extends RefCounted
## Volumetric light: height fog and drifting dust marched at quarter resolution in "shadow" (after the pages), with sun shafts
## carved by the shadow map; composited in "backdrop" order 10. Toggle `fog`.

const DIR := "res://render/vsm/"
const NOISE := 32

var _vsm
var _gpu: Gpu
var _march: Gpu.Program
var _composite: Gpu.Program
var _ubo: RID
var _noise: RID
var _tex: Array[RID] = []
var _sets: Array = []
var _csets: Array = []
var _w := 0
var _h := 0
var _flip := 0
var _stale := true
var _ran := false

func setup(vsm) -> void:
	_vsm = vsm
	_gpu = Core.gpu
	_noise = _gpu.texture("vsm.fog.noise", { size = [NOISE, NOISE, NOISE], format = "rgba8unorm", dim = 3, usage = "sampled", data = _make_noise() })
	_march = _gpu.compute(DIR + "volumetric.wgsl", "march")
	_composite = _gpu.render(DIR + "composite.wgsl", "vs", "fs", { blend = "premul" })
	_ubo = _gpu.buffer("vsm.fog", 48, "uniform")
	Core.on_resize(_resize)
	Core.add_pass("shadow", "vsm.fog", _pass, 10)
	Core.add_pass("backdrop", "vsm.fog.composite", _draw, 10)

## Tileable value noise, two octaves, built once.
static func _make_noise() -> PackedByteArray:
	var lattice := func(x: int, y: int, z: int, p: int) -> float:
		var h := ((x % p) * 374761393 + (y % p) * 668265263 + (z % p) * 2147483647) & 0xffffffff
		h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff
		return float(h ^ (h >> 16)) / 4294967295.0
	var bytes := PackedByteArray(); bytes.resize(NOISE * NOISE * NOISE * 4)
	for octave in [[4, 0.62], [8, 0.38]]:
		var period: int = octave[0]
		var cells := PackedFloat32Array(); cells.resize(period * period * period)
		for z in period:
			for y in period:
				for x in period: cells[(z * period + y) * period + x] = lattice.call(x, y, z, period)
		for z in NOISE:
			for y in NOISE:
				for x in NOISE:
					var f := Vector3(x, y, z) / NOISE * period
					var ix := int(f.x); var iy := int(f.y); var iz := int(f.z)
					var t := f - Vector3(ix, iy, iz)
					t = t * t * (Vector3(3, 3, 3) - 2.0 * t)
					var v := 0.0
					for k in 8:
						var c := cells[(((iz + (k >> 2)) % period) * period + (iy + ((k >> 1) & 1)) % period) * period + (ix + (k & 1)) % period]
						v += c * (t.x if k & 1 else 1.0 - t.x) * (t.y if k & 2 else 1.0 - t.y) * (t.z if k & 4 else 1.0 - t.z)
					var o := ((z * NOISE + y) * NOISE + x) * 4
					bytes[o] = mini(255, bytes[o] + int(v * float(octave[1]) * 255.0))
	return bytes

func _resize(width: int, height: int) -> void:
	_w = ceili(width / 4.0); _h = ceili(height / 4.0)
	for t in _tex: _gpu.free_rid(t)
	var make := func(label: String, format: String) -> RID: return _gpu.texture(label, { size = [_w, _h], format = format })
	_tex = [make.call("vsm.fog.a", "rgba16float"), make.call("vsm.fog.b", "rgba16float"), make.call("vsm.fog.za", "r32float"), make.call("vsm.fog.zb", "r32float")]
	_sets = []; _csets = []
	for i in 2:
		_sets.append(_gpu.bind(_march, 2, [_ubo, Core.tex.lin_depth, _noise, _tex[1 - i], _tex[3 - i], _tex[i], _tex[2 + i]]))
		_csets.append(_gpu.bind(_composite, 1, [_tex[i], _tex[2 + i], Core.tex.lin_depth]))
	_stale = true

## The four lights that put the most energy into the air.
func _pick_lights() -> Array:
	var d := Core.lights.data
	var found := []
	for i in Core.lights.count:
		var o := i * 12
		if d[o + 11] == 1.0: continue      # characters only
		found.append([(d[o + 8] + d[o + 9] + d[o + 10]) * d[o + 3], i])
	found.sort_custom(func(a, b): return a[0] > b[0])
	return found.slice(0, 4)

func _pass() -> void:
	_ran = false
	if not Core.toggles.fog: _stale = true; return
	var best := _pick_lights()
	var bytes := PackedByteArray(); bytes.resize(48)
	bytes.encode_u32(0, _w); bytes.encode_u32(4, _h); bytes.encode_u32(8, 1 if _stale or Core.reset_history else 0); bytes.encode_u32(12, best.size())
	bytes.encode_float(16, 0.0042); bytes.encode_float(20, 2.2); bytes.encode_float(24, 0.68); bytes.encode_float(28, 0.14)
	for i in best.size(): bytes.encode_u32(32 + i * 4, best[i][1])
	_gpu.write(_ubo, bytes)
	_flip ^= 1; _stale = false; _ran = true
	_gpu.dispatch(_march, [_vsm.bind(_march, 1), _sets[_flip]], ceili(_w / 8.0), ceili(_h / 8.0))

func _draw(l: int, fb: RID) -> void:
	if not _ran or Core.debug_view: return      # keep the debug views clean
	_gpu.draw(l, _composite, fb, [_csets[_flip]])
