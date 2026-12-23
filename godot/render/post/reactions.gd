extends RefCounted
## Which gameplay moments get which piece of screen language. Restraint on purpose: light hits stay clean.

# What a part of an ultimate (game/ultdata.gd) or of the double ultimate does to the picture: short and small, [amount, seconds].
# r radial blur, c colour split, v vignette, l speed lines
const PARTS := {
	ultIn = { r = [0.45, 0.16], l = [0.45, 0.2], c = [0.3, 0.15] },
	ult1 = { r = [0.25, 0.14], l = [0.3, 0.22], v = [0.2, 0.5] },
	ult2 = { r = [0.35, 0.16], l = [0.35, 0.18], c = [0.35, 0.18] },
	ult3 = { r = [0.4, 0.18], c = [0.4, 0.2], v = [0.35, 0.6] },
	ult4 = { r = [0.4, 0.18], c = [0.4, 0.2], v = [0.35, 0.6] },
	ultEnd = { v = [0.3, 0.7] },
	dualCharge = { l = [0.4, 0.4], v = [0.4, 0.7] },
	dualMeet = { r = [0.55, 0.18], l = [0.55, 0.2], c = [0.4, 0.18] },
	dualLock = { c = [0.3, 0.4], v = [0.3, 1.8] },
	dualBreak = { c = [0.6, 0.25], l = [0.5, 0.25] },
	dualFall = { l = [0.3, 0.5] },
	dualLand = { c = [0.35, 0.18], v = [0.25, 0.5] }
}
# props and effects of a part that land with weight (ult:fx)
const HEAVY := ["walls_clap", "slab_land", "pillar_swing", "air_collapse", "ice_burst", "staff_slam", "explosion", "desk_slam", "slot_land", "sword_fall"]

var _fx: RefCounted
var _ults := {}               # fighter index -> true while its ultimate runs
var _framed := false          # the running ultimate has had its drawn frame
var _framed_at := -100.0

# chest of a fighter, with a fallback for when there are no fighters
func _chest(f: int) -> Vector3:
	var fighters: Variant = Core.mod.get("fighters")
	if fighters != null and "views" in fighters and f >= 0 and f < fighters.views.size(): return fighters.views[f].position + Vector3(0, 1.2, 0)
	return Vector3(2.0 if f else -2.0, 1.2, 0)

func install(fx: RefCounted) -> void:
	_fx = fx
	var ev := Core.events
	ev.on("hit", _hit)
	ev.on("block", func(h: Dictionary):
		_fx.chroma(0.2 + h.get("power", 0.3) * 0.3, 0.14)
		if h.get("power", 0.0) >= 0.5: _fx.radial_blur(0.25, 0.1, h.get("pos")))
	ev.on("clash", _clash)
	ev.on("super:start", func(e: Dictionary):
		if e.get("tier", 1) >= 2:
			if _ults.is_empty(): _framed = false
			_ults[e.get("f", 0)] = true
		var p := _chest(e.get("f", 0))
		_fx.letterbox(true); _fx.desaturate(0.6, 0.9); _fx.speed_lines(0.75, 0.75, p); _fx.focus(p, 1.0); _fx.exposure_kick(-0.8, 0.7); _fx.chroma(0.5, 0.3))
	ev.on("super:beat", _beat)
	ev.on("super:end", func(e: Dictionary): _ults.erase(e.get("f", 0)); _fx.letterbox(false); _fx.focus(null, 0.0))
	ev.on("ult:fx", func(e: Dictionary):
		if not HEAVY.has(e.get("name", "")): return
		_fx.chroma(0.35, 0.15); _fx.radial_blur(0.25, 0.12, e.pos + Vector3(0, 1.0, 0)))
	ev.on("dual:start", func(_e): _fx.speed_lines(0.4, 0.5); _fx.vignette(0.45, 0.8))
	ev.on("dual:result", func(_e): _fx.chroma(0.5, 0.25); _fx.radial_blur(0.4, 0.2))
	# the change of place belongs to the arena's glass and light: nothing white and no jump in exposure from here until a second after
	ev.on("stage:break", func(e: Dictionary): _fx.hush(e.get("dur", 1.0) + 3.0); _fx.chroma(0.6, 0.3))
	ev.on("stage:enter", func(_e): _fx.hush(1.0))
	ev.on("beam:start", func(e: Dictionary):
		var b: Dictionary = e.b
		_fx.focus(null, 0.0)
		_fx.flash(Palette.of(b.f).hot, 0.5, 0.15); _fx.radial_blur(1.0, 0.4, b.origin); _fx.chroma(1.0, 0.45); _fx.speed_lines(0.55, 0.22, b.origin)
		if _ults.is_empty(): _fx.exposure_kick(0.25, 0.2))
	ev.on("powerup", func(e: Dictionary):
		var f: int = e.get("f", 0)
		var p: Vector3 = e.pos + Vector3(0, 1.1, 0) if e.has("pos") else _chest(f)
		_fx.flash(Palette.of(f).main, 0.3, 0.16); _fx.radial_blur(0.8, 0.35, p); _fx.chroma(0.8, 0.4); _fx.speed_lines(0.85, 0.6, p); _fx.exposure_kick(0.45, 0.4))
	ev.on("round:end", _round_end)
	ev.on("slowmo", func(e: Dictionary): _fx.desaturate(0.3, e.get("ms", 400.0) / 1000.0); _fx.chroma(0.35, 0.35))
	ev.on("round:start", func(_e): _clear())
	ev.on("match:reset", func(_e): _clear())

func _clear() -> void:
	_ults.clear(); _framed = false; _framed_at = -100.0
	_fx.reset()

func _hit(h: Dictionary) -> void:
	var p: float = h.get("power", 0.2)
	if not _ults.is_empty(): _ult_hit(h, p); return
	_fx.chroma(0.15 + p * 0.85, 0.1 + p * 0.14)
	if p >= 0.35: _fx.radial_blur(p * 0.55, 0.09 + p * 0.1, h.get("pos"))
	if p < 0.55: return
	# a small drawn frame, in the attacker's colour for the big ones
	_fx.impact_frame({ pos = h.get("pos", Vector3(0, 1.2, 0)), power = p, style = h.get("attacker", 0) if p >= 0.75 or h.get("counter", false) else "mono" })
	_fx.speed_lines(0.35 + p * 0.45, 0.14 + p * 0.22, h.get("pos"))
	_fx.exposure_kick(p * 0.35, 0.18)
	if h.get("launch", false): _fx.speed_lines(0.8, 0.35, h.get("pos"))

# many strikes in a few seconds: only the biggest one (power 1.0, the last weighted hit) gets the full drawn frame
func _ult_hit(h: Dictionary, p: float) -> void:
	_fx.chroma(0.15 + p * 0.45, 0.1 + p * 0.08)
	if p >= 0.55: _fx.radial_blur(p * 0.35, 0.08 + p * 0.08, h.get("pos"))
	if p >= 0.75: _fx.speed_lines(p * 0.5, 0.2, h.get("pos"))
	if p < 1.0 or _framed: return
	_framed = _fx.impact_frame({ pos = h.get("pos", Vector3(0, 1.2, 0)), power = p, style = h.get("attacker", 0), full = true })
	if _framed: _framed_at = _fx.clock()

func _clash(e: Dictionary) -> void:
	var pos: Variant = e.get("pos"); var power: float = e.get("power", 0.8)
	if e.get("hold", false): _fx.chroma(0.35, 0.14); _fx.radial_blur(0.2, 0.12, pos); return
	_fx.impact_frame({ pos = pos, power = power, style = "mono" })
	_fx.flash(Vector3(1.0, 0.85, 0.65), 0.5 * power, 0.12)
	_fx.chroma(power, 0.25); _fx.radial_blur(power * 0.6, 0.2, pos); _fx.speed_lines(power * 0.8, 0.35, pos)

func _beat(e: Dictionary) -> void:
	var beat: String = e.get("beat", "")
	var p: Vector3 = e.pos if e.has("pos") else _chest(e.get("f", 0))        # pos is at chest height already
	if beat == "charge":
		_fx.focus(p, 0.7); _fx.vignette(0.45, 0.6)
		return
	if not PARTS.has(beat):                                                 # a super firing: beam, volley, wave
		_fx.speed_lines(0.5, 0.25, p); _fx.radial_blur(0.4, 0.18, p); _fx.focus(p, 0.7)
		return
	_fx.focus(null, 0.0)
	var o: Dictionary = PARTS[beat]
	if o.has("r"): _fx.radial_blur(o.r[0], o.r[1], p)
	if o.has("c"): _fx.chroma(o.c[0], o.c[1])
	if o.has("v"): _fx.vignette(o.v[0], o.v[1])
	if o.has("l"): _fx.speed_lines(o.l[0], o.l[1], p)

func _round_end(e: Dictionary) -> void:
	_fx.letterbox(false); _fx.focus(null, 0.0)
	if not e.get("ko", false): return
	var winner: int = e.get("winner", 0)
	if not _ults.is_empty() or _fx.clock() - _framed_at < 5.0: _fx.desaturate(0.7, 1.8); _fx.chroma(0.6, 0.5); return      # the ultimate had its frame
	_fx.impact_frame({ pos = _chest(1 - winner), power = 0.9, style = winner if winner == 0 or winner == 1 else "mono" })
	_fx.desaturate(0.7, 1.8); _fx.chroma(0.6, 0.5)
