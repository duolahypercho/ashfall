extends RefCounted
## Half-resolution screen layer: geometry downsample, horizon-bitmask gather, temporal accumulation, a-trous filter.

const DIR := "res://render/gi/wgsl/"

var w := 1
var h := 1
var frame := 0
var geom: Array[RID] = []
var out: RID
var _len: Array[RID] = []
var _hist: Array[RID] = []
var _raw: RID; var _acc: RID; var _tmp: RID
var _sets := {}
var _params: RID
var probes: RefCounted          # the set of the arena being shown, assigned by gi.gd
var _geom: Gpu.Program; var _high: Gpu.Program; var _low: Gpu.Program; var _only: Gpu.Program; var _temp: Gpu.Program
var _filter: Array[Gpu.Program] = []

func _init(params: RID) -> void:
	_params = params
	var g := Core.gpu
	_geom = g.compute(DIR + "geom.wgsl")
	_high = g.compute(DIR + "gather.wgsl", "main", { SS = true, SLICES = 2, STEPS = 6 })
	_low = g.compute(DIR + "gather.wgsl", "main", { SS = true, SLICES = 2, STEPS = 4 })
	_only = g.compute(DIR + "gather.wgsl", "main", { SS = false, SLICES = 1, STEPS = 1 })
	_temp = g.compute(DIR + "temporal.wgsl")
	for s in [1, 2, 4]: _filter.append(g.compute(DIR + "atrous.wgsl", "main", { STEP = s }))

## Index of the geometry texture the latest run() wrote.
func current() -> int: return frame & 1

func resize(width: int, height: int) -> void:
	var g := Core.gpu
	for s in _sets.values():
		if s.is_valid() and g.rd.uniform_set_is_valid(s): g.free_rid(s)
	_sets.clear()
	for t in geom + _len + _hist + [_raw, _acc, _tmp, out]: g.free_rid(t)
	w = (width + 1) / 2; h = (height + 1) / 2
	geom = [_tex("geom0", "rgba32float"), _tex("geom1", "rgba32float")]
	_len = [_tex("len0", "r32float"), _tex("len1", "r32float")]
	_hist = [_tex("hist0"), _tex("hist1")]
	_raw = _tex("raw"); _acc = _tex("acc"); _tmp = _tex("tmp"); out = _tex("out")

func _tex(label: String, format := "rgba16float") -> RID:
	var t := Core.gpu.texture("gi." + label, { size = [w, h], format = format })
	Core.gpu.rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return t

func _bg(key: String, p: Gpu.Program, res: Callable) -> RID:
	if not _sets.has(key): _sets[key] = Core.gpu.bind(p, 1, res.call())
	return _sets[key]

func _run(p: Gpu.Program, set1: RID) -> void:
	Core.gpu.dispatch(p, [set1], ceili(w / 8.0), ceili(h / 8.0))

func run(ssgi: bool) -> void:
	frame += 1
	var c := frame & 1
	var o := 1 - c
	var f: int = probes.front
	var d: int = probes.depth_front
	var g := Core.gpu
	var t := Core.tex
	g.mark("gi.geom")
	_run(_geom, _bg("geom%d" % c, _geom, func(): return [t.lin_depth, t.normal, geom[c]]))
	g.mark("gi.gather")
	var p := _only if not ssgi else (_high if Core.quality.tier >= 2 else _low)
	_run(p, _bg("gather%d%d%d%d%d-%d" % [c, f, d, int(ssgi), int(p == _low), probes.get_instance_id()], p, func(): return [_params, probes.probe_data, probes.irr[f], probes.dep[d], geom[c], t.prev_color, _raw if ssgi else out]))
	if not ssgi: return
	g.mark("gi.temporal")
	_run(_temp, _bg("temp%d" % c, _temp, func(): return [_params, _raw, geom[c], geom[o], _hist[o], _len[o], t.motion, _acc, _len[c]]))
	g.mark("gi.filter")
	# the first filtered level is what next frame accumulates onto
	var chain := [[_acc, _hist[c]], [_hist[c], _tmp], [_tmp, out]]
	for i in 3:
		_run(_filter[i], _bg("filter%d%d" % [i, c], _filter[i], func(): return [chain[i][0], geom[c], _len[c], chain[i][1]]))
