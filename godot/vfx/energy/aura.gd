extends RefCounted
## Body-hugging auras (and frozen silhouettes for hair and feather clones) from the fighters' body capsules, see aura.wgsl.

const Kit := preload("kit.gd")
const Styles := preload("styles.gd")
const FLOATS := 128
const MAX_GHOSTS := 2
const MAX_SEG := 20

class Body extends RefCounted:
	var n := 0
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var r := PackedFloat32Array()
	var c := Vector3.ZERO
	var age := 0.0; var life := 0.0; var pal := 0; var on := false
	func _init() -> void: a.resize(20); b.resize(20); r.resize(20)

var kit: Kit
var data := PackedFloat32Array()
var buffer := RID()
var count := 0
## game/ sends: 1.0 charging, super, ultimate cinematic; 0.45 meter full; 0.22 / 0.12 two bars / one bar; 0 none.
## `level` is what is drawn: 1 = the full flame field, 0.5 = broken licks only, 0 = nothing (bars alone only give motes).
const HURT := ["hitstun", "launched", "knockdown", "thrown", "ko", "getup", "guardbreak", "cine"]
var level := [0.0, 0.0]
var hurt := [0.0, 0.0]            # seconds left of the fade after a hit, for events that have no state behind them
var powered := [0.0, 0.0]         # seconds of licks after a power-up
var motes := [false, false]
var down := [false, false]
var cap := [1.0, 1.0]
var _body: Array[Body] = [Body.new(), Body.new()]
var _ghosts: Array[Body] = []
var _A := Vector2.ZERO; var _B := Vector2.ZERO

func _init(k: Kit) -> void:
	kit = k
	data.resize((2 + MAX_GHOSTS) * FLOATS)
	buffer = Core.gpu.buffer("energy.aura", data.size() * 4)
	for i in MAX_GHOSTS: _ghosts.append(Body.new())

func _gather(f: int, v: Node3D, out: Body) -> void:
	var n := 0
	for g: Registries.CapGroup in Core.capsules.groups.values():
		for i in g.count:
			var c := g.items[i]
			if n >= MAX_SEG or c.owner != f: continue
			out.a[n] = c.a; out.b[n] = c.b; out.r[n] = c.r; n += 1
	if n < MAX_SEG:       # hair and crowns reach far outside the head capsule
		var h: Vector3 = v.get_point("head")
		out.a[n] = h + Vector3(-v.facing * 0.1, 0.16, 0); out.b[n] = h + Vector3(-v.facing * 0.02, 0.02, 0); out.r[n] = 0.13; n += 1
	out.n = n
	var p := Core.fighter_aura[f]
	out.c = Vector3(p.x, p.y, p.z)

## A still silhouette of fighter f that stays for `life` seconds at `offset` from where the fighter is now.
func clone(f: int, v: Node3D, life: float, offset := Vector3.ZERO) -> void:
	var g := _ghosts[0]
	for c in _ghosts:
		if not c.on: g = c; break
	_gather(f, v, g)
	g.on = g.n > 0; g.age = 0.0; g.life = life; g.pal = f
	g.c += offset
	for i in g.n: g.a[i] += offset; g.b[i] += offset

func drop_clones(f: int) -> void:
	for g in _ghosts:
		if g.on and g.pal == f: g.age = maxf(g.age, g.life - 0.12)

func clear() -> void:
	for g in _ghosts: g.on = false
	level = [0.0, 0.0]; hurt = [0.0, 0.0]; powered = [0.0, 0.0]; count = 0

func _project(p: Vector3, c: Vector3, dc: float) -> float:
	var k := dc / maxf(0.2, (p - kit.eye).dot(kit.fwd))
	var q := (p - kit.eye) * k + kit.eye - c
	_A = Vector2(q.dot(kit.right), q.dot(kit.up))
	return k

func _write(s: Body, lv: float, mode: float, pal: int, alpha: float, seed: float, shape: Array) -> void:
	var d := data; var o := count * FLOATS; var C := s.c; var dc := (C - kit.eye).dot(kit.fwd)
	if dc < 0.5 or s.n == 0: return
	var x0 := 1e9; var x1 := -1e9; var y0 := 1e9; var y1 := -1e9
	for i in s.n:
		var ka := _project(s.a[i], C, dc); var a := _A
		var kb := _project(s.b[i], C, dc); var b := _A
		var r := (s.r[i] * 1.18 + 0.012) * (ka + kb) * 0.5
		var so := o + 28 + i * 4
		d[so] = a.x; d[so + 1] = a.y; d[so + 2] = b.x; d[so + 3] = b.y
		d[o + 108 + i] = r
		x0 = minf(x0, minf(a.x, b.x) - r); x1 = maxf(x1, maxf(a.x, b.x) + r)
		y0 = minf(y0, minf(a.y, b.y) - r); y1 = maxf(y1, maxf(a.y, b.y) + r)
	var side := 0.06 if mode > 0.0 else 0.22 + 0.34 * lv
	var top := 0.06 if mode > 0.0 else 0.25 + 1.3 * lv * lv * float(shape[2])
	d[o] = C.x; d[o + 1] = C.y; d[o + 2] = C.z; d[o + 3] = lv
	d[o + 4] = kit.right.x; d[o + 5] = kit.right.y; d[o + 6] = kit.right.z; d[o + 7] = mode
	d[o + 8] = kit.up.x; d[o + 9] = kit.up.y; d[o + 10] = kit.up.z; d[o + 11] = pal
	d[o + 12] = x0 - side; d[o + 13] = x1 + side; d[o + 14] = y0 - side * 0.5; d[o + 15] = y1 + top
	d[o + 16] = s.n; d[o + 17] = alpha; d[o + 18] = seed; d[o + 19] = dc
	d[o + 20] = shape[0]; d[o + 21] = shape[1]; d[o + 22] = shape[2]; d[o + 23] = shape[3]
	d[o + 24] = shape[4]; d[o + 25] = shape[5]
	count += 1

func update(dt: float, views: Array) -> void:
	count = 0
	for g in _ghosts:
		if not g.on: continue
		if g.age >= g.life: g.on = false; continue
		var fade := minf(1.0, (g.life - g.age) / 0.12) * minf(1.0, g.age / 0.04 + 0.4)
		_write(g, 0.0, 1.0, g.pal, fade, 0.0, Styles.TABLE[Core.fighter_ids[g.pal]].aura)
		g.age += dt
	var da := (Vector3(Core.fighter_aura[0].x, Core.fighter_aura[0].y, Core.fighter_aura[0].z) - kit.eye).dot(kit.fwd)
	var db := (Vector3(Core.fighter_aura[1].x, Core.fighter_aura[1].y, Core.fighter_aura[1].z) - kit.eye).dot(kit.fwd)
	for k in 2:       # farther fighter first
		var f := k if da > db else 1 - k
		var raw := Core.fighter_aura[f].w
		var game: Variant = Core.mod.get("game")
		var state := str(game.state.players[f].get("state", "")) if game else ""
		# the attacker of a cinematic is in "cine" too, but game/ sends 1.0 for him
		down[f] = hurt[f] > 0.0 or (HURT.has(state) and not (state == "cine" and raw > 0.9))
		hurt[f] = maxf(0.0, hurt[f] - dt); powered[f] = maxf(0.0, powered[f] - dt)
		var target := 0.0
		if not down[f]: target = 1.0 if raw > 0.9 else (0.5 if raw > 0.4 or powered[f] > 0.0 else 0.0)
		target = minf(target, cap[f])
		motes[f] = not down[f] and raw > 0.05 and raw <= 0.4 and powered[f] <= 0.0
		# flare up fast, die a little slower; a fighter who is hit loses it within 0.2 s
		level[f] += (target - level[f]) * (1.0 - exp(-dt * (26.0 if down[f] else (14.0 if target > level[f] else 9.0))))
		var lv: float = level[f]
		var full := smoothstep(0.6, 0.85, lv)
		if full < 0.02: continue
		_gather(f, views[f], _body[f])
		_write(_body[f], lv, 0.0, f, full, f * 7.31, Styles.TABLE[Core.fighter_ids[f]].aura)
	if count: Core.gpu.write(buffer, data.slice(0, count * FLOATS))
